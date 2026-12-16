"""Running header / footer removal that never loses page numbers.

Strategy
--------
1. Only lines inside the top / bottom margin bands (and among the first or
   last few lines of the page) are candidates.
2. A candidate that is just a page number ("12", "- ١٢ -", "صفحة 12",
   "Page 12") is removed from the text but its value is kept as
   `printed_page` on the page marker.
3. Candidates are normalised (digits, diacritics, tatweel, punctuation
   removed; alef/yaa/taa-marbuta unified) and counted across pages. Any
   normalised text that repeats on >= `min_repeat` pages is treated as a
   running header/footer and removed — but the PDF `page` number of every
   remaining block is untouched.
"""
from __future__ import annotations

import difflib
import re
from collections import Counter
from typing import Dict, List, Optional, Tuple

from .models import Line, PageResult

_DIGITS = "0123456789٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹"
_DIGIT_RE = re.compile(f"[{_DIGITS}]")
_DIACRITICS_RE = re.compile("[ؐ-ًؚ-ٰٟۖ-ۭ]")
_NON_WORD_RE = re.compile(r"[\W_]+", re.UNICODE)

_PAGE_NUM_RE = re.compile(
    rf"^[\s\-–—_\(\)\[\]\{{\}}|.,:·•ـ*~]*"
    rf"(?:(?:صفحة|الصفحة|ص|page|p\.?|pg\.?)\s*[:.\-]?\s*)?"
    rf"([{_DIGITS}]{{1,4}})"
    rf"(?:\s*(?:/|of|من)\s*[{_DIGITS}]{{1,4}})?"
    rf"[\s\-–—_\(\)\[\]\{{\}}|.,:·•ـ*~]*$",
    re.IGNORECASE,
)
_DECORATIVE_RE = re.compile(r"^[\s\-–—_=*~•·.ـ#◆◇❖✦✧❀⁂☆★○●□■|/\\<>«»]+$")

_ARABIC_INDIC = str.maketrans("٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹", "01234567890123456789")


def to_western_digits(s: str) -> str:
    return s.translate(_ARABIC_INDIC)


def normalize_for_repeat(text: str) -> str:
    t = _DIACRITICS_RE.sub("", text)
    t = t.replace("ـ", "")  # tatweel
    t = re.sub("[إأآٱ]", "ا", t)
    t = t.replace("ى", "ي").replace("ة", "ه")
    t = _DIGIT_RE.sub("", t)
    t = _NON_WORD_RE.sub("", t)
    return t.lower()


def page_number_value(text: str) -> Optional[str]:
    m = _PAGE_NUM_RE.match(text.strip())
    return m.group(1) if m else None


def is_decorative(text: str) -> bool:
    return bool(_DECORATIVE_RE.match(text))


def _margin_candidates(p: PageResult, top_frac: float, bottom_frac: float, edge_lines: int) -> List[Tuple[int, str]]:
    """Indices of lines that sit in the header/footer band. Returns (index, 'top'|'bottom')."""
    if not p.lines:
        return []
    order = sorted(range(len(p.lines)), key=lambda i: p.lines[i].y0)
    first = set(order[:edge_lines])
    last = set(order[-edge_lines:])
    out = []
    for i, ln in enumerate(p.lines):
        if i in first and ln.y1 <= p.height * top_frac:
            out.append((i, "top"))
        elif i in last and ln.y0 >= p.height * (1 - bottom_frac):
            out.append((i, "bottom"))
    return out


def find_repeated_keys(pages: List[PageResult], top_frac: float, bottom_frac: float,
                       edge_lines: int, min_repeat: int, similarity: float) -> Dict[str, str]:
    """Return {normalised_key -> canonical_key} for running headers/footers."""
    counts: Counter = Counter()
    canon: Dict[str, str] = {}
    canon_list: List[str] = []

    def canonical(key: str) -> str:
        if key in canon:
            return canon[key]
        for c in canon_list:
            if abs(len(c) - len(key)) <= max(3, len(c) // 4) and \
                    difflib.SequenceMatcher(None, c, key).ratio() >= similarity:
                canon[key] = c
                return c
        canon[key] = key
        canon_list.append(key)
        return key

    for p in pages:
        seen = set()
        for i, band in _margin_candidates(p, top_frac, bottom_frac, edge_lines):
            key = normalize_for_repeat(p.lines[i].text)
            if len(key) < 2:
                continue
            c = canonical(key)
            if (band, c) not in seen:
                seen.add((band, c))
                counts[(band, c)] += 1

    repeated = {c for (_band, c), n in counts.items() if n >= min_repeat}
    return {k: c for k, c in canon.items() if c in repeated}


def clean_pages(pages: List[PageResult], *, top_frac: float = 0.08, bottom_frac: float = 0.08,
                edge_lines: int = 2, min_repeat: int = 3, similarity: float = 0.85,
                log=print) -> Tuple[List[PageResult], Dict[int, str]]:
    """Remove headers/footers/page numbers. Returns (clean pages, {page -> printed page label})."""
    repeated = find_repeated_keys(pages, top_frac, bottom_frac, edge_lines, min_repeat, similarity)
    body_heights = sorted(l.height for p in pages for l in p.lines) or [1.0]
    median_h = body_heights[len(body_heights) // 2]

    printed: Dict[int, str] = {}
    removed_hf = removed_num = 0
    out: List[PageResult] = []
    for p in pages:
        drop = set()
        for i, _band in _margin_candidates(p, top_frac, bottom_frac, edge_lines):
            ln = p.lines[i]
            num = page_number_value(ln.text)
            if num is not None:
                printed.setdefault(p.page, to_western_digits(num))
                drop.add(i)
                removed_num += 1
                continue
            if is_decorative(ln.text):
                drop.add(i)
                continue
            key = normalize_for_repeat(ln.text)
            # A much larger line is probably a real chapter heading, keep it.
            if key in repeated and ln.height < median_h * 1.6:
                drop.add(i)
                removed_hf += 1
        kept = [l for i, l in enumerate(p.lines) if i not in drop and not is_decorative(l.text)]
        out.append(PageResult(page=p.page, width=p.width, height=p.height, lines=kept))

    log(f"[clean] running headers/footers removed: {removed_hf} lines "
        f"({len(set(repeated.values()))} distinct), page-number lines removed: {removed_num} "
        f"(page numbers kept on every block)")
    return out, printed

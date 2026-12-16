"""Turn cleaned lines into typed blocks + page markers (the book.json schema)."""
from __future__ import annotations

import re
from typing import Dict, List, Optional

from .models import Line, PageResult

_HEADING_WORDS = re.compile(
    r"^\s*(الفصل|الباب|المبحث|المطلب|الجزء|الكتاب|القسم|المقدمة|مقدمة|الخاتمة|خاتمة|تمهيد|"
    r"فهرس|الفهرس|chapter|part|section|introduction|preface|conclusion|contents|appendix)\b",
    re.IGNORECASE,
)
_LIST_RE = re.compile(
    r"^\s*(?:[-–•▪●◦*]|\(?[0-9٠-٩]{1,3}[\)\.\-–]|\(?[أ-ي][\)\-–]|\(?[a-zA-Z][\)\.])\s+"
)
_CAPTION_RE = re.compile(r"^\s*(شكل|الشكل|جدول|الجدول|صورة|figure|fig\.|table)\s*(رقم\s*)?[0-9٠-٩]+",
                         re.IGNORECASE)
_SENTENCE_END = re.compile(r"[.!?؟:;؛»”\")\]]\s*$")
_ARABIC_CHAR = re.compile("[؀-ۿݐ-ݿﭐ-﷿ﹰ-﻿]")
_LATIN_CHAR = re.compile("[A-Za-z]")


def _join_lines(lines: List[Line]) -> str:
    out = ""
    for ln in lines:
        t = ln.text.strip()
        if not out:
            out = t
        elif out.endswith("-") and _LATIN_CHAR.search(out[-2:-1] or ""):
            out = out[:-1] + t          # English hyphenation: "explana-" + "tion"
        else:
            out = out + " " + t
    return re.sub(r"\s+", " ", out).strip()


def _group_paragraphs(p: PageResult, median_h: float) -> List[List[Line]]:
    lines = list(p.lines)  # engines already return lines in reading order (handles RTL & columns)
    paras: List[List[Line]] = []
    for ln in lines:
        if not paras:
            paras.append([ln])
            continue
        prev = paras[-1][-1]
        gap = ln.y0 - prev.y1
        same_par = (ln.block_no, ln.par_no) == (prev.block_no, prev.par_no)
        big_gap = gap > median_h * 0.9
        size_jump = ln.height > prev.height * 1.35 or prev.height > ln.height * 1.35
        starts_list = bool(_LIST_RE.match(ln.text))
        # Tesseract sometimes splits a paragraph; re-join when the previous line
        # does not end a sentence and the next line continues at the same size.
        continues = not _SENTENCE_END.search(prev.text) and gap <= median_h * 0.6
        if (same_par or continues) and not big_gap and not size_jump and not starts_list:
            paras[-1].append(ln)
        else:
            paras.append([ln])
    return paras


def _classify(lines: List[Line], text: str, median_h: float) -> str:
    avg_h = sum(l.height for l in lines) / len(lines)
    few_lines = len(lines) <= 2
    if _CAPTION_RE.match(text) and len(text) <= 160:
        return "caption"
    if few_lines and ((avg_h >= median_h * 1.3 and len(text) <= 60) or
                      (_HEADING_WORDS.match(text) and len(text) <= 90)):
        return "heading"
    if _LIST_RE.match(text):
        return "list_item"
    return "paragraph"


_FOOTNOTE_START = re.compile(r"^\s*[\(\[]?[0-9٠-٩]{1,3}[\)\]]?[\s\-–.:]")


def _split_footnotes(p: PageResult, median_h: float) -> tuple:
    """Separate footnotes (حواشي) from the body.

    Footnotes are the trailing run of lines in the lower part of the page that
    are clearly smaller than body text. Returns (body_lines, footnote_lines).
    """
    lines = list(p.lines)
    if len(lines) < 2:
        return lines, []
    start = len(lines)
    for i in range(len(lines) - 1, -1, -1):
        ln = lines[i]
        small = ln.height < median_h * 0.86
        low = ln.y0 > p.height * 0.45
        if small and low:
            start = i
        else:
            break
    foot = lines[start:]
    # Require something that looks like a footnote (a number marker) or >= 2 lines,
    # so a single small caption line isn't mistaken for a footnote.
    if not foot or (len(foot) < 2 and not _FOOTNOTE_START.match(foot[0].text)):
        return lines, []
    return lines[:start], foot


def _group_footnotes(lines: List[Line]) -> List[List[Line]]:
    groups: List[List[Line]] = []
    for ln in lines:
        if not groups or _FOOTNOTE_START.match(ln.text):
            groups.append([ln])
        else:
            groups[-1].append(ln)
    return groups


def detect_language(text: str) -> str:
    ar = len(_ARABIC_CHAR.findall(text))
    la = len(_LATIN_CHAR.findall(text))
    return "ar" if ar >= la else "en"


def build_book(pages: List[PageResult], printed: Dict[int, str], *, book_id: str, title: Optional[str],
               language: Optional[str], total_pages: int, page_image_pattern: Optional[str],
               low_conf: float = 60.0) -> dict:
    heights = sorted(l.height for p in pages for l in p.lines) or [1.0]
    median_h = heights[len(heights) // 2]

    sample = " ".join(l.text for p in pages[:10] for l in p.lines)
    lang = language or detect_language(sample)
    marker_word = "صفحة" if lang == "ar" else "Page"

    blocks: List[dict] = []
    first_title: Optional[str] = None
    for idx, p in enumerate(sorted(pages, key=lambda x: x.page)):
        if idx > 0:
            marker = {
                "id": f"p{p.page:03d}_marker",
                "page": p.page,
                "type": "page_marker",
                "text": f"{marker_word} {p.page}",
            }
            if p.page in printed:
                marker["printed_page"] = printed[p.page]
            blocks.append(marker)
        n = 0
        body_lines, foot_lines = _split_footnotes(p, median_h)
        body_page = PageResult(page=p.page, width=p.width, height=p.height, lines=body_lines)
        for para in _group_paragraphs(body_page, median_h):
            text = _join_lines(para)
            if not text:
                continue
            n += 1
            btype = _classify(para, text, median_h)
            block = {"id": f"p{p.page:03d}_b{n:03d}", "page": p.page, "type": btype, "text": text}
            conf = sum(l.conf for l in para) / len(para)
            if conf < low_conf:
                block["low_confidence"] = True
            blocks.append(block)
            if btype == "heading" and first_title is None:
                first_title = text
        for fn in _group_footnotes(foot_lines):
            text = _join_lines(fn)
            if not text:
                continue
            n += 1
            block = {"id": f"p{p.page:03d}_b{n:03d}", "page": p.page, "type": "footnote", "text": text}
            if sum(l.conf for l in fn) / len(fn) < low_conf:
                block["low_confidence"] = True
            blocks.append(block)

    book = {
        "book_id": book_id,
        "title": title or first_title or book_id,
        "language": lang,
        "total_pages": total_pages,
        "blocks": blocks,
    }
    if page_image_pattern:
        book["page_image_pattern"] = page_image_pattern
    return book

"""Batch, resumable driver: PDF → per-page cache → cleaned → book.json (+ page images)."""
from __future__ import annotations

import gc
import json
import os
import time
from dataclasses import dataclass
from pathlib import Path
from typing import List, Optional

import pymupdf

from .cleaning import clean_pages
from .engines import make_engine, render_page_image
from .models import PageResult
from .structure import build_book


@dataclass
class Options:
    input: Path
    output: Path
    lang: str = "ara+eng"
    engine: str = "tesseract"
    dpi: int = 300
    psm: int = 3
    first_page: int = 1
    last_page: Optional[int] = None
    batch_size: int = 20
    render_pages: bool = False
    pages_dir: Optional[Path] = None
    page_dpi: int = 150
    page_quality: int = 80
    book_id: Optional[str] = None
    title: Optional[str] = None
    language: Optional[str] = None
    min_repeat: int = 3
    header_frac: float = 0.08
    footer_frac: float = 0.08
    resume: bool = True


def _atomic_write_json(path: Path, data) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".tmp")
    with open(tmp, "w", encoding="utf-8") as f:
        json.dump(data, f, ensure_ascii=False, indent=2)
    os.replace(tmp, path)


def _fmt_eta(seconds: float) -> str:
    seconds = int(seconds)
    h, rem = divmod(seconds, 3600)
    m, s = divmod(rem, 60)
    return f"{h}h{m:02d}m" if h else f"{m}m{s:02d}s"


def run(opt: Options, log=print) -> dict:
    if not opt.input.exists():
        raise SystemExit(f"Input PDF not found: {opt.input}")

    out_dir = opt.output.parent
    cache_dir = out_dir / ".cache" / opt.input.stem
    cache_dir.mkdir(parents=True, exist_ok=True)
    pages_dir = opt.pages_dir or (out_dir / "pages")
    if opt.render_pages:
        pages_dir.mkdir(parents=True, exist_ok=True)

    with pymupdf.open(opt.input) as doc:
        total = doc.page_count
    first = max(1, opt.first_page)
    last = min(total, opt.last_page or total)
    if first > last:
        raise SystemExit(f"Empty page range {first}..{last} (PDF has {total} pages)")

    engine = make_engine(opt.engine, lang=opt.lang, dpi=opt.dpi, psm=opt.psm)
    log(f"[start] {opt.input.name}: {total} pages, processing {first}..{last} "
        f"with engine={engine.name} lang={opt.lang} dpi={opt.dpi}")

    page_numbers = list(range(first, last + 1))
    t0 = time.time()
    done_now = 0
    interrupted = False

    try:
        for b_start in range(0, len(page_numbers), opt.batch_size):
            batch = page_numbers[b_start:b_start + opt.batch_size]
            # Re-open the document per batch so MuPDF's caches are released.
            with pymupdf.open(opt.input) as doc:
                for pno in batch:
                    cache_file = cache_dir / f"page_{pno:04d}.json"
                    img_file = pages_dir / f"page_{pno:04d}.jpg"
                    need_ocr = not (opt.resume and cache_file.exists())
                    need_img = opt.render_pages and not (opt.resume and img_file.exists())
                    if not need_ocr and not need_img:
                        log(f"Page {pno} / {last}  (cached)")
                        continue
                    page = doc[pno - 1]
                    if need_ocr:
                        res = engine.process_page(page, pno)
                        _atomic_write_json(cache_file, res.to_dict())
                    if need_img:
                        img = render_page_image(page, opt.page_dpi, grayscale=False)
                        img.convert("RGB").save(img_file, "JPEG", quality=opt.page_quality, optimize=False)
                        del img
                    done_now += 1
                    elapsed = time.time() - t0
                    remaining = (last - pno) * (elapsed / done_now)
                    log(f"Page {pno} / {last}  ({elapsed / done_now:.1f}s/page, ETA {_fmt_eta(remaining)})")
            gc.collect()
    except KeyboardInterrupt:
        interrupted = True
        log("\n[interrupt] stopping — writing partial output from pages finished so far. "
            "Run the same command again to resume.")

    # Assemble from cache (only pages that exist).
    results: List[PageResult] = []
    for pno in page_numbers:
        f = cache_dir / f"page_{pno:04d}.json"
        if f.exists():
            with open(f, encoding="utf-8") as fh:
                results.append(PageResult.from_dict(json.load(fh)))
    if not results:
        raise SystemExit("No pages were processed.")

    cleaned, printed = clean_pages(results, top_frac=opt.header_frac, bottom_frac=opt.footer_frac,
                                   min_repeat=opt.min_repeat, log=log)
    book = build_book(
        cleaned, printed,
        book_id=opt.book_id or opt.input.stem,
        title=opt.title,
        language=opt.language,
        total_pages=total,
        page_image_pattern="pages/page_{page:04d}.jpg" if opt.render_pages else None,
    )
    target = opt.output.with_name(opt.output.stem + ".partial.json") if interrupted else opt.output
    _atomic_write_json(target, book)

    n_blocks = len(book["blocks"])
    log(f"[done] {len(results)} pages → {n_blocks} blocks → {target}")
    if opt.render_pages:
        log(f"[done] page images in {pages_dir}")
    return book

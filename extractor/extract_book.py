#!/usr/bin/env python3
"""Convert a scanned PDF book into book.json for the Flutter reader.

Examples
--------
    python extract_book.py --input book.pdf --output ./out/book.json --lang ara+eng --render-pages
    python extract_book.py --input book.pdf --output ./out/book.json --first-page 1 --last-page 20
    python extract_book.py --input already_ocrd.pdf --output ./out/book.json --engine pdftext

Interrupt any time with Ctrl+C: a book.partial.json is written, and running
the same command again resumes from where it stopped.
"""
import argparse
import sys
from pathlib import Path

from book_extractor.pipeline import Options, run


def parse_args(argv=None):
    ap = argparse.ArgumentParser(description="Scanned PDF → book.json (Arabic/English OCR)")
    ap.add_argument("--input", "-i", required=True, type=Path, help="scanned PDF file")
    ap.add_argument("--output", "-o", default=Path("out/book.json"), type=Path, help="output book.json path")
    ap.add_argument("--lang", default="ara+eng", help="Tesseract languages, e.g. ara, eng, ara+eng")
    ap.add_argument("--engine", default="tesseract", choices=["tesseract", "surya", "pdftext", "auto"],
                    help="tesseract = OCR images (fast); surya = neural OCR, more accurate for Arabic (pip install surya-ocr); pdftext = use existing text layer; auto = text layer if present else OCR")
    ap.add_argument("--dpi", type=int, default=300, help="OCR render resolution (300 recommended)")
    ap.add_argument("--psm", type=int, default=3, help="Tesseract page segmentation mode (3 = auto, 4 = single column)")
    ap.add_argument("--first-page", type=int, default=1)
    ap.add_argument("--last-page", type=int, default=None)
    ap.add_argument("--batch-size", type=int, default=20, help="pages per batch (memory control)")
    ap.add_argument("--render-pages", action="store_true", help="also save page JPEGs for 'Original Page Peek'")
    ap.add_argument("--pages-dir", type=Path, default=None, help="where to save page images (default: <output dir>/pages)")
    ap.add_argument("--page-dpi", type=int, default=150, help="page image resolution")
    ap.add_argument("--page-quality", type=int, default=80, help="page image JPEG quality")
    ap.add_argument("--book-id", default=None, help="unique id (default: PDF file name)")
    ap.add_argument("--title", default=None, help="book title (default: first heading found)")
    ap.add_argument("--language", default=None, choices=["ar", "en"], help="force book language")
    ap.add_argument("--min-repeat", type=int, default=3, help="a margin line repeated on >= N pages is a running header/footer")
    ap.add_argument("--header-frac", type=float, default=0.08, help="top band height (fraction of page)")
    ap.add_argument("--footer-frac", type=float, default=0.08, help="bottom band height (fraction of page)")
    ap.add_argument("--tesseract-cmd", default=None,
                    help=r"full path to tesseract.exe if it is not on PATH (Windows), e.g. C:\Program Files\Tesseract-OCR\tesseract.exe")
    ap.add_argument("--no-resume", action="store_true", help="ignore cached pages and redo everything")
    return ap.parse_args(argv)


def _auto_find_tesseract_windows():
    """On Windows, use the default install location if tesseract isn't on PATH."""
    import os
    import shutil
    if os.name != "nt" or shutil.which("tesseract"):
        return
    for cand in (r"C:\Program Files\Tesseract-OCR\tesseract.exe",
                 r"C:\Program Files (x86)\Tesseract-OCR\tesseract.exe"):
        if os.path.exists(cand):
            import pytesseract
            pytesseract.pytesseract.tesseract_cmd = cand
            return


def main(argv=None):
    a = parse_args(argv)
    if a.tesseract_cmd:
        import pytesseract
        pytesseract.pytesseract.tesseract_cmd = a.tesseract_cmd
    else:
        _auto_find_tesseract_windows()
    opt = Options(
        input=a.input, output=a.output, lang=a.lang, engine=a.engine, dpi=a.dpi, psm=a.psm,
        first_page=a.first_page, last_page=a.last_page, batch_size=a.batch_size,
        render_pages=a.render_pages, pages_dir=a.pages_dir, page_dpi=a.page_dpi,
        page_quality=a.page_quality, book_id=a.book_id, title=a.title, language=a.language,
        min_repeat=a.min_repeat, header_frac=a.header_frac, footer_frac=a.footer_frac,
        resume=not a.no_resume,
    )
    run(opt, log=lambda m: print(m, flush=True))


if __name__ == "__main__":
    sys.exit(main())

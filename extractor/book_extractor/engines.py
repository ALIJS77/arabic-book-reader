"""OCR engines.

Every engine turns ONE PDF page into a PageResult (lines + coordinates).
To add a new engine (Surya, Marker, a cloud OCR API...), subclass
`OcrEngine`, implement `process_page`, and register it in `ENGINES`.
"""
from __future__ import annotations

import io
import shutil
from abc import ABC, abstractmethod
from collections import OrderedDict

import pymupdf
from PIL import Image, ImageOps

from .models import Line, PageResult


class OcrEngine(ABC):
    name = "base"

    def __init__(self, lang: str = "ara+eng", dpi: int = 300, psm: int = 3):
        self.lang = lang
        self.dpi = dpi
        self.psm = psm

    @abstractmethod
    def process_page(self, page: "pymupdf.Page", page_no: int) -> PageResult:
        ...


def render_page_image(page: "pymupdf.Page", dpi: int, grayscale: bool = True) -> Image.Image:
    """Rasterise one PDF page into a Pillow image (memory is freed per page)."""
    cs = pymupdf.csGRAY if grayscale else pymupdf.csRGB
    pix = page.get_pixmap(dpi=dpi, colorspace=cs, alpha=False)
    img = Image.open(io.BytesIO(pix.tobytes("png")))
    img.load()
    del pix
    return img


class TesseractEngine(OcrEngine):
    """Tesseract via pytesseract. Works offline; good Arabic + English support."""
    name = "tesseract"

    def __init__(self, *args, **kwargs):
        super().__init__(*args, **kwargs)
        import pytesseract  # imported lazily so other engines don't need it
        self._tess = pytesseract
        cmd = getattr(pytesseract.pytesseract, "tesseract_cmd", "tesseract")
        if not shutil.which(cmd):
            raise RuntimeError(
                "Tesseract is not installed or not on PATH. See README_AR.md (تثبيت Tesseract)."
            )
        available = set(pytesseract.get_languages(config=""))
        missing = [l for l in self.lang.split("+") if l not in available]
        if missing:
            raise RuntimeError(
                f"Tesseract language data missing: {missing}. Installed: {sorted(available)}"
            )

    def process_page(self, page, page_no):
        img = render_page_image(page, self.dpi)
        img = ImageOps.autocontrast(img)
        data = self._tess.image_to_data(
            img,
            lang=self.lang,
            config=f"--psm {self.psm} -c preserve_interword_spaces=1",
            output_type=self._tess.Output.DICT,
        )
        width, height = img.size
        del img

        # Group words → lines, keyed by (block, paragraph, line).
        groups: "OrderedDict[tuple, dict]" = OrderedDict()
        n = len(data["text"])
        for i in range(n):
            word = (data["text"][i] or "").strip()
            if not word:
                continue
            try:
                conf = float(data["conf"][i])
            except (TypeError, ValueError):
                conf = -1
            if conf < 0:
                continue
            key = (data["block_num"][i], data["par_num"][i], data["line_num"][i])
            x, y, w, h = data["left"][i], data["top"][i], data["width"][i], data["height"][i]
            g = groups.get(key)
            if g is None:
                g = groups[key] = {"words": [], "confs": [], "x0": x, "y0": y, "x1": x + w, "y1": y + h}
            g["words"].append(word)
            g["confs"].append(conf)
            g["x0"] = min(g["x0"], x)
            g["y0"] = min(g["y0"], y)
            g["x1"] = max(g["x1"], x + w)
            g["y1"] = max(g["y1"], y + h)

        lines = []
        for (b, p, _l), g in groups.items():
            text = " ".join(g["words"]).strip()
            if not text:
                continue
            lines.append(Line(
                text=text, x0=g["x0"], y0=g["y0"], x1=g["x1"], y1=g["y1"],
                block_no=b, par_no=p, conf=sum(g["confs"]) / len(g["confs"]),
            ))
        return PageResult(page=page_no, width=width, height=height, lines=lines)


class PdfTextEngine(OcrEngine):
    """Uses the PDF's existing text layer (no OCR).

    Useful for PDFs that were already OCR'd (e.g. with OCRmyPDF) or that are
    born-digital. Very fast.
    """
    name = "pdftext"

    def process_page(self, page, page_no):
        d = page.get_text("dict", sort=True)
        lines = []
        for b_idx, block in enumerate(d.get("blocks", [])):
            if block.get("type") != 0:
                continue
            for ln in block.get("lines", []):
                text = "".join(span.get("text", "") for span in ln.get("spans", [])).strip()
                if not text:
                    continue
                x0, y0, x1, y1 = ln["bbox"]
                lines.append(Line(text=text, x0=x0, y0=y0, x1=x1, y1=y1, block_no=b_idx, par_no=0))
        return PageResult(page=page_no, width=page.rect.width, height=page.rect.height, lines=lines)


class AutoEngine(OcrEngine):
    """Uses the PDF text layer when a page has one, otherwise Tesseract."""
    name = "auto"

    def __init__(self, *args, **kwargs):
        super().__init__(*args, **kwargs)
        self._text = PdfTextEngine(*args, **kwargs)
        self._ocr = None
        self._args, self._kwargs = args, kwargs

    def process_page(self, page, page_no):
        res = self._text.process_page(page, page_no)
        chars = sum(len(l.text) for l in res.lines)
        if chars >= 40:
            return res
        if self._ocr is None:
            self._ocr = TesseractEngine(*self._args, **self._kwargs)
        return self._ocr.process_page(page, page_no)


class SuryaEngine(OcrEngine):
    """Surya OCR (https://github.com/datalab-to/surya) — neural OCR, usually
    noticeably better than Tesseract on Arabic (diacritics, old print).

    Optional: `pip install surya-ocr` (pulls PyTorch; a GPU helps a lot, CPU
    works but is slow). Models download automatically on first run.
    Supports both the older and newer Surya Python APIs.
    """
    name = "surya"

    def __init__(self, *args, **kwargs):
        super().__init__(*args, **kwargs)
        try:
            from surya.detection import DetectionPredictor
            from surya.recognition import RecognitionPredictor
        except ImportError as e:
            raise RuntimeError("Surya is not installed. Run: pip install surya-ocr") from e
        self._det = DetectionPredictor()
        try:  # newer Surya (>= 0.14): recognition needs a FoundationPredictor
            from surya.foundation import FoundationPredictor
            self._rec = RecognitionPredictor(FoundationPredictor())
        except ImportError:
            self._rec = RecognitionPredictor()
        # Older Surya needs explicit language codes.
        self._langs = [{"ara": "ar", "eng": "en"}.get(l, l) for l in self.lang.split("+")]

    def _recognize(self, img):
        try:
            return self._rec([img], det_predictor=self._det)[0]
        except TypeError:
            return self._rec([img], [self._langs], det_predictor=self._det)[0]

    def process_page(self, page, page_no):
        img = render_page_image(page, min(self.dpi, 200), grayscale=False).convert("RGB")
        width, height = img.size
        result = self._recognize(img)
        del img
        lines = []
        for i, tl in enumerate(getattr(result, "text_lines", []) or []):
            text = (getattr(tl, "text", "") or "").strip()
            if not text:
                continue
            x0, y0, x1, y1 = tl.bbox
            conf = float(getattr(tl, "confidence", 1.0) or 0) * 100
            # Surya gives no paragraph ids: every line is its own "paragraph";
            # structure.py re-joins lines into paragraphs by spacing/punctuation.
            lines.append(Line(text=text, x0=x0, y0=y0, x1=x1, y1=y1, block_no=0, par_no=i, conf=conf))
        lines.sort(key=lambda l: (round(l.y0 / 8), -l.x1))  # top→bottom, right→left
        return PageResult(page=page_no, width=width, height=height, lines=lines)


ENGINES = {
    SuryaEngine.name: SuryaEngine,
    TesseractEngine.name: TesseractEngine,
    PdfTextEngine.name: PdfTextEngine,
    AutoEngine.name: AutoEngine,
}


def make_engine(name: str, **kwargs) -> OcrEngine:
    try:
        cls = ENGINES[name]
    except KeyError:
        raise SystemExit(f"Unknown engine '{name}'. Choose from: {', '.join(ENGINES)}")
    return cls(**kwargs)

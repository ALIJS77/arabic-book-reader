"""Plain data classes shared by every stage of the pipeline."""
from __future__ import annotations

from dataclasses import dataclass, field, asdict
from typing import List


@dataclass
class Line:
    """One OCR'd line of text with its position on the page (pixels)."""
    text: str
    x0: float
    y0: float
    x1: float
    y1: float
    block_no: int = 0      # layout block id from the engine
    par_no: int = 0        # paragraph id inside the block
    conf: float = 100.0    # mean word confidence (0-100)

    @property
    def height(self) -> float:
        return max(1.0, self.y1 - self.y0)

    def to_dict(self) -> dict:
        return asdict(self)

    @staticmethod
    def from_dict(d: dict) -> "Line":
        return Line(**d)


@dataclass
class PageResult:
    """Raw engine output for one page, cached to disk so runs can resume."""
    page: int                  # 1-indexed PDF page number
    width: float
    height: float
    lines: List[Line] = field(default_factory=list)

    def to_dict(self) -> dict:
        return {
            "page": self.page,
            "width": self.width,
            "height": self.height,
            "lines": [l.to_dict() for l in self.lines],
        }

    @staticmethod
    def from_dict(d: dict) -> "PageResult":
        return PageResult(
            page=d["page"],
            width=d["width"],
            height=d["height"],
            lines=[Line.from_dict(x) for x in d.get("lines", [])],
        )

# Task: Build "Arabic PDF Reader": Flutter (Dart) UI + Rust core

You are building a phone app (Android first, iOS later). It opens Arabic PDF books and shows
their text as reflowable text that the reader can enlarge and shrink.

The owner's requirement is that **the words, and above all the Quranic verses, must be exactly
what is in the PDF.** Every letter and every mark must match, and nothing may be invented,
"repaired", or dropped. An earlier attempt failed: it produced non-Arabic letters and
meaningless text. Section 2 explains exactly why, because the causes were measured on a real
file.

This folder contains:
- `corpus/word2010_alhadi.pdf`: the owner's real sample, a 22-page book exported from
  MS Word 2010 by Acrobat PDFMaker 9, using the Times New Roman font.
- `corpus/word2010_alhadi.UNVERIFIED.txt`: the output of the reference prototype. It is a
  candidate ground truth. The owner has NOT verified it yet. Ask the owner to check it page by
  page against the PDF before you treat it as ground truth.
- `reference/prototype_extract.py`: a Python + PyMuPDF prototype that already extracts this
  file correctly, except for the gaps listed in its header. Port its logic; do not ship it.
- The old failed project lives at `C:\Users\ALI_j\OneDrive\Desktop\arabic-book-reader`.
  Section 9 lists what to reuse from it and what to avoid.

---

## 0. The non-negotiable rule

The app must NEVER show altered, garbled, reordered, guessed, or "auto-corrected" text as if it
were the book's text.

Every page ends in exactly one of three states, and the app shows that state to the reader:
- `EXACT`: every drawn glyph on the page was accounted for (see the invariant in 3.6), and every
  check in section 4 passed.
- `EXACT_WITH_NOTES`: same as `EXACT`, but with informational notes. Example: "this verse's
  spelling differs from the Mushaf in 3 places".
- `ORIGINAL_IMAGE`: the text could not be proven exact, so show the rendered page image
  (zoomable) with a clear notice. Never show doubtful text instead.

If you are unsure, fall back to the image. A missing feature is acceptable. Silently wrong text
is not.

---

## 1. Stack

- Flutter (latest stable) for the UI.
- A Rust core, bridged with `flutter_rust_bridge` v2.
- Rendering: PDFium through the `pdfium-render` crate, with prebuilt binaries from
  bblanchon/pdfium-binaries for Android arm64-v8a, armeabi-v7a, and x86_64.
- Text extraction: see 3.1. This is the most important design decision.
- Local cache: SQLite, keyed by the file's SHA-256, the page index, and the pipeline version.
- Heavy work runs off the UI thread and streams progress for each page.
- Do not use MuPDF unless you first warn the owner about its AGPL license.

## 2. What actually breaks Arabic PDFs (measured on the sample file)

Every item below was observed in `corpus/word2010_alhadi.pdf`, and each one is a required test
case.

1. **Wrong `/ActualText`.** Word wrote 18 `/Span <</ActualText …>> BDC … EMC` blocks into the
   file, and every one of them is wrong: they hold reversed presentation-form strings. Example:
   the glyphs «الحمد لله» carry `ActualText = "ﻠہ ﺪﻤﺤ"`.
   Any extractor that honors ActualText (PDFium's text page does, and so do pdftotext and most
   libraries) outputs «حمد ہلل», loses words, and starts page 15 with «ا الكرامات» instead
   of «وما الكرامات».
   → **Ignore ActualText.** Read the drawn glyphs and their ToUnicode values.
2. **The «لله» ligature glyph.** Times New Roman draws «لله» as ONE glyph (gid 895). Its
   ToUnicode maps it to a single «ﻟ» (U+FEDF). It is about 3 times wider than the normal
   initial-lam glyph (gid 991) that maps to the same code point.
   → Use a font ligature table keyed by font name, gid, and a hash of the glyph outline:
   `TimesNewRoman/895 → «لله»`.
   → Generic guard: if a glyph maps to one letter but is more than 2× wider than the other glyphs
   in the same font that map to the same letter, treat it as an unknown ligature. The page
   becomes `ORIGINAL_IMAGE` until someone adds a verified table entry.
3. **Visual-order glyph stream.** Word draws every line from left to right in the content
   stream. Logical order must be rebuilt from geometry: in RTL runs, sort by x descending. Digit
   and Latin runs stay left to right, for example «23», «(ج 50 ، ص 120 )», and
   «http://www.alkadhum.org».
   Some libraries, such as MuPDF's dict output, silently reverse the text for you. Do not rely
   on that.
4. **Zero-width marks.** Every haraka and tanween glyph has a zero-width box located at the
   LEFT edge of the base glyph it belongs to. Attach each mark to the base glyph whose `x0`
   equals the mark's x, on the nearest baseline. Keep the stream order when several marks sit
   on the same base.
   A line-final mark, such as the tanween of «أحياناً» or the sukun of «مِمَّنْ», is drawn at
   the START of the line's stream. Sorting by position, or reading in stream order, moves it to
   the wrong line or word. This is exactly what produced the old project's "orphan marks" and
   the scrambled verses.
5. **Presentation forms everywhere.** All letters are stored as U+FE70–U+FEFC, lam-alef as
   U+FEF5–U+FEFC, and shadda+haraka as the isolated ligatures U+FC5E–U+FC63.
   Map them with an explicit, committed table. Watch out: NFKC turns U+FC60 into
   `SPACE + FATHA + SHADDA`. The table must produce `SHADDA + FATHA` with no space. This order
   is what the prototype emits; confirm it against the owner's verified text.
6. **Mirrored brackets.** In RTL runs, the stored bracket characters are the visual glyphs: the
   stored `}` is the logical `{`, and the stored `)` is the logical `(`. Mirror them inside RTL
   runs only.
7. **Tatweel is content.** The book writes «اللـه» with U+0640. Keep it.

## 3. Extraction pipeline (Rust)

### 3.1 The glyph source (decide this with a test, not by assumption)

You need, for every glyph drawn on the page: its font, gid, ToUnicode value, advance width,
bbox, and baseline, all in content-stream order, with ActualText ignored.

- Option A: PDFium through `pdfium-render`. The old app read text through PDFium (pdfrx) and
  got «ہلل», which is evidence that FPDFText applies ActualText and so fails item 1. Use it
  only if you can prove that you get raw glyph values without ActualText.
- Option B (expected): your own content-stream glyph walker in Rust (for example on `lopdf`).
  It must interpret `BT/ET`, `Tf`, `Tm`, `Td`, `TD`, `T*`, `TL`, `Tc`, `Tw`, `Tz`, `Ts`,
  `Tj`, `TJ`, `'`, `"`, `cm`, `q`/`Q`, and Form XObjects. It must support Type0/Identity-H
  fonts with `/W` widths and simple TrueType fonts with WinAnsi encoding and widths.
  PDFium is still used for rendering.
- **Acceptance test that decides between them:** page 1 must contain
  «الحمد لله رب العالمين», and page 15 must start with «وما الكرامات».

### 3.2 Text-layer sanity check (per font, per page)

The page becomes `ORIGINAL_IMAGE` if any of these hold:
- any glyph has no Unicode value, or the text contains U+FFFD or control characters;
- the text contains Private Use Area characters (Mushaf glyph fonts such as QCF);
- Latin-1 junk appears in an Arabic font (a legacy codepage font);
- an unknown wide-glyph ligature is found (2.2).

### 3.3 Mark attachment

Implement 2.4. A mark with no base inside a small tolerance makes the page `ORIGINAL_IMAGE`.
Never delete a mark, and never guess where it goes.

### 3.4 Lines, order, and spacing

- Cluster base glyphs into lines by baseline.
- Within a line, rebuild logical order (2.3) and run the Unicode bidi rules for digit and
  Latin runs.
- Mirror brackets inside RTL runs (2.6).
- Take spaces from the space glyphs in the stream. Do not invent spaces from gaps unless no
  space glyph exists.
- Known gap in the prototype: «( 248 )» comes out as «(248 )». Spaces next to digit runs
  must be preserved; add a test for it.
- Whitespace policy: collapse runs of spaces to a single space. Document this as the only
  whitespace normalization.

### 3.5 Normalization: the only allowed transformations on displayed text

1. Presentation forms → base letters (2.5), using the committed table, with every code point
   unit-tested.
2. Verified font-ligature glyphs → their letters (2.2).
3. Bracket mirroring in RTL runs (2.6).
4. Collapsing whitespace runs.

Everything else is FORBIDDEN:
- NFC, NFD, NFKC, or NFKD on the whole text;
- dictionary or spell correction, LLM correction, "fixing" «لا» into «ال»;
- deleting "orphan" marks, adding or removing tatweel, adding or removing tashkeel;
- OCR on pages that have a valid text layer;
- naive string reversal.

### 3.6 The glyph-accounting invariant (the core of the guarantee)

Every glyph drawn on the page must map to exactly one position in the output, and every output
character must come from exactly one glyph (or from a table expansion of one glyph). Record
this mapping and assert it.

If any glyph is dropped, duplicated, or unaccounted for, the page becomes `ORIGINAL_IMAGE`.
Keep the mapping so that tapping a word in the text can highlight it on the page image.

## 4. Validation

### 4.1 Structural checks

After normalization, the page must have:
- no presentation forms;
- no U+06C1, U+06C3, U+06CC, or U+06A9 (the Urdu or Persian lookalikes that indicate a broken
  map) unless the font table says they are genuine;
- no word that starts with a mark;
- no Private Use Area characters;
- the same mark count in the output as in the glyph count.

### 4.2 Quran detection: identify and inform, never replace by default

Bundle the Tanzil text that is already in the old project (see section 9). Keep it verbatim and
keep its NOTICE file.

Detect verses by matching a skeleton key that is used for matching only: remove marks, unify
alef, hamza, and ya forms, and remove tatweel. The «{ … } (سورة/رقم)» citations in the book
give strong hints.

**Default display is the PDF's own text, exactly.** The book spells verses its own way, which
the Tanzil Mushaf does not. Examples: «فَلَوْلاَ» versus «فَلَوْلَا», «اُولُواْ» versus «أُولُو»,
and «حَرَجاً» versus «حَرَجًا». Replacing the book's text with the Mushaf would change the book.

For each detected verse, show a badge such as «هود ١١٦». Tapping it shows the Mushaf text and a
letter-level diff. A setting labeled «اعرض الآيات بنص المصحف» may switch the display to the
Mushaf text. It is off by default, and every verse it replaces is clearly marked.

If the reference in the book's citation disagrees with the matched verse, add a note. Do not
change anything.

### 4.3 Reasons for every page state

Every page records its state and the reasons for it. A «لماذا؟» sheet shows them.

## 5. The Rust ↔ Dart API

- `open_document(path) -> DocInfo { id, page_count, sha256 }`
- `extract_page(doc, i) -> PageResult { state, lines: [Line { text, glyph_map, verse_refs }], notes: [String] }`
- `render_page(doc, i, width_px) -> image bytes` (tiled rendering for deep zoom)
- `extract_all(doc) -> Stream<Progress>`

Add a test that round-trips arbitrary Arabic strings through the bridge byte for byte.

## 6. Flutter UI

- The whole app is RTL.
- Fonts: Amiri (already in the old project, OFL licensed) for the body text, and Amiri Quran or
  KFGQPC Uthmanic for Mushaf view mode. Add a test that renders every character the app can
  output and fails if any glyph is missing (shows as a box).
- Rendering rules:
  - Never set `letterSpacing` on Arabic text.
  - Never split a `TextSpan` inside a word.
  - Use a line height of about 2.0, adjustable, so marks do not clip.
- Zoom is the main feature. The text reflows at font sizes from 12 to 72. Control it with a
  slider, a pinch gesture, and +/- buttons. Save the size for each book. Paragraph lines must
  re-flow, so join the PDF's hard line breaks inside a paragraph while keeping paragraph breaks.
  The paragraph-detection rule must be deterministic and tested.
- Every page has a «الصفحة الأصلية» toggle with pinch-zoom on the rendered image, and a
  side-by-side mode.
- Also: the page-state badge, search (using the skeleton key internally, with the match
  highlighted in the displayed text), copy, bookmarks, resuming from the last position, and
  light, sepia, and dark themes.
- Scanned PDFs, which have no text layer, show the original image only, with a notice. OCR is
  out of scope for version 1.

## 7. Tests (CI fails on any difference)

- **Golden test:** `corpus/word2010_alhadi.pdf` must equal the owner-verified `.txt` byte for
  byte, page by page.
- **Named assertions on that file:**
  - page 1 contains «الحمد لله رب العالمين»;
  - page 1 contains «أفكر في نفسي أحياناً :»;
  - page 2 contains «{ فَلَوْلاَ كَانَ مِنَ الْقُرُونِ»;
  - page 2 contains «مِمَّنْ» at the end of its line;
  - page 15 starts with «وما الكرامات»;
  - page 11 contains «نذر لله إنّ»;
  - «http://www.alkadhum.org» comes out left to right;
  - the output contains no U+06C1 and no presentation forms.
- **Synthetic PDFs:** generate small PDFs (for example with a script that uses Word-like
  visual-order emission) covering mixed Arabic, digits, and English; brackets; line-final
  marks; and lam-alef with marks. Each must reconstruct to its source string exactly.
- **Unit tests:** the full presentation-forms table, the U+FC5E–U+FC63 order, mark attachment,
  the glyph-accounting invariant, and an unknown wide ligature leading to `ORIGINAL_IMAGE`.
- **Quran tests:** all 6,236 verses match themselves, the matcher produces no false positives
  on non-Quranic text, and the book's verses in the sample are detected with the right
  references (هود 116, الحديد 25, الجمعة 2, النساء 65, and so on).
- When the owner provides more PDFs, add them to the corpus. Ask the owner to verify each ground
  truth; never invent one.

## 8. Build order: report back after each phase

1. Rust library plus a CLI: `pdfar extract file.pdf --page N --json` and
   `pdfar render file.pdf --page N`.
2. Make every section 7 test pass on the sample. Show the page-by-page diff results.
3. The `flutter_rust_bridge` API.
4. The Flutter UI.
5. An APK build on GitHub Actions. The owner installs from their phone.

## 9. The old project: reuse versus avoid

Reuse, after reading each file:
- `reader_app/assets/quran/quran_simple.txt` and its `NOTICE.txt` (Tanzil, CC BY 3.0, verbatim);
- `reader_app/assets/fonts/Amiri-*.ttf` and `OFL.txt`;
- the idea behind `.github/workflows/build-apk.yml` (building the APK on GitHub and publishing
  it to Releases), but not its Tesseract download steps;
- UI ideas: the original-page viewer, bookmarks, themes, and reading-position memory.

Avoid. These are the causes of the old project's wrong text:
- `services/text_repair.dart`: it deletes "orphan" marks, guesses «لا»→«ال» from a
  dictionary, and patches «ہلل» with regexes.
- `services/word_check.dart`, `learning_store.dart`, and `deep_check.dart`: auto-correction
  from a dictionary or from learning.
- `pdf_converter.dart`: OCR and the text-layer path through pdfrx/PDFium, which honors the
  broken ActualText.
- `ci/signing.keystore`: do not copy a keystore into the repository. Use GitHub secrets.

## 10. Final report to the owner

- How to install the APK.
- The test table for each corpus file.
- An honest list of limitations. Examples: scanned PDFs show the image only, and an unknown
  ligature font sends the page to the image view.

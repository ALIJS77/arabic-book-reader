//! pdfar: exact Arabic text from PDF glyphs.
//!
//! Every page ends in one of three states:
//!   EXACT             – every drawn glyph accounted for, every check passed;
//!   EXACT_WITH_NOTES  – exact, with informational notes (e.g. a verse spelled
//!                       differently from the Mushaf);
//!   ORIGINAL_IMAGE    – the text could not be proven exact: the app shows the
//!                       page image instead. No doubtful text is ever returned.

pub mod layout;
pub mod normalize;
pub mod pdf;
pub mod presentation_table;
pub mod quran;
pub mod scan;

use serde::Serialize;
use sha2::{Digest, Sha256};
use std::ffi::{c_char, CStr, CString};

pub const PIPELINE_VERSION: u32 = 2;

#[derive(Debug, Clone, Serialize)]
pub struct ParagraphOut {
    pub text: String,
    pub first_line: usize,
    pub last_line: usize,
    pub verses: Vec<quran::VerseMatch>,
}

#[derive(Debug, Clone, Serialize)]
pub struct PageResult {
    /// 1-based page number.
    pub page: usize,
    pub state: &'static str,
    pub reasons: Vec<String>,
    pub notes: Vec<String>,
    /// The PDF's lines, exactly (empty when state is ORIGINAL_IMAGE).
    pub lines: Vec<String>,
    pub paragraphs: Vec<ParagraphOut>,
    pub width: f64,
    pub height: f64,
}

#[derive(Debug, Serialize)]
pub struct DocInfo {
    pub pipeline_version: u32,
    pub sha256: String,
    pub page_count: usize,
}

pub struct Document {
    pub pdf: pdf::Pdf,
    pub sha256: String,
    /// (font, code) of wide letter glyphs seen followed directly by a letter
    /// somewhere in the document: not isolated/final forms, so ligatures.
    contradicted: std::sync::OnceLock<std::collections::HashSet<(String, u32)>>,
}

impl Document {
    pub fn open(bytes: &[u8]) -> Result<Document, String> {
        let sha256 = Sha256::digest(bytes).iter().map(|b| format!("{b:02x}")).collect();
        Ok(Document { pdf: pdf::Pdf::load(bytes)?, sha256, contradicted: Default::default() })
    }

    pub fn info(&self) -> DocInfo {
        DocInfo { pipeline_version: PIPELINE_VERSION, sha256: self.sha256.clone(), page_count: self.pdf.pages.len() }
    }

    /// Wide glyphs that a letter follows directly (in reading order, i.e. on
    /// their left, touching) anywhere in the document. An isolated or final
    /// form ends a word, so such a glyph must be a ligature mapped to its
    /// first letter only (e.g. «لا» mapped to «ل»).
    fn contradicted(&self) -> &std::collections::HashSet<(String, u32)> {
        self.contradicted.get_or_init(|| {
            let mut out = std::collections::HashSet::new();
            for i in 0..self.pdf.pages.len() {
                let pg = self.pdf.page_glyphs(i);
                if !pg.glyphs.iter().any(|g| g.form_wide) {
                    continue;
                }
                // a letter a wide form could have joined to: not hamza (ء stands
                // alone inside words: «ملء»), not rotated text
                let is_letter = |h: &pdf::Glyph| {
                    !h.rotated
                        && h.text.as_deref().map_or(false, |t| {
                            t.chars().any(|c| (('\u{0620}'..='\u{064A}').contains(&c) && c != '\u{0621}') || (normalize::is_presentation_form(c) && c != '\u{FE80}'))
                        })
                };
                // stream order without zero-width marks; a space glyph stays and
                // so separates words even where letter spacing is very tight
                let seq: Vec<usize> = (0..pg.glyphs.len())
                    .filter(|&k| !pg.glyphs[k].text.as_deref().map_or(false, |t| !t.is_empty() && t.chars().all(normalize::is_mark)))
                    .collect();
                for (p, &k) in seq.iter().enumerate() {
                    let g = &pg.glyphs[k];
                    if !g.form_wide || g.rotated {
                        continue;
                    }
                    let key = (g.font.clone(), g.code);
                    if out.contains(&key) {
                        continue;
                    }
                    let s = g.size.max(1.0);
                    let neighbours = [p.checked_sub(1).map(|q| seq[q]), seq.get(p + 1).copied()];
                    let hit = neighbours.into_iter().flatten().map(|q| &pg.glyphs[q]).find(|h| {
                        is_letter(h)
                            && (h.y - g.y).abs() < 0.3 * s
                            && h.x0 < g.x0 - 0.05 * s
                            && h.x1 >= g.x0 - 0.08 * s
                            && h.x1 <= g.x0 + 0.2 * s
                    });
                    if let Some(h) = hit {
                        if std::env::var("PDFAR_DEBUG").is_ok() {
                            eprintln!("contradict p{} {} {} {:?} [{:.1},{:.1}] <- {:?} {} [{:.1},{:.1}] size {:.1}", i + 1, g.font, g.code, g.text, g.x0, g.x1, h.text, h.code, h.x0, h.x1, s);
                        }
                        out.insert(key);
                    }
                }
            }
            out
        })
    }

    /// `index` is 0-based.
    pub fn extract_page(&self, index: usize) -> PageResult {
        let mut glyphs = self.pdf.page_glyphs(index);
        if glyphs.glyphs.iter().any(|g| g.form_wide) {
            let bad = self.contradicted();
            let hits: Vec<(String, u32)> =
                glyphs.glyphs.iter().filter(|g| g.form_wide && bad.contains(&(g.font.clone(), g.code))).map(|g| (g.font.clone(), g.code)).collect();
            glyphs.suspicious_ligatures.extend(hits);
        }
        let lay = layout::layout(&glyphs);
        let mut reasons = lay.problems.clone();
        if lay.glyph_count == 0 && lay.image_count > 0 {
            reasons.push("صفحة مصوّرة (صورة بدون نص)".into());
        }
        let mut res = PageResult {
            page: index + 1,
            state: "EXACT",
            reasons: vec![],
            notes: vec![],
            lines: vec![],
            paragraphs: vec![],
            width: lay.width,
            height: lay.height,
        };
        if !reasons.is_empty() {
            res.state = "ORIGINAL_IMAGE";
            res.reasons = reasons;
            return res;
        }
        res.notes.extend(lay.notes.iter().cloned());
        if lay.image_count > 0 {
            res.notes.push("في الصفحة صور أو رسوم: اعرض الصفحة الأصلية لرؤيتها".into());
        }
        res.lines = lay.lines.iter().map(|l| l.text.clone()).collect();
        let paras = layout::paragraphs(&lay.lines);
        // Verses are searched in the whole page text, so a quotation that runs
        // over a paragraph break is still found; it belongs to the paragraph
        // where its opening bracket is.
        let mut starts = vec![];
        let mut joined = String::new();
        for p in &paras {
            if !joined.is_empty() {
                joined.push(' ');
            }
            starts.push(joined.chars().count());
            joined.push_str(&p.text);
        }
        let mut per_para: Vec<Vec<quran::VerseMatch>> = vec![vec![]; paras.len()];
        for (pos, v) in quran::find_verses_at(&joined) {
            let k = starts.iter().rposition(|s| *s <= pos).unwrap_or(0);
            let name = format!("{} {}{}", v.sura_name, v.aya_from, if v.aya_to != v.aya_from { format!("-{}", v.aya_to) } else { String::new() });
            if !v.letter_diffs.is_empty() {
                res.notes.push(format!("آية ({name}): {} موضع تختلف حروفه عن نص المصحف كما كُتب في الكتاب", v.letter_diffs.len()));
            }
            if v.citation_agrees == Some(false) {
                res.notes.push(format!("آية ({name}): الإحالة في الكتاب «{}» لا تطابق الآية", v.citation.clone().unwrap_or_default()));
            }
            per_para[k].push(v);
        }
        for (p, verses) in paras.into_iter().zip(per_para) {
            res.paragraphs.push(ParagraphOut { text: p.text, first_line: p.first_line, last_line: p.last_line, verses });
        }
        if !res.notes.is_empty() {
            res.state = "EXACT_WITH_NOTES";
        }
        res
    }
}

// ------------------------------------------------------------------ C ABI (dart:ffi)

fn to_c(s: String) -> *mut c_char {
    CString::new(s.replace('\0', "")).map(|c| c.into_raw()).unwrap_or(std::ptr::null_mut())
}

fn guard<F: FnOnce() -> String + std::panic::UnwindSafe>(f: F) -> *mut c_char {
    match std::panic::catch_unwind(f) {
        Ok(s) => to_c(s),
        Err(_) => to_c(r#"{"ok":false,"error":"internal error"}"#.into()),
    }
}

fn err_json(e: &str) -> String {
    serde_json::json!({"ok": false, "error": e}).to_string()
}

/// Opens a PDF file. Returns a handle (0 on failure; then call `pdfar_last_error`-free variant `pdfar_open_error`).
#[no_mangle]
pub extern "C" fn pdfar_open(path: *const c_char, error_out: *mut *mut c_char) -> *mut Document {
    let r = std::panic::catch_unwind(|| {
        let path = unsafe { CStr::from_ptr(path) }.to_str().map_err(|_| "مسار غير صالح".to_string())?;
        let bytes = std::fs::read(path).map_err(|e| format!("تعذّر قراءة الملف: {e}"))?;
        Document::open(&bytes)
    });
    match r {
        Ok(Ok(doc)) => Box::into_raw(Box::new(doc)),
        other => {
            if !error_out.is_null() {
                let msg = match other {
                    Ok(Err(e)) => e,
                    _ => "internal error".to_string(),
                };
                unsafe { *error_out = to_c(msg) };
            }
            std::ptr::null_mut()
        }
    }
}

/// JSON `DocInfo`.
#[no_mangle]
pub extern "C" fn pdfar_info(doc: *const Document) -> *mut c_char {
    if doc.is_null() {
        return to_c(err_json("null document"));
    }
    let d = unsafe { &*doc };
    guard(std::panic::AssertUnwindSafe(|| serde_json::to_string(&d.info()).unwrap()))
}

/// JSON `PageResult` for a 0-based page index.
#[no_mangle]
pub extern "C" fn pdfar_extract_page(doc: *const Document, index: u32) -> *mut c_char {
    if doc.is_null() {
        return to_c(err_json("null document"));
    }
    let d = unsafe { &*doc };
    guard(std::panic::AssertUnwindSafe(|| {
        if index as usize >= d.pdf.pages.len() {
            return err_json("page out of range");
        }
        serde_json::to_string(&d.extract_page(index as usize)).unwrap()
    }))
}

#[no_mangle]
pub extern "C" fn pdfar_close(doc: *mut Document) {
    if !doc.is_null() {
        drop(unsafe { Box::from_raw(doc) });
    }
}

#[no_mangle]
pub extern "C" fn pdfar_free(s: *mut c_char) {
    if !s.is_null() {
        drop(unsafe { CString::from_raw(s) });
    }
}

/// Returns its UTF-8 input unchanged (bridge round-trip test).
#[no_mangle]
pub extern "C" fn pdfar_echo(s: *const c_char) -> *mut c_char {
    let v = unsafe { CStr::from_ptr(s) }.to_bytes().to_vec();
    CString::new(v).unwrap().into_raw()
}

#[no_mangle]
pub extern "C" fn pdfar_pipeline_version() -> u32 {
    PIPELINE_VERSION
}

/// Verses in the OCR words of a page: JSON `[[text, confidence], …]` in, JSON
/// list of [`quran::Restored`] out.
#[no_mangle]
pub extern "C" fn pdfar_verses(words: *const c_char) -> *mut c_char {
    if words.is_null() {
        return to_c(err_json("null words"));
    }
    let s = unsafe { CStr::from_ptr(words) }.to_string_lossy().into_owned();
    guard(std::panic::AssertUnwindSafe(|| match serde_json::from_str::<Vec<(String, u32)>>(&s) {
        Ok(w) => serde_json::to_string(&quran::restore_verses(&w)).unwrap(),
        Err(e) => err_json(&e.to_string()),
    }))
}

/// Version of the scanned-page segmentation (cache key for strips).
pub const SCAN_VERSION: u32 = 12;

#[no_mangle]
pub extern "C" fn pdfar_scan_version() -> u32 {
    SCAN_VERSION
}

/// Segment a rendered scanned page into lines/words and write the word strip
/// as a grayscale PNG to `png_out`. `px` has `channels` bytes per pixel
/// (1 = gray, 4 = BGRA/RGBA, luminance-weighted) and `stride` bytes per row.
/// Returns the layout JSON, or `{"error": ...}`.
#[no_mangle]
pub extern "C" fn pdfar_segment(
    px: *const u8,
    width: u32,
    height: u32,
    stride: u32,
    channels: u32,
    png_out: *const c_char,
) -> *mut c_char {
    let res = std::panic::catch_unwind(|| -> Result<String, String> {
        if px.is_null() || png_out.is_null() || width == 0 || height == 0 {
            return Err("bad arguments".into());
        }
        let (w, h, st, ch) = (width as usize, height as usize, stride as usize, channels as usize);
        if !(ch == 1 || ch == 4) || st < w * ch {
            return Err("bad pixel format".into());
        }
        let src = unsafe { std::slice::from_raw_parts(px, st * h) };
        let mut gray = vec![0u8; w * h];
        for y in 0..h {
            let row = &src[y * st..y * st + w * ch];
            for x in 0..w {
                gray[y * w + x] = if ch == 1 {
                    row[x]
                } else {
                    let p = &row[x * 4..x * 4 + 4];
                    // BGRA or RGBA: use equal-ish weights so channel order does not matter much
                    ((p[0] as u32 * 3 + p[1] as u32 * 6 + p[2] as u32 * 3) / 12) as u8
                };
            }
        }
        let out = unsafe { CStr::from_ptr(png_out) }.to_str().map_err(|e| e.to_string())?.to_string();
        let (layout, sw, sh, strip) = scan::segment(&scan::Gray { w, h, px: &gray });
        scan::write_png(&out, sw, sh, &strip)?;
        serde_json::to_string(&layout).map_err(|e| e.to_string())
    });
    match res {
        Ok(Ok(s)) => to_c(s),
        Ok(Err(e)) => to_c(serde_json::json!({ "error": e }).to_string()),
        Err(_) => to_c(r#"{"error":"internal panic"}"#.to_string()),
    }
}

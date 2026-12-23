//! Content-stream glyph walker.
//!
//! Produces every glyph drawn on a page with its font, code, Unicode value
//! (from the font's ToUnicode map or its simple encoding), advance width and
//! position. Marked-content `/ActualText` is deliberately IGNORED: on real
//! Word-exported PDFs it is wrong (reversed presentation-form strings that
//! turn «الحمد لله» into «حمد ہلل»). Only the drawn glyphs are trusted.

use lopdf::content::Content;
use lopdf::{Dictionary, Document, Object, ObjectId};
use std::collections::HashMap;

#[derive(Debug, Clone)]
pub struct Glyph {
    /// Text the glyph stands for (None = the font gives no Unicode value).
    pub text: Option<String>,
    pub font: String,
    pub code: u32,
    /// Advance width in glyph-space units (1/1000 em).
    pub width_units: f64,
    /// Left/right edge of the advance box and the baseline, in page space (y up).
    pub x0: f64,
    pub x1: f64,
    pub y: f64,
    /// Effective font size on the page.
    pub size: f64,
    /// Text not drawn upright (rotated, skewed or mirrored).
    pub rotated: bool,
    /// Text render mode 3 (invisible: typical of OCR layers).
    pub invisible: bool,
    /// A wide form (isolated/final) of a four-form letter: trusted only if it is
    /// never followed directly by a letter anywhere in the document.
    pub form_wide: bool,
}

#[derive(Debug, Default)]
pub struct PageGlyphs {
    pub glyphs: Vec<Glyph>,
    /// Problems that make the page's text untrustworthy.
    pub problems: Vec<String>,
    pub image_count: usize,
    pub width: f64,
    pub height: f64,
    /// Codes (per font) that look like unknown ligature glyphs.
    pub suspicious_ligatures: Vec<(String, u32)>,
}

// ------------------------------------------------------------------ helpers
type M = [f64; 6];
const IDENTITY: M = [1.0, 0.0, 0.0, 1.0, 0.0, 0.0];

fn mul(a: &M, b: &M) -> M {
    [
        a[0] * b[0] + a[1] * b[2],
        a[0] * b[1] + a[1] * b[3],
        a[2] * b[0] + a[3] * b[2],
        a[2] * b[1] + a[3] * b[3],
        a[4] * b[0] + a[5] * b[2] + b[4],
        a[4] * b[1] + a[5] * b[3] + b[5],
    ]
}

fn resolve<'a>(doc: &'a Document, o: &'a Object) -> &'a Object {
    let mut cur = o;
    for _ in 0..16 {
        match cur {
            Object::Reference(id) => match doc.get_object(*id) {
                Ok(x) => cur = x,
                Err(_) => return &Object::Null,
            },
            _ => return cur,
        }
    }
    &Object::Null
}

fn num(o: &Object) -> Option<f64> {
    match o {
        Object::Integer(i) => Some(*i as f64),
        Object::Real(r) => Some(*r),
        _ => None,
    }
}

fn dget<'a>(doc: &'a Document, d: &'a Dictionary, key: &[u8]) -> Option<&'a Object> {
    d.get(key).ok().map(|o| resolve(doc, o))
}

fn as_dict<'a>(o: &'a Object) -> Option<&'a Dictionary> {
    match o {
        Object::Dictionary(d) => Some(d),
        Object::Stream(s) => Some(&s.dict),
        _ => None,
    }
}

fn name_of(o: Option<&Object>) -> Option<String> {
    match o {
        Some(Object::Name(n)) => Some(String::from_utf8_lossy(n).into_owned()),
        _ => None,
    }
}

fn stream_bytes(o: &Object) -> Option<Vec<u8>> {
    match o {
        Object::Stream(s) => s
            .decompressed_content()
            .ok()
            .or_else(|| if s.dict.get(b"Filter").is_err() { Some(s.content.clone()) } else { None }),
        _ => None,
    }
}

// ------------------------------------------------------------------ ToUnicode
fn utf16_hex_to_string(hex: &str) -> Option<String> {
    let bytes: Vec<u8> = (0..hex.len() / 2)
        .filter_map(|i| u8::from_str_radix(&hex[2 * i..2 * i + 2], 16).ok())
        .collect();
    if bytes.len() % 2 != 0 {
        return None;
    }
    let units: Vec<u16> = bytes.chunks(2).map(|c| u16::from_be_bytes([c[0], c[1]])).collect();
    String::from_utf16(&units).ok()
}

fn tokens(cmap: &str) -> Vec<String> {
    let mut out = Vec::new();
    let b: Vec<char> = cmap.chars().collect();
    let mut i = 0;
    while i < b.len() {
        let c = b[i];
        if c == '%' {
            while i < b.len() && b[i] != '\n' && b[i] != '\r' {
                i += 1;
            }
        } else if c == '<' && b.get(i + 1) == Some(&'<') {
            i += 2; // «<<» dictionary start
            continue;
        } else if c == '<' {
            let mut j = i + 1;
            while j < b.len() && b[j] != '>' {
                j += 1;
            }
            let hex: String = b[i + 1..j.min(b.len())].iter().filter(|c| c.is_ascii_hexdigit()).collect();
            out.push(format!("<{hex}>"));
            i = j + 1;
            continue;
        } else if c == '[' || c == ']' {
            out.push(c.to_string());
        } else if c == '>' {
            // stray '>' (end of a «>>» dictionary): skip
        } else if !c.is_whitespace() {
            let mut j = i;
            while j < b.len() && !b[j].is_whitespace() && !"<>[]%".contains(b[j]) {
                j += 1;
            }
            out.push(b[i..j].iter().collect());
            i = j;
            continue;
        }
        i += 1;
    }
    out
}

fn hexval(t: &str) -> Option<(u32, usize)> {
    let h = t.strip_prefix('<')?.strip_suffix('>')?;
    if h.is_empty() || h.len() > 8 {
        return None;
    }
    u32::from_str_radix(h, 16).ok().map(|v| (v, h.len()))
}

/// Parses a ToUnicode CMap (bfchar / bfrange).
pub fn parse_to_unicode(data: &[u8]) -> HashMap<u32, String> {
    let text = String::from_utf8_lossy(data);
    let t = tokens(&text);
    let mut map = HashMap::new();
    let mut i = 0;
    while i < t.len() {
        match t[i].as_str() {
            "beginbfchar" => {
                i += 1;
                while i + 1 < t.len() && t[i] != "endbfchar" {
                    if let (Some((code, _)), Some(dst)) = (hexval(&t[i]), t[i + 1].strip_prefix('<').and_then(|s| s.strip_suffix('>'))) {
                        if let Some(s) = utf16_hex_to_string(dst) {
                            map.insert(code, s);
                        }
                    }
                    i += 2;
                }
            }
            "beginbfrange" => {
                i += 1;
                while i + 2 < t.len() && t[i] != "endbfrange" {
                    let lo = hexval(&t[i]).map(|v| v.0);
                    let hi = hexval(&t[i + 1]).map(|v| v.0);
                    if t[i + 2] == "[" {
                        let mut j = i + 3;
                        let mut k = 0u32;
                        while j < t.len() && t[j] != "]" {
                            if let (Some(lo), Some(dst)) = (lo, t[j].strip_prefix('<').and_then(|s| s.strip_suffix('>'))) {
                                if let Some(s) = utf16_hex_to_string(dst) {
                                    map.insert(lo + k, s);
                                }
                            }
                            k += 1;
                            j += 1;
                        }
                        i = j + 1;
                    } else {
                        if let (Some(lo), Some(hi), Some(dst)) = (lo, hi, t[i + 2].strip_prefix('<').and_then(|s| s.strip_suffix('>'))) {
                            if hi >= lo && hi - lo < 65536 && dst.len() >= 4 && dst.len() % 4 == 0 {
                                let mut units: Vec<u16> = (0..dst.len() / 4)
                                    .filter_map(|q| u16::from_str_radix(&dst[4 * q..4 * q + 4], 16).ok())
                                    .collect();
                                for code in lo..=hi {
                                    if let Ok(s) = String::from_utf16(&units) {
                                        map.insert(code, s);
                                    }
                                    if let Some(last) = units.last_mut() {
                                        *last = last.wrapping_add(1);
                                    }
                                }
                            }
                        }
                        i += 3;
                    }
                }
            }
            _ => {}
        }
        i += 1;
    }
    map
}

// ------------------------------------------------------------------ fonts
#[derive(Debug, Clone)]
pub struct Font {
    pub name: String,
    pub two_byte: bool,
    pub widths: HashMap<u32, f64>,
    pub default_width: f64,
    pub to_unicode: HashMap<u32, String>,
    pub simple_encoding: Option<HashMap<u32, String>>,
    /// Problem that makes text drawn with this font untrustworthy.
    pub unsupported: Option<String>,
    /// Codes whose glyph is much wider than other glyphs with the same Unicode.
    pub wide_codes: HashMap<u32, f64>,
    /// Wide glyphs of four-form letters that are probably isolated/final forms.
    pub form_wide: std::collections::HashSet<u32>,
    /// Codes whose Unicode mapping contradicts other codes of the font.
    pub conflict_codes: std::collections::HashSet<u32>,
}

impl Font {
    pub fn width(&self, code: u32) -> f64 {
        *self.widths.get(&code).unwrap_or(&self.default_width)
    }
    pub fn unicode(&self, code: u32) -> Option<String> {
        if let Some(s) = self.to_unicode.get(&code) {
            return Some(s.clone());
        }
        self.simple_encoding.as_ref().and_then(|m| m.get(&code).cloned())
    }
}

/// Windows-1252 (WinAnsiEncoding) code → char.
fn win_ansi(code: u32) -> Option<char> {
    const HIGH: [u32; 32] = [
        0x20AC, 0, 0x201A, 0x0192, 0x201E, 0x2026, 0x2020, 0x2021, 0x02C6, 0x2030, 0x0160, 0x2039, 0x0152, 0, 0x017D, 0, 0,
        0x2018, 0x2019, 0x201C, 0x201D, 0x2022, 0x2013, 0x2014, 0x02DC, 0x2122, 0x0161, 0x203A, 0x0153, 0, 0x017E, 0x0178,
    ];
    match code {
        0x20..=0x7E | 0xA0..=0xFF => char::from_u32(code),
        0x80..=0x9F => match HIGH[(code - 0x80) as usize] {
            0 => None,
            u => char::from_u32(u),
        },
        _ => None,
    }
}

fn glyph_name_to_unicode(name: &str) -> Option<String> {
    let known: &[(&str, &str)] = &[
        ("space", " "), ("period", "."), ("comma", ","), ("colon", ":"), ("semicolon", ";"), ("hyphen", "-"),
        ("parenleft", "("), ("parenright", ")"), ("bracketleft", "["), ("bracketright", "]"), ("braceleft", "{"),
        ("braceright", "}"), ("slash", "/"), ("quotedbl", "\""), ("quotesingle", "'"), ("exclam", "!"),
        ("question", "?"), ("asterisk", "*"), ("plus", "+"), ("equal", "="), ("underscore", "_"), ("percent", "%"),
        ("zero", "0"), ("one", "1"), ("two", "2"), ("three", "3"), ("four", "4"), ("five", "5"), ("six", "6"),
        ("seven", "7"), ("eight", "8"), ("nine", "9"),
    ];
    if let Some((_, s)) = known.iter().find(|(n, _)| *n == name) {
        return Some(s.to_string());
    }
    if name.len() == 1 && name.chars().all(|c| c.is_ascii_alphabetic()) {
        return Some(name.to_string());
    }
    let hex = name.strip_prefix("uni").or_else(|| name.strip_prefix('u'))?;
    if hex.len() >= 4 && hex.len() % 4 == 0 && hex.chars().all(|c| c.is_ascii_hexdigit()) {
        let units: Vec<u16> = (0..hex.len() / 4).filter_map(|q| u16::from_str_radix(&hex[4 * q..4 * q + 4], 16).ok()).collect();
        return String::from_utf16(&units).ok();
    }
    None
}

/// Text spelled by a glyph name: "uni0644", "uFE90", "beh.fina" style suffixes
/// dropped, ligatures as "lam_lam_heh" or "uni06440644". None for generic names
/// ("glyph00123", "g12", "cid45") or names we cannot read.
fn glyph_name_text(name: &str) -> Option<String> {
    let base = name.split('.').next().unwrap_or("");
    if base.is_empty() {
        return None;
    }
    let lower = base.to_ascii_lowercase();
    for p in ["glyph", "gid", "cid", "index", "g"] {
        if let Some(rest) = lower.strip_prefix(p) {
            if !rest.is_empty() && rest.chars().all(|c| c.is_ascii_digit()) {
                return None;
            }
        }
    }
    let mut out = String::new();
    for part in base.split('_') {
        let t = glyph_name_to_unicode(part).or_else(|| arabic_glyph_name(part).map(|c| c.to_string()))?;
        out.push_str(&t);
    }
    if out.is_empty() { None } else { Some(out) }
}

/// Common Arabic glyph names used by font tools (AGL-like spellings).
fn arabic_glyph_name(n: &str) -> Option<char> {
    let t: &[(&str, char)] = &[
        ("alef", 'ا'), ("alif", 'ا'), ("beh", 'ب'), ("ba", 'ب'), ("teh", 'ت'), ("ta", 'ت'), ("theh", 'ث'), ("tha", 'ث'),
        ("jeem", 'ج'), ("jim", 'ج'), ("hah", 'ح'), ("ha", 'ح'), ("khah", 'خ'), ("kha", 'خ'), ("dal", 'د'), ("thal", 'ذ'),
        ("reh", 'ر'), ("ra", 'ر'), ("zain", 'ز'), ("seen", 'س'), ("sin", 'س'), ("sheen", 'ش'), ("shin", 'ش'),
        ("sad", 'ص'), ("dad", 'ض'), ("tah", 'ط'), ("zah", 'ظ'), ("ain", 'ع'), ("ghain", 'غ'), ("feh", 'ف'), ("fa", 'ف'),
        ("qaf", 'ق'), ("kaf", 'ك'), ("lam", 'ل'), ("meem", 'م'), ("mim", 'م'), ("noon", 'ن'), ("nun", 'ن'),
        ("heh", 'ه'), ("waw", 'و'), ("yeh", 'ي'), ("ya", 'ي'), ("alefmaksura", 'ى'), ("tehmarbuta", 'ة'),
        ("hamza", 'ء'),
    ];
    let l = n.to_ascii_lowercase();
    let l = l.strip_prefix("arabic").unwrap_or(&l).trim_start_matches('-');
    t.iter().find(|(k, _)| *k == l).map(|(_, c)| *c)
}

/// The embedded font program of a PDF font, with its code -> glyph id map.
struct Embedded {
    bytes: Vec<u8>,
    cid_map: Option<Vec<u8>>, // CIDToGIDMap stream (Type0)
    two_byte: bool,
}

impl Embedded {
    fn load(doc: &Document, fd: &Dictionary, two_byte: bool) -> Option<Embedded> {
        let (fdesc, cid_map) = if two_byte {
            let desc = match dget(doc, fd, b"DescendantFonts") {
                Some(Object::Array(a)) if !a.is_empty() => as_dict(resolve(doc, &a[0]))?,
                _ => return None,
            };
            let cid_map = match dget(doc, desc, b"CIDToGIDMap") {
                Some(o @ Object::Stream(_)) => stream_bytes(o),
                _ => None,
            };
            (dget(doc, desc, b"FontDescriptor").and_then(as_dict)?, cid_map)
        } else {
            (dget(doc, fd, b"FontDescriptor").and_then(as_dict)?, None)
        };
        let bytes = dget(doc, fdesc, b"FontFile2").or_else(|| dget(doc, fdesc, b"FontFile3")).and_then(stream_bytes)?;
        Some(Embedded { bytes, cid_map, two_byte })
    }

    fn gid(&self, face: &ttf_parser::Face, code: u32) -> Option<ttf_parser::GlyphId> {
        self.gid_enc(face, code, None)
    }

    /// `enc`: a simple font's encoding (code -> character), for fonts whose
    /// only cmap is a Unicode one.
    fn gid_enc(&self, face: &ttf_parser::Face, code: u32, enc: Option<&HashMap<u32, String>>) -> Option<ttf_parser::GlyphId> {
        if self.two_byte {
            return Some(ttf_parser::GlyphId(match &self.cid_map {
                Some(m) => {
                    let b = m.get(2 * code as usize..2 * code as usize + 2)?;
                    u16::from_be_bytes([b[0], b[1]])
                }
                None => code as u16,
            }));
        }
        // simple TrueType: the (3,0) symbol or (1,0) Mac subtable maps codes directly
        let cmap = face.tables().cmap?;
        for st in cmap.subtables {
            let g = match (st.platform_id, st.encoding_id) {
                (ttf_parser::PlatformId::Windows, 0) => st.glyph_index(0xF000 + code).or_else(|| st.glyph_index(code)),
                (ttf_parser::PlatformId::Macintosh, 0) => st.glyph_index(code),
                _ => None,
            };
            if g.is_some() {
                return g;
            }
        }
        let ch = enc.and_then(|m| m.get(&code)).and_then(|t| t.chars().next())?;
        face.glyph_index(ch)
    }
}

/// Glyph names of the embedded font, by character code.
fn embedded_glyph_names(e: &Embedded, codes: &HashMap<u32, String>, enc: Option<&HashMap<u32, String>>) -> HashMap<u32, String> {
    let mut out = HashMap::new();
    let Ok(face) = ttf_parser::Face::parse(&e.bytes, 0) else { return out };
    for &code in codes.keys() {
        if let Some(n) = e.gid_enc(&face, code, enc).and_then(|g| face.glyph_name(g)) {
            out.insert(code, n.to_string());
        }
    }
    out
}

struct Pts(Vec<(f32, f32)>);
impl ttf_parser::OutlineBuilder for Pts {
    fn move_to(&mut self, x: f32, y: f32) {
        self.0.push((x, y));
    }
    fn line_to(&mut self, x: f32, y: f32) {
        self.0.push((x, y));
    }
    fn quad_to(&mut self, x1: f32, y1: f32, x: f32, y: f32) {
        self.0.push((x1, y1));
        self.0.push((x, y));
    }
    fn curve_to(&mut self, x1: f32, y1: f32, x2: f32, y2: f32, x: f32, y: f32) {
        self.0.push((x1, y1));
        self.0.push((x2, y2));
        self.0.push((x, y));
    }
    fn close(&mut self) {}
}

/// Which way a bracket glyph points, from its outline: -1 when its middle
/// sticks out to the left (the shape of "(", "[", "{", "<", left guillemet),
/// +1 when to the right.
fn bracket_side(face: &ttf_parser::Face, gid: ttf_parser::GlyphId) -> Option<i32> {
    let mut pts = Pts(vec![]);
    let bb = face.outline_glyph(gid, &mut pts)?;
    let (w, h) = ((bb.x_max - bb.x_min) as f32, (bb.y_max - bb.y_min) as f32);
    if w <= 0.0 || h <= 0.0 {
        return None;
    }
    let y = |f: f32| bb.y_min as f32 + f * h;
    let mid: Vec<f32> = pts.0.iter().filter(|p| p.1 >= y(0.4) && p.1 <= y(0.6)).map(|p| p.0).collect();
    let ends: Vec<f32> = pts.0.iter().filter(|p| p.1 < y(0.15) || p.1 > y(0.85)).map(|p| p.0).collect();
    if mid.is_empty() || ends.is_empty() {
        return None;
    }
    let min = |v: &Vec<f32>| v.iter().cloned().fold(f32::MAX, f32::min);
    let max = |v: &Vec<f32>| v.iter().cloned().fold(f32::MIN, f32::max);
    let left = min(&ends) - min(&mid); // > 0: the middle sticks out to the left
    let right = max(&mid) - max(&ends); // > 0: the middle sticks out to the right
    if left > 0.1 * w && left > right + 0.1 * w {
        Some(-1)
    } else if right > 0.1 * w && right > left + 0.1 * w {
        Some(1)
    } else {
        None
    }
}

fn strip_subset(name: &str) -> String {
    match name.find('+') {
        Some(6) if name[..6].chars().all(|c| c.is_ascii_uppercase()) => name[7..].to_string(),
        _ => name.to_string(),
    }
}

pub fn load_font(doc: &Document, fd: &Dictionary) -> Font {
    let subtype = name_of(dget(doc, fd, b"Subtype")).unwrap_or_default();
    let name = strip_subset(&name_of(dget(doc, fd, b"BaseFont")).unwrap_or_else(|| "?".into()));
    let to_unicode = dget(doc, fd, b"ToUnicode").and_then(stream_bytes).map(|b| parse_to_unicode(&b)).unwrap_or_default();
    let mut font = Font {
        name,
        two_byte: false,
        widths: HashMap::new(),
        default_width: 0.0,
        to_unicode,
        simple_encoding: None,
        unsupported: None,
        wide_codes: HashMap::new(),
        form_wide: Default::default(),
        conflict_codes: Default::default(),
    };
    if subtype == "Type0" {
        font.two_byte = true;
        let enc = name_of(dget(doc, fd, b"Encoding"));
        if enc.as_deref() != Some("Identity-H") {
            font.unsupported = Some(format!("خط بترميز غير مدعوم ({})", enc.unwrap_or_else(|| "CMap مضمّن".into())));
        }
        let desc = match dget(doc, fd, b"DescendantFonts") {
            Some(Object::Array(a)) if !a.is_empty() => as_dict(resolve(doc, &a[0])),
            _ => None,
        };
        font.default_width = 1000.0;
        if let Some(desc) = desc {
            if let Some(dw) = dget(doc, desc, b"DW").and_then(num) {
                font.default_width = dw;
            }
            if let Some(Object::Array(w)) = dget(doc, desc, b"W") {
                let w: Vec<&Object> = w.iter().map(|o| resolve(doc, o)).collect();
                let mut i = 0;
                while i < w.len() {
                    let Some(first) = num(w[i]) else { break };
                    match w.get(i + 1) {
                        Some(Object::Array(list)) => {
                            for (k, v) in list.iter().enumerate() {
                                if let Some(v) = num(resolve(doc, v)) {
                                    font.widths.insert(first as u32 + k as u32, v);
                                }
                            }
                            i += 2;
                        }
                        Some(o) => {
                            let (Some(last), Some(v)) = (num(o), w.get(i + 2).and_then(|x| num(x))) else { break };
                            for c in first as u32..=last as u32 {
                                font.widths.insert(c, v);
                            }
                            i += 3;
                        }
                        None => break,
                    }
                }
            }
        }
    } else {
        if subtype == "Type3" {
            font.unsupported = Some("خط من نوع Type3".into());
        }
        let first = dget(doc, fd, b"FirstChar").and_then(num).unwrap_or(0.0) as u32;
        if let Some(Object::Array(ws)) = dget(doc, fd, b"Widths") {
            for (k, v) in ws.iter().enumerate() {
                if let Some(v) = num(resolve(doc, v)) {
                    font.widths.insert(first + k as u32, v);
                }
            }
        }
        if let Some(desc) = dget(doc, fd, b"FontDescriptor").and_then(as_dict) {
            font.default_width = dget(doc, desc, b"MissingWidth").and_then(num).unwrap_or(0.0);
        }
        // Simple encoding (used only where ToUnicode has no entry).
        let mut enc: HashMap<u32, String> = HashMap::new();
        let base_latin = |enc: &mut HashMap<u32, String>| {
            for c in 0x20..=0xFF {
                if let Some(ch) = win_ansi(c) {
                    enc.insert(c, ch.to_string());
                }
            }
        };
        match dget(doc, fd, b"Encoding") {
            Some(Object::Name(n)) if n == b"WinAnsiEncoding" || n == b"StandardEncoding" => base_latin(&mut enc),
            Some(o @ Object::Dictionary(_)) => {
                let d = as_dict(o).unwrap();
                base_latin(&mut enc);
                if let Some(Object::Array(diffs)) = dget(doc, d, b"Differences") {
                    let mut code = 0u32;
                    for item in diffs.iter().map(|x| resolve(doc, x)) {
                        match item {
                            Object::Integer(n) => code = *n as u32,
                            Object::Name(gn) => {
                                match glyph_name_to_unicode(&String::from_utf8_lossy(gn)) {
                                    Some(s) => {
                                        enc.insert(code, s);
                                    }
                                    None => {
                                        enc.remove(&code);
                                    }
                                }
                                code += 1;
                            }
                            _ => {}
                        }
                    }
                }
            }
            None if subtype == "TrueType" || subtype == "Type1" => base_latin(&mut enc),
            _ => {}
        }
        font.simple_encoding = Some(enc);
    }
    // Wide-glyph guard: a ligature glyph (e.g. Times New Roman's «لله») may be
    // mapped to just its first letter. Arabic letters legitimately have narrow
    // (initial/medial) and wide (isolated/final) forms, so width alone is weak:
    //  1. if the embedded font names its glyphs (uFE90, lam_lam_heh, beh.fina),
    //     the name decides: same letter -> fine; letters spelled out -> that
    //     text is used (exact, from the font itself); anything else -> suspect;
    //  2. a presentation-form mapping pins one form, so a glyph > 2x wider than
    //     another with the same mapping is suspect;
    //  3. a base-letter mapping: suspect only if wider than every natural form
    //     (all four forms seen and this one is 1.4x the widest of them).
    let embedded = Embedded::load(doc, fd, font.two_byte);
    let names = embedded.as_ref().map(|e| embedded_glyph_names(e, &font.to_unicode, font.simple_encoding.as_ref())).unwrap_or_default();
    // Brackets: some producers map a bracket glyph by its shape, others by its
    // meaning in right-to-left text. The layout mirrors brackets in RTL runs,
    // which assumes the shape; where the outline shows the other shape, the
    // mapping becomes the shape's character.
    if let Some(e) = &embedded {
        if let Ok(face) = ttf_parser::Face::parse(&e.bytes, 0) {
            let pairs = [('(', ')'), ('[', ']'), ('{', '}'), ('<', '>'), ('\u{AB}', '\u{BB}'), ('\u{2039}', '\u{203A}')];
            let mut fixes = vec![];
            for (code, t) in &font.to_unicode {
                let mut cs = t.chars();
                let (Some(c), None) = (cs.next(), cs.next()) else { continue };
                let Some(&(l, r)) = pairs.iter().find(|(l, r)| *l == c || *r == c) else { continue };
                let Some(side) = e.gid(&face, *code).and_then(|g| bracket_side(&face, g)) else { continue };
                let shape = if side < 0 { l } else { r };
                if shape != c {
                    fixes.push((*code, shape.to_string()));
                }
            }
            for (code, t) in fixes {
                font.to_unicode.insert(code, t);
            }
        }
    }
    // a Type1 font draws the glyph its encoding names, so for brackets the
    // encoding gives the shape
    if subtype == "Type1" {
        let pairs = [('(', ')'), ('[', ']'), ('{', '}'), ('<', '>'), ('\u{AB}', '\u{BB}'), ('\u{2039}', '\u{203A}')];
        let mut fixes = vec![];
        for (code, t) in &font.to_unicode {
            let mut cs = t.chars();
            let (Some(c), None) = (cs.next(), cs.next()) else { continue };
            let Some(&(l, r)) = pairs.iter().find(|(l, r)| *l == c || *r == c) else { continue };
            let Some(e) = font.simple_encoding.as_ref().and_then(|m| m.get(code)).and_then(|t| t.chars().next()) else { continue };
            if (e == l || e == r) && e != c {
                fixes.push((*code, e.to_string()));
            }
        }
        for (code, t) in fixes {
            font.to_unicode.insert(code, t);
        }
    }
    // Digits and Latin punctuation: where the glyph's own name names another
    // digit or punctuation mark than ToUnicode does, the name (the drawn
    // shape) wins (seen: glyphs "four", "five" mapped to ".").
    let digit_or_punct = |c: char| (c.is_ascii_graphic() && !c.is_ascii_alphabetic()) || ('\u{0660}'..='\u{0669}').contains(&c) || ('\u{06F0}'..='\u{06F9}').contains(&c);
    let single = |t: &str| {
        let mut cs = t.chars();
        match (cs.next(), cs.next()) {
            (Some(c), None) => Some(c),
            _ => None,
        }
    };
    // the character the font's own Unicode cmap gives the drawn glyph
    let cmap_chars: HashMap<u32, char> = embedded
        .as_ref()
        .and_then(|e| {
            let face = ttf_parser::Face::parse(&e.bytes, 0).ok()?;
            let mut rev: HashMap<u16, char> = HashMap::new();
            for st in face.tables().cmap?.subtables {
                if st.is_unicode() {
                    st.codepoints(|cp| {
                        if let (Some(ch), Some(g)) = (char::from_u32(cp), st.glyph_index(cp)) {
                            rev.entry(g.0).or_insert(ch);
                        }
                    });
                }
            }
            let mut out = HashMap::new();
            for &code in font.to_unicode.keys() {
                if let Some(ch) = e.gid_enc(&face, code, font.simple_encoding.as_ref()).and_then(|g| rev.get(&g.0)) {
                    out.insert(code, *ch);
                }
            }
            Some(out)
        })
        .unwrap_or_default();
    let mut by_name = vec![];
    for (code, t) in &font.to_unicode {
        // in a Type1 font the encoding picks the drawn glyph by name, so it
        // says what the glyph is
        let from_enc = || if subtype == "Type1" { font.simple_encoding.as_ref().and_then(|m| m.get(code).cloned()) } else { None };
        let from_font = names.get(code).and_then(|n| glyph_name_text(n)).or_else(|| cmap_chars.get(code).map(|c| c.to_string())).or_else(from_enc);
        let (Some(c), Some(nt)) = (single(t), from_font) else { continue };
        if let Some(nc) = single(&nt) {
            if nc != c && digit_or_punct(c) && digit_or_punct(nc) {
                by_name.push((*code, nt));
            }
        }
    }
    for (code, t) in by_name {
        font.to_unicode.insert(code, t);
    }
    // One punctuation mark drawn by glyphs of clearly different widths means
    // the mapping is still wrong. (Digits are left out: Arabic-Indic digit
    // glyphs mapped to Latin digits are narrower and still mean the same.)
    {
        let mut by: HashMap<char, Vec<(u32, f64)>> = HashMap::new();
        for (code, t) in &font.to_unicode {
            let mut cs = t.chars();
            if let (Some(c), None) = (cs.next(), cs.next()) {
                if c.is_ascii_punctuation() {
                    let w = font.width(*code);
                    if w > 0.0 {
                        by.entry(c).or_default().push((*code, w));
                    }
                }
            }
        }
        for v in by.values() {
            let min = v.iter().map(|x| x.1).fold(f64::MAX, f64::min);
            let max = v.iter().map(|x| x.1).fold(0.0, f64::max);
            if max > 1.25 * min {
                if std::env::var("PDFAR_DEBUG").is_ok() {
                    let ns: Vec<_> = v.iter().map(|(c, w)| (*c, *w, names.get(c).cloned(), font.to_unicode.get(c).cloned())).collect();
                    eprintln!("conflict {} {:?} two_byte={} names={}", font.name, ns, font.two_byte, names.len());
                }
                for (code, _) in v {
                    font.conflict_codes.insert(*code);
                }
            }
        }
    }
    let mut by_text: HashMap<String, Vec<(u32, f64)>> = HashMap::new();
    for (code, s) in &font.to_unicode {
        let w = font.width(*code);
        if s.chars().count() == 1 && w > 0.0 {
            let ch = s.chars().next().unwrap();
            if ch != ' ' && ch != '\u{0640}' && !ch.is_ascii_digit() {
                by_text.entry(s.clone()).or_default().push((*code, w));
            }
        }
    }
    let mut renamed: Vec<(u32, String)> = Vec::new();
    for (t, v) in &by_text {
        if v.len() < 2 {
            continue;
        }
        let min = v.iter().map(|x| x.1).fold(f64::MAX, f64::min);
        let presentation = t.chars().next().map_or(false, crate::normalize::is_presentation_form);
        for &(code, w) in v {
            if w <= 2.0 * min {
                continue;
            }
            let enc_name = if subtype == "Type1" { font.simple_encoding.as_ref().and_then(|m| m.get(&code).cloned()) } else { None };
            if let Some(nt) = names.get(&code).and_then(|n| glyph_name_text(n)).or(enc_name) {
                let (a, b) = (crate::normalize::normalize_str(&nt), crate::normalize::normalize_str(t));
                if a == b {
                    continue;
                }
                if a.chars().count() > 1 && a.starts_with(&b) {
                    renamed.push((code, nt));
                    continue;
                }
                font.wide_codes.insert(code, w);
                continue;
            }
            // a four-form letter has two wide forms (isolated, final); more wide
            // glyphs than that means ligatures share the mapping (e.g. «لا» -> «ل»)
            let ch = t.chars().next().unwrap_or(' ');
            let wide_count = v.iter().filter(|x| x.1 > 2.0 * min).count();
            if !presentation && is_dual_joining(ch) && wide_count <= 2 {
                font.form_wide.insert(code);
            } else {
                font.wide_codes.insert(code, w);
            }
        }
    }
    for (code, t) in renamed {
        font.to_unicode.insert(code, t);
    }
    font
}

/// Arabic letters with four contextual forms (join on both sides).
pub fn is_dual_joining(c: char) -> bool {
    "بتثجحخسشصضطظعغفقكلمنهيئ\u{06A4}\u{06AF}\u{0686}\u{067E}\u{06A9}\u{06CC}".contains(c)
}

// ------------------------------------------------------------------ walker
#[derive(Clone)]
struct GState {
    ctm: M,
    font: Option<String>, // key into font cache
    size: f64,
    tc: f64,
    tw: f64,
    th: f64,
    tl: f64,
    rise: f64,
    render: i64,
}

struct Walker<'a> {
    doc: &'a Document,
    fonts: HashMap<String, Font>, // key: resource-scope + name
    out: PageGlyphs,
    depth: usize,
}

fn resources_of<'a>(doc: &'a Document, page_id: ObjectId) -> Option<&'a Dictionary> {
    let mut cur = doc.get_object(page_id).ok().and_then(as_dict);
    for _ in 0..32 {
        let d = cur?;
        if let Some(r) = dget(doc, d, b"Resources").and_then(as_dict) {
            return Some(r);
        }
        cur = dget(doc, d, b"Parent").and_then(as_dict);
    }
    None
}

impl<'a> Walker<'a> {
    fn font_key(&mut self, res: &'a Dictionary, scope: &str, name: &str) -> Option<String> {
        let key = format!("{scope}/{name}");
        if !self.fonts.contains_key(&key) {
            let fonts = dget(self.doc, res, b"Font").and_then(as_dict)?;
            let fd = dget(self.doc, fonts, name.as_bytes()).and_then(as_dict)?;
            let f = load_font(self.doc, fd);
            self.fonts.insert(key.clone(), f);
        }
        Some(key)
    }

    fn run(&mut self, content: &[u8], res: Option<&'a Dictionary>, scope: &str, mut gs: GState) {
        let ops = match Content::decode(content) {
            Ok(c) => c.operations,
            Err(e) => {
                self.out.problems.push(format!("تعذّر قراءة أوامر الصفحة ({e})"));
                return;
            }
        };
        let mut stack: Vec<GState> = Vec::new();
        let mut tm = IDENTITY;
        let mut tlm = IDENTITY;
        for op in ops {
            let a = &op.operands;
            let n = |i: usize| a.get(i).and_then(num).unwrap_or(0.0);
            match op.operator.as_str() {
                "q" => stack.push(gs.clone()),
                "Q" => {
                    if let Some(s) = stack.pop() {
                        gs = s;
                    }
                }
                "cm" => {
                    let m = [n(0), n(1), n(2), n(3), n(4), n(5)];
                    gs.ctm = mul(&m, &gs.ctm);
                }
                "BT" => {
                    tm = IDENTITY;
                    tlm = IDENTITY;
                }
                "Tf" => {
                    gs.size = n(1);
                    gs.font = match (a.first(), res) {
                        (Some(Object::Name(nm)), Some(r)) => self.font_key(r, scope, &String::from_utf8_lossy(nm)),
                        _ => None,
                    };
                    if gs.font.is_none() {
                        self.out.problems.push("خط غير موجود في موارد الصفحة".into());
                    }
                }
                "Tc" => gs.tc = n(0),
                "Tw" => gs.tw = n(0),
                "Tz" => gs.th = n(0) / 100.0,
                "TL" => gs.tl = n(0),
                "Ts" => gs.rise = n(0),
                "Tr" => gs.render = n(0) as i64,
                "Td" => {
                    tlm = mul(&[1.0, 0.0, 0.0, 1.0, n(0), n(1)], &tlm);
                    tm = tlm;
                }
                "TD" => {
                    gs.tl = -n(1);
                    tlm = mul(&[1.0, 0.0, 0.0, 1.0, n(0), n(1)], &tlm);
                    tm = tlm;
                }
                "Tm" => {
                    tlm = [n(0), n(1), n(2), n(3), n(4), n(5)];
                    tm = tlm;
                }
                "T*" => {
                    tlm = mul(&[1.0, 0.0, 0.0, 1.0, 0.0, -gs.tl], &tlm);
                    tm = tlm;
                }
                "Tj" | "'" | "\"" => {
                    if op.operator == "\"" {
                        gs.tw = n(0);
                        gs.tc = n(1);
                    }
                    if op.operator != "Tj" {
                        tlm = mul(&[1.0, 0.0, 0.0, 1.0, 0.0, -gs.tl], &tlm);
                        tm = tlm;
                    }
                    if let Some(Object::String(s, _)) = a.last() {
                        self.show(s, &gs, &mut tm);
                    }
                }
                "TJ" => {
                    if let Some(Object::Array(items)) = a.first() {
                        for it in items {
                            match it {
                                Object::String(s, _) => self.show(s, &gs, &mut tm),
                                o => {
                                    if let Some(v) = num(o) {
                                        let tx = -v / 1000.0 * gs.size * gs.th;
                                        tm = mul(&[1.0, 0.0, 0.0, 1.0, tx, 0.0], &tm);
                                    }
                                }
                            }
                        }
                    }
                }
                "Do" => {
                    let (Some(Object::Name(nm)), Some(r)) = (a.first(), res) else { continue };
                    let Some(xobjs) = dget(self.doc, r, b"XObject").and_then(as_dict) else { continue };
                    let Some(obj) = dget(self.doc, xobjs, nm) else { continue };
                    let Object::Stream(st) = obj else { continue };
                    match name_of(dget(self.doc, &st.dict, b"Subtype")).as_deref() {
                        Some("Image") => self.out.image_count += 1,
                        Some("Form") if self.depth < 8 => {
                            let mut g2 = gs.clone();
                            if let Some(Object::Array(m)) = dget(self.doc, &st.dict, b"Matrix") {
                                let v: Vec<f64> = m.iter().filter_map(|x| num(resolve(self.doc, x))).collect();
                                if v.len() == 6 {
                                    g2.ctm = mul(&[v[0], v[1], v[2], v[3], v[4], v[5]], &g2.ctm);
                                }
                            }
                            let r2 = dget(self.doc, &st.dict, b"Resources").and_then(as_dict).or(res);
                            if let Some(bytes) = stream_bytes(obj) {
                                self.depth += 1;
                                let scope2 = format!("{scope}>{}", String::from_utf8_lossy(nm));
                                self.run(&bytes, r2, &scope2, g2);
                                self.depth -= 1;
                            }
                        }
                        _ => {}
                    }
                }
                "BI" => self.out.image_count += 1,
                _ => {}
            }
        }
    }

    fn show(&mut self, s: &[u8], gs: &GState, tm: &mut M) {
        let Some(key) = gs.font.clone() else { return };
        let font = self.fonts.get(&key).unwrap().clone();
        if let Some(p) = &font.unsupported {
            let msg = format!("{p}: {}", font.name);
            if !self.out.problems.contains(&msg) {
                self.out.problems.push(msg);
            }
        }
        let codes: Vec<u32> = if font.two_byte {
            s.chunks(2).map(|c| if c.len() == 2 { u16::from_be_bytes([c[0], c[1]]) as u32 } else { c[0] as u32 }).collect()
        } else {
            s.iter().map(|b| *b as u32).collect()
        };
        for code in codes {
            let w = font.width(code);
            let trm = mul(&mul(&[gs.size * gs.th, 0.0, 0.0, gs.size, 0.0, gs.rise], tm), &gs.ctm);
            let adv = w / 1000.0 * trm[0];
            let (ox, oy) = (trm[4], trm[5]);
            let rotated = trm[1].abs() > 1e-6 || trm[2].abs() > 1e-6 || trm[0] < 0.0 || trm[3] < 0.0;
            if font.conflict_codes.contains(&code) {
                let msg = format!("ترميز نصي متناقض للأرقام أو الرموز في الخط {}", font.name);
                if !self.out.problems.contains(&msg) {
                    self.out.problems.push(msg);
                }
            }
            if font.wide_codes.contains_key(&code) {
                self.out.suspicious_ligatures.push((font.name.clone(), code));
            }
            self.out.glyphs.push(Glyph {
                text: font.unicode(code),
                font: font.name.clone(),
                code,
                width_units: w,
                x0: ox.min(ox + adv),
                x1: ox.max(ox + adv),
                y: oy,
                size: trm[3].abs().max(trm[1].abs()),
                rotated,
                invisible: gs.render == 3 || gs.render == 7,
                form_wide: font.form_wide.contains(&code),
            });
            let single_space = !font.two_byte && code == 32;
            let tx = (w / 1000.0 * gs.size + gs.tc + if single_space { gs.tw } else { 0.0 }) * gs.th;
            *tm = mul(&[1.0, 0.0, 0.0, 1.0, tx, 0.0], tm);
        }
    }
}

pub struct Pdf {
    pub doc: Document,
    pub pages: Vec<ObjectId>,
}

impl Pdf {
    pub fn load(bytes: &[u8]) -> Result<Pdf, String> {
        let mut doc = Document::load_mem(bytes).map_err(|e| format!("تعذّر فتح الملف: {e}"))?;
        if doc.is_encrypted() {
            doc.decrypt("").map_err(|_| "الملف محمي بكلمة مرور".to_string())?;
        }
        let pages = doc.get_pages().values().copied().collect();
        Ok(Pdf { doc, pages })
    }

    pub fn page_glyphs(&self, index: usize) -> PageGlyphs {
        let page_id = self.pages[index];
        let doc = &self.doc;
        let mut w = Walker { doc, fonts: HashMap::new(), out: PageGlyphs::default(), depth: 0 };
        // Page size (MediaBox, inherited).
        let mut cur = doc.get_object(page_id).ok().and_then(as_dict);
        for _ in 0..32 {
            let Some(d) = cur else { break };
            if let Some(Object::Array(mb)) = dget(doc, d, b"MediaBox") {
                let v: Vec<f64> = mb.iter().filter_map(|x| num(resolve(doc, x))).collect();
                if v.len() == 4 {
                    w.out.width = (v[2] - v[0]).abs();
                    w.out.height = (v[3] - v[1]).abs();
                }
                break;
            }
            cur = dget(doc, d, b"Parent").and_then(as_dict);
        }
        if let Some(page) = doc.get_object(page_id).ok().and_then(as_dict) {
            if let Some(r) = dget(doc, page, b"Rotate").and_then(num) {
                if (r as i64).rem_euclid(360) != 0 {
                    w.out.problems.push("الصفحة مُدارة".into());
                }
            }
        }
        let res = resources_of(doc, page_id);
        let content = doc.get_page_content_with_limit(page_id, 64 << 20).unwrap_or_default();
        let gs = GState { ctm: IDENTITY, font: None, size: 0.0, tc: 0.0, tw: 0.0, th: 1.0, tl: 0.0, rise: 0.0, render: 0 };
        w.run(&content, res, "p", gs);
        w.out
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn glyph_names_spell_text_or_say_nothing() {
        assert_eq!(glyph_name_text("uni0628").as_deref(), Some("\u{0628}"));
        assert_eq!(glyph_name_text("uFE90").as_deref(), Some("\u{FE90}"));
        assert_eq!(glyph_name_text("beh.fina").as_deref(), Some("\u{0628}"));
        assert_eq!(glyph_name_text("lam_lam_heh").as_deref(), Some("\u{0644}\u{0644}\u{0647}"));
        assert_eq!(glyph_name_text("uni0644_uni0627").as_deref(), Some("\u{0644}\u{0627}"));
        assert_eq!(glyph_name_text("period").as_deref(), Some("."));
        assert_eq!(glyph_name_text("four").as_deref(), Some("4"));
        // generic names carry no meaning
        assert_eq!(glyph_name_text("glyph00275"), None);
        assert_eq!(glyph_name_text("g12"), None);
        assert_eq!(glyph_name_text("cid45"), None);
        assert_eq!(glyph_name_text("whatever"), None);
    }

    #[test]
    fn four_form_letters() {
        for c in "بتثجحخسشصضطظعغفقكلمنهيئ".chars() {
            assert!(is_dual_joining(c), "{c}");
        }
        for c in "اأإآدذرزوؤةىء".chars() {
            assert!(!is_dual_joining(c), "{c}");
        }
    }


    #[test]
    fn cmap_bfchar_and_ranges() {
        let cm = b"1 begincodespacerange <0000> <FFFF> endcodespacerange\n\
            2 beginbfchar <037F> <FEDF> <0003> <0020> endbfchar\n\
            2 beginbfrange <0010> <0012> <0627> <0020> <0021> [<0644> <D83DDE00>] endbfrange";
        let m = parse_to_unicode(cm);
        assert_eq!(m[&0x037F], "\u{FEDF}");
        assert_eq!(m[&0x0003], " ");
        assert_eq!(m[&0x0011], "\u{0628}");
        assert_eq!(m[&0x0012], "\u{0629}");
        assert_eq!(m[&0x0020], "\u{0644}");
        assert_eq!(m[&0x0021], "\u{1F600}");
    }

    #[test]
    fn matrices() {
        let a = [2.0, 0.0, 0.0, 2.0, 10.0, 20.0];
        let b = [1.0, 0.0, 0.0, 1.0, 5.0, 5.0];
        assert_eq!(mul(&a, &b), [2.0, 0.0, 0.0, 2.0, 15.0, 25.0]);
    }
}

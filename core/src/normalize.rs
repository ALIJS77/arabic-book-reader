//! The ONLY character transformations applied to displayed text:
//!   1. Arabic presentation forms → base letters (generated, committed table);
//!   2. verified font-ligature glyphs → their letters (see `KNOWN_LIGATURES`);
//!   3. bracket mirroring inside right-to-left runs (done in layout).
//! No Unicode normalization (NFC/NFKC…) and no spelling "repair" of any kind.

use crate::presentation_table::TABLE;

/// Combining marks that attach to a preceding base letter.
pub fn is_mark(c: char) -> bool {
    matches!(c as u32,
        0x0610..=0x061A | 0x064B..=0x065F | 0x0670 | 0x06D6..=0x06DC | 0x06DF..=0x06E4 | 0x06E7..=0x06E8 | 0x06EA..=0x06ED | 0x08D3..=0x08FF)
}

/// Presentation-form code points that stand for marks only (shadda ligatures, isolated harakat).
pub fn is_mark_glyph(text: &str) -> bool {
    let n = normalize_str(text);
    !n.is_empty() && n.chars().all(is_mark)
}

pub fn is_presentation_form(c: char) -> bool {
    matches!(c as u32, 0xFB50..=0xFDFF | 0xFE70..=0xFEFF)
}

pub fn map_presentation(c: char) -> Option<&'static str> {
    let cp = c as u32;
    TABLE.binary_search_by_key(&cp, |e| e.0).ok().map(|i| TABLE[i].1)
}

/// Applies the presentation-form table to every character (nothing else).
pub fn normalize_str(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for c in s.chars() {
        match map_presentation(c) {
            Some(m) => out.push_str(m),
            None => out.push(c),
        }
    }
    out
}

/// Font glyphs that draw several letters but whose ToUnicode entry gives one.
/// Keyed by (base font name, glyph code, advance width in font units) so a
/// different font or a different glyph never matches by accident.
pub const KNOWN_LIGATURES: &[(&str, u32, f64, &str)] = &[
    // MS Word / Times New Roman: the «لله» ligature (gid 895), mapped to U+FEDF only.
    ("TimesNewRoman", 895, 616.0, "\u{0644}\u{0644}\u{0647}"),
];

pub fn known_ligature(font: &str, code: u32, width: f64) -> Option<&'static str> {
    KNOWN_LIGATURES
        .iter()
        .find(|(f, c, w, _)| *f == font && *c == code && (w - width).abs() < 0.5)
        .map(|e| e.3)
}

/// Characters drawn left-to-right inside Arabic text: Latin letters and digits
/// (Arabic-Indic digits too: numbers are always drawn left to right).
pub fn is_ltr_char(c: char) -> bool {
    c.is_ascii_alphanumeric()
        || matches!(c as u32, 0x0660..=0x0669 | 0x06F0..=0x06F9)
        || (c.is_alphabetic() && (c as u32) < 0x0590)
}

/// Neutrals that stay inside a left-to-right run when they sit between two
/// left-to-right characters (URLs, dates, decimals: «http://a.b», «12/3», «1.5»).
pub fn is_ltr_joiner(c: char) -> bool {
    "./:-_?=&%#@+,".contains(c)
}

pub fn mirror(c: char) -> char {
    match c {
        '(' => ')',
        ')' => '(',
        '[' => ']',
        ']' => '[',
        '{' => '}',
        '}' => '{',
        '<' => '>',
        '>' => '<',
        '«' => '»',
        '»' => '«',
        '\u{FD3E}' => '\u{FD3F}',
        '\u{FD3F}' => '\u{FD3E}',
        _ => c,
    }
}

/// Lookalike letters that signal a broken font map in Arabic text
/// (Urdu heh goal, teh marbuta goal, Farsi yeh, keheh).
pub fn is_suspicious_lookalike(c: char) -> bool {
    matches!(c as u32, 0x06C1 | 0x06C3 | 0x06CC | 0x06A9)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn table_is_sorted_and_covers_every_presentation_letter() {
        for w in TABLE.windows(2) {
            assert!(w[0].0 < w[1].0);
        }
        // Every presentation form of Forms-B letters (FE80..FEFC) is mapped.
        for cp in 0xFE80..=0xFEFC {
            let c = char::from_u32(cp).unwrap();
            assert!(map_presentation(c).is_some(), "U+{cp:04X} unmapped");
        }
        // No mapping produces a presentation form or a space.
        for (_, s) in TABLE {
            assert!(!s.chars().any(|c| is_presentation_form(c) || c == ' '));
        }
    }

    #[test]
    fn specific_mappings() {
        assert_eq!(normalize_str("\u{FE8D}\u{FEDF}\u{FEA4}\u{FEE4}\u{FEAA}"), "الحمد");
        assert_eq!(normalize_str("\u{FEFB}"), "لا");
        assert_eq!(normalize_str("\u{FEF7}"), "لأ");
        assert_eq!(normalize_str("\u{FEF9}"), "لإ");
        assert_eq!(normalize_str("\u{FEF5}"), "لآ");
        // Shadda ligatures: SHADDA first, no space (NFKC would give " َّ").
        assert_eq!(normalize_str("\u{FC60}"), "\u{0651}\u{064E}");
        assert_eq!(normalize_str("\u{FC62}"), "\u{0651}\u{0650}");
        assert_eq!(normalize_str("\u{FC5E}"), "\u{0651}\u{064C}");
        // Word ligatures are kept as printed.
        assert_eq!(normalize_str("\u{FDF2}\u{FDFA}"), "\u{FDF2}\u{FDFA}");
        // Base text untouched, including tatweel and marks.
        let s = "اللـه فَلَوْلاَ";
        assert_eq!(normalize_str(s), s);
    }

    #[test]
    fn idempotent() {
        let s: String = TABLE.iter().map(|e| char::from_u32(e.0).unwrap()).collect();
        let once = normalize_str(&s);
        assert_eq!(normalize_str(&once), once);
    }

    #[test]
    fn mark_glyphs() {
        assert!(is_mark_glyph("\u{FC60}"));
        assert!(is_mark_glyph("\u{064E}"));
        assert!(!is_mark_glyph("\u{FEDF}"));
        assert!(!is_mark_glyph(" "));
    }
}

//! Synthetic PDFs that imitate MS Word's Arabic output:
//!   * glyphs drawn in VISUAL order (left to right), one positioned glyph each;
//!   * zero-width marks placed at the LEFT edge of their letter, emitted just
//!     before it (so a line-final mark is the first glyph of its line);
//!   * brackets stored as their visual (mirrored) glyph in RTL text;
//!   * left-to-right runs (Latin, numbers) laid out as blocks;
//!   * optional wrong /ActualText around some glyphs (must be ignored).
//! Each case must extract back to exactly the logical text.

use lopdf::{dictionary, Document, Object, Stream, StringFormat};
use std::collections::HashMap;

enum Run<'a> {
    Rtl(&'a str),
    Ltr(&'a str),
}

fn is_mark(c: char) -> bool {
    pdfar::normalize::is_mark(c)
}

/// Clusters = base char + following marks.
fn clusters(s: &str) -> Vec<(char, Vec<char>)> {
    let mut out: Vec<(char, Vec<char>)> = vec![];
    for c in s.chars() {
        if is_mark(c) {
            out.last_mut().expect("mark without base").1.push(c);
        } else {
            out.push((c, vec![]));
        }
    }
    out
}

fn mirror(c: char) -> char {
    pdfar::normalize::mirror(c)
}

struct Placed {
    ch: char,
    x: f64,
    w: f64,
    mark_of: Option<usize>,
}

/// Builds a one-page PDF; `lines` top to bottom, each a list of runs in logical order.
fn build_pdf(lines: &[Vec<Run>], actual_text_garbage: bool) -> Vec<u8> {
    let mut codes: HashMap<char, u16> = HashMap::new();
    let mut code_of = |c: char| -> u16 {
        let n = codes.len() as u16 + 1;
        *codes.entry(c).or_insert(n)
    };
    let width = |c: char| if is_mark(c) { 0.0 } else if c == ' ' { 250.0 } else { 500.0 };
    let size = 12.0;
    let mut content = String::from("BT\n");
    let mut y = 700.0;
    for runs in lines {
        // Lay out from the right margin (x=500) leftwards, logical order.
        let mut placed: Vec<Placed> = vec![];
        let mut cur = 500.0;
        for run in runs {
            match run {
                Run::Rtl(s) => {
                    for (base, marks) in clusters(s) {
                        let w = width(base) / 1000.0 * size;
                        let x0 = cur - w;
                        let shown = mirror(base);
                        let bi = placed.len();
                        placed.push(Placed { ch: shown, x: x0, w, mark_of: None });
                        for m in marks {
                            placed.push(Placed { ch: m, x: x0, w: 0.0, mark_of: Some(bi) });
                        }
                        cur = x0;
                    }
                }
                Run::Ltr(s) => {
                    let cl = clusters(s);
                    let total: f64 = cl.iter().map(|(b, _)| width(*b) / 1000.0 * size).sum();
                    let mut x = cur - total;
                    for (base, marks) in cl {
                        let w = width(base) / 1000.0 * size;
                        let bi = placed.len();
                        placed.push(Placed { ch: base, x, w, mark_of: None });
                        for m in marks {
                            placed.push(Placed { ch: m, x, w: 0.0, mark_of: Some(bi) });
                        }
                        x += w;
                    }
                    cur -= total;
                }
            }
        }
        // Visual emission order: left to right; a mark just before its base.
        let mut order: Vec<usize> = (0..placed.len()).collect();
        order.sort_by(|a, b| {
            let ka = (placed[*a].mark_of.map_or(placed[*a].x, |bi| placed[bi].x), placed[*a].mark_of.is_none());
            let kb = (placed[*b].mark_of.map_or(placed[*b].x, |bi| placed[bi].x), placed[*b].mark_of.is_none());
            ka.0.partial_cmp(&kb.0).unwrap().then(ka.1.cmp(&kb.1))
        });
        for (n, i) in order.iter().enumerate() {
            let p = &placed[*i];
            let code = code_of(p.ch);
            let wrap = actual_text_garbage && n % 5 == 0;
            if wrap {
                content.push_str("/Span <</ActualText <FEFF06C1FEE0>>> BDC\n");
            }
            content.push_str(&format!("/F1 {size} Tf 1 0 0 1 {:.3} {y} Tm <{code:04X}> Tj\n", p.x));
            if wrap {
                content.push_str("EMC\n");
            }
            let _ = p.w;
        }
        y -= 20.0;
    }
    content.push_str("ET\n");

    // ToUnicode + widths
    let mut entries: Vec<(char, u16)> = codes.iter().map(|(c, n)| (*c, *n)).collect();
    entries.sort_by_key(|e| e.1);
    let mut cmap = String::from("/CIDInit /ProcSet findresource begin 12 dict begin begincmap\n1 begincodespacerange <0000> <FFFF> endcodespacerange\n");
    cmap.push_str(&format!("{} beginbfchar\n", entries.len()));
    let mut w = vec![];
    for (c, n) in &entries {
        let mut buf = [0u16; 2];
        let hex: String = c.encode_utf16(&mut buf).iter().map(|u| format!("{u:04X}")).collect();
        cmap.push_str(&format!("<{n:04X}> <{hex}>\n"));
        w.push(Object::Integer(*n as i64));
        w.push(Object::Array(vec![Object::Real(width(*c))]));
    }
    cmap.push_str("endbfchar\nendcmap CMapName currentdict /CMap defineresource pop end end\n");

    let mut doc = Document::with_version("1.5");
    let pages_id = doc.new_object_id();
    let tu = doc.add_object(Stream::new(dictionary! {}, cmap.into_bytes()));
    let desc = doc.add_object(dictionary! {
        "Type" => "Font", "Subtype" => "CIDFontType2", "BaseFont" => "TestArabic",
        "CIDSystemInfo" => dictionary! { "Registry" => Object::string_literal("Adobe"), "Ordering" => Object::string_literal("Identity"), "Supplement" => 0 },
        "DW" => 1000, "W" => w, "CIDToGIDMap" => "Identity",
    });
    let font = doc.add_object(dictionary! {
        "Type" => "Font", "Subtype" => "Type0", "BaseFont" => "TestArabic", "Encoding" => "Identity-H",
        "DescendantFonts" => vec![desc.into()], "ToUnicode" => tu,
    });
    let contents = doc.add_object(Stream::new(dictionary! {}, content.into_bytes()));
    let page = doc.add_object(dictionary! {
        "Type" => "Page", "Parent" => pages_id, "Contents" => contents,
        "Resources" => dictionary! { "Font" => dictionary! { "F1" => font } },
        "MediaBox" => vec![0.into(), 0.into(), 595.into(), 842.into()],
    });
    doc.objects.insert(pages_id, Object::Dictionary(dictionary! { "Type" => "Pages", "Kids" => vec![page.into()], "Count" => 1 }));
    let catalog = doc.add_object(dictionary! { "Type" => "Catalog", "Pages" => pages_id });
    doc.trailer.set("Root", catalog);
    let mut out = vec![];
    doc.save_to(&mut out).unwrap();
    let _ = StringFormat::Hexadecimal;
    out
}

fn extract(pdf: &[u8]) -> pdfar::PageResult {
    let doc = pdfar::Document::open(pdf).unwrap();
    doc.extract_page(0)
}

fn logical(runs: &[Run]) -> String {
    runs.iter().map(|r| match r { Run::Rtl(s) | Run::Ltr(s) => *s }).collect()
}

fn check(lines: Vec<Vec<Run>>) {
    for garbage in [false, true] {
        let pdf = build_pdf(&lines, garbage);
        let r = extract(&pdf);
        assert_ne!(r.state, "ORIGINAL_IMAGE", "{:?}", r.reasons);
        let want: Vec<String> = lines.iter().map(|l| logical(l).split_whitespace().collect::<Vec<_>>().join(" ")).collect();
        assert_eq!(r.lines, want, "actual_text_garbage={garbage}");
    }
}

#[test]
fn plain_arabic() {
    check(vec![vec![Run::Rtl("الحمد لله رب العالمين")]]);
}

#[test]
fn marks_including_line_final_tanween() {
    check(vec![
        vec![Run::Rtl("أفكر في نفسي أحياناً")],
        vec![Run::Rtl("فَلَوْلاَ كَانَ مِنَ الْقُرُونِ إِلاَّ قَلِيلاً مِمَّنْ")],
    ]);
}

#[test]
fn stacked_marks_keep_their_order() {
    check(vec![vec![Run::Rtl("بَقِيَّةٍ وَاتَّبَعَ الَّذِينَ")]]);
}

#[test]
fn brackets_numbers_and_citation() {
    check(vec![vec![
        Run::Rtl("قال : { فَلَوْلاَ كَانَ } (هود/"),
        Run::Ltr("116"),
        Run::Rtl(")"),
    ]]);
    check(vec![vec![
        Run::Rtl("سنة ( "),
        Run::Ltr("248"),
        Run::Rtl(" / "),
        Run::Ltr("252"),
        Run::Rtl(" ) وبايع"),
    ]]);
}

#[test]
fn url_and_latin_words() {
    check(vec![vec![Run::Rtl("زوروا "), Run::Ltr("http://www.example.org"), Run::Rtl(" اليوم")]]);
    check(vec![vec![Run::Rtl("كتاب "), Run::Ltr("Hello World"), Run::Rtl(" جميل")]]);
}

#[test]
fn arabic_indic_digits() {
    check(vec![vec![Run::Rtl("الآية "), Run::Ltr("١٢٣"), Run::Rtl(" من السورة")]]);
}

#[test]
fn several_lines_top_to_bottom() {
    check(vec![vec![Run::Rtl("السطر الأول")], vec![Run::Rtl("السطر الثاني")], vec![Run::Rtl("السطر الثالث")]]);
}

#[test]
fn glyph_without_unicode_falls_back_to_image() {
    // A font with no ToUnicode and no simple encoding: page must not show text.
    let mut doc = Document::with_version("1.5");
    let pages_id = doc.new_object_id();
    let desc = doc.add_object(dictionary! {
        "Type" => "Font", "Subtype" => "CIDFontType2", "BaseFont" => "NoMap", "DW" => 500,
        "CIDSystemInfo" => dictionary! { "Registry" => Object::string_literal("Adobe"), "Ordering" => Object::string_literal("Identity"), "Supplement" => 0 },
    });
    let font = doc.add_object(dictionary! {
        "Type" => "Font", "Subtype" => "Type0", "BaseFont" => "NoMap", "Encoding" => "Identity-H", "DescendantFonts" => vec![desc.into()],
    });
    let contents = doc.add_object(Stream::new(dictionary! {}, b"BT /F1 12 Tf 100 700 Td <00410042> Tj ET".to_vec()));
    let page = doc.add_object(dictionary! {
        "Type" => "Page", "Parent" => pages_id, "Contents" => contents,
        "Resources" => dictionary! { "Font" => dictionary! { "F1" => font } },
        "MediaBox" => vec![0.into(), 0.into(), 595.into(), 842.into()],
    });
    doc.objects.insert(pages_id, Object::Dictionary(dictionary! { "Type" => "Pages", "Kids" => vec![page.into()], "Count" => 1 }));
    let catalog = doc.add_object(dictionary! { "Type" => "Catalog", "Pages" => pages_id });
    doc.trailer.set("Root", catalog);
    let mut out = vec![];
    doc.save_to(&mut out).unwrap();
    let r = extract(&out);
    assert_eq!(r.state, "ORIGINAL_IMAGE");
    assert!(r.lines.is_empty() && r.paragraphs.is_empty());
}

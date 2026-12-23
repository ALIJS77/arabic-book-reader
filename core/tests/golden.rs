//! Golden tests on the owner's real sample (MS Word 2010 → Acrobat PDFMaker 9).
//! CI fails on ANY difference.

use std::path::PathBuf;

fn corpus(name: &str) -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("..").join("corpus").join(name)
}

fn extract_all() -> Vec<pdfar::PageResult> {
    let bytes = std::fs::read(corpus("word2010_alhadi.pdf")).unwrap();
    let doc = pdfar::Document::open(&bytes).unwrap();
    (0..doc.pdf.pages.len()).map(|i| doc.extract_page(i)).collect()
}

fn as_text(pages: &[pdfar::PageResult]) -> String {
    let mut s = String::new();
    for p in pages {
        s.push_str(&format!("===== page {}\n", p.page));
        for l in &p.lines {
            s.push_str(l);
            s.push('\n');
        }
    }
    s
}

fn read(name: &str) -> String {
    std::fs::read_to_string(corpus(name)).unwrap().replace("\r\n", "\n")
}

fn first_diff(a: &str, b: &str) -> String {
    for (i, (x, y)) in a.lines().zip(b.lines()).enumerate() {
        if x != y {
            return format!("line {}:\n  expected: {x}\n  got:      {y}", i + 1);
        }
    }
    format!("line count differs: {} vs {}", a.lines().count(), b.lines().count())
}

#[test]
fn pages_1_2_equal_owner_verified_text() {
    let pages = extract_all();
    let got = as_text(&pages[..2]);
    let want = read("word2010_alhadi.p1-2.verified.txt");
    assert!(got == want, "{}", first_diff(&want, &got));
}

#[test]
fn whole_book_equals_reference() {
    let pages = extract_all();
    let got = as_text(&pages);
    let want = read("word2010_alhadi.expected.txt");
    assert!(got == want, "{}", first_diff(&want, &got));
}

#[test]
fn every_page_is_exact() {
    for p in extract_all() {
        assert_ne!(p.state, "ORIGINAL_IMAGE", "page {}: {:?}", p.page, p.reasons);
    }
}

#[test]
fn named_assertions() {
    let pages = extract_all();
    let page = |n: usize| pages[n - 1].lines.join("\n");
    assert!(page(1).contains("الحمد لله رب العالمين"));
    assert!(page(1).contains("أفكر في نفسي أحياناً :"));
    assert!(page(1).contains("http://www.alkadhum.org"));
    assert!(page(2).contains("{ فَلَوْلاَ كَانَ مِنَ الْقُرُونِ"));
    // «مِمَّنْ» as printed: MEEM KASRA MEEM SHADDA FATHA NOON SUKUN (line-final sukun kept)
    assert!(pages[1].lines.iter().any(|l| l.ends_with("\u{0645}\u{0650}\u{0645}\u{0651}\u{064E}\u{0646}\u{0652}")));
    assert!(pages[14].lines[0].starts_with("وما الكرامات"));
    assert!(page(11).contains("نذر لله إنّ"));
    assert!(page(7).contains("سنة ( 248 ) وبايع"));
    let all: String = pages.iter().map(|p| p.lines.join("\n")).collect();
    assert!(!all.contains('\u{06C1}'), "Urdu heh (from the broken ActualText) leaked");
    assert!(!all.chars().any(|c| matches!(c as u32, 0xFB50..=0xFDEF | 0xFE70..=0xFEFF)), "presentation forms left");
    assert!(!all.split_whitespace().any(|w| w.chars().next().is_some_and(pdfar::normalize::is_mark)));
}

#[test]
fn verses_identified_with_matching_citations() {
    let pages = extract_all();
    let found: Vec<(usize, u16, u16)> = pages
        .iter()
        .flat_map(|p| p.paragraphs.iter().flat_map(move |para| para.verses.iter().map(move |v| (p.page, v.sura, v.aya_from))))
        .collect();
    for want in [(2, 11, 116), (2, 57, 25), (2, 62, 2), (2, 4, 65), (3, 22, 40), (7, 42, 23), (11, 9, 25), (11, 11, 65), (15, 65, 3), (18, 15, 75)] {
        assert!(found.contains(&want), "missing verse {want:?}; found {found:?}");
    }
    for p in &pages {
        let page_text = p.paragraphs.iter().map(|x| x.text.as_str()).collect::<Vec<_>>().join(" ");
        for para in &p.paragraphs {
            for v in &para.verses {
                assert_ne!(v.citation_agrees, Some(false), "page {} {:?}", p.page, v.citation);
                // the book's text is what is displayed, never the Mushaf's
                assert!(page_text.contains(&v.book_text));
            }
        }
    }
}

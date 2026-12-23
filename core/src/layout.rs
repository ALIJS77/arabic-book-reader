//! Rebuilds logical text from drawn glyphs.
//!
//! * Marks (harakat, tanween, shadda) are zero-width glyphs placed at the LEFT
//!   edge of the letter they belong to: each is attached to the base glyph whose
//!   left edge is nearest on the same baseline, and must be next to it in the
//!   content stream (otherwise the page is not trusted).
//! * Lines are clustered by baseline; inside a line the logical order is the
//!   right-to-left order of the glyphs, except Latin/digit runs, which read
//!   left to right. Brackets in right-to-left runs are mirrored.
//! * Every glyph is placed exactly once (checked).

use crate::normalize::*;
use crate::pdf::{Glyph, PageGlyphs};
use serde::Serialize;

#[derive(Debug, Clone, Serialize)]
pub struct Line {
    pub text: String,
    pub x0: f64,
    pub x1: f64,
    pub y: f64,
    pub size: f64,
}

#[derive(Debug, Default)]
pub struct PageLayout {
    pub lines: Vec<Line>,
    pub problems: Vec<String>,
    /// Informational notes (the text shown is still exact).
    pub notes: Vec<String>,
    pub glyph_count: usize,
    pub width: f64,
    pub height: f64,
    pub image_count: usize,
}

struct Unit {
    idx: usize, // stream index
    text: String,
    x0: f64,
    x1: f64,
    y: f64,
    size: f64,
    marks: Vec<(usize, String)>,
}

fn push_problem(p: &mut Vec<String>, s: String) {
    if !p.contains(&s) {
        p.push(s);
    }
}

/// Glyph `i` has no text and sits in the top or bottom 15% of the page with
/// no glyph that has text near it on its line.
fn margin_mark(pg: &PageGlyphs, i: usize) -> bool {
    let g = &pg.glyphs[i];
    if pg.height <= 0.0 {
        return false;
    }
    let band = 0.15 * pg.height;
    let lo = pg.glyphs.iter().map(|h| h.y).fold(f64::MAX, f64::min).min(0.0);
    let y = g.y - lo;
    if y > band && y < pg.height - band {
        return false;
    }
    let s = g.size.max(1.0);
    !pg.glyphs.iter().any(|h| {
        h.text.as_deref().map_or(false, |t| !t.trim().is_empty()) && (h.y - g.y).abs() < 0.6 * s && h.x1 > g.x0 - 2.0 * s && h.x0 < g.x1 + 2.0 * s
    })
}

pub fn layout(pg: &PageGlyphs) -> PageLayout {
    let mut out = PageLayout { width: pg.width, height: pg.height, image_count: pg.image_count, ..Default::default() };
    for p in &pg.problems {
        push_problem(&mut out.problems, p.clone());
    }

    // 0. rotated text: a side header or margin decoration (few glyphs, all
    // outside the upright text's area) is set aside with a note; rotated text
    // anywhere else makes the page untrustworthy.
    let rotated_n = pg.glyphs.iter().filter(|g| g.rotated).count();
    let mut skip_rotated = false;
    if rotated_n > 0 {
        let up: Vec<&Glyph> = pg.glyphs.iter().filter(|g| !g.rotated && g.x1 > g.x0).collect();
        let aside = !up.is_empty() && rotated_n * 5 <= pg.glyphs.len() && {
            let x0 = up.iter().map(|g| g.x0).fold(f64::MAX, f64::min);
            let x1 = up.iter().map(|g| g.x1).fold(f64::MIN, f64::max);
            let y0 = up.iter().map(|g| g.y - 0.4 * g.size).fold(f64::MAX, f64::min);
            let y1 = up.iter().map(|g| g.y + g.size).fold(f64::MIN, f64::max);
            pg.glyphs.iter().filter(|g| g.rotated).all(|g| g.x0 < x0 || g.x0 > x1 || g.y < y0 || g.y > y1)
        };
        if aside {
            skip_rotated = true;
            out.notes.push("في هامش الصفحة نص جانبي مُدار (مثل عنوان الكتاب) لا يُعرض هنا: اعرض الصفحة الأصلية لرؤيته".into());
        }
    }

    // 1. glyph → text
    let mut bases: Vec<Unit> = Vec::new();
    let mut marks: Vec<(usize, &Glyph, String)> = Vec::new();
    let mut no_unicode = 0;
    let mut margin_marks = 0;
    for (i, g) in pg.glyphs.iter().enumerate() {
        if skip_rotated && g.rotated {
            continue;
        }
        if g.invisible {
            push_problem(&mut out.problems, "الصفحة فيها نص مخفي (طبقة OCR) لا يُعتمد عليه".into());
        }
        if g.rotated {
            push_problem(&mut out.problems, "نص مائل أو مُدار".into());
        }
        let text = match known_ligature(&g.font, g.code, g.width_units) {
            Some(l) => l.to_string(),
            None => {
                if pg.suspicious_ligatures.iter().any(|(f, c)| *f == g.font && *c == g.code) {
                    push_problem(&mut out.problems, format!("شكل حرفي مركّب غير معروف (الخط {}، الرمز {})", g.font, g.code));
                }
                match &g.text {
                    Some(t) => normalize_str(t),
                    None => {
                        // a glyph with no text, alone in the page's top or bottom
                        // band (a page number or ornament in a decorative font),
                        // is set aside with a note; anywhere else it is a hole
                        if margin_mark(pg, i) {
                            margin_marks += 1;
                        } else {
                            no_unicode += 1;
                        }
                        continue;
                    }
                }
            }
        };
        if text.is_empty() {
            continue;
        }
        // a "Latin letter" far wider than any letter is a symbol (e.g. an
        // honorific like «عليه السلام» in a decorative font) with a fake map
        if text.chars().count() == 1 && text.chars().all(|c| c.is_ascii_alphabetic()) && g.width_units > 1100.0 {
            push_problem(&mut out.problems, format!("رمز زخرفي مُرمّز كحرف لاتيني (الخط {})", g.font));
        }
        if text.chars().any(|c| (0xE000..=0xF8FF).contains(&(c as u32)) || c as u32 >= 0xF0000 || c == '\u{FFFD}' || (c.is_control() && c != '\t')) {
            push_problem(&mut out.problems, "رموز خاصة بالخط بدل الحروف (مثل خطوط المصحف المصوّرة)".into());
        }
        if text.chars().all(is_mark) {
            marks.push((i, g, text));
        } else {
            bases.push(Unit { idx: i, text, x0: g.x0, x1: g.x1, y: g.y, size: g.size.max(1.0), marks: vec![] });
        }
    }
    if margin_marks > 0 {
        out.notes.push("في رأس الصفحة أو ذيلها رمز بخط زخرفي لا يُعرف نصه (غالباً رقم الصفحة): اعرض الصفحة الأصلية لرؤيته".into());
    }
    if no_unicode > 0 {
        push_problem(&mut out.problems, format!("{no_unicode} حرفاً بدون ترميز نصي في الخط"));
    }
    out.glyph_count = bases.len() + marks.len();

    // 2. attach marks
    for (mi, g, text) in &marks {
        // First choice: the stream neighbours of the mark (the letters drawn
        // just before and just after it, only marks between). If exactly one
        // of them holds the mark strictly inside its box on the page, the mark
        // is its. Stream order and position agree, so this also places marks
        // on wide letters and ligatures («ضْ», «لَا»), whose marks sit
        // mid-glyph. A mark on a letter's right edge is left out: in
        // visual-order streams (Word) that is the next letter's mark.
        let after = bases.iter().position(|b| b.idx > *mi);
        let before = match after {
            Some(0) => None,
            Some(k) => Some(k - 1),
            None => bases.len().checked_sub(1),
        };
        let holds = |bi: usize| {
            let b = &bases[bi];
            let (lo, hi) = (b.idx.min(*mi), b.idx.max(*mi));
            let s = b.size.max(g.size);
            (lo + 1..hi).all(|k| marks.iter().any(|(m, _, _)| *m == k))
                && !b.text.trim().is_empty()
                && (b.y - g.y).abs() <= 0.7 * s
                && g.x0 >= b.x0 - 0.05 * s
                && g.x0 <= b.x1 - 0.1 * s
        };
        let hits: Vec<usize> = [before, after].into_iter().flatten().filter(|&bi| holds(bi)).collect();
        if hits.len() == 1 {
            bases[hits[0]].marks.push((*mi, text.clone()));
            continue;
        }
        let mut best: Option<(usize, f64)> = None;
        for (bi, b) in bases.iter().enumerate() {
            if b.text.trim().is_empty() || (b.y - g.y).abs() > 0.7 * b.size.max(g.size) {
                continue;
            }
            let d = (b.x0 - g.x0).abs() + 0.01 * (b.y - g.y).abs();
            if best.map_or(true, |(_, bd)| d < bd) {
                best = Some((bi, d));
            }
        }
        match best {
            Some((bi, d)) if d <= 0.6 * bases[bi].size => {
                // The base must be the stream neighbour of the mark (other marks skipped).
                let b_idx = bases[bi].idx;
                let lo = b_idx.min(*mi);
                let hi = b_idx.max(*mi);
                let between_ok = (lo + 1..hi).all(|k| marks.iter().any(|(m, _, _)| *m == k));
                if !between_ok {
                    if std::env::var("PDFAR_DEBUG").is_ok() {
                        let mids: Vec<String> = (lo + 1..hi).map(|k| format!("{:?}@{:.1}", pg.glyphs[k].text, pg.glyphs[k].x0)).collect();
                        eprintln!("mark {:?} x={:.1} y={:.1} base {:?} [{:.1},{:.1}] idx {}..{} between {:?}", text, g.x0, g.y, bases[bi].text, bases[bi].x0, bases[bi].x1, b_idx, mi, mids);
                    }
                    push_problem(&mut out.problems, "موضع بعض الحركات غير مؤكد".into());
                }
                bases[bi].marks.push((*mi, text.clone()));
            }
            _ => {
                if std::env::var("PDFAR_DEBUG").is_ok() {
                    eprintln!("orphan mark {:?} x={:.1} y={:.1} size={:.1} best={:?}", text, g.x0, g.y, g.size, best.map(|(bi, d)| (bases[bi].text.clone(), bases[bi].x0, d)));
                }
                push_problem(&mut out.problems, "حركة لا يُعرف حرفها".into())
            }
        }
    }
    for b in bases.iter_mut() {
        b.marks.sort_by_key(|m| m.0);
    }

    // 3. lines by baseline
    let mut order: Vec<usize> = (0..bases.len()).collect();
    order.sort_by(|a, b| bases[*b].y.partial_cmp(&bases[*a].y).unwrap());
    let mut groups: Vec<Vec<usize>> = Vec::new();
    let mut gy = f64::NAN;
    for i in order {
        let b = &bases[i];
        if groups.is_empty() || (gy - b.y).abs() > 0.35 * b.size {
            groups.push(vec![]);
            gy = b.y;
        }
        groups.last_mut().unwrap().push(i);
    }

    let mut placed = 0usize;
    for mut g in groups {
        g.sort_by(|a, b| bases[*b].x0.partial_cmp(&bases[*a].x0).unwrap().then(bases[*a].idx.cmp(&bases[*b].idx)));
        // Column / table detection: a big horizontal hole inside a line.
        let width = pg.width.max(1.0);
        for w in g.windows(2) {
            let (r, l) = (&bases[w[0]], &bases[w[1]]);
            if r.x0 - l.x1 > 0.12 * width {
                push_problem(&mut out.problems, "تخطيط بأعمدة أو جدول".into());
            }
        }
        let mut toks: Vec<String> = Vec::with_capacity(g.len());
        for (k, i) in g.iter().enumerate() {
            let b = &bases[*i];
            // A visible gap with no space glyph (Word moves the pen instead of
            // drawing a space, e.g. between «)» and «248») is a word space.
            if k > 0 {
                let r = &bases[g[k - 1]];
                let gap = r.x0 - b.x1;
                if gap > 0.25 * b.size.max(r.size) && !r.text.trim().is_empty() && !b.text.trim().is_empty() {
                    toks.push(" ".into());
                }
            }
            let mut s = b.text.clone();
            for (_, m) in &b.marks {
                s.push_str(m);
            }
            toks.push(s);
        }
        placed += g.iter().map(|i| 1 + bases[*i].marks.len()).sum::<usize>();
        // Bidi classes (simplified UBA for an RTL paragraph):
        //   L = Latin letter, D = digit, J = number/URL joiner, S = space, R = rest.
        // A left-to-right run starts at L or D and continues over L/D, over joiners
        // between two L/D, and over spaces only between Latin words (rule N1:
        // a space between two strong-L chars is L; numbers act as R for spaces,
        // so «248 / 252» stays two runs, as Word draws it).
        #[derive(PartialEq, Clone, Copy)]
        enum C {
            L,
            D,
            J,
            S,
            R,
        }
        let class = |t: &str| -> C {
            let c = t.chars().next().unwrap_or(' ');
            if c.is_whitespace() {
                C::S
            } else if c.is_ascii_digit() || matches!(c as u32, 0x0660..=0x0669 | 0x06F0..=0x06F9) {
                C::D
            } else if is_ltr_char(c) {
                C::L
            } else if t.chars().count() == 1 && is_ltr_joiner(c) {
                C::J
            } else {
                C::R
            }
        };
        let cls: Vec<C> = toks.iter().map(|t| class(t)).collect();
        let mut res: Vec<String> = Vec::new();
        let mut i = 0;
        while i < toks.len() {
            if cls[i] == C::L || cls[i] == C::D {
                let mut j = i;
                let mut latin = cls[i] == C::L;
                loop {
                    let k = j + 1;
                    if k >= toks.len() {
                        break;
                    }
                    match cls[k] {
                        C::L | C::D => {
                            latin |= cls[k] == C::L;
                            j = k;
                        }
                        C::J | C::S => {
                            let mut m = k;
                            let mut has_space = false;
                            while m < toks.len() && (cls[m] == C::J || cls[m] == C::S) {
                                has_space |= cls[m] == C::S;
                                m += 1;
                            }
                            let next_ok = m < toks.len() && (cls[m] == C::L || (cls[m] == C::D && !has_space));
                            if next_ok && (!has_space || (latin && cls[m] == C::L)) {
                                j = m;
                                latin |= cls[m] == C::L;
                            } else {
                                break;
                            }
                        }
                        C::R => break,
                    }
                }
                for t in toks[i..=j].iter().rev() {
                    res.push(t.clone());
                }
                i = j + 1;
            } else {
                let t = &toks[i];
                if t.chars().count() == 1 {
                    res.push(mirror(t.chars().next().unwrap()).to_string());
                } else {
                    res.push(t.clone());
                }
                i += 1;
            }
        }
        let raw: String = res.concat();
        let text = raw.split_whitespace().collect::<Vec<_>>().join(" ");
        let ink: Vec<&Unit> = g.iter().map(|i| &bases[*i]).filter(|b| !b.text.trim().is_empty()).collect();
        if ink.is_empty() {
            continue;
        }
        let mut sizes: Vec<f64> = ink.iter().map(|b| b.size).collect();
        sizes.sort_by(|a, b| a.partial_cmp(b).unwrap());
        out.lines.push(Line {
            text,
            x0: ink.iter().map(|b| b.x0).fold(f64::MAX, f64::min),
            x1: ink.iter().map(|b| b.x1).fold(f64::MIN, f64::max),
            y: ink.iter().map(|b| b.y).sum::<f64>() / ink.len() as f64,
            size: sizes[sizes.len() / 2],
        });
    }
    // 4. glyph accounting: every glyph placed exactly once
    let attached: usize = bases.iter().map(|b| b.marks.len()).sum();
    if placed != bases.len() + attached || attached > marks.len() {
        push_problem(&mut out.problems, "عدد الحروف الناتجة لا يساوي عدد الحروف المرسومة".into());
    }
    // 5. structural checks on the result
    for l in &out.lines {
        // Word ligatures (U+FDF0..FDFF, e.g. ﷺ) and ornate parentheses are kept on purpose.
        if l.text.chars().any(|c| is_presentation_form(c) && !matches!(c as u32, 0xFDF0..=0xFDFF | 0xFD3E | 0xFD3F)) {
            push_problem(&mut out.problems, "بقيت أشكال حروف غير محوّلة".into());
        }
        if l.text.chars().any(is_suspicious_lookalike) {
            push_problem(&mut out.problems, "حروف شبيهة (مثل ہ) تدل على خريطة خط تالفة".into());
        }
        if l.text.split(' ').any(|w| w.chars().next().is_some_and(is_mark)) {
            push_problem(&mut out.problems, "كلمة تبدأ بحركة".into());
        }
        if l.text.chars().any(|c| ('\u{00C0}'..='\u{00FF}').contains(&c)) && l.text.chars().any(|c| ('\u{0600}'..='\u{06FF}').contains(&c)) {
            push_problem(&mut out.problems, "حروف لاتينية غريبة داخل نص عربي (ترميز خط قديم)".into());
        }
    }
    out
}

#[derive(Debug, Clone, Serialize)]
pub struct Paragraph {
    pub text: String,
    /// Index of the first and last PDF line of the paragraph.
    pub first_line: usize,
    pub last_line: usize,
}

/// Joins PDF lines into paragraphs for reflow. Deterministic rule: a line
/// continues into the next one when it reaches the left text margin (justified
/// right-to-left text), the vertical gap is normal and the font size is the same.
/// Only line breaks are affected; the characters are never changed.
pub fn paragraphs(lines: &[Line]) -> Vec<Paragraph> {
    if lines.is_empty() {
        return vec![];
    }
    let left = lines.iter().map(|l| l.x0).fold(f64::MAX, f64::min);
    let right = lines.iter().map(|l| l.x1).fold(f64::MIN, f64::max);
    let width = (right - left).max(1.0);
    let mut gaps: Vec<f64> = lines.windows(2).map(|w| w[0].y - w[1].y).filter(|g| *g > 0.0).collect();
    gaps.sort_by(|a, b| a.partial_cmp(b).unwrap());
    let typical_gap = if gaps.is_empty() { f64::MAX } else { gaps[gaps.len() / 2] };
    let mut out: Vec<Paragraph> = Vec::new();
    let mut cur = Paragraph { text: lines[0].text.clone(), first_line: 0, last_line: 0 };
    for i in 1..lines.len() {
        let (a, b) = (&lines[i - 1], &lines[i]);
        let full = a.x0 <= left + 0.04 * width && a.x1 >= right - 0.04 * width;
        let gap_ok = a.y - b.y <= 1.5 * typical_gap && a.y > b.y;
        let same_size = (a.size - b.size).abs() <= 0.1 * a.size;
        let separator = |t: &str| t.chars().all(|c| c == 'ـ' || c == '_' || c == '-' || c == ' ');
        if full && gap_ok && same_size && !separator(&a.text) && !separator(&b.text) {
            cur.text.push(' ');
            cur.text.push_str(&b.text);
            cur.last_line = i;
        } else {
            out.push(cur);
            cur = Paragraph { text: b.text.clone(), first_line: i, last_line: i };
        }
    }
    out.push(cur);
    out
}

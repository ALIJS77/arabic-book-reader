//! Quran verse detection: IDENTIFY and INFORM, never replace.
//!
//! One exception, asked for by the owner: the machine reading (OCR) of a scanned
//! page. There the text is a guess anyway, and a verse that is surely
//! recognised is shown from the Mushaf, marked as such ([`restore_verses`]).
//! The text of a real PDF, and the picture of a scanned page, stay as they are.
//!
//! Books spell verses their own way («فَلَوْلاَ», «اُولُواْ», «حَرَجاً») while the
//! Tanzil Mushaf text writes «فَلَوْلَا», «أُولُو», «حَرَجًا». The book's text is what
//! is displayed; this module only finds which verse a quoted passage is, and
//! lists where its letters differ from the Mushaf, so the reader can check.
//! Matching uses a "skeleton" key (no marks, unified alef/hamza/ya/teh marbuta)
//! that is never displayed.

use serde::Serialize;
use std::collections::HashMap;
use std::sync::OnceLock;

const QURAN_TXT: &str = include_str!("../data/quran_simple.txt");
const CHAPTERS_TXT: &str = include_str!("../data/chapters.txt");

/// Matching key of a word: Arabic letters only, marks/tatweel removed,
/// alef/hamza/ya/teh-marbuta forms unified, hamza on the line dropped.
pub fn skeleton(word: &str) -> String {
    let mut s = String::new();
    for c in crate::normalize::normalize_str(word).chars() {
        let m = match c {
            'أ' | 'إ' | 'آ' | 'ٱ' | 'ا' => 'ا',
            'ى' | 'ئ' | 'ي' => 'ي',
            'ؤ' | 'و' => 'و',
            'ة' | 'ه' => 'ه',
            'ء' | '\u{0640}' => continue,
            c if ('\u{0621}'..='\u{064A}').contains(&c) => c,
            _ => continue,
        };
        s.push(m);
    }
    s
}

fn strip_edges(w: &str) -> String {
    let is_word = |c: char| c.is_alphanumeric() || crate::normalize::is_mark(c) || c == '\u{0640}';
    w.trim_matches(|c: char| !is_word(c)).to_string()
}

pub struct Quran {
    verses: Vec<(u16, u16, String)>,
    words: Vec<(String, String, u32)>, // skeleton, full, verse index
    by_skel: HashMap<String, Vec<u32>>,
    pub chapter_names: Vec<String>,
    chapter_by_skel: HashMap<String, u16>,
}

pub fn quran() -> &'static Quran {
    static Q: OnceLock<Quran> = OnceLock::new();
    Q.get_or_init(|| {
        let mut verses = Vec::new();
        let mut words = Vec::new();
        let mut by_skel: HashMap<String, Vec<u32>> = HashMap::new();
        for line in QURAN_TXT.lines() {
            let mut p = line.splitn(3, '\t');
            let (Some(s), Some(a), Some(t)) = (p.next(), p.next(), p.next()) else { continue };
            let vi = verses.len() as u32;
            verses.push((s.parse().unwrap_or(0), a.parse().unwrap_or(0), t.to_string()));
            for w in t.split_whitespace() {
                let sk = skeleton(w);
                if sk.is_empty() {
                    continue;
                }
                by_skel.entry(sk.clone()).or_default().push(words.len() as u32);
                words.push((sk, strip_edges(w), vi));
            }
        }
        let mut chapter_names = vec![String::new(); 114];
        let mut chapter_by_skel = HashMap::new();
        for line in CHAPTERS_TXT.lines() {
            let mut p = line.splitn(2, '\t');
            let (Some(n), Some(name)) = (p.next(), p.next()) else { continue };
            let n: u16 = n.trim().parse().unwrap_or(0);
            if (1..=114).contains(&n) {
                chapter_names[n as usize - 1] = name.trim().to_string();
                chapter_by_skel.insert(skeleton(name), n);
            }
        }
        Quran { verses, words, by_skel, chapter_names, chapter_by_skel }
    })
}

#[derive(Debug, Clone, Serialize)]
pub struct VerseMatch {
    /// The passage exactly as written in the book.
    pub book_text: String,
    pub sura: u16,
    pub sura_name: String,
    pub aya_from: u16,
    pub aya_to: u16,
    /// Mushaf (Tanzil) text of the matched verses, for comparison only.
    pub mushaf_text: String,
    /// Words whose letters differ: (book, mushaf); empty side = missing word.
    pub letter_diffs: Vec<(String, String)>,
    /// Words with the same letters but different marks/spelling conventions.
    pub mark_diff_words: usize,
    pub book_words: usize,
    /// Other places where the same words occur (the passage is ambiguous).
    pub also_in: Vec<String>,
    /// The book's own citation, e.g. "هود/116", and whether it agrees.
    pub citation: Option<String>,
    pub citation_agrees: Option<bool>,
}

/// Result of aligning the book's words with a stretch of the Quran.
struct Alignment {
    cost: u32,
    matches: usize,
    first: usize, // first/last aligned Quran word (global index)
    last: usize,
    letter_diffs: Vec<(String, String)>,
    mark_diff_words: usize,
}

impl Quran {
    /// Semi-global edit alignment of the book words against `self.words[lo..hi]`:
    /// Quran words before and after the quoted part are free (partial quotes),
    /// everything else costs 1 (a different, missing or extra word).
    fn align(&self, book: &[(String, String)], lo: usize, hi: usize) -> Option<Alignment> {
        let q = &self.words[lo..hi];
        let (a, b) = (book.len(), q.len());
        if a == 0 || b == 0 {
            return None;
        }
        let mut e = vec![vec![0u32; b + 1]; a + 1];
        for i in 0..=a {
            e[i][b] = (a - i) as u32;
        }
        for i in (0..a).rev() {
            for j in (0..b).rev() {
                let sub = e[i + 1][j + 1] + u32::from(book[i].1 != q[j].0);
                e[i][j] = sub.min(e[i + 1][j] + 1).min(e[i][j + 1] + 1);
            }
        }
        let start = (0..b).min_by_key(|j| (e[0][*j], *j))?;
        let cost = e[0][start];
        let (mut i, mut j) = (0, start);
        let mut al = Alignment { cost, matches: 0, first: usize::MAX, last: 0, letter_diffs: vec![], mark_diff_words: 0 };
        while i < a {
            if j < b && e[i][j] == e[i + 1][j + 1] + u32::from(book[i].1 != q[j].0) {
                if book[i].1 != q[j].0 {
                    al.letter_diffs.push((book[i].0.clone(), q[j].1.clone()));
                } else {
                    al.matches += 1;
                    if book[i].0 != q[j].1 {
                        al.mark_diff_words += 1;
                    }
                }
                al.first = al.first.min(lo + j);
                al.last = lo + j;
                i += 1;
                j += 1;
            } else if j >= b || e[i][j] == e[i + 1][j] + 1 {
                al.letter_diffs.push((book[i].0.clone(), String::new()));
                i += 1;
            } else {
                // a Quran word inside the quoted part that the book leaves out
                al.letter_diffs.push((String::new(), q[j].1.clone()));
                j += 1;
            }
        }
        if al.first == usize::MAX {
            return None;
        }
        Some(al)
    }

    pub fn verse_count(&self) -> usize {
        self.verses.len()
    }

    pub fn verse_text(&self, sura: u16, aya: u16) -> Option<&str> {
        self.verses.iter().find(|v| v.0 == sura && v.1 == aya).map(|v| v.2.as_str())
    }

    fn place_name(&self, word: usize) -> String {
        let v = &self.verses[self.words[word].2 as usize];
        format!("{} {}", self.chapter_names.get(v.0 as usize - 1).cloned().unwrap_or_default(), v.1)
    }

    /// Finds which verse(s) a passage is. None when it is not confidently Quran.
    pub fn match_passage(&self, passage: &str) -> Option<VerseMatch> {
        self.match_passage_hint(passage, None)
    }

    /// Same, preferring the place the book cites (sura, aya) when the passage
    /// occurs in several places equally well.
    pub fn match_passage_hint(&self, passage: &str, hint: Option<(u16, u16)>) -> Option<VerseMatch> {
        let book: Vec<(String, String)> = passage
            .split_whitespace()
            .map(|w| (strip_edges(w), skeleton(w)))
            .filter(|(_, s)| !s.is_empty())
            .collect();
        let n = book.len();
        if n < 3 {
            return None;
        }
        // vote for the diagonal (quran position − book position)
        let mut votes: HashMap<i64, u32> = HashMap::new();
        for (i, (_, sk)) in book.iter().enumerate() {
            if let Some(ps) = self.by_skel.get(sk) {
                for p in ps {
                    *votes.entry(*p as i64 - i as i64).or_default() += 1;
                }
            }
        }
        let maxv = *votes.values().max()?;
        if maxv < 3 || (maxv as f64) < 0.4 * n as f64 {
            return None;
        }
        let mut cands: Vec<i64> = votes.iter().filter(|(_, v)| **v + 1 >= maxv).map(|(d, _)| *d).collect();
        cands.sort();
        let slack = 4 + n / 5;
        let mut scored: Vec<Alignment> = cands
            .iter()
            .take(400)
            .filter_map(|d| {
                let lo = (*d - slack as i64).max(0) as usize;
                let hi = ((*d + (n + slack) as i64).max(0) as usize).min(self.words.len());
                if lo >= hi {
                    None
                } else {
                    self.align(&book, lo, hi)
                }
            })
            .collect();
        let best = scored.iter().map(|x| (x.cost, x.last - x.first)).min()?;
        scored.retain(|x| (x.cost, x.last - x.first) == best);
        scored.sort_by_key(|x| (x.first, x.last));
        scored.dedup_by_key(|x| (x.first, x.last));
        let al = &scored[0];
        if al.matches < 3 || (al.matches as f64) < 0.6 * n as f64 {
            return None;
        }
        // Several equally good places (a phrase repeated in the Quran): prefer the
        // one the book cites; otherwise the first, and say it is ambiguous.
        let pick = hint
            .and_then(|(hs, ha)| {
                scored.iter().position(|x| {
                    let (va, vb) = (&self.verses[self.words[x.first].2 as usize], &self.verses[self.words[x.last].2 as usize]);
                    va.0 == hs && vb.0 == hs && va.1 <= ha && ha <= vb.1
                })
            })
            .unwrap_or(0);
        let also_in: Vec<String> = scored.iter().enumerate().filter(|(k, _)| *k != pick).take(5).map(|(_, x)| self.place_name(x.first)).collect();
        let al = &scored[pick];
        let (va, vb) = (self.words[al.first].2 as usize, self.words[al.last].2 as usize);
        let sura = self.verses[va].0;
        if self.verses[vb].0 != sura {
            return None; // spans two suras: not trusted
        }
        let mushaf_text = (va..=vb).map(|v| format!("{} ﴿{}﴾", self.verses[v].2, self.verses[v].1)).collect::<Vec<_>>().join(" ");
        Some(VerseMatch {
            book_text: passage.trim().to_string(),
            sura,
            sura_name: self.chapter_names.get(sura as usize - 1).cloned().unwrap_or_default(),
            aya_from: self.verses[va].1,
            aya_to: self.verses[vb].1,
            mushaf_text,
            letter_diffs: al.letter_diffs.clone(),
            mark_diff_words: al.mark_diff_words,
            book_words: n,
            also_in,
            citation: None,
            citation_agrees: None,
        })
    }

    pub fn chapter_by_name(&self, name: &str) -> Option<u16> {
        let mut sk = skeleton(name);
        if let Some(rest) = sk.strip_prefix("سوره") {
            sk = rest.to_string();
        }
        self.chapter_by_skel.get(&sk).copied()
    }
}

fn parse_number(s: &str) -> Option<u16> {
    let digits: String = s
        .chars()
        .filter_map(|c| match c {
            '0'..='9' => Some(c),
            '\u{0660}'..='\u{0669}' => char::from_u32(c as u32 - 0x0660 + '0' as u32),
            '\u{06F0}'..='\u{06F9}' => char::from_u32(c as u32 - 0x06F0 + '0' as u32),
            _ => None,
        })
        .collect();
    digits.parse().ok()
}

/// Finds quoted verses («{ … }» or «﴿ … ﴾») in a paragraph and identifies them.
pub fn find_verses(paragraph: &str) -> Vec<VerseMatch> {
    find_verses_at(paragraph).into_iter().map(|x| x.1).collect()
}

/// Same as [`find_verses`], with the char index of each opening bracket.
pub fn find_verses_at(paragraph: &str) -> Vec<(usize, VerseMatch)> {
    let q = quran();
    let chars: Vec<char> = paragraph.chars().collect();
    let mut out = vec![];
    let mut i = 0;
    while i < chars.len() {
        let close = match chars[i] {
            '{' => '}',
            '\u{FD3F}' => '\u{FD3E}', // ﴿ … ﴾
            _ => {
                i += 1;
                continue;
            }
        };
        let Some(rel) = chars[i + 1..].iter().position(|c| *c == close) else { break };
        let end = i + 1 + rel;
        let inner: String = chars[i + 1..end].iter().collect();
        // the book's citation right after the verse: «(هود/116)»
        let after: String = chars[end + 1..chars.len().min(end + 60)].iter().collect();
        let mut cite: Option<(String, Option<u16>, Option<u16>)> = None;
        if let (Some(o), Some(c)) = (after.find('('), after.find(')')) {
            if o < c && after[..o].trim().is_empty() {
                let text = after[o + 1..c].trim().to_string();
                if let Some((name, num)) = text.split_once('/') {
                    cite = Some((text.replace(' ', ""), q.chapter_by_name(name.trim()), parse_number(num)));
                }
            }
        }
        let hint = cite.as_ref().and_then(|c| Some((c.1?, c.2?)));
        if let Some(mut m) = q.match_passage_hint(&inner, hint) {
            if let Some((text, ch, aya)) = cite {
                m.citation = Some(text);
                m.citation_agrees = Some(ch == Some(m.sura) && aya.is_some_and(|a| a >= m.aya_from && a <= m.aya_to));
            }
            out.push((i, m));
        }
        i = end + 1;
    }
    out
}

/// A verse recognised in the OCR of a scanned page.
#[derive(Debug, Clone, Serialize)]
pub struct Restored {
    pub sura: u16,
    pub sura_name: String,
    pub aya_from: u16,
    pub aya_to: u16,
    /// First and last OCR word of the passage.
    pub first: usize,
    pub last: usize,
    /// (OCR word, the same word from the Mushaf). A word of the passage that is
    /// not sure is not listed: it stays as it was read.
    pub words: Vec<(usize, String)>,
    pub also_in: Vec<String>,
}

/// An OCR word: letters and marks, with what is written `before` and `after`.
struct Tok {
    at: usize,
    before: String,
    after: String,
    keys: [String; 2],
    sure: bool,
    /// inside ﴿ … ﴾ or { … }
    quoted: bool,
    /// first / last word there
    starts: bool,
    ends: bool,
    /// right after an opening / right before a closing bracket or quotation mark
    opens: bool,
    closes: bool,
}

fn letters(s: &str) -> usize {
    s.chars().count()
}

/// Letters that have to change to turn one word into the other.
fn distance(a: &str, b: &str) -> usize {
    let (a, b): (Vec<char>, Vec<char>) = (a.chars().collect(), b.chars().collect());
    let mut row: Vec<usize> = (0..=b.len()).collect();
    for i in 1..=a.len() {
        let mut diag = row[0];
        row[0] = i;
        for j in 1..=b.len() {
            let sub = diag + usize::from(a[i - 1] != b[j - 1]);
            diag = row[j];
            row[j] = sub.min(row[j] + 1).min(row[j - 1] + 1);
        }
    }
    row[b.len()]
}

const OPEN: [char; 7] = ['\u{FD3F}', '{', '«', '(', '[', '"', '“'];
const CLOSE: [char; 7] = ['\u{FD3E}', '}', '»', ')', ']', '"', '”'];

fn tokens(read: &[(String, u32)]) -> Vec<Tok> {
    let mut out: Vec<Tok> = vec![];
    let mut opens = false;
    // where a ﴿ or { stands and is closed again: a bracket that was misread must
    // not make a verse of all that follows
    let mut spans: Vec<(usize, usize)> = vec![];
    let mut open: Option<usize> = None;
    let mut starts = false;
    for (at, (text, conf)) in read.iter().enumerate() {
        let ch: Vec<char> = text.chars().collect();
        let letter = |c: &char| ('\u{0621}'..='\u{064A}').contains(c) && *c != '\u{0640}' || *c == 'ٱ';
        let part = |c: &char| letter(c) || crate::normalize::is_mark(*c) || *c == '\u{0640}';
        let (a, b) = match (ch.iter().position(letter), ch.iter().rposition(part)) {
            (Some(a), Some(b)) if b >= a => (a, b + 1),
            _ => (ch.len(), ch.len()),
        };
        for c in &ch[..a] {
            match c {
                '\u{FD3F}' | '{' => (open, starts) = (Some(out.len()), true),
                '\u{FD3E}' | '}' => spans.extend(open.take().map(|a| (a, out.len()))),
                _ => {}
            }
            if OPEN.contains(c) {
                opens = true;
            } else if CLOSE.contains(c) {
                if let Some(t) = out.last_mut() {
                    t.closes = true;
                }
            }
        }
        if a == ch.len() {
            continue; // a number or a sign
        }
        let core: String = ch[a..b].iter().collect();
        let whole = ch[a..b].iter().all(part);
        let key = |s: &str| if whole { skeleton(s) } else { String::new() };
        // the small alef is written out by the Mushaf text: السمٰوات, الصلوٰة
        let long = core.replace("وٰ", "ا").replace("ىٰ", "ى").replace('ٰ', "ا");
        let after: String = ch[b..].iter().collect();
        out.push(Tok {
            at,
            before: ch[..a].iter().collect(),
            keys: [key(&core), key(&long)],
            sure: *conf >= 70,
            quoted: false,
            starts: std::mem::take(&mut starts),
            ends: after.contains(['\u{FD3E}', '}']),
            opens: std::mem::take(&mut opens),
            closes: after.contains(CLOSE),
            after,
        });
        for c in &ch[b..] {
            match c {
                '\u{FD3F}' | '{' => (open, starts) = (Some(out.len()), true),
                '\u{FD3E}' | '}' => spans.extend(open.take().map(|a| (a, out.len()))),
                _ => {}
            }
            opens |= OPEN.contains(c) && !CLOSE.contains(c);
        }
    }
    for (a, b) in spans {
        out[a..b].iter_mut().for_each(|t| t.quoted = true);
    }
    out
}

/// OCR words against consecutive words of the Quran.
#[derive(Clone)]
struct Run {
    first: usize, // tokens
    last: usize,
    q0: usize, // Quran words
    q1: usize,
    exact: usize,
    letters: usize,
    changed: usize,
    words: Vec<(usize, Option<String>)>, // token, its word from the Mushaf
}

impl Quran {
    fn same(&self, t: &Tok, q: usize) -> bool {
        let k = &self.words[q].0;
        if t.keys.contains(k) {
            return true;
        }
        let bare = |s: &str| s.replace('ا', "");
        // an alef the book does not write (السموات), or a small one not read
        letters(&bare(k)) >= 4 && bare(&t.keys[0]) == bare(k)
    }

    /// The Mushaf word for a misread word; None when the book itself may well
    /// have the other word (وما / فما, من / عن).
    fn misread(&self, t: &Tok, q: usize) -> Option<String> {
        let (a, b) = (&t.keys[0], &self.words[q].0);
        let n = letters(a).min(letters(b));
        // a good word that was read surely: outside verse brackets the book may be
        // telling the verse in its own words («إذا أصابته مصيبة قال»)
        if n < 2 || (t.sure && (n < 3 || !t.quoted) && self.by_skel.contains_key(a)) {
            return None;
        }
        let first = |s: &str| s.strip_prefix(['و', 'ف']).unwrap_or(s).to_string();
        if first(a) == first(b) || first(a) == *b || *a == first(b) {
            return None;
        }
        let most = letters(b).div_ceil(4) + usize::from(!t.sure);
        (distance(a, b) <= most.min(n - 1)).then(|| self.words[q].1.clone())
    }

    fn sura_of(&self, q: usize) -> u16 {
        self.verses[self.words[q].2 as usize].0
    }

    fn run(&self, toks: &[Tok], first: usize, q0: usize) -> Run {
        let sura = self.sura_of(q0);
        let inside = |q: usize| q < self.words.len() && self.sura_of(q) == sura;
        let full = |q: usize| Some(self.words[q].1.clone());
        let mut r = Run {
            first,
            last: first,
            q0,
            q1: q0,
            exact: 1,
            letters: letters(&self.words[q0].0),
            changed: 0,
            words: vec![(first, full(q0))],
        };
        loop {
            let (i, q) = (r.last + 1, r.q1 + 1);
            if i >= toks.len() || !inside(q) || toks[i].starts || toks[r.last].ends {
                break;
            }
            let same = |i: usize, q: usize| i < toks.len() && inside(q) && self.same(&toks[i], q);
            if same(i, q) {
                r.words.push((i, full(q)));
                (r.last, r.q1) = (i, q);
                r.exact += 1;
                r.letters += letters(&self.words[q].0);
                continue;
            }
            // two words read as one, one word read as two
            if inside(q + 1) && toks[i].keys[0] == format!("{}{}", self.words[q].0, self.words[q + 1].0) {
                r.words.push((i, Some(format!("{} {}", self.words[q].1, self.words[q + 1].1))));
                (r.last, r.q1) = (i, q + 1);
                r.exact += 1;
                r.letters += letters(&toks[i].keys[0]);
                continue;
            }
            if i + 1 < toks.len() && !toks[i].keys[0].is_empty() && format!("{}{}", toks[i].keys[0], toks[i + 1].keys[0]) == self.words[q].0 {
                r.words.extend([(i, None), (i + 1, None)]);
                (r.last, r.q1) = (i + 1, q);
                r.exact += 1;
                r.letters += letters(&self.words[q].0);
                continue;
            }
            // one or two misread words between words that are right, or one that is
            // another word in the book
            let near = |k: usize| self.misread(&toks[i + k], q + k).is_some();
            let gap = (1..=2).find(|g| same(i + g, q + g) && ((0..*g).all(near) || (*g == 1 && r.exact >= 2 && same(i + 2, q + 2))));
            let Some(gap) = gap else { break };
            for k in 0..gap {
                r.words.push((i + k, self.misread(&toks[i + k], q + k)));
                r.changed += 1;
            }
            (r.last, r.q1) = (i + gap - 1, q + gap - 1);
        }
        // between verse brackets the misread words at the ends belong to it too
        while r.first > 0 && r.q0 > 0 && toks[r.first].quoted && !toks[r.first].starts && toks[r.first - 1].quoted && self.sura_of(r.q0 - 1) == sura {
            let Some(w) = self.misread(&toks[r.first - 1], r.q0 - 1) else { break };
            (r.first, r.q0) = (r.first - 1, r.q0 - 1);
            r.words.insert(0, (r.first, Some(w)));
            r.changed += 1;
        }
        while r.last + 1 < toks.len() && inside(r.q1 + 1) && toks[r.last].quoted && !toks[r.last].ends && toks[r.last + 1].quoted {
            let Some(w) = self.misread(&toks[r.last + 1], r.q1 + 1) else { break };
            (r.last, r.q1) = (r.last + 1, r.q1 + 1);
            r.words.push((r.last, Some(w)));
            r.changed += 1;
        }
        r
    }

    /// Whether so much agrees that it can be nothing but the verse.
    fn certain(&self, toks: &[Tok], r: &Run) -> bool {
        let (a, z) = (&toks[r.first], &toks[r.last]);
        let many = if a.quoted && z.quoted { 2 } else { 3 };
        if many * r.changed > r.exact {
            return false;
        }
        if a.quoted && z.quoted {
            return r.exact >= 3 || (r.exact == 2 && a.starts && z.ends && r.letters >= 8);
        }
        // from a verse bracket on whose closing one was not read, or in quotes
        if a.starts || (a.opens && z.closes) {
            return r.exact >= 4 && r.letters >= 14;
        }
        r.exact >= 6 && r.letters >= 22
    }
}

/// The verses in the OCR words of a page (text and confidence, reading order),
/// each with its words from the Mushaf. Signs and numbers around a word are
/// kept. Where the same words stand in several places of the Quran and are
/// written differently there, the word is left as it was read.
pub fn restore_verses(read: &[(String, u32)]) -> Vec<Restored> {
    let q = quran();
    let toks = tokens(read);
    let mut seen = std::collections::HashSet::new();
    let mut runs: Vec<Run> = vec![];
    for i in 0..toks.len() {
        let mut from: Vec<u32> = toks[i].keys.iter().filter_map(|k| q.by_skel.get(k)).flatten().copied().collect();
        from.sort_unstable();
        from.dedup();
        for p in from {
            let p = p as usize;
            if seen.contains(&(i, p)) || !(1..=2).any(|d| i + d < toks.len() && p + d < q.words.len() && q.same(&toks[i + d], p + d)) {
                continue;
            }
            let r = q.run(&toks, i, p);
            let mut at = p;
            for (t, _) in &r.words {
                seen.insert((*t, at));
                at += 1;
            }
            if q.certain(&toks, &r) {
                runs.push(r);
            }
        }
    }
    runs.sort_by_key(|r| (std::cmp::Reverse((r.exact, r.letters)), r.changed, r.q0));
    let mut used = vec![false; toks.len()];
    let mut out = vec![];
    for (k, r) in runs.iter().enumerate() {
        if used[r.first..=r.last].iter().any(|u| *u) {
            continue;
        }
        used[r.first..=r.last].fill(true);
        let others: Vec<&Run> = runs[k + 1..].iter().filter(|o| (o.first, o.last, o.exact) == (r.first, r.last, r.exact)).collect();
        let words = r
            .words
            .iter()
            .filter(|w| others.iter().all(|o| o.words.contains(w)))
            .filter_map(|(t, w)| {
                let t = &toks[*t];
                w.as_ref().map(|w| (t.at, format!("{}{}{}", t.before, w, t.after)))
            })
            .collect();
        let (a, b) = (&q.verses[q.words[r.q0].2 as usize], &q.verses[q.words[r.q1].2 as usize]);
        let mut also_in: Vec<String> = others.iter().map(|o| q.place_name(o.q0)).collect();
        also_in.dedup();
        also_in.truncate(5);
        out.push(Restored {
            sura: a.0,
            sura_name: q.chapter_names.get(a.0 as usize - 1).cloned().unwrap_or_default(),
            aya_from: a.1,
            aya_to: b.1,
            first: toks[r.first].at,
            last: toks[r.last].at,
            words,
            also_in,
        });
    }
    out.sort_by_key(|r| r.first);
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn all_verses_identify_themselves() {
        let q = quran();
        assert_eq!(q.verse_count(), 6236);
        let mut failures = vec![];
        let mut ambiguous = 0;
        for v in &q.verses {
            if v.2.split_whitespace().count() < 3 {
                continue; // too short to identify by words alone (e.g. «الم»)
            }
            // With the citation as a hint, the verse itself must be chosen.
            match q.match_passage_hint(&v.2, Some((v.0, v.1))) {
                Some(m) if m.sura == v.0 && m.aya_from <= v.1 && v.1 <= m.aya_to => {}
                other => failures.push((v.0, v.1, other.map(|m| (m.sura, m.aya_from, m.aya_to)))),
            }
            // Without a hint, the result must contain the passage; a repeated phrase
            // must be flagged as ambiguous.
            let m = q.match_passage(&v.2).unwrap();
            if m.sura != v.0 || v.1 < m.aya_from || v.1 > m.aya_to {
                ambiguous += 1;
                assert!(!m.also_in.is_empty(), "{}:{} matched elsewhere without an ambiguity flag", v.0, v.1);
                let found: String = (m.aya_from..=m.aya_to).filter_map(|a| q.verse_text(m.sura, a)).map(skeleton_line).collect::<Vec<_>>().join(" ");
                assert!(found.contains(&skeleton_line(&v.2)), "{}:{} -> {}:{}", v.0, v.1, m.sura, m.aya_from);
            }
        }
        assert!(failures.is_empty(), "{} verses not identified, e.g. {:?}", failures.len(), &failures[..failures.len().min(5)]);
        eprintln!("{ambiguous} verses also occur word-for-word elsewhere (flagged as ambiguous)");
    }

    fn skeleton_line(s: &str) -> String {
        s.split_whitespace().map(skeleton).collect::<Vec<_>>().join(" ")
    }

    #[test]
    fn book_spelling_still_identified() {
        let m = quran()
            .match_passage("فَلَوْلاَ كَانَ مِنَ الْقُرُونِ مِن قَبْلِكُمْ اُولُواْ بَقِيَّةٍ يَنْهَوْنَ عَنِ الْفَسَادِ فِي الأَرْضِ إِلاَّ قَلِيلاً مِمَّنْ أَنْجَيْنَا مِنْهُمْ وَاتَّبَعَ الَّذِينَ ظَلَمُوا مَآ اُتْرِفُوا فِيهِ وَكَانُوا مُجْرِمِينَ")
            .unwrap();
        assert_eq!((m.sura, m.aya_from, m.aya_to), (11, 116, 116));
        assert_eq!(m.letter_diffs, vec![("اُولُواْ".to_string(), "أُولُو".to_string())]);
    }

    #[test]
    fn non_quran_text_is_not_matched() {
        for t in [
            "أفكر في نفسي أحياناً هل تكفي أحدنا صلة بالأئمة هذه المعرفة البسيطة",
            "وكان الإمام إذا دخل على المتوكل رفعوا له الستر واحترموه بكل وقار",
            "الحمد لله رب العالمين والسلام على النبيين والصديقين وصلوات الله وبركاته",
        ] {
            assert!(quran().match_passage(t).is_none(), "{t}");
        }
    }

    #[test]
    fn citation_parsed() {
        let p = "قال : { لَقَدْ نَصَرَكُمُ اللـه فِي مَوَاطِنَ كَثِيرَةٍ } (التوبة/25) فعددنا";
        let v = find_verses(p);
        assert_eq!(v.len(), 1);
        assert_eq!((v[0].sura, v[0].aya_from), (9, 25));
        assert_eq!(v[0].citation.as_deref(), Some("التوبة/25"));
        assert_eq!(v[0].citation_agrees, Some(true));
    }

    fn restored(text: &str) -> (Vec<Restored>, String) {
        let mut w: Vec<(String, u32)> = text.split_whitespace().map(|x| (x.to_string(), 90)).collect();
        let r = restore_verses(&w);
        for v in &r {
            for (i, t) in &v.words {
                w[*i].0 = t.clone();
            }
        }
        (r, w.into_iter().map(|x| x.0).collect::<Vec<_>>().join(" "))
    }

    #[test]
    fn misread_verses_are_restored() {
        // a page of مكيال المكارم as it was read
        let (r, t) = restored("قال: ﴿الله ور السموات والارض مثل ثوره كمشكوة فيها مِصبَاح﴾ [انا] وقال");
        assert_eq!(r.len(), 1);
        assert_eq!((r[0].sura, r[0].aya_from), (24, 35));
        assert_eq!(t.replace("\u{0651}\u{064e}", "\u{064e}\u{0651}"), "قال: ﴿اللَّهُ نُورُ السَّمَاوَاتِ وَالْأَرْضِ مَثَلُ نُورِهِ كَمِشْكَاةٍ فِيهَا مِصْبَاحٌ﴾ [انا] وقال");
        // the closing bracket was not read
        let (r, t) = restored("تعالى: ﴿الله ور السموات والأرض مثل نوره شكو المشكاة: محمد ﴿فيها مصباح﴾ أنا");
        assert_eq!((r[0].sura, r[0].aya_from, r[0].words.len()), (24, 35, 6));
        assert!(t.contains(" نُورُ ") && t.contains(" شكو المشكاة: محمد "), "{t}");
        // over a number between two verses; its brackets stay
        let (r, t) = restored("«الحمد لله رب العالمين (٢) الرحمن الرحيم (٣) مالك يوم الدين»(١) ثم");
        assert_eq!((r[0].aya_from, r[0].aya_to), (2, 4));
        assert!(t.ends_with("»(١) ثم") && t.contains(" (٢) ") && t.contains(" مَالِكِ "), "{t}");
    }

    #[test]
    fn what_is_not_surely_a_verse_stays() {
        for t in [
            "وقال إن الله على كل شيء قدير وبالإجابة جدير",
            "الحمد لله رب العالمين والصلاة والسلام على محمد وآله الطاهرين",
            "لا إله إلا الله وحده لا شريك له له الملك وله الحمد يحيي ويميت",
        ] {
            assert_eq!(restored(t).1, t);
        }
        let own = "فإن المؤمن إذا أصابته مصيبة قال إنا لله وإنا إليه راجعون";
        let (_, t) = restored(own);
        assert!(t.starts_with("فإن المؤمن إذا أصابته"), "{t}");
        // the book's own word is not turned into the Mushaf's
        let (_, t) = restored("﴿فاتقوا الله ما استطعتم فاسمعوا وأطيعوا وأنفقوا خيرا لأنفسكم﴾");
        assert!(t.contains(" فاسمعوا ") || t.contains("وَاسْمَعُوا"), "{t}");
        assert!(!t.contains("وَاسْمَعُوا"), "{t}");
    }

    #[test]
    fn a_verse_read_right_restores_to_itself() {
        let q = quran();
        for v in q.verses.iter().step_by(7).filter(|v| v.2.split_whitespace().count() >= 6) {
            let bare: String = v.2.chars().filter(|c| !crate::normalize::is_mark(*c)).collect();
            for text in [&v.2, &bare] {
                let (r, t) = restored(&format!("﴿{text}﴾"));
                assert!(!r.is_empty(), "{}:{}", v.0, v.1);
                if r.len() == 1 && r[0].also_in.is_empty() && r[0].words.len() == v.2.split_whitespace().count() {
                    // to the letter: Tanzil's text may not be changed
                    assert_eq!(t, format!("﴿{}﴾", v.2));
                }
            }
        }
    }
}

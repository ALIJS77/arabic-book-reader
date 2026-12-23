//! Quran verse detection: IDENTIFY and INFORM, never replace.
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
}

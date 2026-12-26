//! Reflow for scanned pages without OCR: every word is cut out of the page
//! image *as it is* (same pixels) and the app lays the cut-outs out again at
//! any size. Nothing is recognised, so nothing can be misread; the only thing
//! decided here is *where* lines and words are.
//!
//! Rules that keep it faithful:
//! * every ink component that is plausibly text is kept and assigned to exactly
//!   one line or figure (dots and harakat included); only isolated specks far
//!   from any text and scanner edge shadows are dropped;
//! * when unsure whether a gap is between words or inside a word, the pieces
//!   stay together (a too-long cut-out only reflows less; a split word would
//!   look broken);
//! * anything that is not clearly a text line (pictures, calligraphy, tables)
//!   becomes a figure cut-out shown whole.

use serde::Serialize;

pub struct Gray<'a> {
    pub w: usize,
    pub h: usize,
    pub px: &'a [u8], // w*h, 0 = black
}

#[derive(Clone, Copy, Debug)]
struct Comp {
    x0: i32,
    y0: i32,
    x1: i32, // exclusive
    y1: i32,
    area: u32,
}
impl Comp {
    fn w(&self) -> i32 {
        self.x1 - self.x0
    }
    fn h(&self) -> i32 {
        self.y1 - self.y0
    }
}

#[derive(Serialize, Debug, Clone)]
pub struct WordBox {
    pub x0: u32, // in strip coordinates
    pub x1: u32,
}

#[derive(Serialize, Debug, Clone)]
pub struct LineOut {
    /// row in the strip image
    pub sy: u32,
    pub sh: u32,
    /// baseline, from the top of the row
    pub baseline: u32,
    /// letter height of this line: the page's `unit`, or less in small print
    pub size: f32,
    /// words right-to-left (reading order); x in strip coordinates
    pub words: Vec<WordBox>,
    /// original page position (for "show me where this is")
    pub page_box: [u32; 4],
}

#[derive(Serialize, Debug, Clone)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum Block {
    Paragraph { lines: Vec<LineOut>, centered: bool },
    Figure { sy: u32, sh: u32, sw: u32, page_box: [u32; 4] },
}

#[derive(Serialize, Debug)]
pub struct ScanLayout {
    pub page_w: u32,
    pub page_h: u32,
    /// typical letter height in pixels (used to scale to the user's font size)
    pub unit: f32,
    pub strip_w: u32,
    pub strip_h: u32,
    pub blocks: Vec<Block>,
    /// pieces of ink dropped as specks/edges (for the record)
    pub dropped: u32,
    pub word_gap: f32,
    /// columns/tables: lines have wide internal gaps, so reading order across
    /// the gap is unknown -> the app shows the original page instead
    pub complex: bool,
}

pub fn otsu(px: &[u8]) -> u8 {
    let mut hist = [0u64; 256];
    for &p in px {
        hist[p as usize] += 1;
    }
    let total = px.len() as f64;
    let sum: f64 = hist.iter().enumerate().map(|(i, &c)| i as f64 * c as f64).sum();
    let (mut wb, mut sb, mut best, mut t) = (0f64, 0f64, -1f64, 127u8);
    for i in 0..256 {
        wb += hist[i] as f64;
        if wb == 0.0 {
            continue;
        }
        let wf = total - wb;
        if wf == 0.0 {
            break;
        }
        sb += i as f64 * hist[i] as f64;
        let mb = sb / wb;
        let mf = (sum - sb) / wf;
        let v = wb * wf * (mb - mf) * (mb - mf);
        if v > best {
            best = v;
            t = i as u8;
        }
    }
    t
}

/// 8-connected components via run-length union-find.
/// Returns components and a label image (0 = background, k+1 = comp k).
fn components(g: &Gray, thr: u8) -> (Vec<Comp>, Vec<u32>) {
    struct Run {
        y: i32,
        s: i32,
        e: i32, // exclusive
        id: usize,
    }
    let mut runs: Vec<Run> = Vec::new();
    let mut parent: Vec<usize> = Vec::new();
    fn find(p: &mut [usize], mut a: usize) -> usize {
        while p[a] != a {
            p[a] = p[p[a]];
            a = p[a];
        }
        a
    }
    let mut prev_start = 0usize;
    for y in 0..g.h {
        let row = &g.px[y * g.w..(y + 1) * g.w];
        let cur_start = runs.len();
        let mut x = 0;
        while x < g.w {
            if row[x] <= thr {
                let s = x;
                while x < g.w && row[x] <= thr {
                    x += 1;
                }
                let id = parent.len();
                parent.push(id);
                runs.push(Run { y: y as i32, s: s as i32, e: x as i32, id });
            } else {
                x += 1;
            }
        }
        // union with previous row (8-connectivity)
        if y > 0 {
            let (mut i, mut j) = (prev_start, cur_start);
            let cur_end = runs.len();
            while i < cur_start && j < cur_end {
                let (ps, pe) = (runs[i].s, runs[i].e);
                let (cs, ce) = (runs[j].s, runs[j].e);
                if ps <= ce && cs <= pe {
                    let a = find(&mut parent, runs[i].id);
                    let b = find(&mut parent, runs[j].id);
                    if a != b {
                        parent[a.max(b)] = a.min(b);
                    }
                }
                if pe < ce {
                    i += 1;
                } else {
                    j += 1;
                }
            }
        }
        prev_start = cur_start;
    }
    let mut map = vec![usize::MAX; parent.len()];
    let mut comps: Vec<Comp> = Vec::new();
    let mut labels = vec![0u32; g.w * g.h];
    for r in &runs {
        let root = find(&mut parent, r.id);
        if map[root] == usize::MAX {
            map[root] = comps.len();
            comps.push(Comp { x0: r.s, y0: r.y, x1: r.e, y1: r.y + 1, area: 0 });
        }
        let k = map[root];
        let c = &mut comps[k];
        c.x0 = c.x0.min(r.s);
        c.x1 = c.x1.max(r.e);
        c.y0 = c.y0.min(r.y);
        c.y1 = c.y1.max(r.y + 1);
        c.area += (r.e - r.s) as u32;
        let base = r.y as usize * g.w;
        for x in r.s..r.e {
            labels[base + x as usize] = k as u32 + 1;
        }
    }
    (comps, labels)
}

/// A long thin printed rule: how far it runs, column by column (top, bottom), or
/// None. Letters may stand on it and touch it; then it has to be longer, as a
/// stretched word is a thin stroke with letters on it too.
fn rule_trace(labels: &[u32], gw: usize, k: usize, c: &Comp, unit: f32) -> Option<Vec<(i32, i32)>> {
    if (c.w() as f32) < 6.0 * unit || c.h() as f32 > 2.0 * unit + 0.05 * c.w() as f32 {
        return None;
    }
    let id = k as u32 + 1;
    let thin = (0.25 * unit).max(3.0) as i32;
    // columns with one short stroke in them
    let mut at: Vec<Option<(i32, i32)>> = (c.x0..c.x1)
        .map(|x| {
            let mut ys = (c.y0..c.y1).filter(|&y| labels[y as usize * gw + x as usize] == id);
            let first = ys.next()?;
            let (last, count) = ys.fold((first, 1), |(_, n), y| (y, n + 1));
            (last - first + 1 <= thin && count == last - first + 1).then_some((first, last + 1))
        })
        .collect();
    let clean = at.iter().flatten().count();
    if (clean as f32) < if c.w() as f32 > 10.0 * unit { 0.75 } else { 0.98 } * at.len() as f32 {
        return None;
    }
    // straight: no column far from the middle of its half
    let mids = |v: &[Option<(i32, i32)>]| median(&mut v.iter().flatten().map(|r| (r.0 + r.1) as f32 / 2.0).collect::<Vec<_>>());
    let (l, r) = (mids(&at[..at.len() / 2]), mids(&at[at.len() / 2..]));
    let n = at.len() as f32;
    if (l - r).abs() > 0.04 * n {
        return None;
    }
    let near = 0.2 * unit + 1.0;
    for (i, a) in at.iter_mut().enumerate() {
        let want = l + (r - l) * (i as f32 / n - 0.25) * 2.0;
        if a.is_some_and(|q| ((q.0 + q.1) as f32 / 2.0 - want).abs() > near) {
            *a = None;
        }
    }
    if (at.iter().flatten().count() as f32) < 0.75 * n {
        return None;
    }
    // under the letters it runs on as beside them
    let known: Vec<usize> = (0..at.len()).filter(|&i| at[i].is_some()).collect();
    Some(
        (0..at.len())
            .map(|i| {
                at[i].unwrap_or_else(|| {
                    let j = known.partition_point(|&q| q < i);
                    let (a, b) = (known[j.saturating_sub(1)], known[j.min(known.len() - 1)]);
                    let (p, q) = (at[a].unwrap(), at[b].unwrap());
                    (p.0.min(q.0), p.1.max(q.1))
                })
            })
            .collect(),
    )
}

/// Takes the letters off a rule they touch: they become pieces of their own.
fn lift_off_rule(comps: &mut Vec<Comp>, labels: &mut [u32], gw: usize, k: usize, trace: &[(i32, i32)], unit: f32) {
    let c = comps[k];
    let id = k as u32 + 1;
    let mut open: Option<usize> = None;
    let (mut gap, mut rule) = (0, Comp { x0: c.x0, y0: i32::MAX, x1: c.x1, y1: 0, area: 0 });
    let first_new = comps.len();
    for (i, &(top, end)) in trace.iter().enumerate() {
        let x = c.x0 + i as i32;
        let mut any = false;
        // what sticks out by a pixel is the rough edge of the rule
        let out: Vec<i32> = (c.y0..c.y1).filter(|&y| (y < top - 1 || y > end) && labels[y as usize * gw + x as usize] == id).collect();
        for y in out {
            let n = *open.get_or_insert_with(|| {
                comps.push(Comp { x0: x, y0: y, x1: x + 1, y1: y + 1, area: 0 });
                comps.len() - 1
            });
            let q = &mut comps[n];
            (q.x1, q.y0, q.y1, q.area) = (x + 1, q.y0.min(y), q.y1.max(y + 1), q.area + 1);
            labels[y as usize * gw + x as usize] = n as u32 + 1;
            any = true;
        }
        gap = if any { 0 } else { gap + 1 };
        if gap > 1 {
            open = None;
        }
        for y in c.y0..c.y1 {
            if labels[y as usize * gw + x as usize] == id {
                (rule.y0, rule.y1, rule.area) = (rule.y0.min(y), rule.y1.max(y + 1), rule.area + 1);
            }
        }
    }
    comps[k] = rule;
    // specks go back to the rule
    for n in first_new..comps.len() {
        let q = comps[n];
        if q.area > 0 && ((q.h() as f32) < 0.2 * unit || (q.area as f32) < 0.02 * unit * unit) {
            for y in q.y0..q.y1 {
                for x in q.x0..q.x1 {
                    let l = &mut labels[y as usize * gw + x as usize];
                    if *l == n as u32 + 1 {
                        *l = id;
                    }
                }
            }
            let r = &mut comps[k];
            (r.y0, r.y1, r.area) = (r.y0.min(q.y0), r.y1.max(q.y1), r.area + q.area);
            comps[n] = Comp { x0: q.x0, y0: q.y0, x1: q.x0, y1: q.y0, area: 0 };
        }
    }
}

fn median(v: &mut [f32]) -> f32 {
    if v.is_empty() {
        return 0.0;
    }
    v.sort_by(|a, b| a.partial_cmp(b).unwrap());
    v[v.len() / 2]
}

fn percentile(v: &mut [f32], p: f32) -> f32 {
    if v.is_empty() {
        return 0.0;
    }
    v.sort_by(|a, b| a.partial_cmp(b).unwrap());
    v[((v.len() - 1) as f32 * p).round() as usize]
}

#[derive(Default, Clone)]
struct LineAcc {
    baseline: i32,
    members: Vec<usize>,
    body: Vec<usize>,
    x0: i32,
    y0: i32,
    x1: i32,
    y1: i32,
}
impl LineAcc {
    fn add(&mut self, k: usize, c: &Comp, body: bool) {
        if self.members.is_empty() {
            (self.x0, self.y0, self.x1, self.y1) = (c.x0, c.y0, c.x1, c.y1);
        } else {
            self.x0 = self.x0.min(c.x0);
            self.y0 = self.y0.min(c.y0);
            self.x1 = self.x1.max(c.x1);
            self.y1 = self.y1.max(c.y1);
        }
        self.members.push(k);
        if body {
            self.body.push(k);
        }
    }
}

fn rect_dist(a: &Comp, b: &Comp) -> f32 {
    let dx = (b.x0 - a.x1).max(a.x0 - b.x1).max(0) as f32;
    let dy = (b.y0 - a.y1).max(a.y0 - b.y1).max(0) as f32;
    (dx * dx + dy * dy).sqrt()
}

fn upper_quartile(v: &mut [i32]) -> i32 {
    v.sort_unstable();
    v.get(v.len() * 3 / 4).copied().unwrap_or(0)
}

/// Height of the letters by the ink they hold: half of the page's ink is in
/// pieces at least this tall. Harakat are many but hold little ink.
fn height_by_area(comps: &[Comp], role: &[u8], skip: &[bool], pw: i32, ph: i32) -> f32 {
    let mut v: Vec<(i32, i64)> = comps
        .iter()
        .enumerate()
        .filter(|(k, c)| role[*k] == 0 && !skip[*k] && c.w() < pw / 3 && c.h() < ph / 12)
        .map(|(_, c)| (c.h(), c.area as i64))
        .collect();
    v.sort_unstable();
    let half = v.iter().map(|x| x.1).sum::<i64>() / 2;
    let mut sum = 0;
    for (h, a) in v {
        sum += a;
        if sum >= half {
            return h as f32;
        }
    }
    0.0
}

/// Shaded areas (a grey tint printed as thousands of dots): their boxes. Without
/// this the dots outvote the letters when the letter height is estimated.
fn tints(comps: &[Comp], pw: i32, ph: i32) -> Vec<Comp> {
    let cell = (pw / 20).max(20);
    let dot = pw / 150;
    let (cw, ch) = ((pw / cell + 1) as usize, (ph / cell + 1) as usize);
    let mut cells = vec![(0u32, 0u32); cw * ch]; // dots, other pieces
    for c in comps {
        let e = &mut cells[((c.y0 + c.y1) / 2 / cell) as usize * cw + ((c.x0 + c.x1) / 2 / cell) as usize];
        if c.w().max(c.h()) <= dot { e.0 += 1 } else { e.1 += 1 }
    }
    let mut open: Vec<bool> = cells.iter().map(|&(d, o)| d >= 60 && d >= 8 * o).collect();
    let mut out = vec![];
    for start in 0..open.len() {
        if !open[start] {
            continue;
        }
        let (mut stack, mut count) = (vec![start], 0);
        open[start] = false;
        let (mut x0, mut y0, mut x1, mut y1) = (cw, ch, 0, 0);
        while let Some(i) = stack.pop() {
            let (x, y) = (i % cw, i / cw);
            count += 1;
            (x0, y0, x1, y1) = (x0.min(x), y0.min(y), x1.max(x), y1.max(y));
            for (nx, ny) in [(x.wrapping_sub(1), y), (x + 1, y), (x, y.wrapping_sub(1)), (x, y + 1)] {
                if nx < cw && ny < ch && open[ny * cw + nx] {
                    open[ny * cw + nx] = false;
                    stack.push(ny * cw + nx);
                }
            }
        }
        // a box, not dirt strewn over the page
        if count >= 2 && 2 * count >= (x1 - x0 + 1) * (y1 - y0 + 1) {
            let b = Comp { x0: x0 as i32 * cell, y0: y0 as i32 * cell, x1: (x1 as i32 + 1) * cell, y1: (y1 as i32 + 1) * cell, area: 0 };
            // the exact extent of the dots in and next to these cells
            let mut e = Comp { x0: b.x1, y0: b.y1, x1: b.x0, y1: b.y0, area: 1 };
            for c in comps.iter().filter(|c| c.x0 >= b.x0 && c.x1 <= b.x1 && c.y0 >= b.y0 && c.y1 <= b.y1) {
                e = Comp { x0: e.x0.min(c.x0), y0: e.y0.min(c.y0), x1: e.x1.max(c.x1), y1: e.y1.max(c.y1), area: e.area + c.area };
            }
            out.push(e);
        }
    }
    out
}

/// Analyse a page; returns the layout and the strip image (grayscale, w*h).
pub fn segment(g: &Gray) -> (ScanLayout, u32, u32, Vec<u8>) {
    let thr = otsu(g.px).min(200).max(60);
    let (mut comps, mut labels) = components(g, thr);
    let (pw, ph) = (g.w as i32, g.h as i32);
    let n = comps.len();
    let mut dropped = 0u32;

    // role: 0 undecided, 1 dropped, 2 figure, 3 line
    let mut role = vec![0u8; n];
    let mut owner = vec![usize::MAX; n]; // line or figure index

    // scanner edges: big things touching the border
    for (k, c) in comps.iter().enumerate() {
        let touches = c.x0 <= 1 || c.y0 <= 1 || c.x1 >= pw - 1 || c.y1 >= ph - 1;
        if touches && (c.w() > pw / 4 || c.h() > ph / 4) {
            role[k] = 1;
            dropped += 1;
        }
    }

    let shaded = tints(&comps, pw, ph);
    let in_tint: Vec<bool> = comps.iter().map(|c| shaded.iter().any(|t| rect_dist(c, t) < (pw / 60) as f32 && c.w().max(c.h()) <= pw / 150 || rect_dist(c, t) == 0.0)).collect();

    // typical letter height: median height of the larger half of components
    let letter_height = |least: i32| {
        let pool = || comps.iter().enumerate().filter(|(k, c)| role[*k] == 0 && !in_tint[*k] && c.w().max(c.h()) >= least).map(|(_, c)| c);
        let amed = median(&mut pool().map(|c| c.area as f32).collect::<Vec<_>>());
        median(&mut pool().filter(|c| c.area as f32 >= amed && c.h() >= 3).map(|c| c.h() as f32).collect::<Vec<_>>()).max(4.0)
    };
    let mut unit = letter_height(0);
    // no book is printed that small: the page is full of dotted lines to write on
    if unit < pw as f32 / 130.0 {
        unit = letter_height(pw / 130);
    }

    // fully vowelled text: harakat outnumber the letters and pull `unit` down,
    // letters that touch the next line then pass for figures. By ink the letters
    // win; elsewhere both ways agree (1.0-1.15 in fifteen books of other print)
    let tall = height_by_area(&comps, &role, &in_tint, pw, ph) / 1.04;
    if tall > 1.15 * unit && tall < 1.75 * unit {
        unit = tall;
    }

    // printed rules: a page number that stands on one, or a footnote under one,
    // is read without it
    let mut rules: Vec<usize> = Vec::new();
    for k in 0..n {
        if role[k] != 0 {
            continue;
        }
        let c = comps[k];
        let Some(trace) = rule_trace(&labels, g.w, k, &c, unit) else { continue };
        // a blank to write on or a dash stands beside letters, in their line
        let y = (c.y0 + c.y1) / 2;
        let beside = comps[..n].iter().enumerate().any(|(o, q)| {
            o != k && role[o] == 0 && q.h() as f32 > 0.5 * unit && (q.w() as f32) < 6.0 * unit && q.y0 < y && q.y1 as f32 > y as f32 - 0.2 * unit
                && (q.x0 >= c.x1 && ((q.x0 - c.x1) as f32) < 3.0 * unit || q.x1 <= c.x0 && ((c.x0 - q.x1) as f32) < 3.0 * unit)
        });
        if beside {
            continue;
        }
        lift_off_rule(&mut comps, &mut labels, g.w, k, &trace, unit);
        rules.push(k);
    }
    role.extend(comps[n..].iter().map(|c| if c.area == 0 { 1 } else { 0 }));
    owner.resize(comps.len(), usize::MAX);
    let n = comps.len();

    // a grain of dirt: much smaller than any printed dot and with no print near
    // it. On a text line it became a "word" of its own at the empty end
    let grain = |c: &Comp| (c.w().max(c.h()) as f32) < 0.09 * unit;
    for k in 0..n {
        if role[k] == 0 && grain(&comps[k]) && !comps.iter().any(|o| !grain(o) && rect_dist(o, &comps[k]) < unit) {
            role[k] = 1;
            dropped += 1;
        }
    }

    // figures: much taller than text, or wide-and-tall
    let mut figures: Vec<Comp> = shaded;
    for (k, c) in comps.iter().enumerate() {
        if role[k] != 0 {
            continue;
        }
        let h = c.h() as f32;
        let w = c.w() as f32;
        if h > 3.2 * unit || (w > 0.4 * pw as f32 && h > 1.8 * unit) {
            figures.push(*c);
        }
    }
    // grow figure boxes to swallow what lies inside / touches them, merge overlaps
    loop {
        let mut changed = false;
        let mut i = 0;
        while i < figures.len() {
            let mut j = i + 1;
            while j < figures.len() {
                let (a, b) = (figures[i], figures[j]);
                if rect_dist(&a, &b) < unit * 0.3 {
                    figures[i] = Comp {
                        x0: a.x0.min(b.x0),
                        y0: a.y0.min(b.y0),
                        x1: a.x1.max(b.x1),
                        y1: a.y1.max(b.y1),
                        area: a.area + b.area,
                    };
                    figures.remove(j);
                    changed = true;
                } else {
                    j += 1;
                }
            }
            i += 1;
        }
        for (k, c) in comps.iter().enumerate() {
            if role[k] != 0 {
                continue;
            }
            for (fi, f) in figures.iter_mut().enumerate() {
                let inside = c.x0 >= f.x0 && c.x1 <= f.x1 && c.y0 >= f.y0 && c.y1 <= f.y1;
                let touching = rect_dist(c, f) < unit * 0.15 && c.h() as f32 > 0.0;
                if inside || touching {
                    role[k] = 2;
                    owner[k] = fi;
                    f.x0 = f.x0.min(c.x0);
                    f.y0 = f.y0.min(c.y0);
                    f.x1 = f.x1.max(c.x1);
                    f.y1 = f.y1.max(c.y1);
                    changed = true;
                    break;
                }
            }
        }
        if !changed {
            break;
        }
    }
    // re-assign figure owners after merges
    for (k, c) in comps.iter().enumerate() {
        if role[k] == 2 {
            owner[k] = figures
                .iter()
                .position(|f| c.x0 >= f.x0 && c.x1 <= f.x1 && c.y0 >= f.y0 && c.y1 <= f.y1)
                .unwrap_or(0);
        }
    }
    // the rules left over are figures, those of one double or triple rule together
    let mut own_rules: Vec<(Comp, Vec<usize>)> = Vec::new();
    for k in rules {
        if role[k] != 0 {
            continue;
        }
        let c = comps[k];
        match own_rules.iter_mut().find(|(r, _)| rect_dist(r, &c) < 0.6 * unit) {
            Some((r, v)) => {
                *r = Comp { x0: r.x0.min(c.x0), y0: r.y0.min(c.y0), x1: r.x1.max(c.x1), y1: r.y1.max(c.y1), area: r.area + c.area };
                v.push(k);
            }
            None => own_rules.push((c, vec![k])),
        }
    }
    for (r, v) in own_rules {
        for k in v {
            role[k] = 2;
            owner[k] = figures.len();
        }
        figures.push(r);
    }

    // ---- text lines, found from their baselines.
    // In Arabic print the baseline is the densest ink row of a line, so the
    // horizontal ink profile of body-sized pieces peaks once per line.
    let is_body = |c: &Comp| {
        let h = c.h() as f32;
        // tall and thin is a letter too: alef, or the digit ١ alone in a page number
        h >= 0.45 * unit && h <= 3.2 * unit && ((c.area as f32) >= 0.12 * unit * unit || (h >= 0.7 * unit && (c.area as f32) >= 0.06 * unit * unit))
    };
    let body_ids: Vec<usize> = (0..n).filter(|&k| role[k] == 0 && is_body(&comps[k])).collect();
    let mut prof = vec![0f32; ph as usize];
    for &k in &body_ids {
        let c = &comps[k];
        for y in c.y0..c.y1 {
            let row = &labels[y as usize * g.w..(y as usize + 1) * g.w];
            let cnt = row[c.x0 as usize..c.x1 as usize].iter().filter(|&&l| l == k as u32 + 1).count();
            prof[y as usize] += cnt as f32;
        }
    }
    let r = ((0.08 * unit).round() as i32).max(1);
    let smooth: Vec<f32> = (0..ph)
        .map(|y| {
            let (a, b) = ((y - r).max(0), (y + r).min(ph - 1));
            (a..=b).map(|i| prof[i as usize]).sum::<f32>() / (b - a + 1) as f32
        })
        .collect();
    let mut cands: Vec<i32> = (1..ph - 1)
        .filter(|&y| smooth[y as usize] > 0.0 && smooth[y as usize] >= smooth[y as usize - 1] && smooth[y as usize] > smooth[y as usize + 1])
        .collect();
    cands.sort_by(|&a, &b| smooth[b as usize].partial_cmp(&smooth[a as usize]).unwrap());
    let crosses = |c: &Comp, y: i32| c.y0 <= y && y < c.y1;
    let mut baselines: Vec<i32> = Vec::new();
    for &y in &cands {
        if baselines.iter().any(|&b| (b - y).abs() < (0.6 * unit) as i32) {
            continue;
        }
        // a real line has ink of its own: pieces crossing y that cross no stronger baseline
        let (mut own, mut all) = (0f32, 0f32);
        let mut thin = true; // nothing but thin strokes, as in a footnote mark (١)
        let mut own_h: Vec<i32> = Vec::new();
        for &k in &body_ids {
            let c = &comps[k];
            if crosses(c, y) {
                all += c.area as f32;
                if !baselines.iter().any(|&b| crosses(c, b)) {
                    own += c.area as f32;
                    own_h.push(c.h());
                    thin &= (c.area as f32) < 0.12 * unit * unit;
                }
            }
        }
        // a little ink right next to a stronger baseline is not a line but marks
        // big enough to look like a letter (hamza and shadda run together)
        let stray = own < 0.6 * unit * unit && baselines.iter().any(|&b| ((b - y).abs() as f32) < if thin { 2.2 } else { 1.3 } * unit);
        // a row of harakat over fully vowelled text that is set larger than the
        // rest of the page (footnotes make `unit` small, so its marks pass for
        // letters): far smaller than the letters of the line right below it
        let marks = !own_h.is_empty()
            && baselines.iter().filter(|&&b| b > y).min().is_some_and(|&b| {
                let mut letters: Vec<i32> = body_ids.iter().map(|&k| &comps[k]).filter(|c| crosses(c, b)).map(|c| c.h()).collect();
                let (h, own) = (upper_quartile(&mut letters), upper_quartile(&mut own_h));
                if std::env::var("PDFAR_DEBUG").is_ok() {
                    eprintln!("row {y} over {b}: own {own} letters {h} unit {unit}");
                }
                let (gap, h, own) = ((b - y) as f32, h as f32, own as f32);
                // two lines are never as close as the height of a letter
                (gap < 1.9 * h && own < 0.45 * h) || (gap < 1.7 * h && own < 0.55 * h) || (gap < 1.4 * h && own < 0.6 * h) || (gap < 1.2 * h && own < 0.95 * h)
            });
        // the same for a row of kasras and dots right under its line: in fully
        // vowelled text the next line may be too far down for the rule above
        let under = !own_h.is_empty()
            && baselines.iter().filter(|&&b| b < y).max().is_some_and(|&b| {
                let mut letters: Vec<i32> = body_ids.iter().map(|&k| &comps[k]).filter(|c| crosses(c, b)).map(|c| c.h()).collect();
                let (h, own) = (upper_quartile(&mut letters) as f32, upper_quartile(&mut own_h) as f32);
                ((y - b) as f32) < 1.1 * h && own < 0.5 * h
            });
        if all > 0.0 && own >= 0.5 * all && !stray && !marks && !under {
            baselines.push(y);
        }
    }
    baselines.sort();
    // Rows of harakat that still passed for lines: with all lines known, so is
    // the way from one to the next. No two lines are closer than half of it, so
    // of such a pair the one with the clearly smaller pieces is a row of marks.
    if baselines.len() >= 5 {
        let mut d: Vec<i32> = baselines.windows(2).map(|w| w[1] - w[0]).collect();
        d.sort();
        let pitch = d[d.len() / 2] as f32;
        let height = |b: i32, other: i32| {
            let mut h: Vec<i32> = body_ids.iter().map(|&k| &comps[k]).filter(|c| crosses(c, b) && !crosses(c, other)).map(|c| c.h()).collect();
            if h.is_empty() { 0.0 } else { upper_quartile(&mut h) as f32 }
        };
        let mut i = 0;
        while i + 1 < baselines.len() {
            let (a, b) = (baselines[i], baselines[i + 1]);
            if ((b - a) as f32) < 0.5 * pitch {
                let (ha, hb) = (height(a, b), height(b, a));
                if ha < 0.8 * hb && ha < 0.95 * unit {
                    baselines.remove(i);
                    continue;
                }
                if hb < 0.6 * ha && hb < 0.95 * unit {
                    baselines.remove(i + 1);
                    continue;
                }
            }
            i += 1;
        }
    }
    // What is left of such rows, in any mix of sizes: closer to a line than its
    // letters are high, with little ink, and all of it over or under that line's
    // letters. (In an index set in two columns the lines of one column do fall
    // between those of the other, but beside their letters.)
    let mut i = 0;
    while i + 1 < baselines.len() {
        let (a, b) = (baselines[i], baselines[i + 1]);
        let own = |y: i32, other: i32| -> Vec<&Comp> { body_ids.iter().map(|&k| &comps[k]).filter(|c| crosses(c, y) && !crosses(c, other)).collect() };
        let area = |v: &[&Comp]| v.iter().map(|c| c.area as f32).sum::<f32>();
        let (va, vb) = (own(a, b), own(b, a));
        let first_is_weak = area(&va) < area(&vb);
        let (weak, strong, at) = if first_is_weak { (&va, &vb, b) } else { (&vb, &va, a) };
        let share = area(weak) / area(strong).max(1.0);
        let h = if strong.is_empty() { 0.0 } else { upper_quartile(&mut strong.iter().map(|c| c.h()).collect::<Vec<_>>()) as f32 };
        let gap = (b - a) as f32;
        if share < 0.3 && gap < 1.3 * h && (gap < 1.7 * unit || share < 0.06) {
            let near = (0.5 * unit) as i32;
            let line: Vec<&Comp> = body_ids.iter().map(|&k| &comps[k]).filter(|c| crosses(c, at)).collect();
            let over: i32 = weak.iter().filter(|c| line.iter().any(|l| l.x0 < c.x1 + near && c.x0 < l.x1 + near)).map(|c| c.w()).sum();
            if over as f32 >= 0.7 * weak.iter().map(|c| c.w()).sum::<i32>() as f32 {
                baselines.remove(if first_is_weak { i } else { i + 1 });
                i = i.saturating_sub(1);
                continue;
            }
        }
        i += 1;
    }
    let mut lines: Vec<LineAcc> = baselines.iter().map(|&b| LineAcc { baseline: b, ..Default::default() }).collect();

    // which line a piece belongs to: a piece crossing a baseline belongs to it;
    // a piece between two baselines (harakat, dots, hamza, madda) goes to the
    // line below if it sits in that line's ascender zone, else to the line above
    // (descender zone) - measured relative to the zone heights, not raw distance.
    let asc = 1.15 * unit; // room above a baseline for letters + marks
    let desc = 0.75 * unit; // room below a baseline for descenders + marks
    let pick_line = |c: &Comp, lines: &Vec<LineAcc>| -> Option<(usize, f32)> {
        if lines.is_empty() {
            return None;
        }
        let spanned: Vec<usize> = (0..lines.len()).filter(|&i| crosses(c, lines[i].baseline)).collect();
        if spanned.len() == 1 {
            return Some((spanned[0], 0.0));
        }
        if spanned.len() > 1 {
            // touching lines: the baseline nearest the lower part of the piece
            let target = c.y0 as f32 + 0.7 * c.h() as f32;
            let i = *spanned
                .iter()
                .min_by(|&&a, &&b| ((lines[a].baseline as f32 - target).abs()).partial_cmp(&(lines[b].baseline as f32 - target).abs()).unwrap())
                .unwrap();
            return Some((i, 0.0));
        }
        // first baseline below the piece
        let below = lines.iter().position(|l| l.baseline >= c.y1);
        let mut best: Option<(usize, f32)> = None;
        if let Some(i) = below {
            let d = (lines[i].baseline - c.y1) as f32 / asc;
            best = Some((i, d));
        }
        let above = match below {
            Some(0) => None,
            Some(i) => Some(i - 1),
            None => Some(lines.len() - 1),
        };
        if let Some(i) = above {
            let d = (c.y0 - lines[i].baseline) as f32 / desc;
            if best.map_or(true, |(_, bd)| d < bd) {
                best = Some((i, d));
            }
        }
        best
    };
    // pass 1: pieces that cross a baseline (the letters themselves)
    let mut pending: Vec<usize> = Vec::new();
    for k in 0..n {
        if role[k] != 0 {
            continue;
        }
        let c = comps[k];
        match pick_line(&c, &lines) {
            Some((li, d)) if d == 0.0 => {
                lines[li].add(k, &c, is_body(&c));
                role[k] = 3;
            }
            _ => pending.push(k),
        }
    }
    // pass 2: marks between lines (dots, harakat, hamza, madda) go with the
    // letter they sit on: the nearest letter straight above or below them.
    // The zone rule is only the fallback when no letter overlaps.
    // Marks stacked on one letter (damma over hamza, kasra under shadda) move
    // together: the outer one alone may be nearer to the other line.
    let xt = (0.15 * unit) as i32;
    let small = |c: &Comp| (c.w() as f32) < 0.9 * unit && (c.h() as f32) < 0.6 * unit;
    // letters that end a hair above their baseline (often an alef) are placed
    // first, so that their marks find them
    pending.retain(|&k| {
        let c = comps[k];
        match pick_line(&c, &lines) {
            Some((li, d)) if !small(&c) && d <= 0.35 => {
                lines[li].add(k, &c, is_body(&c));
                role[k] = 3;
                false
            }
            _ => true,
        }
    });
    let letters: Vec<Vec<usize>> = lines.iter().map(|l| l.members.clone()).collect();
    let mut stack: Vec<usize> = (0..pending.len()).collect();
    for i in 0..pending.len() {
        for j in 0..i {
            let (a, b) = (&comps[pending[i]], &comps[pending[j]]);
            let overlap = a.x1.min(b.x1) - a.x0.max(b.x0);
            let gap = a.y0.max(b.y0) - a.y1.min(b.y1);
            if small(a) && small(b) && 2 * overlap >= a.w().min(b.w()) && gap <= xt {
                let (from, to) = (stack[i], stack[j]);
                stack.iter_mut().filter(|s| **s == from).for_each(|s| *s = to);
            }
        }
    }
    let mut tiny_left: Vec<usize> = Vec::new();
    for (pi, &k) in pending.iter().enumerate() {
        let c = comps[k];
        // box of the whole stack
        let mut g = c;
        for (pj, &m) in pending.iter().enumerate() {
            if stack[pj] == stack[pi] {
                let o = &comps[m];
                (g.x0, g.y0, g.x1, g.y1) = (g.x0.min(o.x0), g.y0.min(o.y0), g.x1.max(o.x1), g.y1.max(o.y1));
            }
        }
        let below = lines.iter().position(|l| l.baseline >= g.y1);
        let above = match below {
            Some(0) => None,
            Some(i) => Some(i - 1),
            None if !lines.is_empty() => Some(lines.len() - 1),
            None => None,
        };
        let gap_to = |li: usize, down: bool| -> Option<i32> {
            letters[li]
                .iter()
                .map(|&m| &comps[m])
                .filter(|o| o.x0 - xt < g.x1 && g.x0 < o.x1 + xt)
                // a mark beside a letter's own height (between tall letters
                // of its line) is at distance 0 from it
                .map(|o| if down { (o.y0 - g.y1).max(0) } else { (g.y0 - o.y1).max(0) })
                .min()
        };
        let gb = below.and_then(|i| gap_to(i, true));
        let ga = above.and_then(|i| gap_to(i, false));
        let near = (0.9 * unit) as i32;
        // too tall for a mark, clear of the line above and high beside the letters
        // of the line below: a raised note number, or one bracket of it
        let over = below.map_or(f32::MAX, |i| (lines[i].baseline - g.y1) as f32);
        let raised = (c.h() as f32 >= 0.6 * unit && ga.map_or(true, |a| a > xt) && over < 1.3 * unit)
            // a smaller number: it stands in the space between two words, where
            // no mark can be, and well clear of the line above
            || (c.h() as f32 >= 0.33 * unit
                && gb.is_none()
                && ga.map_or(true, |a| a as f32 > 0.3 * unit)
                && above.map_or(true, |i| (c.y0 - lines[i].baseline) as f32 > 0.75 * unit)
                && over > 0.35 * unit
                && over < 1.3 * unit);
        let chosen = match (ga, gb) {
            _ if raised => below,
            (Some(a), Some(b)) if a == b => pick_line(&g, &lines).map(|(li, _)| li),
            (Some(a), Some(b)) if a.min(b) <= near => Some(if a < b { above.unwrap() } else { below.unwrap() }),
            // no letter of its own line above/below it: punctuation such as «,
            // which stands at letter height just over its baseline
            (Some(_), None) if below.is_some_and(|i| ((lines[i].baseline - g.y1) as f32) < 0.45 * unit) => below,
            (None, Some(b)) if above.is_some_and(|i| ((g.y0 - lines[i].baseline) as f32) < 0.35 * unit && g.y0 - lines[i].baseline < b) => above,
            (Some(a), None) if a <= near => above,
            (None, Some(b)) if b <= near => below,
            _ => None,
        };
        if let Some(li) = chosen {
            lines[li].add(k, &c, is_body(&c));
            role[k] = 3;
            continue;
        }
        match pick_line(&c, &lines) {
            Some((li, d)) if d <= 1.6 => {
                lines[li].add(k, &c, is_body(&c));
                role[k] = 3;
            }
            _ => {
                let tiny = (c.w() as f32) < 0.35 * unit && (c.h() as f32) < 0.35 * unit;
                if tiny {
                    tiny_left.push(k);
                } else {
                    figures.push(c);
                    role[k] = 2;
                    owner[k] = figures.len() - 1;
                }
            }
        }
    }
    // small pieces on no line: beside something kept they are part of it (the
    // dots of a line that is only «ـ ...»); alone they are dirt from the scanner
    loop {
        let before = tiny_left.len();
        tiny_left.retain(|&k| {
            let c = comps[k];
            if (c.area as f32) < 0.015 * unit * unit {
                return true;
            }
            match figures.iter().position(|f| rect_dist(f, &c) <= 0.8 * unit && c.y0 < f.y1 + xt && f.y0 < c.y1 + xt) {
                Some(i) => {
                    let f = &mut figures[i];
                    (f.x0, f.y0, f.x1, f.y1) = (f.x0.min(c.x0), f.y0.min(c.y0), f.x1.max(c.x1), f.y1.max(c.y1));
                    role[k] = 2;
                    owner[k] = i;
                    false
                }
                None => true,
            }
        });
        if tiny_left.len() == before {
            break;
        }
    }
    for k in tiny_left {
        if std::env::var("PDFAR_DEBUG").is_ok() {
            let c = &comps[k];
            eprintln!("drop {} {} {} {} area {}", c.x0, c.y0, c.x1, c.y1, c.area);
        }
        role[k] = 1;
        dropped += 1;
    }
    lines.retain(|l| !l.members.is_empty());
    // a "line" with no body piece is not text (stray marks): keep it, but as a figure.
    // So is a printed rule, single or triple, with nothing but dirt beside it: read
    // as text it makes up words.
    let rule = |c: &Comp| c.w() as f32 > 6.0 * unit && (c.area as f32) < 0.6 * unit * c.w() as f32;
    // dirt, or a bit broken off a rule
    let dirt = |c: &Comp| {
        (c.w().max(c.h()) as f32) < 0.2 * unit || (c.w() as f32 > unit && (c.h() as f32) < 0.35 * unit)
    };
    let mut i = 0;
    while i < lines.len() {
        let only_rules = lines[i].members.iter().any(|&m| rule(&comps[m]))
            && lines[i].members.iter().all(|&m| rule(&comps[m]) || dirt(&comps[m]));
        if lines[i].body.is_empty() || only_rules {
            let l = lines.remove(i);
            let f = Comp { x0: l.x0, y0: l.y0, x1: l.x1, y1: l.y1, area: 0 };
            figures.push(f);
            for &m in &l.members {
                role[m] = 2;
                owner[m] = figures.len() - 1;
            }
        } else {
            i += 1;
        }
    }
    if std::env::var("PDFAR_DEBUG").is_ok() {
        for (li, l) in lines.iter().enumerate() {
            for &m in &l.members {
                let c = &comps[m];
                if c.y1 - l.baseline > (0.6 * unit) as i32 || l.baseline - c.y0 > (1.3 * unit) as i32 {
                    eprintln!("line {} base {} far member {} {} {} {} role {}", li, l.baseline, c.x0, c.y0, c.x1, c.y1, role[m]);
                }
            }
        }
    }
    let mut line_of = vec![usize::MAX; n];
    for (li, l) in lines.iter().enumerate() {
        for &m in &l.members {
            line_of[m] = li;
        }
    }

    // ---- words: split each line at clear gaps
    let mut all_gaps: Vec<f32> = Vec::new();
    let mut line_intervals: Vec<Vec<(i32, i32)>> = Vec::new();
    for l in &lines {
        let mut iv: Vec<(i32, i32)> = l.members.iter().map(|&m| (comps[m].x0, comps[m].x1)).collect();
        iv.sort();
        let mut merged: Vec<(i32, i32)> = Vec::new();
        for (s, e) in iv {
            if let Some(last) = merged.last_mut() {
                if s <= last.1 {
                    last.1 = last.1.max(e);
                    continue;
                }
            }
            merged.push((s, e));
        }
        for w in merged.windows(2) {
            all_gaps.push((w[1].0 - w[0].1) as f32 / unit);
        }
        line_intervals.push(merged);
    }
    // word gap threshold: valley between "inside word" and "between words" gaps
    if std::env::var("PDFAR_DEBUG").is_ok() {
        let mut g: Vec<f32> = all_gaps.clone();
        g.sort_by(|a, b| a.partial_cmp(b).unwrap());
        let mut hist = [0u32; 30];
        for x in &g { hist[((x * 10.0) as usize).min(29)] += 1; }
        eprintln!("unit {unit} gaps/0.1u {:?}", hist);
    }
    let word_gap = {
        // wide gaps (tabs, footnote numbers, centred runs) are not spaces and
        // would drag the valley up, so only gaps up to 1.5 units take part
        let mut g: Vec<f32> = all_gaps.iter().cloned().filter(|&x| x > 0.0 && x <= 1.5).collect();
        if g.len() < 8 {
            0.5
        } else {
            // 1-D Otsu on gaps (in units), clamped to sensible range, biased up (merge when unsure)
            g.sort_by(|a, b| a.partial_cmp(b).unwrap());
            let mut best = (f32::MIN, 0.5f32);
            for i in 1..g.len() {
                let (a, b) = g.split_at(i);
                let ma = a.iter().sum::<f32>() / a.len() as f32;
                let mb = b.iter().sum::<f32>() / b.len() as f32;
                let v = a.len() as f32 * b.len() as f32 * (ma - mb) * (ma - mb);
                if v > best.0 {
                    best = (v, (g[i - 1] + g[i]) / 2.0);
                }
            }
            best.1.clamp(0.2, 0.6) * 1.05
        }
    };

    let wide_gap_lines = line_intervals
        .iter()
        .filter(|iv| iv.windows(2).any(|w| (w[1].0 - w[0].1) as f32 > 3.0 * unit))
        .count();
    let complex = wide_gap_lines >= 2 && wide_gap_lines as f32 >= 0.3 * lines.len() as f32;

    // ---- paragraph structure
    let mut lefts: Vec<f32> = lines.iter().map(|l| l.x0 as f32).collect();
    let mut rights: Vec<f32> = lines.iter().map(|l| l.x1 as f32).collect();
    let left_margin = percentile(&mut lefts, 0.1);
    let right_margin = percentile(&mut rights, 0.9);
    let mut gaps_v: Vec<f32> = lines.windows(2).map(|w| (w[1].y0 - w[0].y0) as f32).collect();
    let line_pitch = median(&mut gaps_v).max(unit * 1.5);
    // Text and footnotes, parted by a rule or a picture, each have their own
    // line pitch, and notes often hang: the number stands out to the right and
    // the lines after it are set in. (right edge, pitch, hanging) of each line
    let mut set: Vec<(f32, f32, bool)> = Vec::with_capacity(lines.len());
    let mut from = 0;
    for i in 1..=lines.len() {
        if i < lines.len() && !figures.iter().any(|f| f.y0 >= lines[i - 1].y0 && f.y0 < lines[i].y0) {
            continue;
        }
        let part = &lines[from..i];
        let mut gaps: Vec<f32> = part.windows(2).map(|w| (w[1].y0 - w[0].y0) as f32).collect();
        let pitch = if gaps.len() > 1 { median(&mut gaps).max(line_pitch) } else { line_pitch };
        let outer = percentile(&mut part.iter().map(|l| l.x1 as f32).collect::<Vec<_>>(), 0.95);
        let set_in: Vec<usize> = (0..part.len()).filter(|&k| (1.2 * unit..6.0 * unit).contains(&(outer - part[k].x1 as f32))).collect();
        let inner = median(&mut set_in.iter().map(|&k| part[k].x1 as f32).collect::<Vec<_>>());
        let at_inner: Vec<usize> = set_in.into_iter().filter(|&k| (part[k].x1 as f32 - inner).abs() < 0.6 * unit).collect();
        // a first line that is set in follows a short line, these follow full ones
        let after_full = at_inner.iter().filter(|&&k| k > 0 && (part[k - 1].x0 as f32) < left_margin + 2.0 * unit).count();
        let hanging = at_inner.len() >= 3 && 2 * at_inner.len() >= part.len() && after_full as f32 >= 0.7 * at_inner.len() as f32;
        set.resize(i, (if hanging { inner } else { right_margin }, pitch, hanging));
        from = i;
    }

    // ---- small print (footnotes): the letter height of each line against the
    // others. The height at which half the ink is reached, so that harakat, many
    // but light, do not count.
    let heavy: Vec<(f32, usize)> = lines
        .iter()
        .map(|l| {
            let mut v: Vec<(i32, f32)> = l.members.iter().map(|&m| (comps[m].h(), comps[m].area as f32)).collect();
            v.sort_by_key(|x| x.0);
            let (total, top) = (v.iter().map(|x| x.1).sum::<f32>(), v.last().map_or(0, |x| x.0) as f32);
            let mut sum = 0.0;
            let h = v.iter().find(|x| { sum += x.1; sum >= total / 2.0 }).map_or(0, |x| x.0) as f32;
            (h, v.iter().filter(|x| x.1 > 0.1 * top * top).count())
        })
        .collect();
    let mut by_width: Vec<(f32, i32)> = lines.iter().zip(&heavy).map(|(l, h)| (h.0, l.x1 - l.x0)).collect();
    by_width.sort_by(|a, b| a.0.partial_cmp(&b.0).unwrap());
    let half = by_width.iter().map(|x| x.1 as i64).sum::<i64>() / 2;
    let mut sum = 0i64;
    let usual = by_width.iter().find(|x| { sum += x.1 as i64; sum >= half }).map_or(0.0, |x| x.0);
    if std::env::var("PDFAR_SIZES").is_ok() {
        eprintln!("SIZES {} {:?}", usual / unit, heavy.iter().map(|h| (h.0 / usual, h.1)).collect::<Vec<_>>());
    }
    let sizes: Vec<f32> = heavy
        .iter()
        // of a few letters (a page number) the height says little
        .map(|&(h, n)| if n >= 8 && h < 0.9 * usual && usual < 1.9 * unit { unit * h / usual } else { unit })
        .collect();

    // ---- build the strip: each line/figure copied with only its own ink
    let pad = 2i32;
    struct Row {
        x0: i32,
        y0: i32,
        x1: i32,
        y1: i32,
        line: Option<usize>,
        fig: Option<usize>,
    }
    // reading order: by top y; lines and figures interleaved
    let mut rows: Vec<Row> = Vec::new();
    for (li, l) in lines.iter().enumerate() {
        rows.push(Row { x0: l.x0, y0: l.y0, x1: l.x1, y1: l.y1, line: Some(li), fig: None });
    }
    for (fi, f) in figures.iter().enumerate() {
        if comps.iter().enumerate().any(|(k, _)| role[k] == 2 && owner[k] == fi) {
            rows.push(Row { x0: f.x0, y0: f.y0, x1: f.x1, y1: f.y1, line: None, fig: Some(fi) });
        }
    }
    rows.sort_by_key(|r| r.y0);
    let strip_w = rows.iter().map(|r| (r.x1 - r.x0 + 2 * pad) as u32).max().unwrap_or(1);
    let strip_h: u32 = rows.iter().map(|r| (r.y1 - r.y0 + 2 * pad) as u32).sum::<u32>().max(1);
    let mut strip = vec![255u8; (strip_w * strip_h) as usize];
    let mut sy = 0u32;
    let mut blocks: Vec<Block> = Vec::new();
    let mut prev_line: Option<usize> = None;
    for r in &rows {
        let (x0, y0) = ((r.x0 - pad).max(0), (r.y0 - pad).max(0));
        let (x1, y1) = ((r.x1 + pad).min(pw), (r.y1 + pad).min(ph));
        let rh = (r.y1 - r.y0 + 2 * pad) as u32;
        let ox = x0 - (r.x0 - pad); // offset if clipped at page edge
        let oy = y0 - (r.y0 - pad);
        for y in y0..y1 {
            for x in x0..x1 {
                let lab = labels[y as usize * g.w + x as usize];
                let mine = if lab == 0 {
                    // anti-aliased edge: keep only if it touches this row's own ink
                    let mut near = false;
                    'n: for dy in -1i32..=1 {
                        for dx in -1i32..=1 {
                            let (xx, yy) = (x + dx, y + dy);
                            if xx < 0 || yy < 0 || xx >= pw || yy >= ph {
                                continue;
                            }
                            let l2 = labels[yy as usize * g.w + xx as usize];
                            if l2 != 0 {
                                let k2 = l2 as usize - 1;
                                let own = match (r.line, r.fig) {
                                    (Some(li), _) => line_of[k2] == li,
                                    (_, Some(fi)) => role[k2] == 2 && owner[k2] == fi,
                                    _ => false,
                                };
                                if own {
                                    near = true;
                                    break 'n;
                                }
                            }
                        }
                    }
                    near
                } else {
                    let k = lab as usize - 1;
                    match (r.line, r.fig) {
                        (Some(li), _) => line_of[k] == li,
                        (_, Some(fi)) => role[k] == 2 && owner[k] == fi,
                        _ => false,
                    }
                };
                if mine {
                    let sx = (x - x0 + ox) as u32;
                    let syy = sy + (y - y0 + oy) as u32;
                    strip[(syy * strip_w + sx) as usize] = g.px[y as usize * g.w + x as usize];
                }
            }
        }
        let page_box = [r.x0 as u32, r.y0 as u32, r.x1 as u32, r.y1 as u32];
        match (r.line, r.fig) {
            (Some(li), _) => {
                let l = &lines[li];
                let baseline = (l.baseline - l.y0 + pad).max(0) as u32;
                // words, right to left
                let iv = &line_intervals[li];
                let mut words: Vec<(i32, i32)> = Vec::new();
                for &(s, e) in iv {
                    if let Some(last) = words.last_mut() {
                        if ((s - last.1) as f32) < word_gap * unit {
                            last.1 = e;
                            continue;
                        }
                    }
                    words.push((s, e));
                }
                // a grain of dirt between two words is no word: far less ink than a
                // printed dot. (Several of them are the thin dots of an index line.)
                let grain = |&(s, e): &(i32, i32)| {
                    let ink: f32 = l.members.iter().map(|&m| &comps[m]).filter(|c| c.x0 < e && c.x1 > s).map(|c| c.area as f32).sum();
                    ink > 0.0 && ink < 0.005 * unit * unit
                };
                let grains = words.iter().filter(|w| grain(w)).count();
                if grains < 4 && grains < words.len() {
                    words.retain(|w| !grain(w));
                }
                words.reverse();
                let words: Vec<WordBox> = words
                    .iter()
                    .map(|&(s, e)| WordBox { x0: (s - l.x0) as u32, x1: (e - l.x0 + 2 * pad) as u32 })
                    .collect();
                let line_out = LineOut { sy, sh: rh, baseline, size: sizes[li], words, page_box };

                // paragraph decisions
                let tol = unit * 1.2;
                let left_gap = l.x0 as f32 - left_margin;
                let (right_margin, line_pitch, hanging) = set[li];
                let right_gap = right_margin - l.x1 as f32;
                let centered = left_gap > 2.0 * unit && right_gap > 2.0 * unit && (left_gap - right_gap).abs() < 1.5 * unit;
                let indented = right_gap > tol || hanging && right_gap < -tol;
                let mut new_para = centered || indented || prev_line.is_none();
                if let Some(pl) = prev_line {
                    let p = &lines[pl];
                    let pgap = p.x0 as f32 - left_margin; // previous line ended short
                    // the running head stands only a little apart from the text
                    let apart = if pl == 0 { 1.25 } else { 1.6 };
                    if pgap > 2.0 * unit || (l.y0 - p.y0) as f32 > apart * line_pitch {
                        new_para = true;
                    }
                }
                let continue_prev = !new_para
                    && matches!(blocks.last(), Some(Block::Paragraph { centered: false, .. }));
                if continue_prev {
                    if let Some(Block::Paragraph { lines, .. }) = blocks.last_mut() {
                        lines.push(line_out);
                    }
                } else {
                    blocks.push(Block::Paragraph { lines: vec![line_out], centered });
                }
                prev_line = if centered { None } else { Some(li) };
            }
            (_, Some(_)) => {
                blocks.push(Block::Figure { sy, sh: rh, sw: (r.x1 - r.x0 + 2 * pad) as u32, page_box });
                prev_line = None;
            }
            _ => {}
        }
        sy += rh;
    }

    let layout = ScanLayout {
        page_w: g.w as u32,
        page_h: g.h as u32,
        unit,
        strip_w,
        strip_h,
        blocks,
        dropped,
        word_gap,
        complex,
    };
    (layout, strip_w, strip_h, strip)
}

pub fn write_png(path: &str, w: u32, h: u32, px: &[u8]) -> Result<(), String> {
    let f = std::fs::File::create(path).map_err(|e| e.to_string())?;
    let mut enc = png::Encoder::new(std::io::BufWriter::new(f), w, h);
    enc.set_color(png::ColorType::Grayscale);
    enc.set_depth(png::BitDepth::Eight);
    enc.set_compression(png::Compression::Fast);
    let mut wr = enc.write_header().map_err(|e| e.to_string())?;
    wr.write_image_data(px).map_err(|e| e.to_string())?;
    Ok(())
}

/// Decode a PNG to 8-bit gray (for the CLI / tests).
pub fn read_png_gray(path: &str) -> Result<(usize, usize, Vec<u8>), String> {
    let dec = png::Decoder::new(std::io::BufReader::new(std::fs::File::open(path).map_err(|e| e.to_string())?));
    let mut rd = dec.read_info().map_err(|e| e.to_string())?;
    let mut buf = vec![0; rd.output_buffer_size().ok_or("png too large")?];
    let info = rd.next_frame(&mut buf).map_err(|e| e.to_string())?;
    let (w, h) = (info.width as usize, info.height as usize);
    let ch = match info.color_type {
        png::ColorType::Grayscale => 1,
        png::ColorType::GrayscaleAlpha => 2,
        png::ColorType::Rgb => 3,
        png::ColorType::Rgba => 4,
        png::ColorType::Indexed => return Err("indexed png not supported".into()),
    };
    if info.bit_depth != png::BitDepth::Eight {
        return Err("only 8-bit png".into());
    }
    let mut out = vec![0u8; w * h];
    for i in 0..w * h {
        let p = &buf[i * ch..i * ch + ch];
        out[i] = if ch >= 3 { ((p[0] as u32 * 299 + p[1] as u32 * 587 + p[2] as u32 * 114) / 1000) as u8 } else { p[0] };
    }
    Ok((w, h, out))
}

#[cfg(test)]
mod tests {
    #[test]
    fn two_columns_are_flagged() {
        // 6 lines, each with a left and a right column block separated by a wide gutter
        let mut boxes = Vec::new();
        for i in 0..6 {
            let y = 40 + i * 40;
            for x in [20usize, 60, 100, 300, 340, 380] {
                boxes.push((x, y, x + 30, y + 20));
            }
        }
        let px = page_with_words(&boxes, 460, 320);
        let (lay, ..) = segment(&Gray { w: 460, h: 320, px: &px });
        assert!(lay.complex);
    }

    use super::*;

    fn page_with_words(words: &[(usize, usize, usize, usize)], w: usize, h: usize) -> Vec<u8> {
        let mut px = vec![255u8; w * h];
        for &(x0, y0, x1, y1) in words {
            for y in y0..y1 {
                for x in x0..x1 {
                    px[y * w + x] = 0;
                }
            }
        }
        px
    }

    #[test]
    fn two_lines_three_words_and_a_dot() {
        // line 1: two "words" each made of two touching-ish blocks; line 2: one word with a dot above
        let mut boxes = vec![
            (300, 100, 340, 120),
            (343, 100, 380, 120), // gap 3 -> same word
            (100, 100, 200, 120), // gap 100 -> new word
            (150, 200, 260, 220),
            (200, 190, 204, 194), // dot above line 2
        ];
        // padding words so the gap statistics have data
        for i in 0..10 {
            boxes.push((20 + i * 40, 300, 50 + i * 40, 320));
        }
        let px = page_with_words(&boxes, 500, 400);
        let g = Gray { w: 500, h: 400, px: &px };
        let (lay, sw, sh, strip) = segment(&g);
        assert_eq!(strip.len() as u32, sw * sh);
        let paras: Vec<&Vec<LineOut>> = lay
            .blocks
            .iter()
            .filter_map(|b| if let Block::Paragraph { lines, .. } = b { Some(lines) } else { None })
            .collect();
        let lines: Vec<&LineOut> = paras.iter().flat_map(|p| p.iter()).collect();
        assert_eq!(lines.len(), 3, "{:?}", lay.blocks);
        assert_eq!(lines[0].words.len(), 2);
        assert_eq!(lines[1].words.len(), 1);
        assert_eq!(lay.dropped, 0);
        assert!(!lay.complex);
        // the dot must be in the strip: count black pixels equals page's
        let ink_page = px.iter().filter(|&&p| p == 0).count();
        let ink_strip = strip.iter().filter(|&&p| p == 0).count();
        assert_eq!(ink_page, ink_strip);
    }
    #[test]
    fn dot_between_tall_letters_stays_in_its_line() {
        // line 2 has a tall letter rising to y=128 and a dot beside it
        // (y 132-135), inside line 2's own height; line 1 above is closer to
        // the dot than line 2's baseline body, but the dot belongs to line 2
        let mut boxes = vec![
            (100, 100, 400, 120),
            (100, 150, 165, 170),
            (168, 128, 176, 170), // tall letter of line 2
            (185, 150, 400, 170),
            (178, 132, 182, 135), // dot
        ];
        for i in 0..10 {
            boxes.push((20 + i * 40, 300, 50 + i * 40, 320));
        }
        let px = page_with_words(&boxes, 500, 400);
        let g = Gray { w: 500, h: 400, px: &px };
        let (lay, _, _, _) = segment(&g);
        let lines: Vec<&LineOut> = lay
            .blocks
            .iter()
            .filter_map(|b| if let Block::Paragraph { lines, .. } = b { Some(lines) } else { None })
            .flat_map(|p| p.iter())
            .collect();
        assert_eq!(lines.len(), 3, "{:?}", lay.blocks);
        assert_eq!(lines[0].page_box[3], 120, "{:?}", lines[0].page_box);
    }

    fn text_lines(boxes: &[(usize, usize, usize, usize)]) -> Vec<LineOut> {
        let mut boxes = boxes.to_vec();
        for i in 0..10 {
            boxes.push((20 + i * 40, 300, 50 + i * 40, 320)); // data for the statistics
        }
        let px = page_with_words(&boxes, 500, 400);
        let (lay, _, _, _) = segment(&Gray { w: 500, h: 400, px: &px });
        lay.blocks
            .into_iter()
            .filter_map(|b| if let Block::Paragraph { lines, .. } = b { Some(lines) } else { None })
            .flatten()
            .collect()
    }

    #[test]
    fn stacked_marks_stay_together() {
        // damma (y 128-133) over hamza (135-140) over a letter of line 2
        // (from 143): the damma alone is nearer to line 1, which ends at 120
        let lines = text_lines(&[(100, 100, 400, 120), (100, 143, 400, 163), (200, 128, 206, 133), (200, 135, 206, 140)]);
        assert_eq!(lines.len(), 3, "{lines:?}");
        assert_eq!((lines[0].page_box[3], lines[1].page_box[1]), (120, 128), "{lines:?}");
    }

    #[test]
    fn letter_sized_marks_make_no_line_of_their_own() {
        // hamza and shadda run together: 14 x 10, as big as a small letter
        let lines = text_lines(&[(100, 60, 400, 80), (100, 140, 400, 160), (200, 126, 214, 136)]);
        assert_eq!(lines.len(), 3, "{lines:?}");
        assert_eq!(lines[1].page_box[1], 126, "{lines:?}");
    }

    #[test]
    fn a_quote_mark_stays_at_its_letters_height() {
        // « stands in a gap of line 2, over its baseline (163) but not on it,
        // right under a word of line 1
        let lines = text_lines(&[(100, 100, 400, 120), (100, 143, 230, 163), (250, 143, 400, 163), (237, 148, 243, 157)]);
        assert_eq!(lines.len(), 3, "{lines:?}");
        assert_eq!(lines[0].page_box[3], 120, "{lines:?}");
    }

    #[test]
    fn hamza_finds_an_alef_that_ends_above_the_baseline() {
        // line 2's alef (y 141-158) stops short of the baseline; its hamza
        // (133-138) is 13 under line 1 and 3 over the alef
        let lines = text_lines(&[(100, 100, 400, 120), (100, 143, 230, 163), (250, 143, 400, 163), (237, 141, 239, 158), (235, 133, 241, 138)]);
        assert_eq!(lines.len(), 3, "{lines:?}");
        assert_eq!((lines[0].page_box[3], lines[1].page_box[1]), (120, 133), "{lines:?}");
    }

    #[test]
    fn dots_of_a_grey_box_or_a_dotted_line_are_no_letters() {
        let (w, h) = (900usize, 700usize);
        let text = |px: &mut Vec<u8>| {
            for row in 0..5 {
                for i in 0..12 {
                    let (x0, y0) = (100 + i * 55, 330 + row * 70);
                    for y in y0..y0 + 24 {
                        px[y * w + x0..y * w + x0 + 40].fill(0);
                    }
                }
            }
        };
        let mut grey = vec![255u8; w * h];
        text(&mut grey);
        for y in (40..240).step_by(4) {
            for x in (100..300).step_by(4) {
                grey[y * w + x] = 0;
                grey[y * w + x + 1] = 0;
            }
        }
        let mut dotted = vec![255u8; w * h];
        text(&mut dotted);
        for y in [60, 120, 180, 240] {
            for x in (60..840).step_by(5) {
                for d in 0..3 {
                    dotted[(y + d) * w + x..(y + d) * w + x + 3].fill(0);
                }
            }
        }
        for (name, px) in [("grey", &grey), ("dotted", &dotted)] {
            let l = segment(&Gray { w, h, px }).0;
            assert_eq!(l.unit, 24.0, "{name}");
        }
    }

    #[test]
    fn brackets_of_a_raised_note_stay_on_its_line() {
        // line 1 (y 100-120) stands over a gap of line 2 (180-200) where the note
        // (1) is printed high: y 146-162, nearer to line 1 than to a letter below
        let mut boxes = vec![(20, 100, 480, 120), (20, 180, 200, 200), (260, 180, 480, 200)];
        for x in [210, 222, 234] {
            boxes.push((x, 146, x + 5, 162));
        }
        for i in 0..11 {
            boxes.push((20 + i * 40, 300, 50 + i * 40, 320));
        }
        let lines = text_lines(&boxes);
        assert_eq!(lines[0].page_box[3], 120, "{lines:?}");
        assert_eq!(lines[1].page_box[1], 146);
    }

    #[test]
    fn a_small_raised_note_number_goes_to_the_line_it_stands_in() {
        // a lone digit 11 high (unit 20) in a word space of line 2, printed high
        let mut boxes = vec![(20, 100, 480, 120), (20, 180, 200, 200), (240, 180, 480, 200), (217, 148, 224, 159)];
        for i in 0..11 {
            boxes.push((20 + i * 40, 300, 50 + i * 40, 320));
        }
        let lines = text_lines(&boxes);
        assert_eq!(lines[0].page_box[3], 120, "{lines:?}");
        assert_eq!(lines[1].page_box[1], 148);
    }

    #[test]
    fn close_rows_of_marks_are_taken_out_but_every_real_line_stays() {
        // five lines 52 apart and the one of `text_lines`; over the fourth stands a row of large harakat
        let mut boxes: Vec<(usize, usize, usize, usize)> = Vec::new();
        for l in 0..5 {
            for i in 0..11 {
                boxes.push((20 + i * 40, 28 + l * 52, 50 + i * 40, 48 + l * 52));
            }
        }
        for i in 0..9 {
            boxes.push((30 + i * 45, 166, 44 + i * 45, 180));
        }
        let lines = text_lines(&boxes);
        assert_eq!(lines.len(), 6, "{lines:?}");
        assert_eq!(lines[3].page_box[1], 166);
    }

    #[test]
    fn a_few_low_letters_under_a_line_are_no_line_but_a_column_is() {
        let page = |low: &[(usize, usize, usize, usize)], first: usize| {
            let mut boxes: Vec<(usize, usize, usize, usize)> = Vec::new();
            for l in 0..5 {
                for i in (if l == 2 { first } else { 0 })..11 {
                    boxes.push((20 + i * 40, 28 + l * 60, 50 + i * 40, 52 + l * 60));
                }
            }
            boxes.extend(low);
            text_lines(&boxes).len()
        };
        let plain = page(&[], 0);
        // the tails of three letters, cut off from them and as high as a letter
        assert_eq!(page(&[(100, 174, 124, 194), (260, 174, 284, 194), (380, 174, 404, 194)], 0), plain);
        // the same beside the letters of the line: a second column, set lower
        assert_eq!(page(&[(20, 174, 44, 194), (54, 174, 78, 194), (88, 174, 112, 194)], 4), plain + 1);
    }

    #[test]
    fn harakat_of_large_text_make_no_line_over_small_footnotes() {
        // large text with a row of marks over it; the rest of the page is small print
        let mut boxes: Vec<(usize, usize, usize, usize)> = Vec::new();
        for i in 0..8 {
            boxes.push((20 + i * 55, 80, 60 + i * 55, 116));
            boxes.push((30 + i * 55, 56, 46 + i * 55, 70));
        }
        for i in 0..18 {
            boxes.push((20 + i * 24, 200, 40 + i * 24, 220));
        }
        let lines = text_lines(&boxes);
        assert_eq!(lines[0].page_box[1], 56, "{lines:?}");
        assert_eq!(lines[0].page_box[3], 116);
    }

    #[test]
    fn harakat_under_large_text_make_no_line_of_their_own() {
        // a row of marks right under large text, the next line far below
        let mut boxes: Vec<(usize, usize, usize, usize)> = Vec::new();
        for i in 0..8 {
            boxes.push((20 + i * 55, 40, 60 + i * 55, 76));
            boxes.push((30 + i * 55, 86, 46 + i * 55, 100));
        }
        for i in 0..18 {
            boxes.push((20 + i * 24, 200, 40 + i * 24, 220));
        }
        let lines = text_lines(&boxes);
        assert_eq!(lines[0].page_box[1], 40, "{lines:?}");
        assert_eq!(lines[0].page_box[3], 100);
        assert_eq!(lines[1].page_box[1], 200);
    }

    #[test]
    fn many_harakat_do_not_make_the_letters_smaller() {
        let (w, h) = (900usize, 500usize);
        let mut boxes: Vec<(usize, usize, usize, usize)> = Vec::new();
        for row in 0..4 {
            for i in 0..12 {
                let (x, y) = (60 + i * 60, 60 + row * 100);
                boxes.push((x, y, x + 45, y + 32));
                // over each letter a shadda and a damma, a tanween under it
                boxes.push((x + 4, y - 16, x + 22, y - 2));
                boxes.push((x + 26, y - 18, x + 42, y - 2));
                boxes.push((x + 4, y + 36, x + 20, y + 50));
            }
        }
        let px = page_with_words(&boxes, w, h);
        let l = segment(&Gray { w, h, px: &px }).0;
        assert!(l.unit > 28.0, "{}", l.unit);
        assert!(l.blocks.iter().all(|b| matches!(b, Block::Paragraph { .. })), "{:?}", l.blocks);
    }

    #[test]
    fn a_tilted_triple_rule_is_no_line_of_text() {
        let mut words: Vec<_> = (0..4).flat_map(|r| (0..10).map(move |k| (200 + k * 90, 300 + r * 80, 260 + k * 90, 330 + r * 80))).collect();
        // three rules, each stepping down a little on the way
        words.extend((0..3).flat_map(|r| (0..30).filter(move |k| r > 0 || *k != 25).map(move |k| (200 + k * 30, 200 + r * 9 + k / 2, 230 + k * 30, 204 + r * 9 + k / 2))));
        let count = |w: &[(usize, usize, usize, usize)]| {
            let l = segment(&Gray { w: 1300, h: 1700, px: &page_with_words(w, 1300, 1700) }).0;
            let n = l.blocks.iter().map(|b| if let Block::Paragraph { lines, .. } = b { lines.len() } else { 0 }).sum::<usize>();
            (n, l.blocks.len() - l.blocks.iter().filter(|b| matches!(b, Block::Paragraph { .. })).count())
        };
        let (lines, figures) = count(&words);
        assert_eq!(lines, 4);
        assert!(figures >= 1); // still shown
    }

    #[test]
    fn hanging_footnotes_and_wider_text_are_paragraphs() {
        // text of 4 lines, a rule, then two notes of 4 and 3 lines whose first line stands out
        let row = |y: usize, x0: usize, x1: usize, h: usize| (0..).map(move |k| (x0 + k * 50, y, x0 + k * 50 + 36, y + h)).take_while(move |b| b.2 <= x1);
        let mut words: Vec<(usize, usize, usize, usize)> = (0..4).flat_map(|r| row(200 + r * 110, 200, 1140, 26)).collect();
        words.push((700, 640, 1130, 644));
        for (r, out) in [true, false, false, false, true, false, false].into_iter().enumerate() {
            words.extend(row(680 + r * 56, 200, if out { 1140 } else { 1040 }, 24));
        }
        let l = segment(&Gray { w: 1300, h: 1700, px: &page_with_words(&words, 1300, 1700) }).0;
        let n: Vec<usize> = l.blocks.iter().filter_map(|b| if let Block::Paragraph { lines, .. } = b { Some(lines.len()) } else { None }).collect();
        assert_eq!(n, [4, 4, 3]);
    }

    #[test]
    fn a_page_number_on_a_rule_is_read_without_it() {
        for touching in [false, true] {
            let mut words: Vec<_> = (0..4).flat_map(|r| (0..10).map(move |k| (200 + k * 90, 300 + r * 80, 260 + k * 90, 330 + r * 80))).collect();
            words.push((640, 660, 656, if touching { 690 } else { 684 }));
            words.push((664, 660, 680, 684));
            words.push((200, 690, 1070, 694));
            let l = segment(&Gray { w: 1300, h: 1700, px: &page_with_words(&words, 1300, 1700) }).0;
            let lines: Vec<_> = l.blocks.iter().flat_map(|b| if let Block::Paragraph { lines, .. } = b { lines.clone() } else { vec![] }).collect();
            assert_eq!(lines.len(), 5);
            let b = lines[4].page_box;
            assert!(b[2] - b[0] < 60, "{:?}", b);
            assert_eq!(l.blocks.len() - l.blocks.iter().filter(|b| matches!(b, Block::Paragraph { .. })).count(), 1);
        }
    }

    #[test]
    fn a_grain_between_two_words_is_no_word_but_a_full_stop_or_dash_is() {
        let words = |extra: &[(usize, usize, usize, usize)]| {
            let mut boxes: Vec<_> = (0..6).map(|i| (150 + i * 50, 100, 185 + i * 50, 120)).collect();
            boxes.extend(extra);
            text_lines(&boxes)[0].words.len()
        };
        let plain = words(&[]);
        assert_eq!(words(&[(60, 110, 100, 111)]), plain + 1); // a thin dash
        assert_eq!(words(&[(100, 110, 101, 111)]), plain); // a grain
        assert_eq!(words(&[(100, 116, 103, 119)]), plain + 1); // a small full stop
        assert_eq!(words(&[(100, 114, 106, 120)]), plain + 1); // a full stop
        assert_eq!(words(&[(80, 110, 105, 113)]), plain + 1); // a dash
    }

    #[test]
    fn a_grain_of_dirt_is_no_word() {
        // letters 20 high; one grain alone at the end of the line, one beside a letter
        let lines = text_lines(&[(200, 60, 230, 80), (240, 60, 280, 80), (60, 70, 61, 71), (290, 70, 291, 71)]);
        assert_eq!(lines[0].page_box[0], 200);
        assert_eq!(lines[0].page_box[2], 291);
    }

    #[test]
    fn a_line_of_dash_and_dots_loses_nothing() {
        let mut boxes = vec![(100, 60, 400, 80), (380, 180, 398, 185), (371, 181, 375, 185), (363, 181, 367, 185), (355, 181, 359, 185)];
        for i in 0..10 {
            boxes.push((20 + i * 40, 300, 50 + i * 40, 320));
        }
        let px = page_with_words(&boxes, 500, 400);
        let (lay, _, _, strip) = segment(&Gray { w: 500, h: 400, px: &px });
        assert_eq!(lay.dropped, 0, "{:?}", lay.blocks);
        assert_eq!(strip.iter().filter(|&&p| p == 0).count(), px.iter().filter(|&&p| p == 0).count());
    }
}

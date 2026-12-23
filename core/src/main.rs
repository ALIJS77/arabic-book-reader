//! CLI: pdfar extract <file.pdf> [--page N] [--json]
//!      pdfar glyphs <file.pdf> --page N      (debug: raw glyph list)

use std::process::ExitCode;

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().collect();
    if args.len() < 3 {
        eprintln!("usage: pdfar extract <file.pdf> [--page N] [--json]\n       pdfar glyphs <file.pdf> --page N");
        return ExitCode::from(2);
    }
    if args[1] == "segment" {
        // pdfar segment <page.png> <strip_out.png>  -> layout JSON on stdout
        let (w, h, px) = match pdfar::scan::read_png_gray(&args[2]) {
            Ok(v) => v,
            Err(e) => {
                eprintln!("{e}");
                return ExitCode::from(1);
            }
        };
        let (lay, sw, sh, strip) = pdfar::scan::segment(&pdfar::scan::Gray { w, h, px: &px });
        if let Some(out) = args.get(3) {
            if let Err(e) = pdfar::scan::write_png(out, sw, sh, &strip) {
                eprintln!("{e}");
                return ExitCode::from(1);
            }
        }
        println!("{}", serde_json::to_string(&lay).unwrap());
        return ExitCode::SUCCESS;
    }
    let page: Option<usize> = args.iter().position(|a| a == "--page").and_then(|i| args.get(i + 1)).and_then(|s| s.parse().ok());
    let json = args.iter().any(|a| a == "--json");
    let bytes = match std::fs::read(&args[2]) {
        Ok(b) => b,
        Err(e) => {
            eprintln!("{e}");
            return ExitCode::from(1);
        }
    };
    let doc = match pdfar::Document::open(&bytes) {
        Ok(d) => d,
        Err(e) => {
            eprintln!("{e}");
            return ExitCode::from(1);
        }
    };
    let pages: Vec<usize> = match page {
        Some(p) if p >= 1 && p <= doc.pdf.pages.len() => vec![p - 1],
        Some(_) => {
            eprintln!("page out of range");
            return ExitCode::from(2);
        }
        None => (0..doc.pdf.pages.len()).collect(),
    };
    match args[1].as_str() {
        "glyphs" => {
            for p in pages {
                let g = doc.pdf.page_glyphs(p);
                println!("== page {} problems={:?} suspicious={:?}", p + 1, g.problems, g.suspicious_ligatures);
                for x in g.glyphs {
                    println!(
                        "{:?}\t{}\tcode={}\tw={}\tx={:.2}-{:.2}\ty={:.2}\tsize={:.1}",
                        x.text, x.font, x.code, x.width_units, x.x0, x.x1, x.y, x.size
                    );
                }
            }
        }
        "extract" => {
            let mut all = vec![];
            for p in pages {
                let r = doc.extract_page(p);
                if json {
                    all.push(r);
                } else {
                    println!("===== page {}", r.page);
                    if r.state == "ORIGINAL_IMAGE" {
                        println!("[ORIGINAL_IMAGE] {}", r.reasons.join(" | "));
                    }
                    for l in &r.lines {
                        println!("{l}");
                    }
                }
            }
            if json {
                println!("{}", serde_json::to_string_pretty(&all).unwrap());
            }
        }
        _ => {
            eprintln!("unknown command");
            return ExitCode::from(2);
        }
    }
    ExitCode::SUCCESS
}

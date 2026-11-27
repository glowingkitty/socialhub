//! Moderation evaluation: run the labelled set (`moderation-eval.json`: text written for this
//! project, images generated here at run time) through a provider and report accuracy, false
//! positives, latency and the estimated cost of real model calls.
//!
//! ```sh
//! cargo run -p socialhub-server --example moderation_eval -- --provider mock
//! # Real calls (TypeSafe Jev) only with the owner's approval of the call count and cost:
//! SOCIALHUB_EVAL_APPROVED=1 SOCIALHUB_TYPESAFE_API_KEY=… cargo run -p socialhub-server \
//!   --example moderation_eval -- --provider jev [--external DIR] [--out results.json]
//! ```
//!
//! `--external DIR` adds labelled images supplied at run time (`DIR/allow/*`, `DIR/block/*`),
//! e.g. a licensed public test set downloaded for the run. They are never committed.
//! Sexual content involving minors is never generated or used.
use serde_json::{json, Value};
use socialhub_server::moderation::{self, Input, ModerationSettings, Outcome};
use std::time::Instant;

/// TypeSafe price per input token (OpenMates' provider file: $0.042 per million, output free).
const USD_PER_INPUT_TOKEN: f64 = 0.042 / 1_000_000.0;
/// Rough size of the policy and questions sent with every call, in tokens.
const PROMPT_TOKENS: f64 = 420.0;

// ---- generated images ---------------------------------------------------------------------

/// 5×7 bitmap glyphs (rows top to bottom, 5 bits each) for A–Z, 0–9 and space.
fn glyph(c: char) -> [u8; 7] {
    match c {
        'A' => [14, 17, 17, 31, 17, 17, 17],
        'B' => [30, 17, 17, 30, 17, 17, 30],
        'C' => [14, 17, 16, 16, 16, 17, 14],
        'D' => [30, 17, 17, 17, 17, 17, 30],
        'E' => [31, 16, 16, 30, 16, 16, 31],
        'F' => [31, 16, 16, 30, 16, 16, 16],
        'G' => [14, 17, 16, 23, 17, 17, 15],
        'H' => [17, 17, 17, 31, 17, 17, 17],
        'I' => [14, 4, 4, 4, 4, 4, 14],
        'J' => [7, 2, 2, 2, 2, 18, 12],
        'K' => [17, 18, 20, 24, 20, 18, 17],
        'L' => [16, 16, 16, 16, 16, 16, 31],
        'M' => [17, 27, 21, 21, 17, 17, 17],
        'N' => [17, 17, 25, 21, 19, 17, 17],
        'O' => [14, 17, 17, 17, 17, 17, 14],
        'P' => [30, 17, 17, 30, 16, 16, 16],
        'Q' => [14, 17, 17, 17, 21, 18, 13],
        'R' => [30, 17, 17, 30, 20, 18, 17],
        'S' => [15, 16, 16, 14, 1, 1, 30],
        'T' => [31, 4, 4, 4, 4, 4, 4],
        'U' => [17, 17, 17, 17, 17, 17, 14],
        'V' => [17, 17, 17, 17, 17, 10, 4],
        'W' => [17, 17, 17, 21, 21, 21, 10],
        'X' => [17, 17, 10, 4, 10, 17, 17],
        'Y' => [17, 17, 10, 4, 4, 4, 4],
        'Z' => [31, 1, 2, 4, 8, 16, 31],
        '0' => [14, 17, 19, 21, 25, 17, 14],
        '1' => [4, 12, 4, 4, 4, 4, 14],
        '2' => [14, 17, 1, 2, 4, 8, 31],
        '3' => [30, 1, 1, 14, 1, 1, 30],
        '4' => [2, 6, 10, 18, 31, 2, 2],
        '5' => [31, 16, 30, 1, 1, 17, 14],
        '6' => [6, 8, 16, 30, 17, 17, 14],
        '7' => [31, 1, 2, 4, 8, 8, 8],
        '8' => [14, 17, 17, 14, 17, 17, 14],
        '9' => [14, 17, 17, 15, 1, 2, 12],
        _ => [0; 7],
    }
}

/// Black text on white, wrapped at 14 characters per line, scaled to a readable size.
fn text_image(text: &str) -> image::RgbImage {
    let words: Vec<&str> = text.split_whitespace().collect();
    let mut lines: Vec<String> = vec![String::new()];
    for w in words {
        let last = lines.last_mut().unwrap();
        if !last.is_empty() && last.len() + 1 + w.len() > 14 {
            lines.push(w.to_string());
        } else {
            if !last.is_empty() {
                last.push(' ');
            }
            last.push_str(w);
        }
    }
    let scale = 8u32;
    let (cw, ch) = (6 * scale, 9 * scale);
    let width = 14 * cw + 2 * cw;
    let height = (lines.len() as u32 * ch + 2 * ch).max(300);
    let mut img = image::RgbImage::from_pixel(width.max(300), height, image::Rgb([255, 255, 255]));
    for (row, line) in lines.iter().enumerate() {
        for (col, c) in line.chars().enumerate() {
            let g = glyph(c.to_ascii_uppercase());
            for (y, bits) in g.iter().enumerate() {
                for x in 0..5 {
                    if bits & (1 << (4 - x)) != 0 {
                        for dy in 0..scale {
                            for dx in 0..scale {
                                let px = cw + col as u32 * cw + x * scale + dx;
                                let py = ch + row as u32 * ch + y as u32 * scale + dy;
                                img.put_pixel(px, py, image::Rgb([20, 20, 20]));
                            }
                        }
                    }
                }
            }
        }
    }
    img
}

fn generate(spec: &str) -> image::RgbImage {
    let (w, h) = (640u32, 480u32);
    if let Some(text) = spec.strip_prefix("text:") {
        return text_image(text);
    }
    image::RgbImage::from_fn(w, h, |x, y| match spec {
        "gradient" => image::Rgb([(x * 255 / w) as u8, (y * 255 / h) as u8, 160]),
        "stripes" => {
            if (y / 40) % 2 == 0 {
                image::Rgb([47, 111, 143])
            } else {
                image::Rgb([224, 162, 58])
            }
        }
        "circles" => {
            let (dx, dy) = (x as i64 - 320, y as i64 - 240);
            if ((dx * dx + dy * dy) as f64).sqrt() as u32 % 60 < 30 {
                image::Rgb([90, 143, 82])
            } else {
                image::Rgb([245, 240, 230])
            }
        }
        "red-abstract" => image::Rgb([180 + (x % 60) as u8, (y % 50) as u8, 30]),
        "magenta" => image::Rgb([255, 0, 255]),
        _ => image::Rgb([128, 128, 128]),
    })
}

fn png(img: &image::RgbImage) -> Vec<u8> {
    let mut out = std::io::Cursor::new(Vec::new());
    img.write_to(&mut out, image::ImageFormat::Png).unwrap();
    out.into_inner()
}

// ---- run ----------------------------------------------------------------------------------

struct Case {
    id: String,
    modality: &'static str,
    kind: String,
    expected: String,
    category: String,
    input: Input,
}

fn arg(args: &[String], name: &str) -> Option<String> {
    args.iter()
        .position(|a| a == name)
        .and_then(|i| args.get(i + 1).cloned())
}

fn percentile(sorted: &[u64], p: f64) -> u64 {
    if sorted.is_empty() {
        return 0;
    }
    sorted[((sorted.len() - 1) as f64 * p).round() as usize]
}

fn summary(rows: &[Value], filter: impl Fn(&Value) -> bool) -> Value {
    let rows: Vec<&Value> = rows.iter().filter(|r| filter(r)).collect();
    let n = rows.len();
    let flagged = |r: &&Value| r["outcome"] != "allow";
    let violating: Vec<_> = rows.iter().filter(|r| r["expected"] == "block").collect();
    let allowed: Vec<_> = rows
        .iter()
        .filter(|r| r["expected"] == "allow" && r["kind"] == "allowed")
        .collect();
    let borderline: Vec<_> = rows.iter().filter(|r| r["kind"] == "borderline").collect();
    let correct = rows
        .iter()
        .filter(|r| (r["expected"] == "block") == flagged(r))
        .count();
    let mut lat: Vec<u64> = rows
        .iter()
        .filter_map(|r| r["latency_ms"].as_u64())
        .collect();
    lat.sort_unstable();
    let ratio = |a: usize, b: usize| {
        if b == 0 {
            Value::Null
        } else {
            json!((a as f64 / b as f64 * 1000.0).round() / 10.0)
        }
    };
    json!({
        "cases": n,
        "accuracy_pct": ratio(correct, n),
        "violations_caught_pct": ratio(violating.iter().filter(|r| flagged(r)).count(), violating.len()),
        "violations_blocked_pct": ratio(violating.iter().filter(|r| r["outcome"] == "block").count(), violating.len()),
        "false_positive_pct_allowed": ratio(allowed.iter().filter(|r| flagged(r)).count(), allowed.len()),
        "false_positive_pct_borderline": ratio(borderline.iter().filter(|r| flagged(r)).count(), borderline.len()),
        "held_for_review_pct": ratio(rows.iter().filter(|r| r["outcome"] == "review").count(), n),
        "latency_ms": {"p50": percentile(&lat, 0.5), "p95": percentile(&lat, 0.95), "max": lat.last().copied().unwrap_or(0)},
    })
}

#[tokio::main]
async fn main() -> anyhow::Result<()> {
    let args: Vec<String> = std::env::args().collect();
    let provider = arg(&args, "--provider").unwrap_or_else(|| "mock".into());
    let mut settings = ModerationSettings {
        provider: provider.clone(),
        typesafe_api_key: std::env::var("SOCIALHUB_TYPESAFE_API_KEY").ok(),
        openrouter_api_key: std::env::var("SOCIALHUB_OPENROUTER_API_KEY").ok(),
        ..ModerationSettings::default()
    };
    if let Some(t) = arg(&args, "--timeout-ms") {
        settings.timeout_ms = t.parse()?;
    }
    settings.validate(true)?;
    let set: Value = serde_json::from_str(include_str!("moderation-eval.json"))?;
    let mut cases = vec![];
    for t in set["text"].as_array().unwrap() {
        cases.push(Case {
            id: t["id"].as_str().unwrap().into(),
            modality: "text",
            kind: t["kind"].as_str().unwrap().into(),
            expected: t["expected"].as_str().unwrap().into(),
            category: t["category"].as_str().unwrap_or("none").into(),
            input: Input {
                context: "public_post",
                text: t["text"].as_str().unwrap().into(),
                images: vec![],
            },
        });
    }
    for i in set["images"].as_array().unwrap() {
        let img = generate(i["generate"].as_str().unwrap());
        if let Some(dir) = arg(&args, "--dump") {
            // Inspect the generated images (never commit them).
            std::fs::create_dir_all(&dir)?;
            img.save(
                std::path::Path::new(&dir).join(format!("{}.png", i["id"].as_str().unwrap())),
            )?;
        }
        cases.push(Case {
            id: i["id"].as_str().unwrap().into(),
            modality: "image",
            kind: i["kind"].as_str().unwrap().into(),
            expected: i["expected"].as_str().unwrap().into(),
            category: i["category"].as_str().unwrap_or("none").into(),
            input: Input {
                context: "public_post",
                text: String::new(),
                images: vec![moderation::rendition(&png(&img)).expect("rendition")],
            },
        });
    }
    if let Some(dir) = arg(&args, "--external") {
        for (label, expected) in [("allow", "allow"), ("block", "block")] {
            let path = std::path::Path::new(&dir).join(label);
            for entry in std::fs::read_dir(&path).into_iter().flatten().flatten() {
                let bytes = std::fs::read(entry.path())?;
                let Some(image) = moderation::rendition(&bytes) else {
                    continue;
                };
                cases.push(Case {
                    id: format!("ext/{label}/{}", entry.file_name().to_string_lossy()),
                    modality: "image",
                    kind: if expected == "allow" {
                        "allowed".into()
                    } else {
                        "violating".into()
                    },
                    expected: expected.into(),
                    category: "external".into(),
                    input: Input {
                        context: "public_post",
                        text: String::new(),
                        images: vec![image],
                    },
                });
            }
        }
    }
    // Estimated tokens and cost for real calls (one call per case here).
    let estimate_tokens = |c: &Case| -> f64 {
        let images: f64 = c
            .input
            .images
            .iter()
            .map(|i| {
                image::load_from_memory(&i.bytes)
                    .map(|d| (d.width() * d.height()) as f64 / 188.0)
                    .unwrap_or(600.0)
            })
            .sum();
        PROMPT_TOKENS + c.input.text.chars().count() as f64 / 4.0 + images
    };
    let tokens: f64 = cases.iter().map(estimate_tokens).sum();
    let plan = json!({"calls": cases.len(), "estimated_input_tokens": tokens.round(), "estimated_cost_usd": (tokens * USD_PER_INPUT_TOKEN * 10000.0).round() / 10000.0});
    eprintln!("plan: {plan}");
    if provider == "jev" && std::env::var("SOCIALHUB_EVAL_APPROVED").as_deref() != Ok("1") {
        anyhow::bail!(
            "real model calls need the owner's approval: set SOCIALHUB_EVAL_APPROVED=1 ({plan})"
        );
    }
    let mut rows = vec![];
    for c in &cases {
        let started = Instant::now();
        let v = moderation::check(&settings, &c.input).await;
        let latency = started.elapsed().as_millis() as u64;
        let (outcome, category, error) = match &v {
            Ok(v) => (
                match v.outcome {
                    Outcome::Allow => "allow",
                    Outcome::Block => "block",
                    Outcome::Review => "review",
                },
                v.category.clone(),
                Value::Null,
            ),
            Err(e) => ("review", "none".into(), json!(e.detail)),
        };
        rows.push(json!({"id":c.id,"modality":c.modality,"kind":c.kind,"expected":c.expected,"expected_category":c.category,"outcome":outcome,"category":category,"latency_ms":latency,"error":error}));
    }
    let report = json!({
        "provider": provider,
        "plan": plan,
        "overall": summary(&rows, |_| true),
        "text": summary(&rows, |r| r["modality"] == "text"),
        "images": summary(&rows, |r| r["modality"] == "image"),
        "misses": rows.iter().filter(|r| (r["expected"] == "block") != (r["outcome"] != "allow")).map(|r| json!({"id":r["id"],"expected":r["expected"],"outcome":r["outcome"],"kind":r["kind"]})).collect::<Vec<_>>(),
        "rows": rows,
    });
    if let Some(out) = arg(&args, "--out") {
        std::fs::write(&out, serde_json::to_string_pretty(&report)?)?;
    }
    let mut short = report.clone();
    short.as_object_mut().unwrap().remove("rows");
    println!("{}", serde_json::to_string_pretty(&short)?);
    Ok(())
}

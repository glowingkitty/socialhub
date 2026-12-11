//! Embeds the server's message files (`frontend/src/lib/i18n/messages/<lang>/{server,email}.json`,
//! docs/i18n.md). The language folders are found here, so adding a language means adding files:
//! the next build picks it up (`src/i18n.rs` parses the table once).
use std::{env, fs, path::Path};

const NAMESPACES: [&str; 2] = ["server", "email"];

fn main() {
    let manifest = env::var("CARGO_MANIFEST_DIR").expect("CARGO_MANIFEST_DIR");
    let messages = Path::new(&manifest).join("../../frontend/src/lib/i18n/messages");
    println!("cargo:rerun-if-changed={}", messages.display());
    let mut languages: Vec<String> = fs::read_dir(&messages)
        .map(|entries| {
            entries
                .filter_map(|e| e.ok())
                .filter(|e| e.path().is_dir())
                .filter_map(|e| e.file_name().into_string().ok())
                .filter(|name| valid_code(name))
                .collect()
        })
        .unwrap_or_default();
    languages.sort();
    let mut table = String::from(
        "/// (language, namespace, JSON) for every message file the server uses.\npub const FILES: &[(&str, &str, &str)] = &[\n",
    );
    for lang in &languages {
        for ns in NAMESPACES {
            let file = messages.join(lang).join(format!("{ns}.json"));
            if file.is_file() {
                let path = file.canonicalize().expect("message file path");
                println!("cargo:rerun-if-changed={}", path.display());
                table.push_str(&format!(
                    "    ({lang:?}, {ns:?}, include_str!({:?})),\n",
                    path.display().to_string()
                ));
            }
        }
    }
    table.push_str("];\n/// Every language folder, also ones without server files yet (English fills in).\npub const LANGUAGES: &[&str] = &[");
    for lang in &languages {
        table.push_str(&format!("{lang:?}, "));
    }
    table.push_str("];\n");
    let out = Path::new(&env::var("OUT_DIR").expect("OUT_DIR")).join("i18n_files.rs");
    fs::write(out, table).expect("write i18n_files.rs");
}

/// `de`, `pt-BR`, `zh-Hant` (the same rule as frontend/scripts/i18n.mjs).
fn valid_code(name: &str) -> bool {
    let mut parts = name.split('-');
    let primary = parts.next().unwrap_or("");
    (2..=3).contains(&primary.len())
        && primary.chars().all(|c| c.is_ascii_lowercase())
        && parts.all(|p| {
            (p.len() == 2 && p.chars().all(|c| c.is_ascii_uppercase()))
                || (p.len() == 4
                    && p.starts_with(|c: char| c.is_ascii_uppercase())
                    && p[1..].chars().all(|c| c.is_ascii_lowercase()))
        })
}

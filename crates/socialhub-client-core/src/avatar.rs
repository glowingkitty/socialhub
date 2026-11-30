//! Generated default avatars (docs/specs/generated-avatars.md): every identity without a photo
//! shows a deterministic identicon drawn from its public identity key, so any device that knows
//! the key draws the same picture with nothing stored, transferred or moderated.
//!
//! The key is the account's Ed25519 signing public key (`signing_public_key`, the 32 decoded
//! bytes). A guest creates it with its device identity, an account upgrade keeps it (the core
//! refuses an `identity_changed` login), the server publishes it with every person view and
//! connections pin it. Surfaces that know no public key (demo fixtures, public previews) use the
//! UTF-8 bytes of `socialhub-person/<app person id>` instead ([`fallback_key`]).
//!
//! Version 1, the reference for the TypeScript (`frontend/src/lib/generated-avatar.ts`) and Swift
//! (`SocialHubKit/GeneratedAvatar.swift`) ports; all three are checked against
//! `docs/specs/generated-avatars.vectors.json`:
//! - `d = SHA-256("socialhub/generated-avatar/v1" || 0x00 || key)`.
//! - Background `PALETTE[d[0] % 8]`, pattern in `FOREGROUND`.
//! - Pattern: a 5 × 5 grid mirrored left to right, so 15 free cells (rows 0–4, columns 0–2;
//!   cell `i = row * 3 + column`). For attempt `t` in 0..15 the cells are bits 0–14 of
//!   `d[1 + 2t] | d[2 + 2t] << 8`; the first attempt with 4 to 11 cells set wins, else
//!   [`FALLBACK_CELLS`]. Column `c` of a full row shows free column `min(c, 4 - c)`.
//! - Drawing on a 160 × 160 tile: background square, then every set cell as a 20 × 20 square at
//!   `(30 + 20 * column, 30 + 20 * row)` in one path (the grid stays inside the round mask).
use serde::Serialize;
use sha2::{Digest, Sha256};

pub const VERSION: u32 = 1;
pub const DOMAIN: &[u8] = b"socialhub/generated-avatar/v1\0";
/// Accents of the app palettes (terracotta, lagoon, orchid lightened a step) and the placeholder palette, chosen
/// so the white pattern keeps ≥ 4.5:1 and the tile ≥ 3:1 against the light and dark pages.
pub const PALETTE: [&str; 8] = [
    "#AE5136", "#167B80", "#8858A8", "#3F7D4E", "#B4476E", "#8A6A3B", "#3B72A6", "#197B68",
];
pub const FOREGROUND: &str = "#FFFFFF";
/// Free cells used when no attempt has 4 to 11 cells set (practically never).
pub const FALLBACK_CELLS: u16 = 0b010_101_010_101_010;
pub const SIZE: u32 = 160;
pub const GRID_ORIGIN: u32 = 30;
pub const CELL: u32 = 20;

#[derive(Debug, Clone, PartialEq, Eq, Serialize)]
pub struct GeneratedAvatar {
    pub v: u32,
    pub palette: u8,
    pub background: &'static str,
    pub foreground: &'static str,
    /// 25 characters, row by row, `1` for a drawn cell.
    pub cells: String,
}

/// The stand-in key for a person whose public key this surface does not know.
pub fn fallback_key(person_id: &str) -> Vec<u8> {
    format!("socialhub-person/{person_id}").into_bytes()
}

fn free_cells(digest: &[u8]) -> u16 {
    (0..15)
        .map(|t| (digest[1 + 2 * t] as u16 | (digest[2 + 2 * t] as u16) << 8) & 0x7fff)
        .find(|bits| (4..=11).contains(&bits.count_ones()))
        .unwrap_or(FALLBACK_CELLS)
}

pub fn generate(key: &[u8]) -> GeneratedAvatar {
    let digest = Sha256::new()
        .chain_update(DOMAIN)
        .chain_update(key)
        .finalize();
    let palette = digest[0] % PALETTE.len() as u8;
    let free = free_cells(&digest);
    let cells = (0..5)
        .flat_map(|row| (0..5).map(move |column: usize| (row, column)))
        .map(|(row, column)| {
            let i = row * 3 + column.min(4 - column);
            if free >> i & 1 == 1 {
                '1'
            } else {
                '0'
            }
        })
        .collect();
    GeneratedAvatar {
        v: VERSION,
        palette,
        background: PALETTE[palette as usize],
        foreground: FOREGROUND,
        cells,
    }
}

/// The SVG every platform draws (byte for byte the same on web; Apple draws the same geometry).
pub fn svg(avatar: &GeneratedAvatar) -> String {
    let mut path = String::new();
    for (i, cell) in avatar.cells.chars().enumerate() {
        if cell == '1' {
            let (row, column) = (i as u32 / 5, i as u32 % 5);
            path.push_str(&format!(
                "M{} {}h{CELL}v{CELL}h-{CELL}z",
                GRID_ORIGIN + CELL * column,
                GRID_ORIGIN + CELL * row
            ));
        }
    }
    format!(
        "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"{SIZE}\" height=\"{SIZE}\" viewBox=\"0 0 {SIZE} {SIZE}\" data-avatar=\"generated-v{}\"><rect width=\"{SIZE}\" height=\"{SIZE}\" fill=\"{}\"/><path fill=\"{}\" d=\"{path}\"/></svg>",
        avatar.v, avatar.background, avatar.foreground
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::{json, Value};
    use std::collections::HashSet;

    const VECTORS: &str = include_str!("../../../docs/specs/generated-avatars.vectors.json");

    fn unhex(hex: &str) -> Vec<u8> {
        (0..hex.len())
            .step_by(2)
            .map(|i| u8::from_str_radix(&hex[i..i + 2], 16).unwrap())
            .collect()
    }
    fn hex(bytes: &[u8]) -> String {
        bytes.iter().map(|b| format!("{b:02x}")).collect()
    }
    fn sample_key(n: u32) -> Vec<u8> {
        Sha256::digest(format!("sample-key-{n}")).to_vec()
    }
    fn vector(key: &[u8]) -> Value {
        let avatar = generate(key);
        json!({"key":hex(key),"palette":avatar.palette,"background":avatar.background,
            "foreground":avatar.foreground,"cells":avatar.cells,"svg":svg(&avatar)})
    }
    /// The inputs of the shared vectors: edge cases, sampled 32-byte keys and fallback keys.
    fn vector_keys() -> Vec<Vec<u8>> {
        let mut keys = vec![
            vec![],
            vec![0; 32],
            vec![0xff; 32],
            (0..32).collect::<Vec<u8>>(),
        ];
        keys.extend((0..12).map(sample_key));
        for id in ["me", "marco", "acct:3f2a9c", "public-preview:one"] {
            keys.push(fallback_key(id));
        }
        keys
    }

    fn luminance(hex: &str) -> f64 {
        let channel = |i: usize| {
            let c = u8::from_str_radix(&hex[1 + 2 * i..3 + 2 * i], 16).unwrap() as f64 / 255.0;
            if c <= 0.04045 {
                c / 12.92
            } else {
                ((c + 0.055) / 1.055).powf(2.4)
            }
        };
        0.2126 * channel(0) + 0.7152 * channel(1) + 0.0722 * channel(2)
    }
    fn contrast(a: &str, b: &str) -> f64 {
        let (a, b) = (luminance(a), luminance(b));
        (a.max(b) + 0.05) / (a.min(b) + 0.05)
    }

    #[test]
    fn shared_vectors_match() {
        let file: Value = serde_json::from_str(VECTORS).unwrap();
        assert_eq!(file["v"], VERSION);
        let expected: Vec<Value> = vector_keys().iter().map(|k| vector(k)).collect();
        if std::env::var_os("UPDATE_AVATAR_VECTORS").is_some() {
            let path = concat!(
                env!("CARGO_MANIFEST_DIR"),
                "/../../docs/specs/generated-avatars.vectors.json"
            );
            let file = json!({"v":VERSION,"about":"Generated avatar test vectors (docs/specs/generated-avatars.md): key = hex input bytes. Checked by Rust, TypeScript and Swift tests.","vectors":expected});
            std::fs::write(path, serde_json::to_string_pretty(&file).unwrap() + "\n").unwrap();
            return;
        }
        assert_eq!(
            file["vectors"],
            json!(expected),
            "regenerate with UPDATE_AVATAR_VECTORS=1 only for a new version"
        );
        for v in file["vectors"].as_array().unwrap() {
            let avatar = generate(&unhex(v["key"].as_str().unwrap()));
            assert_eq!(svg(&avatar), v["svg"].as_str().unwrap());
        }
    }

    #[test]
    fn same_key_same_avatar() {
        for n in 0..50 {
            assert_eq!(generate(&sample_key(n)), generate(&sample_key(n)));
        }
    }

    #[test]
    fn different_keys_differ() {
        let avatars: Vec<_> = (0..500).map(|n| generate(&sample_key(n))).collect();
        let distinct: HashSet<_> = avatars
            .iter()
            .map(|a| (a.palette, a.cells.clone()))
            .collect();
        // 8 colours × ~31k patterns: a few collisions in 500 keys at most.
        assert!(distinct.len() >= 495, "{} distinct of 500", distinct.len());
        let colours: HashSet<_> = avatars.iter().map(|a| a.palette).collect();
        assert_eq!(colours.len(), PALETTE.len());
        // Changing one bit of a key changes its avatar.
        let key = sample_key(1);
        let mut flipped = key.clone();
        flipped[31] ^= 1;
        assert_ne!(generate(&key), generate(&flipped));
    }

    #[test]
    fn patterns_are_mirrored_and_balanced() {
        for n in 0..500 {
            let cells: Vec<char> = generate(&sample_key(n)).cells.chars().collect();
            assert_eq!(cells.len(), 25);
            for row in 0..5 {
                for column in 0..5 {
                    assert_eq!(cells[row * 5 + column], cells[row * 5 + 4 - column]);
                }
            }
            let free = (0..5)
                .flat_map(|row| (0..3).map(move |column| row * 5 + column))
                .filter(|&i| cells[i] == '1')
                .count();
            assert!((4..=11).contains(&free), "{free} cells");
        }
    }

    #[test]
    fn colours_have_contrast_in_light_and_dark() {
        // Page backgrounds of every palette, light and dark (frontend/src/lib/styles.css,
        // themes.css, compact.css; the Apple theme uses the same tokens).
        let pages = [
            "#FFFFFF", "#FCF8F1", "#F2F9F8", "#FAF5FC", "#191D21", "#191919", "#15100E", "#0B1719",
            "#000000",
        ];
        for background in PALETTE {
            assert!(
                contrast(background, FOREGROUND) >= 4.5,
                "{background} pattern"
            );
            for page in pages {
                assert!(contrast(background, page) >= 3.0, "{background} on {page}");
            }
        }
    }

    #[test]
    fn grid_stays_inside_the_round_mask() {
        let corner = (GRID_ORIGIN as f64 - SIZE as f64 / 2.0).abs() * 2f64.sqrt();
        assert!(corner < SIZE as f64 / 2.0);
        assert_eq!(GRID_ORIGIN * 2 + CELL * 5, SIZE);
    }
}

//! `face-pack <original.onnx> <out.shface>`: write the compact SFace file the apps load (see
//! `socialhub_face::pack`). The input must be the pinned original model. Prints the output's size
//! and SHA-256, and how close its embeddings stay to the original's on generated pictures (the
//! measured drift on real faces is in docs/specs/profile-verification.md "Models").
use anyhow::{ensure, Context, Result};
use sha2::{Digest, Sha256};
use socialhub_face::{cosine, pack, Matcher, INPUT, MODEL_SHA256, SIZE};

fn main() -> Result<()> {
    let args: Vec<String> = std::env::args().skip(1).collect();
    ensure!(
        args.len() == 2,
        "usage: face-pack <original.onnx> <out.shface>"
    );
    let original = std::fs::read(&args[0]).with_context(|| format!("read {}", args[0]))?;
    ensure!(
        format!("{:x}", Sha256::digest(&original)) == MODEL_SHA256,
        "{} is not the pinned SFace model",
        args[0]
    );
    let packed = pack::pack(&original)?;
    let digest = format!("{:x}", Sha256::digest(&packed));
    let tmp = format!("{}.part", args[1]);
    std::fs::write(&tmp, &packed)?;
    std::fs::rename(&tmp, &args[1])?;
    println!(
        "face-pack: {} ({:.2} MB, sha256 {digest})",
        args[1],
        packed.len() as f64 / 1e6
    );
    if digest != socialhub_face::PACKED_SHA256 {
        println!("face-pack: PACKED_SHA256 in socialhub-face differs; update it to load this file");
        return Ok(());
    }
    let a = Matcher::load(&original)?;
    let b = Matcher::load(&packed)?;
    let mut worst = 1f32;
    for k in 0..24usize {
        let picture: Vec<f32> = (0..INPUT)
            .map(|i| {
                let (c, y, x) = (i / (SIZE * SIZE), (i / SIZE) % SIZE, i % SIZE);
                (((x * (3 + k % 5) + y * (5 + k % 7) + c * 40 + k * 13) % 230) as f32)
                    .clamp(0.0, 255.0)
            })
            .collect();
        worst = worst.min(cosine(&a.embed(&picture)?, &b.embed(&picture)?));
    }
    println!("face-pack: lowest cosine original vs packed on generated pictures: {worst:.4}");
    Ok(())
}

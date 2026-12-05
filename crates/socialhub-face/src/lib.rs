//! On-device face match for optional profile verification (docs/specs/profile-verification.md).
//!
//! The apps align faces to 112×112 (five landmarks, the ArcFace template) and pass the pixels
//! here; this crate computes SFace embeddings with tract (pure-Rust ONNX inference) and decides.
//! Embeddings and similarity scores never leave this crate: callers get only an outcome. Nothing
//! here touches the network or storage; the caller drops the pixels after the call.
//!
//! Model: OpenCV Zoo `face_recognition_sface_2021dec.onnx` (Apache-2.0, 36.9 MB, LFW 99.40 %),
//! pinned by SHA-256. Web runs this crate as its own WASM module in a worker, loaded only when
//! someone starts a verification; Apple links it into `socialhub-apple-core`.
//! On-device face match for optional profile verification (docs/specs/profile-verification.md):
//! YuNet finds a face and its five landmarks (`detect`), the face is aligned (`align`, and
//! `align.ts` on the web for camera frames), and SFace turns it into an embedding compared by
//! cosine similarity. The apps load SFace as the compact packed file (`pack`). Nothing here does
//! any network or file access: callers hand in the model bytes and the pixels.
pub mod align;
pub mod detect;
pub mod pack;

pub use detect::{Detector, Face, DETECTOR_FILE, DETECTOR_SHA256};

use anyhow::{bail, ensure, Context, Result};
use serde_json::{json, Value};
use sha2::{Digest, Sha256};
use tract_onnx::prelude::*;

/// Side of the aligned face and the number of input floats (planar RGB, 0–255).
pub const SIZE: usize = 112;
pub const INPUT: usize = 3 * SIZE * SIZE;
pub const DIM: usize = 128;
/// SHA-256 of the pinned original model (OpenCV Zoo, 36.9 MB): the input of `face-pack`.
pub const MODEL_SHA256: &str = "0ba9fbfa01b5270c96627c4ef784da859931e02f04419c829e83484087c34e79";
pub const MODEL_FILE: &str = "face_recognition_sface_2021dec.onnx";
/// The packed model the apps load (`face-pack` output; deterministic, so its hash is pinned too).
pub const PACKED_FILE: &str = "face_recognition_sface_2021dec.shface";
pub const PACKED_SHA256: &str = "5c1411d36a59b7400cb5e819d2fe9e9665601e697b71475e809efe9efa820b96";

/// Cosine similarity a single live frame needs (OpenCV's published SFace threshold).
pub const FRAME_MATCH: f32 = 0.363;
/// The median over the live frames must reach this stricter value.
pub const MEDIAN_MATCH: f32 = 0.40;
/// At most this many live frames may fall below `FRAME_MATCH` (a blink, motion blur).
pub const ALLOWED_MISSES: usize = 1;
/// Every pair of live frames must look like the same person (no face swapped mid-check).
pub const SAME_SESSION: f32 = 0.50;
/// Live frames needed for a decision.
pub const MIN_LIVE: usize = 3;
pub const MAX_LIVE: usize = 9;
/// An aligned face needs at least this much detail (standard deviation of its pixel values,
/// 0–255): flat crops (a blank wall, a colour block, a covered camera) embed alike and could
/// match each other, so they are refused as `face_unclear`.
pub const MIN_DETAIL: f32 = 12.0;

/// Standard deviation of the pixel values of one aligned face.
pub fn detail(pixels: &[f32]) -> f32 {
    let n = pixels.len().max(1) as f32;
    let mean = pixels.iter().sum::<f32>() / n;
    (pixels.iter().map(|p| (p - mean) * (p - mean)).sum::<f32>() / n).sqrt()
}

/// What the caller learns: no score, no embedding.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Outcome {
    /// The live face matches the profile picture.
    Match,
    /// The live face does not match the profile picture.
    NoMatch,
    /// The live frames don't show one and the same person.
    Inconsistent,
}
impl Outcome {
    pub fn as_str(self) -> &'static str {
        match self {
            Outcome::Match => "match",
            Outcome::NoMatch => "no_match",
            Outcome::Inconsistent => "inconsistent",
        }
    }
}

pub type Embedding = [f32; DIM];

fn normalized(v: &[f32]) -> Result<Embedding> {
    ensure!(v.len() == DIM, "invalid_embedding");
    ensure!(v.iter().all(|x| x.is_finite()), "invalid_embedding");
    let norm = v.iter().map(|x| x * x).sum::<f32>().sqrt();
    ensure!(norm > 1e-6, "invalid_embedding");
    let mut out = [0f32; DIM];
    for (o, x) in out.iter_mut().zip(v) {
        *o = x / norm;
    }
    Ok(out)
}

pub fn cosine(a: &Embedding, b: &Embedding) -> f32 {
    a.iter().zip(b).map(|(x, y)| x * y).sum()
}

/// The decision, from normalized embeddings.
pub fn decide(profile: &Embedding, live: &[Embedding]) -> Result<Outcome> {
    ensure!(
        (MIN_LIVE..=MAX_LIVE).contains(&live.len()),
        "too_few_frames"
    );
    for (i, a) in live.iter().enumerate() {
        for b in &live[i + 1..] {
            if cosine(a, b) < SAME_SESSION {
                return Ok(Outcome::Inconsistent);
            }
        }
    }
    let mut scores: Vec<f32> = live.iter().map(|l| cosine(profile, l)).collect();
    scores.sort_by(|a, b| a.total_cmp(b));
    let median = scores[scores.len() / 2];
    let misses = scores.iter().filter(|s| **s < FRAME_MATCH).count();
    Ok(if median >= MEDIAN_MATCH && misses <= ALLOWED_MISSES {
        Outcome::Match
    } else {
        Outcome::NoMatch
    })
}

/// A replaced private picture counts as the same person only from this cosine similarity on:
/// stricter than a live check (one photo against one photo, no liveness), so "unsure" removes the
/// badge.
pub const PHOTO_MATCH: f32 = 0.50;
/// A picture must show one clear face: the best face needs this score, and no second face may
/// come close (this score and half the best face's area).
pub const PHOTO_FACE_SCORE: f32 = 0.8;

/// Old verified picture against the new one.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum PhotoOutcome {
    /// Clearly the same person: the badge moves to the new picture.
    Same,
    /// Clearly someone else.
    Different,
    /// No single clear face, or in between: treated like a different person.
    Unsure,
}
impl PhotoOutcome {
    pub fn as_str(self) -> &'static str {
        match self {
            PhotoOutcome::Same => "same",
            PhotoOutcome::Different => "different",
            PhotoOutcome::Unsure => "unsure",
        }
    }
}

/// The one clear face of a picture, if it has exactly one.
pub fn main_face(faces: &[Face]) -> Option<&Face> {
    let area = |f: &Face| f.bbox[2] * f.bbox[3];
    let best = faces
        .iter()
        .filter(|f| f.score >= PHOTO_FACE_SCORE)
        .max_by(|a, b| area(a).total_cmp(&area(b)))?;
    let rivals = faces
        .iter()
        .filter(|f| {
            !std::ptr::eq(*f, best) && f.score >= PHOTO_FACE_SCORE && area(f) >= area(best) * 0.5
        })
        .count();
    (rivals == 0).then_some(best)
}

/// The photo decision from two embeddings.
pub fn decide_photos(old: &Embedding, new: &Embedding) -> PhotoOutcome {
    let c = cosine(old, new);
    if c >= PHOTO_MATCH {
        PhotoOutcome::Same
    } else if c < FRAME_MATCH {
        PhotoOutcome::Different
    } else {
        PhotoOutcome::Unsure
    }
}

/// An RGBA picture: pixels, width, height.
pub type Picture<'a> = (&'a [u8], usize, usize);

/// The loaded model.
pub struct Matcher {
    model: std::sync::Arc<TypedRunnableModel>,
}

impl Matcher {
    /// Load the model from its bytes: the packed file the apps ship, or the original it was made
    /// from (tests, `face-pack`). Anything else is refused.
    pub fn load(bytes: &[u8]) -> Result<Self> {
        let digest = format!("{:x}", Sha256::digest(bytes));
        let model = if digest == PACKED_SHA256 {
            pack::load(bytes, [1, 3, SIZE, SIZE])?
        } else if digest == MODEL_SHA256 {
            tract_onnx::onnx()
                .model_for_read(&mut std::io::Cursor::new(bytes))
                .context("face_model_invalid")?
                .with_input_fact(0, f32::fact([1, 3, SIZE, SIZE]).into())?
                .into_optimized()?
                .into_runnable()?
        } else {
            bail!("face_model_mismatch")
        };
        Ok(Self { model })
    }

    /// The embedding of the one clear face of a picture, or why there is none.
    pub fn picture_embedding(
        &self,
        detector: &Detector,
        (rgba, w, h): Picture,
    ) -> Result<Embedding> {
        let faces = detector.detect(rgba, w, h)?;
        if faces.iter().all(|f| f.score < PHOTO_FACE_SCORE) {
            bail!("photo_no_face");
        }
        let face = main_face(&faces).context("photo_many_faces")?;
        self.embed(&align::aligned_pixels(rgba, w, h, &face.points)?)
    }

    /// A verified person replaced their private picture: is the new one clearly the same person?
    /// Any failure (no face, several faces, unclear) is `Unsure`.
    pub fn compare_photos(&self, detector: &Detector, old: Picture, new: Picture) -> PhotoOutcome {
        match (
            self.picture_embedding(detector, old),
            self.picture_embedding(detector, new),
        ) {
            (Ok(a), Ok(b)) => decide_photos(&a, &b),
            _ => PhotoOutcome::Unsure,
        }
    }

    /// The normalized embedding of one aligned face (planar RGB, 0–255).
    pub fn embed(&self, pixels: &[f32]) -> Result<Embedding> {
        ensure!(pixels.len() == INPUT, "invalid_face_pixels");
        ensure!(pixels.iter().all(|x| x.is_finite()), "invalid_face_pixels");
        ensure!(detail(pixels) >= MIN_DETAIL, "face_unclear");
        let input = Tensor::from_shape(&[1, 3, SIZE, SIZE], pixels)?;
        let out = self.model.run(tvec!(input.into()))?;
        let view = out[0].to_plain_array_view::<f32>()?;
        normalized(view.as_slice().context("invalid_embedding")?)
    }

    /// Compare the profile face with the live faces (`live`: several aligned faces back to back).
    pub fn compare(&self, profile: &[f32], live: &[f32]) -> Result<Outcome> {
        if !live.len().is_multiple_of(INPUT) {
            bail!("invalid_face_pixels");
        }
        let p = self.embed(profile)?;
        let l = live
            .chunks(INPUT)
            .map(|c| self.embed(c))
            .collect::<Result<Vec<_>>>()?;
        decide(&p, &l)
    }
}

/// JSON result for the bindings: `{"outcome": "match"|"no_match"|"inconsistent"}` or `{"error"}`.
pub fn result_json(r: Result<Outcome>) -> Value {
    match r {
        Ok(o) => json!({"outcome": o.as_str()}),
        Err(e) => json!({"error": e.to_string()}),
    }
}

#[cfg(target_arch = "wasm32")]
mod wasm {
    use super::*;
    use wasm_bindgen::prelude::*;

    /// YuNet for the face worker: camera frames during the check and pictures.
    #[wasm_bindgen]
    pub struct FaceDetector(Detector);

    #[wasm_bindgen]
    impl FaceDetector {
        #[wasm_bindgen(constructor)]
        pub fn new(model: &[u8]) -> Result<FaceDetector, JsError> {
            Detector::load(model)
                .map(FaceDetector)
                .map_err(|e| JsError::new(&e.to_string()))
        }
        /// `{"faces":[{score, box, points}]}` or `{"error"}` as JSON text.
        pub fn detect(&self, rgba: &[u8], width: usize, height: usize) -> String {
            match self.0.detect(rgba, width, height) {
                Ok(f) => json!({"faces": f.iter().map(Face::json).collect::<Vec<_>>()}).to_string(),
                Err(e) => json!({"error": e.to_string()}).to_string(),
            }
        }
    }

    #[wasm_bindgen]
    pub struct FaceMatcher(Matcher);

    #[wasm_bindgen]
    impl FaceMatcher {
        #[wasm_bindgen(constructor)]
        pub fn new(model: &[u8]) -> Result<FaceMatcher, JsError> {
            Matcher::load(model)
                .map(FaceMatcher)
                .map_err(|e| JsError::new(&e.to_string()))
        }
        /// `{"outcome"}` or `{"error"}` as JSON text.
        pub fn compare(&self, profile: &[f32], live: &[f32]) -> String {
            result_json(self.0.compare(profile, live)).to_string()
        }
        /// `{"outcome": "same"|"different"|"unsure"}` as JSON text.
        #[allow(clippy::too_many_arguments)]
        pub fn compare_photos(
            &self,
            detector: &FaceDetector,
            old: &[u8],
            old_width: usize,
            old_height: usize,
            new: &[u8],
            new_width: usize,
            new_height: usize,
        ) -> String {
            let o = self.0.compare_photos(
                &detector.0,
                (old, old_width, old_height),
                (new, new_width, new_height),
            );
            json!({"outcome": o.as_str()}).to_string()
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A unit vector along axis `i`.
    fn axis(i: usize) -> Embedding {
        let mut v = [0f32; DIM];
        v[i] = 1.0;
        v
    }
    /// A unit vector with cosine `c` to `axis(0)`, turned towards axis `j`.
    fn at(c: f32, j: usize) -> Embedding {
        let mut v = [0f32; DIM];
        v[0] = c;
        v[j] = (1.0 - c * c).sqrt();
        v
    }
    /// Live frames of one person: all close to each other (they share axis 1), at cosine `c` to the profile.
    fn person(c: &[f32]) -> Vec<Embedding> {
        c.iter()
            .enumerate()
            .map(|(k, c)| {
                let s = (1.0 - c * c).sqrt();
                let mut v = [0f32; DIM];
                v[0] = *c;
                v[1] = s * 0.95;
                v[2 + k] = s * (1.0f32 - 0.95 * 0.95).sqrt();
                v
            })
            .collect()
    }

    #[test]
    fn the_same_person_matches_a_stranger_does_not() {
        let p = axis(0);
        assert_eq!(
            decide(&p, &person(&[0.62, 0.58, 0.65, 0.60, 0.57])).unwrap(),
            Outcome::Match
        );
        assert_eq!(
            decide(&p, &person(&[0.10, 0.05, 0.12, 0.08])).unwrap(),
            Outcome::NoMatch
        );
        // Right at the thresholds.
        assert_eq!(
            decide(&p, &person(&[0.40, 0.40, 0.40])).unwrap(),
            Outcome::Match
        );
        assert_eq!(
            decide(&p, &person(&[0.39, 0.39, 0.39])).unwrap(),
            Outcome::NoMatch
        );
    }

    #[test]
    fn one_poor_frame_is_forgiven_two_are_not() {
        let p = axis(0);
        assert_eq!(
            decide(&p, &person(&[0.6, 0.6, 0.6, 0.2])).unwrap(),
            Outcome::Match
        );
        assert_eq!(
            decide(&p, &person(&[0.6, 0.6, 0.2, 0.2, 0.6])).unwrap(),
            Outcome::NoMatch
        );
    }

    #[test]
    fn a_face_swapped_during_the_check_is_caught() {
        let p = axis(0);
        // Two frames match the profile, the others are someone else entirely.
        let mut live = person(&[0.7, 0.7]);
        live.push(at(0.0, 40));
        live.push(at(0.0, 41));
        assert_eq!(decide(&p, &live).unwrap(), Outcome::Inconsistent);
    }

    #[test]
    fn too_few_frames_or_broken_vectors_are_errors() {
        let p = axis(0);
        assert!(decide(&p, &person(&[0.7, 0.7])).is_err());
        assert!(decide(&p, &person(&[0.7; 10])).is_err());
        assert!(normalized(&[0.0; DIM]).is_err());
        assert!(normalized(&[f32::NAN; DIM]).is_err());
        assert!(normalized(&[1.0; 12]).is_err());
    }

    #[test]
    fn flat_crops_have_no_detail_and_faces_do() {
        assert!(detail(&[128.0; INPUT]) < MIN_DETAIL, "a colour block");
        let noisy: Vec<f32> = (0..INPUT).map(|i| ((i * 7919) % 251) as f32).collect();
        assert!(detail(&noisy) > MIN_DETAIL);
    }

    #[test]
    fn only_the_pinned_model_loads() {
        assert_eq!(
            Matcher::load(b"not a model").err().unwrap().to_string(),
            "face_model_mismatch"
        );
    }

    /// With the model file present (fetched by `frontend/scripts/fetch-face-models.mjs` or named
    /// in `SOCIALHUB_FACE_MODEL`): stable, normalized embeddings of generated (non-face) pictures.
    #[test]
    fn real_model_embeddings_are_stable() {
        let path = std::env::var("SOCIALHUB_FACE_MODEL").unwrap_or_else(|_| {
            format!(
                "{}/../../frontend/public/models/face/{MODEL_FILE}",
                env!("CARGO_MANIFEST_DIR")
            )
        });
        let Ok(bytes) = std::fs::read(&path) else {
            eprintln!("skipped: no face model at {path}");
            return;
        };
        let m = Matcher::load(&bytes).unwrap();
        let picture = |shift: f32| -> Vec<f32> {
            (0..INPUT)
                .map(|i| {
                    let (c, y, x) = (i / (SIZE * SIZE), (i / SIZE) % SIZE, i % SIZE);
                    (((x * 3 + y * 5 + c * 40) % 200) as f32 + shift).clamp(0.0, 255.0)
                })
                .collect()
        };
        let a = m.embed(&picture(0.0)).unwrap();
        let again = m.embed(&picture(0.0)).unwrap();
        let brighter = m.embed(&picture(12.0)).unwrap();
        let norm: f32 = a.iter().map(|x| x * x).sum::<f32>().sqrt();
        assert!((norm - 1.0).abs() < 1e-4);
        assert!(cosine(&a, &again) > 0.9999);
        assert!(
            cosine(&a, &brighter) > 0.9,
            "small light changes keep the embedding"
        );
        let other: Vec<f32> = (0..INPUT).map(|i| ((i * 7919) % 251) as f32).collect();
        assert!(cosine(&a, &m.embed(&other).unwrap()) < cosine(&a, &brighter));
        assert!(m.embed(&[0.0; 10]).is_err());
        // A flat crop is refused before it can match anything.
        assert_eq!(
            m.embed(&[180.0; INPUT]).unwrap_err().to_string(),
            "face_unclear"
        );
    }
}

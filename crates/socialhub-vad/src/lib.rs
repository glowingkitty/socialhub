//! Voice pauses (docs/specs/chat-files.md "Pauses"): which stretches of a voice message nobody
//! speaks in, measured with Silero VAD (MIT, 16 kHz model, run by tract), so the sender's device
//! can shorten long ones before the message is sent. Background noise, hum, traffic or music
//! without a voice count as a pause; only speech keeps audio.
//!
//! The same code runs in the browser (WASM in a worker, `frontend/src/lib/voice-pauses*.ts`) and
//! on iPhone, iPad and Mac (linked into `socialhub-apple-core`, `shc_voice_pause_cuts`). The model
//! file is fetched at build time, SHA-256 pinned ([`MODEL_SHA256`]), never committed.
//!
//! Audio never leaves the device: this only reads samples and returns times.

use anyhow::{anyhow, ensure, Result};
use tract_onnx::prelude::*;

/// The analysis rate: callers resample to 16 kHz mono first.
pub const SAMPLE_RATE: usize = 16_000;
/// Samples per model step (32 ms), plus the 64 samples of context the model sees before them.
const CHUNK: usize = 512;
const CONTEXT: usize = 64;
/// One probability per step covers this many seconds.
pub const STEP_SECONDS: f64 = CHUNK as f64 / SAMPLE_RATE as f64;

/// `silero_vad_16k_op15.onnx` of snakers4/silero-vad at commit 446da2ad (v6), 1,250,932 bytes.
pub const MODEL_FILE: &str = "silero_vad_16k_op15.onnx";
pub const MODEL_SHA256: &str = "59892301a48e373121ff29ef512598b4e5ff7ebba1a461e05d490fb3c21b354b";
pub const MODEL_BYTES: usize = 1_250_932;

/// Silero's own defaults: speech starts at 0.5 and ends only when it stays below 0.35.
pub const SPEECH_THRESHOLD: f32 = 0.5;
pub const SILENCE_THRESHOLD: f32 = 0.35;
/// A voice shorter than this (a click, a door, one noisy step) is not speech.
pub const MIN_SPEECH_SECONDS: f64 = 0.25;
/// Kept around every stretch of speech, so the first and last sounds of a word are never cut.
pub const SPEECH_PAD_SECONDS: f64 = 0.3;
/// Only a pause longer than this is shortened (Marco, 13 Dec 2026)…
pub const MINIMUM_PAUSE: f64 = 1.5;
/// …and it keeps this much, so speech keeps a natural rhythm.
pub const RETAINED_PAUSE: f64 = 0.5;

/// The model compiled in with the `embed-model` feature (Apple), when the build had it.
pub fn embedded_model() -> Option<&'static [u8]> {
    static BYTES: &[u8] = include_bytes!(concat!(env!("OUT_DIR"), "/vad-model.onnx"));
    (!BYTES.is_empty()).then_some(BYTES)
}

/// The loaded model, ready to run. Cheap to keep; load once per worker or app run.
pub struct Detector {
    plan: std::sync::Arc<TypedRunnableModel>,
}

impl Detector {
    pub fn new(model: &[u8]) -> Result<Self> {
        ensure!(
            model.len() == MODEL_BYTES,
            "voice activity model has {} bytes, expected {MODEL_BYTES}",
            model.len()
        );
        let plan = tract_onnx::onnx()
            .model_for_read(&mut std::io::Cursor::new(model))?
            .with_input_fact(0, f32::fact([1, CHUNK + CONTEXT]).into())?
            .with_input_fact(1, f32::fact([2, 1, 128]).into())?
            .with_input_fact(2, i64::fact([0usize; 0]).into())?
            .into_optimized()?
            .into_runnable()?;
        Ok(Self { plan })
    }

    /// One speech probability per 32 ms of 16 kHz mono `samples` (the last step zero-padded).
    pub fn probabilities(&self, samples: &[f32]) -> Result<Vec<f32>> {
        let mut state = tensor3(&vec![[[0f32; 128]; 1]; 2]);
        let rate = tensor0(SAMPLE_RATE as i64);
        let mut window = vec![0f32; CHUNK + CONTEXT];
        let mut out = Vec::with_capacity(samples.len().div_ceil(CHUNK));
        for chunk in samples.chunks(CHUNK) {
            window.copy_within(CHUNK.., 0);
            window[CONTEXT..CONTEXT + chunk.len()].copy_from_slice(chunk);
            window[CONTEXT + chunk.len()..].fill(0.0);
            let input = Tensor::from_shape(&[1, CHUNK + CONTEXT], &window)?;
            let result = self.plan.run(tvec!(
                input.into(),
                state.clone().into(),
                rate.clone().into()
            ))?;
            let probability = result[0]
                .to_plain_array_view::<f32>()?
                .iter()
                .next()
                .copied();
            out.push(probability.ok_or_else(|| anyhow!("empty model output"))?);
            state = result[1].clone().into_tensor();
        }
        Ok(out)
    }
}

/// A stretch of the recording in seconds, `[start, end)`.
pub type Span = (f64, f64);

/// Stretches with a voice in them (padded), from per-step probabilities, merged where they touch.
pub fn speech_spans(probabilities: &[f32], duration: f64) -> Vec<Span> {
    let mut raw: Vec<Span> = Vec::new();
    let mut start: Option<usize> = None;
    for (i, &p) in probabilities.iter().enumerate() {
        match start {
            None if p >= SPEECH_THRESHOLD => start = Some(i),
            Some(s) if p < SILENCE_THRESHOLD => {
                raw.push((s as f64 * STEP_SECONDS, i as f64 * STEP_SECONDS));
                start = None;
            }
            _ => {}
        }
    }
    if let Some(s) = start {
        raw.push((
            s as f64 * STEP_SECONDS,
            probabilities.len() as f64 * STEP_SECONDS,
        ));
    }
    let mut spans: Vec<Span> = Vec::new();
    for (s, e) in raw.into_iter().filter(|(s, e)| e - s >= MIN_SPEECH_SECONDS) {
        let (s, e) = (
            (s - SPEECH_PAD_SECONDS).max(0.0),
            (e + SPEECH_PAD_SECONDS).min(duration),
        );
        match spans.last_mut() {
            Some(last) if s <= last.1 => last.1 = last.1.max(e),
            _ => spans.push((s, e)),
        }
    }
    spans
}

/// What to leave out of the recording: the middle of every gap between speech longer than
/// [`MINIMUM_PAUSE`], so [`RETAINED_PAUSE`] remains (half on each side; at the start and end of
/// the recording all of it next to the speech). Nothing when no speech was found at all: a
/// recording of only noise is sent as it is.
pub fn pause_cuts(speech: &[Span], duration: f64) -> Vec<Span> {
    let Some(first) = speech.first() else {
        return Vec::new();
    };
    let last = speech.last().unwrap();
    let mut cuts = Vec::new();
    if first.0 > MINIMUM_PAUSE {
        cuts.push((0.0, first.0 - RETAINED_PAUSE));
    }
    for pair in speech.windows(2) {
        let (gap_start, gap_end) = (pair[0].1, pair[1].0);
        if gap_end - gap_start > MINIMUM_PAUSE {
            cuts.push((
                gap_start + RETAINED_PAUSE / 2.0,
                gap_end - RETAINED_PAUSE / 2.0,
            ));
        }
    }
    if duration - last.1 > MINIMUM_PAUSE {
        cuts.push((last.1 + RETAINED_PAUSE, duration));
    }
    cuts
}

/// Length after leaving out `cuts`.
pub fn shortened_duration(duration: f64, cuts: &[Span]) -> f64 {
    duration - cuts.iter().map(|(s, e)| e - s).sum::<f64>()
}

/// The whole analysis: `{"duration","shortened","speech":[[s,e]…],"cuts":[[s,e]…]}` (seconds on the
/// original recording). The FFI and WASM entry points return this.
pub fn analyse(detector: &Detector, samples16k: &[f32]) -> Result<serde_json::Value> {
    let duration = samples16k.len() as f64 / SAMPLE_RATE as f64;
    let speech = speech_spans(&detector.probabilities(samples16k)?, duration);
    let cuts = pause_cuts(&speech, duration);
    let round = |v: f64| (v * 1000.0).round() / 1000.0;
    let list = |spans: &[Span]| {
        spans
            .iter()
            .map(|(s, e)| serde_json::json!([round(*s), round(*e)]))
            .collect::<Vec<_>>()
    };
    Ok(serde_json::json!({
        "duration": round(duration),
        "shortened": round(shortened_duration(duration, &cuts)),
        "speech": list(&speech),
        "cuts": list(&cuts),
    }))
}

#[cfg(target_arch = "wasm32")]
mod web {
    use wasm_bindgen::prelude::*;

    /// The browser's handle (`voice-pauses.worker.ts`).
    #[wasm_bindgen]
    pub struct VoicePauses(super::Detector);

    #[wasm_bindgen]
    impl VoicePauses {
        #[wasm_bindgen(constructor)]
        pub fn new(model: &[u8]) -> Result<VoicePauses, JsError> {
            super::Detector::new(model)
                .map(VoicePauses)
                .map_err(|e| JsError::new(&e.to_string()))
        }
        /// 16 kHz mono samples → the JSON of [`super::analyse`].
        pub fn analyse(&self, samples: &[f32]) -> Result<String, JsError> {
            super::analyse(&self.0, samples)
                .map(|v| v.to_string())
                .map_err(|e| JsError::new(&e.to_string()))
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn short_pauses_stay_long_ones_keep_half_a_second() {
        let speech = [(0.2, 2.0), (2.8, 4.0), (10.0, 12.0)];
        let cuts = pause_cuts(&speech, 20.0);
        assert_eq!(cuts, vec![(4.25, 9.75), (12.5, 20.0)]);
        assert!((shortened_duration(20.0, &cuts) - 7.0).abs() < 1e-9);
    }

    #[test]
    fn leading_quiet_keeps_half_a_second() {
        assert_eq!(pause_cuts(&[(5.0, 6.0)], 6.0), vec![(0.0, 4.5)]);
    }

    #[test]
    fn no_speech_means_no_cuts() {
        assert!(pause_cuts(&[], 30.0).is_empty());
        assert!(speech_spans(&[0.1; 1000], 32.0).is_empty());
    }

    #[test]
    fn spans_are_padded_merged_and_blips_dropped() {
        // 0–1 s speech, 1.2 s quiet, 0.1 s blip, then 2.2–3 s speech (32 ms steps).
        let step = |t: f64| (t / STEP_SECONDS).round() as usize;
        let mut p = vec![0.05f32; step(5.0)];
        p[..step(1.0)].fill(0.9);
        p[step(1.6)..step(1.7)].fill(0.9);
        p[step(2.2)..step(3.0)].fill(0.9);
        let spans = speech_spans(&p, 5.0);
        assert_eq!(spans.len(), 2, "{spans:?}");
        assert!(
            spans[0].0 == 0.0 && (spans[0].1 - 1.3).abs() < 0.04,
            "{spans:?}"
        );
        assert!((spans[1].0 - 1.9).abs() < 0.04, "{spans:?}");
    }
}

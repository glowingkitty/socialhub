//! Pauses in noisy voice messages, with the real model and real (synthetic, pinned) speech.
//!
//! Needs `SOCIALHUB_VAD_MODEL` (the pinned model, `frontend/scripts/fetch-vad-model.mjs`) and
//! `SOCIALHUB_PROOF_SPEECH` / `SOCIALHUB_PROOF_SPEECH_2` (16 kHz mono WAV clips, fetched by
//! `scripts/e2b/suite.sh`, never committed). `scripts/e2b.sh rust-test` sets all three; without
//! them (a bare `cargo test` on a laptop) these tests say so and pass.

use socialhub_vad::{analyse, Detector, SAMPLE_RATE};

const RATE: f64 = SAMPLE_RATE as f64;

fn inputs() -> Option<(Detector, Vec<f32>, Vec<f32>)> {
    let get = |name: &str| std::env::var(name).ok().and_then(|p| std::fs::read(p).ok());
    match (
        get("SOCIALHUB_VAD_MODEL"),
        get("SOCIALHUB_PROOF_SPEECH"),
        get("SOCIALHUB_PROOF_SPEECH_2"),
    ) {
        (Some(model), Some(a), Some(b)) => Some((
            Detector::new(&model).expect("model loads"),
            wav(&a),
            wav(&b),
        )),
        _ if std::env::var("SOCIALHUB_VAD_REQUIRED").is_ok() => {
            panic!("model or speech clips missing")
        }
        _ => {
            eprintln!("skipped: SOCIALHUB_VAD_MODEL / SOCIALHUB_PROOF_SPEECH(_2) not set");
            None
        }
    }
}

/// 16-bit PCM mono 16 kHz WAV → samples.
fn wav(bytes: &[u8]) -> Vec<f32> {
    let mut at = 12;
    while at + 8 <= bytes.len() {
        let size = u32::from_le_bytes(bytes[at + 4..at + 8].try_into().unwrap()) as usize;
        if &bytes[at..at + 4] == b"fmt " {
            let channels = u16::from_le_bytes([bytes[at + 10], bytes[at + 11]]);
            let rate = u32::from_le_bytes(bytes[at + 12..at + 16].try_into().unwrap());
            assert_eq!(
                (channels, rate),
                (1, SAMPLE_RATE as u32),
                "clip must be 16 kHz mono"
            );
        }
        if &bytes[at..at + 4] == b"data" {
            return bytes[at + 8..(at + 8 + size).min(bytes.len())]
                .chunks_exact(2)
                .map(|s| i16::from_le_bytes([s[0], s[1]]) as f32 / 32768.0)
                .collect();
        }
        at += 8 + size + (size & 1);
    }
    panic!("no data chunk")
}

/// Background noise a phone picks up: pink-ish noise, mains hum and a fan's whine.
struct Noise {
    seed: u64,
    pink: [f32; 3],
    t: usize,
    level: f32,
}

impl Noise {
    fn new(level: f32) -> Self {
        Self {
            seed: 0x5eed_cafe,
            pink: [0.0; 3],
            t: 0,
            level,
        }
    }
    fn next(&mut self) -> f32 {
        self.seed ^= self.seed << 13;
        self.seed ^= self.seed >> 7;
        self.seed ^= self.seed << 17;
        let white = (self.seed >> 40) as f32 / (1u64 << 24) as f32 * 2.0 - 1.0;
        self.pink[0] = 0.997 * self.pink[0] + 0.029 * white;
        self.pink[1] = 0.985 * self.pink[1] + 0.032 * white;
        self.pink[2] = 0.950 * self.pink[2] + 0.048 * white;
        let t = self.t as f32 / RATE as f32;
        self.t += 1;
        let hum = 0.25 * (std::f32::consts::TAU * 50.0 * t).sin()
            + 0.1 * (std::f32::consts::TAU * 150.0 * t).sin();
        let fan = 0.05 * (std::f32::consts::TAU * 1_210.0 * t).sin();
        self.level * (4.0 * (self.pink[0] + self.pink[1] + self.pink[2]) + 0.3 * white + hum + fan)
    }
}

fn rms(s: &[f32]) -> f32 {
    (s.iter().map(|v| v * v).sum::<f32>() / s.len() as f32).sqrt()
}

/// Lays out `parts` (a clip, or `None` for that many seconds without a voice) over continuous noise.
/// Returns the samples and where each clip sits.
fn compose(parts: &[(Option<&[f32]>, f64)], noise_level: f32) -> (Vec<f32>, Vec<(f64, f64)>) {
    let mut out = Vec::new();
    let mut clips = Vec::new();
    for (clip, seconds) in parts {
        match clip {
            Some(c) => {
                clips.push((out.len() as f64 / RATE, (out.len() + c.len()) as f64 / RATE));
                out.extend_from_slice(c);
            }
            None => out.extend(std::iter::repeat_n(0.0, (seconds * RATE) as usize)),
        }
    }
    let mut noise = Noise::new(noise_level);
    for s in &mut out {
        *s += noise.next();
    }
    (out, clips)
}

fn spans(v: &serde_json::Value, key: &str) -> Vec<(f64, f64)> {
    v[key]
        .as_array()
        .unwrap()
        .iter()
        .map(|p| (p[0].as_f64().unwrap(), p[1].as_f64().unwrap()))
        .collect()
}

#[test]
fn long_noisy_gaps_are_shortened_short_ones_and_speech_stay() {
    let Some((detector, a, b)) = inputs() else {
        return;
    };
    for level in [0.01, 0.03] {
        // 0.8 s lead-in, speech, 4 s of noise, speech, 0.9 s, speech, 6 s of noise, speech, 2.5 s tail.
        let (audio, clips) = compose(
            &[
                (None, 0.8),
                (Some(&a), 0.0),
                (None, 4.0),
                (Some(&b), 0.0),
                (None, 0.9),
                (Some(&a), 0.0),
                (None, 6.0),
                (Some(&b), 0.0),
                (None, 2.5),
            ],
            level,
        );
        let noise_only = &audio[..(0.8 * RATE) as usize];
        eprintln!(
            "noise level {level}: noise RMS {:.4}, speech+noise RMS {:.4}",
            rms(noise_only),
            rms(&audio)
        );
        // The noise is far above digital silence: a level detector would see no pause at all.
        assert!(rms(noise_only) > 0.01, "noise too quiet to test anything");

        let result = analyse(&detector, &audio).unwrap();
        eprintln!("{result}");
        let cuts = spans(&result, "cuts");
        assert_eq!(
            cuts.len(),
            3,
            "the 4 s gap, the 6 s gap and the tail: {cuts:?}"
        );
        for &(s, e) in &cuts {
            for &(cs, ce) in &clips {
                assert!(
                    e <= cs || s >= ce,
                    "cut {s:.2}–{e:.2} clips speech at {cs:.2}–{ce:.2}"
                );
            }
        }
        // The 0.9 s gap between the second and third clip stays whole.
        let short_gap = (clips[1].1, clips[2].0);
        assert!(
            cuts.iter()
                .all(|&(s, e)| e <= short_gap.0 || s >= short_gap.1),
            "short pause was cut: {cuts:?}"
        );
        // Each long gap keeps about half a second.
        for (gap, cut) in [
            ((clips[0].1, clips[1].0), cuts[0]),
            ((clips[2].1, clips[3].0), cuts[1]),
        ] {
            let kept = (gap.1 - gap.0) - (cut.1 - cut.0);
            assert!((0.4..=1.4).contains(&kept), "gap {gap:?} keeps {kept:.2} s");
        }
        let total = result["duration"].as_f64().unwrap();
        let short = result["shortened"].as_f64().unwrap();
        assert!(
            total - short > 9.0,
            "shortened only from {total:.1} to {short:.1} s"
        );
    }
}

#[test]
fn only_noise_is_left_alone() {
    let Some((detector, _, _)) = inputs() else {
        return;
    };
    let (audio, _) = compose(&[(None, 12.0)], 0.03);
    let result = analyse(&detector, &audio).unwrap();
    assert!(spans(&result, "cuts").is_empty(), "{result}");
}

#[test]
fn speech_without_long_pauses_is_unchanged() {
    let Some((detector, a, b)) = inputs() else {
        return;
    };
    let (audio, _) = compose(
        &[
            (None, 0.4),
            (Some(&a), 0.0),
            (None, 0.7),
            (Some(&b), 0.0),
            (None, 0.5),
        ],
        0.02,
    );
    let result = analyse(&detector, &audio).unwrap();
    assert!(spans(&result, "cuts").is_empty(), "{result}");
}

//! Rough voice message transcripts in the browser (docs/specs/voice-transcription.md "Web").
//!
//! The web has no on-device model of the app's quality, so a reader can ask for a rough
//! transcript made by Whistle (16.9 MB, 7 languages) right in the browser: the audio and the
//! text never leave the device, and the result is saved like the app's (end-to-end encrypted,
//! marked `rough`) until a native app replaces it with its own. Measured against the app's model
//! on FLEURS (docs/reports/speech-to-text-models.md "Whistle"): about twice the word errors.

/// The model this build was tested against (whistle-rust `model_file`).
pub use whistle::model_file::{MODEL_BYTES, MODEL_SHA256};

/// Languages Whistle knows; anything else is left to automatic detection.
pub const LANGUAGES: [&str; 7] = ["en", "de", "fr", "es", "it", "nl", "pl"];

/// The language to force: the reader's own language when Whistle knows it (detection on short
/// clips picks the wrong language now and then), else none (detect).
pub fn language_hint(tag: Option<&str>) -> Option<String> {
    let base = tag?.split(['-', '_']).next()?.to_ascii_lowercase();
    LANGUAGES.contains(&base.as_str()).then_some(base)
}

/// Whitespace collapsed, at most `max` characters (the core's transcript limit).
pub fn tidy(text: &str, max: usize) -> String {
    text.split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
        .chars()
        .take(max)
        .collect()
}

/// The server's independent check of public post audio (docs/specs/posting.md "Audio clips";
/// socialhub-server audio_moderation.rs): the same small model as the web, natively, greedy
/// decoding on the threads the caller allows. The text is only read by the moderation check.
#[cfg(not(target_arch = "wasm32"))]
pub mod native {
    use whistle::{Options, Whistle};

    pub struct Transcriber(Whistle);

    impl Transcriber {
        /// From the model archive's bytes (the caller checks length and SHA-256).
        pub fn new(model: &[u8]) -> Result<Self, String> {
            Whistle::from_cact(model)
                .map(Self)
                .map_err(|e| e.to_string())
        }

        /// 16 kHz mono samples → tidy text. One beam keeps the CPU cost low.
        pub fn transcribe(&self, samples: &[f32]) -> Result<String, String> {
            let options = Options {
                beams: 1,
                ..Default::default()
            };
            let t = self
                .0
                .transcribe(samples, &options)
                .map_err(|e| e.to_string())?;
            Ok(super::tidy(&t.text, 60_000))
        }
    }

    /// Process-wide kernel threads (whistle's default is up to four).
    pub fn set_threads(n: usize) {
        whistle::set_threads(n);
    }
}

#[cfg(target_arch = "wasm32")]
mod web {
    use wasm_bindgen::prelude::*;
    use whistle::{Options, Whistle};

    #[wasm_bindgen]
    pub struct Transcriber(Whistle);

    #[wasm_bindgen]
    impl Transcriber {
        /// From the model archive's bytes (checked by length and SHA-256 by the caller).
        #[wasm_bindgen(constructor)]
        pub fn new(model: &[u8]) -> Result<Transcriber, JsError> {
            Ok(Transcriber(
                Whistle::from_cact(model).map_err(|e| JsError::new(&e.to_string()))?,
            ))
        }

        /// 16 kHz mono samples → `{"text","language","words"}` JSON. `language`: a BCP 47 hint.
        pub fn transcribe(
            &self,
            samples: &[f32],
            language: Option<String>,
        ) -> Result<String, JsError> {
            let options = Options {
                language: super::language_hint(language.as_deref()),
                word_timestamps: true,
                ..Default::default()
            };
            let t = self
                .0
                .transcribe(samples, &options)
                .map_err(|e| JsError::new(&e.to_string()))?;
            let text = super::tidy(&t.text, 60_000);
            let language = t.language.unwrap_or_default();
            let words = t
                .words
                .iter()
                .map(|word| {
                    format!(
                        r#"{{"word":{},"start":{},"end":{}}}"#,
                        json_string(&word.word),
                        word.start,
                        word.end
                    )
                })
                .collect::<Vec<_>>()
                .join(",");
            Ok(format!(
                r#"{{"text":{},"language":{},"words":[{}]}}"#,
                json_string(&text),
                json_string(&language),
                words,
            ))
        }
    }

    fn json_string(s: &str) -> String {
        let mut out = String::from("\"");
        for c in s.chars() {
            match c {
                '"' => out.push_str("\\\""),
                '\\' => out.push_str("\\\\"),
                c if (c as u32) < 0x20 => out.push_str(&format!("\\u{:04x}", c as u32)),
                c => out.push(c),
            }
        }
        out.push('"');
        out
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn hint_uses_known_languages_only() {
        assert_eq!(language_hint(Some("de-DE")).as_deref(), Some("de"));
        assert_eq!(language_hint(Some("EN")).as_deref(), Some("en"));
        assert_eq!(language_hint(Some("ja")), None);
        assert_eq!(language_hint(None), None);
    }

    #[test]
    fn tidy_collapses_and_limits() {
        assert_eq!(tidy("  Hallo \n  Welt ", 100), "Hallo Welt");
        assert_eq!(tidy("abcdef", 3), "abc");
    }

    #[test]
    fn pinned_model() {
        assert_eq!(MODEL_BYTES, 16_919_407);
        assert_eq!(MODEL_SHA256.len(), 64);
    }
}

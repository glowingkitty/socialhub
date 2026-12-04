//! Link card data lives inside the encrypted chat body. A preview never controls its URL.
use base64::{engine::general_purpose::STANDARD, Engine};
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::io::Cursor;
use url::Url;

#[cfg(feature = "native")]
pub mod native;

pub const MAX_THUMBNAIL: usize = 8 * 1024;
pub const MAX_TITLE: usize = 160;

#[derive(Debug, Serialize, Deserialize)]
pub struct LinkPreview {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub title: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub thumbnail: Option<String>,
}

pub fn standalone_address(text: &str) -> Option<Url> {
    let text = text.trim();
    if text.len() > 2048 || text.chars().any(|c| c.is_whitespace() || c.is_control()) {
        return None;
    }
    let lower = text.to_ascii_lowercase();
    let url = if lower.starts_with("www.") {
        Url::parse(&format!("https://{text}")).ok()?
    } else if lower.starts_with("https://") || lower.starts_with("http://") {
        Url::parse(text).ok()?
    } else {
        return None;
    };
    (url.host().is_some() && url.username().is_empty() && url.password().is_none()).then_some(url)
}

pub fn clean_title(title: &str) -> Option<String> {
    let title: String = title
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
        .chars()
        .filter(|c| !c.is_control())
        .take(MAX_TITLE)
        .collect();
    (!title.is_empty()).then_some(title)
}

pub fn attached_to(text: &str, value: &Value) -> Option<LinkPreview> {
    if standalone_address(text)?.scheme() != "https" {
        return None;
    }
    let title = value["title"].as_str().and_then(clean_title);
    let thumbnail = value["thumbnail"]
        .as_str()
        .filter(|encoded| encoded.len() <= MAX_THUMBNAIL.div_ceil(3) * 4)
        .filter(|encoded| {
            STANDARD.decode(encoded).is_ok_and(|bytes| {
                bytes.len() <= MAX_THUMBNAIL
                    && image::ImageReader::with_format(Cursor::new(bytes), image::ImageFormat::Jpeg)
                        .into_dimensions()
                        .is_ok_and(|(width, height)| {
                            (1..=160).contains(&width) && (1..=160).contains(&height)
                        })
            })
        })
        .map(str::to_owned);
    (title.is_some() || thumbnail.is_some()).then_some(LinkPreview { title, thumbnail })
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn attaches_preview_only_to_a_standalone_https_address() {
        let value = json!({"title":"  Repair\n  checklist  ", "thumbnail":"invalid"});
        let preview = attached_to("www.example.com/checklist", &value).unwrap();
        assert_eq!(preview.title.as_deref(), Some("Repair checklist"));
        assert!(preview.thumbnail.is_none());
        assert!(attached_to("See https://example.com/checklist", &value).is_none());
        assert!(attached_to("http://example.com/checklist", &value).is_none());
        assert!(attached_to("https://user@example.com", &value).is_none());
    }

    #[test]
    fn only_a_small_jpeg_is_attached_as_a_thumbnail() {
        let url = "https://example.com/checklist";
        for (height, accepted) in [(160, true), (161, false)] {
            let mut jpeg = Vec::new();
            image::codecs::jpeg::JpegEncoder::new(&mut jpeg)
                .encode_image(&image::RgbImage::new(32, height))
                .unwrap();
            assert_eq!(
                attached_to(url, &json!({"thumbnail": STANDARD.encode(jpeg)})).is_some(),
                accepted
            );
        }
    }
}

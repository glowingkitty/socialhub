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
pub const MAX_DESCRIPTION: usize = 240;

#[derive(Debug, Serialize, Deserialize)]
pub struct LinkPreview {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub title: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub thumbnail: Option<String>,
    /// The page's summary (og:description), shown under the title. The domain comes from the
    /// message's own link, never from the card.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub description: Option<String>,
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
    clean_text(title, MAX_TITLE)
}

pub fn clean_description(text: &str) -> Option<String> {
    clean_text(text, MAX_DESCRIPTION)
}

fn clean_text(text: &str, max: usize) -> Option<String> {
    let text: String = text
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
        .chars()
        .filter(|c| !c.is_control())
        .take(max)
        .collect();
    (!text.is_empty()).then_some(text)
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
    let description = value["description"].as_str().and_then(clean_description);
    (title.is_some() || thumbnail.is_some()).then_some(LinkPreview {
        title,
        thumbnail,
        description,
    })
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
    fn a_description_is_cleaned_and_needs_a_title_or_thumbnail() {
        let long = "word ".repeat(100);
        let preview = attached_to(
            "https://example.com/a",
            &json!({"title":"T","description":format!(" Line\none {long}")}),
        )
        .unwrap();
        let description = preview.description.unwrap();
        assert!(description.starts_with("Line one word"));
        assert_eq!(description.chars().count(), MAX_DESCRIPTION);
        assert!(
            attached_to("https://example.com/a", &json!({"description":"Only this"})).is_none()
        );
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

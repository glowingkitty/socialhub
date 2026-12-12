//! Positive-only provenance from an original asset. Originals never leave this reader.
use std::io::{Read, Seek, SeekFrom};

use c2pa::{Context, Reader, ValidationState};

const IPTC: &str = "http://iptc.org/std/Iptc4xmpExt/2008-02-29/";
const RDF: &str = "http://www.w3.org/1999/02/22-rdf-syntax-ns#";

fn ai_source(value: &str) -> bool {
    let path = value
        .trim()
        .strip_prefix("https://")
        .or_else(|| value.trim().strip_prefix("http://"));
    matches!(
        path.and_then(|uri| uri.strip_prefix("cv.iptc.org/newscodes/digitalsourcetype/")),
        Some("trainedAlgorithmicMedia" | "compositeWithTrainedAlgorithmicMedia")
    )
}

fn iptc_ai(packet: &str) -> bool {
    let Ok(xml) = roxmltree::Document::parse(packet) else {
        return false;
    };
    xml.descendants().any(|node| {
        node.attribute((IPTC, "DigitalSourceType"))
            .is_some_and(ai_source)
            || (node.has_tag_name((IPTC, "DigitalSourceType"))
                && node
                    .attribute((RDF, "resource"))
                    .or_else(|| node.text())
                    .is_some_and(ai_source))
    })
}

#[cfg(not(target_arch = "wasm32"))]
pub trait Original: Read + Seek + Send {}
#[cfg(not(target_arch = "wasm32"))]
impl<T: Read + Seek + Send> Original for T {}
#[cfg(target_arch = "wasm32")]
pub trait Original: Read + Seek {}
#[cfg(target_arch = "wasm32")]
impl<T: Read + Seek> Original for T {}

/// The C2PA conformance list is bundled so checking a file never makes a network request.
/// Validate the active manifest and use its own action declarations. Ingredient claims alone
/// can describe a source that is no longer present in the exported asset.
const TRUST_ANCHORS: &str = include_str!("c2pa-trust-list.pem");

fn c2pa_ai(stream: &mut impl Original, format: &str, trust_anchors: &str) -> Option<bool> {
    let settings = serde_json::json!({
        "trust": {"trust_anchors": trust_anchors},
        "verify": {"verify_trust": true, "remote_manifest_fetch": false, "ocsp_fetch": false}
    });
    let context = Context::new().with_settings(settings.to_string()).ok()?;
    let reader = Reader::from_context(context)
        .with_stream(format, stream)
        .ok()?;
    if reader.validation_state() != ValidationState::Trusted {
        return Some(false);
    }
    let manifest = reader.active_manifest()?;
    Some(
        manifest
            .assertions()
            .iter()
            .filter(|a| matches!(a.label(), "c2pa.actions" | "c2pa.actions.v2"))
            .filter_map(|a| a.value().ok())
            .filter_map(|value| value["actions"].as_array())
            .flatten()
            .any(|action| {
                action["digitalSourceType"].as_str().is_some_and(ai_source)
                    || action["action"] == "c2pa.compositeWithTrainedAlgorithmicMedia"
            }),
    )
}

// Read XMP UUID boxes without pulling the video payload into memory. Some writers place
// XMP in the movie's user-data box. A bounded packet is enough to read a source type.
fn bmff_ai(stream: &mut impl Original, end: u64, depth: u8) -> Option<bool> {
    while stream.stream_position().ok()? < end {
        let start = stream.stream_position().ok()?;
        let mut header = [0; 8];
        stream.read_exact(&mut header).ok()?;
        let size = u32::from_be_bytes(header[..4].try_into().ok()?) as u64;
        let size = match size {
            0 => end - start,
            1 => {
                let mut extended = [0; 8];
                stream.read_exact(&mut extended).ok()?;
                u64::from_be_bytes(extended)
            }
            n => n,
        };
        let next = start.checked_add(size)?;
        let body = stream.stream_position().ok()?;
        if next < body || next > end {
            return None;
        }
        match &header[4..] {
            b"uuid" if (16..=1024 * 1024).contains(&(next - body)) => {
                let mut uuid = [0; 16];
                stream.read_exact(&mut uuid).ok()?;
                if uuid == crate::MP4_XMP {
                    let mut packet = vec![0; (next - body - 16) as usize];
                    stream.read_exact(&mut packet).ok()?;
                    if std::str::from_utf8(&packet).ok().is_some_and(iptc_ai) {
                        return Some(true);
                    }
                }
            }
            b"moov" | b"udta" if depth < 2 => {
                if bmff_ai(stream, next, depth + 1) == Some(true) {
                    return Some(true);
                }
            }
            _ => {}
        }
        stream.seek(SeekFrom::Start(next)).ok()?;
    }
    Some(false)
}

/// The only transported values. IPTC is a self-declaration even when the asset has a manifest.
pub fn declared_ai(mut stream: impl Original, format: &str) -> Option<&'static str> {
    if c2pa_ai(&mut stream, format, TRUST_ANCHORS) == Some(true) {
        return Some("c2pa");
    }
    let size = stream.seek(SeekFrom::End(0)).ok()?;
    stream.rewind().ok()?;
    let mut prefix = [0; 12];
    stream.read_exact(&mut prefix).ok()?;
    stream.rewind().ok()?;
    let found = if &prefix[4..8] == b"ftyp" {
        bmff_ai(&mut stream, size, 0) == Some(true)
    } else if size <= 40 * 1024 * 1024 && crate::kind(&prefix).is_some() {
        let mut bytes = Vec::with_capacity(size as usize);
        stream.read_to_end(&mut bytes).ok()?;
        crate::xmp_packets(&bytes)
            .iter()
            .any(|packet| iptc_ai(packet))
    } else {
        false
    };
    found.then_some("iptc")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn embedded_ai_claim_requires_a_trusted_signature_and_intact_asset() {
        use base64::{engine::general_purpose::STANDARD, Engine};
        use c2pa::{
            assertions::{Action, Actions},
            Builder, DigitalSourceType, EphemeralSigner, Signer,
        };
        use std::io::Cursor;

        let mut original = Cursor::new(Vec::new());
        image::RgbImage::from_pixel(16, 16, image::Rgb([48, 80, 120]))
            .write_to(&mut original, image::ImageFormat::Png)
            .unwrap();
        let signer = EphemeralSigner::new("socialhub-test.local").unwrap();
        let ca = signer.certs().unwrap().pop().unwrap();
        let encoded = STANDARD.encode(ca);
        let body = encoded
            .as_bytes()
            .chunks(64)
            .map(|line| std::str::from_utf8(line).unwrap())
            .collect::<Vec<_>>()
            .join("\n");
        let anchors = format!("-----BEGIN CERTIFICATE-----\n{body}\n-----END CERTIFICATE-----\n");
        let mut builder = Builder::from_context(Context::new()).with_definition(
            r#"{"title":"Generated fixture","claim_generator_info":[{"name":"SocialHub test"}]}"#
        ).unwrap();
        let actions = Actions::new().add_action(
            Action::new("c2pa.created").set_source_type(DigitalSourceType::TrainedAlgorithmicMedia),
        );
        builder.add_assertion("c2pa.actions", &actions).unwrap();
        let mut signed = Cursor::new(Vec::new());
        builder
            .sign(&signer, "image/png", &mut original, &mut signed)
            .unwrap();

        assert_eq!(c2pa_ai(&mut signed, "image/png", &anchors), Some(true));
        assert_eq!(
            declared_ai(Cursor::new(signed.get_ref()), "image/png"),
            None
        );
        let mut changed = signed.into_inner();
        let mark = changed
            .windows(4)
            .position(|bytes| bytes == b"IDAT")
            .unwrap();
        changed[mark + 6] ^= 1;
        assert_ne!(
            c2pa_ai(&mut Cursor::new(changed), "image/png", &anchors),
            Some(true)
        );
    }

    #[test]
    fn only_iptc_namespace_and_generative_codes_are_declarations() {
        let packet = |namespace: &str, value: &str| {
            format!(
                r#"<rdf:Description xmlns:rdf="{RDF}" xmlns:p="{namespace}">
                <p:DigitalSourceType rdf:resource="https://cv.iptc.org/newscodes/digitalsourcetype/{value}"/>
            </rdf:Description>"#
            )
        };
        assert!(iptc_ai(&crate::ai_xmp()));
        assert!(iptc_ai(&packet(
            IPTC,
            "compositeWithTrainedAlgorithmicMedia"
        )));
        assert!(!iptc_ai(&packet(IPTC, "algorithmicallyEnhanced")));
        assert!(!iptc_ai(&packet(
            "https://example.com",
            "trainedAlgorithmicMedia"
        )));
    }
}

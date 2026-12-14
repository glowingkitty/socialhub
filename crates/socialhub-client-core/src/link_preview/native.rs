//! An explicit, local preview request from a native sender. This client has no account
//! credentials and is independent of the authenticated SocialHub transport.
use super::{clean_description, clean_title, standalone_address, LinkPreview, MAX_THUMBNAIL};
use anyhow::{ensure, Context, Result};
use base64::{engine::general_purpose::STANDARD, Engine};
use image::{codecs::jpeg::JpegEncoder, ImageFormat, ImageReader, Limits};
use reqwest::{blocking::Client, header::CONTENT_TYPE, redirect::Policy};
use scraper::{Html, Selector};
use std::{
    io::{Cursor, Read},
    net::{IpAddr, ToSocketAddrs},
    time::Duration,
};
use url::{Host, Url};

fn public_address(ip: IpAddr) -> bool {
    match ip {
        IpAddr::V4(ip) => {
            let [a, b, c, _] = ip.octets();
            !matches!(
                (a, b, c),
                (0 | 10 | 127 | 224..=255, _, _)
                    | (100, 64..=127, _)
                    | (169, 254, _)
                    | (172, 16..=31, _)
                    | (192, 0, 0 | 2)
                    | (192, 88, 99)
                    | (192, 168, _)
                    | (198, 18 | 19, _)
                    | (198, 51, 100)
                    | (203, 0, 113)
            )
        }
        IpAddr::V6(ip) => {
            let [a, b, ..] = ip.segments();
            // Global unicast, excluding transition and documentation ranges.
            a & 0xe000 == 0x2000
                && a != 0x2002
                && !(a == 0x2001 && (b < 0x0200 || b == 0x0db8))
                && a != 0x3fff
        }
    }
}

fn fetch(url: &Url, types: &[&str], max: usize, timeout: Duration) -> Result<Vec<u8>> {
    let Some(Host::Domain(host)) = url.host() else {
        anyhow::bail!("preview_unavailable");
    };
    ensure!(
        url.scheme() == "https"
            && url.port().is_none()
            && url.username().is_empty()
            && url.password().is_none()
            && host.trim_end_matches('.').contains('.'),
        "preview_unavailable"
    );
    let addresses: Vec<_> = (host, 443)
        .to_socket_addrs()
        .ok()
        .context("preview_unavailable")?
        .filter(|address| public_address(address.ip()))
        .collect();
    ensure!(!addresses.is_empty(), "preview_unavailable");
    let client = Client::builder()
        .use_preconfigured_tls(socialhub_crypto::tls::webpki_client_config(&[b"http/1.1"]))
        .no_proxy()
        .https_only(true)
        .redirect(Policy::none())
        .connect_timeout(Duration::from_secs(3))
        .timeout(timeout)
        .resolve_to_addrs(host, &addresses)
        .build()
        .ok()
        .context("preview_unavailable")?;
    let response = client
        .get(url.clone())
        .send()
        .ok()
        .context("preview_unavailable")?;
    let mime = response
        .headers()
        .get(CONTENT_TYPE)
        .and_then(|value| value.to_str().ok())
        .and_then(|value| value.split(';').next())
        .unwrap_or_default()
        .trim();
    ensure!(
        response.status().is_success()
            && types.iter().any(|kind| mime.eq_ignore_ascii_case(kind))
            && response
                .content_length()
                .is_none_or(|length| length <= max as u64),
        "preview_unavailable"
    );
    let mut bytes = Vec::new();
    response
        .take(max as u64 + 1)
        .read_to_end(&mut bytes)
        .ok()
        .context("preview_unavailable")?;
    ensure!(bytes.len() <= max, "preview_unavailable");
    Ok(bytes)
}

fn metadata(html: &str) -> (Option<String>, Option<String>, Option<String>) {
    let page = Html::parse_document(html);
    let meta = |key: &str| {
        let selector = Selector::parse(&format!(
            "meta[property=\"{key}\" i], meta[name=\"{key}\" i]"
        ))
        .ok()?;
        page.select(&selector)
            .filter_map(|tag| tag.attr("content"))
            .find(|text| !text.trim().is_empty())
    };
    let title = meta("og:title")
        .or_else(|| meta("twitter:title"))
        .and_then(clean_title)
        .or_else(|| {
            let selector = Selector::parse("title").ok()?;
            clean_title(&page.select(&selector).next()?.text().collect::<String>())
        });
    let description = meta("og:description")
        .or_else(|| meta("twitter:description"))
        .or_else(|| meta("description"))
        .and_then(clean_description);
    (
        title,
        meta("og:image")
            .or_else(|| meta("twitter:image"))
            .map(str::to_owned),
        description,
    )
}

fn thumbnail(bytes: &[u8]) -> Option<String> {
    let format = image::guess_format(bytes).ok()?;
    if !matches!(
        format,
        ImageFormat::Jpeg | ImageFormat::Png | ImageFormat::WebP
    ) {
        return None;
    }
    let mut reader = ImageReader::with_format(Cursor::new(bytes), format);
    let mut limits = Limits::default();
    limits.max_image_width = Some(4096);
    limits.max_image_height = Some(4096);
    limits.max_alloc = Some(32 * 1024 * 1024);
    reader.limits(limits);
    let image = reader.decode().ok()?.thumbnail(160, 160).to_rgb8();
    for quality in [70, 50, 30] {
        let mut output = Vec::new();
        JpegEncoder::new_with_quality(&mut output, quality)
            .encode_image(&image)
            .ok()?;
        if output.len() <= MAX_THUMBNAIL {
            return Some(STANDARD.encode(output));
        }
    }
    None
}

pub fn fetch_link_preview(text: &str) -> Result<LinkPreview> {
    let mut url = standalone_address(text).context("preview_unavailable")?;
    url.set_fragment(None);
    let html = fetch(&url, &["text/html"], 512 * 1024, Duration::from_secs(4))?;
    let (title, image, description) = metadata(&String::from_utf8_lossy(&html));
    let thumbnail = image
        .and_then(|image| url.join(image.trim()).ok())
        .and_then(|image| {
            let bytes = fetch(
                &image,
                &["image/jpeg", "image/png", "image/webp"],
                1024 * 1024,
                Duration::from_secs(3),
            )
            .ok()?;
            thumbnail(&bytes)
        });
    ensure!(
        title.is_some() || thumbnail.is_some(),
        "preview_unavailable"
    );
    Ok(LinkPreview {
        title,
        thumbnail,
        description,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn metadata_prefers_open_graph_and_does_not_read_scripts() {
        let html = r#"<title>Fallback</title><meta property='og:title' content='A &amp; B'>
            <meta name='twitter:title' content='Social title'><meta property='og:image' content='/card.png'>
            <meta name='description' content=' Short   summary '>
            <script><meta property='og:title' content='Ignore this'></script>"#;
        assert_eq!(
            metadata(html),
            (
                Some("A & B".into()),
                Some("/card.png".into()),
                Some("Short summary".into())
            )
        );
    }

    #[test]
    fn never_pins_local_or_transition_addresses() {
        for ip in [
            "127.0.0.1",
            "10.0.0.4",
            "169.254.169.254",
            "100.72.0.1",
            "::1",
            "::ffff:127.0.0.1",
            "2002:7f00:1::1",
            "2001:db8::1",
        ] {
            assert!(!public_address(ip.parse().unwrap()), "{ip}");
        }
        assert!(public_address("8.8.8.8".parse().unwrap()));
        assert!(public_address("2606:4700:4700::1111".parse().unwrap()));
    }
}

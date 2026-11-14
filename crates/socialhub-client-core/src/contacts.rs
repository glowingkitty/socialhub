//! Offline-only contact parsing; no address book data is sent to third parties.
use anyhow::{ensure, Context, Result};
use serde_json::{json, Value};

pub fn signal_contact(link: &str, name: &str) -> Result<Value> {
    let parsed = url::Url::parse(link).context("unsupported_signal_link")?;
    // Url normalizes the default port, so reject an explicit authority port too.
    let authority = link
        .split_once("://")
        .map(|(_, s)| s.split(['/', '?', '#']).next().unwrap_or(""))
        .unwrap_or("");
    ensure!(
        parsed.scheme() == "https"
            && parsed.host_str() == Some("signal.me")
            && parsed.username().is_empty()
            && parsed.password().is_none()
            && parsed.port().is_none()
            && !authority.rsplit('@').next().unwrap_or("").contains(':'),
        "unsupported_signal_link"
    );
    let fragment = parsed.fragment().context("invalid_signal_link")?;
    ensure!(
        !fragment.is_empty() && link.len() <= 3000,
        "invalid_signal_link"
    );
    let mut record = json!({"name":name,"signal_link":link});
    if let Some(number) = fragment.strip_prefix("p/") {
        if number.starts_with('+')
            && number.len() > 1
            && number[1..].chars().all(|c| c.is_ascii_digit())
        {
            record["signal_number"] = json!(number);
        }
    }
    Ok(record)
}
fn unescape(value: &str) -> String {
    let mut output = String::new();
    let mut chars = value.chars();
    while let Some(c) = chars.next() {
        if c == '\\' {
            match chars.next() {
                Some('n' | 'N') => output.push('\n'),
                Some(c) => output.push(c),
                None => output.push('\\'),
            }
        } else {
            output.push(c);
        }
    }
    output
}
// vCard 2.1 exports commonly encode names as quoted-printable; modern cards use UTF-8.
fn property_value(header: &str, value: &str) -> Result<String> {
    let mut encoding = String::new();
    let mut charset = String::from("UTF-8");
    for parameter in header.split(';').skip(1) {
        if let Some((name, value)) = parameter.split_once('=') {
            let value = value.trim_matches('"');
            if name.eq_ignore_ascii_case("ENCODING") {
                encoding = value.to_uppercase();
            }
            if name.eq_ignore_ascii_case("CHARSET") {
                charset = value.to_uppercase();
            }
        }
    }
    let bytes = match encoding.as_str() {
        "QUOTED-PRINTABLE" => {
            let mut bytes = Vec::new();
            let mut input = value.as_bytes().iter().copied();
            while let Some(byte) = input.next() {
                if byte == b'=' {
                    let hi = (input.next().context("invalid_vcard_encoding")? as char)
                        .to_digit(16)
                        .context("invalid_vcard_encoding")?;
                    let lo = (input.next().context("invalid_vcard_encoding")? as char)
                        .to_digit(16)
                        .context("invalid_vcard_encoding")?;
                    bytes.push((hi * 16 + lo) as u8);
                } else {
                    bytes.push(byte);
                }
            }
            bytes
        }
        "B" | "BASE64" => crate::decoded(&json!(value))?,
        "" | "8BIT" => value.as_bytes().to_vec(),
        _ => anyhow::bail!("unsupported_vcard_encoding"),
    };
    let decoded = match charset.as_str() {
        "UTF-8" | "UTF8" | "US-ASCII" | "ASCII" => {
            String::from_utf8(bytes).context("invalid_vcard_encoding")?
        }
        "ISO-8859-1" | "LATIN1" | "LATIN-1" => bytes.into_iter().map(char::from).collect(),
        _ => anyhow::bail!("unsupported_vcard_charset"),
    };
    Ok(unescape(&decoded))
}
fn property_separator(line: &str) -> Option<usize> {
    let mut quoted = false;
    for (offset, c) in line.char_indices() {
        if c == '"' {
            quoted = !quoted;
        }
        if c == ':' && !quoted {
            return Some(offset);
        }
    }
    None
}
pub fn parse_contacts(source: &str, is_vcard: bool) -> Result<Value> {
    ensure!(source.len() <= 10 * 1024 * 1024, "contact_import_too_large");
    let source = source.strip_prefix('\u{feff}').unwrap_or(source);
    let records = if is_vcard {
        let mut lines: Vec<String> = vec![];
        for line in source.lines() {
            if lines.last().is_some_and(|previous| {
                previous.ends_with('=')
                    && previous
                        .to_uppercase()
                        .contains("ENCODING=QUOTED-PRINTABLE")
            }) {
                let previous = lines.last_mut().unwrap();
                previous.pop();
                previous.push_str(line.trim_start_matches([' ', '\t']));
            } else if line.starts_with([' ', '\t']) {
                lines
                    .last_mut()
                    .context("invalid_vcard")?
                    .push_str(&line[1..]);
            } else {
                lines.push(line.trim_end_matches('\r').into());
            }
        }
        let mut records = vec![];
        let mut card: Option<Value> = None;
        for line in lines {
            if line.is_empty() {
                continue;
            }
            if line.eq_ignore_ascii_case("BEGIN:VCARD") {
                ensure!(card.is_none(), "invalid_vcard");
                card = Some(json!({"name":"","phones":[],"emails":[],"links":[]}));
                continue;
            }
            if line.eq_ignore_ascii_case("END:VCARD") {
                records.push(card.take().context("invalid_vcard")?);
                continue;
            }
            if let Some(card) = card.as_mut() {
                let separator = property_separator(&line).context("invalid_vcard")?;
                let (header, value) = (&line[..separator], &line[separator + 1..]);
                let key = header
                    .split(';')
                    .next()
                    .unwrap_or("")
                    .rsplit('.')
                    .next()
                    .unwrap_or("")
                    .to_uppercase();
                // Binary photos and unrelated properties are intentionally excluded from contact records.
                if !matches!(key.as_str(), "FN" | "TEL" | "EMAIL" | "URL") {
                    continue;
                }
                let value = property_value(header, value)?;
                match key.as_str() {
                    "FN" => card["name"] = json!(value),
                    "TEL" => card["phones"].as_array_mut().unwrap().push(json!(value)),
                    "EMAIL" => card["emails"].as_array_mut().unwrap().push(json!(value)),
                    "URL" => card["links"].as_array_mut().unwrap().push(json!(value)),
                    _ => {}
                }
            }
        }
        ensure!(card.is_none(), "invalid_vcard");
        json!(records)
    } else {
        serde_json::from_str(source)?
    };
    let list = records.as_array().context("contact_list_required")?;
    ensure!(list.len() <= 10000, "too_many_contacts");
    ensure!(
        list.iter().all(|r| r.is_object() && r["name"].is_string()),
        "invalid_contact"
    );
    Ok(records)
}
#[cfg(feature = "native")]
pub fn import_contacts(path: &std::path::Path) -> Result<Value> {
    ensure!(
        path.metadata()?.len() <= 10 * 1024 * 1024,
        "contact_import_too_large"
    );
    let is_vcard = path
        .extension()
        .and_then(|e| e.to_str())
        .is_some_and(|e| e.eq_ignore_ascii_case("vcf"));
    parse_contacts(&std::fs::read_to_string(path)?, is_vcard)
}
#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn local_vcard_preserves_folded_unicode_and_escaped_fields() {
        let contacts=parse_contacts("BEGIN:VCARD\r\nVERSION:3.0\r\nFN:Alice\\, Example\r\nTEL;TYPE=CELL:+49123456\r\nEMAIL:alice@example.test\r\nURL:https://example.test/\r\n folded\r\nEND:VCARD\r\n",true).unwrap();
        assert_eq!(contacts[0]["name"], "Alice, Example");
        assert_eq!(contacts[0]["phones"], json!(["+49123456"]));
        assert_eq!(contacts[0]["links"], json!(["https://example.test/folded"]));
    }
    #[test]
    fn vcard_legacy_encoded_names_are_decoded_locally() {
        let contacts = parse_contacts("BEGIN:VCARD\nVERSION:2.1\nFN;CHARSET=UTF-8;ENCODING=QUOTED-PRINTABLE:Zo=C3=AB=\n Example\nTEL;X-LABEL=\"work:mobile\":+49123\nEND:VCARD\nBEGIN:VCARD\nFN;ENCODING=b:QWxpY2U=\nEND:VCARD\n", true).unwrap();
        assert_eq!(contacts[0]["name"], "ZoëExample");
        assert_eq!(contacts[0]["phones"], json!(["+49123"]));
        assert_eq!(contacts[1]["name"], "Alice");
    }
    #[test]
    fn signal_links_never_invent_phone_numbers() {
        assert_eq!(
            signal_contact("https://signal.me/#p/+49123456", "Alice").unwrap()["signal_number"],
            "+49123456"
        );
        assert!(
            signal_contact("https://signal.me/#eu/opaque-username-token", "Alice")
                .unwrap()
                .get("signal_number")
                .is_none()
        );
        for link in [
            "http://signal.me/#p/+1",
            "https://evil.test/#p/+1",
            "https://user@signal.me/#p/+1",
            "https://signal.me:443/#p/+1",
            "https://signal.me/",
        ] {
            assert!(signal_contact(link, "Alice").is_err());
        }
    }
    #[test]
    fn malformed_or_excessive_contact_import_is_rejected() {
        assert!(parse_contacts("{}", false).is_err());
        assert!(parse_contacts("[{}]", false).is_err());
        assert!(parse_contacts("[1]", false).is_err());
        assert!(parse_contacts("BEGIN:VCARD\nFN:Unfinished", true).is_err());
        assert_eq!(
            parse_contacts("\u{feff}[{\"name\":\"Zoë\"}]", false).unwrap()[0]["name"],
            "Zoë"
        );
    }
}

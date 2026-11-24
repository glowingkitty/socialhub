use socialhub_signal_import::{telegram, Parser as SignalParser};
use std::time::Instant;

#[test]
fn projects_and_merges_only_named_contacts_with_valid_phones() {
    let data = br#"{
      "about":"fake",
      "chats":{"messages":[{"body":"not decoded \uZZZZ \" ] }"}]},
      "contacts":{"about":"fake","list":[
        {"first_name":"  Stra\u00dfe\t \uD83C\uDF3B ", "last_name":" Vale ", "phone_number":"12025550102", "username":"unused"},
        {"first_name":"STRASSE \uD83C\uDF3B", "last_name":"vale", "phone_number":"+1 202-555-0101"},
        {"first_name":"Alias","last_name":"Other","phone_number":"+12025550101"},
        {"first_name":"Alias","last_name":"OTHER","phone_number":"12025550104"},
        {"first_name":"\u00c9lodie","last_name":"","phone_number":"+12025550105"},
        {"first_name":"\u00c9lodie","phone_number":"12025550106"},
        {"last_name":"\uD83D Mar","phone_number":"12025550107"},
        {"first_name":"Empty Number","phone_number":"  "},
        {"first_name":"Missing Number"},
        {"first_name":"Bad Number","phone_number":"0123456789"},
        {"first_name":"Bad Number","phone_number":"1202555010111111"},
        {"first_name":"Bad Number","phone_number":"12-345"},
        {"first_name":"Bad Number","phone_number":"++12025550101"},
        {"first_name":"Bad Number","phone_number":12025550101},
        {"first_name":"  ", "phone_number":"12025550108"}
      ]},
      "personal_information":{"name":"unused","contacts":{"list":[{"first_name":"unused"}]}}
    }"#;
    let mut parser = telegram::Parser::default();
    for byte in data {
        parser.push(std::slice::from_ref(byte)).unwrap();
    }
    let result = parser.finish().unwrap();
    assert_eq!(result.counts.contacts, 4);
    assert_eq!(result.counts.no_phone, 2);
    assert_eq!(result.counts.invalid_phone, 5);
    assert_eq!(result.counts.missing_name, 1);
    assert_eq!(result.contacts[0].name, "Straße 🌻 Vale");
    assert_eq!(
        result.contacts[0].phones,
        ["+12025550101", "+12025550102", "+12025550104"]
    );
    assert_eq!(
        result.contacts[0].telegram_links,
        [
            "https://t.me/+12025550101",
            "https://t.me/+12025550102",
            "https://t.me/+12025550104"
        ]
    );
    assert_eq!(result.contacts[1].name, "Élodie");
    assert_eq!(result.contacts[1].phones, ["+12025550105"]);
    assert_eq!(result.contacts[2].phones, ["+12025550106"]);
    assert_eq!(result.contacts[3].name, "� Mar");
    assert!(!serde_json::to_string(&result).unwrap().contains("unused"));
}

#[test]
fn rejects_html_wrong_source_and_truncated_export_with_help() {
    let error = |value: &[u8]| {
        telegram::read(value, |_| {})
            .err()
            .expect("expected rejection")
            .to_string()
    };
    assert!(error(b" <!DOCTYPE html>").contains("choose JSON"));
    assert!(error(b"\xef\xbb\xbf<!DOCTYPE html>").contains("choose JSON"));
    assert!(error(br#"{"recipient":{"id":2}}"#).contains("Choose Signal"));
    assert!(error(br#"{"contacts":{"list":[{"first_name":"Synthetic"}"#).contains("contacts.list"));
    assert!(
        error(br#"{"personal_information":{"contacts":{"list":[]}}}"#)
            .contains("select Contacts list")
    );
    let mut signal = SignalParser::default();
    assert!(signal
        .push(br#"{"about":"fake","contacts":{"#)
        .unwrap_err()
        .to_string()
        .contains("Choose Telegram"));
    assert_eq!(
        telegram::read(&br#"{"contacts":{"list":[]}}"#[..], |_| {})
            .unwrap()
            .counts
            .contacts,
        0
    );
}

#[cfg(target_os = "linux")]
fn peak_kib() -> usize {
    std::fs::read_to_string("/proc/self/status")
        .unwrap()
        .lines()
        .find_map(|line| line.strip_prefix("VmHWM:"))
        .unwrap()
        .split_whitespace()
        .next()
        .unwrap()
        .parse()
        .unwrap()
}

#[test]
fn ten_thousand_contacts_with_a_large_opaque_section() {
    #[cfg(target_os = "linux")]
    let before = peak_kib();
    let start = Instant::now();
    let mut parser = telegram::Parser::default();
    parser.push(br#"{"chats":{"messages":[{"body":""#).unwrap();
    let opaque = [b'W'; 32 * 1024];
    for _ in 0..1024 {
        parser.push(&opaque).unwrap();
    }
    parser.push(br#""}]},"contacts":{"list":["#).unwrap();
    for index in 0..10_000 {
        if index != 0 {
            parser.push(b",").unwrap();
        }
        let row =
            format!(r#"{{"first_name":"Synthetic {index:04}","phone_number":"155501{index:04}"}}"#);
        parser.push(row.as_bytes()).unwrap();
    }
    parser.push(b"]}}").unwrap();
    let result = parser.finish().unwrap();
    assert_eq!(result.counts.contacts, 10_000);
    assert_eq!(result.contacts[9999].name, "Synthetic 9999");
    assert!(
        start.elapsed().as_secs_f64() < 8.0,
        "scale check took {:?}",
        start.elapsed()
    );
    #[cfg(target_os = "linux")]
    assert!(peak_kib().saturating_sub(before) < 20 * 1024);
}

#[test]
fn both_formats_share_international_and_explicit_national_normalization() {
    for (phone, code) in [
        ("+1 (202) 555-0110", 0),
        ("12025550110", 0),
        ("00 1 202-555-0110", 0),
        ("202-555-0110", 1),
        ("0 202-555-0110", 1),
        ("00 1 202-555-0110", 49),
    ] {
        let signal = format!(
            r#"{{"recipient":{{"id":1,"contact":{{"e164":"{phone}","systemGivenName":"River Sample"}}}}}}
{{"chat":{{"id":1,"recipientId":1}}}}"#
        );
        let telegram = format!(
            r#"{{"contacts":{{"list":[{{"first_name":"River Sample","phone_number":"{phone}"}}]}}}}"#
        );
        let signal =
            socialhub_signal_import::read_with_country_code(signal.as_bytes(), code, |_| {})
                .unwrap();
        let telegram = telegram::read_with_country_code(telegram.as_bytes(), code, |_| {}).unwrap();
        assert_eq!(signal.contacts[0].phones, ["+12025550110"]);
        assert_eq!(telegram.contacts[0].phones, signal.contacts[0].phones);
    }
}

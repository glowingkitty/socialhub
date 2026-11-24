use socialhub_signal_import::Parser;
use std::{io::Write, time::Instant};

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
fn projects_a_large_stream_with_bounded_time_and_peak_memory() {
    #[cfg(target_os = "linux")]
    let before = peak_kib();
    let started = Instant::now();
    let mut parser = Parser::default();
    let mut line = Vec::with_capacity(256);
    for i in 0..2_000 {
        writeln!(line, r#"{{"recipient":{{"id":{i},"contact":{{"e164":"12{:02}55501{:02}","systemGivenName":"Sample {i}"}}}}}}"#, i / 100, i % 100).unwrap();
        writeln!(line, r#"{{"chat":{{"id":{i},"recipientId":{i}}}}}"#).unwrap();
        parser.push(&line).unwrap();
        line.clear();
    }
    let body = "X".repeat(128);
    let mut bytes = 0;
    for i in 0..100_000 {
        writeln!(line, r#"{{"chatItem":{{"chatId":{},"dateSent":{i},"incoming":{{}},"standardMessage":{{"text":{{"body":"{body}"}}}}}}}}"#, i % 2_000).unwrap();
        bytes = parser.push(&line).unwrap();
        line.clear();
    }
    let result = parser.finish().unwrap();
    assert!(bytes > 20 * 1024 * 1024);
    assert_eq!(result.contacts.len(), 2_000);
    assert_eq!(result.contacts[0].last_contact, Some(99_999));
    assert!(started.elapsed().as_secs_f64() < 8.0);
    #[cfg(target_os = "linux")]
    assert!(peak_kib().saturating_sub(before) < 16 * 1024);
}

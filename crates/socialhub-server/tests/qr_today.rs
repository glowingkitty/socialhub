//! The app with privacy stage a against a server without it (every switch off, or an older
//! release): QR codes and scans work as before. Uses no new server setting, so it also runs
//! against the server production has now.
mod common;
use common::*;
use serde_json::json;

/// With every switch off a scan by the new app opens About me at once, as with today's app: the
/// key from the code, no one-time copy and no wait for the owner's card.
#[test]
fn with_the_switches_off_a_scan_opens_the_profile_at_once() {
    let s = System::configured(|settings| settings.anonymous_pow_bits = 0);
    let mut ari = s.user("ari_before", false);
    let mut bo = s.user("bo_before", false);
    ari.set_private_profile(&json!({"name":"Ari Secretname"}))
        .unwrap();
    let code = ari.connection_code_with_profile().unwrap();
    let (token, key) = (field(&code, "token"), field(&code, "profile_key"));
    let codes = ari.qr_code_local(3).unwrap();
    assert_eq!(
        ari.qr_copies_publish(&codes["upcoming"]).unwrap()["reason"],
        "off"
    );
    let seen = bo.preview_connection_code(&token, Some(&key)).unwrap();
    assert_eq!(seen["shared"]["name"], "Ari Secretname");
    let done = bo
        .redeem_connection_code_once(&field(&seen, "ticket"), &token, &seen["peer"], None)
        .unwrap();
    assert_eq!(
        done["private_profile"]["shared"]["name"], "Ari Secretname",
        "{done}"
    );
}

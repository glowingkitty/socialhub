//! Post-quantum hybrid layer (docs/reports/post-quantum.md): known-answer vectors, a second
//! independent X-Wing implementation, downgrade resistance and the hybrid MLS suite.
use base64::{engine::general_purpose::STANDARD, Engine};
use serde_json::{json, Value};
use socialhub_crypto::{pq, request};

fn call(v: Value) -> Value {
    request(&v).expect("operation should succeed")
}
fn fail(v: Value) -> String {
    request(&v).expect_err("operation should fail").to_string()
}
fn unhex(s: &str) -> Vec<u8> {
    (0..s.len())
        .step_by(2)
        .map(|i| u8::from_str_radix(&s[i..i + 2], 16).unwrap())
        .collect()
}
fn b64(b: &[u8]) -> String {
    STANDARD.encode(b)
}
fn unb64(v: &Value) -> Vec<u8> {
    STANDARD.decode(v.as_str().unwrap()).unwrap()
}

/// The X-Wing implementation behind grant v2 (libcrux) reproduces the draft's test vectors:
/// key generation from the seed, encapsulation from the encapsulation seed, decapsulation.
#[test]
fn xwing_matches_the_draft_test_vectors() {
    use libcrux_kem::{key_gen_derand, Algorithm, Ct};
    let file: Value =
        serde_json::from_str(include_str!("vectors/xwing.json")).expect("vector file");
    let vectors = file["vectors"].as_array().unwrap();
    assert_eq!(vectors.len(), 3);
    for v in vectors {
        let (sk, pk) = key_gen_derand(
            Algorithm::XWingKemDraft06,
            &unhex(v["seed"].as_str().unwrap()),
        )
        .unwrap();
        assert_eq!(sk.encode(), unhex(v["sk"].as_str().unwrap()), "sk");
        assert_eq!(pk.encode(), unhex(v["pk"].as_str().unwrap()), "pk");
        let (ss, ct) = pk
            .encapsulate_derand(&unhex(v["eseed"].as_str().unwrap()))
            .unwrap();
        assert_eq!(ct.encode(), unhex(v["ct"].as_str().unwrap()), "ct");
        assert_eq!(ss.encode(), unhex(v["ss"].as_str().unwrap()), "ss");
        let ct = Ct::decode(
            Algorithm::XWingKemDraft06,
            &unhex(v["ct"].as_str().unwrap()),
        )
        .unwrap();
        assert_eq!(
            ct.decapsulate(&sk).unwrap().encode(),
            unhex(v["ss"].as_str().unwrap())
        );
    }
}

/// Grants sealed by our libcrux HPKE open with the independent RustCrypto X-Wing HPKE and the
/// reverse, so both agree on the wire format (draft-ietf-hpke-pq KEM 0x647a).
#[test]
fn grant_v2_interoperates_with_an_independent_xwing_hpke() {
    use hpke_rs::{Hpke, HpkePrivateKey, HpkePublicKey, Mode};
    use hpke_rs_crypto::types::{AeadAlgorithm, KdfAlgorithm, KemAlgorithm};
    let other = || {
        Hpke::<hpke_rs_rust_crypto::HpkeRustCrypto>::new(
            Mode::Base,
            KemAlgorithm::XWingDraft06,
            KdfAlgorithm::HkdfSha256,
            AeadAlgorithm::ChaCha20Poly1305,
        )
    };
    let context = json!({"purpose":"audience-grant","epoch_id":"e1"});
    let aad = socialhub_crypto::canonical(&context).unwrap();
    let info = b"socialhub/recipient-grant/v2";
    let secret = [7u8; 32];

    // Ours → theirs.
    let keys = call(json!({"op":"receiving_keypair","kem":"x-wing"}));
    let grant = call(
        json!({"op":"grant_wrap","public_key":keys["public_key"],"key":b64(&secret),"context":context}),
    );
    let opened = other()
        .open(
            &unb64(&grant["enc"]),
            &HpkePrivateKey::new(unb64(&keys["private_key"])),
            info,
            &aad,
            &unb64(&grant["ciphertext"]),
            None,
            None,
            None,
        )
        .expect("RustCrypto opens a libcrux grant");
    assert_eq!(opened, secret);

    // Theirs → ours.
    let pair = other().generate_key_pair().unwrap();
    let (sk, pk) = pair.into_keys();
    let (enc, ct) = other()
        .seal(
            &HpkePublicKey::new(pk.as_slice().to_vec()),
            info,
            &aad,
            &secret,
            None,
            None,
            None,
        )
        .unwrap();
    let grant = json!({"v":2,"kem":"x-wing","enc":b64(&enc),"ciphertext":b64(&ct)});
    let opened = call(
        json!({"op":"grant_open","pq_private_key":b64(sk.as_slice()),"grant":grant,"context":context}),
    );
    assert_eq!(unb64(&opened["key"]), secret);
    assert_eq!(opened["v"], 2);
}

#[test]
fn grant_v2_sizes_binding_and_tamper() {
    let keys = call(json!({"op":"receiving_keypair","kem":"x-wing"}));
    assert_eq!(unb64(&keys["public_key"]).len(), pq::XWING_PUBLIC);
    assert_eq!(unb64(&keys["private_key"]).len(), pq::XWING_PRIVATE);
    let key = b64(&[9u8; 32]);
    let ctx = json!({"purpose":"device-pair-approval","pair_id":"p1"});
    let grant =
        call(json!({"op":"grant_wrap","public_key":keys["public_key"],"key":key,"context":ctx}));
    assert_eq!(grant["v"], 2);
    assert_eq!(grant["kem"], "x-wing");
    assert_eq!(unb64(&grant["enc"]).len(), pq::XWING_ENC);
    assert_eq!(unb64(&grant["ciphertext"]).len(), 32 + 16);
    let open = |grant: &Value, ctx: &Value, sk: &Value| json!({"op":"grant_open","private_key":b64(&[1u8;32]),"pq_private_key":sk,"grant":grant,"context":ctx});
    assert_eq!(call(open(&grant, &ctx, &keys["private_key"]))["key"], key);
    // Another context, another recipient, or a flipped bit anywhere fails closed.
    assert_eq!(
        fail(open(
            &grant,
            &json!({"purpose":"device-pair-approval","pair_id":"p2"}),
            &keys["private_key"]
        )),
        "decryption_failed"
    );
    let other = call(json!({"op":"receiving_keypair","kem":"x-wing"}));
    assert_eq!(
        fail(open(&grant, &ctx, &other["private_key"])),
        "decryption_failed"
    );
    for field in ["enc", "ciphertext"] {
        let mut raw = unb64(&grant[field]);
        let mid = raw.len() / 2;
        raw[mid] ^= 1;
        let mut bad = grant.clone();
        bad[field] = json!(b64(&raw));
        assert_eq!(
            fail(open(&bad, &ctx, &keys["private_key"])),
            "decryption_failed",
            "{field}"
        );
    }
    // A truncated encapsulation is rejected, and so is an unknown KEM name.
    let mut short = grant.clone();
    short["enc"] = json!(b64(&unb64(&grant["enc"])[..1000]));
    assert_eq!(
        fail(open(&short, &ctx, &keys["private_key"])),
        "decryption_failed"
    );
    let mut unknown = grant.clone();
    unknown["kem"] = json!("x25519");
    assert_eq!(
        fail(open(&unknown, &ctx, &keys["private_key"])),
        "unsupported_format"
    );
}

/// A caller that knows the recipient has a PQ key passes `require_pq`: a classical key is then
/// refused on sealing, and a classical grant is refused on opening.
#[test]
fn require_pq_blocks_downgrade_to_v1_grants() {
    let classic = call(json!({"op":"receiving_keypair"}));
    let hybrid = call(json!({"op":"receiving_keypair","kem":"x-wing"}));
    let ctx = json!({"purpose":"audience-grant"});
    let key = b64(&[3u8; 32]);
    assert_eq!(
        fail(
            json!({"op":"grant_wrap","public_key":classic["public_key"],"key":key,"context":ctx,"require_pq":true})
        ),
        "pq_required"
    );
    let v1 =
        call(json!({"op":"grant_wrap","public_key":classic["public_key"],"key":key,"context":ctx}));
    assert_eq!(v1["v"], 1);
    // Old v1 grants keep opening (stored data stays readable) ...
    let opened = call(
        json!({"op":"grant_open","private_key":classic["private_key"],"pq_private_key":hybrid["private_key"],"grant":v1,"context":ctx}),
    );
    assert_eq!(opened["key"], key);
    assert_eq!(opened["v"], 1);
    // ... unless the caller demands PQ.
    assert_eq!(
        fail(
            json!({"op":"grant_open","private_key":classic["private_key"],"grant":v1,"context":ctx,"require_pq":true})
        ),
        "pq_required"
    );
    // A v2 grant can't be relabelled as v1 to reach the classical path.
    let v2 = call(
        json!({"op":"grant_wrap","public_key":hybrid["public_key"],"key":key,"context":ctx,"require_pq":true}),
    );
    let mut relabelled = v2.clone();
    relabelled["v"] = json!(1);
    assert!(request(&json!({"op":"grant_open","private_key":classic["private_key"],"grant":relabelled,"context":ctx})).is_err());
    // Unknown KEM names are refused at key generation.
    assert_eq!(
        fail(json!({"op":"receiving_keypair","kem":"kyber512"})),
        "invalid_request"
    );
}

#[test]
fn ml_dsa_65_signs_and_verifies_canonical_messages() {
    let keys = call(json!({"op":"pq_signing_keypair"}));
    assert_eq!(unb64(&keys["public_key"]).len(), pq::MLDSA65_PUBLIC);
    // The public key is a pure function of the 32-byte seed (FIPS 204 KeyGen_internal).
    assert_eq!(
        pq::mldsa_public(&unb64(&keys["private_key"])).unwrap(),
        unb64(&keys["public_key"])
    );
    let message = json!({"purpose":"pq-identity","account_id":"a1","n":1});
    let signed = call(json!({"op":"pq_sign","private_key":keys["private_key"],"message":message}));
    assert_eq!(unb64(&signed["signature"]).len(), pq::MLDSA65_SIGNATURE);
    // Deterministic: the same message gives the same signature.
    assert_eq!(
        call(json!({"op":"pq_sign","private_key":keys["private_key"],"message":message}))
            ["signature"],
        signed["signature"]
    );
    assert_eq!(
        call(
            json!({"op":"pq_verify","public_key":keys["public_key"],"message":message,"signature":signed["signature"]})
        )["valid"],
        true
    );
    assert_eq!(
        fail(
            json!({"op":"pq_verify","public_key":keys["public_key"],"message":{"purpose":"pq-identity","account_id":"a2","n":1},"signature":signed["signature"]})
        ),
        "invalid_signature"
    );
    let other = call(json!({"op":"pq_signing_keypair"}));
    assert_eq!(
        fail(
            json!({"op":"pq_verify","public_key":other["public_key"],"message":message,"signature":signed["signature"]})
        ),
        "invalid_signature"
    );
    let mut raw = unb64(&signed["signature"]);
    raw[100] ^= 0x80;
    assert_eq!(
        fail(
            json!({"op":"pq_verify","public_key":keys["public_key"],"message":message,"signature":b64(&raw)})
        ),
        "invalid_signature"
    );
    assert_eq!(
        fail(
            json!({"op":"pq_verify","public_key":keys["public_key"],"message":message,"signature":b64(&raw[..64])})
        ),
        "invalid_signature"
    );
}

fn mls(adapter: &str, action: &str, state: Option<&Value>, extra: Value) -> Result<Value, String> {
    let mut v = json!({"op":"mls","adapter":adapter,"action":action});
    if let Some(s) = state {
        v["state"] = s.clone();
    }
    for (k, val) in extra.as_object().unwrap() {
        v[k] = val.clone();
    }
    request(&v).map_err(|e| e.to_string())
}

/// `openmls-pq` key packages and groups use the hybrid suite (X-Wing HPKE, AES-256-GCM,
/// SHA-384); a classical key package can't be added to a hybrid group (and the reverse), so a
/// chat can't be downgraded by offering an old package.
#[test]
fn hybrid_mls_suite_is_used_and_cannot_be_mixed() {
    let suite = |kp: &Value| {
        let raw = unb64(kp);
        // KeyPackage: version (u16) ‖ cipher_suite (u16) ‖ …
        u16::from_be_bytes([raw[2], raw[3]])
    };
    let a = mls("openmls-pq", "new", None, json!({"identity":"alice:d1"})).unwrap();
    let b = mls("openmls-pq", "new", None, json!({"identity":"bob:d1"})).unwrap();
    let old = mls("openmls", "new", None, json!({"identity":"carol:d1"})).unwrap();
    assert_eq!(suite(&a["key_package"]), 0x004E);
    assert_eq!(suite(&old["key_package"]), 0x0001);
    assert!(unb64(&a["key_package"]).len() > unb64(&old["key_package"]).len() + 1100);

    let g = mls(
        "openmls-pq",
        "create",
        Some(&a["state"]),
        json!({"group_id":"pq-chat"}),
    )
    .unwrap();
    assert_eq!(
        mls(
            "openmls-pq",
            "add",
            Some(&g["state"]),
            json!({"key_package":old["key_package"]})
        )
        .unwrap_err(),
        "mls_rejected",
        "classical package in a hybrid group"
    );
    let g = mls(
        "openmls-pq",
        "add",
        Some(&g["state"]),
        json!({"key_package":b["key_package"]}),
    )
    .unwrap();
    let b = mls(
        "openmls-pq",
        "join",
        Some(&b["state"]),
        json!({"message":g["welcome"],"group_id":"pq-chat"}),
    )
    .unwrap();
    let sent = mls(
        "openmls-pq",
        "send",
        Some(&g["state"]),
        json!({"plaintext":b64(b"hello, post-quantum")}),
    )
    .unwrap();
    let got = mls(
        "openmls-pq",
        "receive",
        Some(&b["state"]),
        json!({"message":sent["message"]}),
    )
    .unwrap();
    assert_eq!(unb64(&got["plaintext"]), b"hello, post-quantum");
    // Both sides export the same 32-byte archive key from the hybrid epoch.
    let ka = mls(
        "openmls-pq",
        "export",
        Some(&sent["state"]),
        json!({"context":"pq-chat"}),
    )
    .unwrap();
    let kb = mls(
        "openmls-pq",
        "export",
        Some(&got["state"]),
        json!({"context":"pq-chat"}),
    )
    .unwrap();
    assert_eq!(ka["key"], kb["key"]);

    // A classical group refuses a hybrid package too.
    let c = mls(
        "openmls",
        "create",
        Some(&old["state"]),
        json!({"group_id":"old-chat"}),
    )
    .unwrap();
    let d = mls("openmls-pq", "new", None, json!({"identity":"dave:d1"})).unwrap();
    assert_eq!(
        mls(
            "openmls",
            "add",
            Some(&c["state"]),
            json!({"key_package":d["key_package"]})
        )
        .unwrap_err(),
        "mls_rejected"
    );
    // Existing classical groups keep working when driven through the PQ adapter (the suite
    // comes from the stored group state), so upgraded clients still read old chats.
    let e = mls("openmls", "new", None, json!({"identity":"erin:d1"})).unwrap();
    let c = mls(
        "openmls",
        "add",
        Some(&c["state"]),
        json!({"key_package":e["key_package"]}),
    )
    .unwrap();
    let e = mls(
        "openmls-pq",
        "join",
        Some(&e["state"]),
        json!({"message":c["welcome"]}),
    )
    .unwrap();
    let sent = mls(
        "openmls-pq",
        "send",
        Some(&c["state"]),
        json!({"plaintext":b64(b"old chat")}),
    )
    .unwrap();
    assert_eq!(
        unb64(
            &mls(
                "openmls-pq",
                "receive",
                Some(&e["state"]),
                json!({"message":sent["message"]})
            )
            .unwrap()["plaintext"]
        ),
        b"old chat"
    );
}

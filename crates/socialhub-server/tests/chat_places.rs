mod common;
use common::*;
use serde_json::json;

#[test]
fn shared_place_is_inside_the_encrypted_body() {
    let system = System::configured(|settings| {
        settings.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    });
    let mut alice = system.user("alice", true);
    let mut bob = system.user("bobby", true);
    connect(&mut alice, &mut bob);
    bob.publish_device().unwrap();
    let chat = alice.create_chat(&[id(&bob.account)]).unwrap();
    bob.sync_chat(&chat).unwrap();

    let place = json!({
        "name": "Canal Repair Café",
        "category": "cafe",
        "street_address": "Musterstraße 12",
        "postcode": "10115",
        "city": "Berlin",
        "latitude": 52.5321,
        "longitude": 13.3849,
        "osm_id": "node/42",
    });
    alice.send_chat_place(&chat, &place, None).unwrap();
    assert!(alice
        .send_chat_place(&chat, &json!({"name":"Invalid", "latitude": 100}), None)
        .is_err());

    bob.sync_chat(&chat).unwrap();
    let history = bob.history(&chat).unwrap();
    let body = &history.as_array().unwrap().last().unwrap()["body"];
    assert_eq!(body["place"]["lat_e7"], 525321000);
    assert_eq!(body["place"]["lon_e7"], 133849000);
    assert_eq!(
        socialhub_client_core::chat_place::ChatPlace::from_body(&body["place"])
            .unwrap()
            .to_wire(),
        place
    );
    assert_eq!(
        body["text"],
        "Canal Repair Café\nhttps://www.openstreetmap.org/?mlat=52.5321&mlon=13.3849"
    );

    let stored = system
        .json("SELECT json_agg(t) FROM chat_messages t")
        .to_string();
    for secret in [
        "Canal Repair",
        "Musterstraße",
        "52.5321",
        "13.3849",
        "node/42",
    ] {
        assert!(!stored.contains(secret), "{secret} stored in plaintext");
    }
}

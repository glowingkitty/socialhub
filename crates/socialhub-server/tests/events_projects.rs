//! Real events and projects end to end (docs/specs/events-projects.md): create, edit, delete
//! and leave; the mandatory address and online links; public, met, close-friends and invited
//! visibility across three and four people (ciphertext on the server for private ones);
//! external events whose link is never fetched; RSVPs, counts, the connections-going list and
//! the host-only attendee list; the map index and interest filter; .ics export; project media,
//! moderation, the AI label, blocked edits that restore the previous version, reports of
//! private items, notices and the rate limits. Moderation and AI detection are the mocks.
mod common;
use common::*;
use serde_json::{json, Value};
use socialhub_client_core::{items::event_ics, media::MemorySource};

fn bare_system() -> System {
    System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.ai_detection.provider = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
    })
}

/// With the space every in-person test event happens at.
fn system() -> System {
    let s = bare_system();
    s.seed_space();
    s
}

fn at(days: i64, hour: u32) -> String {
    let d = chrono::Utc::now().date_naive() + chrono::Duration::days(days);
    format!("{}T{hour:02}:00:00+01:00", d.format("%Y-%m-%d"))
}

fn event(title: &str) -> Value {
    json!({"title":title,"text":"Bring something to share.","starts_at":at(5,14),"ends_at":at(5,17),"timezone":"Europe/Berlin","place":{"address":"Tempelhofer Feld, Berlin","space_id":SPACE,"lat_e6":52_473_000,"lon_e6":13_401_000},"interests":["picnics"]})
}

fn create(c: &mut Sdk, item: Value, audience: &str, invitees: &[String]) -> String {
    let r = c
        .item_write("event", item, audience, invitees, None)
        .unwrap();
    assert!(
        ["published", "development_fixture"].contains(&r["status"].as_str().unwrap()),
        "{r}"
    );
    id(&r)
}

fn titles(c: &mut Sdk) -> Vec<String> {
    c.events_list(None)
        .unwrap()
        .as_array()
        .unwrap()
        .iter()
        .filter(|v| v["body_access"] == "available")
        .map(|v| v["item"]["title"].as_str().unwrap().to_owned())
        .collect()
}

fn find(c: &mut Sdk, event: &str) -> Value {
    c.events_list(None)
        .unwrap()
        .as_array()
        .unwrap()
        .iter()
        .find(|v| v["id"] == event)
        .cloned()
        .unwrap_or(Value::Null)
}

/// A generated image (never external media): solid colour, `w`×`h`.
fn png(w: u32, h: u32, rgb: [u8; 3]) -> Vec<u8> {
    let mut out = std::io::Cursor::new(Vec::new());
    image::RgbImage::from_pixel(w, h, image::Rgb(rgb))
        .write_to(&mut out, image::ImageFormat::Png)
        .unwrap();
    out.into_inner()
}

/// The three on-device sizes of one picture, uploaded encrypted (as the apps do).
fn photo(c: &mut Sdk, rgb: [u8; 3]) -> Value {
    let full = png(1600, 1200, rgb);
    let mut m = c
        .prepare_media(&mut MemorySource(&full), "post", None, None)
        .unwrap();
    c.upload_media(&m, &mut MemorySource(&full)).unwrap();
    c.add_variant(&mut m, "feed", &png(1280, 960, rgb)).unwrap();
    c.add_preview(&mut m, &png(480, 360, rgb)).unwrap();
    m
}

/// The raw request a client would send, for checks the shared core already refuses.
fn raw_public(c: &mut Sdk, kind: &str, payload: Value) -> anyhow::Result<Value> {
    let post = socialhub_client_core::uid();
    let header = json!({"v":1,"post_id":post,"author_id":c.account["id"],"parent_id":null,"root_id":post,"visibility":"public","epoch_id":null,"kind":kind,"revision":0,"payload_digest":socialhub_client_core::digest(&payload)?,"key_digest":socialhub_client_core::digest(&Value::Null)?});
    let notice = json!({"v":1,"post_id":post,"author_id":c.account["id"],"parent_id":null,"root_id":post,"header_digest":socialhub_client_core::digest(&header)?,"purpose":"reply-notice"});
    let body = json!({"header":header,"signature":c.sign(&header,false)?,"notice_signature":c.sign(&notice,false)?,"payload":payload,"wrapped_key":null});
    c.post_json("/posts", body)
}

#[test]
fn signed_out_catalog_lists_published_events_and_spaces_without_private_state() {
    let s = system();
    let mut host = s.user("catalog_host", true);
    let mut visitor = s.client();
    let open = create(&mut host, event("Open workshop"), "public", &[]);
    let closed = create(&mut host, event("Friends' workshop"), "met", &[]);
    host.join_event(&open).unwrap();
    let catalog = visitor.get("/public/events?interests=picnics").unwrap();
    let events = catalog["events"].as_array().unwrap();
    let open_view = events.iter().find(|row| row["id"] == open).unwrap();
    assert_eq!(open_view["item"]["place"]["lat_e6"], 52_473_000);
    assert_eq!(open_view["rsvp"]["going"], 1);
    assert_eq!(open_view["rsvp"]["connections_going"], json!([]));
    assert!(open_view["rsvp"]["mine"].is_null());
    assert!(!events.iter().any(|row| row["id"] == closed));

    let space = host
        .create_space(
            "Canal Workshop",
            json!({
                "category":"Makerspace", "description":"A community workshop.",
                "city":"Berlin", "address":"Canal Road 10", "lat_e6":52_500_000, "lon_e6":13_400_000
            }),
        )
        .unwrap();
    host.save_space(&space, true).unwrap();
    let catalog = visitor.get("/public/spaces?city=berlin").unwrap();
    let entry = catalog["spaces"]
        .as_array()
        .unwrap()
        .iter()
        .find(|row| row["id"] == space)
        .unwrap();
    assert_eq!(entry["latitude"], 52.5);
    assert_eq!(entry["longitude"], 13.4);
    assert_eq!(entry["saves"], 1);
    assert_eq!(entry["saved"], false);
    assert!(entry.get("owner_id").is_none());
}

#[test]
fn community_catalog_has_sources_without_owners_and_reimports_safely() {
    let s = system();
    let mut member = s.user("community_reader", true);
    let mut guest = s.client();
    let event_id = "ef99b171-3333-5eb0-8d01-39cfde87dd62";
    let space_id = "f73dfd84-afec-4c70-8b5a-a7924003c9b8";
    let source = json!({"name":"Workshop Collective","url":"https://example.org/open-workshop"});
    let mut data = json!({
        "events": [{"id":event_id,"source":source,"item":event("Source Workshop")}],
        "spaces": [{"id":space_id,"source":source,"title":"Source Space","category":"Makerspace",
            "description":"A public workshop.","address":"Berlin","city":"Berlin","lat_e6":52_500_000,"lon_e6":13_400_000}]
    });
    let import = |data: &Value| {
        s.runtime
            .block_on(socialhub_server::community_catalog::import(
                &s.state.pool,
                &serde_json::to_vec(data).unwrap(),
            ))
    };
    assert_eq!(import(&data).unwrap(), (1, 1));
    member.save_space(space_id, true).unwrap();
    data["spaces"][0]["title"] = json!("Source Space Updated");
    assert_eq!(import(&data).unwrap(), (1, 1));

    let public = guest.get("/public/events?interests=picnics").unwrap();
    assert_eq!(public["events"], json!([]));
    let listing = &public["community_events"][0];
    assert_eq!(listing["listing_source"], source);
    for key in ["author", "author_id", "header", "signature", "rsvp"] {
        assert!(listing.get(key).is_none(), "unexpected field {key}");
    }
    assert_eq!(find(&mut member, event_id), *listing);
    assert_eq!(member.event_get(event_id).unwrap(), *listing);
    assert!(event_ics(listing)
        .unwrap()
        .contains("URL:https://example.org/open-workshop"));
    assert!(member.join_event(event_id).is_err());
    let member_id = id(&member.account);
    assert_eq!(member.author_items(&member_id, "event").unwrap(), json!([]));

    let space = &member.get("/spaces").unwrap()["spaces"][0];
    assert_eq!(space["title"], "Source Space Updated");
    assert_eq!(space["listing_source"], source);
    assert_eq!(space["saved"], true);
    assert!(space.get("owner_id").is_none());
    assert_eq!(
        s.json(&format!(
            "SELECT row_to_json(s) FROM spaces s WHERE id='{space_id}'"
        ))["owner_id"],
        Value::Null
    );

    data["spaces"][0]["title"] = json!("Should Roll Back");
    data["events"][0]["source"]["url"] = json!("javascript:alert(1)");
    assert!(import(&data).is_err());
    assert_eq!(
        guest.get("/public/spaces").unwrap()["spaces"][0]["title"],
        "Source Space Updated"
    );
}

/// Open-directory spaces (docs/reports/community-spaces-europe.md): attribution with licences,
/// nearest first around a point, and a complete manifest removes closed places.
#[test]
fn community_spaces_carry_attribution_sort_by_distance_and_prune() {
    let s = bare_system();
    let mut guest = s.client();
    let space = |id: &str, title: &str, lat: i64, lon: i64, osm: &str| {
        json!({"id":id,"source":{"name":"OpenStreetMap","url":format!("https://www.openstreetmap.org/node/{osm}")},
            "licence":"ODbL-1.0",
            "sources":[{"name":"OpenStreetMap","url":format!("https://www.openstreetmap.org/node/{osm}"),"licence":"ODbL-1.0"},
                {"name":"Wikidata","url":"https://www.wikidata.org/wiki/Q1","licence":"CC0-1.0"}],
            "website":"https://example.org/","title":title,"category":"Hackerspace",
            "description":"Hackerspace in a test city.","address":"Test Street 1","city":"Testcity","country":"DE",
            "lat_e6":lat,"lon_e6":lon})
    };
    let berlin = "0b6a2b1e-8f2c-4d6a-9b1e-2f3c4d5e6f70";
    let munich = "1c7b3c2f-9a3d-4e7b-8c2f-3a4d5e6f7a81";
    let hamburg = "2d8c4d3a-ab4e-4f8c-9d3a-4b5e6f7a8b92";
    let mut data = json!({"events": [], "complete_spaces": true, "spaces": [
        space(berlin, "Berlin Space", 52_520_000, 13_405_000, "1"),
        space(munich, "Munich Space", 48_137_000, 11_575_000, "2"),
        space(hamburg, "Hamburg Space", 53_551_000, 9_993_000, "3"),
    ]});
    let import = |data: &Value| {
        s.runtime
            .block_on(socialhub_server::community_catalog::import(
                &s.state.pool,
                &serde_json::to_vec(data).unwrap(),
            ))
    };
    assert_eq!(import(&data).unwrap(), (3, 0));
    let near_munich = guest
        .get("/public/spaces?lat=48.1&lon=11.5&limit=500")
        .unwrap();
    let titles = near_munich["spaces"]
        .as_array()
        .unwrap()
        .iter()
        .map(|r| r["title"].as_str().unwrap().to_owned())
        .collect::<Vec<_>>();
    assert_eq!(titles, ["Munich Space", "Berlin Space", "Hamburg Space"]);
    let first = &near_munich["spaces"][0];
    assert_eq!(first["listing_source"]["licence"], "ODbL-1.0");
    assert_eq!(first["listing_source"]["sources"][1]["licence"], "CC0-1.0");
    assert_eq!(first["country"], "DE");
    assert_eq!(first["website"], "https://example.org/");
    assert!(guest.get("/public/spaces?lat=48.1").is_err());

    // Closed: Hamburg leaves the complete manifest and disappears; Berlin keeps its id.
    data["spaces"].as_array_mut().unwrap().pop();
    assert_eq!(import(&data).unwrap(), (2, 0));
    let all = guest.get("/public/spaces?limit=500").unwrap();
    assert_eq!(all["spaces"].as_array().unwrap().len(), 2);
    // A source URL that is not https is refused for the whole batch.
    data["spaces"][0]["sources"][0]["url"] = json!("http://example.org/");
    assert!(import(&data).is_err());
}

#[test]
fn events_at_a_space_match_by_id_osm_or_nearby_text() {
    let s = system();
    let mut guest = s.client();
    let mut host = s.user("venue_host", true);
    let berlin = "0b6a2b1e-8f2c-4d6a-9b1e-2f3c4d5e6f70";
    let other = "1c7b3c2f-9a3d-4e7b-8c2f-3a4d5e6f7a81";
    let imported_id = "db6d7564-6b56-5eff-8c6b-89218cf19c7c";
    let mut nearby = event("Imported xHain event");
    nearby["place"] = json!({"label":"xHain","address":"GRÜNBERGER STRAßE 16 · 10243 BERLIN",
        "lat_e6":52_512_880,"lon_e6":13_449_798});
    let source = json!({"name":"xHain","url":"https://x-hain.de/"});
    let import = |data: Value| {
        s.runtime
            .block_on(socialhub_server::community_catalog::import(
                &s.state.pool,
                &serde_json::to_vec(&data).unwrap(),
            ))
            .unwrap();
    };

    // An event imported before its space is linked once the space arrives.
    import(json!({"spaces":[],"events":[{"source":source,"id":imported_id,"item":nearby}]}));
    let path = format!("/public/events?space={berlin}");
    assert_eq!(guest.get(&path).unwrap()["community_events"], json!([]));
    import(json!({"events":[],"spaces":[
        {"id":berlin,"source":source,"title":"xHain hack+makespace","category":"Hackerspace",
         "description":"A workshop.","address":"Grünberger Straße 16, 10243 Berlin","city":"Berlin",
         "lat_e6":52_512_781,"lon_e6":13_449_798,
         "sources":[{"name":"OpenStreetMap","url":"https://www.openstreetmap.org/node/803941786","licence":"ODbL-1.0"}]},
        {"id":other,"source":source,"title":"Other space","category":"Hackerspace",
         "description":"A workshop.","address":"Another street","city":"Berlin",
         "lat_e6":52_550_000,"lon_e6":13_450_000}
    ]}));
    assert_eq!(
        guest.get(&path).unwrap()["community_events"][0]["id"],
        imported_id
    );

    let mut by_osm = event("OSM event");
    by_osm["place"].as_object_mut().unwrap().remove("space_id");
    by_osm["place"]["osm_id"] = json!("node/803941786");
    // The shared core wants the space id; the server also accepts a unique match (imports, old clients).
    let osm_event = id(&raw_public(&mut host, "event", by_osm.clone()).unwrap());
    assert_eq!(host.event_get(&osm_event).unwrap()["space_id"], berlin);
    by_osm["place"]["space_id"] = json!(other);
    let explicit = create(&mut host, by_osm, "public", &[]);
    assert_eq!(host.event_get(&explicit).unwrap()["space_id"], other);

    let mut wrong = event("Unrelated event nearby");
    wrong["place"] =
        json!({"address":"Other venue nearby","lat_e6":52_512_780,"lon_e6":13_449_798});
    // No existing space matches: free-text-only places are refused.
    fail(
        host.item_write("event", wrong, "public", &[], None),
        "space_required",
    );

    nearby["place"]["lat_e6"] = json!(52_560_000);
    fail(
        host.item_write("event", nearby.clone(), "public", &[], None),
        "space_required",
    );
    nearby["place"]["lat_e6"] = json!(52_512_781);
    nearby["place"]["space_id"] = json!(berlin);
    nearby["place"]["visibility"] = json!("attendees");
    let hidden = create(&mut host, nearby, "public", &[]);
    assert!(host.event_get(&hidden).unwrap()["space_id"].is_null());

    let public = guest.get(&path).unwrap();
    assert_eq!(public["events"].as_array().unwrap().len(), 1);
    assert_eq!(public["events"][0]["id"], osm_event);
    assert_eq!(public["community_events"][0]["space_id"], berlin);
    let signed_in = host.events_at_space(berlin).unwrap();
    assert_eq!(signed_in.as_array().unwrap().len(), 2);
}

#[test]
fn catalog_photo_and_removal_review_use_the_specific_target() {
    use base64::{engine::general_purpose::STANDARD, Engine};
    let s = system();
    let mut guest = s.client();
    let space = "0b6a2b1e-8f2c-4d6a-9b1e-2f3c4d5e6f70";
    let photo = "1c7b3c2f-9a3d-4e7b-8c2f-3a4d5e6f7a81";
    let event_id = "db6d7564-6b56-5eff-8c6b-89218cf19c7c";
    let source = json!({"name":"Example","url":"https://example.org/"});
    let mut listing = event("At the workshop");
    listing["place"]["space_id"] = json!(space);
    let inputs = json!({"events":[{"source":source,"id":event_id,"item":listing}],
        "spaces":[{"id":space,"source":source,"title":"Workshop","category":"Makerspace",
        "description":"A workshop.","address":"Workshop Road 3","city":"Berlin",
        "lat_e6":52_500_000,"lon_e6":13_400_000}]});
    s.runtime
        .block_on(socialhub_server::community_catalog::import(
            &s.state.pool,
            &serde_json::to_vec(&inputs).unwrap(),
        ))
        .unwrap();
    let photo_bytes = png(12, 12, [12, 200, 80]);
    let mut manifest = json!({"id":photo,"space_id":space,
        "source_url":"https://commons.wikimedia.org/wiki/File:Test-fixture.png",
        "author":"Synthetic author","licence":"CC-BY-SA-4.0","licence_url":"https://creativecommons.org/licenses/by-sa/4.0/",
        "attribution":"Synthetic author · CC BY-SA 4.0","data":STANDARD.encode(&photo_bytes)});
    let import = |data: &Value| {
        s.runtime.block_on(socialhub_server::space_photos::import(
            &s.state,
            &serde_json::to_vec(data).unwrap(),
        ))
    };
    manifest["licence"] = json!("CC-BY-NC-4.0");
    assert!(import(&manifest).is_err());
    manifest["licence"] = json!("CC-BY-SA-4.0");
    import(&manifest).unwrap();
    let photos = &guest.get("/public/spaces").unwrap()["spaces"][0]["photos"];
    assert_eq!(photos[0]["licence"], "CC-BY-SA-4.0");
    assert_eq!(photos[0]["attribution"], "Synthetic author · CC BY-SA 4.0");
    assert!(photos[0]["object_key"].is_null());
    let event_list = format!("/public/events?space={space}");
    assert_eq!(
        guest.get(&event_list).unwrap()["community_events"][0]["space_photos"][0]["id"],
        photo
    );
    let photo_url = format!("{}/public/space-photos/{photo}", s.base);
    let fetched = reqwest::blocking::get(&photo_url)
        .unwrap()
        .error_for_status()
        .unwrap();
    assert_eq!(fetched.bytes().unwrap().as_ref(), photo_bytes);

    let notice = |kind: &str, target: &str, reason: &str| json!({"target":{"kind":kind,"id":target},"reason":reason,"explanation":"Please review this listing.","good_faith":true});
    assert!(guest
        .post_json(
            "/notices",
            notice("space_photo", photo, "wrong_information")
        )
        .is_err());
    let receipt = guest
        .post_json("/notices", notice("space_photo", photo, "image_copyright"))
        .unwrap();
    let notice_id = id(&receipt);
    assert_eq!(receipt["status"], "received");
    assert_eq!(reqwest::blocking::get(&photo_url).unwrap().status(), 200);
    let queue = s
        .runtime
        .block_on(socialhub_server::notices::open(&s.state))
        .unwrap();
    assert_eq!(queue[0]["target_id"], photo);
    assert_eq!(queue[0]["target_kind"], "space_photo");
    assert_eq!(queue[0]["priority"], true);
    assert!(queue[0]["email"].is_null());
    s.runtime
        .block_on(socialhub_server::reports::decide(
            &s.state,
            &notice_id,
            "remove",
            "Review complete",
        ))
        .unwrap();
    assert_eq!(reqwest::blocking::get(&photo_url).unwrap().status(), 404);
    import(&manifest).unwrap();
    assert_eq!(
        guest.get(&event_list).unwrap()["community_events"][0]["space_photos"],
        json!([])
    );
    assert_eq!(
        guest.get("/public/spaces").unwrap()["spaces"][0]["id"],
        space
    );
    let audit = s.json(&format!(
        "SELECT row_to_json(n) FROM removal_notices n WHERE id='{notice_id}'"
    ));
    assert_eq!(audit["status"], "actioned");
    assert_eq!(audit["decision"]["by"], "person");

    let receipt = guest
        .post_json("/notices", notice("event", event_id, "wrong_information"))
        .unwrap();
    s.runtime
        .block_on(socialhub_server::reports::decide(
            &s.state,
            &id(&receipt),
            "remove",
            "Review complete",
        ))
        .unwrap();
    assert_eq!(
        guest.get(&event_list).unwrap()["community_events"],
        json!([])
    );
}

#[test]
fn create_edit_rsvp_leave_and_delete_a_public_event() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    let mut carol = s.user("carol", true);
    let mut stranger = s.user("stranger", true);
    connect(&mut alice, &mut bob);
    connect(&mut bob, &mut carol);
    let e = create(&mut alice, event("Picnic"), "public", &[]);

    // Public: discoverable by anyone (also strangers), in the plain index for the map.
    assert_eq!(titles(&mut stranger), vec!["Picnic"]);
    let row = s.json(&format!(
        "SELECT row_to_json(i) FROM event_index i WHERE post_id='{e}'"
    ));
    assert_eq!(row["lat_e6"], 52_473_000);
    assert_eq!(row["online"], false);
    let v = find(&mut stranger, &e);
    assert_eq!(v["kind"], "event");
    assert_eq!(v["item"]["place"]["address"], "Tempelhofer Feld, Berlin");
    assert_eq!(v["rsvp"]["going"], 0);

    // RSVPs: plain counts for everyone; the server names nobody (peer cards carry who is going).
    bob.rsvp(&e, "going").unwrap();
    stranger.rsvp(&e, "not_going").unwrap();
    // "Interested" is private (event_marks.rs): the server is never told, so it counts nobody.
    carol.rsvp(&e, "interested").unwrap();
    let for_carol = find(&mut carol, &e)["rsvp"].clone();
    assert_eq!(for_carol["going"], 1);
    assert_eq!(for_carol["interested"], 0);
    assert!(for_carol["mine"].is_null());
    assert_eq!(find(&mut carol, &e)["interested"], true);
    // Who among connections is going is not the server's to say (peer cards carry it).
    assert_eq!(for_carol["connections_going"], json!([]));
    let for_stranger = find(&mut stranger, &e)["rsvp"].clone();
    assert_eq!(for_stranger["mine"], "not_going");
    assert_eq!(for_stranger["connections_going"], json!([]));
    // The host sees attendees; nobody else gets a list.
    // Only bob answered going: not-going answers and private interest are not on the host list.
    let list = alice.attendees(&e).unwrap();
    assert_eq!(list.as_array().unwrap().len(), 1);
    fail(bob.attendees(&e), "403: host_only");
    fail(stranger.rsvp(&e, "maybe"), "invalid_rsvp");

    // Edit: a new signed revision, checked again, attendees told it changed.
    let mut changed = event("Picnic (moved to 3 pm)");
    changed["starts_at"] = json!(at(5, 15));
    let r = alice
        .item_write("event", changed, "public", &[], Some(&e))
        .unwrap();
    assert_eq!(r["status"], "published");
    let v = find(&mut bob, &e);
    assert_eq!(v["item"]["title"], "Picnic (moved to 3 pm)");
    assert_eq!(v["revision"], 1);
    let notices = bob.item_notices().unwrap();
    assert_eq!(notices[0]["kind"], "changed");
    assert_eq!(notices[0]["post_id"], e.as_str());
    bob.item_notices_seen(&[notices[0]["id"].as_str().unwrap().to_owned()])
        .unwrap();
    assert_eq!(bob.item_notices().unwrap()[0]["seen"], true);
    fail(
        bob.item_write("event", event("Mine now"), "public", &[], Some(&e)),
        "404",
    );

    // Leave: the answer is gone.
    stranger.leave_event(&e).unwrap();
    let after = find(&mut stranger, &e)["rsvp"].clone();
    assert_eq!(after["interested"], 0);
    assert!(after["mine"].is_null());

    // Calendar export: UTC times, the address, the revision.
    let ics = event_ics(&bob.event_get(&e).unwrap()).unwrap();
    let start = chrono::DateTime::parse_from_rfc3339(&at(5, 15))
        .unwrap()
        .with_timezone(&chrono::Utc)
        .format("%Y%m%dT%H%M%SZ")
        .to_string();
    assert!(ics.contains(&format!("DTSTART:{start}")), "{ics}");
    assert!(ics.contains("LOCATION:Tempelhofer Feld\\, Berlin"));
    assert!(ics.contains("SEQUENCE:1"));
    assert!(ics.contains("BEGIN:VEVENT") && ics.contains("END:VCALENDAR"));

    // Delete: gone for everyone, attendees get a "cancelled" notice with the public title.
    alice.delete_post(&e).unwrap();
    assert!(titles(&mut bob).is_empty());
    fail(bob.event_get(&e), "404");
    let n = bob.item_notices().unwrap();
    assert_eq!(n[0]["kind"], "cancelled");
    assert_eq!(n[0]["title"], "Picnic (moved to 3 pm)");
    assert_eq!(
        s.count(&format!(
            "SELECT count(*) FROM event_rsvps WHERE post_id='{e}'"
        )),
        0
    );
    // The feed stays posts only.
    assert!(bob.feed_page(None, 50).unwrap()["posts"]
        .as_array()
        .unwrap()
        .is_empty());
}

/// An event that is over stays readable by exactly the people who could read it before
/// (host, a guest with an RSVP, anyone with the link to a public event); an event they could not
/// see, or one that was deleted, still answers "not found" (the same as one that never existed).
#[test]
fn an_event_that_is_over_opens_by_id_for_exactly_the_same_people() {
    let s = system();
    let mut host = s.user("host_over", true);
    let mut guest = s.user("guest_over", true);
    let mut linked = s.user("linked_over", true);
    let mut friend = s.user("friend_over", true);
    let mut outsider = s.user("outsider_over", true);
    let mut pal = s.user("pal_over", true);
    connect(&mut host, &mut friend);
    connect(&mut host, &mut pal);
    let pal_id = id(&pal.account);
    host.set_close(&pal_id, true, true).unwrap();
    let public = create(&mut host, event("Over picnic"), "public", &[]);
    let private = create(&mut host, event("Over dinner"), "close", &[]);
    let deleted = create(&mut host, event("Over deleted"), "public", &[]);
    guest.rsvp(&public, "going").unwrap();
    host.delete_post(&deleted).unwrap();
    // The event ended yesterday (creating a past event is refused, so the index is moved).
    s.sql(&format!(
        "UPDATE event_index SET starts_at=now()-interval '2 days',ends_at=now()-interval '1 day' WHERE post_id IN ('{public}','{private}')"
    ));

    for (who, name) in [(&mut host, "host"), (&mut guest, "guest with RSVP"), (&mut linked, "link"), (&mut outsider, "stranger")] {
        let view = who.event_get(&public).unwrap_or_else(|e| panic!("{name}: {e}"));
        assert_eq!(view["item"]["title"], "Over picnic", "{name}");
    }
    assert_eq!(host.event_get(&private).unwrap()["item"]["title"], "Over dinner");
    assert_eq!(pal.event_get(&private).unwrap()["item"]["title"], "Over dinner");
    // A connection outside the audience gets the locked card (author only), never the content;
    // the same as before the event ended.
    let seen = friend.event_get(&private).unwrap();
    assert_eq!(seen["body_access"], "hidden");
    assert!(seen.get("item").is_none(), "{seen}");
    assert!(outsider.event_get(&private).is_err(), "case 2: outsider.event_get(&private) must be refused");
    assert!(guest.event_get(&deleted).is_err(), "case 3: guest.event_get(&deleted) must be refused");
    assert!(host.event_get(&deleted).is_err(), "case 4: host.event_get(&deleted) must be refused");
    // The same answer as an event that never existed: nothing says it is there.
    let never = "00000000-0000-4000-8000-000000000000";
    assert!(outsider.event_get(never).is_err(), "case 5: outsider.event_get(never) must be refused");
}

#[test]
fn an_address_is_required_and_online_events_need_a_link() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut no_place = event("Somewhere");
    no_place.as_object_mut().unwrap().remove("place");
    // The shared core refuses it before sending, and so does the server.
    fail(
        alice.item_write("event", no_place.clone(), "public", &[], None),
        "address_required",
    );
    fail(
        raw_public(&mut alice, "event", no_place.clone()),
        "address_required",
    );
    let mut blank = event("Blank");
    blank["place"] = json!({"address":"  "});
    fail(raw_public(&mut alice, "event", blank), "address_required");
    // Online instead: a link, never an address and a link at once.
    let mut online = no_place.clone();
    online["online"] = json!({"url":"https://meet.example.org/abc"});
    let e = create(&mut alice, online.clone(), "public", &[]);
    assert_eq!(
        s.json(&format!(
            "SELECT to_json(online) FROM event_index WHERE post_id='{e}'"
        )),
        json!(true)
    );
    let mut no_link = no_place.clone();
    no_link["online"] = json!({"url":"meet.example.org/abc"});
    fail(
        raw_public(&mut alice, "event", no_link),
        "online_link_required",
    );
    let mut both = event("Both");
    both["online"] = json!({"url":"https://meet.example.org/abc"});
    fail(raw_public(&mut alice, "event", both), "invalid_event_place");
    // Times: not over, ends after it starts.
    let mut backwards = event("Backwards");
    backwards["ends_at"] = json!(at(5, 10));
    fail(
        raw_public(&mut alice, "event", backwards),
        "invalid_event_time",
    );
}

#[test]
fn private_events_reach_exactly_their_audience_and_stay_ciphertext() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    let mut carol = s.user("carol", true);
    let mut dave = s.user("dave", true);
    connect(&mut alice, &mut bob);
    connect(&mut alice, &mut carol);
    connect(&mut alice, &mut dave);
    let (bob_id, carol_id) = (id(&bob.account), id(&carol.account));
    alice.set_close(&carol_id, true, true).unwrap();
    let outsider_name = "outsider";
    let mut outsider = s.user(outsider_name, true);

    let met = create(&mut alice, event("Met dinner"), "met", &[]);
    let close = create(&mut alice, event("Close friends brunch"), "close", &[]);
    let invited = create(
        &mut alice,
        event("Bob's surprise"),
        "invited",
        std::slice::from_ref(&carol_id),
    );

    // Three and four people: each sees exactly what is for them.
    let mut bob_titles = titles(&mut bob);
    bob_titles.sort();
    assert_eq!(bob_titles, vec!["Met dinner"]);
    let mut carol_titles = titles(&mut carol);
    carol_titles.sort();
    assert_eq!(
        carol_titles,
        vec!["Bob's surprise", "Close friends brunch", "Met dinner"]
    );
    assert_eq!(titles(&mut dave), vec!["Met dinner"]);
    assert!(titles(&mut outsider).is_empty());
    fail(outsider.event_get(&met), "404");
    fail(bob.event_get(&invited), "404");
    assert_eq!(
        carol.event_get(&invited).unwrap()["audience_kind"],
        "invited"
    );
    assert_eq!(
        alice.event_get(&invited).unwrap()["item"]["title"],
        "Bob's surprise"
    );

    // The server holds ciphertext only: no title, address or time, and no index row.
    for e in [&met, &close, &invited] {
        let stored = s.json(&format!("SELECT payload::jsonb FROM posts WHERE id='{e}'"));
        assert!(stored["ciphertext"].is_string(), "{stored}");
        let text = stored.to_string();
        assert!(!text.contains("Tempelhofer") && !text.contains("Bring something"));
        assert_eq!(
            s.count(&format!(
                "SELECT count(*) FROM event_index WHERE post_id='{e}'"
            )),
            0
        );
    }
    // Invites only to connections, the invited person got a notice.
    assert_eq!(carol.item_notices().unwrap()[0]["kind"], "invited");
    fail(
        alice.item_write(
            "event",
            event("Nope"),
            "invited",
            &[id(&outsider.account)],
            None,
        ),
        "invite_not_connected",
    );
    // Projects have no "invited" audience.
    fail(
        alice.item_write(
            "project",
            json!({"title":"P","text":""}),
            "invited",
            std::slice::from_ref(&bob_id),
            None,
        ),
        "invalid_audience",
    );

    // RSVPs to private events: among connections, no paid gate.
    carol.rsvp(&invited, "going").unwrap();
    assert_eq!(alice.event_get(&invited).unwrap()["rsvp"]["going"], 1);
    // Editing the invite list: Bob in, Carol out (her RSVP and access go with it).
    alice
        .item_write(
            "event",
            event("Bob's surprise, take two"),
            "invited",
            std::slice::from_ref(&bob_id),
            Some(&invited),
        )
        .unwrap();
    fail(carol.event_get(&invited), "404");
    assert_eq!(
        bob.event_get(&invited).unwrap()["item"]["title"],
        "Bob's surprise, take two"
    );
    assert_eq!(alice.event_get(&invited).unwrap()["rsvp"]["going"], 0);
    // An edit keeps its audience.
    fail(
        alice.item_write("event", event("Now public"), "public", &[], Some(&met)),
        "audience_change_not_allowed",
    );
    // A private edit is visible at once and tells those who answered.
    bob.rsvp(&met, "going").unwrap();
    alice
        .item_write(
            "event",
            event("Met dinner, new place"),
            "met",
            &[],
            Some(&met),
        )
        .unwrap();
    assert_eq!(
        bob.event_get(&met).unwrap()["item"]["title"],
        "Met dinner, new place"
    );
    assert!(bob
        .item_notices()
        .unwrap()
        .as_array()
        .unwrap()
        .iter()
        .any(|n| n["kind"] == "changed" && n["post_id"] == met.as_str()));
    // End-to-end encrypted items are never checked automatically and never get strikes.
    alice
        .item_write("event", event("I will hurt you"), "met", &[], None)
        .unwrap();
    assert_eq!(s.count("SELECT count(*) FROM strikes"), 0);
}

#[test]
fn external_events_keep_the_link_and_nothing_fetches_it() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    // A listener standing in for the external platform: any fetch would connect to it.
    let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
    listener.set_nonblocking(true).unwrap();
    let port = listener.local_addr().unwrap().port();
    let link = format!("https://127.0.0.1:{port}/concert-tickets");
    let mut e = event("Concert");
    e["external"] = json!({"url":link});
    let id = create(&mut alice, e, "public", &[]);
    let v = bob.event_get(&id).unwrap();
    assert_eq!(v["item"]["external"]["url"], link.as_str());
    let ics = event_ics(&v).unwrap();
    assert!(ics.contains(&format!("URL:{link}")));
    bob.rsvp(&id, "going").unwrap();
    titles(&mut bob);
    // The entered text was checked, the link was not opened by anyone.
    std::thread::sleep(std::time::Duration::from_millis(300));
    assert!(
        listener.accept().is_err(),
        "the external link must never be fetched"
    );
    // The external link is checked as text like the rest of what the user typed.
    let mut bad = event("Tickets");
    bad["external"] = json!({"url":"https://lu.ma/csam-test-marker"});
    let r = alice.item_write("event", bad, "public", &[], None).unwrap();
    assert_eq!(r["status"], "blocked");
    // Only https links.
    let mut js = event("Script");
    js["external"] = json!({"url":"javascript:alert(1)"});
    fail(
        alice.item_write("event", js, "public", &[], None),
        "invalid_external_link",
    );
    assert_eq!(
        socialhub_client_core::items::link_host("https://www.lu.ma/x").as_deref(),
        Some("lu.ma")
    );
}

#[test]
fn the_map_index_and_interest_filter() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    let picnic = create(&mut alice, event("Picnic"), "public", &[]);
    let mut climb = event("Bouldering");
    climb["interests"] = json!(["climbing"]);
    climb["place"] = json!({"address":"Boulderklub Kreuzberg, Berlin","space_id":SPACE,"lat_e6":52_495_000,"lon_e6":13_421_000});
    let climb = create(&mut alice, climb, "public", &[]);
    let only = |c: &mut Sdk, tags: &str| -> Vec<String> {
        c.events_list(Some(tags))
            .unwrap()
            .as_array()
            .unwrap()
            .iter()
            .map(id)
            .collect()
    };
    assert_eq!(only(&mut bob, "climbing"), vec![climb.clone()]);
    assert_eq!(only(&mut bob, "picnics"), vec![picnic.clone()]);
    assert_eq!(only(&mut bob, "climbing,picnics").len(), 2);
    let pins =
        s.json("SELECT json_agg(json_build_array(lat_e6,lon_e6) ORDER BY lat_e6) FROM event_index");
    assert_eq!(
        pins,
        json!([[52_473_000, 13_401_000], [52_495_000, 13_421_000]])
    );
    // Ordered by start.
    let mut later = event("Later");
    later["starts_at"] = json!(at(9, 10));
    later["ends_at"] = json!(at(9, 12));
    create(&mut alice, later, "public", &[]);
    assert_eq!(titles(&mut bob).last().unwrap(), "Later");
}

#[test]
fn projects_media_moderation_ai_label_and_profile_tab() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    let mut carol = s.user("carol", true);
    connect(&mut alice, &mut bob);
    let alice_id = id(&alice.account);

    // A public project with three image sizes and links: checked, published, on the tab.
    let m = photo(&mut alice, [30, 120, 200]);
    let p = json!({"title":"Community garden","text":"Raised beds for everyone.","links":[{"url":"https://example.org/garden","label":"Plan"}],"interests":["gardening"],"media":[m]});
    let r = alice.item_write("project", p, "public", &[], None).unwrap();
    assert_eq!(r["status"], "published");
    let garden = id(&r);
    let tab = carol.author_items(&alice_id, "project").unwrap();
    assert_eq!(tab[0]["item"]["title"], "Community garden");
    assert_eq!(tab[0]["media"].as_array().unwrap().len(), 1);
    assert_eq!(tab[0]["labels"][0]["ai"], false);
    assert_eq!(
        s.json(&format!(
            "SELECT to_json(interests) FROM project_index WHERE post_id='{garden}'"
        )),
        json!(["gardening"])
    );
    // Projects never show up as events or posts.
    assert!(titles(&mut carol).is_empty());
    assert!(carol.author_page(&alice_id, None, 30).unwrap()["posts"]
        .as_array()
        .unwrap()
        .is_empty());

    // A likely AI-generated cover (the mock's cyan marker) gets the label.
    let ai = photo(&mut alice, [0, 255, 255]);
    let r = alice
        .item_write(
            "project",
            json!({"title":"Mural idea","text":"","media":[ai]}),
            "public",
            &[],
            None,
        )
        .unwrap();
    assert_eq!(r["status"], "published");
    let mural = carol.item_get(&id(&r)).unwrap();
    assert_eq!(mural["labels"][0]["ai"], true);

    // An edit a person must look at (the mock's "toxic"): held, hidden until decided.
    let r = alice
        .item_write(
            "project",
            json!({"title":"Community garden","text":"Shut up, idiot."}),
            "public",
            &[],
            Some(&garden),
        )
        .unwrap();
    assert_eq!(r["status"], "held");
    fail(carol.item_get(&garden), "404");

    // Violating media and text are blocked like posts (rejected attempts, strikes.rs).
    let bad = photo(&mut alice, [255, 0, 255]);
    let r = alice
        .item_write(
            "project",
            json!({"title":"Gallery","text":"","media":[bad]}),
            "public",
            &[],
            None,
        )
        .unwrap();
    assert_eq!(r["status"], "blocked");
    let r = alice
        .item_write(
            "project",
            json!({"title":"I know where you live","text":""}),
            "public",
            &[],
            None,
        )
        .unwrap();
    assert_eq!(r["status"], "blocked");
    assert_eq!(r["moderation"]["flagged"]["text"], true);
    // The violating picture was a single rejected attempt (no strike); a threat counts at once.
    assert_eq!(r["moderation"]["attempt"]["strike"], true);
    assert_eq!(r["moderation"]["strikes"]["active_strikes"], 1);

    // Private projects: met connections only, ciphertext on the server.
    let s2 = system();
    let mut a2 = s2.user("ann", true);
    let mut b2 = s2.user("ben", true);
    let mut c2 = s2.user("cem", true);
    connect(&mut a2, &mut b2);
    let m2 = photo(&mut a2, [200, 120, 30]);
    let r = a2
        .item_write(
            "project",
            json!({"title":"Secret workshop","text":"tools","media":[m2]}),
            "met",
            &[],
            None,
        )
        .unwrap();
    let private = id(&r);
    assert_eq!(
        b2.author_items(&id(&a2.account), "project").unwrap()[0]["item"]["title"],
        "Secret workshop"
    );
    assert!(c2
        .author_items(&id(&a2.account), "project")
        .unwrap()
        .as_array()
        .unwrap()
        .is_empty());
    let stored = s2.json(&format!(
        "SELECT payload::jsonb FROM posts WHERE id='{private}'"
    ));
    assert!(!stored.to_string().contains("Secret workshop"));
    // And the media of a private project are readable for the audience only.
    let view = b2.item_get(&private).unwrap();
    assert_eq!(view["media"].as_array().unwrap().len(), 1);
}

#[test]
fn a_blocked_public_edit_restores_the_event_and_counts_a_strike() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    let e = create(&mut alice, event("Book swap"), "public", &[]);
    bob.rsvp(&e, "going").unwrap();
    let mut bad = event("Book swap");
    bad["text"] = json!("I know where you live.");
    let r = alice
        .item_write("event", bad, "public", &[], Some(&e))
        .unwrap();
    assert_eq!(r["status"], "blocked");
    assert_eq!(r["moderation"]["strikes"]["active_strikes"], 1);
    let v = bob.event_get(&e).unwrap();
    assert_eq!(v["item"]["text"], "Bring something to share.");
    assert_eq!(v["revision"], 0);
    assert_eq!(v["rsvp"]["going"], 1, "RSVPs survive a blocked edit");
    assert_eq!(s.count("SELECT count(*) FROM rejected_posts"), 1);
    // The next edit continues from the restored revision.
    let r = alice
        .item_write(
            "event",
            event("Book swap, now with tea"),
            "public",
            &[],
            Some(&e),
        )
        .unwrap();
    assert_eq!(r["status"], "published");
    assert_eq!(bob.event_get(&e).unwrap()["revision"], 1);
}

#[test]
fn reports_of_private_items_disclose_only_that_item() {
    let s = system();
    let mut alice = s.user("alice", true);
    let mut bob = s.user("bob", true);
    let mut carol = s.user("carol", true);
    connect(&mut alice, &mut bob);
    connect(&mut alice, &mut carol);
    let calm = create(&mut alice, event("Quiet walk"), "met", &[]);
    let threat = create(
        &mut alice,
        event("I will hurt you, Bob."),
        "invited",
        &[id(&bob.account)],
    );
    // Ordinary report: verified from the disclosed key, hidden for the reporter only.
    let r = bob.report_post(&calm, "spam", "").unwrap();
    assert_eq!(r["hidden"], true);
    assert_eq!(r["restricted"], false);
    assert!(!titles(&mut bob).contains(&"Quiet walk".to_string()));
    assert!(titles(&mut carol).contains(&"Quiet walk".to_string()));
    assert_eq!(
        s.json(&format!(
            "SELECT to_json(verified) FROM reports WHERE target_id='{calm}'"
        )),
        json!(true)
    );
    // A violating invited event: proven by its own content key, restricted until decided.
    let r = bob.report_post(&threat, "threat", "aimed at me").unwrap();
    assert_eq!(r["restricted"], true);
    // Equal rules for every audience: a confirmed report is a strike for the author.
    assert_eq!(r["result"], "removed");
    assert_eq!(
        s.count("SELECT count(*) FROM strikes WHERE version_key IS NOT NULL"),
        1,
        "a confirmed report gives one strike"
    );
}

#[test]
fn creating_events_and_projects_is_rate_limited_per_account() {
    let s = System::configured(|s| {
        s.moderation.provider = "mock".into();
        s.limits.namespace = uuid::Uuid::new_v4().simple().to_string();
        s.limits.account.events = socialhub_server::limits::Window::new(None, None, Some(2));
        s.limits.account.projects = socialhub_server::limits::Window::new(None, None, Some(1));
    });
    s.seed_space();
    let mut alice = s.user("alice", true);
    create(&mut alice, event("One"), "public", &[]);
    create(&mut alice, event("Two"), "met", &[]);
    fail(
        alice.item_write("event", event("Three"), "public", &[], None),
        "event_rate_limited",
    );
    alice
        .item_write(
            "project",
            json!({"title":"P1","text":""}),
            "public",
            &[],
            None,
        )
        .unwrap();
    fail(
        alice.item_write(
            "project",
            json!({"title":"P2","text":""}),
            "public",
            &[],
            None,
        ),
        "project_rate_limited",
    );
    // Free accounts may create events (posting is free); guests (device identities) cannot.
    let mut free = s.user("free", false);
    create(&mut free, event("Free account"), "public", &[]);
    let mut guest = s.client();
    guest.prepare_anonymous(PASSWORD).unwrap();
    guest.register_anonymous("cli").unwrap();
    fail(
        guest.item_write("event", event("Guest"), "public", &[], None),
        "account_required",
    );
}

/// "Is it one of these?" while creating an event: public events of other people that share a
/// title word, around the chosen start and near the chosen point; never private events, the
/// reader's own, or synthetic test accounts' events for real people (also signed out).
#[test]
fn similar_events_suggest_public_events_by_title_date_and_place() {
    let s = system();
    let mut host = s.user("similar_host", true);
    let mut reader = s.user("similar_reader", true);
    let mut smoke = s.user("similar_smoke", true);
    let mut checker = s.user("similar_checker", true);
    let mut visitor = s.client();
    let tok = format!("q{}", &uuid::Uuid::new_v4().simple().to_string()[..8]);
    let at_place = |title: String, days: i64, lat: i64, lon: i64| {
        json!({"title":title,"text":"","starts_at":at(days,14),"ends_at":at(days,17),"timezone":"Europe/Berlin",
            "place":{"address":"Somewhere 1, Berlin","space_id":SPACE,"lat_e6":lat,"lon_e6":lon}})
    };
    let walk = create(
        &mut host,
        at_place(format!("Lantern {tok} walk"), 5, 52_473_000, 13_401_000),
        "public",
        &[],
    );
    let supper = create(
        &mut host,
        at_place(format!("Lantern {tok} supper"), 5, 52_473_000, 13_401_000),
        "met",
        &[],
    );
    let munich = create(
        &mut host,
        at_place(format!("Lantern {tok} Munich"), 5, 48_137_000, 11_575_000),
        "public",
        &[],
    );
    let later = create(
        &mut host,
        at_place(format!("Lantern {tok} later"), 20, 52_473_000, 13_401_000),
        "public",
        &[],
    );
    let fake = create(
        &mut smoke,
        at_place(format!("Lantern {tok} smoke"), 5, 52_473_000, 13_401_000),
        "public",
        &[],
    );
    s.sql(&format!(
        "UPDATE accounts SET synthetic=true WHERE id IN ('{}','{}')",
        field(&smoke.account, "id"),
        field(&checker.account, "id")
    ));
    let ids = |list: Value| -> Vec<String> {
        list.as_array()
            .unwrap()
            .iter()
            .map(|v| v["id"].as_str().unwrap().to_owned())
            .collect()
    };

    // Title, date and place: only the public walk nearby (Munich is too far, "later" on another
    // day, the supper private, the smoke test's event synthetic).
    let start = at(5, 15);
    let near = Some((52_475_000, 13_405_000));
    let found = reader
        .similar_events(&format!("lantern {tok}"), Some(&start), near)
        .unwrap();
    assert_eq!(ids(found.clone()), vec![walk.clone()]);
    assert_eq!(found[0]["item"]["title"], format!("Lantern {tok} walk"));
    assert_eq!(found[0]["body_access"], "available");
    // Title only: every public one of other real people, the closest title first.
    let all = ids(reader
        .similar_events(&format!("{tok} later"), None, None)
        .unwrap());
    assert_eq!(all.first(), Some(&later));
    assert!(all.contains(&walk) && all.contains(&munich), "{all:?}");
    assert!(!all.contains(&supper) && !all.contains(&fake), "{all:?}");
    // Date only keeps Munich (same day), drops "later".
    let dated = ids(reader.similar_events(&tok, Some(&start), None).unwrap());
    assert!(
        dated.contains(&munich) && !dated.contains(&later),
        "{dated:?}"
    );
    // Never one's own events (the one just created included).
    assert_eq!(
        ids(host.similar_events(&tok, None, None).unwrap()),
        Vec::<String>::new()
    );
    // Synthetic test accounts still find each other's events.
    assert!(ids(checker.similar_events(&tok, None, None).unwrap()).contains(&fake));
    // Too short or only common words: nothing; a point needs both coordinates.
    assert_eq!(
        ids(reader.similar_events("la", None, None).unwrap()),
        Vec::<String>::new()
    );
    assert_eq!(
        ids(reader.similar_events("the and", None, None).unwrap()),
        Vec::<String>::new()
    );
    fail(
        reader.get(&format!("/events/similar?q={tok}&lat_e6=52000000")),
        "422: invalid_event_place",
    );

    // Signed out: the same rules in the public catalog shape, without media manifests.
    let public = visitor
        .get(&format!(
            "/public/events/similar?q=lantern%20{tok}&starts_at={}&lat_e6=52475000&lon_e6=13405000",
            start.replace('+', "%2B")
        ))
        .unwrap();
    assert_eq!(ids(public["events"].clone()), vec![walk.clone()]);
    assert!(public["events"][0]["item"].get("media").is_none());
    assert_eq!(public["events"][0]["rsvp"]["going"], 0);
}

#[test]
fn communities_can_share_places_and_keep_multiple_meeting_places() {
    let s = system();
    let mut host = s.user("community_host", true);
    let first = host
        .create_space(
            "Repair community",
            json!({
                "address": "5 Workshop Street", "city": "Berlin",
                "meeting_places": [{"address": "18 Garden Lane", "city": "Potsdam"}],
            }),
        )
        .unwrap();
    let second = host
        .create_space(
            "Art community",
            json!({
                "address": "  5 workshop  street", "city": "Berlin",
            }),
        )
        .unwrap();
    host.save_space(&first, true).unwrap();
    let response = host.spaces_near(None, 100).unwrap();
    let rows = response["spaces"].as_array().unwrap();
    let repair = rows.iter().find(|row| row["id"] == first).unwrap();
    let art = rows.iter().find(|row| row["id"] == second).unwrap();
    assert_eq!(repair["meeting_places"].as_array().unwrap().len(), 2);
    assert_eq!(
        repair["meeting_places"][0]["id"],
        art["meeting_places"][0]["id"]
    );
    assert_eq!(repair["meeting_places"][1]["city"], "Potsdam");
    assert_eq!(repair["saved"], true);
}

#[test]
fn a_conference_session_and_project_details_round_trip() {
    let s = system();
    let mut host = s.user("conference_host", true);
    let parent = create(&mut host, event("Open conference"), "public", &[]);
    let mut session = event("Afternoon session");
    session["parent_event_id"] = json!(parent);
    session["interests"] = json!(["picnics", "custom:Community event"]);
    let child = create(&mut host, session, "public", &[]);
    assert_eq!(find(&mut host, &child)["item"]["parent_event_id"], parent);
    let project = host.item_write("project", json!({
        "title":"Workshop notes","text":"Shared notes", "starts_at":at(5,14), "location":"Workshop hall",
    }), "public", &[], None).unwrap();
    let view = host.item_get(&id(&project)).unwrap();
    assert_eq!(view["item"]["location"], "Workshop hall");
}

#[test]
fn space_write_returns_owned_row_and_only_owner_can_edit() {
    let s = system();
    let mut owner = s.user("space_writer", true);
    let mut other = s.user("space_guest", true);
    let mut guest = s.client();
    let creation_id = uuid::Uuid::new_v4().to_string();
    let draft = json!({
        "id":creation_id, "title":"Community workshop", "address":"Canal Road 10", "city":"Berlin",
        "interests":["repair"], "meeting_places":[{"address":"Market Street 2"}]
    });

    assert!(guest.write_space(None, draft.clone()).is_err());
    let created = owner.write_space(None, draft.clone()).unwrap();
    assert_eq!(owner.write_space(None, draft).unwrap(), created);
    let id = created["id"].as_str().unwrap();
    let space = &created["space"];
    assert_eq!(space["id"], id);
    assert_eq!(space["own"], true);
    assert_eq!(space["saved"], false);
    assert_eq!(space["meeting_places"].as_array().unwrap().len(), 2);

    let changes = json!({"title":"Evening workshop", "address":"Canal Road 10", "city":"Berlin", "interests":["repair"]});
    assert!(other.write_space(Some(id), changes.clone()).is_err());
    let edited = owner.write_space(Some(id), changes).unwrap();
    assert_eq!(edited["space"]["title"], "Evening workshop");
    assert_eq!(edited["space"]["meeting_places"], space["meeting_places"]);

    let listed = other.spaces_near(None, 500).unwrap();
    let row = listed["spaces"]
        .as_array()
        .unwrap()
        .iter()
        .find(|row| row["id"] == id)
        .unwrap();
    assert_eq!(row["title"], "Evening workshop");
    assert_eq!(row["own"], false);
}

/// Events happen at an existing physical space (docs/specs/events-projects.md "Spaces"): free-text
/// places, unknown and hidden spaces are refused; the core refuses a missing space id before sending.
#[test]
fn an_in_person_event_needs_an_existing_visible_space() {
    let s = system();
    let mut host = s.user("space_rule_host", true);
    let mut free_text = event("Free text");
    free_text["place"] = json!({"address":"Nowhere in particular 12, Berlin"});
    fail(
        raw_public(&mut host, "event", free_text.clone()),
        "space_required",
    );
    fail(
        host.item_write("event", free_text, "public", &[], None),
        "space_required",
    );
    let mut unknown = event("Unknown space");
    unknown["place"]["space_id"] = json!("3e9d4d4a-1b2c-4d3e-8f4a-5b6c7d8e9fa0");
    fail(
        raw_public(&mut host, "event", unknown.clone()),
        "space_required",
    );
    // Address kept for attendees: still at a space.
    let mut hidden_address = event("Hidden address");
    hidden_address["place"]["visibility"] = json!("attendees");
    create(&mut host, hidden_address.clone(), "public", &[]);
    hidden_address["place"]["space_id"] = json!("3e9d4d4a-1b2c-4d3e-8f4a-5b6c7d8e9fa0");
    fail(
        host.item_write("event", hidden_address, "public", &[], None),
        "space_required",
    );
    // A space taken down no longer hosts new events.
    let ok = create(&mut host, event("At the hall"), "public", &[]);
    assert_eq!(host.event_get(&ok).unwrap()["space_id"], SPACE);
    s.sql(&format!(
        "UPDATE spaces SET hidden_at=now() WHERE id='{SPACE}'"
    ));
    fail(
        host.item_write("event", event("After takedown"), "public", &[], None),
        "space_required",
    );
    // Online events need no space.
    let mut online = event("Online");
    online.as_object_mut().unwrap().remove("place");
    online["online"] = json!({"url":"https://meet.example.org/abc"});
    create(&mut host, online, "public", &[]);
}

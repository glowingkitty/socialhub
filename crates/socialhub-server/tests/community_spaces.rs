mod common;

use common::*;
use serde_json::json;
use socialhub_client_core::uid;

#[test]
fn a_space_lists_its_communities_without_exposing_membership() {
    let s = System::new();
    let mut owner = s.user("owner", true);
    let workshop = uid();
    let studio = uid();
    for (space, title) in [(&workshop, "Workshop"), (&studio, "Studio")] {
        owner
            .post_json("/spaces", json!({"id":space,"title":title}))
            .unwrap();
    }
    let repairs = uid();
    let textiles = uid();
    owner
        .post_json(
            "/communities",
            json!({"id":repairs,"title":"Repairs","space_id":workshop}),
        )
        .unwrap();
    owner
        .post_json(
            "/communities",
            json!({"id":textiles,"title":"Textiles","space_ids":[workshop,studio]}),
        )
        .unwrap();
    let mut visitor = s.client();
    assert_eq!(
        visitor
            .get(&format!("/public/spaces/{workshop}/communities"))
            .unwrap(),
        json!({
            "communities":[{"id":repairs,"title":"Repairs","description":"","official":true},{"id":textiles,"title":"Textiles","description":"","official":false}]
        })
    );
    assert_eq!(
        visitor
            .get(&format!("/public/spaces/{studio}/communities"))
            .unwrap(),
        json!({
            "communities":[{"id":textiles,"title":"Textiles","description":"","official":false}]
        })
    );
    fail(
        visitor.get(&format!("/public/spaces/{}/communities", uid())),
        "404",
    );
}

#[test]
fn the_space_owner_controls_listing_a_visiting_community() {
    let s = System::new();
    let mut owner = s.user("host", true);
    let mut visitor = s.user("visitor", true);
    let space = uid();
    owner
        .post_json("/spaces", json!({"id":space,"title":"Workshop"}))
        .unwrap();
    let community = uid();
    visitor
        .post_json(
            "/communities",
            json!({
                "id":community,"title":"Open Hardware","space_id":space,
                "description":"  Building together  ","join_mode":"approval"
            }),
        )
        .unwrap();
    let public = format!("/public/spaces/{space}/communities");
    assert_eq!(visitor.get(&public).unwrap(), json!({"communities":[]}));
    let private = format!("/spaces/{space}/community-links");
    fail(visitor.get(&private), "space_owner_required");
    assert_eq!(
        owner.get(&private).unwrap()["communities"][0]["approved"],
        false
    );
    let approve = format!("{private}/{community}/approve");
    fail(
        visitor.post_json(&approve, json!({})),
        "space_owner_required",
    );
    owner.post_json(&approve, json!({})).unwrap();
    assert_eq!(
        visitor.get(&public).unwrap()["communities"][0],
        json!({
            "id":community,"title":"Open Hardware","description":"Building together","official":false
        })
    );
    assert_eq!(
        visitor.community(&community).unwrap()["join_mode"],
        "approval"
    );
    owner
        .call(
            "DELETE",
            &format!("/communities/{community}/spaces/{space}"),
            None,
            Default::default(),
        )
        .unwrap();
    assert_eq!(visitor.get(&public).unwrap(), json!({"communities":[]}));
    let details = json!({"title":"Workshop updated","category":"Workshop","description":"",
                         "address":"Updated address","city":"Berlin","hours":"Sundays"});
    fail(
        visitor.call(
            "PATCH",
            &format!("/spaces/{space}"),
            Some(details.clone()),
            Default::default(),
        ),
        "space_owner_required",
    );
    owner
        .call(
            "PATCH",
            &format!("/spaces/{space}"),
            Some(details),
            Default::default(),
        )
        .unwrap();
    let places = owner.get("/spaces").unwrap();
    let owned = places["spaces"]
        .as_array()
        .unwrap()
        .iter()
        .find(|row| row["id"] == space)
        .unwrap();
    assert_eq!(owned["title"], "Workshop updated");
    assert_eq!(owned["owned"], true);
    assert!(visitor.community(&community).is_ok());
}

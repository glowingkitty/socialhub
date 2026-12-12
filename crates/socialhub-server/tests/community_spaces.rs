mod common;

use common::*;
use serde_json::json;
use socialhub_client_core::uid;

#[test]
fn a_space_lists_its_communities_without_exposing_membership() {
    let s = System::new();
    let mut owner = s.user("owner", true);
    let owner_id = id(&owner.account);
    let workshop = uid();
    let studio = uid();
    for (space, title) in [(&workshop, "Workshop"), (&studio, "Studio")] {
        owner
            .post_json("/spaces", json!({"id":space,"title":title}))
            .unwrap();
    }
    let repairs = uid();
    let textiles = uid();
    s.sql(&format!(
        "INSERT INTO communities (id,title,owner_id) VALUES
         ('{repairs}','Repairs','{owner_id}'), ('{textiles}','Textiles','{owner_id}');
         INSERT INTO community_spaces (community_id,space_id) VALUES
         ('{repairs}','{workshop}'), ('{textiles}','{workshop}'), ('{textiles}','{studio}');"
    ));
    let mut visitor = s.client();
    assert_eq!(
        visitor
            .get(&format!("/public/spaces/{workshop}/communities"))
            .unwrap(),
        json!({
            "communities":[{"id":repairs,"title":"Repairs"},{"id":textiles,"title":"Textiles"}]
        })
    );
    assert_eq!(
        visitor
            .get(&format!("/public/spaces/{studio}/communities"))
            .unwrap(),
        json!({
            "communities":[{"id":textiles,"title":"Textiles"}]
        })
    );
    fail(
        visitor.get(&format!("/public/spaces/{}/communities", uid())),
        "404",
    );
}

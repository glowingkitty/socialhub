//! Public places and gatherings: Spaces (makerspaces, gardens, cafés) and Events. Both are
//! public on the server, so these are plain authenticated calls; the shapes are what every
//! client renders.
use crate::{uid, Client, Transport};
use anyhow::{ensure, Result};
use serde_json::{json, Value};
use std::collections::BTreeMap;

impl<T: Transport> Client<T> {
    /// `[{id, title, category, description, address, hours, city, latitude, longitude, saves,
    /// saved}]`, newest first; `city` filters case-insensitively.
    pub fn spaces(&mut self, city: Option<&str>) -> Result<Value> {
        let mut q = BTreeMap::new();
        if let Some(c) = city {
            q.insert("city".to_string(), c.to_string());
        }
        Ok(self.call("GET", "/spaces", None, q)?["spaces"].take())
    }
    /// The spaces listing (`{"spaces": [...]}`), nearest first around `near` (lat, lon) when
    /// given: open directories list thousands of places, so readers get the closest ones.
    pub fn spaces_near(&mut self, near: Option<(f64, f64)>, limit: u32) -> Result<Value> {
        let mut q = BTreeMap::new();
        q.insert("limit".to_string(), limit.clamp(1, 500).to_string());
        if let Some((lat, lon)) = near {
            q.insert("lat".to_string(), format!("{lat:.5}"));
            q.insert("lon".to_string(), format!("{lon:.5}"));
        }
        self.call("GET", "/spaces", None, q)
    }
    pub fn save_space(&mut self, space_id: &str, save: bool) -> Result<Value> {
        let path = format!("/spaces/{space_id}/save");
        if save {
            self.post_json(&path, json!({}))
        } else {
            self.call("DELETE", &path, None, BTreeMap::new())
        }
    }
    /// Create a space: `fields` may hold category, description, address, hours, city, lat_e6,
    /// lon_e6. Returns its id.
    pub fn create_space(&mut self, title: &str, mut fields: Value) -> Result<String> {
        fields["title"] = json!(title);
        Ok(self.write_space(None, fields)?["id"]
            .as_str()
            .ok_or_else(|| anyhow::anyhow!("invalid_space_response"))?
            .to_owned())
    }

    /// The server returns the saved record so clients can show it without fetching the catalog.
    pub fn write_space(&mut self, id: Option<&str>, mut fields: Value) -> Result<Value> {
        ensure!(
            fields["title"]
                .as_str()
                .is_some_and(|title| !title.trim().is_empty()),
            "title_required"
        );
        if let Some(id) = id {
            ensure!(
                !id.is_empty()
                    && id
                        .bytes()
                        .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_'),
                "invalid_id"
            );
            self.call(
                "PATCH",
                &format!("/spaces/{id}"),
                Some(fields),
                BTreeMap::new(),
            )
        } else {
            fields["id"] = json!(uid());
            self.post_json("/spaces", fields)
        }
    }

    /// Upcoming events in the flat shape older clients (TUI) read: `[{id, title, description,
    /// starts_at, ends_at, external_url, venue, lat_e6, lon_e6, joined, going_count}]`.
    pub fn events(&mut self) -> Result<Value> {
        let views = self.events_list(None)?;
        Ok(json!(views
            .as_array()
            .into_iter()
            .flatten()
            .filter(|v| v["body_access"] == "available")
            .map(|v| {
                let e = &v["item"];
                json!({"id":v["id"],"title":e["title"],"description":e["text"],"starts_at":e["starts_at"],"ends_at":e["ends_at"],"external_url":e["external"]["url"],"venue":e["place"]["address"],"lat_e6":e["place"]["lat_e6"],"lon_e6":e["place"]["lon_e6"],"joined":v["rsvp"]["mine"]=="going","going_count":v["rsvp"]["going"]})
            })
            .collect::<Vec<_>>()))
    }
    pub fn join_event(&mut self, event_id: &str) -> Result<Value> {
        self.rsvp(event_id, "going")
    }
}

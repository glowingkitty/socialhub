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
        ensure!(!title.trim().is_empty(), "title_required");
        let id = uid();
        fields["id"] = json!(id);
        fields["title"] = json!(title);
        self.post_json("/spaces", fields)?;
        Ok(id)
    }
    /// Upcoming public events: `[{id, title, description, starts_at, ends_at, external_url}]`.
    pub fn events(&mut self) -> Result<Value> {
        Ok(self.get("/events")?["events"].take())
    }
    pub fn join_event(&mut self, event_id: &str) -> Result<Value> {
        self.post_json(&format!("/events/{event_id}/join"), json!({}))
    }
}

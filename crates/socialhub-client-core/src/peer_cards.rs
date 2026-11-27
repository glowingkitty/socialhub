//! End-to-end encrypted peer cards: the name a person chose, sealed to each peer's receiving
//! key and signed (docs/specs/rate-limits.md "Peer cards"). Guests have no server username, so
//! this is how two people who met in person see each other's names; the server only relays
//! the sealed packets between people with a pending request or an active connection.
use crate::{crypto, decoded, encoded, purpose, text, verify_packet, Client, Transport};
use anyhow::{ensure, Context, Result};
use serde_json::{json, Map, Value};
use std::collections::BTreeSet;

/// The server's username rule: 3–40 characters, starting with a–z, then a–z, 0–9 or `_`.
/// Local guest names follow it too but need not be unique.
pub fn valid_username(name: &str) -> bool {
    (3..=40).contains(&name.len())
        && name.as_bytes()[0].is_ascii_lowercase()
        && name
            .bytes()
            .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'_')
}

fn card_context(from: &Value, to: &Value) -> Value {
    purpose("peer-card", json!({"from":from,"to":to}))
}

impl<T: Transport> Client<T> {
    /// The local profile: `{"username": name or null}`.
    pub fn profile(&self) -> Value {
        json!({"username":self.state["profile"]["username"]})
    }

    /// Set the name shown to peers. The version only grows (it is at least the wall clock in
    /// milliseconds), so a card from a restored device still replaces older ones.
    pub fn set_profile_username(&mut self, name: &str) -> Result<Value> {
        ensure!(valid_username(name), "invalid_username");
        self.store_profile_username(name);
        self.persist()?;
        Ok(self.profile())
    }

    /// After signup, upgrade or login: peers see the account username (republished by the
    /// next card sync, as the version changes).
    pub(crate) fn sync_profile_with_account(&mut self) {
        if let Some(name) = self.account["username"].as_str().filter(|n| !n.is_empty()) {
            let name = name.to_owned();
            self.store_profile_username(&name);
        }
    }

    fn store_profile_username(&mut self, name: &str) {
        if self.state["profile"]["username"] == name {
            return;
        }
        let previous = self.state["profile"]["version"].as_u64().unwrap_or(0);
        let version = (previous + 1).max((self.wall_clock)());
        self.state["profile"] = json!({"username":name,"version":version});
    }

    /// Check a username for signup: `{"valid","available","suggestions"}`.
    pub fn username_check(&mut self, name: &str) -> Result<Value> {
        self.query("/auth/username", "name", name)
    }

    /// Decline an incoming pending connection request.
    pub fn decline_connection(&mut self, request_id: &str) -> Result<Value> {
        self.post_json(&format!("/connections/{request_id}/decline"), json!({}))
    }

    fn pinned_or_fetched(&mut self, id: &str) -> Result<Value> {
        let pinned = &self.state["peers"][id];
        if pinned["receiving_public_key"].is_string() {
            return Ok(pinned.clone());
        }
        self.person(id)
    }

    /// Seal and publish this device's card to one peer if it has not seen the current version.
    pub fn publish_peer_card(&mut self, peer_id: &str) -> Result<bool> {
        let (Some(name), Some(version)) = (
            self.state["profile"]["username"]
                .as_str()
                .map(str::to_owned),
            self.state["profile"]["version"].as_u64(),
        ) else {
            return Ok(false);
        };
        if self.state["cards_sent"][peer_id].as_u64() == Some(version) {
            return Ok(false);
        }
        let peer = self.pinned_or_fetched(peer_id)?;
        let me = self.account["id"].clone();
        let to = json!(peer_id);
        let plain = json!({"v":1,"username":name,"version":version});
        let grant = crypto(
            json!({"public_key":peer["receiving_public_key"],"key":encoded(crate::canonical(&plain)?),"context":card_context(&me,&to)}),
            "grant_wrap",
        )?;
        let message =
            json!({"v":1,"purpose":"peer-card","from":me,"to":to,"version":version,"grant":grant});
        let packet = self.packet(message, false)?;
        match self.call(
            "PUT",
            &format!("/connections/cards/{peer_id}"),
            Some(packet),
            Default::default(),
        ) {
            Ok(_) => {}
            // A newer card from another device of this account is already there.
            Err(e) if e.to_string() == "409: card_version_regression" => {}
            Err(e) => return Err(e),
        }
        if !self.state["cards_sent"].is_object() {
            self.state["cards_sent"] = json!({});
        }
        self.state["cards_sent"][peer_id] = json!(version);
        Ok(true)
    }

    /// Everyone this device may send a card to: active connections and both directions of
    /// pending requests.
    fn card_peers(&mut self) -> Result<BTreeSet<String>> {
        let me = self.account["id"].clone();
        let mut peers: BTreeSet<String> = self
            .connections_synced()?
            .iter()
            .filter_map(|c| c["peer"]["id"].as_str().map(str::to_owned))
            .collect();
        let requests = self.get("/connections/requests")?;
        for r in requests["requests"]
            .as_array()
            .context("invalid_requests")?
        {
            if r["state"] != "pending" {
                continue;
            }
            let other = if r["sender_id"] == me {
                &r["recipient_id"]
            } else {
                &r["sender_id"]
            };
            peers.insert(text(other)?.to_owned());
        }
        Ok(peers)
    }

    /// Publish the own card where needed (best effort per peer), then fetch, verify and open
    /// incoming cards. Returns `{"names":{peer_id: username}}` with every known name.
    pub fn sync_peer_cards(&mut self) -> Result<Value> {
        if self.state["profile"]["username"].is_string() {
            for peer in self.card_peers()? {
                // One unreachable peer (e.g. a deleted account) must not block the others.
                let _ = self.publish_peer_card(&peer);
            }
        }
        let me = self.account["id"].clone();
        let response = self.get("/connections/cards")?;
        for card in response["cards"].as_array().context("invalid_cards")? {
            let Some(from) = card["from"].as_str().map(str::to_owned) else {
                continue;
            };
            if let Ok(name) = self.open_peer_card(&me, &from, &card["packet"]) {
                if !self.state["peer_names"].is_object() {
                    self.state["peer_names"] = json!({});
                }
                self.state["peer_names"][&from] = json!(name);
            }
        }
        self.persist()?;
        Ok(json!({"names":self.peer_names()}))
    }

    fn open_peer_card(&mut self, me: &Value, from: &str, packet: &Value) -> Result<String> {
        let m = &packet["message"];
        ensure!(
            m["v"] == 1 && m["purpose"] == "peer-card" && m["from"] == from && m["to"] == *me,
            "invalid_card"
        );
        let person = self.pinned_or_fetched(from)?;
        verify_packet(&person, packet)?;
        let opened = crypto(
            json!({"private_key":self.vault["receiving"]["private_key"],"grant":m["grant"],"context":card_context(&json!(from),me)}),
            "grant_open",
        )?;
        let plain: Value = serde_json::from_slice(&decoded(&opened["key"])?)?;
        let name = text(&plain["username"])?;
        ensure!(
            plain["v"] == 1 && plain["version"] == m["version"] && valid_username(name),
            "invalid_card"
        );
        Ok(name.to_owned())
    }

    /// Names received in peer cards, by peer id.
    pub fn peer_names(&self) -> Value {
        Value::Object(
            self.state["peer_names"]
                .as_object()
                .cloned()
                .unwrap_or_else(Map::new),
        )
    }
}

#[cfg(test)]
mod tests {
    use super::valid_username;
    #[test]
    fn username_rule_matches_the_server() {
        for ok in ["ari", "a_b_2", &"x".repeat(40)] {
            assert!(valid_username(ok), "{ok}");
        }
        for bad in [
            "ab",
            "2ari",
            "_ari",
            "Ari",
            "ari-b",
            "ärí",
            &"x".repeat(41),
            "",
        ] {
            assert!(!valid_username(bad), "{bad}");
        }
    }
}

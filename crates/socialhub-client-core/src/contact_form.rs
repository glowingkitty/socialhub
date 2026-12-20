//! Save a contact from an app form. The form sends the whole contact in the display shape that
//! `contact_show` returns (decimal `latitude`/`longitude`, accounts with their ids); the core
//! diffs it against the current contact and stamps only the fields that changed, so a form save
//! on one device never overwrites a concurrent edit of another field on another device.
use crate::contact_model::{validate_account, Edit};
use crate::{Client, Transport};
use anyhow::{Context, Result};
use serde_json::{json, Map, Value};

const TEXT_FIELDS: [&str; 4] = ["name", "phone", "email", "notes"];
const ACCOUNT_KEYS: [&str; 9] = [
    "platform", "kind", "raw", "href", "label", "handle", "phone", "note", "via",
];
const CITY_KEYS: [&str; 2] = ["name", "source"];
const ADDRESS_KEYS: [&str; 7] = [
    "label",
    "street",
    "housenumber",
    "postcode",
    "city",
    "country",
    "source",
];
const MET_KEYS: [&str; 8] = [
    "name", "address", "city", "country", "date", "source", "space_id", "event_id",
];

fn micro(v: &Value) -> Option<i64> {
    v.as_f64()
        .filter(|x| x.is_finite())
        .map(|x| (x * 1e6).round() as i64)
}
/// Display place → stored place (`lat_e6`/`lon_e6`, only known keys, no empty strings).
fn stored_place(v: &Value, keys: &[&str], required: &str) -> Value {
    let Some(o) = v.as_object() else {
        return Value::Null;
    };
    let mut out = Map::new();
    for k in keys {
        if let Some(s) = o.get(*k).and_then(Value::as_str).map(str::trim) {
            if !s.is_empty() {
                out.insert((*k).into(), json!(s));
            }
        }
    }
    if !out.contains_key(required) {
        return Value::Null;
    }
    let lat = o
        .get("lat_e6")
        .and_then(Value::as_i64)
        .or_else(|| o.get("latitude").and_then(micro));
    let lon = o
        .get("lon_e6")
        .and_then(Value::as_i64)
        .or_else(|| o.get("longitude").and_then(micro));
    if let (Some(lat), Some(lon)) = (lat, lon) {
        out.insert("lat_e6".into(), json!(lat));
        out.insert("lon_e6".into(), json!(lon));
    }
    Value::Object(out)
}
fn stored_cities(v: &Value) -> Value {
    json!(v
        .as_array()
        .map(|a| a
            .iter()
            .map(|c| match c {
                Value::String(name) => stored_place(&json!({"name":name}), &CITY_KEYS, "name"),
                c => stored_place(c, &CITY_KEYS, "name"),
            })
            .filter(|c| !c.is_null())
            .collect::<Vec<_>>())
        .unwrap_or_default())
}
fn stored_account(v: &Value) -> Value {
    let mut out = Map::new();
    if let Some(o) = v.as_object() {
        for k in ACCOUNT_KEYS {
            match o.get(k) {
                Some(Value::String(s)) if !s.is_empty() => {
                    out.insert(k.into(), json!(s));
                }
                _ => {}
            }
        }
    }
    Value::Object(out)
}
fn text_of(v: &Value) -> String {
    v.as_str().map(str::trim).unwrap_or("").to_owned()
}

/// The edit that turns `current` (a `contact_show` view, or `null` for a new contact) into `form`.
pub fn form_edit(current: &Value, form: &Value) -> Result<Edit> {
    let mut edit = Edit::default();
    for k in TEXT_FIELDS {
        if form.get(k).is_some() && text_of(&form[k]) != text_of(&current[k]) {
            edit.fields.insert(k.into(), json!(text_of(&form[k])));
        }
    }
    if let Some(r) = form.get("relationship").and_then(Value::as_str) {
        if current["relationship"].as_str() != Some(r) {
            edit.fields.insert("relationship".into(), json!(r));
        }
    }
    // A birthday entered by hand (`{"m","d","y"?}`, or null to remove it).
    if let Some(b) = form.get("birthday") {
        crate::birthday::validate_day(b)?;
        if *b != current["birthday"] {
            edit.fields.insert("birthday".into(), b.clone());
        }
    }
    if let Some(order) = form.get("messenger_order").and_then(Value::as_array) {
        if order != current["messenger_order"].as_array().unwrap_or(&vec![]) {
            edit.fields.insert("messenger_order".into(), json!(order));
        }
    }
    if form.get("home_cities").is_some() {
        let want = stored_cities(&form["home_cities"]);
        if want != stored_cities(&current["home_cities"]) {
            edit.fields.insert("home_cities".into(), want);
        }
    }
    for (k, keys, required) in [
        ("home_address", &ADDRESS_KEYS[..], "label"),
        ("met", &MET_KEYS[..], "name"),
    ] {
        if form.get(k).is_some() {
            let want = stored_place(&form[k], keys, required);
            if want != stored_place(&current[k], keys, required) {
                edit.fields.insert(k.into(), want);
            }
        }
    }
    if let Some(accounts) = form.get("accounts").and_then(Value::as_array) {
        let live: Vec<&Value> = current["accounts"]
            .as_array()
            .map(|a| a.iter().collect())
            .unwrap_or_default();
        let kept: Vec<&str> = accounts.iter().filter_map(|a| a["id"].as_str()).collect();
        for a in &live {
            let id = a["id"].as_str().context("invalid_account")?;
            let changed = accounts
                .iter()
                .find(|x| x["id"].as_str() == Some(id))
                .is_some_and(|x| stored_account(x) != stored_account(a));
            if !kept.contains(&id) || changed {
                edit.remove_accounts.push(id.into());
            }
        }
        for a in accounts {
            let known = a["id"]
                .as_str()
                .and_then(|id| live.iter().find(|x| x["id"].as_str() == Some(id)));
            if known.is_none_or(|x| stored_account(x) != stored_account(a)) {
                let account = stored_account(a);
                validate_account(&account)?;
                edit.add_accounts.push(account);
            }
        }
    }
    Ok(edit)
}

impl<T: Transport> Client<T> {
    /// Refresh the methods from a newly opened QR profile without editing the scanner's own
    /// contact fields, notes, photos, or privately saved accounts.
    pub fn contact_refresh_shared(&mut self, id: &str, accounts: &[Value]) -> Result<Value> {
        let current = self.contact_show(id)?;
        let edit = shared_accounts_edit(&current, accounts)?;
        if edit.is_empty() {
            return Ok(current);
        }
        self.contact_edit(Some(id), edit, None, false)?;
        self.contact_show(id)
    }

    pub fn contact_import_form(
        &mut self,
        id: Option<&str>,
        form: &Value,
        photo: Option<&[u8]>,
    ) -> Result<String> {
        let current = match id {
            Some(id) => self.contact_show(id)?,
            None => Value::Null,
        };
        let mut edit = form_edit(&current, form)?;
        if id.is_none() {
            edit.fields.insert("relationship".into(), json!("contact"));
        }
        if let (Some(id), true) = (id, edit.is_empty() && photo.is_none()) {
            return Ok(id.to_owned());
        }
        self.contact_edit_device_only(id, edit, photo, false)
    }

    /// Create (`id = None`) or update a contact from a whole form; see the module docs. Returns
    /// the contact id. Durable in the journal before it returns; `sync_contacts` uploads it.
    pub fn contact_save_form(
        &mut self,
        id: Option<&str>,
        form: &Value,
        photo: Option<&[u8]>,
        remove_photo: bool,
    ) -> Result<String> {
        let current = match id {
            Some(id) => self.contact_show(id)?,
            None => Value::Null,
        };
        let edit = form_edit(&current, form)?;
        let has_photo = !current["photo"].is_null();
        let remove_photo = remove_photo && has_photo && photo.is_none();
        if let (Some(id), true) = (id, edit.is_empty() && photo.is_none() && !remove_photo) {
            return Ok(id.to_owned());
        }
        self.contact_edit(id, edit, photo, remove_photo)
    }
}

fn shared_accounts_edit(current: &Value, accounts: &[Value]) -> Result<Edit> {
    let is_shared = |account: &Value| {
        account["via"] == "shared"
            && !matches!(
                account["kind"].as_str(),
                Some("socialhub-peer" | "socialhub-profile")
            )
    };
    let existing = current["accounts"].as_array().context("invalid_contact")?;
    let mut desired: Vec<Value> = existing.iter().filter(|a| !is_shared(a)).cloned().collect();
    for incoming in accounts.iter().filter(|a| is_shared(a)) {
        let stored = stored_account(incoming);
        if desired.iter().any(|a| stored_account(a) == stored) {
            continue;
        }
        let unchanged = existing
            .iter()
            .find(|a| is_shared(a) && stored_account(a) == stored);
        desired.push(unchanged.cloned().unwrap_or(stored));
    }
    form_edit(current, &json!({ "accounts": desired }))
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn only_changed_fields_are_stamped() {
        let current = json!({"name":"Ana","phone":"","email":"","notes":"","relationship":"met",
            "home_cities":[{"name":"Berlin, Germany","latitude":52.52,"longitude":13.405}],
            "home_address":null,"met":{"name":"Café","source":"typed"},
            "accounts":[{"id":"a1","platform":"signal","raw":"https://signal.me/#p/+491","label":"Signal","added_at":5}]});
        let mut form = current.clone();
        form["phone"] = json!(" +49 30 1 ");
        let e = form_edit(&current, &form).unwrap();
        assert_eq!(e.fields.keys().collect::<Vec<_>>(), ["phone"]);
        assert_eq!(e.fields["phone"], json!("+49 30 1"));
        assert!(e.add_accounts.is_empty() && e.remove_accounts.is_empty());

        form["accounts"] =
            json!([{"platform":"instagram","raw":"https://instagram.com/ana","label":"@ana"}]);
        form["home_cities"] = json!(["Lisbon, Portugal"]);
        let e = form_edit(&current, &form).unwrap();
        assert_eq!(e.remove_accounts, ["a1"]);
        assert_eq!(e.add_accounts.len(), 1);
        assert_eq!(
            e.fields["home_cities"],
            json!([{"name":"Lisbon, Portugal"}])
        );
    }
    #[test]
    fn places_round_trip_without_change() {
        let current =
            json!({"met":{"name":"Park","latitude":52.5,"longitude":13.4,"source":"here"}});
        let form = json!({"met":{"name":"Park","latitude":52.5,"longitude":13.4,"source":"here"}});
        assert!(form_edit(&current, &form).unwrap().is_empty());
        let e = form_edit(&current, &json!({"met":null})).unwrap();
        assert_eq!(e.fields["met"], Value::Null);
    }

    #[test]
    fn rescanning_refreshes_shared_methods_without_stamping_private_fields() {
        let signal =
            json!({"platform":"signal","kind":"username","raw":"friend.42","via":"shared"});
        let private =
            json!({"id":"private","platform":"telegram","raw":"https://t.me/friend","via":"typed"});
        let peer = json!({"id":"peer","platform":"text","kind":"socialhub-peer","raw":"acct:friend","via":"typed"});
        let previous = json!({"id":"old","platform":"signal","raw":"friend.41","via":"shared"});
        let current = json!({"name":"My nickname for them","notes":"Private note","accounts":[private, peer, previous]});
        let edit = shared_accounts_edit(&current, &[signal.clone(), signal.clone()]).unwrap();
        assert!(edit.fields.is_empty());
        assert_eq!(edit.remove_accounts, ["old"]);
        assert_eq!(edit.add_accounts, [signal]);
        let same = json!({"accounts":[{"id":"same","platform":"signal","kind":"username","raw":"friend.42","via":"shared"}]});
        assert!(shared_accounts_edit(&same, &edit.add_accounts)
            .unwrap()
            .is_empty());
    }
}

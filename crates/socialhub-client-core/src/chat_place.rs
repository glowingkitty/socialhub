use serde::{Deserialize, Serialize};
use serde_json::Value;

/// Sent inside the encrypted chat body. Search providers can omit fields they do not supply.
#[derive(Deserialize, Serialize)]
pub struct ChatPlace {
    name: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    category: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    street_address: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    postcode: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    city: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    latitude: Option<f64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    longitude: Option<f64>,
    #[serde(skip_serializing_if = "Option::is_none")]
    osm_id: Option<String>,
}

impl ChatPlace {
    pub fn from_wire(value: &Value) -> Option<Self> {
        let place: Self = serde_json::from_value(value.clone()).ok()?;
        let valid_label = |text: &str| {
            !text.trim().is_empty()
                && text.chars().count() <= 512
                && !text.chars().any(char::is_control)
        };
        if !valid_label(&place.name)
            || [
                &place.category,
                &place.street_address,
                &place.postcode,
                &place.city,
                &place.osm_id,
            ]
            .into_iter()
            .flatten()
            .any(|label| !valid_label(label))
        {
            return None;
        }
        match (place.latitude, place.longitude) {
            (None, None) => Some(place),
            (Some(lat), Some(lon))
                if (-90.0..=90.0).contains(&lat) && (-180.0..=180.0).contains(&lon) =>
            {
                Some(place)
            }
            _ => None,
        }
    }

    /// The text remains readable on older clients and in chat list previews.
    pub(crate) fn fallback_text(&self) -> String {
        match (self.latitude, self.longitude) {
            (Some(lat), Some(lon)) => format!(
                "{}\nhttps://www.openstreetmap.org/?mlat={lat}&mlon={lon}",
                self.name
            ),
            _ => self.name.clone(),
        }
    }
}

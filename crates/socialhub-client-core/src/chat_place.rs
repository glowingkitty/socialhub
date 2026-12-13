use serde::{Deserialize, Serialize};
use serde_json::{json, Value};

const COORDINATE_SCALE: f64 = 10_000_000.0;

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
    lat_e7: Option<i32>,
    #[serde(skip_serializing_if = "Option::is_none")]
    lon_e7: Option<i32>,
    #[serde(skip_serializing_if = "Option::is_none")]
    osm_id: Option<String>,
}

impl ChatPlace {
    pub fn from_wire(value: &Value) -> Option<Self> {
        let (lat_e7, lon_e7) = match (&value["latitude"], &value["longitude"]) {
            (Value::Null, Value::Null) => (None, None),
            (lat, lon) => (
                Some(Self::scaled_coordinate(lat, 90.0)?),
                Some(Self::scaled_coordinate(lon, 180.0)?),
            ),
        };
        let mut place: Self = serde_json::from_value(value.clone()).ok()?;
        place.lat_e7 = lat_e7;
        place.lon_e7 = lon_e7;
        place.validated()
    }

    pub fn from_body(value: &Value) -> Option<Self> {
        serde_json::from_value::<Self>(value.clone())
            .ok()?
            .validated()
    }

    /// The app bridge uses degrees. The encrypted body uses integers required by canonical JSON.
    pub fn to_wire(&self) -> Value {
        let mut wire = json!(self);
        if let Some(fields) = wire.as_object_mut() {
            fields.remove("lat_e7");
            fields.remove("lon_e7");
        }
        if let Some((latitude, longitude)) = self.point() {
            wire["latitude"] = json!(latitude);
            wire["longitude"] = json!(longitude);
        }
        wire
    }

    fn scaled_coordinate(value: &Value, limit: f64) -> Option<i32> {
        let degrees = value.as_f64()?;
        (-limit..=limit)
            .contains(&degrees)
            .then(|| (degrees * COORDINATE_SCALE).round() as i32)
    }

    fn validated(self) -> Option<Self> {
        let valid_label = |text: &str| {
            !text.trim().is_empty()
                && text.chars().count() <= 512
                && !text.chars().any(char::is_control)
        };
        if !valid_label(&self.name)
            || [
                &self.category,
                &self.street_address,
                &self.postcode,
                &self.city,
                &self.osm_id,
            ]
            .into_iter()
            .flatten()
            .any(|label| !valid_label(label))
        {
            return None;
        }
        match (self.lat_e7, self.lon_e7) {
            (None, None) => Some(self),
            (Some(lat), Some(lon))
                if (-900_000_000..=900_000_000).contains(&lat)
                    && (-1_800_000_000..=1_800_000_000).contains(&lon) =>
            {
                Some(self)
            }
            _ => None,
        }
    }

    fn point(&self) -> Option<(f64, f64)> {
        Some((
            f64::from(self.lat_e7?) / COORDINATE_SCALE,
            f64::from(self.lon_e7?) / COORDINATE_SCALE,
        ))
    }

    /// The text remains readable on older clients and in chat list previews.
    pub(crate) fn fallback_text(&self) -> String {
        match self.point() {
            Some((lat, lon)) => format!(
                "{}\nhttps://www.openstreetmap.org/?mlat={lat}&mlon={lon}",
                self.name
            ),
            _ => self.name.clone(),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn encrypted_place_uses_canonical_coordinates_and_restores_degrees() {
        let wire = json!({"name":"Canal Repair Café","latitude":52.5321234,"longitude":13.3849234});
        let place = ChatPlace::from_wire(&wire).unwrap();
        let body = json!(place);
        assert_eq!(body["lat_e7"], 525321234);
        assert_eq!(body["lon_e7"], 133849234);
        crate::canonical(&json!({"place": body})).unwrap();
        assert_eq!(ChatPlace::from_body(&body).unwrap().to_wire(), wire);
    }
}

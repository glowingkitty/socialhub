//! Publishing to managed Discord and Telegram channels. Credentials are scoped to one request.
use super::{Media, Outcome, TIMEOUT};
use crate::error::{ApiError, Result};
use reqwest::{
    Client, Method, Url,
    multipart::{Form, Part},
};
use serde::Deserialize;
use serde_json::{Value, json};

#[derive(Clone, Copy, Default, PartialEq, Eq, Deserialize)]
#[serde(rename_all = "lowercase")]
pub(super) enum Provider {
    #[default]
    Buffer,
    Discord,
    Telegram,
}

impl Provider {
    pub fn service(self) -> &'static str {
        match self {
            Self::Buffer => "buffer",
            Self::Discord => "discord",
            Self::Telegram => "telegram",
        }
    }

    fn name(self) -> &'static str {
        match self {
            Self::Buffer => "Buffer",
            Self::Discord => "Discord",
            Self::Telegram => "Telegram",
        }
    }
}

pub(super) struct Destination {
    http: Client,
    provider: Provider,
    endpoint: String,
    target: String,
}

fn digits(value: &str) -> bool {
    !value.is_empty() && value.len() <= 20 && value.bytes().all(|b| b.is_ascii_digit())
}

fn token(value: &str) -> bool {
    (20..=160).contains(&value.len())
        && value
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || matches!(b, b'_' | b'-'))
}

impl Destination {
    pub fn new(provider: Provider, secret: &str, target: &str) -> Result<Self> {
        let invalid = || ApiError::invalid("crosspost_destination_invalid");
        let (endpoint, target) = match provider {
            Provider::Discord => {
                let url = Url::parse(secret).map_err(|_| invalid())?;
                if !secret.starts_with("https://discord.com/api/webhooks/")
                    || url.query().is_some()
                    || url.fragment().is_some()
                {
                    return Err(invalid());
                }
                let segments: Vec<_> = url.path_segments().ok_or_else(invalid)?.collect();
                let ["api", "webhooks", id, secret] = segments.as_slice() else {
                    return Err(invalid());
                };
                if !digits(id) || !token(secret) {
                    return Err(invalid());
                }
                (
                    format!("https://discord.com/api/v10/webhooks/{id}/{secret}"),
                    (*id).into(),
                )
            }
            Provider::Telegram => {
                let (bot, value) = secret.split_once(':').ok_or_else(invalid)?;
                let valid_target = target.strip_prefix("-100").is_some_and(digits)
                    || target.strip_prefix('@').is_some_and(|handle| {
                        (5..=32).contains(&handle.len())
                            && handle
                                .bytes()
                                .all(|b| b.is_ascii_alphanumeric() || b == b'_')
                    });
                if !digits(bot) || !token(value) || !valid_target {
                    return Err(invalid());
                }
                (
                    format!("https://api.telegram.org/bot{secret}"),
                    target.into(),
                )
            }
            Provider::Buffer => return Err(invalid()),
        };
        let http = crate::http::builder()
            .timeout(TIMEOUT)
            .redirect(reqwest::redirect::Policy::none())
            .build()
            .map_err(|_| ApiError::new(502, "crosspost_destination_unreachable"))?;
        Ok(Self {
            http,
            provider,
            endpoint,
            target,
        })
    }

    // URLs contain credentials. Only return fixed messages and never expose upstream bodies or errors.
    async fn request(
        &self,
        method: Method,
        suffix: &str,
        payload: Value,
        form: Option<Form>,
    ) -> Result<Value> {
        let request = self
            .http
            .request(method, format!("{}{suffix}", self.endpoint));
        let request = if let Some(form) = form {
            request.multipart(form)
        } else if !payload.is_null() {
            request.json(&payload)
        } else {
            request
        };
        let failed = || ApiError::new(502, "crosspost_destination_unreachable");
        let response = request.send().await.map_err(|_| failed())?;
        match response.status().as_u16() {
            200..=299 => {}
            400 | 401 | 403 | 404 => {
                return Err(ApiError::invalid("crosspost_destination_invalid"));
            }
            413 => return Err(ApiError::invalid("crosspost_destination_media_size")),
            429 => return Err(ApiError::new(429, "crosspost_destination_rate_limited")),
            _ => return Err(failed()),
        }
        let value: Value = response.json().await.map_err(|_| failed())?;
        if self.provider == Provider::Telegram {
            if value["ok"] != true {
                return Err(ApiError::invalid("crosspost_destination_invalid"));
            }
            return Ok(value["result"].clone());
        }
        Ok(value)
    }

    pub async fn channel(&self) -> Result<Value> {
        let (id, name) = match self.provider {
            Provider::Discord => {
                let value = self.request(Method::GET, "", Value::Null, None).await?;
                if value["type"] != 1 || value["id"].as_str() != Some(self.target.as_str()) {
                    return Err(ApiError::invalid("crosspost_destination_invalid"));
                }
                (self.target.clone(), value["name"].clone())
            }
            Provider::Telegram => {
                let chat = self
                    .request(
                        Method::POST,
                        "/getChat",
                        json!({"chat_id": self.target}),
                        None,
                    )
                    .await?;
                let bot = self
                    .request(Method::GET, "/getMe", Value::Null, None)
                    .await?;
                let member = self
                    .request(
                        Method::POST,
                        "/getChatMember",
                        json!({"chat_id": chat["id"], "user_id": bot["id"]}),
                        None,
                    )
                    .await?;
                if chat["type"] != "channel" || member["can_post_messages"] != true {
                    return Err(ApiError::invalid("crosspost_destination_invalid"));
                }
                let id = chat["id"]
                    .as_i64()
                    .map(|id| id.to_string())
                    .filter(|id| id.strip_prefix("-100").is_some_and(digits))
                    .ok_or_else(|| ApiError::invalid("crosspost_destination_invalid"))?;
                (id, chat["title"].clone())
            }
            Provider::Buffer => return Err(ApiError::invalid("crosspost_destination_invalid")),
        };
        let service = self.provider.service();
        Ok(
            json!({"id": format!("{service}_{id}"), "organization_id": id, "service": service,
            "name": name, "type": "channel", "supported": true}),
        )
    }

    pub fn matches(&self, id: &str) -> bool {
        id.strip_prefix(self.provider.service())
            .and_then(|id| id.strip_prefix('_'))
            == Some(self.target.as_str())
    }

    pub async fn publish(&self, text: &str, media: &[Media]) -> Outcome {
        let answer = match self.provider {
            Provider::Discord => self.discord(text, media).await,
            Provider::Telegram => self.telegram(text, media).await,
            Provider::Buffer => unreachable!(),
        };
        match answer {
            Ok(_) => Outcome {
                status: "sent",
                message: None,
                remote_id: None,
                url: None,
                due_at: None,
            },
            Err(error) => {
                let reason = match error.detail.as_str() {
                    "crosspost_destination_invalid" => {
                        "rejected the post or the channel credential."
                    }
                    "crosspost_destination_media_size" => "rejected the attachment size.",
                    "crosspost_destination_rate_limited" => {
                        "is rate limiting this channel. Try again in a few minutes."
                    }
                    _ => "couldn’t confirm delivery. Check the destination before retrying.",
                };
                Outcome::failed(format!("{} {reason}", self.provider.name()))
            }
        }
    }

    async fn discord(&self, text: &str, media: &[Media]) -> Result<Value> {
        if text.encode_utf16().count() > 2000
            || media.len() > 10
            || media.iter().any(|m| m.bytes.len() > 10 * 1024 * 1024)
        {
            return Err(ApiError::invalid("crosspost_destination_media_size"));
        }
        let payload = json!({"content": text, "allowed_mentions": {"parse": []}});
        if media.is_empty() {
            return self
                .request(Method::POST, "?wait=true", payload, None)
                .await;
        }
        let mut form = Form::new().text("payload_json", payload.to_string());
        for (index, item) in media.iter().enumerate() {
            form = form.part(format!("files[{index}]"), part(item));
        }
        self.request(Method::POST, "?wait=true", Value::Null, Some(form))
            .await
    }

    async fn telegram(&self, text: &str, media: &[Media]) -> Result<Value> {
        if media.is_empty() {
            return self
                .request(
                    Method::POST,
                    "/sendMessage",
                    json!({"chat_id": self.target, "text": text}),
                    None,
                )
                .await;
        }
        if text.encode_utf16().count() > 1024
            || media.len() > 10
            || media
                .iter()
                .any(|m| m.bytes.len() > (if m.video { 50 } else { 10 }) * 1024 * 1024)
        {
            return Err(ApiError::invalid("crosspost_destination_media_size"));
        }
        let form = Form::new().text("chat_id", self.target.clone());
        if let [item] = media {
            let (method, kind) = if item.video {
                ("/sendVideo", "video")
            } else {
                ("/sendPhoto", "photo")
            };
            return self
                .request(
                    Method::POST,
                    method,
                    Value::Null,
                    Some(form.text("caption", text.to_owned()).part(kind, part(item))),
                )
                .await;
        }
        let mut group = Vec::new();
        let mut form = form;
        for (index, item) in media.iter().enumerate() {
            let name = format!("media{index}");
            group.push(json!({"type": if item.video { "video" } else { "photo" },
                "media": format!("attach://{name}"), "caption": if index == 0 { text } else { "" }}));
            form = form.part(name, part(item));
        }
        self.request(
            Method::POST,
            "/sendMediaGroup",
            Value::Null,
            Some(form.text("media", json!(group).to_string())),
        )
        .await
    }
}

fn part(media: &Media) -> Part {
    Part::bytes(media.bytes.clone()).file_name(media.filename.clone())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn credentials_are_bound_to_known_hosts_and_channel_ids() {
        let webhook = "https://discord.com/api/webhooks/12345/synthetic_webhook_token";
        let discord = Destination::new(Provider::Discord, webhook, "").unwrap();
        assert!(discord.matches("discord_12345"));
        assert!(!discord.matches("telegram_12345"));
        assert!(!discord.matches("discord_12346"));
        assert!(
            Destination::new(
                Provider::Discord,
                &webhook.replace("discord.com", "example.org"),
                ""
            )
            .is_err()
        );
        assert!(Destination::new(Provider::Discord, &format!("{webhook}?wait=false"), "").is_err());

        let key = "12345:synthetic_telegram_token";
        let telegram = Destination::new(Provider::Telegram, key, "-10012345").unwrap();
        assert!(telegram.matches("telegram_-10012345"));
        assert!(!telegram.matches("telegram_-10012346"));
        assert!(Destination::new(Provider::Telegram, key, "@channel_name").is_ok());
        assert!(Destination::new(Provider::Telegram, key, "-12345").is_err());
        assert!(Destination::new(Provider::Telegram, key, "@channel/name").is_err());
    }

    /// The actual HTTP request is sent only to a loopback stand-in for the documented API.
    async fn publish_to_mock(provider: Provider, text: &str, media: &[Media]) -> String {
        use std::{
            io::{BufRead, BufReader, Read, Write},
            net::TcpListener,
        };
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let endpoint = format!("http://{}", listener.local_addr().unwrap());
        let target = "-10012345".to_owned();
        let task = std::thread::spawn(move || {
            let (mut stream, _) = listener.accept().unwrap();
            let mut reader = BufReader::new(&stream);
            let mut headers = String::new();
            let mut size = 0;
            loop {
                let mut line = String::new();
                reader.read_line(&mut line).unwrap();
                if line.trim().is_empty() {
                    break;
                }
                if let Some((name, value)) = line.split_once(':') {
                    if name.eq_ignore_ascii_case("content-length") {
                        size = value.trim().parse().unwrap();
                    }
                }
                headers.push_str(&line);
            }
            let mut body = vec![0; size];
            reader.read_exact(&mut body).unwrap();
            let answer = r#"{"id":"123","ok":true,"result":{"message_id":456}}"#;
            write!(stream, "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{answer}", answer.len()).unwrap();
            headers + &String::from_utf8_lossy(&body)
        });
        let destination = Destination {
            http: Client::new(),
            provider,
            endpoint,
            target,
        };
        assert_eq!(destination.publish(text, media).await.status, "sent");
        task.join().unwrap()
    }

    #[tokio::test]
    async fn direct_requests_use_channel_posts_without_discord_mentions() {
        let discord = publish_to_mock(Provider::Discord, "Hello @everyone", &[]).await;
        assert!(discord.starts_with("POST /?wait=true "), "{discord}");
        assert!(discord.contains(r#""allowed_mentions":{"parse":[]}"#));
        let media = [
            Media {
                video: false,
                filename: "example.jpg".into(),
                bytes: vec![1, 2, 3],
            },
            Media {
                video: true,
                filename: "example.mp4".into(),
                bytes: vec![4, 5, 6],
            },
        ];
        let telegram = publish_to_mock(Provider::Telegram, "Hello", &media).await;
        assert!(telegram.starts_with("POST /sendMediaGroup "), "{telegram}");
        assert!(telegram.contains("-10012345"));
        assert!(telegram.contains("attach://media0"));
        assert!(telegram.contains("attach://media1"));
    }
}

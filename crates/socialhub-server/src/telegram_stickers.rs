//! Telegram sticker pack import helper (docs/specs/stickers.md "Telegram import").
//!
//! Telegram packs are fetched through Telegram's official Bot API only (`getStickerSet`,
//! `getFile` and the file download), with the bot token from Vault
//! (`SOCIALHUB_TELEGRAM_BOT_TOKEN`). The server is a pass-through for the signed-in account
//! doing the import: it stores and caches nothing (no pack names, no files, no metadata); the
//! device converts the files and keeps them end-to-end encrypted in the account's own sticker
//! library. Guests cannot import (`account_required`, like file sending).
//!
//! - `GET /stickers/telegram/sets/{name}`: the pack's title, type and stickers. Each file id
//!   comes with a ticket (an HMAC over account, file id and expiry), so the file endpoint
//!   serves only files of packs this account looked up in the last hour, without keeping state.
//! - `GET /stickers/telegram/files/{file_id}?ticket=…`: one sticker or thumbnail file, at most
//!   `MAX_FILE` bytes, streamed through.
//!
//! Both are rate-limited per account (limits.rs `stickers.telegram_sets` / `telegram_files`).
use crate::{
    api::ApiQuery as Query,
    error::{ApiError, Result},
    limits::{check, Subject},
    security::{current, keyed},
    state::AppState,
};
use axum::{
    body::Body,
    extract::{Path, State},
    http::{header, HeaderMap},
    response::Response,
    routing::get,
    Json, Router,
};
use serde::Deserialize;
use serde_json::{json, Value};
use std::time::Duration;

/// Telegram's own caps are 512 KB (static), 64 KB (animated) and 256 KB (video); this leaves room.
const MAX_FILE: usize = 1024 * 1024;
/// How long a file ticket from a pack lookup stays valid.
const TICKET_SECONDS: u64 = 3600;
const TIMEOUT: Duration = Duration::from_secs(15);

pub fn router() -> Router<AppState> {
    Router::new()
        .route("/stickers/telegram/sets/{name}", get(sticker_set))
        .route("/stickers/telegram/files/{file_id}", get(sticker_file))
}

/// Telegram set names: 1–64 letters, digits and underscores, starting with a letter.
pub fn valid_set_name(name: &str) -> bool {
    (1..=64).contains(&name.len())
        && name.starts_with(|c: char| c.is_ascii_alphabetic())
        && name.bytes().all(|b| b.is_ascii_alphanumeric() || b == b'_')
}
fn valid_file_id(id: &str) -> bool {
    (8..=256).contains(&id.len())
        && id
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-')
}

fn now() -> u64 {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0)
}
fn signature(account: &str, file_id: &str, expires: u64) -> String {
    keyed(
        "telegram-sticker-file",
        &format!("{account}\u{0}{file_id}\u{0}{expires}"),
    )[..32]
        .to_owned()
}
pub fn ticket(account: &str, file_id: &str, expires: u64) -> String {
    format!("{expires}.{}", signature(account, file_id, expires))
}
fn ticket_valid(account: &str, file_id: &str, ticket: &str, now: u64) -> bool {
    let Some((expires, sig)) = ticket.split_once('.') else {
        return false;
    };
    let Ok(expires) = expires.parse::<u64>() else {
        return false;
    };
    expires >= now
        && expires <= now + TICKET_SECONDS
        && openssl::memcmp::eq(
            sig.as_bytes(),
            signature(account, file_id, expires).as_bytes(),
        )
}

struct Bot<'a> {
    base: &'a str,
    token: &'a str,
}
fn bot(s: &AppState) -> Result<Bot<'_>> {
    let token = s
        .settings
        .telegram_bot_token
        .as_deref()
        .filter(|t| !t.is_empty())
        .ok_or_else(|| ApiError::new(503, "telegram_import_unavailable"))?;
    Ok(Bot {
        base: s.settings.telegram_api_base.trim_end_matches('/'),
        token,
    })
}
fn client() -> Result<reqwest::Client> {
    reqwest::Client::builder()
        .timeout(TIMEOUT)
        .redirect(reqwest::redirect::Policy::none())
        .build()
        .map_err(|_| ApiError::new(502, "telegram_unreachable"))
}
impl Bot<'_> {
    /// One Bot API method; Telegram's `{ok, result}` / `{ok:false, description}` answer.
    async fn method(&self, name: &str, query: &[(&str, &str)]) -> Result<Value> {
        let response = client()?
            .get(format!("{}/bot{}/{name}", self.base, self.token))
            .query(query)
            .send()
            .await
            .map_err(|_| ApiError::new(502, "telegram_unreachable"))?;
        let status = response.status().as_u16();
        let bytes = response
            .bytes()
            .await
            .map_err(|_| ApiError::new(502, "telegram_unreachable"))?;
        let body: Value =
            serde_json::from_slice(&bytes).map_err(|_| ApiError::new(502, "telegram_error"))?;
        if body["ok"] == true {
            return Ok(body["result"].clone());
        }
        let description = body["description"].as_str().unwrap_or("");
        Err(match status {
            // Unknown, deleted or misspelt packs: Telegram says STICKERSET_INVALID.
            400 if description.contains("STICKERSET_INVALID")
                || description.contains("not found") =>
            {
                ApiError::new(404, "sticker_pack_not_found")
            }
            429 => {
                let retry = body["parameters"]["retry_after"].as_u64().unwrap_or(30);
                ApiError::new(503, "telegram_busy").retry_after(retry)
            }
            401 | 403 | 404 => ApiError::new(503, "telegram_import_unavailable"),
            _ => ApiError::new(502, "telegram_error"),
        })
    }
}

fn format_of(sticker: &Value) -> &'static str {
    if sticker["is_animated"] == true {
        "tgs"
    } else if sticker["is_video"] == true {
        "webm"
    } else {
        "webp"
    }
}

/// The pack as the device needs it to import: no file paths and no bot token, only file ids
/// with tickets. Packs larger than the per-pack limit are cut at the limit (`truncated`).
pub fn describe(set: &Value, account: &str, per_pack: usize, now: u64) -> Result<Value> {
    let name = set["name"].as_str().unwrap_or("");
    let stickers = set["stickers"]
        .as_array()
        .ok_or_else(|| ApiError::new(502, "telegram_error"))?;
    let expires = now + TICKET_SECONDS;
    let file = |id: &str| json!({"file_id": id, "ticket": ticket(account, id, expires)});
    let items: Vec<Value> = stickers
        .iter()
        .filter_map(|st| {
            let id = st["file_id"].as_str().filter(|id| valid_file_id(id))?;
            let mut item = file(id);
            item["format"] = json!(format_of(st));
            item["emoji"] = json!(st["emoji"]
                .as_str()
                .unwrap_or("")
                .chars()
                .take(8)
                .collect::<String>());
            item["width"] = json!(st["width"].as_u64().unwrap_or(512));
            item["height"] = json!(st["height"].as_u64().unwrap_or(512));
            item["size"] = st["file_size"].clone();
            if let Some(thumb) = st["thumbnail"]["file_id"]
                .as_str()
                .or(st["thumb"]["file_id"].as_str())
                .filter(|id| valid_file_id(id))
            {
                item["thumbnail"] = file(thumb);
            }
            Some(item)
        })
        .take(per_pack)
        .collect();
    Ok(json!({
        "name": name,
        "title": set["title"].as_str().unwrap_or(name).chars().take(64).collect::<String>(),
        "sticker_type": set["sticker_type"].as_str().unwrap_or("regular"),
        "link": format!("https://t.me/addstickers/{name}"),
        "total": stickers.len(),
        "truncated": stickers.len() > per_pack,
        "stickers": items,
    }))
}

async fn sticker_set(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(name): Path<String>,
) -> Result<Json<Value>> {
    let a = current(&s, &h).await?;
    if !valid_set_name(&name) {
        return Err(ApiError::invalid("invalid_sticker_link"));
    }
    let limits = &s.settings.limits.stickers;
    check(
        &s,
        &[Subject {
            scope: "telegram-sets",
            who: &a.id,
            window: &limits.telegram_sets,
        }],
        "telegram_rate_limited",
    )
    .await?;
    let set = bot(&s)?.method("getStickerSet", &[("name", &name)]).await?;
    Ok(Json(describe(
        &set,
        &a.id,
        limits.per_pack as usize,
        now(),
    )?))
}

#[derive(Deserialize)]
struct FileQuery {
    ticket: String,
}
async fn sticker_file(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(file_id): Path<String>,
    Query(q): Query<FileQuery>,
) -> Result<Response> {
    let a = current(&s, &h).await?;
    if !valid_file_id(&file_id) || !ticket_valid(&a.id, &file_id, &q.ticket, now()) {
        return Err(ApiError::new(403, "invalid_ticket"));
    }
    check(
        &s,
        &[Subject {
            scope: "telegram-files",
            who: &a.id,
            window: &s.settings.limits.stickers.telegram_files,
        }],
        "telegram_rate_limited",
    )
    .await?;
    let bot = bot(&s)?;
    let file = bot.method("getFile", &[("file_id", &file_id)]).await?;
    let path = file["file_path"].as_str().unwrap_or("");
    // Only sticker files and their thumbnails, never anything else the bot can reach.
    if !(path.starts_with("stickers/") || path.starts_with("thumbnails/"))
        || path.contains("..")
        || file["file_size"].as_u64().unwrap_or(0) > MAX_FILE as u64
    {
        return Err(ApiError::new(422, "not_a_sticker_file"));
    }
    let mut response = client()?
        .get(format!("{}/file/bot{}/{path}", bot.base, bot.token))
        .send()
        .await
        .map_err(|_| ApiError::new(502, "telegram_unreachable"))?;
    if !response.status().is_success() {
        return Err(ApiError::new(502, "telegram_error"));
    }
    let mut data = Vec::new();
    while let Some(chunk) = response
        .chunk()
        .await
        .map_err(|_| ApiError::new(502, "telegram_unreachable"))?
    {
        if data.len() + chunk.len() > MAX_FILE {
            return Err(ApiError::new(422, "not_a_sticker_file"));
        }
        data.extend_from_slice(&chunk);
    }
    Ok(Response::builder()
        .header(header::CONTENT_TYPE, "application/octet-stream")
        .header(header::CACHE_CONTROL, "no-store")
        .body(Body::from(data))
        .expect("binary response"))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn names_and_tickets() {
        assert!(valid_set_name("Animals_by_somebot"));
        assert!(!valid_set_name("9lives"));
        assert!(!valid_set_name("a/../b"));
        assert!(!valid_set_name(""));
        let t = ticket("acct", "FILEID_123", 1000);
        assert!(ticket_valid("acct", "FILEID_123", &t, 900));
        assert!(!ticket_valid("other", "FILEID_123", &t, 900));
        assert!(!ticket_valid("acct", "FILEID_124", &t, 900));
        assert!(!ticket_valid("acct", "FILEID_123", &t, 1001));
        assert!(!ticket_valid("acct", "FILEID_123", "5000.abc", 900));
    }

    #[test]
    fn describes_all_formats_and_truncates() {
        let set = json!({"name":"fixture_pack","title":"Fixture pack","sticker_type":"regular","stickers":[
            {"file_id":"STATIC_0001","emoji":"😀","width":512,"height":512,"is_animated":false,"is_video":false,"thumbnail":{"file_id":"THUMB_0001"}},
            {"file_id":"ANIMATED_01","emoji":"🎉","width":512,"height":512,"is_animated":true,"is_video":false},
            {"file_id":"VIDEO_00001","emoji":"🐝","width":512,"height":480,"is_animated":false,"is_video":true},
        ]});
        let d = describe(&set, "acct", 2, 0).unwrap();
        assert_eq!(d["total"], 3);
        assert_eq!(d["truncated"], true);
        assert_eq!(d["stickers"][0]["format"], "webp");
        assert_eq!(d["stickers"][1]["format"], "tgs");
        assert_eq!(d["stickers"][0]["thumbnail"]["file_id"], "THUMB_0001");
        assert_eq!(d["link"], "https://t.me/addstickers/fixture_pack");
        assert!(!d.to_string().contains("file_path"));
    }
}

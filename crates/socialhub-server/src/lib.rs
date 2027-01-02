pub mod about_story;
pub mod account_changes;
pub mod account_security;
pub mod ai_detect;
pub mod ai_recheck;
mod anonymous;
pub mod api;
pub mod apns;
pub mod audio_moderation;
pub mod audit;
pub mod authenticator;
mod beta_csam;
pub mod billing;
pub mod calls;
mod catalog_map_images;
pub mod chat;
mod chat_media_retirement;
pub mod checkins;
pub mod community;
pub mod community_catalog;
pub mod community_quorum;
pub mod community_review;
pub mod conference_feeds;
mod connection_codes;
mod contact_buckets;
mod contact_discovery;
pub mod crosspost;
pub mod csam;
mod csam_video;
pub mod data_requests;
pub mod diagnostic_reports;
pub mod directory;
pub mod email;
pub mod error;
pub mod event_guard;
pub mod franking;
pub mod gatherings;
pub mod group_links;
pub mod guest_limit;
pub mod http;
pub mod i18n;
pub mod image_limits;
pub mod interests;
pub mod invite_links;
pub mod key_release;
pub mod legal;
pub mod limits;
pub mod login;
pub mod media;
mod media_sync;
pub mod message_requests;
pub mod moderation;
pub mod moderation_flow;
pub mod notices;
pub mod notifications;
pub mod numbers;
pub mod pairing;
pub mod passkeys;
mod password_reset;
mod photo_app_attest;
mod photo_confirmation;
mod post_polls;
pub mod privacy;
mod private_profile;
pub mod profile_image_backfill;
pub mod profile_images;
pub mod profile_links;
pub mod profile_pictures;
pub mod provider_health;
pub mod push_test;
mod qr_keys;
pub mod quota;
pub mod records;
pub mod relay;
pub mod reminders;
pub mod reports;
pub mod security;
mod share_links;
mod short_links;
pub mod signup_access;
pub mod social;
pub mod space_photos;
pub mod spaces;
pub mod state;
pub mod storage;
pub mod strikes;
pub mod telegram_stickers;
pub mod test_accounts;
pub mod verification;
pub mod webpush;
pub mod worker;
use axum::{
    body::{to_bytes, Body},
    extract::Request,
    http::{HeaderValue, StatusCode},
    middleware::{self, Next},
    response::{IntoResponse, Response},
    Router,
};
pub use state::{AppState, Settings};
pub fn app(state: AppState) -> Router {
    let origins: Vec<HeaderValue> = state
        .settings
        .cors_origins
        .iter()
        .filter_map(|v| v.parse().ok())
        .collect();
    Router::new()
        .merge(api::router())
        .merge(billing::router())
        .merge(anonymous::router())
        .merge(connection_codes::router())
        .merge(qr_keys::router())
        .merge(invite_links::router())
        .merge(directory::router())
        .merge(diagnostic_reports::router())
        .merge(contact_discovery::router())
        .merge(contact_buckets::router())
        .merge(profile_links::router())
        .merge(message_requests::router())
        .merge(private_profile::router())
        .merge(key_release::router())
        .merge(records::router())
        .merge(telegram_stickers::router())
        .merge(reminders::router())
        .merge(push_test::router())
        .merge(notifications::router())
        .merge(media::router())
        .merge(social::router())
        .merge(post_polls::router())
        .merge(crosspost::router())
        .merge(share_links::router())
        .merge(short_links::router())
        .merge(gatherings::router())
        .merge(event_guard::router())
        .merge(checkins::router())
        .merge(catalog_map_images::router())
        .merge(reports::router())
        .merge(notices::router())
        .merge(data_requests::router())
        .merge(strikes::router())
        .merge(quota::router())
        .merge(profile_images::router())
        .merge(photo_confirmation::router())
        .merge(photo_app_attest::router())
        .merge(profile_pictures::router())
        .merge(interests::router())
        .merge(spaces::router())
        .merge(conference_feeds::router())
        .merge(space_photos::router())
        .merge(chat::router())
        .merge(relay::router())
        .merge(group_links::router())
        .merge(community::router())
        .merge(calls::router())
        .merge(pairing::router())
        .merge(passkeys::router())
        .merge(password_reset::router())
        .merge(authenticator::router())
        .merge(login::router())
        .merge(privacy::router())
        .merge(account_security::router())
        .merge(account_changes::router())
        .merge(i18n::router())
        .merge(email::optional::router())
        .fallback_service(
            tower_http::services::ServeDir::new(
                std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../../web"),
            )
            .append_index_html_on_directories(true),
        )
        .layer(
            tower_http::cors::CorsLayer::new()
                .allow_origin(origins)
                .allow_methods([
                    axum::http::Method::GET,
                    axum::http::Method::POST,
                    axum::http::Method::PUT,
                    axum::http::Method::PATCH,
                    axum::http::Method::DELETE,
                ])
                .allow_headers([
                    axum::http::header::AUTHORIZATION,
                    axum::http::header::CONTENT_TYPE,
                    // A browser that links itself polls its pairing with this token.
                    axum::http::HeaderName::from_static("x-pair-token"),
                    axum::http::HeaderName::from_static("x-pair-id"),
                    // The signed-in device (docs/specs/account-security.md).
                    axum::http::HeaderName::from_static("x-socialhub-device"),
                    axum::http::HeaderName::from_static("x-socialhub-platform"),
                    // Test runs mark the accounts they create (docs/specs/test-accounts.md).
                    axum::http::HeaderName::from_static(crate::test_accounts::TEST_ACCOUNT_HEADER),
                ]),
        )
        .layer(middleware::from_fn(boundaries))
        .layer(axum::extract::DefaultBodyLimit::max(21 * 1024 * 1024))
        .with_state(state)
}
async fn boundaries(req: Request, next: Next) -> Response {
    const MAX: usize = 21 * 1024 * 1024;
    if let Some(length) = req.headers().get("content-length") {
        if length
            .to_str()
            .ok()
            .filter(|l| !l.is_empty() && l.bytes().all(|b| b.is_ascii_digit()))
            .and_then(|l| l.parse::<usize>().ok())
            .is_none_or(|l| l > MAX)
        {
            return StatusCode::PAYLOAD_TOO_LARGE.into_response();
        }
    }
    let (parts, body) = req.into_parts();
    let body = match to_bytes(body, MAX).await {
        Ok(b) => b,
        Err(_) => {
            return (
                StatusCode::PAYLOAD_TOO_LARGE,
                axum::Json(serde_json::json!({"detail":"body_too_large"})),
            )
                .into_response()
        }
    };
    let mut response = next.run(Request::from_parts(parts, Body::from(body))).await;
    for(k,v)in [("cache-control","no-store"),("x-content-type-options","nosniff"),("referrer-policy","no-referrer"),("content-security-policy","default-src 'self'; script-src 'self' 'wasm-unsafe-eval'; style-src 'self'; connect-src 'self'; frame-ancestors 'none'; base-uri 'none'; form-action 'self'")]{response.headers_mut().insert(axum::http::HeaderName::from_static(k),HeaderValue::from_static(v));}
    response
}

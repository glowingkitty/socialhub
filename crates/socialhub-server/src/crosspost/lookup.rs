//! Finds a post in Buffer whose delivery is unclear (a timeout, a broken connection, a server
//! error or an interrupted job), so it is never created a second time. Buffer's API has no
//! idempotency key: the channel, the text and the creation time identify the post.
use super::{delivery, failure_text, Buffer, Outcome, Row, COLUMNS};
use crate::error::Result;
use chrono::{DateTime, Duration, Utc};
use serde_json::{json, Value};
use sqlx::PgPool;

const POSTS: &str = "query FindPosts($after: String, $input: PostsInput!) { posts(first: 50, after: $after, input: $input) { edges { node { id status text createdAt dueAt externalLink error { message } } } pageInfo { hasNextPage endCursor } } }";
const PAGES: usize = 10;

pub(super) enum Found {
    /// Buffer has the post: its state there.
    Yes(Outcome),
    /// Every post that could be it was read, and it isn't there.
    No,
    /// Buffer couldn't say. Never treat this as "not sent".
    Unknown(String),
}

/// The text without white space and links, which services may rewrite.
fn plain(text: &str) -> String {
    text.split_whitespace()
        .filter(|word| !word.contains("://"))
        .collect()
}

fn time(value: &Value) -> Option<DateTime<Utc>> {
    DateTime::parse_from_rfc3339(value.as_str()?)
        .ok()
        .map(|at| at.with_timezone(&Utc))
}

/// Whether a Buffer post was made for this row (and not for another time of the same post).
fn matches(node: &Value, row: &Row, text: &str, scheduled: Option<DateTime<Utc>>) -> bool {
    let due = time(&node["dueAt"]);
    plain(node["text"].as_str().unwrap_or("")) == plain(text)
        && time(&node["createdAt"]).is_some_and(|at| at >= row.created_at - Duration::minutes(1))
        && match scheduled {
            Some(at) => due.is_some_and(|due| (due - at).num_seconds().abs() <= 60),
            None => {
                row.mode != "now"
                    || node["status"] != "scheduled"
                    || due.is_none_or(|due| due <= Utc::now() + Duration::minutes(10))
            }
        }
}

/// Look for the row's post in Buffer. `taken`: Buffer posts that belong to other posts.
pub(super) async fn find(
    buffer: &Buffer,
    row: &Row,
    text: &str,
    scheduled: Option<DateTime<Utc>>,
    taken: &[String],
) -> Found {
    let since = row.created_at - Duration::minutes(1);
    let (mut after, mut refused) = (Value::Null, None);
    let mut last: Option<DateTime<Utc>> = None;
    let mut newest_first = true;
    for _ in 0..PAGES {
        let data = match buffer
            .graphql(
                POSTS,
                json!({"after": after, "input": {
                    "organizationId": row.organization_id,
                    "filter": {"channelIds": [row.channel_id]},
                }}),
            )
            .await
        {
            Ok(data) => data,
            Err(error) => return Found::Unknown(failure_text(&error)),
        };
        let Some(edges) = data["posts"]["edges"].as_array() else {
            return Found::Unknown("Buffer didn’t list its posts.".into());
        };
        for node in edges.iter().map(|edge| &edge["node"]) {
            match time(&node["createdAt"]) {
                Some(at) => {
                    newest_first &= last.is_none_or(|last| at <= last);
                    last = Some(at);
                }
                None => newest_first = false,
            }
            if node["id"]
                .as_str()
                .is_some_and(|id| taken.iter().any(|t| t == id))
                || !matches(node, row, text, scheduled)
            {
                continue;
            }
            match delivery(node) {
                Some(outcome) if outcome.status == "failed" => refused = Some(outcome),
                Some(outcome) => return Found::Yes(outcome),
                None => return Found::Unknown("Buffer’s answer was incomplete.".into()),
            }
        }
        // The docs name no sort order, so older pages are skipped only when it was observed.
        let page = &data["posts"]["pageInfo"];
        let past = edges.len() > 1 && newest_first && last.is_some_and(|last| last < since);
        if page["hasNextPage"] == false || past {
            return refused.map_or(Found::No, Found::Yes);
        }
        after = page["endCursor"].clone();
        if !after.is_string() {
            break;
        }
    }
    Found::Unknown("Buffer has too many posts to check. Look for this post in Buffer.".into())
}

/// Buffer posts already recorded for the author's other posts on this channel.
pub(super) async fn taken(
    pool: &PgPool,
    author: &str,
    post: &str,
    row: &Row,
) -> Result<Vec<String>> {
    Ok(sqlx::query_scalar(
        "SELECT remote_id FROM crossposts
         WHERE author_id=$1 AND channel_id=$2 AND post_id<>$3 AND remote_id IS NOT NULL",
    )
    .bind(author)
    .bind(&row.channel_id)
    .bind(post)
    .fetch_all(pool)
    .await?)
}

pub(super) struct Unclear<'a> {
    pub post: &'a str,
    pub author: &'a str,
    pub text: &'a str,
    pub channels: &'a [String],
    pub scheduled: Option<DateTime<Utc>>,
}

/// Settle deliveries with an unclear result by asking Buffer; nothing is ever sent here.
/// `fresh`: also rows that became unclear just now. `decide`: "not in Buffer" is final, which
/// allows a retry. Rows of an interrupted job (no sign of life for ten minutes) count as unclear.
pub(super) async fn settle(
    pool: &PgPool,
    buffer: &Buffer,
    unclear: &Unclear<'_>,
    fresh: bool,
    decide: bool,
) -> Result<()> {
    let rows: Vec<Row> = sqlx::query_as(&format!(
        "SELECT {COLUMNS} FROM crossposts WHERE post_id=$1 AND author_id=$2 AND status='sending'
           AND service NOT IN ('discord','telegram')
           AND (cardinality($3::text[]) = 0 OR channel_id = ANY($3::text[]))
           AND ((message IS NOT NULL AND ($4 OR updated_at < now() - interval '1 minute'))
                OR updated_at < now() - interval '10 minutes')"
    ))
    .bind(unclear.post)
    .bind(unclear.author)
    .bind(unclear.channels)
    .bind(fresh)
    .fetch_all(pool)
    .await?;
    for row in rows {
        let known = taken(pool, unclear.author, unclear.post, &row).await?;
        let outcome = match find(buffer, &row, unclear.text, unclear.scheduled, &known).await {
            Found::Yes(outcome) => outcome,
            Found::No if decide => {
                Outcome::failed("Buffer doesn’t have this post, so it wasn’t sent.".into())
            }
            Found::No => continue,
            Found::Unknown(reason) => Outcome::unclear(reason, row.due_at),
        };
        super::save(
            pool,
            Some(buffer),
            unclear.post,
            unclear.author,
            &row.channel_id,
            &outcome,
        )
        .await?;
    }
    Ok(())
}

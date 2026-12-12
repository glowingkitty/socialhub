use crate::{
    api::ApiJson,
    error::{ApiError, Result},
    security::{current, current_device, opaque_id},
    social::{hidden, published, Post},
    state::AppState,
};
use axum::{
    extract::{Path, State},
    http::{header, HeaderMap},
    routing::get,
    Json, Router,
};
use serde::Deserialize;
use serde_json::{json, Value};
use sqlx::PgConnection;
use std::collections::HashSet;

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Poll {
    questions: Vec<Question>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Question {
    prompt: String,
    options: Vec<String>,
}

fn valid_label(text: &str, max: usize) -> bool {
    !text.is_empty()
        && text.trim() == text
        && text.chars().count() <= max
        && !text.chars().any(char::is_control)
}

fn parse_poll(body: &Value) -> Result<Poll> {
    let bad = || ApiError::invalid("invalid_post_poll");
    let poll: Poll = serde_json::from_value(body.clone()).map_err(|_| bad())?;
    if !(1..=5).contains(&poll.questions.len()) {
        return Err(bad());
    }
    for question in &poll.questions {
        let distinct: HashSet<_> = question
            .options
            .iter()
            .map(|option| option.to_lowercase())
            .collect();
        if !valid_label(&question.prompt, 160)
            || !(2..=6).contains(&question.options.len())
            || distinct.len() != question.options.len()
            || !question
                .options
                .iter()
                .all(|option| valid_label(option, 80))
        {
            return Err(bad());
        }
    }
    Ok(poll)
}

pub(crate) fn validate(poll: &Value) -> Result<()> {
    parse_poll(poll).map(|_| ())
}

pub fn router() -> Router<AppState> {
    Router::new().route("/posts/{id}/poll", get(results).put(vote))
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Vote {
    answers: Vec<i32>,
}

async fn open_poll(connection: &mut PgConnection, id: &str, reader: Option<&str>) -> Result<Poll> {
    opaque_id(id)?;
    let post: Post = sqlx::query_as("SELECT * FROM posts WHERE id=$1 FOR SHARE")
        .bind(id)
        .fetch_optional(&mut *connection)
        .await?
        .ok_or_else(ApiError::unavailable)?;
    if post.kind != "post"
        || post.parent_id.is_some()
        || post.visibility != "public"
        || !published(&post)
        || post.payload["poll"].is_null()
    {
        return Err(ApiError::unavailable());
    }
    if let Some(reader) = reader {
        if hidden(&mut *connection, reader, id).await? {
            return Err(ApiError::unavailable());
        }
    } else {
        let author = crate::social::account(&mut *connection, &post.author_id, false).await?;
        if post.status != "published" || author.synthetic || author.username.is_none() {
            return Err(ApiError::unavailable());
        }
    }
    parse_poll(&post.payload["poll"])
}

async fn count_votes(
    connection: &mut PgConnection,
    id: &str,
    poll: &Poll,
    reader: Option<&str>,
) -> Result<Value> {
    let mut totals: Vec<Vec<i64>> = poll
        .questions
        .iter()
        .map(|q| vec![0; q.options.len()])
        .collect();
    let (rows, own): (Value, Option<Vec<i32>>) = sqlx::query_as(
        "SELECT coalesce((SELECT jsonb_agg(tallies) FROM (
             SELECT answer.question, answer.choice, count(*) AS total
             FROM post_poll_votes v, unnest(v.answers) WITH ORDINALITY AS answer(choice,question)
             WHERE v.post_id=$1 GROUP BY answer.question, answer.choice
         ) tallies), '[]'::jsonb),
         (SELECT answers FROM post_poll_votes WHERE post_id=$1 AND account_id=$2)",
    )
    .bind(id)
    .bind(reader)
    .fetch_one(&mut *connection)
    .await?;
    for row in rows.as_array().into_iter().flatten() {
        let (Some(question), Some(choice), Some(count)) = (
            row["question"]
                .as_u64()
                .and_then(|ordinal| ordinal.checked_sub(1)),
            row["choice"].as_u64(),
            row["total"].as_i64(),
        ) else {
            continue;
        };
        if let Some(total) = totals
            .get_mut(question as usize)
            .and_then(|row| row.get_mut(choice as usize))
        {
            *total = count;
        }
    }
    Ok(json!({"totals":totals,"answers":own}))
}

async fn results(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
) -> Result<Json<Value>> {
    let reader = if h.contains_key(header::AUTHORIZATION) {
        Some(current_device(&s, &h).await?)
    } else {
        None
    };
    let reader = reader.as_ref().map(|value| value.id.as_str());
    let mut tx = s.pool.begin().await?;
    let poll = open_poll(&mut tx, &id, reader).await?;
    let result = count_votes(&mut tx, &id, &poll, reader).await?;
    tx.commit().await?;
    Ok(Json(result))
}

async fn vote(
    State(s): State<AppState>,
    h: HeaderMap,
    Path(id): Path<String>,
    ApiJson(vote): ApiJson<Vote>,
) -> Result<Json<Value>> {
    let voter = current(&s, &h).await?;
    let mut tx = s.pool.begin().await?;
    let poll = open_poll(&mut tx, &id, Some(&voter.id)).await?;
    if vote.answers.len() != poll.questions.len()
        || !vote
            .answers
            .iter()
            .zip(&poll.questions)
            .all(|(&choice, question)| {
                usize::try_from(choice).is_ok_and(|index| index < question.options.len())
            })
    {
        return Err(ApiError::invalid("invalid_post_poll_answers"));
    }
    sqlx::query(
        "INSERT INTO post_poll_votes(post_id,account_id,answers) VALUES($1,$2,$3)
         ON CONFLICT(post_id,account_id) DO UPDATE SET answers=excluded.answers",
    )
    .bind(&id)
    .bind(&voter.id)
    .bind(&vote.answers)
    .execute(&mut *tx)
    .await?;
    let result = count_votes(&mut tx, &id, &poll, Some(&voter.id)).await?;
    tx.commit().await?;
    Ok(Json(result))
}

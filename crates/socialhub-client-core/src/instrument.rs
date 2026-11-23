//! Request accounting for benchmarks and debug panels: wraps any `Transport` and counts
//! requests, bytes and time per path template (ids collapsed, e.g. `/records/:id`).
use crate::{Request, Response, Transport};
use anyhow::Result;
use serde_json::{json, Value};
use std::{collections::BTreeMap, time::Instant};

#[derive(Default, Clone, Debug)]
pub struct Stats {
    pub requests: u64,
    pub bytes_up: u64,
    pub bytes_down: u64,
    pub micros: u128,
}
pub struct Counting<T: Transport> {
    pub inner: T,
    pub total: Stats,
    pub by_path: BTreeMap<String, Stats>,
}
impl<T: Transport> Counting<T> {
    pub fn new(inner: T) -> Self {
        Self {
            inner,
            total: Stats::default(),
            by_path: BTreeMap::new(),
        }
    }
    pub fn reset(&mut self) {
        self.total = Stats::default();
        self.by_path.clear();
    }
    pub fn report(&self) -> Value {
        let row = |s: &Stats| json!({"requests":s.requests,"bytes_up":s.bytes_up,"bytes_down":s.bytes_down,"ms":s.micros as f64/1000.0});
        json!({"total":row(&self.total),"by_path":self.by_path.iter().map(|(k,v)|(k.clone(),row(v))).collect::<serde_json::Map<_,_>>()})
    }
}
/// `/media/3f2c…/chunks/4` → `/media/:id/chunks/:n`.
pub fn template(path: &str) -> String {
    path.split('/')
        .map(|p| {
            if uuid::Uuid::parse_str(p).is_ok() {
                ":id"
            } else if !p.is_empty() && p.bytes().all(|b| b.is_ascii_digit()) {
                ":n"
            } else {
                p
            }
        })
        .collect::<Vec<_>>()
        .join("/")
}
impl<T: Transport> Transport for Counting<T> {
    fn request(&mut self, request: Request) -> Result<Response> {
        let key = format!("{} {}", request.method, template(&request.path));
        let up = upload_size(&request);
        let start = Instant::now();
        let response = self.inner.request(request);
        let micros = start.elapsed().as_micros();
        let down = response.as_ref().map(|r| r.body.len()).unwrap_or(0);
        for s in [&mut self.total, self.by_path.entry(key).or_default()] {
            s.requests += 1;
            s.bytes_up += up as u64;
            s.bytes_down += down as u64;
            s.micros += micros;
        }
        response
    }
    fn request_many(&mut self, requests: Vec<Request>, parallel: usize) -> Vec<Result<Response>> {
        let keys: Vec<(String, usize)> = requests
            .iter()
            .map(|r| {
                (
                    format!("{} {}", r.method, template(&r.path)),
                    upload_size(r),
                )
            })
            .collect();
        let start = Instant::now();
        let responses = self.inner.request_many(requests, parallel);
        // Wall time of the whole group, split evenly (the requests overlapped).
        let micros = start.elapsed().as_micros() / keys.len().max(1) as u128;
        for ((key, up), response) in keys.into_iter().zip(&responses) {
            let down = response.as_ref().map(|r| r.body.len()).unwrap_or(0);
            for s in [&mut self.total, self.by_path.entry(key).or_default()] {
                s.requests += 1;
                s.bytes_up += up as u64;
                s.bytes_down += down as u64;
                s.micros += micros;
            }
        }
        responses
    }
}
fn upload_size(request: &Request) -> usize {
    request
        .json
        .as_ref()
        .map(|j| serde_json::to_vec(j).map(|v| v.len()).unwrap_or(0))
        .unwrap_or(0)
        + request.body.as_ref().map(Vec::len).unwrap_or(0)
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn paths_collapse_ids() {
        assert_eq!(
            template("/media/3f2c4b1e-8a9d-4c3b-9e2f-1a2b3c4d5e6f/chunks/12"),
            "/media/:id/chunks/:n"
        );
        assert_eq!(template("/records/changes"), "/records/changes");
    }
}

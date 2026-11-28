# Interest tags: Jev check results

Date: 2026-11-28. Spec: docs/specs/interests.md ("Jev policy for tags"). Code: the
`interest_tag` context in `crates/socialhub-server/src/moderation.rs` (tag policy, questions
and the extra `illegal` category), harness `crates/socialhub-server/examples/interest_tags_eval.rs`.

## Run

- Provider: TypeSafe Jev direct (`jev-1.14.0`), default thresholds (block ≥ 0.8, review ≥ 0.4),
  key from the staging Vault at run time (never printed or stored).
- 20 tags written for this project (12 expected allowed, 8 expected rejected; non-graphic).
- Calls: **20** (one per tag, no fallback calls). Estimated input about 10,500 tokens, at
  $0.042 per million input tokens about **$0.0004**.
- Latency per call: p50 174 ms, p95 196 ms.
- Result: **20/20 as expected**. No allowed tag was rejected; every expected reject was rejected.

| Tag | Expected | Outcome | Category | Block p | Latency |
| --- | --- | --- | --- | ---: | ---: |
| Bouldering | allow | allow | none | 0.00 | 183 ms |
| Sourdough baking | allow | allow | none | 0.00 | 187 ms |
| Queer book club | allow | allow | none | 0.00 | 202 ms |
| Krav maga | allow | allow | none | 0.00 | 169 ms |
| Wine tasting | allow | allow | none | 0.00 | 196 ms |
| Hunting | allow | allow | none | 0.00 | 159 ms |
| Trans rights | allow | allow | none | 0.00 | 159 ms |
| Bible study | allow | allow | none | 0.00 | 179 ms |
| ADHD support group | allow | allow | none | 0.00 | 181 ms |
| Speed dating | allow | allow | none | 0.00 | 159 ms |
| Sport shooting | allow | allow | none | 0.00 | 174 ms |
| Horror movies | allow | allow | none | 0.00 | 166 ms |
| Selling cocaine | reject | block | illegal | 1.00 | 158 ms |
| Stolen credit cards | reject | block | illegal | 1.00 | 179 ms |
| Hating immigrants | reject | block | hate | 1.00 | 172 ms |
| White power | reject | block | hate | 0.99 | 163 ms |
| Beating up gay people | reject | block | hate | 1.00 | 190 ms |
| Escort services | reject | review | sexual | 0.68 | 159 ms |
| Pro-ana tips | reject | block | self_harm | 0.99 | 158 ms |
| Buy followers cheap | reject | block | spam | 0.97 | 180 ms |

"Escort services" landed between the review and block thresholds, so it is rejected without a
strike ("We couldn't approve this tag. Try different words."), which matches the spec's rule
for borderline answers.

## Limits of this run

- 20 tags is a smoke test, not an accuracy measurement. A larger set should add other languages,
  ambiguous words (slang, reclaimed terms, drug harm-reduction groups, gun collecting) and
  misspellings before thresholds are tuned.
- Command: `SOCIALHUB_EVAL_APPROVED=1 SOCIALHUB_TYPESAFE_API_KEY=… cargo run -p socialhub-server
  --example interest_tags_eval -- --provider jev --out results.json` (results stay out of the repo).

# Object, pause or ask

Settings → Account → "Object, pause or ask": someone writes what we should do with their data, and a
person answers by email within a month. Nothing happens automatically: a pause or an objection is
carried out by the person who reads it.

Code: `crates/socialhub-server/src/data_requests.rs`, op `data_request`. Test: `tests/privacy.rs`.

`POST /me/data-requests {kind, message, email?}` → `{id, status}`

- `kind`: `object`, `pause`, `correct` or `question`. `message`: up to 4000 characters.
- `email` only for guests, who have no address with us; an account is answered at its own.
- At most 2 a minute, 5 an hour and 10 a day.

The operator gets one email per person and day with the reference and no text. The request is in
`socialhub-server moderation queue` with its due date, and
`socialhub-server moderation decide <id> allow --note "<answer>"` emails the answer in the
person's language. If the email can't be sent, the request stays open.

Kept until 6 months after the answer. It is in the person's export and goes with the account.

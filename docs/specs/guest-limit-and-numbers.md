# Guest limit, numbers and warnings

Owner, 1 January 2027: a safety guard in case things go wrong. Code: `guest_limit.rs`,
`numbers.rs`; migration `0170`; tests `tests/guest_limit.rs`.

## Guest limit

- At most **500 guest profiles**. The number is the `guests` row of `server_limits`. It changes on the
  running server, at once and without a release:
  `app-secret guest-limit` shows it, `app-secret guest-limit set 800` changes it (after YES). Underneath:
  `socialhub-server guest-limit show | set N --operator NAME --reason TEXT`. Each change is a row in
  `moderator_audit` (who, from, to, why). There is no route for it in the API.
- What counts: accounts without an email. A guest who signs up or is deleted frees the place at once.
  Our own test runs (the secret test header) neither take nor need a place.
- Accounts are never limited by it. Existing guests go on working, also when the limit is lowered
  below their number.
- Every way to become a guest (first message after a scan, joining an event, a group link, showing
  one's own code) ends in `POST /auth/device/register`. It locks the row, counts, then inserts, so
  parallel registrations are counted one after the other.
- The registration challenge looks too, without the lock, so a phone doesn't calculate for nothing.

### The answer

`403 {"detail":"guest_signup_full_registration_rate_limited"}`, nothing else: no number, no limit.
Clients look for **`guest_signup_full`**, before any other code. The rest of the string is for apps
from before the limit: they find `signup_full` or `registration_rate_limited` in it and show those
sentences.

### Signing up without a place

The identity, the name and everything typed stay on the device. `signup_prepare` tries to register
the guest as before; if there is no place, `signup` creates the account directly with the same keys and
id (`signup_unregistered`). Nothing is copied and nothing gets lost. Afterwards the app repeats what
the person wanted to do. Apps from before this change can't do that from a guest identity that was never
registered: they need the update, or the web app.

`SOCIALHUB_SIGNUP_CAP` (open beta) is separate: it limits accounts with an email. While it is set,
it can turn away someone who wants Plus.

## Numbers

Shortly after midnight (Europe/Berlin) the worker adds up the day that ended and writes one row to
`daily_totals`. `socialhub-server numbers` prints them. Sums only.

| Number | From | What it can't show |
| --- | --- | --- |
| Guests, people with Plus (paid, free of charge), other accounts | `accounts`, `billing_subscriptions`, `promo_grants` | – |
| New guests | creation time | someone deleted on the same day |
| New with Plus | start of a running subscription | – |
| Active in a day, in 7 days | last seen: devices (hourly), guests (once in 24 hours) | guests per day are a **lower bound**: a guest who comes every day at the same time can be missing on some days. Seven days are right to about a day. Nothing new is stored per person for it |
| Storage: public posts, files in chats, backups, other | sizes of uploads | public profile pictures and space photos (plain files without a stored size) are missing; the database is listed on its own |
| Photos and videos checked, emails sent | `daily_counters` | retries of a check count again |
| Estimated cost of a month | below | |
| Income of a month | running subscriptions at list price, less payment fees and VAT | refunds, other VAT rates, income tax |

Test accounts are left out everywhere except storage, which costs money whoever uses it.

**Lockdown mode is not in the numbers:** the server doesn't know who uses it.

A day nobody collected is kept with `missed: true` and only the number of new guests, which can be
counted afterwards. It is never zero. A day collected after 3:00 has `late: true`: its numbers are
from that moment.

### Costs

Without VAT. `SOCIALHUB_NUMBERS` (JSON) changes single values, for example `{"server_cents": 1200}`.

| What | Value | |
| --- | --- | --- |
| Server with IPv4 and backups | €7.09 a month | real, [migration runbook](../runbooks/hetzner-migration.md), 22 Dec 2026 |
| Object storage base fee, 1 TB included | €6.49 a month | real, same source |
| Storage above that | €6.47 per TB and month | list price |
| Everything stored twice (backup) | × 2 | assumed |
| Checking a public photo, a public video | €0.0144, €0.066 | assumed from list prices ([subscriptions.md](subscriptions.md)) |
| Emails | €0 | assumed: free plan, 300 a day |
| Payment fees | web 5.7 % + €0.25, Apple 15 % | assumed |
| VAT | 19 % for everyone | assumed |

Not included: domains, the Apple developer fee, web hosting and development tools.

## Reports

Off until the owner has approved the look (`SOCIALHUB_NUMBERS` `{"reports": true}`).

- Every day at 9:00 Berlin: Discord, to `SOCIALHUB_NUMBERS_DISCORD_WEBHOOK` (its own private webhook, set by the
  owner with `app-secret set`).
- Monday from 7:00 Berlin: an email to `SOCIALHUB_ADMIN_EMAIL` with the week.

## Warnings

By email and Discord as soon as the worker sees it (it looks once a minute), at most once per cause, day
and channel.

| Cause | When |
| --- | --- |
| `guests_80`, `guests_95` | 80 % or 95 % of the limit; again after 7 days, or at once for a changed limit on another day |
| `guests_spike` | at least 20 new guests in an hour and five times the usual (average of 14 days) |
| `storage_growth`, `cost_growth` | in a week at least 1 GB or €5 a month more, and growth of more than 25 % on top of twice the growth in people |
| `report_failed` | the totals could not be collected, or a report could not be sent after 5 attempts |

A message is marked before it goes out, so a crash or a second worker can't send it twice. One that
was refused is tried again every 10 minutes, five times. If the worker itself is down, no warning can
come: then the 9:00 message is missing.

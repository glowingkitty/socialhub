**DRAFT template. Not legal advice.**

Version: 2026-12-07-draft

# SocialHub transparency report [year]

Template for the yearly report (DSA Art. 15 and 24; TCO Regulation Art. 7 if we acted on terrorist content that year). Fill it in from:

```sh
SOCIALHUB_OPERATOR="<your name>" socialhub-server legal transparency --year [year]
```

The command prints counts only, no ids or names. The counts are kept when things happen, so they stay correct after the records are deleted by retention. Counts for the time before 7 December 2026 come from the records that still existed then and may be lower than the real numbers.

## About SocialHub

SocialHub is a small, end-to-end encrypted social network run by [operator]. Chats, private posts and contacts are encrypted on people's devices; we can't read them and we don't scan them. Only public content and content someone reports is checked.

## Reports and requests

- Reports received from users: [Reports received], of which about posts [..], profiles [..], chat messages [..], message requests [..].
- Removal requests from anyone (notice form): [..]; acted on [..]; dismissed [..].
- Reports decided automatically: [..]; decided by a person: [..].
- Median time to a decision: [not measured yet].

## Our own moderation

- Public posts rejected before publishing by the automatic check: [..].
- Notices to authors about hidden posts or comments: [..].
- Strikes given: [..]; removed after an appeal or as false positives: [..].
- Suspensions: [..].
- Decisions by a person (posts, reports, requests and appeals): [..].
- Automated means: public content is checked by a moderation model and image checks before it shows (see the Privacy Policy). Accuracy: [describe how many automatic decisions a person reversed: strikes removed / strikes given].

## Appeals

- Appeals received: [..]; upheld: [..]; rejected: [..].
- Out-of-court dispute settlement: [none].

## Child sexual abuse material

- Matches with known material recorded: [..]; reported to the authority: [..].

## Orders from authorities

- Removal orders (TCO, terrorist content): [..].
- Data requests (court orders): [..], handed over / nothing held / refused: [from the audit log].
- Legal holds set on an order: [..].
- We hand over only what we have, only on a valid order, and tell the person where the law allows it (docs/legal/data-requests.md).

## Suspensions for misuse of our processes

- Accounts suspended for submitting manifestly unfounded reports (DSA Art. 23): [none].

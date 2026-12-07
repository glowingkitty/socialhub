**DRAFT for legal review. Not legal advice. Internal.**

Version: 2026-12-07-draft

# Contact points for authorities and users

The minimal legal kit (owner decision, 7 December 2026): comply with the law, collect only what is strictly needed, no proactive cooperation beyond what the law requires, no lawyer budget. This page is the operator's reference. The public contact lines are in the [Imprint](imprint.md) and the [Terms of Use](terms-of-use.md).

## Points of contact (DSA Art. 11 and 12)

- **Address:** legal@example.org [Marco: confirm the address]. One address for authorities of the member states, the European Commission, the European Board for Digital Services (Art. 11) and for users (Art. 12). It is also the contact point for removal orders under the TCO Regulation (EU) 2021/784, Art. 15.
- **Languages:** English and German.
- **Who reads it:** the operator (today Marco). Removal orders must be acted on within one hour, so the address must reach a phone with notifications. [Marco: confirm how the mailbox alerts you, and who covers holidays.]
- **Users** also have the in-app report and appeal flows and the removal request form for anyone (docs/specs/removal-requests.md). Those stay the main channel; the email is the fallback.

## What we do with a request

| It is | Runbook | Command |
|---|---|---|
| A removal order for terrorist content (TCO, one hour) | [tco-runbook.md](tco-runbook.md) | `socialhub-server legal removal-order` |
| A court order to hand over data | [data-requests.md](data-requests.md) | `socialhub-server legal data-request` |
| An order to preserve data of a named account | [data-requests.md](data-requests.md) "Preservation" | `socialhub-server legal hold-set` |
| A notice of illegal content from anyone | docs/specs/removal-requests.md | `socialhub-server moderation queue` / `decide` |
| A known-CSAM match (we report it) | [csam-and-logging.md](csam-and-logging.md) | `socialhub-server moderation csam-reported` |

Anything else (informal requests, "please could you", requests without a legal basis): answer politely that we act only on a valid order, and record nothing beyond the email itself.

## The operator and the audit log

Every `socialhub-server moderation …` and `socialhub-server legal …` command needs the operator's name, from `--operator NAME` or the `SOCIALHUB_OPERATOR` environment variable. Decisions, lifting or extending a suspension, removing a strike, marking a CSAM report, legal holds, data requests and removal orders need a reason (`--reason`, the order reference or the authority reference). Reading report evidence (`moderation queue`), an account's rejected posts (`moderation account`) or decrypting rejected media (`moderation rejected-media`) is logged before anything is shown.

Each action writes one append-only row to `moderator_audit`: who, what, which ids, the account, the reason and when. Never content. Rows can't be changed, and can only be deleted after at least one year, and not while the account is suspended or under a legal hold. `socialhub-server legal audit [--account ID]` prints them.

The person a decision is about sees that a person decided and when (the appeal's date), never who. This record also protects appeals: it shows that a person actually looked.

## Yearly transparency report

Once a year, run `socialhub-server legal transparency --year YYYY` and fill in [transparency-report.md](transparency-report.md). The counts hold numbers only, no ids or names. They are counted when things happen, so they stay correct after the records themselves are deleted by retention.

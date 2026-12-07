**DRAFT for legal review. Not legal advice. Internal.**

Version: 2026-12-07-draft

# Data requests from authorities and legal holds

Policy (owner decision, 7 December 2026): privacy first. We comply with the law, collect only what is strictly needed and do not cooperate proactively beyond what the law requires.

## The rules

1. **Only a valid court order** (or another binding legal order that the law makes equivalent, such as an order under the German Code of Criminal Procedure or a European Production Order under Regulation (EU) 2023/1543). No data on informal requests, emails from the police without an order, or "voluntary" cooperation. Exception: an emergency where someone's life is in danger is handled under DSA Art. 18 (we inform the authorities ourselves) and still logged here. [Lawyer: confirm which order types are binding for us, including §§ 22–24 TDDDG and § 174 TKG if SocialHub counts as an interpersonal communications service.]
2. **Verify it** like a removal order (docs/legal/tco-runbook.md step 2): the issuing court or authority, the signature, the official channel. Call back on a published number when in doubt.
3. **Hand over only what exists.** We never start collecting anything because of a request. What exists is listed in [data-inventory.md](data-inventory.md). In short: account email and username, sign-up and last-seen times, the social graph (who is connected to whom), message metadata for 30 days (conversation, sender, time, size; the content is end-to-end encrypted and we can't read it), public posts, reports and moderation records. No IP addresses are stored. Chats, private posts, contacts and keys are encrypted and unreadable to us.
4. **Hand over only what the order names**: the account, the data types and the time range. If the order asks for more than exists, say so.
5. **Tell the person** about the request where the law allows it, after the order or the law no longer forbids it. Send them a copy of what was handed over.
6. **Record it** in the moderator audit log (below) and count it for the yearly transparency report.

## Commands

```sh
export SOCIALHUB_OPERATOR="<your name>"
# Record the request and its outcome; with --export, write what the server holds for the
# account (the same rows as the person's own "Export my data", or the preserved copy of a
# deleted held account) to a file to hand over. Remove what the order doesn't cover before
# sending, and delete the file afterwards.
socialhub-server legal data-request <account id or username> --order "<court, file number, date>" --outcome handed_over --export /tmp/handover.json
# Nothing held, or refused (not a valid order):
socialhub-server legal data-request <account> --order "<reference>" --outcome nothing_held
socialhub-server legal data-request <account> --order "<reference>" --outcome refused
```

## Preservation (legal hold)

An authority may order us to keep the data of a named account while it obtains a production order. Only then:

```sh
socialhub-server legal hold-set <account> --order "<reference>" --days <n>   # at most 365; renew with a new order
socialhub-server legal holds                                                 # active holds
socialhub-server legal hold-clear <account> --reason "order ended"           # when it ends or is withdrawn
```

While a hold is active:

- The retention jobs keep that account's existing server data instead of deleting it: key-release records, connection requests, reports and their evidence, strikes, rejected attempts and posts, notices, restrictions, CSAM records, deleted posts kept for a report, and the (encrypted) chat messages it sent.
- If the person deletes their account, it is deleted for everyone as usual, but a copy of the rows it removes (the same as their own export) and its storage objects are kept until the hold ends.
- Guest identities under a hold are not deleted for inactivity.
- **Nothing new is collected.** The server doesn't start logging, reading or keeping anything it wouldn't keep anyway. Chat files and media still expire after 7 days.
- A hold ends on its own after the number of days set. Kept data then follows the normal retention again (copies of a deleted account go at the next maintenance run).
- Holds, their order reference and who set them are in the moderator audit log.

Never set a hold without an order, and never for more accounts than the order names.

## Retention of these records

- The order itself: in the legal mailbox, for as long as the audit rows about it (at least one year).
- Audit rows: at least one year, longer while the account is suspended or held (docs/legal/authorities.md).
- Counts: kept for the transparency report (numbers only).

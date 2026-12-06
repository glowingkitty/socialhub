# Read receipts: which default? (6 Dec 2026)

Marco asked for end-to-end encrypted read receipts with these rules: reciprocal in one-to-one chats
(either side turning them off stops them for both), one all-on or all-off setting per group,
"Delivered" always on, a global default plus a per-chat override, and the default chosen after
looking at what Signal, WhatsApp, Telegram, iMessage and Threema do and what people say about it.

## Decision: off by default

Read receipts are **off** until a person turns them on (in Settings → Privacy and security, or for
one chat in its info). New groups start with their creator's default; admins switch a group.

Why:

- **Defaults stick.** In a 2025 study of 802 US participants (Malkin et al., SOUPS 2025), 47% kept
  their app's default and more than 90% of those would not change it; 62% of WhatsApp users (on by
  default) had read receipts on against 26% of iMessage users. The default largely decides what
  people end up sending.
- **The pressure falls on the reader.** Research on read receipts finds they add social pressure
  and anxiety, mostly for the recipient ("seen" but not answered; Hoyle et al., CHI 2017, citing
  Mai et al.). A privacy-first app should not send a behavioural signal nobody chose.
- **Reciprocity makes "on" a choice both people made.** Whoever wants them can turn them on for
  everyone or for one chat; they show once the other person does too. People in the same study
  found forced reciprocity fair and simpler than other options.
- **Delivered stays on**, so the main benefit (knowing a message arrived) is there for everyone.
- **No question in every chat:** it adds friction and could itself become a social signal ("why
  did you say no to me?"). A one-time question during sign-up remains possible later.

## What the five apps do

| App | Default (1:1) | Reciprocal | Per chat | Groups |
|---|---|---|---|---|
| Signal | on for new installs (off for existing ones when it launched in 2017) | yes | no, one switch | not documented |
| WhatsApp | on | yes | no | always sent, can't be turned off |
| Telegram | read checks always shown; read *time* (2024) follows Last Seen, Premium can hide own and still see others' | read time: yes unless Premium | via Last Seen exceptions | small groups show who read, kept 7 days |
| iMessage | not verified (sources conflict) | no, each side controls what it sends | yes, since iOS 10 (2016) | not supported |
| Threema | global setting (default not verified) | not stated | yes, per contact | not documented; agree/disagree reactions instead |

History: WhatsApp's blue ticks (Nov 2014) drew a backlash and an opt-out followed about a week later.

## Sources

- Signal: https://signal.org/blog/read-receipts/ , https://support.signal.org/hc/articles/360007059812
- WhatsApp: https://whatsapp.com/faq/en/general/21197244 , https://faq.whatsapp.com/665923838265756/ ,
  https://thenextweb.com/news/whatsapp-now-lets-disable-read-receipts
- Telegram: https://telegram.org/faq , https://telegram.org/blog/new-saved-messages-and-9-more
- iMessage: https://support.apple.com/guide/ipad/turn-read-receipts-on-or-off-ipadbc3779c0/17/ipados ,
  https://www.macrumors.com/2016/06/13/ios-10-tidbits-roundup/
- Threema: https://threema.com/en/faq/status-expl , https://threema.com/en/faq/no_read_receipt ,
  https://threema.com/en/blog/threema-457-for-android , https://threema.com/en/blog/agree-disagree-groups
- Hoyle et al., CHI 2017: https://www.cs.oberlin.edu/~rhoyle/papers/hoyle-chi17.pdf
- Malkin et al., SOUPS 2025: https://www.usenix.org/system/files/soups2025-malkin.pdf
- Alhddad, RIT thesis (closeness and willingness): https://repository.rit.edu/theses/8946

Not used: a widely repeated "33% of WhatsApp users disable read receipts" figure could not be traced
to its source; no study measuring surveillance between partners, parents or employers through read
receipts specifically was found (plausible, unverified).

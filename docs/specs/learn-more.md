# Learn more (in-app explainer)

Owner requests (23 Dec 2026, several rounds): an honest, short explainer of what SocialHub does,
led by the use cases and the real app UI, with privacy one link per section. It is live on
production web once its checks pass and follows the Apple app in the next TestFlight build. It
always mirrors what is live: when a privacy change ships, its sheet changes in the same step.

## Where it lives

- A layer over the app (`?about=1`), never a start page and never shown by itself. Opened from the
  header's info button (`AppShell`, `data-testid="more-info"`), the guest intro's "Or learn more"
  and Settings → About. Closing (button, Escape) returns to exactly where the person was: the app
  stays mounted underneath. Old `/learn-more` links open the layer over the start screen.
- `frontend/src/lib/components/LearnMorePage.tsx` (+ `.css`, `.preview.ts`), sections and sheets
  from `frontend/src/lib/learn-more-topics.json` (shared source for web and Apple), sample people
  in `frontend/src/lib/learn-more-samples.ts` (generated avatars, invented names, no photos).
- Texts: `learnMore` (page) and `featurePrivacy` (sheets and the data list), EN and DE; the i18n
  build generates them for Apple too.
- Apple: `apple/SocialHub/Sources/Features/LearnMore/LearnMoreView.swift` with the same topics file
  bundled as a resource, SocialHubKit `LearnMoreTopics`/`LearnMoreText`/`LearnMoreSamples`; iOS full-screen
  cover, the window overlay on the Mac. Differences: apple/README.md "Learn more page".

## Structure

1. Hero: title, one sentence, the main action (guests "Try it", otherwise back to the app).
2. One section per use case, in the order people meet them: meet and connect (QR), remember where
   you met, chat and call, share posts, events, spaces, projects. Each: large icon heading, at most
   one sentence, the real app UI with invented sample people ("Invented example"), and one quiet
   "Privacy" link. No privacy text in the section itself.
3. Final call to action.

The page outside the sheets stays under 120 words in English (unit test). Long explanations,
requirement lists, the data table, court-order texts and a lockdown section are not on the page;
lockdown appears when it exists.

## Privacy sheets

The "Privacy" link opens a `BottomSheet` for that topic with four icon rows: what we process, who
can see it, more privacy (with "Open the setting" for Settings → Privacy where one exists), and
what we can't protect against. "Technical details" folds out code links and the matching cards of
the full data list.

- Code links open the current file on main (`sourceUrl`), never a line number or commit; the link
  text is plain words ("See the app code for chats").
- Each topic names the files its claims rest on (`depends`). `frontend/src/lib/learn-more-reviewed.json`
  holds their SHA-256 at the last review; `tests/unit/learn-more.spec.ts` fails when one changed
  or a linked file is gone, until the EN and DE texts are checked against the code and
  `node frontend/scripts/learn-more-review.mjs <topic>` records the review. Agreed with the privacy
  architecture chat: once `docs/specs/privacy-architecture.md` is on dev, topics also depend on
  their PA requirements.

## Accuracy rule

Only what is live on production and proven by a test is claimed, sentence by sentence, checked
against the code. Never "the server can't see anything", never an outside audit, "public source
code" not "open source", no planned feature as existing. A protection of the privacy architecture
(PA-1 … PA-23) appears only when production runs it and its test passes, in the same step.

## What the check found (23 Dec 2026)

Things the page states plainly because the code shows them:

- The server stores the connection graph in plain text: who is connected with whom, when the
  request was made and accepted, and how (QR, contact, chat; so whether it was in person). Ended
  connections stay as inactive rows until one account is deleted. The meeting place itself is
  inside the encrypted contact.
- No sealed sender: for every chat message the server sees sender, chat, time, size and
  per-device delivery, for 30 days.
- Apple message pushes carry the sender's account id and the chat id in plain text (calls are
  sealed better).
- RSVPs, also for private events, and event check-ins are plain text on the server.
- Accounts must keep a private face picture (checked on the device; replace yes, remove no).
- Publishing needs Plus; payments are sandbox only, so only the launch promo (first 100
  email-verified accounts, 30 days) can publish today.
- Accounts are listed in the public People directory unless they hide themselves.
- Whoever scans or photographs a QR code can read that private profile.
- Remote first contacts are trust on first use; only QR connections verify keys in person.
- The key backup is wrapped by the password (Argon2id); a database copy allows offline guessing
  of weak passwords.
- Signal has encrypted nicknames and notes for contacts, so the page doesn't claim Signal can't
  help you remember people.

Docs that disagree with the code (follow-ups, not fixed here): `docs/legal/data-inventory.md`
(chat media 7 vs 30 days, unsalted hashes vs HMAC, logging and rotation, outbox retention) and
`docs/legal/privacy-policy.md` (private-event RSVPs, connection times, Apple push ids, "no IP
logs", hosting and backups, missing processors Stripe, Apple, Discord). The page links the
inventory as "draft, partly out of date".

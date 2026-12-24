# Learn more (in-app explainer)

Owner request: Marco, 23 Dec 2026. First version, web first; native reuse after his feedback.

A privacy-minded person was put off by the face picture and by saving where and when you met.
The page answers that honestly, not defensively: what SocialHub is for, how it works, per data
type who can read what and what the server sees, a fair comparison, known limits, and links to
the exact code behind every technical claim.

## Where it lives

- Route `/learn-more`, open to everyone (inside the account gate, so guests can sign up from it;
  no app lock, like the legal pages). Title "Project SocialHub" (the name is still open).
- Entry points: the guest intro's "Or learn more" link (`GuestIntro.tsx`) and Settings → About.
- Main action: guests get "Try it" (opens the signup sheet), signed-in people "Back to the app",
  the fixture demo "Open the app".
- Code: `frontend/src/lib/components/LearnMorePage.tsx` (+ `.css`, `.preview.ts`), data and code
  links in `frontend/src/lib/learn-more.ts`, texts in `messages/<lang>/learnMore.json`.
- Shared parts: `SectionHeader` (new `size="large"`), `.button` styles, `ProfileGlyphs` (new
  glyphs). Light and dark through the shared tokens; one column on phones, two from 640 px, three
  data columns and four steps from 1024 px.
- Tests: `tests/unit/learn-more.spec.ts` (every text exists in EN and DE, links pinned and files
  exist, no forbidden claims), `tests/components/learn-more.spec.ts`, `tests/flows/learn-more.spec.ts`,
  `tests/components/guest-intro.spec.ts`.

## Accuracy rule

Every statement was checked against the revision production ran on 23 Dec 2026
(`origin/main` 4879de0e9: web on Vercel, API on the Hetzner server since the 22 Dec cutover),
and every code link is pinned to that revision (`VERIFIED_REVISION`). When the code changes,
re-check the affected claims and move the pin in the same commit. Never write that the server
can see nothing, never claim an outside audit, and say "public source code", not "open source",
until a licence is chosen. Planned features (a "lockdown mode") appear only as an invitation to
help shape them.

## Owner decisions for the text (23 Dec 2026)

- Not landed yet: the page stays on a private Vercel preview while the privacy architecture
  changes (server must not know who knows whom) are built. It is updated as each stage is live on
  production and may only claim what is live and proven.
- Public profiles stay visible by default; people can hide themselves from People in Settings →
  Privacy and security.
- The private face photo rule stays for now.
- Lockdown mode stays an idea to discuss, not a feature.

## Later owner decisions (23 Dec 2026)

- Opens only from the header's info button (also the guest screen and Settings → About) as a
  layer over the current screen (`?about=1`); closing returns to the same spot. Never a start page.
- Use cases first, shown with real components and invented sample people
  (`frontend/src/lib/learn-more-samples.ts`), then one privacy section: plain statements, details
  folded away. Lockdown mode has a placeholder section, marked as being designed.
- Every feature that touches sensitive data has its own privacy line and "How we protect this",
  which opens an everyday explanation in place: what is protected and how, who can see it, what
  protects against misuse, what can be switched off, what stays visible. Code and the matching
  data card sit one level deeper, with a way back to the same spot. The texts are shared content
  (`featurePrivacy` messages, registry `frontend/src/lib/feature-privacy.ts`) so feature screens
  can show them later; app screens are not changed yet.
- Code links open the current file on main, never a line number or commit; the link text is plain
  words. `tests/unit/learn-more.spec.ts` fails when a linked file no longer exists.
- Claims: only what is live on production and proven by a test. Protections of the privacy
  architecture (PA-1 … PA-23, docs/specs/privacy-architecture.md) are added only once production
  runs them and their test passes; that chat reports each stage here.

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

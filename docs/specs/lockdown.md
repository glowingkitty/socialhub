# Lockdown mode and the face photo step

Status: decided by Marco (23 Dec 2026), being built. Part 1 before Congress (27 Dec), Part 2 right
after. The server-side privacy requirements it relies on are PA-24..PA-27 in
[privacy-architecture.md](privacy-architecture.md) (owned by the privacy architecture chat). This
file lists the client requirements (`LD-n`). **A requirement without a passing test is not done.**

## Idea

A face photo on the **private** profile is the norm, because the point is remembering people you
met. Lockdown is the honest way out for people whose safety depends on staying private. It protects
the person, not their behaviour: public rules, limits, bans, reports and moderation do not change.
**Public** profiles never required a face; any allowed picture works.

## Where the switch lives (hard rule)

- The server never stores or receives "lockdown on". The flag is the boolean `lockdown` in the
  account's encrypted `preferences` record (`crates/socialhub-client-core/src/preferences.rs`),
  which syncs between the user's devices as ciphertext. Before signing in (guest) it stays on the
  device only.
- Every visible effect is an **ordinary privacy setting** that anyone can use without lockdown
  (directory listing, people nearby, last seen, check-ins, event attendance, member lists).
  Switching lockdown on changes those through their normal code paths. Switching it off changes
  nothing until the user confirms.
- Other people see neutral labels only ("Someone", "and 3 others"), never "in lockdown".
- A missing face photo shows the same neutral placeholder as any other missing photo.

## Copy (EN; DE in `frontend/src/lib/i18n/messages/de/`)

Face photo step: "Add a photo of your face" / "So people you meet can remember you. Checked on your
phone, encrypted, and only seen by people you've met." (on the web and the Mac: "on your device"),
link "How we protect it", quiet button "I'd rather not".

The photo is uploaded end-to-end encrypted. Never write that it "never goes to the cloud". The
face and nudity checks run on the device (`frontend/src/lib/verification/face.worker.ts`, Apple
`FaceCheck`) before encryption.

Lockdown sheets (screens approved by Marco on 25 Dec 2026, built on the refined design; they
replace those of 23 Dec):

- "Lockdown mode" / "For anyone whose safety depends on it": six tiles (Not in search · Likes without
  your name · No places saved · Hidden from other guests · Not in projects · Own code), the info button
  "What it can't do" and "Turn on".
- "Places you saved" / "Where and when you met people": Keep · City only · Delete. Keep is chosen at
  first, so nothing is lost by tapping on. Only shown in Settings, since signup has no places yet.
- "Delete all places?" / "You can't get them back": Delete, or back.
- "Lockdown is on": the same tiles and "Turn off". Then "Turn off lockdown?" / "People can find you
  again": nothing changes before this is confirmed.
- "What it can't do": the three limits below, "Got it".
- "Not in lockdown mode" with one line why (LD-20), "Got it".

Settings > Privacy starts with the row "Lockdown mode" and its value, Off or On.

## Requirements

Format: `LD-n` · status (`done` only with a passing test) · part · requirement · `Test:`.

| Id | Status | Part | Requirement | Test |
| --- | --- | --- | --- | --- |
| LD-1 | not done (web built; Apple UI in, LockdownUITests and ProfileImagesUITests pending the Apple queue) | 1 | The private signup step asks for a face photo with the copy above. "I'd rather not" opens the drawings (docs/specs/drawn-pictures.md), whose Lockdown card opens the lockdown sheet. Without lockdown the step can't be finished without a photo. | `frontend/tests/flows/lockdown.spec.ts` "face photo step" |
| LD-2 | not done (web built; Apple UI in, ProfileImagesTests lockdown case pending the Apple queue) | 1 | With lockdown on, signup goes on without a private name or face photo. Existing users without a face photo are not locked out. | `frontend/tests/flows/lockdown.spec.ts` "rather not" |
| LD-3 | not done (web built; Apple sheet and Settings switch in, LockdownUITests pending the Apple queue) | 1 | Settings > Privacy starts with the row "Lockdown mode" and Off or On. Switching on asks what to do with existing meeting places and dates (keep / blur to city and month / delete, delete confirmed). Switching off says in one line what becomes visible again, changes nothing without confirmation, then asks for a face photo. | `frontend/tests/flows/refined-lockdown.spec.ts` "Privacy starts with Lockdown mode" |
| LD-4 | done | 1 | The flag lives only in the encrypted preferences record. The server stores and receives no lockdown field. | `crates/socialhub-client-core/tests/lockdown.rs::flag_is_only_in_the_encrypted_record` |
| LD-5 | core done; the other person is still asked until the peer card carries `met_prompt` (privacy chat, stage b), so the sheet says only "You aren't asked" | 1 | No "where did you meet" prompt and no automatic place or time for either person when one of them is in lockdown (PA-26). The own code names no event or space, the code screen shows no meeting place, and a new contact starts without one; the same until this device has read the account's switch. | `crates/socialhub-client-core/tests/lockdown.rs::either_in_lockdown_asks_neither`, `frontend/tests/flows/refined-lockdown.spec.ts` "no place on its own", kit `MetDefaultTests.testLockdownSuggestsAndNamesNoPlace` |
| LD-6 | done | 1 | Blurring keeps the city and month of a meeting place and date; delete removes both. | `crates/socialhub-client-core/tests/lockdown.rs::blur_keeps_city_and_month` |
| LD-7 | done | 1 | Switching on turns off the ordinary settings: directory and people nearby, message requests from people you haven't met, last seen, check-ins, event attendance. Their earlier values are kept on the device so switching off can restore them after confirmation. | `crates/socialhub-client-core/tests/lockdown.rs::switching_on_uses_ordinary_settings` |
| LD-8 | core done; no app shows a counted "Someone" yet. Live: people you know don't see your events; a host still sees a sign-up, and the sheet says so | 1 | Events: joining and seeing an event works as normal; a hidden attendee is never named in the attendee list (PA-25). | `crates/socialhub-client-core/tests/lockdown.rs::hidden_attendee_is_counted_not_named` |
| LD-9 | done | 1 | Community member lists show a hidden member only to people they have met; everyone else sees a count ("and 3 others"); admins see the public username and picture only (PA-27). | `crates/socialhub-client-core/tests/lockdown.rs::member_view_shows_met_only` |
| LD-10 | not done | 1 | Before the first message in a community chat: "Others here will see your public username." | `frontend/tests/flows/lockdown.spec.ts` "community notice" |
| LD-11 | not done (Apple code in; LockdownTests pending the Apple queue) | 1 | Device: notifications say only "New message"; no Spotlight/Siri suggestions, widgets, Live Activities, calendar or share-sheet entries, and existing ones are removed; hidden app-switcher preview; local data excluded from iCloud/iTunes backups. | `apple/SocialHubKit/Tests/SocialHubKitTests/LockdownTests.swift` |
| LD-12 | web done, Apple pending (LockdownTests in the Apple queue) | 1 | Own lock: an app code asked at every open; Face ID / Touch ID off by default, optional; wrong codes rate-limited; a forgotten code goes through the normal account recovery and loses no data; incoming calls stay answerable without showing content. | `crates/socialhub-client-core/tests/lockdown.rs::app_code_rate_limit`, `frontend/tests/flows/refined-lockdown.spec.ts` "own code", `apple/.../LockdownTests.swift` |
| LD-13 | done | 1 | Lockdown changes no ban, limit, report or public posting rule. | `crates/socialhub-client-core/tests/lockdown.rs::rules_unchanged` |
| LD-14 | not done | 1 | No lockdown field and no special request in the server database, logs or requests (PA-24). An operator who sees these ordinary settings go off close together can still guess it. | `crates/socialhub-server/tests/privacy_dump.rs::lockdown_is_invisible` |
| LD-15 | not done | 2 | New chats use disappearing messages by default (1 week suggested). | — |
| LD-16 | not done | 2 | Calls always relayed; link previews off; map tiles and other outside requests checked. | — |
| LD-17 | not done | 2 | Panic button: design proposal only, for Marco's meetup on 27 Dec. | — |
| LD-18 | web and core done, Apple pending | 1 | In lockdown, comments are possible on end-to-end encrypted posts only, never on public posts (projects have no comments yet). | `crates/socialhub-client-core/tests/lockdown.rs::no_comment_on_a_public_post`, `frontend/tests/flows/refined-lockdown.spec.ts` "public posts" |
| LD-19 | web and core done, Apple pending | 1 | In lockdown, a like on an encrypted post counts and the author isn't told whose it is: the sealed notice has no name and the same size. Public posts and profile pictures can't be liked, since a name would be visible to the server or the owner. Taking an earlier like back always works. | `crates/socialhub-client-core/tests/lockdown.rs::likes_only_on_encrypted_posts_and_without_a_name`, `::a_like_without_a_name_is_as_long_as_one_with_it`, `frontend/tests/flows/refined-lockdown.spec.ts` "public posts" |
| LD-20 | sheet done; projects have no contributor requests yet | 1 | Whatever lockdown rules out opens "Not in lockdown mode" with one line why. The refusal happens on the device and sends nothing. Someone who asks for a contributor sees only an unanswered request, never the reason. | `frontend/tests/flows/refined-lockdown.spec.ts` "says why" |
| LD-21 | web and core done, Apple pending | 1 | No public posts in lockdown (Marco, 26 Dec 2026): not a new one, no poll, and no change of an own post to "Everyone". The core reads the encrypted setting again first, so a device that hasn't heard of it yet refuses too. A remembered "Everyone" becomes "People I've met" while lockdown is on. | `crates/socialhub-client-core/tests/lockdown.rs::no_public_post`, `frontend/tests/flows/refined-lockdown.spec.ts` "public post" |
| LD-22 | web done, Apple pending | 1 | Until a device has read an account's switch once (just after a first sign-in), public likes, comments and posts wait for that answer; without one nothing is sent and the person is told to try again. A device that knew "on" keeps refusing while the setting can't be read. | `frontend/tests/real/lockdown.spec.ts`, kit `LockdownTests` |
| LD-23 | web and Apple pending | 1 | A switch that was interrupted (page closed, app ended, no network) is finished: the settings still missing stay marked on this device, per account, until each is confirmed; they are sent at the next start or when the network returns, with the same pauses. A switch changed elsewhere meanwhile is not finished, and a setting changed by hand after it finished is not undone. Settings > Privacy says so in one line until then. | `frontend/tests/real/lockdown.spec.ts`, kit `LockdownTests` |
| LD-24 | web and core done, Apple pending | 1 | No message requests to people you haven't met in lockdown (Marco, 1 Jan 2027): a request shows its sender's username today, and is meant to carry their private name and face later. The core reads the encrypted setting before every request, in lockdown or not; without an answer on a device that never read it, nothing is sent. The refusal sends nothing. | `crates/socialhub-client-core/tests/lockdown.rs::no_message_request`, `frontend/tests/flows/refined-lockdown.spec.ts` "says why" |

## Honest limits (shown in the app and on the Learn more page once live)

- It can't remove what others already saved (screenshots, notes, photos).
- It can't protect an unlocked or hacked phone.
- It can't hide your IP address and settings from our server (calls are relayed in Part 2, so the other side
  doesn't see it).
- A contact may guess it from a missing face photo; the placeholder is the same as for anyone
  without a photo. A drawn person (docs/specs/drawn-pictures.md) is only ever chosen in lockdown
  mode, so it tells contacts more than a drawn animal does.
- The ordinary settings that lockdown turns off are visible to the server as settings, like for
  anyone who turns them off by hand.

## What the server could still guess

The server is never told, but it sees what an account does and doesn't do:

- Several privacy settings switching off within seconds of each other are the strongest hint. They
  are sent separately, with random pauses.
- Never commenting on or liking public posts is a weak hint; many accounts never do.
- `post_likes` holds the account of every like, on encrypted posts too. The author isn't told the
  name, but the server knows it. A like without an account is not built.
- A contributor request has to travel as an encrypted chat message. As a server record, a request
  that stays unanswered would be one more hint.
- Public posts made before lockdown stay public, with their username. The person can delete them.
- Public events, spaces and projects someone creates still show their username.

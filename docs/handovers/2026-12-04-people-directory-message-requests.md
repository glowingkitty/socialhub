# Handover: public profiles in People and message requests, 4 Dec 2026

Spec: [docs/specs/message-requests.md](../specs/message-requests.md). Everything is on `main`.

## Live on staging (API `58e062771a93`, web `index-C70D5BVR.js`)

- People lists every signed-up public profile for everyone, guests included. Order: your own
  circles, then other people by distance between public cities (your city first), then people
  without a public city ("Around the world"), and the dummies only after the last directory page.
  City-level only: the public city and its centre rounded to 2 decimals. The viewer's `near` uses
  1 decimal. Pages load lazily from `GET /public/people`; each is cached in this browser
  (`socialhub-directory-v1`). Blocked, suspended, unlisted and your own account are excluded,
  and connections are left out of the list.
- Edit profile has "Public display name" and "Public city". Settings → Privacy and security →
  "Message requests and People" has "Allow message requests from people you haven't met" (on)
  and "Hide me from People discovery" (added, off), plus the declined list with Undo.
  Notifications has the email toggle "New message requests".
- Message requests:
  - Sealed to the recipient and to the sender's own key. The server stores only ciphertext and
    routing data.
  - The card stack "Wants to message you" sits above "These people say you've met". The first
    message is shown under the card, with Report and Block below it.
  - Accept opens a normal E2E chat that starts with the request (marked "Message request"). It
    does not connect you.
  - Decline is silent; the sender still sees "Request sent".
  - Limits (limits.rs): 2/min, 10/h, 20/day per sender. One request per pair; no re-send after a
    decline.
  - Notifications use the same rules as connection requests: in-app banner, push flag
    `message_request`, and email only without a native app.

## Apple

- Ported in `0cb5d6c`. The kit and its tests build on Linux; the app was only `swiftc -parse`d.
- TestFlight 0.2.0 build `202612041630` (queue job `b7d4d3a9`, `5d14055`) is in beta testing on
  iOS/iPadOS and macOS; the later `4951143` build (job `e63d0512`) also carries this work. The earlier job `83c8bd36` failed because the Mac
  lacked the iOS 26.5 platform. `xcodebuild -downloadPlatform iOS` (no version) installed it
  (23F77). The handover's `-buildVersion 26.5` form said "not available".
- Unrun Apple tests are listed in `apple/README.md` "Written but unrun".

## Tests

- New tests:
  - `crates/socialhub-server/tests/message_requests.rs` (8).
  - `frontend/tests/real/message-requests.spec.ts`: 3 browsers plus a guest.
  - `tests/components/message-request-cards.spec.ts` and `tests/unit/public-directory.spec.ts`.
- Pre-existing failures, identical on `e98b624` before this work (not fixed here):
  - Playwright: 60 tests across both projects, including section-search, add-contact,
    post-sheet, connect-flow, wireframe-geometry (posts) and profile layout specs on laptop.
  - web-core: connected, tabs, onboarding-daily, demo-filler (Events/Spaces dummies),
    guest-preview (Sign up button, pinch), profile-backgrounds and private-name.

## Open points

- Spaces have no public owner, so a public profile can't list the person's spaces (posts and
  events are listed).
- Most accounts have no public city yet, so they sort under "Around the world" until they set one.

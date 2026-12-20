# Private profile photo confirmation

## On-device checks

Web, iPhone, iPad and Mac use Desert Ant Face Detector v1.0.0 and Moderator v1.1.0 from the
pinned 6.0.1 SDK. The check requires a face and rejects nudity with the standard policy and
accurate crop mode. There is no face identity matching. The device downloads and caches the
model assets. The picker explains a rejected photo and lets the person choose another.

SocialHub receives three variant digests and optional App Attest evidence. The image variants
and the QR thumbnail are encrypted before upload. The browser reports an unverified local
check. Official Apple builds on supported devices prove app identity and bind the local check
to the three variant digests with an App Attest assertion. The API validates the production
certificate chain, app identity, challenge, signature and counter. Unsupported Apple devices
report an unverified local check. The model licence requests carry only the fields listed in the
[SDK audit](../reports/private-photo-sdk.md). The public profile photo uses server moderation.

## Questions

After a QR meeting is accepted, the first five distinct QR contacts can each answer one question
about the current private photo. A new picture gets new questions for those same contacts. The
worker schedules each question independently and uniformly from 12 to 72 hours after the
meeting or picture change makes it eligible. An old accepted QR meeting can enter the rollout
with its own 12 to 72 hour delay. A vote requires a current active connection and a due,
unanswered question tied to the photo revision. Remote requests cannot create a voting slot.

### Routine questions (19 Dec 2026)

A question is always routine and random: it exists only because an unverified private photo was
set or a new QR meeting happened, its due time is random (12–72 h) and, when several are due for
one voter, the offered one is picked at random. Selection never reads reports, moderation, strikes
or flags (`photo_confirmation.rs`; `tests/photo_questions.rs` proves reports change nothing). The
server offers a voter at most one question per 7 days (`notified_at`, exposed as `offered_at`), sends the Apple app only a
content-free background push (no name, no text) and browsers nothing; the device fetches
`GET /me/photo-questions`. The device writes the text from its own encrypted data (first name,
where and when they met): "Just a routine check, nothing's wrong. You met {name} at {place} {when}.
Does this photo look like them?". It never shows one 21:00–08:00 local time, counts it as one of
the week's two catch-up nudges ([catch-up nudges](catch-up-nudges.md)), never on a day with another
nudge or a birthday reminder, and shows each question once per device. Apple books a local
notification (11:00–18:00) with Yes / No / Not sure actions (the photo is shown in the sheet it opens, never attached: the system would keep a clear copy); the web shows a card at
the top of Chats that opens the same sheet. The sheet explains that the check is routine and links
to the privacy policy section "Private profile photo checks". "Not sure" (`unsure_at`) counts as no
vote and closes the question.

Below the private photo on the profile, a voter with a due question also sees “Does this photo
look like them?” with Yes, No and Not sure. The hint disappears after an accepted answer.
A due question remains available from the profile. The profile response exposes the current state and only
the viewer's own pending question. The owner sees neither the voter roster nor individual votes.

Three Yes answers with at most one No confirm the photo. Two No answers take precedence and
mark it not confirmed. The owner can open the photo picker from “Choose a recent photo that clearly looks like you.”
A pending or unconfirmed picture has no peer-confirmation badge. A new picture starts pending.
Votes carry no penalty, strike or suspension.

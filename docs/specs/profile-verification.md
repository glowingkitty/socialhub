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

The notification opens the other person's profile. Below the private photo, the voter sees
“Does this photo look like them?” with Yes and No. The hint disappears after an accepted answer.
The server records one dispatch claim per question. If a push cannot be delivered, a due question
remains available from the profile. The profile response exposes the current state and only
the viewer's own pending question. The owner sees neither the voter roster nor individual votes.

Three Yes answers with at most one No confirm the photo. Two No answers take precedence and
mark it not confirmed. The owner can open the photo picker from “Choose a recent photo that clearly looks like you.”
A pending or unconfirmed picture has no peer-confirmation badge. A new picture starts pending.
Votes carry no penalty, strike or suspension.

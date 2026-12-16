Share a PDF from another app. Check that the preview counts one file, then send it to two chats and confirm both receive the PDF without the source link. Try New post, a web page as New event, and Retry after reconnecting.

# TestFlight "What to Test" — SocialHub 0.2.0

Paste the text between the markers into App Store Connect > TestFlight > the build > "Test
Details" > What to Test (limit 4000 characters). `apple/scripts/asc-build-status.swift
--whats-new apple/TESTFLIGHT_NOTES.md` sets it with the App Store Connect API key instead.
Update the text for every new version.

<!-- what-to-test:start -->
New group: Next, Skip and Create stay at the bottom of the sheet, above the tab bar and keyboard. Invite people: Copy says "Link copied" with a tap; change who can join, expiry and max people; Reset and Turn off. Open a group link while already a member: you land in the chat.

- Read chats clear (fixed): get a few pushes from two chats, then open one (or tap, reply or 👍 from a notification). Only that chat's notifications leave Notification Center and the lock screen, and the app badge shows what is still unread.
- Private summaries: Settings > AI starts Off. Download Qwen 2B and summarise a long voice transcript. Check Loading model, Summarising and Cancel. Try again and check that the summary includes any correction near the end.
- Message menu (fixed): hold a message. Only our menu opens (no system Copy/Share), it always fits on screen and scrolls if needed, long messages show a short faded preview. Copy is in the menu; Select text for part of it.
- Plans (new): Settings > Billing: plan, usage, Plus/Pro/Max at App Store prices. On Free, Post or Create event opens Plus. Sandbox purchase, switch, Restore.
- Last active (new): "Active today" or "this week" under a met person's name in 1:1 chats and profiles. Off: Settings > Privacy.
- Widgets (new): Recent chats (tap, call, write), posts from people you've met, your next events; Home and Lock Screen, Mac desktop. Message text off by default (Settings > Privacy).
- Share into SocialHub (new): Share > SocialHub in Safari, Photos or Files. Send a link, photo, video, PDF or text to a chat, start a post, or make an event from a Luma, Meetup, RA or Eventbrite link (check the details).
- Voice messages: long stretches where nobody speaks (even with background noise) are cut before sending, with no extra step. Record with a long pause and tap Send to see “Removing pauses…” briefly in the composer. Transcripts say "Transcribed on device:".
- Calls that can't connect (fixed): if the other phone answers but no connection comes through, the call says why in plain words and stays until you close it.
- Drafts (new): + → Drafts in the post composer; encrypted, synced to your devices and the web.
- Private background and group photos: checked for nudity on your device only, uploaded encrypted, no AI label. Saving them or a private picture should work.
- Swipe back (new): swipe from the left edge on a chat, profile, post, event, community or project; past halfway goes back.
- Hold Send or Post to schedule. Open Scheduled messages or Scheduled posts to edit or cancel.
- Chat history stays on your devices. Settings > Backups: encrypted backup file or cloud backup (up to 1 GB). New device: Bring your chat history, approve on the other device if the codes match.
- Chat media: Settings > Storage & data sets auto-download and a 10 GB cap; oldest files leave first. Unknown senders' media waits for Tap to download.
- Group calls (new): call a group (hold: video), others Join; 3 with video, 6 per call; same emoji for all.
- Meeting by QR (update both phones): name and photo while connecting, then the private profile and met posts. Either side can edit Where we met.
- Ways to reach me stays at the top of About me. Add Signal by link, username or number, or choose another messenger, phone, email or link. Invalid values say why.
- Profile links: Share > Share profile link (reset in Settings > Privacy) opens your public profile, no sign-up wall; Message asks only a name. In the chat, We've met in person unlocks private profiles once confirmed.
- Notifications (two devices): sender and text, decrypted on-device; calls show who's ringing; likes group by post; tap opens it. Settings > Notifications sends a test. Muting applies across devices.
- Camera in chats: a camera button between the emoji button and the microphone (hidden while you type). iPhone and iPad: the system camera (photo or video, front/back, flash), then caption and send. Mac: an in-app camera (click for a photo, hold or choose Video). Denied access says where to turn it on.
- Mention spaces and events in chats: type @ and pick one (yours first: saved, going, been there); typing filters. The message shows a card; tap it to open the page. A private event you can't see says "not available". Watch: tap the chip.
- Disappearing messages: chat info or the line at the top of a chat, Off to 4 weeks. New messages show a timer and vanish everywhere on time. Groups: admins only.
- Read aloud: hold or right-click a text message and choose Speak message, or tap Speak new messages below the unread divider. Approve the 401 MB speech download on first use.
<!-- what-to-test:end -->

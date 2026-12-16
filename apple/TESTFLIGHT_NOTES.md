Share a PDF from another app. Check that the preview counts one file, then send it to two chats and confirm both receive the PDF without the source link. Try New post, a web page as New event, and Retry after reconnecting.

# TestFlight "What to Test" — SocialHub 0.2.0

Paste the text between the markers into App Store Connect > TestFlight > the build > "Test
Details" > What to Test (limit 4000 characters). `apple/scripts/asc-build-status.swift
--whats-new apple/TESTFLIGHT_NOTES.md` sets it with the App Store Connect API key instead.
Update the text for every new version.

<!-- what-to-test:start -->
- Bottom sheets (redone): every menu, filter and chooser slides up over the blurred app, fits its content, has a handle and close button, and the main button sits at the bottom.
- Events: Filter, then Search events. The keyboard opens and the sheet stays.
- New post > microphone: the same recorder as in chats (waveform, pause, playback, pauses shortened).
- Posts (new): a card offers Connect accounts (Buffer); close it or connect and it stays gone.
- Add to calendar (fixed): on an event, tap the calendar icon. The calendar editor opens filled in; tap Add. No more .ics share sheet.
- Navigate (new): on an event or space, choose Apple Maps or Google Maps.
- Gemma 4 download crash (fixed): Settings > AI, tap Download on Gemma 4 again. It should check the file and finish without closing the app.
- Background model download (new): Settings > AI, download a summary model on Wi-Fi, lock the iPhone and switch Wi-Fi off and on. It keeps going; the Lock Screen and Dynamic Island show it, and tapping opens Settings.
- Voice recording (new): record, lock the iPhone. Try Send and Cancel on the Lock Screen.
- Notification taps (fixed): tap a message push with the app closed, in the background, on the lock screen, and with another chat or a sheet open. That chat opens at the first unread message.
New group: Next, Skip and Create stay at the bottom of the sheet, above the tab bar and keyboard. Invite people: Copy says "Link copied" with a tap; change who can join, expiry and max people; Reset and Turn off. Open a group link while already a member: you land in the chat.

- Read chats clear (fixed): get a few pushes from two chats, then open one (or tap, reply or thumbs-up from a notification). Only that chat's notifications leave Notification Center and the lock screen, and the app badge shows what is still unread.
- Local AI summaries: one switch in Settings > AI. Other devices: a long voice message you receive offers Gemma once. Cancel on a summary stays cancelled.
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
<!-- what-to-test:end -->

# TestFlight "What to Test" — SocialHub 0.2.0

Paste the text between the markers into App Store Connect > TestFlight > the build > "Test
Details" > What to Test (limit 4000 characters). `apple/scripts/asc-build-status.swift
--whats-new apple/TESTFLIGHT_NOTES.md` sets it with the App Store Connect API key instead.
Update the text for every new version.

<!-- what-to-test:start -->
- Private picture (fixed): changes reach your other devices, never showing the public one.
- Chat media stays on your devices (update all your devices): photos, videos, voice messages and files download by themselves and open offline. Settings > Storage & data: auto-download per type on Wi-Fi and mobile data, what each chat uses, the largest files, delete on this device only. Older media not on this device: "Request from your other device". Media from people you haven't accepted waits for "Tap to download". Sign in on a new device: "Transferring chats and media from your other device" with progress.
- Group calls (new): call a group (hold: video), others Join; 3 with video, 6 per call; same emoji for all.
- Meeting someone by QR (fixed; update both phones, open the app once): right after the scan you see their photo and name with "Connecting...", then their profile with private name, photo, background and About me for people met; their met posts appear seconds later, also for a guest. Never "Someone ...". Where we met: either side sets or edits it; the latest shows on both. An old connection that showed "Someone" fixes itself on app open.
- Ways to reach me (fixed; always at the top of About me, + even when empty): with your account add Signal as your username link (signal.me/#eu/...), username (name.01) or number; also WhatsApp, Telegram, Instagram, Bluesky, Mastodon, phone, email, a link. A wrong value says why.
- Posts: a person's picture or name on a post (or yours in "Your latest post") opens their profile on Posts; the photo opens the post. Also on Watch.
- Profile links: Share > Share profile link (reset in Settings > Privacy). Opens your public profile (public data only), no sign-up wall; Message asks only a name and the terms. Your chat "via your profile link" has We've met in person: once they confirm, you see private profiles. Message requests are quiet.
- Message, call, like and comment notifications (needs an account on two devices; update both): a message shows who wrote and the text (groups: group name, "Anna: ..."), opened only on your device. Likes on one post group ("Anna and 3 others liked your post"). Calls ring with the caller's name; a missed one says so; tap opens the chat or post. Settings > Notifications and reminders: switch types off; muting a chat stops its notifications on all your devices.
- Notifications are asked for in context, never at sign-in: open a chat with a message from someone, publish a post or create an event, and a card explains why (Turn on notifications / Not now). After Not now, Chats shows "Notifications are off" with Turn on and x. Settings > Notifications and reminders > Send test notification still checks every device.
- Your profile, About me: no Edit profile button. One switch at the top, "People you've met" / "Everyone"; everything below shows and edits only that version. Tap a field to edit it in place; leaving it saves ("Saved").
- Camera in chats: a camera button between the emoji button and the microphone (hidden while you type). iPhone and iPad: the system camera (photo or video, front/back, flash), then caption and send. Mac: an in-app camera (click for a photo, hold or choose Video). Denied access says where to turn it on.
- Mention spaces and events in chats: type @ and pick one (yours first: saved, going, been there); typing filters. The message shows a card; tap it to open the page. A private event you can't see says "not available". Watch: tap the chip.
- Disappearing messages: chat info or the line at the top of a chat, Off to 4 weeks. New messages show a timer and vanish everywhere on time. Groups: admins only.
- Clear chat is for everyone now (two accounts): "..." > Clear chat > Clear for everyone. Messages and files go on all devices of both of you, also one that was off; a line "... cleared the chat" stays. Deleted chats stay deleted.
- Chat attachments: send a PDF and tap it to turn pages in SocialHub. Try Office previews, Save or share, and an SVG in chats or posts.
- Documents up to 10 MB can be attached to chats and posts. A post shows an image preview and a Download document button. Try a public PDF and a private Office document.
<!-- what-to-test:end -->

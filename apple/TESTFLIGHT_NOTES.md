# TestFlight "What to Test" — SocialHub 0.2.0

Paste the text between the markers into App Store Connect > TestFlight > the build > "Test
Details" > What to Test (limit 4000 characters). `apple/scripts/asc-build-status.swift
--whats-new apple/TESTFLIGHT_NOTES.md` sets it with the App Store Connect API key instead.
Update the text for every new version.

<!-- what-to-test:start -->
SocialHub 0.2.0 connects to the live service, the same one as the web app at https://socialhub.glowingkitty.com. Thank you for testing!

Without an account (guest mode)
- Pick a username and accept the Terms of Use and Privacy Policy.
- People and Posts show public profiles and public posts from the live service. Open a public post's comments.

Connect and chat
- Scan another device's QR code (a second phone or the web app), confirm, and accept the request there.
- Send messages both ways. Set a reminder on a chat and check the unanswered-chats marker.
- Photos and videos in chats (account): tap the paper clip > Photos and videos, pick a few, add a caption, send. Thumbnails appear at once with upload progress; tap one for full screen, swipe, and Save or share (Save to Photos, Save to Files).
- Stickers (account): open the emoji panel > Stickers > ⚙︎. Make a pack from your photos, rename and reorder it, and import a pack with a t.me/addstickers link. Your packs show in the picker and on your other devices. Send one of your own stickers to someone; on a received one try "Add this pack" and ⋯ > Report sticker.
- Group chats (account): Chats > + > New group. Pick two people you've met, name the group, add a photo. Rename it, add or remove someone, make someone an admin, mute it, and leave it from the group info (tap the group's name).
- Voice calls: open a one-to-one chat and tap the phone in its header. Both sides see the same four emoji (the security code); try mute, minimise (the floating tile) and hang up, then call back from the "Voice call" line. Let someone call you with the app closed or the phone locked: it rings like a phone call. Settings > Privacy and security > "Always relay calls to hide my IP address".

Account and passkeys
- Sign up or log in. In the ••• menu choose "Add a passkey", then log out and use "Log in with a passkey". Your passkeys from the web app should work too.
- Optional: start profile verification from the ••• menu.
- Profile backgrounds: in Edit profile (or the new signup step "Add a background") choose a private and a public background, drag and zoom it for the profile header and the People card, then save. Reposition or remove it later.
- On your own profile, tap your picture or your background (small camera and pencil badges) to change, reposition or remove the private and public ones in a sheet.

Posts
- Write a post with photos or a video, pick who sees it, watch the upload progress, and delete it again.
- Comment on a friend's post; the comment should appear on the web app too.
- Scroll the feed: 10 posts at a time, then "Around you" and "Show more". AI-made photos are labelled.
- Your plan's posting quota shows in the composer.

Events and projects
- Create an event, answer an invitation, and open a project page.

Privacy
- From the ••• menu: export your data and delete your account (confirm with your password, authenticator or a passkey). Imprint, Terms and Privacy open from the menu.

Mac
- The same app runs on macOS (install it from the TestFlight app on the Mac). Try the flows above there.

Known limits
- No system push notifications yet: new requests and messages show while the app is open.
- The Terms of Use and Privacy Policy are drafts.

Please report crashes, wrong texts and anything that looks different from the web app, with a screenshot if you can.
<!-- what-to-test:end -->

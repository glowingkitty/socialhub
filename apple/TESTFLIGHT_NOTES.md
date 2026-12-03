# TestFlight "What to Test" — SocialHub 0.2.0

Paste the text between the markers into App Store Connect > TestFlight > the build > "Test
Details" > What to Test (limit 4000 characters). `apple/scripts/asc-build-status.swift
--whats-new apple/TESTFLIGHT_NOTES.md` sets it with the App Store Connect API key instead.
Update the text for every new version.

<!-- what-to-test:start -->
SocialHub 0.2.0 uses the same service as https://socialhub.glowingkitty.com.

- Sign up with a fresh email. After entering the code, try Continue with a blank username. Check the error, fill in a username and password, and finish signup. Try sending a new code or changing email.
- Open Share your profile. Tap the QR to copy a link, then open it in a fresh browser or scan it in SocialHub. Wait for the QR to rotate, enter your name, accept the terms, and check that chat opens immediately. The host should get a connected banner.
- Try both skipping and saving where you met. After choosing a search result, the list should close. Check both chats for the place.
- As a guest, send text and make a voice or video call. The attachment button should explain that a free account is required. Guests have 30 minutes of calls per UTC day.
- Open a saved WhatsApp contact. Tap its photo and background to add, replace or remove them. Check the name under the WhatsApp icon. Tap Invite to SocialHub, sign up in a fresh session through that link, and check that the original contact is linked with both photos available.
- On your own profile, tap your picture or background. Switch between Private and Public using the tabs or a swipe. Replace the private picture and check that your connection receives it.
- In a one-to-one or group chat, choose two photos or a video. Switch thumbnails, crop or draw on a photo, add a caption, and send. Try View once from the Media timer. On the other account, open and close it and check that it becomes Viewed. Try the 10-second timer too.
- Long-press a message or right-click on Mac. Try a reply and tap its quote, edit your own message, pin it, react, and forward to two chats. Try selecting several messages and deleting them for you.
- Try the same flows on macOS and iPad. Report crashes or differences from the web app with a screenshot if possible.
<!-- what-to-test:end -->

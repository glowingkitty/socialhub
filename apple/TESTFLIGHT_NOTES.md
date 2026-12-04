# TestFlight "What to Test" — SocialHub 0.2.0

Paste the text between the markers into App Store Connect > TestFlight > the build > "Test
Details" > What to Test (limit 4000 characters). `apple/scripts/asc-build-status.swift
--whats-new apple/TESTFLIGHT_NOTES.md` sets it with the App Store Connect API key instead.
Update the text for every new version.

<!-- what-to-test:start -->
- Browse Events and Spaces for Community listing cards. Open the source and check its map pin. Events link to their organizers for registration. Try saving a space once signed in.
- On iPad, check Passwords for the existing SocialHub passkey for socialhub.glowingkitty.com. In SocialHub, open Log in and tap Log in with a passkey. Select that credential and complete both system prompts with Face ID or Touch ID. Confirm People and Chats load. If it fails, submit TestFlight feedback with the exact message and say whether the first or second prompt opened. Repeat on iPhone and Mac if available.
- On iPad in portrait and landscape, open Log in and Sign up. Check that the solid, centred panel matches the web, and that the form stays usable with the keyboard open.
- Open People after creating contacts with photos on the web. Check that their portraits appear without opening profiles. Check background-only and portrait-only contacts. Open a contact profile and chat and check the meeting date in the header, About and chat history.
- On Mac and iPad, open a feed video. It should open full screen in the app and start with sound. The feed should stay muted. Check that a tall post fits and that no image or video is cropped.
- Open a photo and a video in chat. Check Retina thumbnail sharpness and full-screen playback. Right-click a message near the top and near the bottom, including your own long message and an image. The original message should stay in place, the rest of the chat should blur, and the menu should stay on screen. Check that Reply quotes the exact message you chose.
- On Apple Watch, compare People, Posts, Events, Spaces and Chats against the Watch designs. Open a post with a thumbnail and check that its detail displays the image.
<!-- what-to-test:end -->

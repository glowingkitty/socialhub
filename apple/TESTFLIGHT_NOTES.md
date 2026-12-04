# TestFlight "What to Test" — SocialHub 0.2.0

Paste the text between the markers into App Store Connect > TestFlight > the build > "Test
Details" > What to Test (limit 4000 characters). `apple/scripts/asc-build-status.swift
--whats-new apple/TESTFLIGHT_NOTES.md` sets it with the App Store Connect API key instead.
Update the text for every new version.

<!-- what-to-test:start -->
- On iPad, iPhone and Mac, open Log in, enter the account email, and tap Log in with a passkey. Select the existing credential and confirm once. Check that People and Chats load without a second prompt. Repeat on iPad with Stage Manager on and off.
- In People, switch between portrait and background card styles. On a manually added contact with a background, compare its square card and full profile. Repeat with a portrait-only contact. Its square and profile should show the same generated artwork behind the portrait.
- Browse Events and Spaces for Community listing cards. Open the source and check its map pin. Events link to their organizers for registration. Try saving a space once signed in.
- On iPad in portrait and landscape, open Log in and Sign up. Check that the solid, centred panel matches the web, and that the form stays usable with the keyboard open.
- Open People after creating contacts with photos on the web. Check that their portraits appear without opening profiles. Check background-only and portrait-only contacts. Open a contact profile and chat and check the meeting date in the header, About and chat history.
- On Mac and iPad, open a feed video. It should open full screen in the app and start with sound. The feed should stay muted. Check that a tall post fits and that no image or video is cropped.
- Open a photo and a video in chat. Check Retina thumbnail sharpness and full-screen playback. Right-click a message near the top and near the bottom, including your own long message and an image. The original message should stay in place, the rest of the chat should blur, and the menu should stay on screen. Check that Reply quotes the exact message you chose.
- On Apple Watch, compare People, Posts, Events, Spaces and Chats against the Watch designs. Open a post with a thumbnail and check that its detail displays the image.
<!-- what-to-test:end -->

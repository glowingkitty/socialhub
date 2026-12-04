# TestFlight "What to Test" — SocialHub 0.2.0

Paste the text between the markers into App Store Connect > TestFlight > the build > "Test
Details" > What to Test (limit 4000 characters). `apple/scripts/asc-build-status.swift
--whats-new apple/TESTFLIGHT_NOTES.md` sets it with the App Store Connect API key instead.
Update the text for every new version.

<!-- what-to-test:start -->
SocialHub 0.2.0 uses the same service as https://socialhub.glowingkitty.com.

- In Add contact, scan a LinkedIn, TikTok, Bluesky or Mastodon profile QR. In a saved contact, use About me → Add to enter a Bluesky or Mastodon handle. Open the saved icons to check each link.
- Tap a post author to open their profile. Check the portrait, background and posts against the same profile on the web.
- Open a photo in a feed with several media posts. Swipe up to the next post and down to return. Swipe beyond either end or drag right to dismiss.
- Try logging in with an existing passkey. If it was never fully set up, use an email code, add a passkey from the app menu, and verify that it can sign in after signing out.
- Type a post draft, tap outside or scroll it away, then return to the draft. Open post options and press the same spot again. In chat, pick a different reaction, then tap your reaction below the message to remove it.
- Open your own picture and a contact picture, then close each. In a fullscreen post, like and unlike it, browse vertically, then swipe right to close.

- Sign up with a fresh email. After entering the code, try Continue with a blank username. Check the error, fill in a username and password, and finish signup. Try sending a new code or changing email.
- Open About me and add a Signal username and a Telegram or WhatsApp link. Share your profile and scan the QR in SocialHub, or copy and open the link in a fresh browser. After consent, check that People opens the saved profile on About me. Check the contact methods above the bio, copy the Signal username, and tap Message to open the SocialHub conversation. The host should get a connected banner. Add a new method and scan again to check that it updates the same contact.
- Try both skipping and saving where you met. After choosing a search result, the list should close. Check both chats for the place.
- As a guest, send text and make a voice or video call. The attachment button should explain that a free account is required. Guests have 30 minutes of calls per UTC day.
- Open a saved WhatsApp contact. Tap its photo and background to add, replace or remove them. Check that the contact method shows the WhatsApp name and icon. Tap Invite to SocialHub, sign up in a fresh session through that link, and check that the original contact is linked with both photos available.
- On your own profile, tap your picture or background. Switch between Private and Public using the tabs or a swipe. Replace the private picture and check that your connection receives it.
- In a one-to-one or group chat, choose two photos or a video. Switch thumbnails, crop or draw on a photo, add a caption, and send. Try View once from the Media timer. On the other account, open and close it and check that it becomes Viewed. Try the 10-second timer too.
- Long-press a message or right-click on Mac. Try a reply and tap its quote, edit your own message, pin it, react, and forward to two chats. Try selecting several messages and deleting them for you.
- In a group chat, check the sender photos and colored names. Edit a message and check the time at its lower right. Open an inline link, tap through two pins, and use the down arrow to return to the newest messages. Open message actions and check that the selected bubble stays readable against the blurred chat.
- Send a URL on its own and check that its domain card opens the link. Then paste a URL, tap Add link preview, and send it. Check that the title and any available image appear for the recipient.
- Browse a public post signed out and check its author's photo, location and video. Sign in, open a chat, and check that all voice recording controls fit. Open a profile picture or background and zoom the photo.
- On iPhone, iPad and Mac, open Settings → Account and profile → Log in and try the passkey button. On an Apple Watch running watchOS 26, link it through the iPhone app or the pairing site. Turn off the phone, then send a message from the watch and browse its five sections over Wi-Fi or cellular. Open a synced chat again while the watch is offline.
- Try the same flows on macOS and iPad. Report crashes or differences from the web app with a screenshot if possible.
<!-- what-to-test:end -->

# TestFlight "What to Test" — SocialHub 0.2.0

Paste the text between the markers into App Store Connect > TestFlight > the build > "Test
Details" > What to Test (limit 4000 characters). `apple/scripts/asc-build-status.swift
--whats-new apple/TESTFLIGHT_NOTES.md` sets it with the App Store Connect API key instead.
Update the text for every new version.

<!-- what-to-test:start -->
SocialHub 0.2.0 connects to the live service. Thank you for testing!

Try without an account (guest mode)
- Open the app and pick a username. Before your keys are created you are asked to accept the Terms of Use and the Privacy Policy. Both can be opened from that sheet and later from your profile.
- Open your profile and the share screen: your connection QR code is renewed regularly.

Connect two devices
- On a second device, scan the QR code. You see the other person's username, confirm, and a request is sent.
- The second device can be the web app at https://socialhub.glowingkitty.com
- Check the in-app banner for a new request, the badge on People and the pending requests row. Accept or decline there.
- Rename yourself and check that the new name shows up on the other device.

Chat
- Send text messages between connected devices. Messages are end-to-end encrypted.
- Sending files and photos needs an account. As a guest the attach button explains this.
- Sending too many requests or messages shows a rate-limit message. Tell us if it appears too early.

Accounts
- Sign up and check the username suggestions.

Mac
- The same app runs on macOS (install it from the TestFlight app on the Mac). Try QR scanning with the Mac camera and the flows above.

Known limits
- No system push notifications yet: new requests and messages show while the app is open.
- App Attest (device checks) is not enabled yet.
- The Terms of Use and Privacy Policy are drafts.

Please report crashes, wrong texts and anything that looks different from the web app, with a screenshot if you can.
<!-- what-to-test:end -->

# TestFlight "What to Test" — SocialHub 0.2.0

Paste the text between the markers into App Store Connect > TestFlight > the build > "Test
Details" > What to Test (limit 4000 characters). `apple/scripts/asc-build-status.swift
--whats-new apple/TESTFLIGHT_NOTES.md` sets it with the App Store Connect API key instead.
Update the text for every new version.

<!-- what-to-test:start -->
- On iPad, iPhone and Mac, open Log in, enter the account email, and tap Log in with a passkey. Select the existing credential and confirm once. Check that People and Chats load without a second prompt. Repeat on iPad with Stage Manager on and off.
- In People, switch between portrait and background card styles. On a manually added contact with a background, compare its square card and full profile. Repeat with a portrait-only contact. Its square and profile should show the same generated artwork behind the portrait.
- Open People signed in and signed out. Below your own circles you should now see every real public profile, with its public picture, background, name and city: your city first, then further away, then people without a city, and the dummy profiles only after all of them. Scroll to the end to load more.
- In Edit profile, set "Public city" and "Public display name". Check that People reorders around your city and that others see your city on your public profile.
- Tap a public profile and check posts and events. Signed out, the button reads "Sign up to send message requests".
- Signed in, tap Message on someone you haven't met. Write a first message (up to 500 characters) and send it. The button then reads "Request sent".
- On the other account, check the "Wants to message you" card above "These people say you've met": the first message is under the card. Swipe left (or tap X) to decline: nothing is sent back. In Settings > Privacy and security > Message requests and People, undo it. Then swipe right to accept: a normal chat opens that starts with the request, marked "Message request". Accepting doesn't make you "met".
- Try Report and Block under a request card.
- Turn off "Allow message requests from people you haven't met": the Message button disappears for people you haven't met. Turn on "Hide me from People discovery" and check you're gone from People on the other account.
- Check the push for a new message request with the app closed (it names no one), and the in-app banner with it open.
<!-- what-to-test:end -->

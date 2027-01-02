# TestFlight notes: changes waiting for the next build

Chats add one short, plain sentence per user-visible change with
`node scripts/testflight-notes.mjs add new|fixed "sentence"`. The next uploaded build lists
exactly these (deduplicated, grouped New / Fixed) and then clears them. No commit hashes, no
internal terms. Nothing user-visible changed: leave it empty ("Small fixes and improvements").

<!-- pending:start -->
- new: Choose where you are meeting right on your code: change the place, add one or take it away.
- fixed: Scanned someone's code and closed the name step? You now see that person's profile instead of an empty page.
- fixed: Notifications show your private name only to people you've met and your own groups; everyone else sees your username.
- new: The privacy policy now says what our email provider can see when you open an email. You're asked once to accept it.
- fixed: Two new chats started in a row: your other device can write in the second one within about a minute, not only after ten.
- new: Scan someone's code without an account: you see their profile at once and can write at once. Only your first message asks who you are.
- fixed: A post you hid stays hidden when you open the app again.
- fixed: Apple Watch: a video post shows a play symbol in the full-screen viewer when demo media is off.
- fixed: Apple Watch: stickers show as coloured tiles in the picker and in chats when demo media is off, as on iPhone.
<!-- pending:end -->

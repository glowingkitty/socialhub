# TestFlight notes: changes waiting for the next build

Chats add one short, plain sentence per user-visible change with
`node scripts/testflight-notes.mjs add new|fixed "sentence"`. The next uploaded build lists
exactly these (deduplicated, grouped New / Fixed) and then clears them. No commit hashes, no
internal terms. Nothing user-visible changed: leave it empty ("Small fixes and improvements").

<!-- pending:start -->
- new: Choose where you are meeting right on your code: change the place, add one or take it away.
- fixed: Scanned someone's code and closed the name step? You now see that person's profile instead of an empty page.
- fixed: Notifications show your private name only to people you've met and your own groups; everyone else sees your username.
- fixed: Posts always show their whole text, in the feed and on profiles.
- fixed: iPad: the round buttons sit beside the tab bar and no longer overlap while scrolling.
- fixed: Post details opens as a small sheet from the bottom, and the profile picture fills its shape up to the top edge.
- fixed: Calls: Verify encryption in the … menu now always reacts to the first tap.
- fixed: While you write a long post, the page follows, so the last line and the buttons stay above the keyboard.
- fixed: VoiceOver reads the suggested address in the contact form instead of only “Address suggestions”.
- fixed: Contact form: fields near the top edge react to taps again while the form is scrolled.
- new: Record audio for a post: what you say lands in the post text, where you can edit it, and one tap removes the audio.
- fixed: A post you're writing for close friends or people you've met never switches to Everyone by itself.
- fixed: Your private name is no longer erased when you open its field before your profile has loaded.
- fixed: People filters and interests: your saved details load before you can change them, so an early save no longer replaces them.
- new: The privacy policy now says what our email provider can see when you open an email. You're asked once to accept it.
- fixed: Two new chats started in a row: your other device can write in the second one within about a minute, not only after ten.
- fixed: Apple Watch: a video post shows a play symbol in the full-screen viewer when demo media is off.
- fixed: Apple Watch: stickers show as coloured tiles in the picker and in chats when demo media is off, as on iPhone.
<!-- pending:end -->

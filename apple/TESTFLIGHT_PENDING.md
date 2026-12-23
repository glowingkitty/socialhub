# TestFlight notes: changes waiting for the next build

Chats add one short, plain sentence per user-visible change with
`node scripts/testflight-notes.mjs add new|fixed "sentence"`. The next uploaded build lists
exactly these (deduplicated, grouped New / Fixed) and then clears them. No commit hashes, no
internal terms. Nothing user-visible changed: leave it empty ("Small fixes and improvements").

<!-- pending:start -->
- fixed: Posts now put recorded speech in the editable post text, with one tap to remove the audio and clear space around the composer.
- new: Event Live Activity: starts more reliably when you open the app; Report a problem shows why it isn't showing.
- new: Live Activity for events you joined starts by itself 2 hours before, in the SocialHub look, with an arrow to flip between events.
- new: Events you're interested in get one reminder a few hours before, with a Join button.
- new: Up to 3 accounts on one device: add, switch and sign out in your profile under Accounts. Long-press your picture to switch, or double-tap it to go back to the last account.
- new: Notifications say which account they are for, and tapping one opens that account.
- new: Offline, Posts, People, Events and Spaces say when the shown data was last updated.
- fixed: Adding a photo or file to a post or chat works again: + now shows Photo and File, each opening the picker directly.
- fixed: Opening + in the post composer no longer makes the card jump.
- fixed: VoiceOver finds the post text field once, and the post composer field can be tapped again.
- fixed: A new chat works on all your devices right away, not only after a short wait.
<!-- pending:end -->

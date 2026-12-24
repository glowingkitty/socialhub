# TestFlight notes: changes waiting for the next build

Chats add one short, plain sentence per user-visible change with
`node scripts/testflight-notes.mjs add new|fixed "sentence"`. The next uploaded build lists
exactly these (deduplicated, grouped New / Fixed) and then clears them. No commit hashes, no
internal terms. Nothing user-visible changed: leave it empty ("Small fixes and improvements").

<!-- pending:start -->
- new: Apple Watch: posts with several pictures page through them with a dot indicator, and long-press shows Like, Comment and Share.
- new: Apple Watch: Events and Spaces open at once from the last visit, with My upcoming events, nearby sections, a space link and Share with a QR code.
- fixed: Apple Watch: larger list and grid buttons, and your latest post now shows in the grid.
- new: Imported contacts: Call sits left of Message and starts a phone call; section headings are bigger.
- fixed: Event cards: the space name now stops before the star and Join buttons, and the Going badge moved clear of the map and filter buttons.
- new: Calendar: choose once whether SocialHub only adds events or also keeps them up to date, and change it any time in Settings.
- new: Event reminders show the space in the title and a picture; the Lock Screen card stays from 2 hours before until the event ends, with Navigate.
- fixed: Spotlight contacts show where you met and open their chat directly.
- fixed: The QR code now appears instantly every time you open Share, even on a slow connection.
- new: Voice messages you record on your Apple Watch wait safely on the watch and are sent when it is online, with a transcript from your iPhone.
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
- fixed: Posts now put recorded speech in the editable post text, with one tap to remove the audio and clear space around the composer.
- fixed: A new chat works on all your devices right away, not only after a short wait.
- fixed: A guest who has used up today's call minutes now sees why the call can't start, and no cancelled call shows up in the chat.
- fixed: A call that can't start now says why (for example no microphone access) instead of just disappearing.
- fixed: People filters: your saved details load before you can change them, so an early save no longer replaces them.
<!-- pending:end -->

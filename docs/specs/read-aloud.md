# Background read-aloud

Open a text message’s long-press or right-click menu and choose **Speak message** to play from that message in chat order. Choose **Speak new messages** under the unread divider to play the incoming messages in the opening unread snapshot. That queue stops at the snapshot’s last unread message, even if a newer message arrives. Both queues play voice messages as recordings. The regular play button on a recorded voice message still starts only the consecutive run of that sender’s recordings.

The mini-player offers play, pause, skip and stop while reading aloud and stays available across screens. The chat follows the current message. Calls pause read-aloud. Message text, transcripts and synthesized audio stay on the device. Voice attachments follow the existing encrypted media and local availability rules.

## Apple

Supertonic assigns voices on this device. Your own text always uses one fixed
voice. Each chat uses its participant IDs and visible public profile gender to
choose repeatable voices. Matching voices are used once before they repeat.
People without a visible woman or man profile value share the calm default.
Private profile values, names and voice recordings are never used to infer gender.
Assignments are recomputed when a new chain begins, so changes to the chat
roster or visible profile can change a participant’s voice.
When the full unread selection consists of recordings, it can play before Supertonic is installed.

On iPhone and iPad, the playback audio session and background audio mode keep
both queues running across app switches and lock. The players prepare one clip ahead and move forward from the audio completion delegate, with a short system background assertion around each transition.
Control Center and the lock screen show the sender’s name with play/pause,
next and previous. An interruption pauses the current clip. It resumes only
when iOS recommends resuming and the user has not paused in the meantime.
Stop in the mini-player or disconnecting a wired or wireless output ends the queue.
The same message transport is available through macOS Now Playing.

## Web and installed PWA

The browser assigns installed local voices to senders as available and uses their word-boundary events. If it cannot start local speech, the app offers the Apple TestFlight link. Apple uses Supertonic. The web has no Supertonic download and uses the existing 30 MB browser model cap.

## Playback text

At the start of playback, the text uses the theme's muted color. Completed words fade to the primary text color over 140 ms, or change immediately with Reduce Motion. The chat row and bubble retain their usual backgrounds. Recorded voice transcripts use local word timings when available and estimate progress from the audio position otherwise. Apple synthesized audio uses the current clip's position to estimate word boundaries. At completion the full text returns to its usual color.

# Background read-aloud

In the Apple app, read-aloud starts with a message from someone else and continues through the conversation in chat order, including your own messages. The read-aloud button appears on received text. The audio button on a recorded voice message starts only the consecutive run of that sender’s voice messages, stopping at text, another sender, or the end of the chat. The received message that started the chain keeps its Stop control while your own message plays. Voice messages use their original audio. Text is synthesized on device with the downloaded speech model. The player checks that each message is still available before playing it. The system media controls receive the current sender’s display name. Message text, transcripts and generated audio stay on the device and are never sent to diagnostics. Voice attachments still follow the existing encrypted media download and local availability rules.

## Apple

Supertonic assigns voices on this device. Your own text always uses one fixed
voice. Each chat uses its participant IDs and visible public profile gender to
choose repeatable voices. Matching voices are used once before they repeat.
People without a visible woman or man profile value share the calm default.
Private profile values, names and voice recordings are never used to infer gender.
Assignments are recomputed when a new chain begins, so changes to the chat
roster or visible profile can change a participant’s voice.

On iPhone and iPad, the playback audio session and background audio mode keep
both queues running across app switches and lock. The players prepare one clip ahead and move forward from the audio completion delegate, with a short system background assertion around each transition.
Control Center and the lock screen show the sender’s name with play/pause,
next and previous. An interruption pauses the current clip. It resumes only
when iOS recommends resuming and the user has not paused in the meantime.
Stop in the chat, Pause in system controls, or disconnecting a wired or wireless output ends the queue. Press Play again in the chat to start a new one.
The same message transport is available through macOS Now Playing.

## Web and installed PWA

Received text messages have a read-aloud button. The browser uses a device voice when one is available and follows the voice's word-boundary events. If it cannot start local speech, the button opens the TestFlight link for iPhone, iPad and Mac. Voice messages use their recorded audio player. The app does not download the Apple speech model on web. Web models are capped at 30 MB.

## Playback text

At the start of playback, the text uses the theme's muted color. Completed words fade to the primary text color over 140 ms, or change immediately with Reduce Motion. The chat row and bubble retain their usual backgrounds. Recorded voice transcripts use local word timings when available and estimate progress from the audio position otherwise. Apple synthesized audio uses the current clip's position to estimate word boundaries. At completion the full text returns to its usual color.

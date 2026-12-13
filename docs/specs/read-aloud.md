# Background read-aloud

In the Apple app, read-aloud starts with a message from someone else and continues through incoming messages in chat order. Voice messages use their original audio. Text is synthesized on device with the downloaded speech model. The player checks that each message is still available before playing it. The system media controls receive the current sender’s display name. Message text, transcripts and generated audio stay on the device and are never sent to diagnostics. Voice attachments still follow the existing encrypted media download and local availability rules.

## Apple

On iPhone and iPad, the playback audio session and background audio mode keep
the chain running across app switches and lock. The app prepares one clip
ahead, using a short system background assertion around clip transitions.
Control Center and the lock screen show the sender’s name with play/pause,
next and previous. An interruption pauses the current clip. It resumes only
when iOS recommends resuming and the user has not paused in the meantime.
Disconnecting a wired or wireless output pauses until the user presses Play.
The same message transport is available through macOS Now Playing.

## Web and installed PWA

Received text messages have a read-aloud button. The browser uses a device voice when one is available and follows the voice's word-boundary events. If it cannot start local speech, the button opens the TestFlight link for iPhone, iPad and Mac. Voice messages use their recorded audio player. The app does not download the Apple speech model on web. Web models are capped at 30 MB.

## Playback text

At the start of playback, the text uses the theme's muted color. Completed words fade to the primary text color over 140 ms, or change immediately with Reduce Motion. The chat row and bubble retain their usual backgrounds. Recorded voice transcripts use local word timings when available and estimate progress from the audio position otherwise. Apple synthesized audio uses the current clip's position to estimate word boundaries. At completion the full text returns to its usual color.

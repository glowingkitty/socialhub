# Background model download and Live Activities (Apple)

Native only; the web app has no counterpart (no Live Activities, and a browser tab can't download
after it is closed).

## Summary model download
- A background `URLSession` (`ModelBackgroundDownload`) carries the pinned weight file, on
  unmetered networks only, after the existing ask-once consent. It continues while the app is
  suspended, waits out network loss and is picked up again on the next launch (resume data). A
  force quit stops the system transfer; it restarts when the app is opened.
- The finished file is moved to `.partial`, checked against the pinned SHA-256 and moved into place
  atomically. Background sessions follow redirects without asking, so the redirect host list no
  longer applies to this transfer; the checksum decides what is kept.
- Speech models are downloaded inside their SDKs and still need the app.

## Live Activities
- Model download: name, bar, percentage, downloaded / total, state. Tap: `socialhub://models`.
  iOS delivers no byte progress to a suspended app, so after 30 s without an update the activity
  says "Downloading in the background" and keeps the last value until the app runs again.
- Voice recording: indicator, timer, chat name (hidden while app lock is on), Send and Cancel
  (both need the device unlocked). It ends when recording stops for any reason.
- No message content, transcripts or keys.

# Background read-aloud

Read-aloud plays the selected message and continues in chat order. Voice messages use their original audio. Text is synthesized on device with the downloaded speech model. The player checks that each message is still available before playing it. The system media controls receive the current sender’s display name. Message text, transcripts and generated audio stay on the device and are never sent to diagnostics. Voice attachments still follow the existing encrypted media download and local availability rules.

## Web and installed PWA

The same media element plays synthesized clips and original voice attachments. Hiding the tab does not stop the queue. Where supported, the browser’s [Media Session API](https://developer.mozilla.org/en-US/docs/Web/API/Media_Session_API) offers play, pause, next and previous. Each browser and OS decides which actions appear.

The next clip still needs page JavaScript and, for text, the model worker. If the browser freezes or discards the page, or the OS suspends it when the screen locks, the current clip may finish before the next can start. Installing the PWA does not grant native audio background privileges. Browsers can also block a clip started after asynchronous synthesis under their autoplay rules. Use the system Play control or reopen the tab and start playback if this occurs. See [Chrome’s page lifecycle](https://developer.chrome.com/docs/web-platform/page-lifecycle-api) and [WebKit’s autoplay policy](https://webkit.org/blog/7734/auto-play-policy-changes-for-macos/).

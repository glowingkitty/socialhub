# Asking for notification permission in context (owner request, 6 Dec 2026)

Marco found the notification switch only by accident. Both apps (iPhone, iPad, Mac, web; the Watch
follows the phone) now ask **at the first moment notifications obviously matter**, never on
launch or sign-in, and never nag.

## Moments

| Moment | When | Title |
| --- | --- | --- |
| `message` | the first message sent in a chat, or a chat opened that shows a message from someone else | "Get notified when Anna replies" (the chat's title: a person's name or the group's name) |
| `post` | the first post published (not a comment, not a draft) | "Get notified when someone comments" |
| `event` | the first event created | "Get notified when someone joins" |

Whichever comes first gets the **explanation card**; the others can later get the **reminder
card** (below). Each moment kind counts once per device.

## Cards

Explanation card (first time, permission not granted):
- title: the moment's title
- body: `message`: "SocialHub tells you about new messages and calls, even when the app is
  closed. Previews stay end-to-end encrypted." `post`: "Hear about comments and likes on your
  posts, even when the app is closed." `event`: "Hear when people join your event or reply,
  even when the app is closed."
- primary: "Turn on notifications" → the system permission prompt (iOS/macOS
  `requestAuthorization`, web `Notification.requestPermission()`), which can be shown only once.
  If the system already says "denied" (an older install, or blocked in the browser), the primary
  is "Turn on in Settings" instead.
- secondary: "Not now".

Reminder card (after the explanation card was answered without granting; at most once for each
of the other moment kinds, never twice for one kind):
- title: the moment's title; body: "Notifications are off for SocialHub."
- primary: "Turn on in Settings" when the system says denied; "Turn on notifications" when the
  system prompt was never shown (the person tapped "Not now" before it).
- secondary: "Not now".

"Turn on in Settings": Apple opens the system's notification settings for SocialHub (iOS
`UIApplication.openNotificationSettingsURLString`; macOS System Settings → Notifications →
SocialHub). Web opens the app's Settings → Notifications and reminders, which explains how to
allow notifications in the browser's site settings (a browser has no deep link). Allowed
difference: system settings vs. browser site settings.

Chats banner: in the chat list, while the explanation card was answered and permission is not
granted, a small banner "Notifications are off. You won't hear about new messages." with
"Turn on" (same action as the reminder card's primary) and a close button; closing it hides it
for good on this device.

Granted at any point (here, in Settings, or in the system): no card, no banner.

## State (per device, not synced)

Apple `UserDefaults`, web `localStorage`, key `socialhub.notificationAsk.v1`:
`{"asked": bool, "reminded": ["post", …], "bannerClosed": bool}`.
- `asked`: the explanation card was shown and answered (any button, or closed).
- `reminded`: moment kinds that already had their reminder card (the explanation card's moment
  counts as used too).
- Existing installs start with the empty state, so people who never granted (upgrades) get the
  same in-context explanation at their next moment.

## Decision (shared, tested with vectors)

`decide(moment, permission, state)` → `{card: "explain"|"remind"|null, primary:
"prompt"|"settings"|null}` and `state` after the card was shown (answering does not change it
further). `permission`: `"granted"`, `"default"` (not asked yet; Apple `notDetermined`) or
`"denied"` (Apple provisional/ephemeral count as granted).

1. `granted` → no card.
2. `!asked` → `explain`; primary `settings` when denied, else `prompt`; state `asked: true`,
   `reminded` + moment.
3. `asked` and moment in `reminded` → no card.
4. `asked` and moment not in `reminded` → `remind`; primary `settings` when denied, else
   `prompt`; state `reminded` + moment.

`banner(permission, state)` → `asked && permission != "granted" && !bannerClosed`.

Vectors: `frontend/tests/unit/notification-ask.vectors.json` (web unit spec and Apple kit test).

## Removed

- Apple asked right after sign-in (`AlertPushes.sync`) and showed the bare system prompt on the
  first post (`PostingBackground.askForNotifications`). Both are gone; tokens still register.
- Reminder flows (setting a reminder, reply reminders) keep asking when used: that is in context.

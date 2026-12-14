# Widgets (iOS, iPadOS and macOS)

Owner request, 14 Dec 2026. SocialHub has three WidgetKit widgets on the iPhone and iPad Home
Screen and Lock Screen, in StandBy, on the Mac desktop and in Notification Center
(`SocialHubWidgets`, `SocialHubWidgets_macOS`).

## The widgets

| Widget | Sizes | Shows | Tap |
| --- | --- | --- | --- |
| Recent chats | small, medium, large; Lock Screen circular (unread count), rectangular (unread count and who), inline | The latest one-to-one and group chats by last activity: picture, name, unread badge; Message and Call buttons per row (Call only for one-to-one chats) | The chat; Message opens it with the keyboard; Call starts the app's call (CallKit on iPhone and iPad) |
| Posts from people you've met | small, medium, large | The newest posts from people you've met: author, picture, a short text, the photo or video thumbnail | The post |
| Your next events | small, medium, large; Lock Screen rectangular ("Next event"), inline | The next events you joined or host that aren't over: title, date, time, place | The event |

Selection rules live in the kit (`WidgetContent`, `SocialHubKit/Widgets.swift`) and are tested in
`WidgetsTests`: no archived chats, message requests, chats still enrolling, pending groups,
community channels or blocked people; posts only from connections (not your own, not demo filler,
not removed); events only with your RSVP "going" or your own, ended events left out (end, else
start + 3 h), undated ones last. Limits: 8 chats, 6 posts, 6 events.

## Privacy

- Data comes only from what the app already decrypted on this device. The app builds the record
  and seals it with AES-GCM (key from the 32-byte widget key in the shared Keychain group, after
  first unlock, this device only) into the App Group container, with complete-until-first-unlock
  file protection and excluded from backups (`WidgetStore`, `Core/WidgetKeychain.swift`). The
  extension has no network and no Rust core. Nothing extra is sent to the server.
- Message text is **off by default**: names, pictures and unread counts only. Settings → Privacy →
  "Show message previews in widgets" adds the last message line.
- Names, pictures, previews, post text and event details are `privacySensitive`: on a locked
  device the system redacts them on the Lock Screen and in StandBy ("hide content on the lock
  screen"). Pictures and thumbnails show as neutral shapes when redacted.
- App lock on: the record carries no chats, posts or events ("SocialHub is locked"). Signed out:
  "Open SocialHub to sign in". Sign-out, account deletion and "Remove this device's data" delete
  the record and its key and redraw the widgets empty.
- Post thumbnails the system's Sensitive Content Warning flags are left out (the app would blur
  them). Pictures still loading from the server are left out.
- No link starts a call: `socialhub://widget/…` opens a chat, a post, an event or a section only.
  Call is an App Intent (`WidgetCallIntent`) that opens the app; with app lock on it opens the
  chat instead.

## Refresh

- The app writes a new record a moment after its chats, feed, events, palette, app lock or the
  preview setting change, and when it becomes active or goes to the background. It reloads only
  the widget kinds whose content changed (`WidgetSnapshot.changedKinds`), so the WidgetKit budget
  is spent only on real changes.
- The Notification Service Extension (iOS) updates the record for a new message: the chat moves
  to the top with one more unread message (its line only with previews on and an opened preview),
  then reloads Recent chats.
- Chats and posts reread the record hourly. The events widget has an entry at each event's lead
  (3 h before), start and end; its Smart Stack relevance is 100 from the lead until the end, 60 on
  the same day, 30 within two days (`WidgetRelevance`), so the next event surfaces before it starts.

## Links

`socialhub://widget/chat/<id>`, `…/chat/<id>/compose`, `…/post/<id>`, `…/event/<id>`,
`…/open/chats|posts|events` (`WidgetLink`).

## Design

The app's palette (the record carries it), light and dark, Lexend Deca, the design tokens'
colours (surface, ink, muted, accent, accent soft) and the app's icons (chats, posts and events
artwork; SF Symbols for phone and play like the call UI). Tinted and accented Home Screens use
`widgetAccentable` and desaturated photos.

## Parity

Widgets are a native-only system integration (like Spotlight and Siri): the web has no
equivalent, so the setting "Show message previews in widgets" exists only in the Apple apps.
The Mac has no Lock Screen accessories.

## Tests

Kit `WidgetsTests` (selection, privacy, Notification Service Extension update, links, relevance,
sealing); UI `WidgetLinksUITests` (links and the setting). The widgets themselves are checked on
the Simulator's Home Screen and Lock Screen and on a device.

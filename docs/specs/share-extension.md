# Sharing into SocialHub (Share Extension and web share target)

Owner request, 13 Dec 2026. Content from any app can be shared into SocialHub through the system
share sheet: iOS/iPadOS and macOS through the **SocialHub Share Extension**, the installed web app
(PWA) through the **Web Share Target**.

## What can be shared

Web links (with the page title the host app passes), photos, videos, PDFs and other files, and
plain text, up to 10 files. Parsing (`ShareIntake.parse`, web `parseIncomingShare`):

- the first http(s) link becomes the share's link; a text that is exactly one link becomes the link;
  otherwise the first link inside the text is the link and the text stays as written;
- later links and non-web URLs stay in the text; a title equal to a text is dropped (some apps pass the text as the title);
- a file's kind comes from its type identifiers (Apple) or MIME type (web), else its extension:
  image, video, PDF, or file.

## Destinations

One bottom sheet ("Share to SocialHub"), in the app's sheet design and icons, with a preview of
what is shared and three choices:

1. **Chat**: suggested chats on top (on iPhone and iPad the chat the system's direct-share row
   suggested, then the most recent ones), the recent chats below, and a search over all 1:1 chats,
   groups and community channels (`ShareTargetList`). An optional message goes with the share.
   Sending encrypts and sends like any chat message: text, link and files as attachments.
2. **New post**: opens the post composer prefilled with the text, link and media; the audience is
   chosen there as usual.
3. **New event** (links only; offered first for event platforms: Luma, Meetup, Resident Advisor,
   Eventbrite, `EventLinks.isEventPage`): opens the event composer as an *external* event with the
   link, and with title, date and place where the page provides them.

### Event links: read on the device only

The server never fetches external event links (unchanged rule, `docs/specs/events.md`). The
creator's own device reads the page: the app downloads at most 1.5 MB over an ephemeral session
without cookies, and `EventPageMetadata.parse` reads schema.org `Event` JSON-LD, then OpenGraph and
`event:` meta tags, then `<title>`. The composer shows "Title, date and place come from the page,
read on this device. Check them before saving." and nothing is saved before the person saves.

On the web a page on another site can't be read by the browser (CORS), so the web prefills the
link and the title the sharing app passed; the person fills in date and place (documented parity
difference).

## Apple: hand-over and encryption

The extension doesn't run the shared Rust core: its MLS state and keys live in the app, and share
extensions have a ~120 MB memory limit that large videos and the core would not fit. Instead:

1. The app keeps a **share key** (32 random bytes, `ShareKeychain`) in the shared Keychain group
   `dev.socialhub.shared` while signed in, and writes the sendable chats (`ShareTarget`: id, title,
   kind, community name) sealed with it into the App Group (`ShareInbox.writeTargets`). Sign-out
   deletes the key, the chat list and every pending share.
2. The extension reads the items (files are copied, never loaded into memory), lets the person
   choose, and writes a `ShareRequest` sealed with AES-GCM (key derived by HKDF from the share key)
   plus the copied files (file protection until first unlock, excluded from backup) into
   `ShareInbox/<id>/` in the App Group.
3. It opens `socialhub://share/<id>`. If the system doesn't open the app, a local notification
   "Tap to finish sharing in SocialHub." does; the app also picks up pending shares whenever it
   becomes active.
4. The app finishes the share: chat sends go through the normal encrypted send and the media
   upload queue (large files included), post and event open their composers prefilled. The share's
   folder is deleted afterwards; unfinished shares expire after 24 hours.

Without a share key (signed out, or never opened since installing) the extension says "Open
SocialHub and sign in to share."

App Group: iOS uses the already registered `group.dev.socialhub.app.notifications`; macOS the
team-prefixed `$(TeamIdentifierPrefix)dev.socialhub.share` (no portal registration on macOS).

### Direct share suggestions (iPhone, iPad)

The app donates an `INSendMessageIntent` per chat you send in (1:1 chats, groups and community
channels; conversation id = chat id, group name for groups and channels; never message text),
while "Show SocialHub in Spotlight" is on and app lock is off. The extension declares
`IntentsSupported: INSendMessageIntent`, so those chats appear in the share sheet's top row; picking
one opens the extension with that chat suggested first. Donations are deleted on sign-out, app lock
and when Spotlight is turned off (as before).

## Web: share target

`manifest.webmanifest` declares a `share_target` (POST, multipart: `title`, `text`, `url`,
`files`). The service worker (`static/reminder-sw.js`) answers the POST: it keeps the form in the
`socialhub-share` cache and redirects to `/?share=<id>#chats`; the app reads it, removes it and opens
the same sheet. Chrome/Edge/Android support it for installed apps; Safari has no share target.

## Tests

- Kit: `ShareIntakeTests` (links, text, images, videos, PDFs, files, limits, event platforms, chat
  list, sealed inbox), `EventPageMetadataTests`.
- Apple UI: `ShareSheetUITests` drives the app's share sheet with a synthetic share
  (`-SHShareFixture`) for each destination.
- Web: unit spec for the parser, a Playwright flow for the share sheet (chat, post and event).
- Manual: a physical-device check of the system share sheet from Safari and Photos.

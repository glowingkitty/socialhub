# Sharing into SocialHub (Share Extension and web share target)

Owner request, 13 Dec 2026. Content from any app can be shared into SocialHub through the system
share sheet: iOS/iPadOS and macOS through the **SocialHub Share Extension**, the installed web app
(PWA) through the **Web Share Target**.

## What can be shared

The sheet accepts plain text, web pages and up to ten photos, videos, PDFs or other files.
Apple identifies attachments with UTType conformance. The browser uses MIME types and file
extensions. When any file is present, the host's title, text and URL are omitted. The file and its
source count as one item. The sheet shows file names and sizes, photo thumbnails and a rendered
first page and page count for PDFs. Files above the existing upload limit show an error.

## Destinations

- **Chat** lists people, groups and community channels by recent activity. Choose several to send
  separately to each. The message field and Send stay visible below the list. When there are
  multiple recipients, the sheet explains that it creates no group, and the button shows the count.
  A source URL never accompanies a file. A link shared on its own still gets its own message and
  link card. Guests can send text.
- **New post** opens the prefilled composer in one step. The extension includes the editable
  caption and audience choice. A Free account sees the subscription requirement.
- **New event** appears for web pages. Direct media and document links omit this destination.
  The compact Apple extension form includes the title, start and end pickers, audience and an
  on-device MapKit place search. The sharing app's link becomes the event's external link.

The system extension omits the microphone. The in-app and browser sheets can still record voice
messages where a microphone is available. The chat card offers Download while the file is remote
and uses the local copy after it arrives.

### Link previews: built on the sender's device

A shared link goes as its own message so its card (title, description, picture; the domain comes
from the link itself) can show. The card is built on the sender's device before sending and
travels end-to-end encrypted inside the message; receivers and our server never fetch anything:

- Apple: the extension keeps the title and preview picture the sharing app gives (Safari's page
  title and image, `NSItemProvider.loadPreviewImage`), made into a 160 px JPEG of at most 8 KB
  (`LinkThumbnail`). Before sending, the app fills the gaps with LinkPresentation
  (`LPMetadataProvider`, title and image; it handles redirects and large pages such as YouTube's)
  and the core's reader (`sh_core_link_preview`, which adds the description) (`LinkCardBuilder`).
- Web: the sharing app's title, plus what the browser may read from the page. Most sites block
  that (CORS), so web cards usually have the title and domain only. A relay for that is proposed
  in `docs/reports/link-previews.md`.
- Card format: `title` (≤160), `thumbnail` (JPEG ≤160 px, ≤8 KB), `description` (≤240, new),
  checked again by every client (`link_preview::attached_to`). Older clients ignore the
  description.

### Event links: read on the device only

The server never fetches external event links (unchanged rule, `docs/specs/events.md`). The
creator's own device reads the page: the app downloads at most 1.5 MB over an ephemeral session
without cookies, and `EventPageMetadata.parse` reads schema.org `Event` JSON-LD, then OpenGraph and
`event:` meta tags, then `<title>`. The composer shows "Title, date and place come from the page,
read on this device. Check them before saving." and nothing is saved before the person saves.

On the web a page on another site can't be read by the browser (CORS), so the web prefills the
link and the title the sharing app passed; the person fills in date and place (documented parity
difference).

## Apple delivery

The extension reads account access, the recipient list and a short-lived upload authorization
snapshot sealed with its shared Keychain key. App Lock removes the extension's access.
Sign-out removes the key, snapshots and pending data.

After confirmation, the extension writes a sealed request to its shared App Group, enqueues
file-backed background requests when it can prepare the attachments, and dismisses without
opening SocialHub. The Rust core strips metadata and seals transfer chunks. It prepares documents
one file at a time and streams larger opaque files in bounded chunks. Photos, videos and larger
formats whose metadata requires preparation use the app's normal media pipeline.

The app handles background transfer completion and queued processing. It resumes missing chunks,
completes the server media objects, and sends through the live Rust core. The app alone advances
the chat encryption state. A queued chat stores stable message IDs and acknowledgements for each
recipient so retries skip sends already acknowledged. Unfinished work remains on disk until
receipt, expiration after 24 hours, or sign-out. Failure notifications offer Retry.

iOS uses the registered `group.dev.socialhub.app.notifications` App Group. macOS uses the
team-prefixed `$(TeamIdentifierPrefix)dev.socialhub.share` App Group.

### Direct share suggestions (iPhone, iPad)

The app donates an `INSendMessageIntent` per chat you send in (1:1 chats, groups and community
channels; conversation id = chat id, group name for groups and channels; never message text),
while "Show SocialHub in Spotlight" is on and app lock is off. The extension declares
`IntentsSupported: INSendMessageIntent`, so those chats appear in the share sheet's top row; picking
one opens the extension with that chat already selected. Donations are deleted on sign-out, app lock
and when Spotlight is turned off (as before).

## Web: share target

`manifest.webmanifest` declares a `share_target` (POST, multipart: `title`, `text`, `url`,
`files`). The service worker (`static/reminder-sw.js`) answers the POST: it keeps the form in the
`socialhub-share` cache and redirects to `/?share=<id>#chats`; the app reads it, removes it and opens
the same sheet. Chrome/Edge/Android support it for installed apps; Safari has no share target.

## Tests

- The Apple kit covers item types, file precedence, event eligibility, sealed storage and
  persisted recipient progress across retries. The Rust test checks that staged chunks decrypt to
  the original file and that resuming sends only missing chunks.
- Apple UI tests drive synthetic shares through the same sheet and compact extension forms.
  Simulator and TestFlight checks cover the system share extension's lifecycle separately.
- Playwright covers the bare PDF preview and sends a synthetic PDF to two separate chats on phone
  and desktop.

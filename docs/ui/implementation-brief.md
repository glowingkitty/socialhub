# SocialHub UI implementation brief

> **Older design record.** [The refined design](refined/README.md) (25 Dec 2026) is binding for web and
> Apple and wins wherever this page says something else. Keep this page only as history.

The implementation translates the MySocialHub Figma wireframes into a responsive, browser-local React demo. The user approved realistic sample content, photographs, and three coordinated color palettes while preserving the design’s hierarchy, grouping, rounded cards, large circular portraits, and floating navigation. This is a functional design demonstration, with no backend or account service implied.

## Design targets

Figma file: `nKBWFSWbp2shxCYQ8glOk5`.

| Area | Source nodes | Intended translation |
| --- | --- | --- |
| People | `116:548` | Rounded person cards, profile imagery, search and contact actions. |
| Posts | `1:2` mobile; `15:1084` desktop layout | Author, visibility, body/media, likes and comments in rounded feed cards. |
| Events | `1:75` mobile list; `150:2615` detail; `15:1384` desktop list | Map above image/metadata cards; centered event title, familiar attendees and RSVP. |
| Spaces | `225:4886` list; `225:4914` desktop list; `225:5017` detail | Map, image/metadata cards, rating, familiar visitors and saved state. |
| Chats | `1:163` mobile list; `156:4250` mobile conversation; `15:1555` desktop split; `156:4008` desktop list | Recent/older conversations, avatar cards, alternating messages and an anchored composer. |
| Add contact | `13:623` scanner/search; `14:683` manual form | Search or manual entry with clear cancellation and browser-local saving. |
| Profile | `26:487` banner variant; `144:1577` compact variant | Clipped oversized circular header, overlapping portrait, identity, description, follow/meeting/message actions and plain content tabs. |
| Share profile | `3:513` | QR presentation, identity, selectable sharing and meeting-response entry point. |

High-fidelity code contexts and screenshots were inspected before implementation. Detailed measurements and asset mappings are in [design-details.md](design-details.md). Raw design exports and provenance manifests are private under `.local/ui-design/`; screenshots are reference evidence, never runtime page assets. Figma remains unchanged.

## Responsive decisions

Phone verification targets 390 × 844; laptop verification targets 1440 × 900. The approximately 390 × 812 source phone frame supplies proportions, rather than a fixed-height clipping container. The shell owns the top controls and floating five-item navigation. Content reserves space for that navigation so fields, messages and actions remain reachable.

Events and Spaces use a full-width, approximately 249px mobile map, followed by a single card column with roughly 14px side margins. At 900px and wider, cards use two columns within a maximum 1100px region; detail views place the hero/identity/actions beside description, venue information and a map. This preserves the desktop list design’s two-column structure while allowing real descriptions to wrap.

Chats use one view at a time on phones: the list, or the selected conversation with a Back to chats control. At laptop widths, the list stays in a sidebar and the conversation fills the adjacent panel, following `15:1555`. Message bodies grow naturally with user text. The composer supports Enter to send and Shift + Enter for a newline. New chat opens a keyboard-accessible local people chooser. Selecting a conversation clears its unread count.

Profiles retain a large circular portrait and prominent meeting action. Horizontal tabs can scroll on small screens. Posts and person cards adapt to the available width rather than using the original absolute coordinates. Component preview fixtures are colocated with their source; full-page fixtures export `layout='fill'`.

## User-approved differences

The palettes `terracotta`, `lagoon`, and `orchid` are selectable through `?palette=terracotta`, `?palette=lagoon`, and `?palette=orchid`. Shared tokens supply surfaces, text, borders, accent, and soft accent. Active filters, RSVP/save controls, selected conversations and map markers use those accents. Colors are an approved extension of the grayscale wireframes; the supplied static icon and QR artwork remains locally referenced rather than replaced by unrelated iconography.

Checkerboard and plain-circle media placeholders become illustrative seed photographs. Sample names, biographies, posts, events, opening hours, ratings, locations and conversations are demo records. They do not identify photographed people, assert an affiliation, describe real attendees, establish venue schedules, or report current availability. For attribution, describe these as “Illustrative photographs from Unsplash,” and retain individual photo URLs/credits in the image provenance manifest when available; do not invent photographers or a license claim for unidentified files.

The maps are illustrative CSS street/river compositions with keyboard-accessible buttons linked to actual demo records. Each is marked “Illustrative map · Berlin.” They are not a live map, routing service or geolocation claim. Marker positions are sample coordinates.

The chat composer saves message text locally and never generates a fake automatic reply. An attached filename may be included in a message, with explicit text that file contents are not uploaded. Emoji insertion is implemented; microphone and camera actions are omitted where no corresponding behavior is implemented. Conversation copy identifies this as a demo saved on the device, without asserting production encryption.

The profile design’s authenticated/unauthenticated names conflict with visible banner treatment, so the UI treats them as layout variants rather than proof of authentication. The duplicate WhatsApp field in the manual-contact source appears to be an unfinished design copy. Meeting confirmation and follow states represent local demo interactions. Source QR identity and share links are illustrative unless generated from the selected local profile.

## State and verification

Selections, attendance, saved spaces, conversations and other demo changes use the shared browser-local persistence module. No source data is sent to a backend by these interactions. Search filters existing seed records. Event venue navigation selects the matching space; attendee and visitor links select the matching local person profile.

Compilation, component previews, responsive screenshots and real Playwright interaction recordings must be checked against the final integrated React source. Prior Svelte verification does not verify this migration. Current check/build, interaction and reviewed recording results belong in [React migration evidence](../reports/react-migration.md), with artifacts under `frontend/test-results/` and `frontend/static/proof/`.

## Structural correction after user review

Palette exploration does not authorize composition changes. Restored clipped oversized circles, original overlaps, plain profile tabs, map/header layering and original first-card positions. Removed invented marketing headings and default inline toolbars. In sharing, customization opens from the original button and the bottom arc carries an actionable incoming meeting request. New geometry checks cover these reference relationships.

## Full-board completion pass

The seven-board state inventory is in [artboard-coverage.md](artboard-coverage.md),
with a runnable navigator at `/dev/artboards`. The implementation includes phone,
tablet, desktop and162px compact web layouts; desktop list/detail rails; full and
split chat lists; portrait/video/fullscreen posts; social contact import; grouped
people; public/member profile variants and tabs; real sample projects; and saved
sharing aliases/channel presets. Route, dialog and menu transitions honor reduced
motion. Header utilities use container width to switch between More and Settings
plus Search. Existing saved demo data is migrated without dropping user edits.

Fresh Figma tool access reached its Starter quota. Further work uses the saved
code contexts, screenshots and full frame metadata, as explicitly requested by
the user. The coverage map separates implementation from fresh visual fidelity.
Compact opaque summary instances have only the available structure reproduced;
the app does not invent unavailable internal artwork.

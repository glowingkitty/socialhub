# Saved artboard coverage

> **Older design record.** [The refined design](refined/README.md) (25 Dec 2026) is binding for web and
> Apple and wins wherever this page says something else. Keep this page only as history.

Open [the local artboard navigator](http://localhost:5187/dev/artboards). It maps the seven main boards to live application routes, isolated page states, and individual component fixtures. All registered component defaults and variants are discovered from their actual `.preview.ts` files; hidden shell fixtures are excluded.

The viewport controls create an actual iframe at **162, 390, 768, or 1512 CSS pixels**. They change media queries and the containing viewport for fixed elements, rather than scaling a desktop screenshot. Default heights are 197, 812, 1024, and 982 pixels respectively. “Tall canvas” increases the frame height for inspecting content below the first screen. The surrounding pane scrolls horizontally when a desktop iframe exceeds the available window width. A palette selector and a direct state link retain the selected width and palette.

## Reference boundary

Fresh Figma screenshots/design context are currently blocked by the Figma MCP Starter-plan quota. The user authorized continuing from the saved references. The source evidence is `.local/ui-design/full-metadata.xml`, the existing cached high-fidelity contexts/screenshots, and the screenshots successfully obtained before the quota was exhausted. No upgrade was purchased. The navigator is a coverage map; it does **not** establish fresh or exact visual fidelity. Final rendered comparison, geometry checks, and interaction proof remain separate verification work.

The original watch-sized references are implemented as compact web layouts. The 768px tablet choice exercises responsive web behavior; it does not imply a dedicated tablet artboard exists for every screen. Color palettes preserve the composition of the saved wireframes.

## Board and state map

| Board | Saved reference frames/components | Available targets |
| --- | --- | --- |
| People `137:1294` | Phone `116:548`, scrolling `2:275`, travel groups `116:667`; desktop `15:1084`; compact `154:2012`, `154:2060`; public card `3:334` | `/people`, profile selection, `pages/PeoplePage` with `view: travel`, `PeopleGroup`, `ProfileCard` including public variant |
| Posts `137:1295` | Phone `1:2`, desktop `2:64`; horizontal `116:770`/`130:1945`; vertical `118:920`/`130:2063`; text `118:946`; fullscreen `130:2094`/`130:2218`; compact `154:2151`/`155:2862` | `/posts`; `PostCard` default, portrait, video, textOnly, public, ai; `PostMediaViewer` default, portrait, video; `PostComments` |
| Events `137:1309` | List `1:75`/`15:1384`; detail `150:2615`/`132:3119`; compact `155:3318`/`155:3767`; card `123:973`/`132:3076` | `/events`; `pages/EventsPage` list/detail/compactList/compactDetail; `GatheringCard` event/going/emptyEvent/watchEvent; `CommunityMap` |
| Spaces `225:4885` | List `225:4886`/`225:4914`; detail `225:5017`/`225:4985`; compact `225:5038`/`225:5063`; cards `225:5447`/`225:5448`/`225:5458` | `/spaces`; `pages/SpacesPage` list/detail/compactList/compactDetail; `GatheringCard` space/emptySpace/watchSpace; `CommunityMap` spaces |
| Chats `137:1310` | List `1:163`/`156:4008`; detail `156:4250`/`15:1555`; compact `156:3893`/`156:4266`; row `126:1821`; bubbles `168:4420`/`168:4421`/`169:4543`/`169:4544`; composer `225:5774` | `/chats`; `pages/ChatsPage` list/detail/compactList/compactDetail; `ChatListItem`, `MessageBubble`, `MessageComposer` and their variants |
| Add contact `177:2787` | Scanner `13:623`/`189:2787`/`189:2805`; manual `14:683`/`194:2866`/`194:2853`; imported contact `199:3158`/`195:3251`/`199:3196`; contact section `198:3131` | `/add_contact`; `pages/AddContactPage` scanner/manual/add-platform; `ContactForm`; `SocialContactDetail` (saved contact) |
| Profile `137:1407` | Public `26:487`/`144:1461`; member `144:1577`/`15:1199`; posts `46:599`; about `61:475`; mutual people `61:517`; events `61:490`; projects `61:504`; share `3:513`/`150:1654`; compact profile/share `209:3474`/`210:3714` | `pages/ProfilePage` connected/own/public/about/mutual/events/projects; `ProfileHeader`; `ShareProfile`; `PeopleGroup`; `ProjectCard`; `PublicProfileBanner` |

Use the navigator’s **Individual components** section for all exact fixture names, including navigation, icons, map selection/empty states, disabled composers, read/group/empty chats, outgoing/long messages, and other supporting variants. Component callbacks can emit observable preview events; use live routes when verifying persistence or transitions between application sections.

## Functional scope

All application data remains browser-local demo data. Added contacts (scanned, pasted, typed or entered manually) save locally, with photos in IndexedDB; see [the add-contact report](../reports/add-contact-flow.md). Scanning a SocialHub QR opens a profile and still requires an explicit connection request; it does not grant private access automatically. Camera scanning depends on real browser support and permission. NFC is a placeholder; scanned social accounts are stored as links only, never connected. Public-profile prompts do not imply an implemented authentication service.

The navigator includes `noindex,nofollow,noarchive`. It loads one selected iframe at a time. Changing states or viewport controls creates a fresh iframe, while the same-origin demo localStorage remains shared. This document records coverage and limitations, not a claim that all combinations have passed screenshot or video review.

The post video fixture `/media/studio-moment.mp4` is an eight-second illustrative
motion study made locally from the existing art photograph, with a quiet
generated tone for exercising playback and mute controls. It is sample post
media. The proof gallery uses actual browser recordings of interaction.

The header switches by available container width: a wide header exposes Settings
and Search, while a narrow sidebar retains More. Profile navigation uses browser
view transitions; dialogs and menus use shared browser animations. Both honor
reduced-motion preferences.

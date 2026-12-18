# Contacts in Spotlight, Siri and system suggestions (Apple)

Status: implemented 13 Dec 2026 (iPhone, iPad, Mac). Native-only: the web has no system search.

## What the user gets

- **Search**: a connection's name, nickname (the private name you see for them, when it differs)
  or handle finds them in Spotlight, with a small thumbnail (their profile photo, else their
  generated avatar). Tapping the result opens their profile in SocialHub.
- **Actions**: Siri, Shortcuts and Spotlight can run *Message <contact>* (opens the one-to-one
  chat) and *Call <contact>* (the app's normal call; on iPhone and iPad through CallKit). Phrases
  such as "Call Lena in SocialHub" work in English and German.
- **Suggestions** (iPhone and iPad): after you message or call a contact, SocialHub donates the
  interaction (`INSendMessageIntent` / `INStartCallIntent`; name, thumbnail, an opaque chat id,
  never message text), so iOS can suggest SocialHub for that person.
- **Deep link**: `socialhub://contact/<id>` opens the profile, `socialhub://contact/<id>/message`
  the chat. There is deliberately no call link: any app or web page can open a URL, so a call
  starts only from a system Call action.

## Saved and imported contacts (not on SocialHub)

- Everyone you saved or imported (Signal, WhatsApp, Telegram, Instagram, SMS, address book …) is
  indexed by name with their photo (else the generated avatar) and their messenger names as the
  description (kind `Imported`, `SpotlightEntry.imported`). No numbers, handles, notes or
  addresses are indexed. Tapping the result opens their saved profile.
- **Message** (Spotlight action, Siri "Message Alex in SocialHub", `socialhub://contact/<id>/message`)
  opens the leftmost messenger chat, the same target the profile's messenger icon opens
  (`ContactReach.targets`): the contact's own messenger order when set, else the icon order
  (Signal, WhatsApp, Telegram, Instagram, Bluesky, Mastodon, then the phone's WhatsApp, Signal, SMS).
  It goes through `openContactMessenger`, so the SocialHub invite copy happens exactly when the
  profile icon would copy it. No messenger, or Open / Call: the saved profile opens.
- Order hook: `AppModel.messengerOrder(for:)` (apple `AppModel+ContactActions.swift`) returns nil
  until the profile redesign stores the editable order in the contact's encrypted data; it
  expects the messenger keys `signal`, `whatsapp`, `telegram`, `instagram`, `bluesky`, `mastodon`,
  `sms`, leftmost first. Nothing else changes when it is wired.
- Same privacy rules: on-device only, nothing new on the server; deleting a contact, turning the
  setting off, signing out or app lock removes the entries.

## Privacy

- Settings → Privacy → **Show SocialHub in Spotlight** (on by default) covers all of it. Turning
  it off removes the index, the donated interactions and the contacts offered to Siri.
- Signed out, app lock on or the setting off: nothing is indexed or offered, and donations are
  deleted. A call action under app lock only opens the chat.
- Only connections are contacts. The index is on-device (on iPhone and iPad protected while the device is locked);
  SocialHub sends nothing for it to Apple or its servers. Privacy policy: "Spotlight, Siri and
  contact suggestions".

## Implementation

- Kit: `SpotlightEntry` (kind `contact`, alternate names, thumbnail key) and `ContactShortcuts`
  (matching, deep link). Tests: `ContactShortcutsTests`, `SpotlightEntryTests`.
- App: `Features/Privacy/SpotlightSearch.swift` (index, thumbnails, `associateAppEntity`),
  `Features/People/ContactIntents.swift` (`ContactEntity: IndexedEntity`, `EntityStringQuery`,
  open/message/call intents, `SocialHubShortcuts`), `Features/People/AppModel+ContactActions.swift`,
  `Features/Privacy/ContactDonations.swift`. Siri phrase translations:
  `Resources/Localization/AppShortcuts.xcstrings`.

## What the OS supports (checked Dec 2026)

| Surface | iOS/iPadOS 26 | iOS/iPadOS 27 | macOS 26 |
| --- | --- | --- | --- |
| Contact found in Spotlight, opens profile | yes (Core Spotlight) | yes | yes |
| App Shortcuts (Message/Call) when searching the app or a contact | yes | yes | yes |
| Run an app action directly from Spotlight with its parameter | via App Shortcuts only | via App Shortcuts; entity schemas feed the semantic index for Siri | yes: Spotlight runs App Intents (actions, quick keys) |
| Buttons on an individual Spotlight result | no public API | no public API found | actions panel for App Intents |
| Share-sheet people row | needs a Share extension declaring `INSendMessageIntent` (not built) | same | n/a |

Fallbacks: where an action can't sit on the result, the result opens the profile, which has
Message and Call; the App Shortcuts stay available from Spotlight and Siri. The share-sheet people
row needs a separate Share extension, a follow-up if wanted.

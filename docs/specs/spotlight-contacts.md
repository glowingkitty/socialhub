# Contacts in Spotlight, Siri and Shortcuts

On iPhone, iPad and Mac, a contact result shows their name, photo or generated avatar, and one
line for the meeting place and month or year. The line falls back to the city when one is known.
Alternate names help match a search. Tapping the result opens the SocialHub conversation or the
saved contact's first usable messenger in profile order. A contact without a messenger link opens
their saved profile. The existing `socialhub://contact/<id>` profile link and `/message` chat link
are independent of Spotlight.

## System actions

- For an imported contact with a saved phone number, Core Spotlight receives `phoneNumbers` and
  `supportsPhoneCall`. Apple controls the phone button and any FaceTime options. Apple documents
  the pair for calling a phone number and provides no separate FaceTime attribute or a way to
  redirect that button to a non-phone VoIP recipient.
- The SocialHub **Call** App Shortcut offers only SocialHub contacts and starts a voice call
  through the app's normal call flow (CallKit on iPhone and iPad). The iOS `INStartCallIntent`
  handler also resolves SocialHub recipients and hands off to the same call flow. “Call [name]
  in SocialHub” identifies the app. When the request omits the app name, Siri chooses the calling
  app according to system preferences and interactions.
- **Message [name]** uses a contact-parameter App Shortcut. The app supplies contact suggestions
  with images, publishes parameter changes and associates the entity with the result. Apple
  documents this mechanism for parameterized shortcuts in Spotlight. It does not guarantee a
  Message button on each contact row. Test using the contact name and by searching for SocialHub.
- Signal, WhatsApp and Telegram are opened through the contact's saved chat link. SocialHub
  makes no call on the contact's behalf in those apps.

Sources: [Core Spotlight indexing and phone actions](https://developer.apple.com/documentation/CoreSpotlight/adding-your-app-s-content-to-spotlight-indexes), [SiriKit Start Call](https://developer.apple.com/documentation/Intents/INStartCallIntent), [App Shortcuts in Spotlight](https://developer.apple.com/videos/play/wwdc2023/10102/), [App Intents in Spotlight](https://developer.apple.com/videos/play/wwdc2025/260/).

## Index lifecycle and account scope

Previously every item inherited the system expiration date. Writes came from SwiftUI change
and activation handlers, the background refresh never updated the index, and write errors were
discarded. Any of these could leave an unchanged contact missing; the intermittent device report
does not identify which happened.

The named on-device index uses complete data protection on iOS and iPadOS. Items have an explicit
long-lived expiration date and account-scoped identifiers. The first snapshot of a launch rebuilds
the index, replacing earlier metadata and identifiers after an update. The active session's live
connections and successful reads of its encrypted contact book supply the contact data, including
meeting details and phone numbers. When the active session changes, the writer clears the old
index before it publishes the next account. Old result and shortcut identifiers fail the current
account check. The account switch implementation should submit a snapshot as soon as the old
session is cleared and again after the new session opens.

The app submits local changes, retries when protected data becomes available, uses the existing
iOS background refresh, and handles both Core Spotlight reindex delegate callbacks. The background
refresh timing is up to iOS. The in-app delegate repairs the index when the process can access its
local store. There is no separate Spotlight maintenance extension with access to the private
store. Failures are logged with the fixed operation name and numeric error code. A partial write
invalidates the applied snapshot, so the next attempt rebuilds it. Photos that arrive later also
refresh their result.

Turning Spotlight off, enabling app lock, or signing out clears indexed data and suggestions.
Contact notes, addresses, message bodies and private posts stay out of the index. SocialHub does
not upload the index or the donations. The web has no system search counterpart.

## Verification

Kit tests cover the one-line summary, phone-only metadata, account-scoped identifiers, deletions,
photo updates and full reindexing after a reset. The iPhone/iPad and Mac privacy-setting UI tests
capture the settings text. For system verification, install a TestFlight build on an iPhone with
synthetic contacts. Check a SocialHub contact and an imported contact with a reordered messenger,
a phone number and a thumbnail. Capture the compact result and expanded actions. Try the
app-qualified Siri call and the parameterized Message shortcut, then repeat searches after force
quitting, updating the app, editing and deleting a contact, switching accounts and turning off the
Privacy setting. A settings screenshot alone does not verify the system surfaces.

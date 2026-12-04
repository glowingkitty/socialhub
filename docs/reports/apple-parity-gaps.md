# Apple parity gaps

Reviewed 3 December 2026 for iPhone, iPad and Mac against the live web capture and the SwiftUI source. Apple device screenshots depend on the release build.

## Onboarding, People and profiles

| Web state | Apple implementation and remaining differences |
| --- | --- |
| Email code and signup errors | Inline validation, resend, change email and the same required account fields. Apple uses system AutoFill. |
| Full QR link and consent | Native Share displays and copies a full URL. An external camera opens the web flow. In-app camera and paste use the same Rust preview ticket and local encrypted save. The Mac accepts pasted links. Camera and NFC still need a device check. Before consent the Apple sheet blurs the Chats screen. Web can also show the pending peer’s chat header at that stage. |
| Immediate chat, place and banner | The native port redeems after consent, opens chat, then offers Skip or Save and share. Search closes after selection and nearby history is read from the encrypted address book. MapKit supplies native results. The owner’s banner and the received place are read through the shared core. |
| Guest calls and attachments | Native copy matches the web, and the same API enforces 30 minutes per UTC day. Live staging connected voice and video in both browser contexts and decoded remote video in both. The E2B call-answer and daily limit assertions passed. Native call setup, media and incoming system presentation still need device verification. |
| Pictures, backgrounds and About | Manual-contact viewers support Add, Replace and Remove. Own media opens full screen and supports Private and Public tabs or a swipe. Native photo picking uses the system picker. Private picture replacement and removal use the revision received with the encrypted peer card. A background refresh also checks public pictures. |
| Contact invitations | A personal link uses the shared targeted invite operations. The linked profile uses the peer’s picture first and exposes the inviter’s saved picture as a second view. Some messengers require the platform clipboard before the composer opens. |
| Zoom | Web buttons keep single-tap behavior and allow browser accessibility zoom. Apple uses native controls and system accessibility zoom. |

## Earlier web changes with native gaps

| Area | Remaining work |
| --- | --- |
| Post media metadata | The Apple bridge uses the shared Rust stripping dispatcher. The native uploader applies the AI marker through a fresh upload only for labelled public media. An own-post download opens the system save panel with the full stored file or a ZIP. Device verification of pass-through and remuxed video remains open. |
| Own public profile | Add a public-only profile preview that filters posts and uses the public image and background. The own media viewer already switches between the two variants. |
| Profile backgrounds | Measure the header circle in the active layout and align the crop editor’s responsive breakpoint with the web. |
| Moderation and post viewer | Comment edit time is exposed as a native tooltip and accessibility hint. Compare expanded captions, the menu inside the map viewer, and scroll restoration after closing it. |
| Notifications | Group message banners now use the group picture. Verify the hidden-post alert while the app is closed on a device. |
| Invite request cards | Compare swipe priority within the People scroll and the fixture guest’s account action. |

See the [onboarding handover](../handovers/3d0fd39f-d078-45b1-a22e-7c8f0ebc0147.md), [invite link handover](../handovers/ae6c6a39.md), [profile background handover](../handovers/profile-backgrounds-1e.md), and [posting and moderation handover](../handovers/00794807-posting-moderation.md).

## TestFlight feedback on profiles, post viewing and passkeys

- Author profiles (4 December 2026). The native public feed carries the author’s account ID
  through to the author posts endpoint. The header accepts remote profile pictures, signed-in
  profiles refresh both the picture and background, and public author routes with an online device session
  load the public background. A guest without an online device session can see public posts
  and pictures. The web guest panel has no background. Native guest profiles use the full
  profile layout, while the web guest panel presents a compact profile and public posts.
- The native guest feed gives the viewer its media sequence. The viewer’s own drag follows the
  finger at either end or on a rightward swipe, while vertical drags between items browse the
  sequence. The comparison used the phone and desktop web recordings and SwiftUI source.
  System safe areas and the macOS sheet are allowed platform differences.
- The live relying-party ID, expected HTTPS origin, iOS and macOS entitlements, and the origin
  and Apple CDN association files agree. The previous investigation found an unfinished
  enrollment, which older server revisions reported as a generic 403 on discovery. There is
  no captured device assertion that identifies the cause of the reported repeat. The server
  parser now reads the credential’s CBOR key and a following signed extension map separately.
  The exact origin, RP hash, challenge, signature, user verification and counter checks still
  apply. The verifier regression passed, along with browser PRF unlock and unfinished-passkey
  recovery in `E2B web-core passed 95a6f010ad64 6m52s`.
  Staging serves that verifier. Live health, discovery options, public author posts
  and the public portrait returned successfully after deployment.
- The web viewer interaction checks reported `E2B playwright passed 95a6f010ad64 1m26s`.
  Apple tests were skipped. TestFlight 0.2.0 build 202612041029 from `95a6f010ad64` is in beta
  testing for iOS and macOS. Both signed archives have the expected `webcredentials` domain.
  Physical-device passkey login and native visual comparison are pending. The web reference
  records the corresponding browser states.

## Release prerequisites

- Standalone cleanup left 9.7 GB free. The shared release queue’s own cleanup cleared another 5.8 GB and let build 202612030146 start with 15.5 GB available.
- The App Store Connect key is readable in `~/.appstoreconnect/private_keys/`. The API confirmed access to the app identifier and its Associated Domains, Push Notifications and NFC Tag Reading capabilities. The build keychain contains an Apple Distribution identity. Xcode’s managed iOS and macOS profiles lacked Associated Domains and Push Notifications and Xcode reported a cloud-signing permission error. The fallback regenerated both profiles using the local Apple Distribution identity and uploaded both packages. The Mac used its existing installer identity.
- App Store Connect returned zero approved encryption declaration codes. For the last uploaded build it returned an exempt classification for iOS, which the iOS plist now records, and an unset classification for macOS. App Store Connect processed macOS build 202612030207 as valid and reports **Missing Compliance**. In **Apps → SocialHub → TestFlight → macOS Builds**, click **Manage** beside this build and confirm the applicable standard-encryption answers for this distribution. Apple’s portal will ask for documentation if required. [Apple’s TestFlight compliance instructions](https://developer.apple.com/help/app-store-connect/test-a-beta-version/provide-export-compliance-information-for-beta-builds/)

## Verification

- Live staging used two isolated Chromium browser contexts with desktop and phone viewports. Real email-code signup, QR redemption after rotation, encrypted place sharing, ranked previous places, two-way chat, and voice and video setup all passed. Both browsers decoded the remote video. A returning guest skipped the name sheet and was able to skip the place step. A separate live guest voice call ended at 30 minutes and a new call was refused.
- Live staging accepted a targeted invite after signup and kept the inviter’s original photo under “Your saved photo”. The signed-in own profile also saved and removed a public picture and private background.
- E2B reported `E2B web-core passed 23c6447d5a98 6m57s` for onboarding and `E2B web-core passed ed2ca3713e12 6m38s` for private photo replacement. The replacement reached an already-open connection profile. The scheduled onboarding suite runs daily at 06:30 UTC.
- The Apple kit compiled. The first queued archive found two native type errors, which were fixed in `5505e68`. Both corrected archives compiled and passed signature verification. App Store Connect processed both uploads and accepted “What to Test” for 0.2.0 build 202612030207. iOS reports **In Beta Testing**. macOS reports **Missing Compliance**. Apple tests were skipped.

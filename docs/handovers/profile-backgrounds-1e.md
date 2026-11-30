# Handover: profile backgrounds and tap-to-edit sheets (chat socialhub-1e, 30 Nov 2026)

Paused by Marco's wrap-up (usage). Spec: [profile-images.md "Backgrounds"](../specs/profile-images.md#backgrounds).

## Done (on main)

- **Server and shared core** (`d1d17fe`, `a5231c7`, `856222b`, migration `0030_profile_backgrounds`):
  public and private backgrounds go through the profile picture check (Jev, Sightengine, CSAM
  hashes) with no face rule. AI-generated ones are allowed with the label, the private one too
  (decision: a background is not there to recognise the person). The public one is stored in
  plaintext with its header and card crops. The private one is checked once, then encrypted on
  the device and shared through peer cards with connections only. Reposition needs no new check.
  Replacing or removing deletes the blobs at once; account deletion removes them as well, and the
  data export includes the crops. Refused attempts are no strike. A small CLI addition:
  `socialhub follow <account-id>`.
- **Web** (`c09ce9a` … `f81bec4`):
  - an optional "Add a background" signup step (step 3 of 4) and Edit profile pickers;
  - a crop editor for the header shape and the square card (drag, zoom, keys, pinch);
  - backgrounds in the header circle (measured per layout) and on People cards, for real and
    demo people;
  - the AI label in the header corner, with no layout shift;
  - Marco's tap-to-edit on your own profile: "Change profile pictures" and "Change background"
    open sheets with the private and public slots (Replace, Reposition, Remove, Add), closed by
    the button, swiping down or Esc.
  - Demo profiles now also show their cover in the header circle (they showed a plain circle
    before), so real and demo profiles look the same.
- **Apple** (`e6d5bc3`, `6af661d`): the same feature on iPhone, iPad and Mac. The TestFlight
  archives for iOS and macOS **succeed** (build 202611301604). The tests are written but not run
  (apple/README.md "Written but unrun").
- **Tests (E2B)**:
  - `E2B shell passed 856222b4e541`: privacy 6, profile_backgrounds 5, profile_images 4.
  - `E2B web-core passed f81bec498984`: real backend, owner + connection + stranger, the
    moderation outcomes, AI label, removal, no layout shift.
  - `E2B frontend passed c09ce9a892bb` and `E2B playwright passed c09ce9a892bb` (component specs).
  - The full Playwright shards showed only failures that the baseline (`2ef4373`) already had;
    the 2 suspect specs passed 3× (`E2B playwright passed 2c2198bd391b`).

## Open (exact next steps)

1. **Staging**: socialhub-ff was deploying main (0029 + 0030 + 0031, server, worker, web) at
   wrap-up; staging was still at migration 28 when this was written. After the deploy, check it
   live with
   `node frontend/scripts/proof-capture.mjs --name profile-backgrounds --hash people --steps frontend/scripts/proof-steps/profile-backgrounds.mjs --base https://socialhub.glowingkitty.com/`
   (works without an account). Signed-in flows can't be checked live: no readable mailbox for
   staging email codes. They are covered by E2B web-core.
2. **Apple parity defects** (apple/README.md "Pending web changes"):
   - no public view of your own profile on Apple yet;
   - the header uses fixed phone and wide circle sizes instead of measuring the circle as the web
     does;
   - the crop editor switches to one column at a slightly different width than the web.
3. **Not covered**: the signed-out public preview (GuestBrowse) shows no backgrounds, just as it
   shows no photos.

## Decisions for Marco

- **TestFlight upload**: the App ID `dev.socialhub.app` needs the Associated Domains and Push
  Notifications capabilities (and cloud signing permission) before any build can upload. This is
  not specific to this feature.
- Confirm or change: AI-generated **private** backgrounds are allowed with the label (unlike the
  private photo).
- Confirm or change: demo profiles now show their cover in the header circle.

# Profile verification (optional)

Status: owner request of 28 Nov 2026 (voice call). Web implemented 28 Nov 2026; Apple follows in the
same task (see "Apple"). Code: `frontend/src/lib/verification/`, `frontend/src/lib/components/
VerificationFlow.tsx`, `VerifyProfileCard.tsx`, `VerifiedBadge.tsx`; shared face match
`crates/socialhub-face`; core ops `crates/socialhub-client-core/src/verification.rs`; server
`crates/socialhub-server/src/verification.rs`, migration `0021_profile_verification.sql`.

## Goal

A person can show the people they have met that their **private profile photo** really shows
them and is recent. Verified profiles get a subtle badge next to the name. It is optional, it never
uses ID documents, and no biometric data leaves the device.

## Flow (web and Apple alike)

1. **Entry points.** On the own profile, a gentle card "Verify your profile" (Verify / Not now / ×).
   Hiding it is remembered on this device (web `localStorage`, Apple `UserDefaults`); the settings
   menu (top left) always has "Verify your profile" (or "Profile verified ✓" with the status, "Remove
   verification" and "Verify again"). Guests don't see either: profile photos need an account.
2. **Consent** (GDPR Art. 9(2)(a)): what happens, what is never stored, what the server keeps, when
   the badge ends; a required checkbox; Cancel. A note that it's optional for anyone who can't move
   their head.
3. **Preparing:** the face models load (web: from SocialHub's own origin; Apple: bundled), the private
   photo (large variant) is decrypted on the device and must show exactly one face.
4. **Camera check** (front camera, mirrored preview, oval guide, progress ring and bar, live hints):
   - Warm-up: "Move your head slowly around, like drawing a circle with your nose" until the camera
     has seen a clear range of yaw and nose positions (a still photo or a screen image can't do this)
     and a few straight frames give the person's neutral pose.
   - Four prompts, **every direction once in a random order** (secure random), each after a **random
     pause of 0.4–1.2 s**: look straight ahead → "Turn your head to your left / right", "Look up / down"
     with an arrow. The pose must be held 250 ms within 5 s. The opposite direction fails the check;
     moving before the prompt appears restarts the pause.
   - A straight-ahead frame is kept **in memory** before each prompt and at the end (5 frames).
   - Hints (don't end the check): too dark, too bright, too far, too close, no face, a second face.
     Failures (retry offered): no movement in 20 s, too slow, wrong direction, face lost for 1.5 s,
     a second face for 0.6 s.
5. **Face match** on the device: the five frames and the private photo are aligned to 112×112 and
   compared by the `socialhub-face` module (below). The app learns only `match`, `no_match` or
   `inconsistent` (the frames don't show one person).
6. **Result:** the device signs `{v, purpose:"profile-verification", account_id, image_sha256,
   verified_at, method, challenges}` with the account's signing key and sends it. "Your profile is
   verified", valid until the date shown.

Constants (both apps): `frontend/src/lib/verification/challenge.ts` `LIVENESS`, mirrored in
`apple/SocialHubKit/Sources/SocialHubKit/Verification.swift`.

## Pose from landmarks

Both apps reduce each frame to five landmarks (eyes, nose tip, mouth corners; web: MediaPipe Face
Landmarker mesh points 33/133, 362/263, 1, 61, 291; Apple: Vision face landmarks) and compute the
same pose: roll from the eye line; `yaw` = nose offset from the eye midpoint in eye distances (after
removing roll); `pitch` = change of the nose position between eye line and mouth line against the
person's neutral pose. Thresholds: turn at yaw 0.18 (≈ 20°), nod at pitch 0.22 (≈ 15°), straight
below 0.08 / 0.10. Unit tests project a synthetic 3D face at known angles.

## Models, licences, accuracy

| Part | Web | Apple | Licence (code / weights) | Size |
| --- | --- | --- | --- | --- |
| Face detection, landmarks, pose | MediaPipe Face Landmarker 1.2.3 (`face_landmarker.task`, float16) | Vision (`VNDetectFaceLandmarksRequest`) | Apache-2.0 / Apache-2.0 (Google model card) — Vision is part of the OS | 3.8 MB model + 9–11 MB WASM |
| Face embedding | SFace (`face_recognition_sface_2021dec.onnx`, OpenCV Zoo) | same file | Apache-2.0 / Apache-2.0 | 36.9 MB |
| Inference engine | tract-onnx 0.23.11 (pure Rust) in `socialhub-face` WASM | the same crate linked into `socialhub-apple-core` | MIT OR Apache-2.0 | — |

Accuracy (published, not re-measured here): SFace fp32 LFW **99.40 %** (OpenCV Zoo eval; int8
99.32 %; no IJB-C figure published for this checkpoint). The decision is stricter than OpenCV's
single-pair threshold (cosine 0.363): the **median of the five live frames must reach 0.40**, at most
one frame may fall below 0.363, and every pair of live frames must reach 0.50 (same person
throughout). Re-tuning for a target false-match rate needs a licensed benchmark set (below).

Why these: InsightFace weights (buffalo_l/s, antelopev2; best accuracy) are **non-commercial only**;
EdgeFace weights are CC-BY-NC-SA; AdaFace, most MobileFaceNet ports and GhostFaceNets have unclear
weight terms or MS1M/WebFace training data. SFace is the only modern recogniser with explicitly
Apache-2.0 weights. **Open point:** OpenCV Zoo doesn't document the training data of this checkpoint
(issues #313/#318/#322/#323; the SFace paper used CASIA-WebFace, VGGFace2, MS1M). Apache-2.0 covers
the weights; the dataset provenance is a residual legal risk for Marco to accept or decline.

Apple has no public face-recognition API (Vision only detects faces and landmarks), and ONNX Runtime
for Apple is not reachable from the build server today, so both apps run the same ONNX file through
tract: identical numbers on web and Apple, no extra binary dependency.

Spoof resistance: random prompts with random timing and a warm-up stop printed photos, photos or
videos on a screen and replays of recorded video. They do **not** stop a live deepfake that follows
the prompts, a virtual camera or browser injection, a good 3D mask, or a cooperating look-alike, and
a modified app can sign a result without a check (the device is the person's own). The badge is
therefore worded as "private photo confirmed on <date>", never as an identity check, and grants no
privileges. Certified alternatives (iBeta PAD level 1/2: AWS Rekognition Face Liveness, iProov,
FaceTec, Yoti) all process faces on their servers except a self-hosted FaceTec; see the report in the
done notice of 28 Nov 2026 if a stronger level is wanted later.

## Privacy design (GDPR Art. 9)

- **On the device only:** camera frames are read and dropped; five aligned 112×112 faces and the
  aligned photo stay in memory for the match, are wiped by the face module and here, and the face
  worker is terminated after each check (web). Embeddings and scores never leave the `socialhub-face`
  module; the app only learns the outcome.
- **The server receives** only the signed result. `PUT /me/verification` refuses any other field
  (exact shape, `deny_unknown` style), so nothing biometric can be sent along.
- **Expiry:** the server deletes the result when the private photo changes or is removed (`PUT/DELETE
  /me/profile-image/private`); it is not shown after 12 months (`expires_at`); the owner can remove
  it (`DELETE /me/verification`). Deleted with the account, included in the GDPR export.
- **Who sees the badge:** the owner and **active connections** only (`GET /people/{id}/profile-image/meta`
  → `verified`), i.e. exactly the people who can see the private photo. The core shows it only when
  the verified hash equals the SHA-256 of the private photo this device decrypted, so the badge never
  sits on another picture. **Public profiles never show it** (decision: the public photo may be
  anything, a landscape or an AI picture, and was not verified; showing "verified" to strangers would
  also tell them something about the private photo).
- **Consent** is asked before every check. The privacy policy draft has a plain-language section
  "Profile verification" (docs/legal/privacy-policy.md).
- DPIA notes (Art. 35): purpose limited to the badge; no profiling; data minimised to a hash and a
  date; risk "forged badge" accepted and disclosed; risk "biometric leak" avoided by design (nothing
  stored or sent). [For legal review.]

## Server

| Endpoint | Who | Result |
| --- | --- | --- |
| `PUT /me/verification` (signed packet) | account with a private photo | `{state:"verified", verified_at, expires_at, image_sha256, method}`; 409 `verification_no_private_image`, `verification_picture_changed`, `verification_stale` (more than 10 min old or 2 min ahead); 403 `invalid_signature`, `account_required` |
| `GET /me/verification` | owner | `{state:"verified"…}`, `{state:"expired", expires_at}` or `{state:"none"}` |
| `DELETE /me/verification` | owner | `{state:"none"}` |
| `GET /people/{id}/profile-image/meta` | any signed-in device | adds `verified: {verified_at, expires_at, image_sha256, method}` for the owner and active connections only |

Table `profile_verifications` (one row per account): image hash, check id, method, verified_at,
expires_at, packet.

## Tests

- Web unit (`frontend/tests/unit/verification.spec.ts`): prompt order (all 24 orders occur, uniform),
  pause range and variety, no repeats, secure random; pose on a projected synthetic face (size,
  place, roll; thresholds ≈ 20°/15°); the liveness machine (pass, still photo, fixed-order video,
  wrong direction, timeout, early movement, hints, lost and second face, progress); alignment.
- Face match (`crates/socialhub-face`): thresholds with synthetic embeddings (match, stranger,
  edges, one bad frame forgiven, two not, face swapped mid-check), pinned model only, real-model
  embeddings stable and normalized (generated non-face pictures).
- Server (`crates/socialhub-server/tests/profile_verification.rs`): only the exact signed result is
  stored, extra fields and foreign signatures refused, owner and connection see it, strangers don't,
  stale results refused, a new or removed private photo ends it, expiry after 12 months, guests can't.
- Web flows (`frontend/tests/flows/verification.spec.ts`, demo): card, hide (survives reload),
  settings entry, consent, prompts with a synthetic person, badge, never on the public view, removal,
  wrong direction, hints, second face, blocked camera. Real backend
  (`frontend/tests/real/verification.spec.ts`): exactly one write with only the signed result, the
  connection sees the badge, a new private photo removes it for both.
- Benchmark data: no real faces are committed. To re-tune thresholds, run the matcher over a
  licensed public set kept outside the repository (for example LFW pairs, "for research", or a
  commercially licensed set) — see "Open points".

## Open points for Marco

- Accept SFace's undocumented training data, or ask for a different model / commercial SDK.
- Threshold tuning on a licensed benchmark (FAR target, for example 1e-4).
- Web model download: 36.9 MB once per browser (cached), plus 3.8 MB. A float16 copy would halve it
  (needs a conversion step).

## Manual test with a real camera (Marco)

Use your own face only. Nothing is recorded; you can watch the network panel to confirm.

### Web (real build on staging, Chrome or Safari, phone and laptop)

1. Sign in with your account. If you have no private photo yet: Edit profile → add a **recent, clear
   photo of your face** as the private photo (it is checked once by the server, then encrypted).
2. Open your profile (avatar). The card **"Verify your profile"** appears under the header.
3. Press **Not now** → the card disappears and a toast says it stays in the settings menu. Reload:
   still hidden. Go to People → settings menu (top left) → **Verify your profile**.
4. Consent screen: read it; **Start camera** stays disabled until you tick the box. Tick, start.
   Allow the camera when the browser asks. (DevTools → Network: keep it open.)
5. "Getting ready…" (first time: about 40 MB of models download once from our own origin; later
   cached). Then the camera with the oval:
   - Move your head slowly in a circle until the bar passes the first fifth.
   - Look straight ahead; after a short random pause an arrow and a prompt appear. Follow it
     (about 20° turn or 15° nod), come back to the middle; repeat for all four directions. The
     order is different every time (try twice and compare).
6. "Comparing with your private photo…" then **"Your profile is verified"** with the date 12
   months ahead. **Done**. The badge sits next to your name.
7. Network check: during steps 5–6 the only write is one `PUT …/me/verification` whose body has
   `message` {v, purpose, account_id, image_sha256, verified_at, method, challenges} and `signature`.
   No image or large upload.
8. Second account (or a friend) connected to you: open your profile → badge next to your name
   (hover: "private photo confirmed on …"). A stranger, and your public profile view
   (`?view=public`), show **no** badge.
9. Negative checks, each should fail with a clear message and **Try again**:
   - Hold your phone with a **printed or on-screen photo** of yourself in front of the camera →
     "We couldn't see enough movement…".
   - Turn the **opposite** way at a prompt → "That was the other direction…".
   - Wait more than 5 s at a prompt → "That took too long…".
   - Let a second person into the picture → "Another face was in view…".
   - Very dark room → hint "It's too dark…"; step out of view for 2 s → "We lost sight of your face…".
   - Someone else verifies on your account (or use an old/different person's photo as private
     photo) → **"No match"**.
   - Block the camera in the site settings → "Camera access is blocked…".
10. Change your private photo (Edit profile) → the badge disappears for you and your connection;
    the card comes back. Settings → **Profile verified** → **Remove verification** also removes it.
11. Screen reader (VoiceOver): the prompt text is announced as it changes; buttons have labels.

### Apple app (TestFlight build, iPhone and Mac)

Same steps as the web: own profile → card → **Not now** (relaunch: stays hidden) → settings menu →
**Verify your profile** → consent checkbox → **Start camera** (iOS asks for camera access the first
time) → warm-up circle → four prompts → "Your profile is verified" → badge next to your name. Then
the negative checks 9 and the photo change 10. On the Mac use the built-in camera. Differences to
expect: the system camera prompt and "this device" wording; the arrow points the same way as on
the web (the preview is mirrored on both).

### Decide

- Keep the decision thresholds (median ≥ 0.40, one frame below 0.363 allowed) or make them stricter
  or looser after your tests (they're constants in `crates/socialhub-face/src/lib.rs`).
- Accept SFace's undocumented training data, or ask for a commercial SDK (see the done report).

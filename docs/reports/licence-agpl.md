# Licence decision: AGPL-3.0

Updated: 2026-12-23. Status: applied. `LICENSE` (unmodified official AGPL-3.0 text) is on `main`, every manifest carries `AGPL-3.0-only`, and the README states what the licence does not cover. The App Store route and the contribution policy are still open (below).

## Decision

On 23 Nov 2026 Marco decided to open-source SocialHub under the **GNU Affero General Public License v3 (AGPL-3.0)**.

- **Apache-2.0 was rejected.** A public-release review earlier that day (chat `19bddf34`) recommended Apache-2.0 and sent the question to Discord. This decision replaces that recommendation. The recommendation was never written to a tracked repo file. It appeared only in that chat's answer and in the local Discord push log, which is not committed. This report is the record that replaces it.
- **Decided 23 Dec 2026: `AGPL-3.0-only`** (the plain v3 text with no "or later" grant). The older note follows for the record: **"-only" or "-or-later" was open.** The docs show no existing preference. Until Marco decides, this repo writes `AGPL-3.0`. That SPDX identifier is deprecated, and Cargo's `license` field and SPDX headers need either `AGPL-3.0-only` or `AGPL-3.0-or-later`.

## What AGPL-3.0 means for SocialHub

**Network use (section 13).** If a modified version runs on a server, everyone who uses it over the network must be offered its Corresponding Source. For SocialHub this means:

- The hosted `socialhub-server` must offer the source of the exact version it is running. Usually this is a link to the public repository at the deployed commit, from the web app and from an API endpoint such as `/source` or a field in a version response.
- This applies to every operator-modified deployment, including our own. Configuration and secrets are not part of the source, but code changes are.
- The static web app is also conveyed to browsers as JavaScript and WASM. It needs the same source link and a third-party notices page, covering the bundled npm packages and the Rust crates compiled into WASM.

**Copyleft scope.** Anyone who distributes the CLI, TUI, server, web bundle or Apple app, whether modified or not, must license the combined work under AGPL-3.0 and provide the source. Permissive dependencies (MIT, BSD, ISC, Apache-2.0 and similar) can be combined with it. Their notices must be kept. Apache-2.0 code combines with GPLv3-family licences, though not with GPLv2. See the [dependency audit](#dependency-audit) below.

**App Store distribution (open point for Marco).** The AGPL and Apple's App Store have a known conflict. The App Store terms (usage rules, device limits, the standard EULA) add restrictions on the recipient, and sections 10 and 12 of the AGPL forbid that. The FSF's position on this led to VLC being removed from the App Store in 2011. The usual ways around it are:

1. **The owner publishes the app.** The sole copyright holder is not bound by their own licence. Marco can publish the App Store build under separate terms while the public source stays AGPL. This only works while Marco owns, or holds sufficient rights to, every line in the app. Third-party copyleft code cannot be inside it. Today every Apple-side dependency is permissive.
2. **An additional permission under section 7.** Add an explicit exception to the licence that allows distribution through app stores whose terms would otherwise conflict. Several projects do this. It needs the same rights over contributions as option 1.
3. **Dual licensing.** Offer the same code under AGPL-3.0 publicly and under a separate licence for the store build or for commercial users. This also depends on holding the rights to contributions.

All three depend on the contribution policy below. Marco needs to choose one before the first public App Store release that includes community contributions.

**Contributions (open point for Marco).** Before accepting outside pull requests, choose one of these:

- **A CLA** (Contributor Licence Agreement, or copyright assignment). Contributors grant Marco the right to relicense their code. This keeps owner publishing, the app-store exception and dual licensing possible. The cost is friction for contributors and a signing workflow.
- **A DCO** (Developer Certificate of Origin, a `Signed-off-by:` line). It is lightweight. Contributions stay AGPL from each author, so later relicensing or owner publishing of code that includes their work needs their consent. An app-store exception added under section 7 *before* contributions arrive still covers code contributed under it.

## Dependency audit

Machine output: [licence-audit.json](licence-audit.json), compact, from the same commands and lockfiles. The audit uses each package's declared licence metadata. It does not scan every source file for embedded third-party code, except for the items checked by hand below.

### Rust (Cargo.lock, all workspace members, all targets and platforms)

Command: `scripts/cargo.sh metadata --format-version 1 --locked` gave 505 third-party packages and 7 workspace crates. The workspace crates have no `license` field yet. Target-specific crates, for example the Windows ones, are included even though they are not built for Linux, Apple or WASM.

| Licence expression (as declared) | Packages | Note |
| --- | ---: | --- |
| MIT OR Apache-2.0, including the spellings `Apache-2.0 OR MIT`, `MIT/Apache-2.0`, `Apache-2.0/MIT` and `Apache-2.0 / MIT` | 334 (241 + 66 + 23 + 3 + 1) | OK |
| MIT | 78 | OK |
| Apache-2.0 | 29 | OK for (A)GPLv3. Keep NOTICE files. Includes `libcrux-*`, `hax-lib*`, `openssl`, `rpassword` |
| Unicode-3.0 | 18 | OK, permissive. ICU4X: `icu_*`, `zerovec`, `yoke`, `tinystr`, ... |
| BSD-3-Clause | 9 | OK. `*-dalek`, `subtle`, `redis`, `bindgen`, `sha1_smol` |
| Apache-2.0 WITH LLVM-exception OR Apache-2.0 OR MIT | 5 | OK. `rustix`, `linux-raw-sys`, `wasi`, `wasip2`, `wit-bindgen` |
| MPL-2.0 | 4 | Attention. `hpke-rs`, `hpke-rs-crypto`, `hpke-rs-libcrux`, `hpke-rs-rust-crypto` |
| Unlicense OR MIT | 3 | OK |
| ISC | 3 | OK. `rustls-webpki`, `untrusted`, `libloading` |
| MIT OR Apache-2.0 OR BSD-1-Clause | 2 | OK |
| Zlib | 2 | OK |
| Apache-2.0 OR ISC OR MIT | 2 | OK. `rustls`, `hyper-rustls` |
| MIT OR Apache-2.0 OR LGPL-2.1-or-later | 2 | OK. Use under MIT or Apache (`r-efi`, UEFI-only) |
| (MIT OR Apache-2.0) AND Unicode-3.0 | 2 | OK |
| Apache-2.0 OR BSL-1.0 OR MIT | 2 | OK |
| CDLA-Permissive-2.0 | 2 | Attention, minor. `webpki-roots` (root-certificate data) |
| BSD-2-Clause OR Apache-2.0 OR MIT | 2 | OK |
| MIT OR Apache-2.0 OR Zlib, MIT AND BSD-3-Clause, 0BSD, Apache-2.0 OR BSL-1.0, Zlib OR Apache-2.0 OR MIT | 1 each (5) | OK |
| Apache-2.0 AND ISC | 1 | OK. `ring` 0.17.14. Checked its `LICENSE*` files: no OpenSSL/SSLeay terms |

No package is GPL-2.0-only, proprietary, SSPL or Commons Clause, none has a missing licence, and none needs a `license-file`.

### Web (frontend/pnpm-lock.yaml)

Commands: `pnpm --dir frontend licenses list --json --prod` and `--dev` (pnpm 10.8.1).

| Licence | Runtime (`--prod`, 44) | Dev/test only (`--dev`, 26) |
| --- | ---: | ---: |
| MIT | 30 | 18 |
| ISC | 9 | 1 |
| OFL-1.1 | 2 (`@fontsource/inter`, `@fontsource/lexend-deca`) | – |
| BSD-2-Clause | 1 (`leaflet`) | – |
| CC0-1.0 | 1 (`simple-icons`) | – |
| MIT OR CC0-1.0 | 1 (`type-fest`, types only) | – |
| Apache-2.0 | – | 5 (`typescript`, `playwright`, `@playwright/test`, `playwright-core`, `detect-libc`) |
| MPL-2.0 | – | 1 (`lightningcss`) |
| BSD-3-Clause | – | 1 (`source-map-js`) |

What ships in the web bundle: `react`, `react-dom`, `scheduler`, `leaflet`, `supercluster`/`kdbush`, `qrcode` (with `dijkstrajs`), `barcode-detector`/`zxing-wasm`, the two `simple-icons` glyphs (`siTelegram`, `siWhatsapp`), the fonts, and the Rust crates compiled into `socialhub-web-core` WASM. `qrcode`'s CLI dependencies (`yargs`, `cliui`, `pngjs`, ...) appear under `--prod` but are not in the browser bundle. The dev list covers only build and test tooling, which is never conveyed.

The attachment preview adds PDF.js (`pdfjs-dist`, Apache-2.0) and `fflate` (MIT). The
distribution must keep PDF.js's upstream notices for its bundled PDF rendering resources,
including the decoder WASM and built-in PDF font resources.

### Apple

`apple/SocialHubKit/Package.swift` has no dependencies. `apple/project.yml` declares the local `SocialHubKit` package and, since 29 Nov 2026, one remote package: `lottie-spm` 4.5.2 (lottie-ios, Apache-2.0, pinned with `exactVersion`; see below). There is no committed `Package.resolved`. The Rust core reaches Apple through the workspace crates, which the Rust table covers.

### Fonts, photos and other bundled assets

See [media-inventory.md](media-inventory.md). This report does not repeat it.

### Flagged dependencies

None is incompatible with AGPL-3.0. These need attention:

| Dependency | Where | Why |
| --- | --- | --- |
| `openssl` 0.10.81 / `openssl-sys` 0.9.117 | `socialhub-server` (passkey attestation, `passkeys.rs`) | Links the system OpenSSL. OpenSSL 3.x is Apache-2.0 and compatible. OpenSSL 1.x (OpenSSL/SSLeay licence) is incompatible with the GPL family without an exception. Build and run against OpenSSL ≥ 3; the dev host has 3.0.13. Alternatively, replace it with pure-Rust X.509/EC code. |
| `hpke-rs` family 0.7.0 (4 crates) | via `openmls_rust_crypto` | MPL-2.0: file-level copyleft. Changes to those files must stay MPL-2.0 and their source must be provided. There is no "Incompatible With Secondary Licenses" notice (checked), so combining with AGPL is fine. |
| `zxing-wasm` 3.1.6 | web runtime (QR scanning) | Declared MIT, but its WASM binary contains zxing-cpp (Apache-2.0) and zint (BSD-3-Clause), per its README. pnpm does not show this. The web third-party notices must list both. |
| `simple-icons` 16.36.0 | web runtime (`PlatformIcon.tsx`) | The glyphs are CC0, but the Telegram and WhatsApp logos are trademarks. Follow the brand guidelines. This is not a licence conflict. |
| `leaflet` 1.9.4 | web runtime | BSD-2-Clause: keep the notice in the shipped bundle or notices page. OpenStreetMap tile and data attribution is separate (ODbL) and stays visible on the map. |
| `webpki-roots` 0.26.11 / 1.0.10 | server/CLI TLS | CDLA-Permissive-2.0 (data licence). Permissive; include it in the notices. |
| Unicode-3.0, BSD, ISC, Apache-2.0 crates | all Rust binaries and WASM | Permissive, but notices must ship with the binaries, the WASM and the app. Generate a notices file when we publish (no tool added to the repo now). |
| `lightningcss` (MPL-2.0), `typescript`/`playwright` (Apache-2.0) | dev only | Not conveyed. No obligation for the shipped app. |
| 7 workspace crates | `crates/*/Cargo.toml` | No `license` field. Set it once -only or -or-later is decided. |

## Open-source preparation items

- Decide between `AGPL-3.0-only` and `AGPL-3.0-or-later`.
- Add `LICENSE` with the full AGPL-3.0 text, and decide on SPDX headers: per file, or only `license` fields in `Cargo.toml`/`package.json` plus `LICENSE`.
- Choose CLA or DCO, plus `CONTRIBUTING.md`.
- Choose the App Store route: owner publishing, a section 7 exception, or dual licensing.
- Add a section 13 source link: a server endpoint and a link in the web/Apple app, pointing to the running commit.
- Add a third-party notices page or file for the web bundle, the Apple app and the binaries, including the embedded zxing-cpp and zint.
- Make sure server builds link OpenSSL ≥ 3, or remove the `openssl` dependency.
- Media and font rights: see [media-inventory.md](media-inventory.md).

## Added 27 Nov 2026

- `mediabunny` 1.65.2 (frontend, in-browser video transcoding with WebCodecs): **MPL-2.0**, file-level
  copyleft without the "Incompatible With Secondary Licenses" notice, so it may be combined with
  AGPL-3.0 (MPL-2.0 §3.3). Changes to its own files would stay MPL-2.0. Loaded on demand.
- `image` 0.25 (server, decoding and re-encoding images for moderation): MIT OR Apache-2.0.

## Changed 5 Dec 2026 (profile verification, web download under 10 MB)

- Removed: `@mediapipe/tasks-vision` and its `face_landmarker.task` model (no longer used).
- YuNet `face_detection_yunet_2023mar.onnx` (OpenCV Zoo, 0.23 MB): **MIT**; fetched at build time
  (SHA-256 pinned), not committed.
- SFace is now served as a packed copy made by our own `face-pack` (`socialhub-face`, AGPL with
  the rest of the code) from the pinned Apache-2.0 original: a derivative of Apache-2.0 weights,
  allowed; keep the Apache-2.0 notice and state the change (docs/specs/profile-verification.md).
- `prost` 0.14 (crate `socialhub-face`, reading the ONNX file when packing): **Apache-2.0**.

## Added 28 Nov 2026 (profile verification)

- `@mediapipe/tasks-vision` 1.2.3 (frontend, face landmarks for the liveness check): **Apache-2.0**.
  The model `face_landmarker.task` (float16, 3.8 MB) is Apache-2.0 per Google's model card; it is
  fetched at build time (SHA-256 pinned, `frontend/scripts/fetch-face-models.mjs`), not committed.
- `tract-onnx` 0.23.11 and its `tract-*` crates (crate `socialhub-face`, web WASM and Apple core):
  **MIT OR Apache-2.0**.
- SFace `face_recognition_sface_2021dec.onnx` (OpenCV Zoo, 36.9 MB): weights **Apache-2.0**; fetched
  at build time, not committed. Residual risk: the training dataset of this checkpoint is not
  documented (OpenCV Zoo issues #313, #318, #322, #323); face datasets such as MS1M, VGGFace2 and
  WebFace carry non-commercial or withdrawn terms. Rejected for licence reasons: InsightFace weights
  (non-commercial only), EdgeFace weights (CC-BY-NC-SA-4.0). See docs/specs/profile-verification.md.

## Added 11 Dec 2026 (rough browser transcripts)
- `whistle-rust` (crate `socialhub-whistle`, web WASM, and natively in the server for the public audio check; git dependency pinned to commit
  `8ade7ab`): **Apache-2.0**, a Rust translation of Cactus Compute's Apache-2.0 Whistle model code.
- Silero VAD model `silero_vad_16k_op15.onnx` (snakers4/silero-vad, commit `446da2a`, SHA-256
  pinned): **MIT**, compatible. Used for pause shortening in voice messages (crate `socialhub-vad`,
  tract-onnx, MIT/Apache-2.0). Fetched at build time into the web bundle
  (`frontend/scripts/fetch-vad-model.mjs`) and compiled into the Apple core
  (`apple/scripts/build-core.sh`); never committed. Shipping it requires the MIT notice
  "Copyright (c) 2020-present Silero Team" in the acknowledgements.
- Whistle weights `whistle.cact` (Hugging Face `Cactus-Compute/whistle`, revision `7411187`,
  16.9 MB): **Apache-2.0**, Copyright Cactus Compute, Inc.; fetched at build time and served from
  our origin (`frontend/scripts/fetch-whistle-model.mjs`, SHA-256 pinned), not committed. Shipping
  it requires the Apache-2.0 text and the notice "Whistle: Speech Recognition for Tiny Devices
  (2026), Cactus Compute, Inc." in the web app's acknowledgements (open point below).
- Open point: the web acknowledgements page must list Whistle (code and weights) before the web
  build with the transcriber goes public.

## Added 29 Nov 2026 (stickers)

- `lottie-ios` 4.5.2 through `lottie-spm` (Apple app, animated TGS stickers; a prebuilt
  `Lottie.xcframework` from the lottie-ios release with a checksum in its `Package.swift`):
  **Apache-2.0** (LICENSE checked at the 4.5.2 tag). Keep its notice in the third-party notices.
- `lottie-web` 5.13.0 (frontend, animated TGS stickers, loaded on demand): **MIT**.

## Added 5 Dec 2026 (on-device transcription)

- **Voz by Desert Ant Labs** through the Swift package `desert-ant-core` 6.0.1 (products `Voz` and
  `DesertAnt`; Apple app, iOS and macOS, not the Watch): **proprietary, source-available**
  (Desert Ant Labs Source-Available License 1.2, `LicenseRef-DAL-Source-Available-1.2`, with its
  Terms of Service). **Not AGPL-compatible**, so it is an explicit exception to the rule above,
  decided by Marco (5 Dec 2026). Details: [voz-evaluation-2026-12.md](voz-evaluation-2026-12.md).
  - How it is linked: a SwiftPM dependency declared in `apple/project.yml` (pinned exactly),
    compiled from the vendor's source into the app at build time. The repo contains no Desert Ant
    code and no model weights; the model (Hugging Face `desert-ant-labs/voz` `v0.5.0`, 337 MB)
    is downloaded onto the device after install (Background Assets extension, or the SDK).
  - The licence allows publishing our source without an API key (its §3); the production key is
    a build setting (`DESERT_ANT_API_KEY`), never committed.
  - **Open point for going public:** a combined AGPL-3.0 app that links a proprietary library is
    not covered by plain AGPL-3.0. Add an **AGPL §7 additional permission** for linking the Desert
    Ant SDK (needs the same contribution rights as the App Store exception above), or ship public
    builds without it: the engine sits behind the kit's `SpeechModel` protocol, and WhisperKit
    (MIT) stays compiled as the fallback, so a fork can drop the `DesertAntCore` package and the
    two Voz files (`SpeechEngines.swift` `VozSpeech`/`VozEngine`, `VozLiveTranscriber.swift`).
  - Obligations: attribution "Voz by Desert Ant Labs" linking desertant.com (licence §10; shown in
    the Apple app's menu → About → Acknowledgements), keep the SDK's licence check and usage
    reporting unaltered, no redistribution of the weights on their own.

Marco extended this exception on 11 Dec 2026 to Desert Ant Face and Moderator for on-device
private-profile photo checks on web, iOS, iPadOS and macOS. Publication of SocialHub with the
Desert Ant SDK requires an AGPL-3.0 §7 additional permission. Marco, the sole copyright holder,
will decide its wording before publication. This note records the decision and does not grant
the permission. The [private-photo SDK audit](private-photo-sdk.md) records the pinned versions,
licence traffic and enforced network restrictions.
- **NVIDIA Parakeet TDT 0.6B v3** (the network inside Voz's weights): **CC BY 4.0**; credited in the
  same Acknowledgements (Voz's `THIRD_PARTY_NOTICES.md` must be kept with the notices).
- `WhisperKit` 0.9.4 (Argmax; fallback engine, already in `apple/project.yml` since 30 Nov 2026):
  **MIT**; its `swift-transformers` dependency is Apache-2.0. The Whisper model
  (`argmaxinc/whisperkit-coreml`, `openai_whisper-small_216MB`) is MIT.
- `LiveKitWebRTC` 150.7871.06 (calls, already in `apple/project.yml`): **BSD-3-Clause**.

- `llama.cpp` b13171 (native summary inference): MIT. The notice is in the app resources. The
  separate text-only Gemma 4 E2B and Qwen3.5 weights use Apache-2.0 and are opt-in downloads
  from their pinned upstream releases. See the [summary model report](local-summary-models.md).


## Read-aloud model

Marco approved the Supertonic 3 weights on 11 December 2026. The app downloads the
OpenRAIL-M weights only after consent and keeps them outside the app bundle. They
are removable under Settings → Storage. The bundled Swift DSP helper is MIT,
and the pinned Apple ONNX Runtime package and its Objective-C bindings are MIT.
The download catalog pins the upstream revision and SHA-256 for each asset. The
speech runtime accepts only an installed directory and synthesizes message text
locally into an in-memory WAV on Apple. The browser uses the same pinned revision
with the MIT `onnxruntime-web` package (1.31.1), stores downloaded assets in
origin-private browser storage, and synthesizes local PCM in a dedicated worker.
The weights and styles are fetched from the publisher at runtime and retain their
OpenRAIL-M license.

## Added 23 Dec 2026 (licence applied)

- Added `LICENSE` (byte-identical to gnu.org's agpl-3.0.txt), `license = "AGPL-3.0-only"` in all 14
  workspace crates and `frontend/package.json`, the SPDX line in the README, and
  [THIRD_PARTY_NOTICES.md](../../THIRD_PARTY_NOTICES.md). No per-file headers.
- Authors in git history: all commits are by `glowingkitty` or by the "Kitty" identity from the
  build Mac (34 commits, same owner); no co-authors, no outside pull requests.
- Real open problems for the public repository (not licence conflicts for the code itself):
  1. **Voz / Desert Ant Labs** is proprietary and linked into the Apple app (see 5 Dec). Source on
     GitHub stays AGPL, but a combined binary needs a section 7 permission or a build without Voz.
  2. **Unverified icon-set glyphs** (media inventory 3b/3d): Font Awesome needs attribution
     (added to the notices), Gridicons is GPL-2.0-or-later, and 8 glyphs have unknown origin.
  3. **Platform logos** (Signal, Instagram, Telegram, WhatsApp, map providers) are trademarks.
  4. **Model weights** fetched at run time have their own licences (OpenRAIL-M for Supertonic, CC BY 4.0
     for Parakeet; the SFace training data is undocumented).

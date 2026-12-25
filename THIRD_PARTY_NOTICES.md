# Third-party notices

SocialHub's own source code is AGPL-3.0-only (see [LICENSE](LICENSE)). The components below are
not covered by that licence and keep their own terms. The full dependency audit, with per-licence
counts and the open points, is in [docs/reports/licence-agpl.md](docs/reports/licence-agpl.md) and
[docs/reports/licence-audit.json](docs/reports/licence-audit.json). Exact versions are pinned in
`Cargo.lock`, `frontend/pnpm-lock.yaml` and `apple/project.yml`. Each package's own licence text
and copyright notice are in its published source. Binary and bundle distributions must carry them.

## Rust crates (server, CLI, TUI, shared core, WASM)

About 500 crates, all permissive or weak-copyleft: MIT, Apache-2.0, BSD-2/3-Clause, ISC, Zlib,
Unicode-3.0, CDLA-Permissive-2.0, and MPL-2.0 for `hpke-rs*` (file-level copyleft, no
secondary-licence exclusion, so it combines with AGPL). `openssl` links the system OpenSSL, which
must be version 3 or later (Apache-2.0).

## Web bundle

`react`, `react-dom`, `leaflet` (BSD-2-Clause; OpenStreetMap data credit stays on the map),
`supercluster`, `qrcode`, `barcode-detector` / `zxing-wasm` (MIT; the WASM also contains zxing-cpp,
Apache-2.0, and zint, BSD-3-Clause), `lottie-web` (MIT), `mediabunny` (MPL-2.0),
`@mediapipe/tasks-vision` (Apache-2.0), `simple-icons` glyphs (CC0; the Telegram and WhatsApp logos
remain their owners' trademarks). Fonts: Inter and Lexend Deca (SIL OFL 1.1).

## Apple app

| Component | Licence |
| --- | --- |
| ONNX Runtime 1.20.0 (vendored in `apple/Vendor/onnxruntime-spm`) | MIT (see its `LICENSE`) |
| lottie-ios 4.5.2 | Apache-2.0 |
| WhisperKit 0.9.4 and swift-transformers | MIT, Apache-2.0 |
| LiveKitWebRTC 150.7871.06 | BSD-3-Clause |
| llama.cpp (summary runtime) | MIT (`apple/SocialHub/Resources/Licenses/llama.cpp.txt`) |
| Supertonic 3 Swift source | MIT (`apple/SocialHub/Resources/Speech/Supertonic3-NOTICE.txt`) |
| Lexend Deca fonts (`apple/SocialHub/Resources/Fonts`) | SIL OFL 1.1 |
| **Voz by Desert Ant Labs** (`desert-ant-core`) | **Proprietary, source-available** (Desert Ant Labs Source-Available License 1.2). Not AGPL. Credited in the app's acknowledgements. |

## Models (downloaded at run time, not stored in this repository)

Supertonic 3 weights: OpenRAIL-M (use restrictions apply). Parakeet TDT 0.6B v3 inside Voz:
CC BY 4.0. Whisper (WhisperKit Core ML build): MIT. MediaPipe face landmarker, SFace and Silero VAD:
Apache-2.0 or MIT as noted in the audit report. Each model keeps its own licence.

## Icons

Some UI glyphs are drawn from public icon sets: Bootstrap Icons, Boxicons, Fluent UI System Icons,
Famicons, WeUI (MIT), Elusive Icons (SIL OFL 1.1), Font Awesome Free (icons: CC BY 4.0,
"Font Awesome Free by @fontawesome, https://fontawesome.com") and Gridicons (GPL-2.0-or-later).
Their exact versions are not verified; see `docs/reports/media-inventory.md` section 3b.

The refined design uses Lucide 1.96.0 (ISC, Copyright (c) 2026 Lucide Icons and Contributors; some
icons from Feather, MIT, Copyright (c) 2013-present Cole Bemis). Full text:
`docs/ui/refined/icons/lucide/LICENSE`.

## Trademarks

Names and logos of other services (for example Signal, Telegram, WhatsApp, Instagram, Apple Maps
and Google Maps) belong to their owners and appear only to identify those services.

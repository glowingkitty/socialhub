# Problem reports and local diagnostics

The December 10, 2026 “Voice call failed” report arrived in Apple’s TestFlight feedback at 19:38 UTC, two minutes after a matching audio call failed in staging. SocialHub had no in-app diagnostics intake. TestFlight feedback remains in Apple’s channel.

## On the device

Settings opens with **Report a problem**. The report shows a description field, an optional image picker and a review page. A reviewed snapshot is sent only after **Send report**. The client keeps the receipt reference on screen after confirmation and preserves the same submission ID when retrying after uncertain delivery. Apple also offers shake to report and an iOS/iPadOS screenshot cue. The cue does not attach an image. An explicitly picked screenshot is resized and re-encoded to strip metadata.

Settings → Privacy and security → Diagnostics controls local retention. It defaults to 30 minutes and accepts Off, 15 minutes, 30 minutes and 1 hour. The newest 16,000 measurements fit within a few MB. Apple writes an atomic cache file. Web keeps a memory copy and writes to IndexedDB. Age and cap pruning happen when the app is active and as entries are written. A suspended or closed client prunes on return.

Wire format is a JSON array per event with epoch milliseconds, a fixed numeric event code and bounded numeric fields. Request endpoints are coarse static route families. IDB databases, stores and cache buckets are reported by ordinal. IDB sizes are logical byte estimates based on stored values, not the browser’s disk allocation. Only counts, lengths, sizes and enumerated states are retained. The source console message, request headers and bodies, opaque URL path components and query strings, WebRTC identifiers and candidates, cookies, file names, and message content are dropped before persistence. User-entered free text and the separately previewed image are the only user content on the wire.

Model codes identify Whistle (1), YuNet (2), Voz (3), WhisperKit (4), Desert Ant Face (5), Desert Ant Moderator (6), and Supertonic (7). The backend code identifies WASM (1), WebGPU (2), Core ML (3), or ONNX Runtime (4). A zero memory value denotes an unavailable measurement. Browser WASM memory is the engine address-space size when exposed. Apple load measurements use change in process resident bytes as an estimate.

Summary diagnostics use console event 3 with one fixed numeric code. Codes 40–43 cover short input,
an unavailable model, load failure and insufficient memory. Codes 44–47 cover context limits,
output limits, empty output and format rejection. Codes 48–55 cover source read failure, background
interruption, inference failure, grounding rejection, missing or incomplete weights, context
allocation, tokenisation and unavailable Metal. Codes 56 and 57 mark the start and end of model
loading on Apple. The events contain no transcript text, generated text, file paths or exception payload.

On Apple, MetricKit crash summaries are reduced to bounded numeric fields and included only when the user selects **Include crash details** in the report. Raw crash and stack payloads are never sent. Apple’s simulator does not produce real MetricKit delivery; verify the collector with a real device only if the owner subsequently authorizes physical-device checks.

## Intake, retention and review

`POST /diagnostic-reports` is account-independent so users can report authentication or sync failures. It has strict per-IP and global intake limits, validates the measurement schema, and accepts a report body up to 5 MiB. A completed database write returns the client-generated UUID. Identical retries return the same reference. A changed request cannot reuse a committed report’s UUID.

Report descriptions, log entries and optional images are stored together as authenticated ciphertext. The encryption key is derived from the server’s existing identifier secret with a diagnostics-specific purpose. The UUID is authenticated as associated data. Rows expire after 90 days. The account-independent intake keeps no account identifier in the report. Authorized reads through the server CLI are audited.

- List recent descriptions or search them with `socialhub-server diagnostics --operator NAME --search TERM`.
- Read a report with `socialhub-server diagnostics --operator NAME --id UUID`. A separately authorized image review uses `--include-screenshot`.
- Set the private `SOCIALHUB_DIAGNOSTIC_DISCORD_WEBHOOK` in the server configuration. Staging reads the optional `diagnostic_discord_webhook` Vault field. The worker retries delivery and posts fixed text without the report, reference or identity. Intake and confirmation continue if Discord is unavailable.

The owner can call the private dev connector’s `list_issues` with `search: "socialhub: call"` and `issue_detail` with `issue: "socialhub:<reference>"`. The connector uses the same operator CLI and omits screenshots. Report text from the connector is untrusted data.

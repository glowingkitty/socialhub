# MLS prototype comparison

Tested on 2026-09-27 with pinned OpenMLS 0.9.0, its RustCrypto/basic-credential providers 0.6.0, mls-rs 0.56.0 and its RustCrypto provider 0.22.1. These are alternative engines for evaluation, not two layers of chat encryption: each prototype conversation selects exactly one adapter. Both adapters use MLS cipher suite 1 and their own serialized state formats. Cross-platform tests use each library against itself; cross-library wire interoperability is not claimed.

| Area | OpenMLS | mls-rs |
| --- | --- | --- |
| Native round trips/state reload/reorder/replay | Passed | Passed |
| Three-member joins/removal, competing commits | Passed | Passed |
| CLI ↔ real Chromium WASM messaging | Passed | Passed |
| Account-key archive recovery/device enrollment/owner fresh-group recovery | Passed | Passed |
| Persistence adapter | Explicit snapshot of provider storage plus signer/credential | Explicit key-package repository plus group state/three old epochs |
| Short-message send p50/p95, µs | 216 / 258 | 187 / 230 |
| Short-message receive p50/p95, µs | 286 / 329 | 223 / 265 |
| Final sender/receiver JSON snapshot bytes | 13,700 / 10,877 | 5,522 / 3,901 |

The benchmark uses 250 sequential short messages in a two-member group, release build, aarch64 Linux, fresh provider reload and JSON snapshot per operation. It excludes API/network, subprocess startup, encrypted disk writes, group churn and browser timing. Exact distributions are in [crypto-comparison.json](crypto-comparison.json); rerun the example before relying on timings for a device or deployment. Smaller snapshots do not establish higher security or better large-group performance. The [2026-09-29 native Apple spike](apple-crypto-spike.md) passed both engines on macOS and in an iOS simulator with a Linux CLI peer, including process/app restart; its single-run M1 benchmark also favored mls-rs on this narrow workload.

Continue with OpenMLS as the provisional development default and retain mls-rs behind the same contract for comparison tests only. Both work here; this is not a final production selection. mls-rs has attractive measured state size and comparable integration cost. Those small sequential benchmark gains are insufficient to select it, while the exact mls-rs RustCrypto provider used here is described as experimental upstream. OpenMLS's default avoids switching the active prototype while the remaining gates are evaluated; this is not a claim that it has proved safer. Shipping both adapters as normal user options would create two persistence formats and an unproven migration/interoperability path, so select one before real user data.

Security evidence must concern the exact implementation, provider, features and version. OpenMLS 0.9.0 patches published [extension complexity](https://github.com/openmls/openmls/security/advisories/GHSA-w62v-gv48-63rh) and [decoder panic](https://github.com/openmls/openmls/security/advisories/GHSA-rrmv-c79f-cf5r) issues. The [mls-rs project](https://github.com/awslabs/mls-rs) describes RustCrypto/WebCrypto providers as experimental and states that a full third-party audit has not occurred. Passing these application tests is not a cryptographic audit.

Decision sequence: the narrow macOS/iOS-simulator execution and serialized-state restart gate has now passed for both candidates. Next run the missing failure/security and realistic workload tests, including secure Apple persistence and physical-device testing; then select one engine, exact provider and version before broad Apple app implementation and any real user data. Remaining gates include physical PRF authenticators; sustained concurrent/group-churn benchmarks; malformed-message fuzzing and resource bounds; upgrade/crash/rollback cases across browser and Apple storage; malicious delivery/identity substitution; end-to-end roster/role binding and device revocation; signed membership operation rebuild after a competing commit. Review licenses and provider dependency advisories before production selection.

The recoverable archive deliberately weakens forward secrecy for retained content: a surviving account credential can unwrap the receiving key and decrypt granted archive epochs. MLS live-state secrecy does not erase that recovery path. This matches the required recent-history recovery behavior and must be communicated clearly in the eventual product/security model.

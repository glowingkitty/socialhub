# Native Apple MLS feasibility spike

Tested 2026-09-29 on an Apple M1 MacBook Pro with macOS 26.5.2, Xcode 26.6, Swift 6.3.3 and Rust 1.97.1. The iOS test ran in the iPhone 17 simulator on iOS 26.5. No physical iPhone was used.

This is a narrow test of the same pinned OpenMLS 0.9.0 and mls-rs 0.56.0 adapters already used by the Linux CLI and browser. Each test conversation uses **one** adapter. A test-only Rust static library exposes the shared crypto dispatcher through a C ABI to native Swift; it does not establish production Swift bindings, secure key storage or a complete Apple app.

| Check | OpenMLS | mls-rs |
| --- | --- | --- |
| Six native Rust contracts on macOS | Passed | Passed |
| Linux CLI message received by macOS Swift | Passed | Passed |
| macOS Swift state restored in a new process; reply decrypted by Linux CLI | Passed | Passed |
| Linux CLI message received by native iOS simulator app | Passed | Passed |
| iOS simulator app terminated/relaunched; state restored and reply decrypted by Linux CLI | Passed | Passed |

The generated fixture held Linux sender state, Apple receiver state and encrypted messages. Swift received each message, checked its plaintext, wrote its MLS state, exited, loaded that state in a new process/app launch, then sent a reply. The Linux CLI decrypted both Apple replies. This tests actual native code execution and serialized-state continuity across a restart. Fixture and state files are **temporary plaintext key material** in this test harness and must be deleted after use; production must use a reviewed encrypted persistence layer with Apple data protection/Keychain handling.

On the same Mac, a separate release-build microbenchmark of 250 sequential short messages in a two-member group gave the following **single-run** measurements. Each operation reloads and serializes its state; network, disk writes, Swift calls, group churn and concurrency are excluded.

| Measurement | OpenMLS | mls-rs |
| --- | ---: | ---: |
| Send p50 | 92 µs | 73 µs |
| Receive p50 | 102 µs | 71 µs |
| Sender JSON snapshot | 13,765 B | 5,501 B |
| Receiver JSON snapshot | 10,839 B | 3,870 B |

Raw p50/p95/p99 values are in [apple-crypto-comparison.json](apple-crypto-comparison.json). The small-workload performance and state-size results favor mls-rs here, but do not outweigh unreviewed provider/security and lifecycle questions. The Apple feasibility gate is **partially satisfied** for macOS and iOS simulator execution; the production library choice remains open.

Reproduction requires a Mac with Xcode and Rust. Copy `Cargo.toml`, `Cargo.lock`, `rust-toolchain.toml`, `crates/socialhub-crypto`, `crates/socialhub-apple-spike-bridge` and `scripts/apple-spike` to a private scratch directory on the Mac. Generate a private fixture on Linux with `scripts/cargo.sh run --locked -p socialhub-crypto --example apple_fixture -- generate target/debug/socialhub-crypto /tmp/apple-fixture.json` and transfer it over SSH. On the Mac, use `cargo +stable test --locked --test contracts`, build `socialhub-apple-spike-bridge` for both native macOS and `aarch64-apple-ios-sim`, compile `Shared.swift` with `macOS/main.swift` against the native static library, and run separate `receive` and `reply` invocations. Use `scripts/apple-spike/build-ios-simulator.sh` and `run-ios-simulator.sh` for the simulator, then verify each reply with the Rust `apple_fixture verify` command on Linux; see [the fixture README](../../scripts/apple-spike/README.md). The scripts keep simulator build artifacts under the ignored `.local` directory and uninstall the test app after the run; delete the private fixture and `.local/apple-spike` artifacts when finished. Run `cargo +stable run --locked --release -p socialhub-crypto --example compare` on the Mac to reproduce the microbenchmark. The remote test used `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` per command because Command Line Tools were the global default; no global setting was changed.

Remaining gates: physical iPhone and iPad behavior; actual browser ↔ native Apple exchange; production Swift FFI ownership/threading/secret-buffer review; encrypted Apple persistence and restart/upgrade/rollback tests; larger concurrent groups and offline membership changes; malicious delivery, malformed input and device revocation; exact provider/version security review. The simulator result is not a security audit or production-readiness claim.

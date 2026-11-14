# Apple crypto interoperability fixture tools

The maintained fixture generator and verifier are Rust tooling in
`crates/socialhub-crypto/examples/apple_fixture.rs`. Build them alongside the crypto
binary from the repository root:

```sh
scripts/cargo.sh build --locked -p socialhub-crypto --bin socialhub-crypto --example apple_fixture
```

Generate temporary Linux → Apple inputs for both MLS adapters:

```sh
target/debug/examples/apple_fixture generate target/debug/socialhub-crypto /tmp/apple-fixture.json
```

The destination is created exclusively with mode `0600`; an existing file is never
overwritten. The fixture contains live MLS secrets. Keep it in a private scratch
directory, transfer it over SSH, and delete both copies after the test.

Run the existing Swift `receive` and `reply` phases on the Mac, or the iOS simulator
scripts in this directory. The fixture JSON and expected plaintexts are unchanged.
Verify each returned Apple reply on Linux:

```sh
target/debug/examples/apple_fixture verify target/debug/socialhub-crypto /tmp/apple-fixture.json /tmp/apple-reply.json
```

Verification requires exactly the fixture's adapter set and decrypts each reply to
`hello from apple`. Successful output contains only adapter names and pass messages;
private MLS state and child-process diagnostics are not printed. This Linux test
exercises both adapters and the file-protection behavior:

```sh
scripts/cargo.sh test --locked -p socialhub-crypto --example apple_fixture
```

The old Python scripts were removed after backend/CLI migration parity checks.
These commands use the maintained Rust replacements.

To exercise the same tests through the actual crypto executable's JSON stdin/stdout
boundary, build it first and set its path explicitly:

```sh
SOCIALHUB_APPLE_CRYPTO_BINARY="$PWD/target/debug/socialhub-crypto" scripts/cargo.sh test --locked -p socialhub-crypto --example apple_fixture
```

This checks the Linux subprocess wire and Swift-compatible request sequence. It does
not replace native macOS, iOS simulator, or watchOS validation.

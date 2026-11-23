//! A real CLI device: each instance has its own encrypted journal and reaches the test server
//! through `SOCIALHUB_API_URL`. Secrets go through stdin and are checked never to be echoed.
use super::*;
use std::{
    io::Write,
    path::PathBuf,
    process::{Command, Output, Stdio},
};

pub const NEW_PASSWORD: &str = "a brand new recovered password 2026";

pub struct Cli {
    pub binary: PathBuf,
    pub journal: PathBuf,
    pub api: String,
}
impl Cli {
    pub fn new(system: &System, name: &str) -> Self {
        let binary = std::env::var_os("SOCIALHUB_TEST_CLI")
            .map(PathBuf::from)
            .unwrap_or_else(|| {
                let exe = std::env::current_exe().unwrap();
                exe.parent()
                    .unwrap()
                    .parent()
                    .unwrap()
                    .join(format!("socialhub{}", std::env::consts::EXE_SUFFIX))
            });
        assert!(
            binary.is_file(),
            "Build CLI first: scripts/cargo.sh build --locked -p socialhub-cli"
        );
        Self {
            binary,
            journal: system.local_path(&format!("{name}.json")),
            api: system.base.clone(),
        }
    }
    pub fn invoke(&self, arguments: &[&str], input: &[&str]) -> Output {
        let mut child = Command::new(&self.binary)
            .args(arguments)
            .env("SOCIALHUB_SESSION", &self.journal)
            // The API URL comes from the environment, not a hard-coded default.
            .env("SOCIALHUB_API_URL", &self.api)
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped())
            .spawn()
            .unwrap();
        let mut stdin = child.stdin.take().unwrap();
        for line in input {
            writeln!(stdin, "{line}").unwrap();
        }
        drop(stdin);
        let output = child.wait_with_output().unwrap();
        for secret in [PASSWORD, NEW_PASSWORD] {
            assert!(!String::from_utf8_lossy(&output.stdout).contains(secret));
            assert!(!String::from_utf8_lossy(&output.stderr).contains(secret));
        }
        output
    }
    pub fn run_with(&self, arguments: &[&str], input: &[&str]) -> Value {
        let output = self.invoke(arguments, input);
        assert!(
            output.status.success(),
            "CLI {arguments:?} failed: {}",
            String::from_utf8_lossy(&output.stderr)
        );
        serde_json::from_slice(&output.stdout).unwrap()
    }
    pub fn run(&self, arguments: &[&str]) -> Value {
        self.run_with(arguments, &[PASSWORD])
    }
    pub fn fails(&self, arguments: &[&str], input: &[&str]) -> String {
        let output = self.invoke(arguments, input);
        assert!(
            !output.status.success(),
            "CLI {arguments:?} unexpectedly succeeded"
        );
        String::from_utf8_lossy(&output.stderr).into_owned()
    }
    pub fn signup(&self, system: &System, username: &str) -> Value {
        let address = email(system, username);
        let verification = self.run_with(&["email-code", &address], &[]);
        let verification_id = field(&verification, "verification_id");
        let mailbox = [
            PathBuf::from(".local/development-mailbox"),
            PathBuf::from("../../.local/development-mailbox"),
        ]
        .into_iter()
        .map(|p| p.join(&verification_id))
        .find(|p| p.is_file())
        .unwrap();
        let code = field(&read_json(&mailbox), "code");
        let account = self.run_with(
            &["signup", &address, username, &verification_id],
            &[PASSWORD, PASSWORD, &code],
        );
        std::fs::remove_file(mailbox).unwrap();
        account
    }
    /// Request an email code with `email-code` and read it from the development mailbox.
    pub fn code(&self, address: &str) -> (String, String) {
        let verification = self.run_with(&["email-code", address], &[]);
        let id = field(&verification, "verification_id");
        let code = mailbox_code(&id);
        (id, code)
    }
    /// `login` or `recover` on this new device with a fresh email code, then `input`.
    pub fn with_code(&self, command: &str, address: &str, input: &[&str]) -> std::process::Output {
        let (id, code) = self.code(address);
        // `login` asks for the code first; `recover` checks key and password before it.
        let mut all = input.to_vec();
        if command == "recover" {
            all.push(code.as_str());
        } else {
            all.insert(0, code.as_str());
        }
        self.invoke(&[command, address, "--verification-id", &id], &all)
    }
    pub fn login(&self, address: &str) -> Value {
        let output = self.with_code("login", address, &[PASSWORD]);
        assert!(
            output.status.success(),
            "CLI login failed: {}",
            String::from_utf8_lossy(&output.stderr)
        );
        serde_json::from_slice(&output.stdout).unwrap()
    }
    pub fn contacts(&self) -> Vec<Value> {
        self.run(&["contacts"]).as_array().unwrap().clone()
    }
}

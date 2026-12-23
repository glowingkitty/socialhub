#!/usr/bin/env bash
# Install the dev-host memory protections (user level, no root): the OOM victim preference timer
# and the scope drop-in that keeps one OOM kill from stopping a whole chat session. Also the nightly
# full test run in E2B (socialhub-nightly-tests.timer, 03:00 Europe/Berlin; scripts/nightly-tests.sh).
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
units="$HOME/.config/systemd/user"
install -D -m 755 "$here/oom-prefer.sh" "$HOME/.local/libexec/socialhub-oom-prefer.sh"
install -D -m 755 "$here/reap-orphan-vite.sh" "$HOME/.local/libexec/socialhub-reap-orphan-vite.sh"
install -D -m 644 "$here/systemd/socialhub-oom-prefer.service" "$units/socialhub-oom-prefer.service"
install -D -m 644 "$here/systemd/socialhub-oom-prefer.timer" "$units/socialhub-oom-prefer.timer"
install -D -m 755 "$here/nightly-tests-start.sh" "$HOME/.local/libexec/socialhub-nightly-tests-start.sh"
install -D -m 644 "$here/systemd/socialhub-nightly-tests.service" "$units/socialhub-nightly-tests.service"
install -D -m 644 "$here/systemd/socialhub-nightly-tests.timer" "$units/socialhub-nightly-tests.timer"
install -D -m 755 "$here/daily-run.sh" "$HOME/.local/libexec/socialhub-daily-run.sh"
install -D -m 755 "$here/ci-full-run.sh" "$HOME/.local/libexec/socialhub-ci-full-run.sh"
for unit in socialhub-daily-tests socialhub-daily-collect socialhub-ci-full socialhub-ci-revert; do
  install -D -m 644 "$here/systemd/$unit.service" "$units/$unit.service"
  install -D -m 644 "$here/systemd/$unit.timer" "$units/$unit.timer"
done
install -D -m 644 "$here/systemd/socialhub-ci-full.path" "$units/socialhub-ci-full.path"
install -D -m 755 "$here/testflight-batch-start.sh" "$HOME/.local/libexec/socialhub-testflight-batch-start.sh"
install -D -m 644 "$here/systemd/socialhub-testflight-batch.service" "$units/socialhub-testflight-batch.service"
install -D -m 644 "$here/systemd/socialhub-testflight-batch.timer" "$units/socialhub-testflight-batch.timer"
for unit in socialhub-production-vault-renew socialhub-production-vault-alert; do
  install -D -m 644 "$here/systemd/$unit.service" "$units/$unit.service"
done
install -D -m 644 "$here/systemd/socialhub-production-vault-renew.timer" "$units/socialhub-production-vault-renew.timer"
install -D -m 644 "$here/systemd/10-oom-continue.conf" "$units/scope.d/10-oom-continue.conf"
systemctl --user daemon-reload
# Tier 2 supplies the nightly report and runs the Linux suites; retire the duplicate suite timer.
systemctl --user disable --now socialhub-nightly-tests.timer 2>/dev/null || true
systemctl --user enable --now socialhub-oom-prefer.timer socialhub-daily-tests.timer socialhub-daily-collect.timer socialhub-ci-full.timer socialhub-ci-full.path socialhub-ci-revert.timer socialhub-testflight-batch.timer socialhub-production-vault-renew.timer
# The nightly run includes the former daily onboarding check (web-core onboarding-daily.spec.ts).
if systemctl --user list-unit-files socialhub-onboarding-daily.timer --no-legend | grep -q .; then
  systemctl --user disable --now socialhub-onboarding-daily.timer
  rm -f "$units/socialhub-onboarding-daily.timer" "$units/socialhub-onboarding-daily.service"
  systemctl --user daemon-reload
fi

#!/usr/bin/env bash
set -euo pipefail

command -v xcodegen >/dev/null || brew install xcodegen
./apple/scripts/build-core.sh --hosted-ci
xcodegen generate --spec apple/project.yml

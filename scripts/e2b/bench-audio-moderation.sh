#!/usr/bin/env bash
# Resource use of the server's public post audio check (crates/socialhub-server/src/audio_moderation.rs):
# the release `transcribe-audio` child on 60 s and 180 s clips of Whistle's synthetic test speech,
# at the lowest CPU priority, one thread and a 1 GiB address-space limit, like the worker runs it.
# Runs INSIDE the E2B sandbox only:
#   scripts/e2b.sh --revision <sha> shell -- bash scripts/e2b/bench-audio-moderation.sh
set -euo pipefail
[[ -n "${E2B_SANDBOX:-}${E2B_SANDBOX_ID:-}" || "$HOME" == /home/user ]] \
  || { echo "runs only inside the E2B sandbox; use scripts/e2b.sh" >&2; exit 2; }
root="$(pwd)"
sudo apt-get -qq update >/dev/null
sudo DEBIAN_FRONTEND=noninteractive apt-get -qq install -y ffmpeg time xxd >/dev/null
rustup show active-toolchain >/dev/null 2>&1 || rustup toolchain install
cargo build --locked --release -p socialhub-server 2>&1 | tail -2
work="$(mktemp -d)"
cd "$work"
curl -fsSL -o whistle.cact https://huggingface.co/Cactus-Compute/whistle/resolve/741118687e1f008f06d1351a402a731274789790/whistle.cact
echo "b6e02f048568ac5d01a2042556c658061e699acbc0aa2a1439f52f3d461dffeb  whistle.cact" | sha256sum -c -
# Synthetic speech from the pinned Whistle test data (never committed, never a real person).
curl -fsSL -o speech.wav https://raw.githubusercontent.com/larsbrubaker/whistle-rust/8ade7ab7920183dfa145bf7f04d9685ab6c839d8/test-data/clips/en_samantha.wav
for seconds in 60 180; do
  ffmpeg -v error -stream_loop -1 -i speech.wav -t "$seconds" -ar 16000 -ac 1 -c:a pcm_s16le \
    -map_metadata -1 -fflags +bitexact -flags:a +bitexact "clip$seconds.wav"
  echo "== clip ${seconds}s, $(stat -c %s "clip$seconds.wav") bytes, header tail: $(head -c 44 "clip$seconds.wav" | xxd | tail -1)"
  set +e
  (ulimit -v 1048576; /usr/bin/time -v nice -n 19 "$root/target/release/socialhub-server" transcribe-audio \
    --model whistle.cact < "clip$seconds.wav" > "clip$seconds.json" 2> "clip$seconds.time")
  echo "exit $?"
  set -e
  cut -c1-200 "clip$seconds.json"; echo
  grep -E "Elapsed|Maximum resident|User time|System time|Percent of CPU" "clip$seconds.time" || cat "clip$seconds.time"
done
echo "== host: $(nproc) vCPU, $(lscpu | sed -n 's/^Model name: *//p')"

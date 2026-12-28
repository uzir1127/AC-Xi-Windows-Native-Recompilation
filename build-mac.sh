#!/bin/bash
# macOS (Apple Silicon) counterpart of build.ps1.
# Usage: ./build-mac.sh /path/to/game.ipa [--reuse-generated] [--offline] [--tests]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
IPA="${1:?Pass the path to your ACXi 1.1.3 IPA}"; shift
REUSE=""; OFFLINE=""; TESTS=""
for a in "$@"; do case "$a" in
  --reuse-generated) REUSE="--reuse-generated";; --offline) OFFLINE="--offline";; --tests) TESTS=1;;
  *) echo "Unknown option $a"; exit 1;; esac; done

export PATH="/opt/homebrew/opt/rustup/bin:$PATH"
PY="$ROOT/.venv/bin/python"
TARGET=aarch64-apple-darwin
for t in "$PY" cargo rustc cmake ninja clang; do command -v "$t" >/dev/null || { echo "Missing tool: $t"; exit 1; }; done

export CC=/usr/bin/clang CXX=/usr/bin/clang++ AR=/usr/bin/ar
export CMAKE_GENERATOR=Ninja CMAKE_POLICY_VERSION_MINIMUM=3.5
export CARGO_BUILD_JOBS="${JOBS:-6}"
export ACXI_AOT_GENERATED="$ROOT/local/generated"
export ACXI_AOT_CACHE="$ROOT/local/cc-cache"
export CARGO_TARGET_DIR="$ROOT/local/target"

"$PY" "$ROOT/tools/prepare.py" "$IPA" $REUSE

cd "$ROOT/runtime"
cargo build --release --locked --target $TARGET $OFFLINE
if [ -n "$TESTS" ]; then
  mkdir -p "$ROOT/local/test-tmp"
  TMPDIR="$ROOT/local/test-tmp" cargo test --release --lib --locked --target $TARGET $OFFLINE
fi
echo "Build complete: $CARGO_TARGET_DIR/$TARGET/release/touchHLE"

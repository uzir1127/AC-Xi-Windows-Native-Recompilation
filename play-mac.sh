#!/bin/bash
# Launch the staged macOS build; logs to local/logs/run-<date>.log
ROOT="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "$ROOT/local/logs"
cd "$ROOT/local/player" && exec ./ACXiNative "$@" > "$ROOT/local/logs/run-$(date +%Y%m%d-%H%M%S).log" 2>&1

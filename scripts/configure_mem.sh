#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
NASTRN_F="$ROOT_DIR/mds/nastrn.f"

if [[ ! -f "$NASTRN_F" ]]; then
  echo "Error: $NASTRN_F not found." >&2
  exit 1
fi

if [[ -r /proc/meminfo ]]; then
  MEM_KIB=$(awk '/^MemTotal:/ {print $2}' /proc/meminfo)
elif command -v sysctl >/dev/null 2>&1; then
  MEM_BYTES=$(sysctl -n hw.memsize 2>/dev/null || echo 8589934592)
  MEM_KIB=$((MEM_BYTES / 1024))
else
  MEM_KIB=$((8 * 1024 * 1024))
fi

if [[ -n "${MAX_WORDS:-}" ]]; then
  TARGET_WORDS="$MAX_WORDS"
else
  TARGET_WORDS=$((MEM_KIB * 64))
  MIN_WORDS=100000000
  MAX_CAP=500000000
  (( TARGET_WORDS < MIN_WORDS )) && TARGET_WORDS=$MIN_WORDS
  (( TARGET_WORDS > MAX_CAP ))   && TARGET_WORDS=$MAX_CAP
fi

CURRENT_WORDS=$(awk -F'[()]' '/COMMON \/ ZZZZZZ \/ IZ\(/ {print $2; exit}' "$NASTRN_F")
if [[ "$CURRENT_WORDS" != "$TARGET_WORDS" ]]; then
  sed -i -E \
    -e "s/(COMMON \/ ZZZZZZ \/ IZ\()[0-9]+(\))/\1${TARGET_WORDS}\2/" \
    -e "s/(LENOPC = )[0-9]+/\1${TARGET_WORDS}/" \
    "$NASTRN_F"
  echo "Configured NASTRAN-95 workspace: LENOPC = ${TARGET_WORDS} words ($((TARGET_WORDS * 4 / 1048576)) MB) [Host RAM: $((MEM_KIB / 1024)) MB]"
else
  echo "NASTRAN-95 workspace already set: LENOPC = ${TARGET_WORDS} words ($((TARGET_WORDS * 4 / 1048576)) MB)"
fi

#!/usr/bin/env bash
# Maps a zero-based index to the Forgely marketing version.
#   0 -> 1.0.1 …  8 -> 1.0.9
#   9 -> 1.1   … 18 -> 1.1.9
#  19 -> 1.2
# A negative index is treated as 0 so a low build number still produces 1.0.1.
#
# Usage:
#   scripts/marketing-version.sh N
#   scripts/marketing-version.sh --self-check
set -euo pipefail

marketing_version() {
  local n=$1
  if [ "$n" -lt 0 ]; then
    n=0
  fi
  local m=$((n + 1))
  local minor=$((m / 10))
  local patch=$((m % 10))
  if [ "$patch" -eq 0 ]; then
    printf '1.%s\n' "$minor"
  else
    printf '1.%s.%s\n' "$minor" "$patch"
  fi
}

self_check() {
  local n expected got failed=0
  while [ "$#" -gt 0 ]; do
    n=$1
    expected=$2
    shift 2
    got=$(marketing_version "$n")
    if [ "$got" != "$expected" ]; then
      echo "FAIL n=$n got=$got expected=$expected" >&2
      failed=1
    fi
  done
  if [ "$failed" -ne 0 ]; then
    exit 1
  fi
  echo "marketing-version self-check ok"
}

if [ "${1:-}" = "--self-check" ]; then
  self_check \
    0 1.0.1 \
    1 1.0.2 \
    8 1.0.9 \
    9 1.1 \
    10 1.1.1 \
    18 1.1.9 \
    19 1.2 \
    -1 1.0.1
  exit 0
fi

if [ "$#" -ne 1 ] || ! [[ "$1" =~ ^-?[0-9]+$ ]]; then
  echo "usage: scripts/marketing-version.sh N | --self-check" >&2
  exit 1
fi

marketing_version "$1"

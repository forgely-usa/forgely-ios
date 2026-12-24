#!/usr/bin/env bash
# Writes SUPABASE_URL / SUPABASE_ANON_KEY into Forgely/Info.plist when the
# environment provides them. Empty or missing values leave local-only mode.
# Never prints the anon key.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PLIST="${1:-$ROOT/Forgely/Info.plist}"

if [[ ! -f "$PLIST" ]]; then
  echo "Info.plist not found: $PLIST" >&2
  exit 1
fi

set_plist_string() {
  local key="$1"
  local value="$2"
  if command -v /usr/libexec/PlistBuddy >/dev/null 2>&1; then
    if /usr/libexec/PlistBuddy -c "Print :$key" "$PLIST" >/dev/null 2>&1; then
      /usr/libexec/PlistBuddy -c "Set :$key $value" "$PLIST"
    else
      /usr/libexec/PlistBuddy -c "Add :$key string $value" "$PLIST"
    fi
  elif command -v python3 >/dev/null 2>&1; then
    python3 - "$PLIST" "$key" "$value" <<'PY'
import plistlib, sys
path, key, value = sys.argv[1], sys.argv[2], sys.argv[3]
with open(path, "rb") as f:
    data = plistlib.load(f)
data[key] = value
with open(path, "wb") as f:
    plistlib.dump(data, f)
PY
  else
    echo "Need PlistBuddy or python3 to inject $key" >&2
    exit 1
  fi
}

URL="${SUPABASE_URL:-}"
KEY="${SUPABASE_ANON_KEY:-}"

if [[ -n "$URL" ]]; then
  set_plist_string "SUPABASE_URL" "$URL"
  echo "Injected SUPABASE_URL into Info.plist"
else
  echo "SUPABASE_URL is not set; leaving local-only fallback"
fi

if [[ -n "$KEY" ]]; then
  set_plist_string "SUPABASE_ANON_KEY" "$KEY"
  echo "Injected SUPABASE_ANON_KEY into Info.plist"
else
  echo "SUPABASE_ANON_KEY is not set; leaving local-only fallback"
fi

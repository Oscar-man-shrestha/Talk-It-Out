#!/usr/bin/env bash
# Builds the web app (Run 139). Usage:
#   tool/build_web.sh          # the live app (real backend) -> build/web-live, served on :52001
#   tool/build_web.sh mock     # the demo (sample data)      -> build/web-mock, served on :52000
#   tool/build_web.sh all      # both
# The live build reads GOOGLE_CLIENT_ID from backend/.env (gitignored) so
# "Continue with Google" shows; the id is never printed or committed.
set -euo pipefail
cd "$(dirname "$0")/.."
what="${1:-live}"
API_BASE_URL="${API_BASE_URL:-http://localhost:3000}"

build_live() {
  local google=""
  if [[ -f backend/.env ]]; then
    google="$(grep -E '^GOOGLE_CLIENT_ID=' backend/.env | head -1 | cut -d= -f2- || true)"
  fi
  [[ -z "$google" ]] && echo "note: no GOOGLE_CLIENT_ID in backend/.env; Google sign-in will be hidden"
  flutter build web --release --no-wasm-dry-run \
    --dart-define=USE_MOCK=false \
    --dart-define=API_BASE_URL="$API_BASE_URL" \
    --dart-define=GOOGLE_CLIENT_ID="$google" \
    -o build/web-live
  echo "live app built: open http://localhost:52001 (hard refresh with Cmd+Shift+R)"
}

build_mock() {
  flutter build web --release --no-wasm-dry-run --dart-define=USE_MOCK=true -o build/web-mock
  echo "demo built: open http://127.0.0.1:52000"
}

case "$what" in
  live) build_live ;;
  mock) build_mock ;;
  all) build_live; build_mock ;;
  *) echo "usage: tool/build_web.sh [live|mock|all]"; exit 2 ;;
esac

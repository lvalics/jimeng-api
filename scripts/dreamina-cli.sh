#!/bin/bash
# ─────────────────────────────────────────────────────────────────────────────
# dreamina-cli.sh — tiny convenience wrapper around the local jimeng-api server
# for the international Seedance image-to-video flow (start / credits / generate /
# poll / download), so you don't have to hand-write curl + auth + polling.
#
# Token resolution (first match wins):
#   1. $DREAMINA_TOKEN environment variable
#   2. DREAMINA= or JIMENG_TOKEN= line in a .env next to this script (or $ENV_FILE)
# The token (with its region prefix, e.g. sg-...) is read per call and never printed.
#
# Usage:
#   ./dreamina-cli.sh start                       # start server on :8000 (background)
#   ./dreamina-cli.sh stop
#   ./dreamina-cli.sh ping                        # health (no auth)
#   ./dreamina-cli.sh credits                     # balance / token validity (token redacted)
#   ./dreamina-cli.sh vid-url  <imgURL>  "<prompt>"   # image-to-video from a URL
#   ./dreamina-cli.sh vid-file <imgPATH> "<prompt>"   # image-to-video from a local file
#   ./dreamina-cli.sh status   <taskId>           # single non-blocking status check
#   ./dreamina-cli.sh get      <taskId>           # poll every POLL_INTERVAL s, then download
#
# Tunables (env): BASE_URL, MODEL, RATIO, DURATION, POLL_INTERVAL, POLL_MAX, ENV_FILE, OUT_DIR
# ─────────────────────────────────────────────────────────────────────────────
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SERVER_DIR="${SERVER_DIR:-$HERE}"
ENV_FILE="${ENV_FILE:-$HERE/.env}"
BASE_URL="${BASE_URL:-http://localhost:8000}"
OUT_DIR="${OUT_DIR:-$HERE/output}"
LOG="${LOG:-${TMPDIR:-/tmp}/jimeng_server.log}"

MODEL="${MODEL:-seedance-2.0-fast}"      # or seedance-2.0-pro
RATIO="${RATIO:-16:9}"
DURATION="${DURATION:-4}"                # 4-15 seconds
POLL_INTERVAL="${POLL_INTERVAL:-30}"
POLL_MAX="${POLL_MAX:-40}"               # 40 * 30s = 20 min cap

token() {
  if [ -n "${DREAMINA_TOKEN:-}" ]; then printf '%s' "$DREAMINA_TOKEN"; return; fi
  if [ -f "$ENV_FILE" ]; then
    grep -E "^(DREAMINA|JIMENG_TOKEN)=" "$ENV_FILE" | head -1 | cut -d= -f2- | tr -d '"'"'"'' | tr -d '\r\n'; return
  fi
  echo "ERROR: no token. Set DREAMINA_TOKEN or add DREAMINA=sg-... to $ENV_FILE" >&2; exit 1
}
AUTH() { echo "Authorization: Bearer $(token)"; }

case "${1:-help}" in
  start)
    cd "$SERVER_DIR"
    if curl -s --max-time 3 "$BASE_URL/ping" >/dev/null 2>&1; then echo "already running"; exit 0; fi
    nohup npm start >"$LOG" 2>&1 &
    echo "starting (pid $!) … logs: $LOG"; sleep 6
    curl -s --max-time 8 "$BASE_URL/ping" && echo "  ← up" || echo "  !! check $LOG" ;;
  stop)   pkill -f "node .*dist/index.js" 2>/dev/null && echo stopped || echo "not running" ;;
  ping)   curl -s --max-time 8 "$BASE_URL/ping"; echo ;;
  credits)
    curl -s --max-time 20 -X POST "$BASE_URL/token/points" -H "$(AUTH)" \
      | sed -E 's/"token":"[^"]*"/"token":"***"/g'; echo ;;
  vid-url)
    IMG="${2:?need image URL}"; PROMPT="${3:-gentle realistic motion}"
    curl -s -X POST "$BASE_URL/v1/videos/international/generations/async" \
      -H "Content-Type: application/json" -H "$(AUTH)" \
      -d "{\"model\":\"$MODEL\",\"prompt\":\"$PROMPT\",\"ratio\":\"$RATIO\",\"duration\":$DURATION,\"file_paths\":[\"$IMG\"]}"; echo ;;
  vid-file)
    IMG="${2:?need image path}"; PROMPT="${3:-gentle realistic motion}"
    [ -f "$IMG" ] || { echo "no such file: $IMG" >&2; exit 1; }
    curl -s -X POST "$BASE_URL/v1/videos/international/generations/async" -H "$(AUTH)" \
      -F "model=$MODEL" -F "prompt=$PROMPT" -F "ratio=$RATIO" -F "duration=$DURATION" -F "image_file=@${IMG}"; echo ;;
  status)
    curl -s --max-time 90 "$BASE_URL/v1/videos/international/generations/async/${2:?need task_id}" -H "$(AUTH)"; echo ;;
  get|wait)
    TASK="${2:?need task_id}"; mkdir -p "$OUT_DIR"; URL=""
    for i in $(seq 1 "$POLL_MAX"); do
      RESP=$(curl -s --max-time 90 -w $'\n%{http_code}' \
               "$BASE_URL/v1/videos/international/generations/async/$TASK" -H "$(AUTH)")
      CODE=$(printf '%s' "$RESP" | tail -1); BODY=$(printf '%s' "$RESP" | sed '$d')
      if [ "$CODE" = "429" ] || printf '%s' "$BODY" | grep -qiE "rate.?limit|too many|频繁|限流"; then
        echo "[$i/$POLL_MAX] rate-limited → backoff $((POLL_INTERVAL*2))s"; sleep $((POLL_INTERVAL*2)); continue; fi
      ST=$(printf '%s' "$BODY" | python3 -c "import json,sys;print(json.load(sys.stdin).get('status',''))" 2>/dev/null || echo "")
      case "$ST" in
        succeeded) URL=$(printf '%s' "$BODY" | python3 -c "import json,sys;print(json.load(sys.stdin)['data'][0]['url'])" 2>/dev/null); echo "[$i/$POLL_MAX] succeeded"; break ;;
        failed)    echo "[$i/$POLL_MAX] FAILED:"; printf '%s\n' "$BODY"; exit 1 ;;
        *)         echo "[$i/$POLL_MAX] ${ST:-processing} → wait ${POLL_INTERVAL}s"; sleep "$POLL_INTERVAL" ;;
      esac
    done
    [ -z "$URL" ] && { echo "timed out; re-run: $0 get $TASK" >&2; exit 1; }
    OUT="$OUT_DIR/$TASK.mp4"; curl -s -L --max-time 180 -o "$OUT" "$URL"; echo "saved: $OUT" ;;
  *) grep -E "^#( |$)" "$0" | sed -E 's/^# ?//' ;;
esac

#!/bin/bash
# ─────────────────────────────────────────────────────────────────────────────
# run-dreamina.sh — drive the local jimeng-api server against your Dreamina account
#
# The Dreamina sessionid token is read from the pipeline .env (key DREAMINA) and
# is NEVER echoed by this script. Region prefix (sg-) is already part of the value.
#
# Usage:
#   ./run-dreamina.sh start              # start the API server on :9010 (background)
#   ./run-dreamina.sh stop               # stop the server
#   ./run-dreamina.sh ping               # health check (no auth)
#   ./run-dreamina.sh credits            # show your Dreamina credit balance
#   ./run-dreamina.sh vid-url  <imgURL>  "<prompt>"   # image-to-video from a public URL
#   ./run-dreamina.sh vid-file <imgPATH> "<prompt>"   # image-to-video from a local file
#   ./run-dreamina.sh status   <taskId>  # poll an async video task
# ─────────────────────────────────────────────────────────────────────────────
set -euo pipefail

SERVER_DIR="/Users/valicslehel/_WORK/www_2026/video_use/jimeng-api"
ENV_FILE="/Users/valicslehel/_WORK/www_2026/video-use/_pipeline/.env"
BASE_URL="http://localhost:9010"
LOG="/tmp/jimeng_server.log"

MODEL="${MODEL:-seedance-2.0-fast}"   # or seedance-2.0-pro
RATIO="${RATIO:-16:9}"
DURATION="${DURATION:-4}"             # 4-15 seconds
RESOLUTION="${RESOLUTION:-720p}"           # 720p | 1080p | 4k

token() { grep -E "^DREAMINA=" "$ENV_FILE" | head -1 | cut -d= -f2- | tr -d '"'"'"'' | tr -d '\r\n'; }
AUTH()  { echo "Authorization: Bearer $(token)"; }

case "${1:-help}" in
  start)
    cd "$SERVER_DIR"
    if curl -s --max-time 3 "$BASE_URL/ping" >/dev/null 2>&1; then echo "already running on :9010"; exit 0; fi
    nohup npm start >"$LOG" 2>&1 &
    echo "starting (pid $!) … logs: $LOG"
    sleep 6
    curl -s --max-time 8 "$BASE_URL/ping" && echo "  ← server up" || echo "  !! not responding, check $LOG"
    ;;
  stop)
    pkill -f "node .*dist/index.js" 2>/dev/null && echo "stopped" || echo "was not running"
    ;;
  ping)
    curl -s --max-time 8 "$BASE_URL/ping"; echo
    ;;
  credits)
    # redact the echoed token (the endpoint returns it in the JSON)
    curl -s --max-time 20 -X POST "$BASE_URL/token/points" -H "$(AUTH)" \
      | sed -E 's/"token":"[^"]*"/"token":"sg-***REDACTED***"/g'; echo
    ;;
  # ── image-to-video from a public image URL (JSON) ──────────────────────────
  vid-url)
    IMG="${2:?need image URL}"; PROMPT="${3:-the scene comes alive with gentle, realistic motion}"
    curl -s -X POST "$BASE_URL/v1/videos/international/generations/async" \
      -H "Content-Type: application/json" -H "$(AUTH)" \
      -d "{\"model\":\"$MODEL\",\"prompt\":\"$PROMPT\",\"ratio\":\"$RATIO\",\"duration\":$DURATION,\"resolution\":\"$RESOLUTION\",\"file_paths\":[\"$IMG\"]}"
    echo
    ;;
  # ── image-to-video from a local file (multipart) ───────────────────────────
  vid-file)
    IMG="${2:?need image path}"; PROMPT="${3:-the scene comes alive with gentle, realistic motion}"
    [ -f "$IMG" ] || { echo "no such file: $IMG"; exit 1; }
    curl -s -X POST "$BASE_URL/v1/videos/international/generations/async" \
      -H "$(AUTH)" \
      -F "model=$MODEL" -F "prompt=$PROMPT" -F "ratio=$RATIO" -F "duration=$DURATION" -F "resolution=$RESOLUTION" \
      -F "image_file=@${IMG}"
    echo
    ;;
  # ── single immediate status check (current state, no waiting) ──────────────
  status)
    TASK="${2:?need task_id}"
    curl -s --max-time 90 "$BASE_URL/v1/videos/international/generations/async/$TASK" -H "$(AUTH)"
    echo
    ;;
  # ── poll every POLL_INTERVAL sec (default 30) up to POLL_MAX tries (default
  #    40 → 20 min), then download on success → output/<task>.mp4.
  #    Backs off 2x on rate-limit / HTTP 429. ─────────────────────────────────
  get|wait)
    TASK="${2:?need task_id}"
    INTERVAL="${POLL_INTERVAL:-30}"; MAX="${POLL_MAX:-40}"
    OUTDIR="/Users/valicslehel/_WORK/www_2026/video_use/output"; mkdir -p "$OUTDIR"
    URL=""
    for i in $(seq 1 "$MAX"); do
      RESP=$(curl -s --max-time 90 -w $'\n%{http_code}' \
               "$BASE_URL/v1/videos/international/generations/async/$TASK" -H "$(AUTH)")
      CODE=$(printf '%s' "$RESP" | tail -1)
      BODY=$(printf '%s' "$RESP" | sed '$d')
      # rate limited → back off
      if [ "$CODE" = "429" ] || printf '%s' "$BODY" | grep -qiE "rate.?limit|too many|频繁|限流"; then
        echo "[$i/$MAX] rate-limited (HTTP $CODE) → backing off $((INTERVAL*2))s"
        sleep $((INTERVAL*2)); continue
      fi
      ST=$(printf '%s' "$BODY" | python3 -c "import json,sys;print(json.load(sys.stdin).get('status',''))" 2>/dev/null || echo "")
      case "$ST" in
        succeeded)
          URL=$(printf '%s' "$BODY" | python3 -c "import json,sys;print(json.load(sys.stdin)['data'][0]['url'])" 2>/dev/null)
          echo "[$i/$MAX] succeeded"; break ;;
        failed)
          echo "[$i/$MAX] FAILED:"; printf '%s\n' "$BODY"; exit 1 ;;
        *)
          echo "[$i/$MAX] status='${ST:-processing}' → wait ${INTERVAL}s"; sleep "$INTERVAL" ;;
      esac
    done
    [ -z "$URL" ] && { echo "timed out after $((MAX*INTERVAL))s; task still not ready. Re-run: $0 get $TASK"; exit 1; }
    OUT="$OUTDIR/$TASK.mp4"
    curl -s -L --max-time 180 -o "$OUT" "$URL"
    echo "saved: $OUT"; ls -la "$OUT"
    ;;
  *)
    grep -E "^#( |$)" "$0" | sed -E 's/^# ?//'
    ;;
esac

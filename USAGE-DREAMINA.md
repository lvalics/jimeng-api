# Dreamina video generation — local setup & usage

Generate images/videos on **your own Dreamina account** via a local OpenAI-compatible
server (reverse-engineered `jimeng-api`). Verified working on macOS, Node 26, account
region **SG** (`sg-` token), ~9,954 credits, VIP "maestro".

> ⚠️ **Unofficial / ToS risk.** This drives Dreamina's internal API with your account
> session. ByteDance does not sanction it; heavy use risks throttle/ban. Your `sessionid`
> is full account access — keep it secret.

**Source repo:** https://github.com/hedashuaiii/jimeng-api  (cloned & security-audited 2026-06-30;
based on Vinlic's `jimeng-free-api`). Update with `git pull` inside `video_use/jimeng-api`, then
`npm install && npm run build` if deps/code changed.

---

## 1. What's where

| Thing | Path |
|---|---|
| Server (built) | `/Users/valicslehel/_WORK/www_2026/video_use/jimeng-api` |
| Token (`DREAMINA=sg-…`) | `/Users/valicslehel/_WORK/www_2026/video-use/_pipeline/.env` (mode 600) |
| Helper script | `…/jimeng-api/run-dreamina.sh` |
| Server log | `/tmp/jimeng_server.log` |
| Server port | `http://localhost:8000` |

The token is read from the `.env` by the helper and **never printed**. The region prefix
(`sg-`) is part of the value. The server holds the token only per-request; nothing persists it.

---

## 2. Start / stop the server

```bash
cd /Users/valicslehel/_WORK/www_2026/video_use/jimeng-api

./run-dreamina.sh start     # boots on :8000 (background), prints "pong" when up
./run-dreamina.sh ping      # -> pong
./run-dreamina.sh stop      # stop it
```

Manual equivalent: `npm start` (runs `node dist/index.js`). If `dist/` is missing, rebuild
with `npm run build` (fast, no browser needed). **Chromium is NOT required** for the
international (`sg-`) path — it uses algorithmic request signing (X-Bogus/X-Gnarly).

---

## 3. Check credits (no spend)

```bash
./run-dreamina.sh credits
```
Returns e.g. `{"giftCredit":5747,"purchaseCredit":1000,"vipCredit":3207,"totalCredit":9954}`.
This is also the real **token-validity test**. (The `/token/check` endpoint can wrongly say
`{"live":false}` for international tokens — ignore it; trust `credits`.)

---

## 4. Generate a video (image-to-video)

International Seedance is **image-to-video**: it animates a source image. You need either a
local image file or a public image URL, plus a motion prompt.

**From a local file:**
```bash
./run-dreamina.sh vid-file /path/to/robot.png "the brass robot slowly turns its head toward the moonlit window, steam wisps drifting, eyes flickering"
```

**From a public URL:**
```bash
./run-dreamina.sh vid-url "https://example.com/robot.png" "gentle camera push-in, candle flame flickers"
```

Both submit an **async** job and return a `task_id`, e.g.:
```json
{"task_id":"7501234567890123456"}
```

Then poll it (the call blocks server-side until the video is ready, then returns the URL):
```bash
./run-dreamina.sh status 7501234567890123456
```
Result contains the finished video URL(s).

**Or poll + download in one step** → saves to `video_use/output/<task_id>.mp4`:
```bash
./run-dreamina.sh get 7501234567890123456
```
`get` (alias `wait`) polls every **30 s** until the task is `succeeded`, then downloads.
It caps the wait and backs off on rate-limits, so it won't hammer the API:

| Env var | Default | Meaning |
|---|---|---|
| `POLL_INTERVAL` | `30` | seconds between status checks |
| `POLL_MAX` | `40` | max checks (40×30s = **20 min** cap) before giving up |

On HTTP 429 / rate-limit it waits `2×POLL_INTERVAL` and retries. On `failed` it prints the
error and stops. If it times out, just re-run `get <task_id>` — the task keeps cooking server-side.

```bash
POLL_INTERVAL=20 POLL_MAX=60 ./run-dreamina.sh get <task_id>   # poll 20s, up to 20 min
```

A single non-blocking check (current state, no waiting):
```bash
./run-dreamina.sh status <task_id>      # -> processing | succeeded | failed
```

**Measured cost:** `seedance-2.0-fast`, 16:9, 4s → **~56 credits**, output **720p h264+aac**,
ready in ~2 min. (`pro` and longer durations cost more.)

### Tuning (env vars)
```bash
MODEL=seedance-2.0-pro RATIO=9:16 DURATION=8 ./run-dreamina.sh vid-file img.png "…"
```
- `MODEL`: `seedance-2.0-fast` (default, cheaper/faster) or `seedance-2.0-pro`
- `RATIO`: `16:9`, `9:16`, `4:3`, …
- `DURATION`: `4`–`15` seconds

---

## 5. Raw API (if calling without the helper)

Base: `http://localhost:8000` · Auth: `Authorization: Bearer sg-<sessionid>`

| Method | Endpoint | Purpose |
|---|---|---|
| GET  | `/ping` | health (no auth) |
| POST | `/token/points` | credit balance / validity (auth header) |
| POST | `/v1/videos/international/generations` | image-to-video, **sync** (waits) |
| POST | `/v1/videos/international/generations/async` | image-to-video, **async** (returns task_id) |
| GET  | `/v1/videos/international/generations/async/:taskId` | poll async result |
| POST | `/v1/images/generations` | text-to-image (jimeng-5.0 etc.) |

Async JSON example:
```bash
curl -X POST http://localhost:8000/v1/videos/international/generations/async \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer sg-YOUR_SESSIONID" \
  -d '{"model":"seedance-2.0-fast","prompt":"…","ratio":"16:9","duration":4,
       "file_paths":["https://…/image.png"]}'
```

---

## 6. Rotating the token

If the sessionid leaks or expires: log out and back into `dreamina.capcut.com`, copy the
new `sessionid` from DevTools → Application → Cookies, and update `DREAMINA=sg-<new>` in the
`.env`. No server restart needed (read per-request).

---

## 7. Troubleshooting

- **`{"live":false}`** from `/token/check` → ignore; use `credits` instead.
- **`Params headers.authorization invalid`** → token must be in the **Authorization header**, not the body.
- **Region errors** → wrong prefix. SG account uses `sg-`; others: `hk-`, `jp-`, `it-`, `de-`, `gb-`, … (no `us-` for intl Seedance).
- **Server won't boot** → `npm run build` then `npm start`; check `/tmp/jimeng_server.log`.
- **Credits drop unexpectedly** → each generation spends credits; `seedance-2.0-fast` is cheapest.


---

## 8. Image models added in this fork (2026-07-09)

Text-to-image via `POST /v1/images/generations` (same auth), now including:

| model | maps to | notes |
|---|---|---|
| `jimeng-5.0-pro` | `high_aes_general_v50p_large` | Seedream 5.0 Pro, global launch 2026-07. Best for cinematic looks, ad-grade aesthetics, layout/design text, multilingual in-image text (EN/ES/PT/DE...). ~10 credits/img at 1k in web UI. |
| `jimeng-gpt-image` | `dreamina_lib_img_20260423` | OpenAI GPT Image served through Dreamina. Cheap (~2 credits/img). |
| `jimeng-5.0` / `jimeng-4.6` / ... | see CLAUDE.md | pre-existing models |

```bash
curl -s -X POST http://localhost:9010/v1/images/generations \
  -H "Content-Type: application/json" -H "Authorization: Bearer sg-<sessionid>" \
  -d '{"model":"jimeng-gpt-image","prompt":"a red apple on marble","ratio":"16:9","resolution":"1k"}'
```

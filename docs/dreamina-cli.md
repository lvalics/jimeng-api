# dreamina-cli.sh — convenience CLI wrapper

A small `bash` wrapper around the local server's **international Seedance image-to-video**
flow, so you don't have to hand-write `curl` + auth header + async polling + download.

> International Seedance is image-to-video: it animates a source image. You provide an
> image (local file or URL) plus a motion prompt.

## Token

Resolved in this order (first match wins), read per call, **never printed**:

1. `DREAMINA_TOKEN` environment variable
2. `DREAMINA=` or `JIMENG_TOKEN=` line in a `.env` next to the script (or `$ENV_FILE`)

The value includes the region prefix (e.g. `sg-…`, `hk-…`, `jp-…`).

## Commands

```bash
./scripts/dreamina-cli.sh start                       # start server on :8000 (background)
./scripts/dreamina-cli.sh stop
./scripts/dreamina-cli.sh ping                        # health (no auth)
./scripts/dreamina-cli.sh credits                     # balance / token validity (token redacted)
./scripts/dreamina-cli.sh vid-url  <imgURL>  "<prompt>"   # image-to-video from a URL
./scripts/dreamina-cli.sh vid-file <imgPATH> "<prompt>"   # image-to-video from a local file
./scripts/dreamina-cli.sh status   <taskId>           # single non-blocking status check
./scripts/dreamina-cli.sh get      <taskId>           # poll, then download -> output/<taskId>.mp4
```

`vid-url` / `vid-file` submit an async job and return a `task_id`. `get` then polls every
`POLL_INTERVAL` seconds (default 30) up to `POLL_MAX` tries (default 40 → 20 min), backing
off `2×` on HTTP 429 / rate-limit, and downloads on success.

## Typical run

```bash
./scripts/dreamina-cli.sh start
TASK=$(./scripts/dreamina-cli.sh vid-file ./img.png "slow camera push-in, soft light shimmer" \
        | python3 -c "import json,sys;print(json.load(sys.stdin)['task_id'])")
./scripts/dreamina-cli.sh get "$TASK"     # -> output/$TASK.mp4
```

## Tunables (env vars)

| Var | Default | Meaning |
|---|---|---|
| `BASE_URL` | `http://localhost:8000` | server address |
| `MODEL` | `seedance-2.0-fast` | or `seedance-2.0-pro` |
| `RATIO` | `16:9` | `9:16`, `4:3`, … |
| `DURATION` | `4` | 4–15 seconds |
| `POLL_INTERVAL` | `30` | seconds between status checks |
| `POLL_MAX` | `40` | max checks before giving up |
| `ENV_FILE` | `<script dir>/.env` | where to read the token |
| `OUT_DIR` | `<script dir>/output` | download destination |

## Notes

- No new dependencies: `bash`, `curl`, and `python3` (only for a tiny JSON field read).
- `credits` redacts the token that the `/token/points` response echoes back.
- Region prefix must match your account region; `us-` is not supported for international Seedance.

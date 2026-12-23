# n8n + FreeLLMAPI combined image

One container running both apps behind a tiny reverse proxy, built for a
single-slot Altare Always Free app.

| Path | Goes to |
| --- | --- |
| `/` | n8n editor, webhooks, public API |
| `/llm/` | FreeLLMAPI dashboard (client rebuilt with `VITE_BASE=/llm/`) |
| `/v1/`, `/v1beta/` | FreeLLMAPI OpenAI-compatible API |

## How it works

- Base image is `n8nio/n8n:latest`; n8n listens on `127.0.0.1:5679`.
- FreeLLMAPI is copied from `ghcr.io/tashfeenahmed/freellmapi:latest` and
  runs on its own copied Node 24 binary (its native `better-sqlite3` module
  is ABI-tied to that Node), listening on `127.0.0.1:3001`.
- `proxy.mjs` listens on `5678` (the app's public port) and routes by path,
  including WebSocket upgrades for the n8n editor and unbuffered streaming
  for `/v1/chat/completions`.
- FreeLLMAPI's SQLite DB lives at `/home/node/.n8n/freellmapi/freeapi.db`,
  inside the existing persistent n8n data folder, so it survives redeploys.

## Required environment

- `ENCRYPTION_KEY` — 64-char hex, FreeLLMAPI's key-encryption secret.
  Keep it stable forever; changing it makes stored provider keys unreadable.
- Everything n8n already had (`N8N_ENCRYPTION_KEY`, `WEBHOOK_URL`, …)
  stays untouched.

## Updates

GitHub Actions rebuilds weekly and on push, pushing
`ghcr.io/asiffoisal/n8n-freellmapi:latest`. Altare auto-update can pull new
digests; if a new image fails to install, Altare restarts the old one.

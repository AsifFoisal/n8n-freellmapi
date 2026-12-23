#!/bin/sh
# Combined entrypoint: FreeLLMAPI (3001) + n8n (5679) behind proxy (5678).
# Altare passes its start command as arguments; ignore them.
set -u

export N8N_PORT="${N8N_INTERNAL_PORT:-5679}"
# n8n's task broker defaults to 5679 too; move it off n8n's own port.
export N8N_RUNNERS_BROKER_PORT="${N8N_RUNNERS_BROKER_PORT:-5680}"
export N8N_LISTEN_ADDRESS="127.0.0.1"
# n8n sits behind our proxy + Altare's HTTPS proxy.
export N8N_PROXY_HOPS="${N8N_PROXY_HOPS:-2}"

# FreeLLMAPI state lives inside the existing persistent n8n data folder,
# so it survives redeploys exactly like n8n's own data.
LLM_DATA_DIR="${LLM_DATA_DIR:-/home/node/.n8n/freellmapi}"
mkdir -p "$LLM_DATA_DIR"
export FREEAPI_DB_PATH="${FREEAPI_DB_PATH:-$LLM_DATA_DIR/freeapi.db}"
export HOST="127.0.0.1"
export PORT="${LLM_INTERNAL_PORT:-3001}"
export TRUST_PROXY="${TRUST_PROXY:-1}"
export NODE_ENV="production"

if [ -z "${ENCRYPTION_KEY:-}" ]; then
  # No env key: generate one on first boot and persist it next to the DB,
  # so the setup needs no manual secret handling. Setting ENCRYPTION_KEY
  # in the app environment overrides this file.
  KEY_FILE="$LLM_DATA_DIR/.encryption-key"
  if [ ! -s "$KEY_FILE" ]; then
    (umask 077 && head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \n' > "$KEY_FILE")
    echo "[combined] generated FreeLLMAPI ENCRYPTION_KEY (persisted in data folder)"
  fi
  ENCRYPTION_KEY="$(cat "$KEY_FILE")"
  export ENCRYPTION_KEY
fi

run_llm() {
  while true; do
    echo "[combined] starting FreeLLMAPI on 127.0.0.1:$PORT"
    (cd /opt/freellmapi && exec /opt/freellmapi/node server/dist/index.js)
    echo "[combined] FreeLLMAPI exited ($?), restarting in 5s" >&2
    sleep 5
  done
}

run_n8n() {
  while true; do
    echo "[combined] starting n8n on 127.0.0.1:$N8N_PORT"
    /docker-entrypoint.sh start
    echo "[combined] n8n exited ($?), restarting in 5s" >&2
    sleep 5
  done
}

run_llm &
run_n8n &

trap 'kill $(jobs -p) 2>/dev/null; exit 0' TERM INT

exec node /opt/combined/proxy.mjs

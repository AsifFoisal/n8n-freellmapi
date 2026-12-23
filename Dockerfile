# Combined image: n8n + FreeLLMAPI behind a tiny reverse proxy.
#   /        -> n8n editor/webhooks
#   /llm/    -> FreeLLMAPI dashboard (client rebuilt with VITE_BASE=/llm/)
#   /v1/     -> FreeLLMAPI OpenAI-compatible API
#
# FreeLLMAPI's native modules (better-sqlite3) are built for its own Node 24,
# while n8n ships a newer Node, so FreeLLMAPI runs on a copied Node binary
# from its upstream image instead of sharing n8n's runtime.

ARG FREELLMAPI_SHA=db63fad4afe6d725cd9a5efac72f332d76b05034

# --- Stage 1: rebuild the FreeLLMAPI dashboard for the /llm/ subpath ---
FROM node:24-alpine AS client-build
ARG FREELLMAPI_SHA
RUN apk add --no-cache git python3 make g++
WORKDIR /src
RUN git clone https://github.com/tashfeenahmed/freellmapi.git . \
 && git checkout "$FREELLMAPI_SHA"
RUN npm ci
RUN VITE_BASE=/llm/ npm run build -w client

# --- Stage 2: upstream FreeLLMAPI image (server + node_modules + its Node) ---
FROM ghcr.io/tashfeenahmed/freellmapi:latest AS freellmapi

# --- Stage 3: n8n base with FreeLLMAPI + proxy added ---
FROM n8nio/n8n:latest

USER root
COPY --from=freellmapi /app /opt/freellmapi
COPY --from=freellmapi /usr/local/bin/node /opt/freellmapi/node
COPY --from=client-build /src/client/dist /opt/freellmapi/client/dist
COPY proxy.mjs /opt/combined/proxy.mjs
COPY start.sh /opt/combined/start.sh
RUN chmod +x /opt/combined/start.sh \
 && chown -R node:node /opt/freellmapi /opt/combined \
 # Fail the build if the copied Node or native modules don't load here.
 && /opt/freellmapi/node -e "const r=require('node:module').createRequire('/opt/freellmapi/server/package.json'); const DB=r('better-sqlite3'); const db=new DB(':memory:'); db.prepare('select 1').get(); db.close(); console.log('freellmapi native check ok', process.version)"

USER node
EXPOSE 5678
ENTRYPOINT ["/bin/sh", "/opt/combined/start.sh"]

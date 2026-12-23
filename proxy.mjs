// Tiny reverse proxy: one public port, two apps.
//   /llm/*   -> FreeLLMAPI (prefix stripped; dashboard built with VITE_BASE=/llm/)
//   /v1/*, /v1beta/* -> FreeLLMAPI (OpenAI-compatible API at the root)
//   everything else  -> n8n
import http from 'node:http';
import net from 'node:net';

const LISTEN_PORT = Number(process.env.PROXY_PORT || 5678);
const N8N_PORT = Number(process.env.N8N_INTERNAL_PORT || 5679);
const LLM_PORT = Number(process.env.LLM_INTERNAL_PORT || 3001);

function route(url) {
  const path = url.split('?')[0];
  if (path === '/llm') return { port: LLM_PORT, path: '/' + (url.includes('?') ? '?' + url.split('?')[1] : '') };
  if (path.startsWith('/llm/')) return { port: LLM_PORT, path: url.slice(4) };
  if (path === '/v1' || path.startsWith('/v1/') || path === '/v1beta' || path.startsWith('/v1beta/')) {
    return { port: LLM_PORT, path: url };
  }
  return { port: N8N_PORT, path: url };
}

const server = http.createServer((req, res) => {
  const target = route(req.url || '/');
  const headers = { ...req.headers };
  headers['x-forwarded-for'] = [req.headers['x-forwarded-for'], req.socket.remoteAddress]
    .filter(Boolean).join(', ');
  headers['x-forwarded-proto'] = req.headers['x-forwarded-proto'] || 'https';
  headers['x-forwarded-host'] = req.headers.host || '';
  const upstream = http.request(
    { host: '127.0.0.1', port: target.port, path: target.path, method: req.method, headers },
    (upRes) => {
      res.writeHead(upRes.statusCode || 502, upRes.headers);
      upRes.pipe(res);
    },
  );
  upstream.on('error', (err) => {
    if (!res.headersSent) {
      res.writeHead(502, { 'content-type': 'text/plain' });
      res.end(`upstream unavailable (${target.port}): ${err.code || err.message}\n`);
    } else {
      res.destroy();
    }
  });
  req.pipe(upstream);
});

// WebSocket upgrades (n8n editor push channel).
server.on('upgrade', (req, socket, head) => {
  const target = route(req.url || '/');
  const upstream = net.connect(target.port, '127.0.0.1', () => {
    const lines = [`${req.method} ${target.path} HTTP/${req.httpVersion}`];
    for (let i = 0; i < req.rawHeaders.length; i += 2) {
      lines.push(`${req.rawHeaders[i]}: ${req.rawHeaders[i + 1]}`);
    }
    upstream.write(lines.join('\r\n') + '\r\n\r\n');
    if (head && head.length) upstream.write(head);
    upstream.pipe(socket);
    socket.pipe(upstream);
  });
  upstream.on('error', () => socket.destroy());
  socket.on('error', () => upstream.destroy());
});

server.listen(LISTEN_PORT, '0.0.0.0', () => {
  console.log(`[proxy] listening on ${LISTEN_PORT} -> n8n:${N8N_PORT}, freellmapi:${LLM_PORT} (/llm, /v1)`);
});

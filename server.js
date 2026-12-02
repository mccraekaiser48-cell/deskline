// One process, one port: serves the web client and bridges its WebSocket to the
// local VNC server. No external tunnel or reverse proxy is involved.
const http = require('http');
const fs = require('fs');
const path = require('path');
const net = require('net');
const { WebSocketServer } = require('ws');

const PORT = Number(process.env.PORT || 3011);
const VNC_HOST = process.env.VNC_HOST || '127.0.0.1';
const VNC_PORT = Number(process.env.VNC_PORT || 5900);
// `docs/` is both the published page and the page this server serves, so there is only
// ever one copy of the client to edit.
const ROOT = path.join(__dirname, 'docs');

const MIME = {
  '.html': 'text/html; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.svg': 'image/svg+xml',
  '.png': 'image/png',
  '.ico': 'image/x-icon',
  '.woff2': 'font/woff2',
  '.map': 'application/json; charset=utf-8',
};

const server = http.createServer((req, res) => {
  let rel = decodeURIComponent((req.url || '/').split('?')[0]);
  if (rel === '/') rel = '/index.html';
  if (rel === '/healthz') {
    // Readable from a page served elsewhere (e.g. GitHub Pages pointing at this bridge).
    res.writeHead(200, {
      'content-type': 'text/plain',
      'access-control-allow-origin': '*',
      'cache-control': 'no-store',
      'x-deskline': '1',
    });
    return res.end('ok\n');
  }
  const file = path.join(ROOT, path.normalize(rel));
  if (!file.startsWith(ROOT)) {
    res.writeHead(403, { 'content-type': 'text/plain' });
    return res.end('forbidden\n');
  }
  fs.readFile(file, (err, data) => {
    if (err) {
      res.writeHead(404, { 'content-type': 'text/plain' });
      return res.end('not found\n');
    }
    res.writeHead(200, {
      'content-type': MIME[path.extname(file).toLowerCase()] || 'application/octet-stream',
      'cache-control': 'no-cache',
      // Lets the page recognise its own origin as a Deskline bridge with a HEAD request, so
      // the check leaves no 404 in the console of a page hosted somewhere else.
      'x-deskline': '1',
      'access-control-expose-headers': 'x-deskline',
    });
    res.end(data);
  });
});

const wss = new WebSocketServer({ noServer: true });

server.on('upgrade', (req, socket, head) => {
  if (!(req.url || '').startsWith('/websockify')) {
    socket.destroy();
    return;
  }
  wss.handleUpgrade(req, socket, head, (ws) => {
    const tcp = net.connect(VNC_PORT, VNC_HOST);
    let closed = false;
    const shutdown = () => {
      if (closed) return;
      closed = true;
      try { tcp.destroy(); } catch (_) {}
      try { ws.close(); } catch (_) {}
    };
    tcp.setNoDelay(true);
    tcp.on('connect', () => ws.send(JSON.stringify({ type: 'ready' })));
    tcp.on('data', (chunk) => {
      if (ws.readyState === ws.OPEN) ws.send(chunk, { binary: true });
    });
    ws.on('message', (msg, isBinary) => {
      // The first text frame is our own handshake marker, not RFB data.
      if (!isBinary && msg.toString() === '{"type":"ready"}') return;
      tcp.write(msg);
    });
    tcp.on('error', shutdown);
    tcp.on('close', shutdown);
    ws.on('close', shutdown);
    ws.on('error', shutdown);
  });
});

server.listen(PORT, '0.0.0.0', () => {
  console.log(`deskline listening on 0.0.0.0:${PORT} -> vnc ${VNC_HOST}:${VNC_PORT}`);
});

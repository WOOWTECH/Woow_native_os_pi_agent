// Stand-in for `tailscale serve --https=30141 http://127.0.0.1:30141`, run as root (as Tailscale's extension is):
// listens on TSIP:30141 (127.0.0.2), terminates TLS only for the SNI name TSN (no SNI / other names: handshake fails,
// like tailscale's "no SNI ServerName"), and forwards to 127.0.0.1:30141 keeping the Host the client sent and adding
// X-Forwarded-For / X-Forwarded-Proto: https (ipn/ipnlocal/serve.go addProxyForwardedHeaders).
import https from 'node:https'; import http from 'node:http'; import fs from 'node:fs'; import tls from 'node:tls';
const [ip, port, name, key, cert, target, log] = process.argv.slice(2);
const ctx = tls.createSecureContext({ key: fs.readFileSync(key), cert: fs.readFileSync(cert) });
const say = (m) => fs.appendFileSync(log, `${new Date().toISOString()} ${m}\n`);
const srv = https.createServer({ SNICallback: (sn, cb) => sn === name ? cb(null, ctx) : cb(new Error(`no serve for SNI ${sn}`)),
  key: fs.readFileSync(key), cert: fs.readFileSync(cert) }, (req, res) => {
  if (req.socket.servername !== name) { res.writeHead(502); res.end('no SNI ServerName\n'); return; }
  const h = { ...req.headers, 'x-forwarded-for': req.socket.remoteAddress.replace(/^::ffff:/, ''), 'x-forwarded-proto': 'https' };
  const up = http.request({ host: '127.0.0.1', port: Number(target), method: req.method, path: req.url, headers: h }, (r) => {
    say(`${req.method} ${req.url} Host=${req.headers.host} -> ${r.statusCode}`);
    res.writeHead(r.statusCode, r.headers); r.pipe(res);
  });
  up.on('error', (e) => { say(`${req.method} ${req.url} Host=${req.headers.host} -> 502 ${e.code}`); res.writeHead(502); res.end(); });
  req.pipe(up);
});
srv.on('tlsClientError', (e) => say(`tls error: ${e.message}`));
srv.listen(Number(port), ip, () => say(`listening on ${ip}:${port} for SNI ${name} -> 127.0.0.1:${target}`));

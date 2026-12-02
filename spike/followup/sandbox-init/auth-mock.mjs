// Spike throwaway (follow-up task 1.2): a fake Anthropic API on one 127.0.0.1 port. It logs ONLY: request number, method, path (no query),
// and whether an Authorization / x-api-key header arrived (present|absent). Never a header value, never a body. Answers every request with 401.
// A mock shows what reaches the network from the CLI under the sandbox, not whether the provider accepts a credential.
// Usage: node auth-mock.mjs <port> <log-file>
import http from 'node:http';
import fs from 'node:fs';
const [port, log] = [Number(process.argv[2]), process.argv[3]];
let n = 0;
http.createServer((req, res) => {
  n++;
  const h = req.headers;
  fs.appendFileSync(log, JSON.stringify({ n, method: req.method, path: req.url.split('?')[0],
    authorization: h['authorization'] !== undefined ? 'present' : 'absent', 'x-api-key': h['x-api-key'] !== undefined ? 'present' : 'absent' }) + '\n');
  req.resume();
  res.writeHead(401, { 'content-type': 'application/json', 'request-id': 'req_mock' });
  res.end(JSON.stringify({ type: 'error', error: { type: 'authentication_error', message: 'mock 401' } }));
}).listen(port, '127.0.0.1', () => console.log(JSON.stringify({ listening: port })));

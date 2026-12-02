// Spike followup 1.3 throwaway: shared parts of the scripted mock models (scenario file, request log, optional private dump).
// Scenario file = JSON array of turns, one per MAIN model request, in order; after the last turn every request gets a plain text "mock-done".
//   {"text":"..."}                          a text turn
//   {"shell":"echo hi"}                     a tool call that runs this command in the CLI's own shell tool (claude: Bash; codex: the tool the request offers, `exec` in 0.171.0)
//   {"shell":"..","wait_ms":300000}         how long the shell call may run before the CLI gets a partial result (claude: the Bash `timeout`, unset = the CLI's default;
//                                           codex: default 120000, polled in steps of 30 s). run-mock.sh --timeout must be larger.
//   {"shell":"id","expect":"uid="}          same, and the tool-result text in the NEXT request is checked for this substring; only a boolean goes to the log (`expect_ok`), never the text.
//                                           (The echoed command is not searched: it is part of the history, so a command whose output equals its text proves nothing.)
//   {"call":{"name":"..","args":{..}}}      a raw tool call (name and args exactly as the API shape wants them)
//   {"status":429,"retry_after":2}          an HTTP error with the API's own error body
//   {"truncated":true}                      a stream that ends without a finish event
//   {"hang":true}                           the request is never answered (timeout class)
//   optional "delay_ms":N on any turn       the reply starts after N ms
// Env MOCK_DUMP=<dir>: request body n is written to <dir>/req-<n>.bin (mode 0600). The dir is a private scratch dir OUTSIDE the repository: bodies hold the prompt and anything the tool shell printed.
// Log: one JSON line per request on stdout: n, method, path (no query), bytes, `auth` (only the SCHEME of the credential header: bearer / basic / x-api-key / other / none; never its value), a few shape fields
// (model, stream, counts, size of the last tool result), reply kind. Never bodies or other headers.
import fs from 'node:fs';
import http from 'node:http';

export function parseArgs(argv) {
  const port = Number(argv[2]); const spec = argv[3] || 'status:500';
  if (!Number.isInteger(port) || port < 1 || port > 65535) { console.error('usage: node <mock>.mjs <port> <scenario.json | status:<http code>>'); process.exit(2); }
  const fixedStatus = /^status:\d{3}$/.test(spec) ? Number(spec.slice(7)) : null;
  const turns = fixedStatus ? null : JSON.parse(fs.readFileSync(spec, 'utf8'));
  return { port, spec, fixedStatus, turns };
}

export function dumpBody(n, body) {
  if (!process.env.MOCK_DUMP) return;
  fs.writeFileSync(`${process.env.MOCK_DUMP}/req-${n}.bin`, body, { mode: 0o600 });
}

// makeServer(config, describe): config is parseArgs' result; describe({req, url, json}) is called once per request and returns {isMain, meta, resultText, side(res), reply(res, turn)}.
// Main requests consume a scenario turn and are answered with reply(); side requests (isMain false) are answered with side() and consume none.
export function makeServer({ port, spec, fixedStatus, turns }, describe) {
  let n = 0; let main = 0; let pendingExpect = null;
  const server = http.createServer((req, res) => {
    const chunks = []; req.on('data', (c) => chunks.push(c));
    req.on('end', () => {
      n++; const body = Buffer.concat(chunks); dumpBody(n, body);
      const u = new URL(req.url, 'http://x'); let json = null;
      try { json = body.length ? JSON.parse(body.toString('utf8')) : null; } catch { /* not JSON */ }
      const d = describe({ req, url: u, json });   // {isMain, meta, resultText, side(res), reply(res, turn)}
      // Which credential scheme arrived, never its value: this is the only thing taken from the headers.
      const scheme = String(req.headers.authorization || '').split(' ')[0].toLowerCase();   // only a KNOWN scheme word is logged; a raw token without scheme would be its own first word
      const auth = req.headers.authorization ? (['bearer', 'basic'].includes(scheme) ? scheme : 'other') : req.headers['x-api-key'] ? 'x-api-key' : 'none';
      const line = { n, method: req.method, path: u.pathname, bytes: body.length, auth, ...d.meta };
      if (!d.isMain) { console.log(JSON.stringify({ ...line, reply: 'side' })); return d.side(res); }
      if (pendingExpect !== null) { line.expect_ok = (d.resultText || '').includes(pendingExpect); pendingExpect = null; }   // looked up ONLY in the tool-result text, never in the echoed command
      const t = fixedStatus ? { status: fixedStatus } : (turns[main] || { text: 'mock-done' }); main++;
      if (t.expect) pendingExpect = t.expect;
      const kind = t.hang ? 'hang' : t.status ? `status:${t.status}` : t.truncated ? 'truncated' : t.shell || t.call ? 'tool_call' : 'text';
      console.log(JSON.stringify({ ...line, turn: main, reply: kind }));
      if (t.hang) return;
      const go = () => d.reply(res, t);
      t.delay_ms ? setTimeout(go, t.delay_ms) : go();
    });
  });
  // E11-style probes: a proxy CONNECT is answered 200 and dropped after 3 s, so the mock can double as a gateway port. Logged, never tunnelled.
  server.on('connect', (req, sock) => {
    console.log(JSON.stringify({ ev: 'connect', target: req.url })); sock.on('error', () => {});
    sock.write('HTTP/1.1 200 Connection Established\r\n\r\n'); setTimeout(() => sock.destroy(), 3000);
  });
  server.listen(port, '127.0.0.1', () => console.log(JSON.stringify({ listening: port, spec: spec.split('/').pop() })));   // basename only: no local path in logs
  return server;
}

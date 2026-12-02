// Spike followup 1.3 throwaway: a scripted fake OpenAI Responses API on 127.0.0.1 for `codex exec`
// (model_providers.<id>.base_url = http://127.0.0.1:<port>/v1, wire_api = "responses", test-only).
// Usage: node mock-responses.mjs <port> <scenario.json | status:<http code>>   (scenario format and log: see common.mjs)
import { parseArgs, makeServer } from './common.mjs';
const cfg = parseArgs(process.argv);
const sse = (res, data) => res.write(`event: ${data.type}\ndata: ${JSON.stringify(data)}\n\n`);
let seq = 0;

// The shell tool differs by codex version and model catalog entry; the mock reads the tool list of the request and adapts:
//   `exec` (custom tool, "code mode": raw JavaScript that calls tools.exec_command; seen with codex-cli 0.171.0 and model gpt-5.6-luna)
//   `shell_command` (string command), `exec_command` (PTY), `shell` (argv array, older versions).
// Tools may sit in `tools` or inside an `additional_tools` input item (a namespace holds more tools).
function toolNames(json) {
  const out = []; const walk = (o) => { if (Array.isArray(o)) o.forEach(walk); else if (o && typeof o === 'object') { if (o.name && o.type !== 'function_call') out.push(o.name); walk(o.tools); } };
  walk(json?.tools); (json?.input || []).filter((i) => i.type === 'additional_tools').forEach((i) => walk(i.tools));
  return out;
}
// `exec_command` yields after at most 30 s (the range in its own description) and hands back a `session_id` while the command is still running,
// so the script polls with an empty `write_stdin` until the command ends or `wait_ms` is over. The pragma keeps the outer `exec` cell from yielding first.
function codeModeScript(command, waitMs) {
  const step = Math.min(30000, waitMs);
  return [`// @exec: {"yield_time_ms": ${waitMs + 15000}}`,
    `const end = Date.now() + ${waitMs};`,
    `let r = await tools.exec_command({ cmd: ${JSON.stringify(command)}, yield_time_ms: ${step} });`,
    `let output = r.output;`,
    `while (r.session_id !== undefined && Date.now() < end) { r = await tools.write_stdin({ session_id: r.session_id, chars: "", yield_time_ms: ${step} }); output += r.output; }`,
    `text(JSON.stringify({ ...r, output }));`].join('\n');
}
function shellCall(names, command, waitMs) {
  if (names.includes('exec')) return { kind: 'custom', name: 'exec', input: codeModeScript(command, waitMs) };
  if (names.includes('shell_command')) return { name: 'shell_command', args: { command, login: false, timeout_ms: waitMs } };
  if (names.includes('exec_command')) return { name: 'exec_command', args: { cmd: command, yield_time_ms: Math.min(30000, waitMs) } };   // no polling in this untested branch
  return { name: 'shell', args: { command: ['bash', '-c', command], timeout_ms: waitMs } };
}

function reply(res, t, names) {
  if (t.status) {
    const h = { 'content-type': 'application/json', 'x-request-id': 'req_mock' };
    if (t.retry_after) h['retry-after'] = String(t.retry_after);
    res.writeHead(t.status, h);
    const err = t.error_type || ({ 429: 'rate_limit_exceeded', 401: 'invalid_api_key', 500: 'server_error', 503: 'server_error', 400: 'invalid_request_error' }[t.status] || 'server_error');
    return res.end(JSON.stringify({ error: { message: `mock ${t.status}`, type: err, code: err } }));
  }
  const id = `resp_mock${++seq}`;
  res.writeHead(200, { 'content-type': 'text/event-stream', 'cache-control': 'no-cache', 'x-request-id': 'req_mock' });
  sse(res, { type: 'response.created', response: { id, object: 'response', status: 'in_progress' } });
  if (t.truncated) { sse(res, { type: 'response.output_text.delta', item_id: 'msg_mock', output_index: 0, content_index: 0, delta: 'partial answer ' }); return res.end(); }   // stream closes before response.completed
  const call = t.shell !== undefined ? shellCall(names, t.shell, t.wait_ms || 120000) : t.call;
  const item = call && call.kind === 'custom'
    ? { type: 'custom_tool_call', id: `ctc_mock${seq}`, call_id: `call_mock${seq}`, name: call.name, input: call.input }
    : call
    ? { type: 'function_call', id: `fc_mock${seq}`, call_id: `call_mock${seq}`, name: call.name, arguments: JSON.stringify(call.args || {}) }
    : { type: 'message', id: `msg_mock${seq}`, role: 'assistant', content: [{ type: 'output_text', text: t.text, annotations: [] }] };
  sse(res, { type: 'response.output_item.added', output_index: 0, item: call ? item : { ...item, content: [] } });
  sse(res, { type: 'response.output_item.done', output_index: 0, item });
  sse(res, { type: 'response.completed', response: { id, object: 'response', status: 'completed', output: [item], usage: { input_tokens: 11, input_tokens_details: { cached_tokens: 0 }, output_tokens: 3, output_tokens_details: { reasoning_tokens: 0 }, total_tokens: 14 } } });
  res.end();
}

makeServer(cfg, ({ url, json, req }) => {
  const isMain = req.method === 'POST' && url.pathname.endsWith('/responses') && !!json;
  const input = Array.isArray(json?.input) ? json.input : [];
  const outs = input.filter((i) => i.type === 'function_call_output' || i.type === 'custom_tool_call_output');
  const last = outs[outs.length - 1];
  const resultText = last ? (typeof last.output === 'string' ? last.output : JSON.stringify(last.output)) : '';
  const names = toolNames(json);
  const meta = json ? { model: json.model, stream: !!json.stream, tools: names.length, input_items: input.length, tool_results: outs.length, ...(last ? { last_result_bytes: resultText.length } : {}) } : {};
  return {
    isMain, meta: isMain ? meta : {}, resultText,
    side: (res) => { res.writeHead(404, { 'content-type': 'application/json' }); res.end('{"error":{"message":"mock 404","type":"not_found"}}'); },
    reply: (res, t) => reply(res, t, names),
  };
});

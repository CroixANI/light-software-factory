// Spike followup 1.3 throwaway: a scripted fake Anthropic messages API on 127.0.0.1 for `claude -p` (ANTHROPIC_BASE_URL=http://127.0.0.1:<port>, test-only).
// Usage: node mock-anthropic.mjs <port> <scenario.json | status:<http code>>   (scenario format and log: see common.mjs)
import { parseArgs, makeServer } from './common.mjs';
const cfg = parseArgs(process.argv);
const types = { 429: 'rate_limit_error', 529: 'overloaded_error', 401: 'authentication_error', 403: 'permission_error', 404: 'not_found_error', 500: 'api_error', 400: 'invalid_request_error' };
const sse = (res, ev, data) => res.write(`event: ${ev}\ndata: ${JSON.stringify(data)}\n\n`);
let toolSeq = 0;

function blocksOf(t) {   // the content blocks one scripted turn produces
  if (t.truncated) return [{ type: 'text', text: 'partial answer ' }];
  const call = t.shell !== undefined ? { name: 'Bash', args: { command: t.shell, description: 'mock command', ...(t.wait_ms ? { timeout: t.wait_ms } : {}) } } : t.call;
  if (call) return [{ type: 'tool_use', id: `toolu_mock${++toolSeq}`, name: call.name, input: call.args || {} }];
  return [{ type: 'text', text: t.text }];
}

function reply(res, t, wantStream, model) {
  if (t.status) {
    const h = { 'content-type': 'application/json', 'request-id': 'req_mock' };
    if (t.retry_after) h['retry-after'] = String(t.retry_after);
    res.writeHead(t.status, h);
    return res.end(JSON.stringify({ type: 'error', error: { type: types[t.status] || 'api_error', message: `mock ${t.status}` } }));
  }
  const blocks = blocksOf(t); const stop = blocks[0].type === 'tool_use' ? 'tool_use' : 'end_turn';
  const msg = { id: 'msg_mock', type: 'message', role: 'assistant', model, content: [], stop_reason: null, stop_sequence: null, usage: { input_tokens: 11, output_tokens: 1 } };
  if (!wantStream) {
    res.writeHead(200, { 'content-type': 'application/json', 'request-id': 'req_mock' });
    return res.end(JSON.stringify({ ...msg, content: blocks.map((b) => (b.type === 'tool_use' ? b : { ...b })), stop_reason: stop, usage: { input_tokens: 11, output_tokens: 3 } }));
  }
  res.writeHead(200, { 'content-type': 'text/event-stream', 'cache-control': 'no-cache', 'request-id': 'req_mock' });
  sse(res, 'message_start', { type: 'message_start', message: msg });
  blocks.forEach((b, i) => {
    if (b.type === 'tool_use') {
      sse(res, 'content_block_start', { type: 'content_block_start', index: i, content_block: { type: 'tool_use', id: b.id, name: b.name, input: {} } });
      sse(res, 'content_block_delta', { type: 'content_block_delta', index: i, delta: { type: 'input_json_delta', partial_json: JSON.stringify(b.input) } });
    } else {
      sse(res, 'content_block_start', { type: 'content_block_start', index: i, content_block: { type: 'text', text: '' } });
      sse(res, 'content_block_delta', { type: 'content_block_delta', index: i, delta: { type: 'text_delta', text: b.text } });
    }
    sse(res, 'content_block_stop', { type: 'content_block_stop', index: i });
  });
  if (t.truncated) return res.end();   // stream stops with no message_delta / message_stop
  sse(res, 'message_delta', { type: 'message_delta', delta: { stop_reason: stop, stop_sequence: null }, usage: { output_tokens: 3 } });
  sse(res, 'message_stop', { type: 'message_stop' });
  res.end();
}

makeServer(cfg, ({ url, json, req }) => {
  const isMain = req.method === 'POST' && url.pathname === '/v1/messages' && json && Array.isArray(json.tools) && json.tools.length > 0 && json.max_tokens > 1;
  const msgs = Array.isArray(json?.messages) ? json.messages : [];
  const results = msgs.flatMap((m) => (Array.isArray(m.content) ? m.content : [])).filter((b) => b.type === 'tool_result');
  const last = results[results.length - 1];   // result of the call just made (the history keeps older ones)
  const resultText = last ? (typeof last.content === 'string' ? last.content : JSON.stringify(last.content)) : '';
  const meta = json ? { model: json.model, stream: !!json.stream, tools: (json.tools || []).length, messages: msgs.length, tool_results: results.length, ...(last ? { last_result_bytes: resultText.length, last_result_is_error: !!last.is_error } : {}), max_tokens: json.max_tokens } : {};
  const model = json?.model || 'mock-model';
  return {
    isMain, meta, resultText,
    side: (res) => {   // side requests (title, quota probe, count_tokens...) get a tiny valid answer and do not consume a scenario turn
      if (url.pathname.endsWith('/count_tokens')) { res.writeHead(200, { 'content-type': 'application/json' }); return res.end('{"input_tokens":10}'); }
      if (url.pathname === '/v1/messages' && req.method === 'POST') return reply(res, { text: 'mock' }, !!json?.stream, model);
      res.writeHead(404, { 'content-type': 'application/json' }); res.end(JSON.stringify({ type: 'error', error: { type: 'not_found_error', message: 'mock 404' } }));
    },
    reply: (res, t) => reply(res, t, !!json?.stream, model),
  };
});

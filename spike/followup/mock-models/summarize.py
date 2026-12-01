# Spike followup 1.3 throwaway: one content-free summary line per run. Usage: python3 -I summarize.py <claude|codex> <cli stdout> <mock log> <rc>
# Takes only fixed fields from the CLI's output (no prompts, no request bodies); free text is cut to 90 characters and local paths are replaced.
import json, re, sys
cli, outp, logp, rc = sys.argv[1:5]
def clean(x, n=90, names=False):
    x = re.sub(r'/(Users|private|var|tmp|Volumes|opt|home|Applications|Library|System|usr)/[^\s"\']*', '<path>', str(x))
    if names: x = re.sub(r'\([^)]*\)', '(<name>)', x)   # hides the user and group names that `id` prints
    return x.replace('\n', '\\n')[:n]
def rle(xs):   # ['a','a','b'] -> ['a x2','b']
    out = []
    for x in xs:
        if out and out[-1][0] == x: out[-1][1] += 1
        else: out.append([x, 1])
    return [f'{a} x{c}' if c > 1 else a for a, c in out]
out = [l for l in open(outp, errors='replace').read().splitlines() if l.startswith('{')]
log = [json.loads(l) for l in open(logp) if l.startswith('{')]
reqs = [r for r in log if 'n' in r]
d = {'cli': cli, 'rc': int(rc), 'requests': len(reqs), 'main': rle([r.get('reply') for r in reqs if r.get('reply') != 'side']), 'side': sum(1 for r in reqs if r.get('reply') == 'side'),
     'connects': sum(1 for r in log if r.get('ev') == 'connect'), 'auth': sorted({r['auth'] for r in reqs}), 'expect_ok': [r['expect_ok'] for r in reqs if 'expect_ok' in r], 'last_result_bytes': [r['last_result_bytes'] for r in reqs if 'last_result_bytes' in r],
     'connect_targets': sorted({r['target'] for r in log if r.get('ev') == 'connect'})}
if cli == 'claude' and out:
    j = json.loads(next((l for l in reversed(out) if '"is_error"' in l), out[-1])); d['cli_result'] = {k: j.get(k) for k in ('is_error', 'api_error_status', 'terminal_reason', 'num_turns')}; d['cli_result']['result'] = clean(j.get('result'))
elif cli == 'codex':
    ev = [json.loads(l) for l in out]; d['events'] = rle([e.get('type') for e in ev])
    d['commands'] = [{'status': e['item'].get('status'), 'exit_code': e['item'].get('exit_code'), 'output': clean(e['item'].get('aggregated_output', ''), 60, names=True)} for e in ev if e.get('type') == 'item.completed' and e['item'].get('type') == 'command_execution']
    d['errors'] = rle([clean(e.get('message') or (e.get('error') or {}).get('message'), 110) for e in ev if e.get('type') in ('error', 'turn.failed')])
print(json.dumps(d))

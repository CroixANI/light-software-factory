# Spike followup 1.3 throwaway: write a FABRICATED codex auth.json (JWT-shaped dummy tokens, signature junk, expiry far in the future).
# Nothing here is a real credential and nothing is copied from the owner's login. Usage: python3 -I make-dummy-auth.py <dest>
import base64, json, os, sys, time
def b64(o): return base64.urlsafe_b64encode(json.dumps(o).encode()).rstrip(b'=').decode()
def jwt(claims): return '.'.join([b64({'alg': 'none', 'typ': 'JWT'}), b64(claims), 'DUMMYSIGNATURE'])
now = int(time.time())
doc = {'OPENAI_API_KEY': None,
       'tokens': {'id_token': jwt({'iat': now, 'exp': now + 3600 * 24 * 10, 'sub': 'dummy', 'email': 'dummy@example.invalid',
                                   'https://api.openai.com/auth': {'chatgpt_plan_type': 'plus', 'chatgpt_account_id': 'dummy-account'}}),
                  'access_token': jwt({'iat': now, 'exp': now + 3600 * 24 * 10, 'sub': 'dummy'}),
                  'refresh_token': 'rt_DUMMY_for_spike_not_a_real_token', 'account_id': 'dummy-account'},
       'last_refresh': time.strftime('%Y-%m-%dT%H:%M:%S.000Z', time.gmtime(now))}
dest = sys.argv[1]
if os.path.exists(dest): os.unlink(dest)
fd = os.open(dest, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
with os.fdopen(fd, 'w') as f: json.dump(doc, f)

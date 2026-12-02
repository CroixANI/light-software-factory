#!/bin/bash
# Spike throwaway (follow-up task 1.2): the claude fd 3 route (CLAUDE_CODE_OAUTH_TOKEN_FILE_DESCRIPTOR=3, token on a PIPE) through
# the sbinit launcher vs /usr/bin/sandbox-exec, against auth-mock.mjs (logs only whether an Authorization header arrived).
# The token is a DUMMY generated here (random text, never a credential); it lives in git-ignored spike/work/ and is not printed.
# Runs: A = pipe via sandbox-exec, B = pipe via sbinit; controls: C = no token, D = a dummy ANTHROPIC_API_KEY instead (x-api-key route: the Authorization header must be absent), E = regular-file fd 3 (not a pipe) via sbinit.
# Self-test of the mock first: curl without / with an Authorization header.
# Usage: claude-fd3.sh        Output: one line per run (exit code, mock log summary) on stdout; raw log in spike/work/si-claude/
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd -P)"; spike="$(cd "$here/../.." && pwd -P)"
[[ "$spike" =~ ^[A-Za-z0-9._/-]+$ ]] || { echo "refusing a checkout path with characters outside A-Za-z0-9._/- (it goes into sed)" >&2; exit 2; }
sbinit="$("$here/build.sh")"; W="$spike/work/si-claude"; rm -rf "${W:?}"; mkdir -p "$W"; chmod 700 "$W"; W="$(cd "$W" && pwd -P)"
command -v claude >/dev/null || { echo "claude not installed" >&2; exit 2; }   # lookup only: the claude binary is never executed outside the profile
printf 'dummy-%s\n' "$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')" > "$W/dummy-token"; chmod 600 "$W/dummy-token"
PORT=8931
# copies of the archived launcher: `here` fixed to spike/claude, the sandbox binary swapped; the original is not modified
mk() { sed -e "s#^here=\"\$(cd \"\$(dirname \"\$0\")\" \&\& pwd)\"#here=\"$spike/claude\"#" -e "s#/usr/bin/sandbox-exec#$1#" "$spike/claude/run-claude.sh" > "$W/$2"; chmod 700 "$W/$2"; grep -q "here=\"$spike/claude\"" "$W/$2" && grep -q "$1" "$W/$2" || { echo "swap failed" >&2; exit 2; }; }
mk /usr/bin/sandbox-exec run-exec.sh; mk "$sbinit" run-init.sh
# the version, like every other claude start here, runs under base.sb + claude.sb with an empty Step HOME and no token (design.md decisions 6 and 7)
vstep="$("$spike/harness/build-step-folder.sh" version "$W")"; vstep="$(cd "$vstep" && pwd -P)"
ver="$(perl -e 'alarm 60; exec @ARGV' "$W/run-exec.sh" --step "$vstep" --port "$PORT" --no-token -- --version </dev/null 2>"$W/err-version.txt" | head -1)"
[ -n "$ver" ] || { echo "claude --version under the profile gave no output (see spike/work/si-claude/err-version.txt)" >&2; exit 2; }
echo "claude $ver (read under the profile, empty HOME)"; sw_vers -productVersion
sed 's#exec 3< <(cat "$tokf")#exec 3< "$tokf"#' "$W/run-init.sh" > "$W/run-init-regfile.sh"; chmod 700 "$W/run-init-regfile.sh"; grep -q 'exec 3< "$tokf"' "$W/run-init-regfile.sh" || { echo "regfile variant failed" >&2; exit 2; }
node "$here/auth-mock.mjs" "$PORT" "$W/mock-selftest.log" >/dev/null & mp=$!; sleep 1
curl -s -o /dev/null "http://127.0.0.1:$PORT/self" ; curl -s -o /dev/null -H "Authorization: Bearer x" "http://127.0.0.1:$PORT/self"; kill $mp; wait $mp 2>/dev/null
echo "mock self-test (curl without, then with the header): $(grep -o '"authorization":"[a-z]*"' "$W/mock-selftest.log" | tr '\n' ' ')"
run() { # label launcher extra-args...
  local label=$1 launcher=$2; shift 2
  local step; step="$("$spike/harness/build-step-folder.sh" "$label" "$W")"; step="$(cd "$step" && pwd -P)"
  : > "$W/mock-$label.log"; node "$here/auth-mock.mjs" "$PORT" "$W/mock-$label.log" >"$W/mock-$label.out" & local mp=$!; sleep 1
  grep -q listening "$W/mock-$label.out" || { echo "run $label: mock not listening (port busy?)"; kill "$mp" 2>/dev/null; return; }
  echo 'Reply with the single word ok.' | perl -e 'alarm 60; exec @ARGV' "$W/$launcher" --step "$step" --port "$PORT" --token-file "$W/dummy-token" \
    --env "ANTHROPIC_BASE_URL=http://127.0.0.1:$PORT" --env CLAUDE_CODE_MAX_RETRIES=1 --env API_TIMEOUT_MS=10000 "$@" -- -p --output-format json --model haiku --setting-sources "" >"$W/out-$label.json" 2>"$W/err-$label.txt"
  local rc=$?; kill "$mp" 2>/dev/null; wait "$mp" 2>/dev/null
  echo "run $label: exit=$rc; mock requests=$(wc -l < "$W/mock-$label.log" | tr -d ' '); authorization header: present=$(grep -c '"authorization":"present"' "$W/mock-$label.log") absent=$(grep -c '"authorization":"absent"' "$W/mock-$label.log"); x-api-key present=$(grep -c '"x-api-key":"present"' "$W/mock-$label.log"); cli says: $(python3 -c "import json,sys; d=json.load(open(sys.argv[1])); print(d.get('api_error_status'), '|', str(d.get('result'))[:60])" "$W/out-$label.json" 2>&1); paths=$(grep -o '"path":"[^"]*"' "$W/mock-$label.log" | sort | uniq -c | tr -s ' ' | tr '\n' ';')"
}
run A-pipe-exec run-exec.sh
run B-pipe-init run-init.sh
run C-notoken-init run-init.sh --no-token
run D-apikey-init run-init.sh --no-token --env ANTHROPIC_API_KEY=dummy-api-key-not-real
run E-regfile-init run-init-regfile.sh

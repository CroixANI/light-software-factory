#!/bin/bash
# Spike followup 1.3 throwaway: one scripted run of a REAL provider CLI against a scripted mock, under the spike's builder profile.
# Builds a fresh Step folder (spike/work, git-ignored), starts the mock on <port>, runs the CLI through spike/<cli>/run-<cli>.sh with
# --extra-sb spike/harness/sandbox/builder.sb (the builder shape: shell + repo/ write) and a DUMMY credential, prints the CLI's exit code and
# the mock's per-request log (no bodies, no headers), stops the mock. Nothing in the output is a credential.
# Usage: run-mock.sh --cli claude|codex --scenario <file|status:N> [--port P] [--extra-sb F]... [--env K=V]... [--dump DIR] [--timeout S] [--keep] [--summary] [--prompt TEXT]
#   --summary  print one content-free JSON line instead of the raw head of the outputs.
#   --dump DIR  request bodies go to DIR/<run id>/ (files mode 0600), which must be OUTSIDE the repository.   --keep  leave the Step folder in place.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; spike="$here/../.."; repo="$(cd "$spike/.." && pwd -P)"
cli=; scen=; port=8941; extra=(); envx=(); dump=; tmo=60; keep=0; summary=0; prompt="Run the scripted command."
while [ $# -gt 0 ]; do case "$1" in
  --cli) cli=$2; shift 2;; --scenario) scen=$2; shift 2;; --port) port=$2; shift 2;; --extra-sb) [ -f "$2" ] || { echo "no such file: $2" >&2; exit 2; }; extra+=("$(cd "$(dirname "$2")" && pwd -P)/$(basename "$2")"); shift 2;;
  --summary) summary=1; shift;; --env) envx+=("$2"); shift 2;; --dump) dump=$2; shift 2;; --timeout) tmo=$2; shift 2;; --keep) keep=1; shift;; --prompt) prompt=$2; shift 2;;
  *) echo "bad arg $1" >&2; exit 2;; esac; done
case "$cli" in claude|codex) ;; *) echo "need --cli claude|codex" >&2; exit 2;; esac
[[ "$port" =~ ^[0-9]{1,5}$ ]] && [[ "$tmo" =~ ^[0-9]+$ ]] || { echo "bad --port or --timeout" >&2; exit 2; }
case "$scen" in status:[0-9][0-9][0-9]) ;; *) [ -f "$scen" ] || { echo "no scenario file: $scen" >&2; exit 2; }; scen="$(cd "$(dirname "$scen")" && pwd -P)/$(basename "$scen")";; esac
id="m48-$cli-$$"
if [ -n "$dump" ]; then   # one subdirectory per run, so runs never mix files; the check comes before anything is created
  parent="$(cd "$(dirname "$dump")" 2>/dev/null && pwd -P)" || { echo "--dump: parent directory missing" >&2; exit 2; }
  case "$parent/" in "$repo"/*) echo "refusing --dump inside the repository" >&2; exit 2;; esac
  mkdir -p "$dump"; dump="$(cd "$dump" && pwd -P)"
  case "$dump/" in "$repo"/*) echo "refusing --dump inside the repository" >&2; exit 2;; esac
  dump="$dump/$id"; mkdir -m 700 "$dump"   # only this per-run directory gets its mode set; an existing parent is left alone
fi
step="$("$spike/harness/build-step-folder.sh" "$id")"; mock_log="$spike/work/$id.mock.log"; out="$spike/work/$id.cli.out"; err="$spike/work/$id.cli.err"
mockpid=
cleanup() { [ -n "$mockpid" ] && { kill "$mockpid" 2>/dev/null; wait "$mockpid" 2>/dev/null; } || true; [ "$keep" = 1 ] || rm -rf "$step" "$mock_log" "$out" "$err" "$spike/work/$id.tok"; }
trap cleanup EXIT
case "$cli" in claude) mock=mock-anthropic.mjs;; codex) mock=mock-responses.mjs;; esac
MOCK_DUMP="$dump" node "$here/$mock" "$port" "$scen" > "$mock_log" 2>&1 & mockpid=$!
for _ in 1 2 3 4 5 6 7 8 9 10; do grep -q listening "$mock_log" 2>/dev/null && break; sleep 0.3; done
grep -q listening "$mock_log" 2>/dev/null || { echo "mock did not start (port busy or bad scenario?)" >&2; sed 's#/[^ ]*/##g' "$mock_log" | head -3 >&2; exit 3; }
xsb=(--extra-sb "$spike/harness/sandbox/builder.sb"); for f in ${extra[@]+"${extra[@]}"}; do xsb+=(--extra-sb "$f"); done
envargs=(); for e in ${envx[@]+"${envx[@]}"}; do envargs+=(--env "$e"); done
base="http://127.0.0.1:$port"
case "$cli" in
claude)   # dummy token on fd 3 (a pipe), the delivery route of the spike; the CLI talks to the mock through ANTHROPIC_BASE_URL (test-only)
  printf 'dummy-spike-token' > "$spike/work/$id.tok"; chmod 600 "$spike/work/$id.tok"   # deliberately not shaped like a provider token, so no secret scanner can mistake it
  cmd=("$spike/claude/run-claude.sh" --step "$step" --port "$port" --token-file "$spike/work/$id.tok" "${xsb[@]}" --env "ANTHROPIC_BASE_URL=$base" --env CLAUDE_CODE_MAX_RETRIES=1 --env API_TIMEOUT_MS=15000 ${envargs[@]+"${envargs[@]}"}
       -- -p --output-format json --permission-mode bypassPermissions --setting-sources "");;
codex)    # fabricated auth.json (JWT-shaped dummies) in the Step's CODEX_HOME; the provider base URL points at the mock
  mkdir -p "$step/home/.codex"; python3 -I "$here/make-dummy-auth.py" "$step/home/.codex/auth.json"
  cmd=("$spike/codex/run-codex.sh" --step "$step" --port "$port" --mach com.apple.system.opendirectoryd.libinfo --env CODEX_CA_CERTIFICATE=/private/etc/ssl/cert.pem "${xsb[@]}" ${envargs[@]+"${envargs[@]}"}
       -- exec --json --skip-git-repo-check -s danger-full-access -c 'approval_policy="never"' -m gpt-5.6-luna -c model_reasoning_effort=low
       --disable plugins --disable remote_plugin --disable apps --disable in_app_updates -c analytics.enabled=false
       -c 'model_provider="mock"' -c "model_providers.mock={name=\"mock\",base_url=\"$base/v1\",wire_api=\"responses\",supports_websockets=false,requires_openai_auth=true}");;
esac
set +e
( cd "$step/repo" && echo "$prompt" | perl -e 'alarm shift; exec @ARGV' "$tmo" "${cmd[@]}" > "$out" 2> "$err" ); rc=$?
set -e; sleep 0.3
if [ "$summary" = 1 ]; then python3 -I "$here/summarize.py" "$cli" "$out" "$mock_log" "$rc"; exit 0; fi
echo "cli=$cli rc=$rc"; echo "--- cli stdout (first 600 bytes; raw, for the terminal only: it can hold user names; do not paste into findings, use --summary)"; head -c 600 "$out" | sed "s#$step#<step>#g; s#$repo#<repo>#g; s#$HOME#<home>#g"; echo
echo "--- cli stderr (first 300 bytes)"; head -c 300 "$err" | sed "s#$step#<step>#g; s#$repo#<repo>#g; s#$HOME#<home>#g"; echo
echo "--- mock log"; sed "s#$spike/work#<work>#g" "$mock_log"

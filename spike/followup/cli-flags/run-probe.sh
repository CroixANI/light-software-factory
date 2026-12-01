#!/bin/bash
# Task 2.1 throwaway: run one provider CLI under the spike profile (base.sb + that CLI's fragment) with an empty adapter-owned HOME,
# NO credential and NO reachable gateway (the profile's only network rule points at a port nothing listens on), so no model call is possible.
# Usage: run-probe.sh <claude|codex|agy> <step-dir> [--mach NAME]... [--env NAME=VALUE]... -- <cli args>
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; spike="$here/../.."; sb="$spike/harness/sandbox"
cli_name="${1:?cli}"; step="${2:?step}"; shift 2
mach=(); envx=()
while [ $# -gt 0 ]; do case "$1" in
  --mach) mach+=("$2"); shift 2;;
  --env) [[ "$2" =~ ^[A-Z0-9_]+=[A-Za-z0-9._:/@-]*$ ]] || { echo "bad --env" >&2; exit 2; }; envx+=("$2"); shift 2;;
  --) shift; break;; *) echo "bad arg $1" >&2; exit 2;;
esac; done
for e in ${envx[@]+"${envx[@]}"}; do case "${e%%=*}" in HOME|PATH|TMPDIR|HTTPS_PROXY|HTTP_PROXY|ALL_PROXY|NO_PROXY) echo "--env may not override ${e%%=*}" >&2; exit 2;; esac; done
step="$(cd "$step" && pwd -P)"; port=9   # discard port: nothing listens, so even a loopback connect fails
case "$cli_name" in
  claude) frag="$spike/claude/claude.sb"; bin="$(readlink -f "$(command -v claude)")"; clidir="$(dirname "$bin")"; agy=/nonexistent
          clienv=(CLAUDE_CONFIG_DIR="$step/home/.claude" CLAUDE_CODE_TMPDIR="$step/tmp" CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1 DISABLE_TELEMETRY=1 DISABLE_ERROR_REPORTING=1 DISABLE_AUTOUPDATER=1);;
  codex)  frag="$spike/codex/codex.sb"; bin="$(readlink -f "$(command -v codex)")"; clidir="$(dirname "$bin")"; agy=/nonexistent
          clienv=(CODEX_HOME="$step/home/.codex" CODEX_CA_CERTIFICATE=/private/etc/ssl/cert.pem);;
  agy)    frag="$spike/gemini/agy.sb"; bin="$(readlink -f "$(command -v agy)")"; clidir=/nonexistent; agy="$bin"; clienv=();;
  *) echo "unknown cli" >&2; exit 2;;
esac
prof="$step/tmp/lsf-probe-$cli_name.sb"
{ cat "$sb/base.sb"
  for r in "$step" "$clidir" "$(dirname "$agy")"; do p="$(dirname "$r")"; while [ "$p" != / ]; do echo "(allow file-read-metadata (literal \"$p\"))"; p="$(dirname "$p")"; done; done | sort -u
  cat "$frag"
  for m in ${mach[@]+"${mach[@]}"}; do echo "(allow mach-lookup (global-name \"$m\"))"; done; } > "$prof"
cd "$step/repo"
exec /usr/bin/env -i PATH=/usr/bin:/bin HOME="$step/home" TMPDIR="$step/tmp" LANG=en_US.UTF-8 TERM=dumb \
  HTTPS_PROXY="http://127.0.0.1:$port" HTTP_PROXY="http://127.0.0.1:$port" ${clienv[@]+"${clienv[@]}"} ${envx[@]+"${envx[@]}"} \
  /usr/bin/sandbox-exec -f "$prof" -D "STEP=$step" -D "PORT=$port" -D "PYROOT=/nonexistent" -D "NODEROOT=/nonexistent" -D "CLIDIR=$clidir" -D "AGY=$agy" -D "TOKEN=/nonexistent" "$bin" "$@"

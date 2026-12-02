#!/bin/bash
# Spike followup 1.3 throwaway: the measurement matrix of the findings. One content-free JSON line per run (see summarize.py).
# Usage: run-matrix.sh [dump-dir]      (dump-dir: private scratch dir OUTSIDE the repository, optional)
set -u
here="$(cd "$(dirname "$0")" && pwd)"; sc="$here/scenarios"; spike="$here/../.."
dump=(); [ -n "${1:-}" ] && dump=(--dump "$1")
run() { # label cli scenario timeout [extra run-mock args...]
  local label=$1 cli=$2 scen=$3 tmo=$4; shift 4
  printf '%s ' "$label"; "$here/run-mock.sh" --cli "$cli" --scenario "$scen" --port 8951 --timeout "$tmo" --summary ${dump[@]+"${dump[@]}"} "$@" 2>&1 | tail -1
}
for cli in claude codex; do
  shsb=(--extra-sb "$spike/$cli/shell.sb")
  echo "## $cli: tool shell under the builder profile alone"
  run "$cli/builder/echo" $cli "$sc/shell-echo.json" 60
  run "$cli/builder/id" $cli "$sc/shell-id.json" 60
  if [ "$cli" = codex ]; then echo "## codex: builder + only the zsh exec rule (profiles/codex-zsh.sb)"; run "codex/builder+zsh/echo" codex "$sc/shell-echo.json" 60 --extra-sb "$here/profiles/codex-zsh.sb"; fi
  echo "## $cli: builder + the spike's $cli shell fragment (claude: /bin/echo, /usr/bin/id, /bin/cat; codex: zsh, echo, id, cat, ls, env)"
  run "$cli/builder+shell/echo" $cli "$sc/shell-echo.json" 60 "${shsb[@]}"
  run "$cli/builder+shell/id" $cli "$sc/shell-id.json" 60 "${shsb[@]}"
  run "$cli/builder+shell/denied-write" $cli "$sc/shell-denied-write.json" 60 "${shsb[@]}"
  slowsb=(); [ "$cli" = codex ] && slowsb=(--extra-sb "$here/profiles/codex-zsh.sb")
  run "$cli/builder$([ "$cli" = codex ] && echo +zsh)/slow-45s" $cli "$sc/shell-slow.json" 150 ${slowsb[@]+"${slowsb[@]}"}
  echo "## $cli: text turn, error statuses, broken stream, hang (builder profile)"
  run "$cli/text" $cli "$sc/text-only.json" 60
  run "$cli/once-429(retry then ok)" $cli "$sc/once-429.json" 90
  for s in 429 401 529 503; do run "$cli/always-$s" $cli "status:$s" 90; done
  run "$cli/truncated" $cli "$sc/truncated.json" 90
  run "$cli/hang(timeout 20s)" $cli "$sc/hang.json" 20
done

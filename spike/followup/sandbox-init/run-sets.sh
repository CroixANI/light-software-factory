#!/bin/bash
# Spike throwaway (follow-up task 1.2): run the archived S1-S2 and S3-S4 hostile-probe sets, with the role profiles
# (reviewer-readonly, builder, check-step, restore), through either /usr/bin/sandbox-exec ("exec") or ./sbinit ("init").
# The original scripts are COPIED unchanged into the git-ignored spike/work/ (the originals and their committed results are not touched);
# only the sandbox binary name inside the copied launcher is swapped (same command line), and two work-dir names are renamed so the runs do not collide.
# Usage: run-sets.sh exec|init s12|s34      Output: spike/work/si-<set>-<mode>/results (sanitised like the originals)
# Needs: macOS, python3, node >= 22 (as the originals). S3-S4 listens on ports 8911-8917 and 8920: do not run two sets at the same time.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd -P)"; spike="$(cd "$here/../.." && pwd -P)"
[[ "$spike" =~ ^[A-Za-z0-9._/-]+$ ]] || { echo "refusing a checkout path with characters outside A-Za-z0-9._/- (it goes into sed)" >&2; exit 2; }
mode="${1:?exec|init}"; set_="${2:?s12|s34}"
[[ "$mode" =~ ^(exec|init)$ && "$set_" =~ ^(s12|s34)$ ]] || { echo "usage: $0 exec|init s12|s34" >&2; exit 2; }
sbinit="$("$here/build.sh")"
[ "$mode" = init ] && swap="$sbinit" || swap=/usr/bin/sandbox-exec
src="$spike/sandbox/$([ "$set_" = s12 ] && echo s1-s2 || echo s3-s4)"; name="si-$set_-$mode"; dst="$spike/work/$name"
case "$dst" in */spike/work/si-s12-exec|*/spike/work/si-s12-init|*/spike/work/si-s34-exec|*/spike/work/si-s34-init) rm -rf "${dst:?}";; *) echo "unexpected dst" >&2; exit 2;; esac
mkdir -p "$dst"; cp -R "$src"/. "$dst"/; rm -rf "$dst/results" "$dst/results-mitigated" "$dst/profiles"
if [ "$set_" = s12 ]; then
  sed -i '' "s#work/s1-s2#work/$name-w#g" "$dst/run.sh"                  # work dir + the case pattern that guards its rm -rf
  p="$spike/work/$name-sb"; rm -rf "$p"; cp -R "$spike/harness/sandbox" "$p"
  sed -i '' "s#/usr/bin/sandbox-exec#$swap#" "$p/run-sandboxed.sh"
  SANDBOX_DIR="$p" "$dst/run.sh"
else
  sed -i '' -e "s#work/s3-s4#work/$name-w#g" -e "s#work/patched-s3s4#work/$name-sb#g" "$dst/run.sh"
  # after the profile copy is patched, point its launcher at the chosen binary (an extra line right after `SB="$PATCHED"`)
  SWAP="$swap" python3 - "$dst/run.sh" <<'PY'
import os, sys
p = sys.argv[1]; s = open(p).read(); a = 'SB="$PATCHED"\n'
assert s.count(a) == 1
open(p, "w").write(s.replace(a, a + "sed -i '' 's#/usr/bin/sandbox-exec#" + os.environ["SWAP"] + "#' \"$PATCHED/run-sandboxed.sh\"\n"))
PY
  "$dst/run.sh"
fi
grep -c "$swap" "$spike/work/$name-sb/run-sandboxed.sh" >/dev/null || { echo "launcher swap missing" >&2; exit 2; }

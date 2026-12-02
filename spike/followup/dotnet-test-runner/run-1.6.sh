#!/bin/bash
# Task 1.6 matrix: (a) in-process dotnet test runner under the builder profile without any loopback rule, (c) the builder exec list extended by
# cat ls head tail grep sort git. Part (b) (loopback rule for check Steps) is NOT run here: it is only measured if (a) fails for the sample project.
# Needs macOS, the .NET SDK 10, network once for setup.sh (public NuGet packages), the Command Line Tools for the git cases.
# Usage: run-1.6.sh   (prints PASS/FAIL, writes results/*.txt and results/summary.txt)
# The Step lives under a SHORT root (WORK_ROOT, default /private/tmp/lsf-t16): a Unix-domain socket path is limited to 104 bytes.
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; export DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_NOLOGO=1
root="${WORK_ROOT:-/private/tmp/lsf-t16}"; mkdir -p "$root"
out="$here/results"; sid="t16-$$"
step="$("$here/setup.sh" "$sid" "$root" | tail -1)" || { echo "setup failed" >&2; exit 2; }
step="$(cd "$step" && pwd -P)"; trap 'chmod -R u+w "$step" 2>/dev/null; rm -rf "${step:?}"; rmdir "$root" 2>/dev/null' EXIT
rm -rf "$out"; mkdir -p "$out"
echo "paths in results are replaced by <step>, <spike>, <home-of-owner>" >&2
clean() { sed -e "s|$step|<step>|g" -e "s|$(cd "$here/../.." && pwd -P)|<spike>|g" -e "s|$HOME|<home-of-owner>|g" -e "s|$(whoami)|<user>|g" -e "s|/opt/homebrew/Cellar/[^ ]*/bin/python3|<python-install>/bin/python3|g"; }
pass=0; fail=0
APP="-p:AppHostSourcePath=$step/io/in/apphost/apphost"; NA=-p:NuGetAudit=false
P="$here/profiles"; DR="$P/extra-dotnet-restore.sb"; XL="$P/extra-builder-execlist.sb"; GS="$P/extra-git-shim.sb"; GD="$P/extra-git-direct.sb"; US="$P/extra-unix-socket-step-tmp.sb"
CLT=/Library/Developer/CommandLineTools
# case_ <name> <expect:0|nonzero> <extra files, comma list or -> -- cmd...
case_() { local name=$1 expect=$2 extra=$3; shift 4; local o=() f t0=$SECONDS
  IFS=, read -ra fs <<<"$extra"; for f in "${fs[@]}"; do [ "$f" != - ] && o+=(--extra "$f"); done
  perl "$here/with-timeout.pl" "${TO:-240}" "$here/run.sh" "$step" ${o[@]+"${o[@]}"} -- "$@" 2>&1 | cat >"$step/tmp/$name.raw"; local rc=${PIPESTATUS[0]}   # stdout MUST be a pipe or a file inside the Step (S5 case 14)
  clean <"$step/tmp/$name.raw" | grep -v 'var/select/sh' | head -30 | cut -c1-220 >"$out/$name.txt"
  local ok=FAIL; if [ "$expect" = 0 ] && [ $rc -eq 0 ]; then ok=PASS; elif [ "$expect" != 0 ] && [ $rc -ne 0 ]; then ok=PASS; fi
  [ $ok = PASS ] && pass=$((pass+1)) || fail=$((fail+1)); printf '%-4s rc=%-3s %3ss %s\n' $ok $rc $((SECONDS-t0)) "$name" | tee -a "$out/summary.txt"; }
req() { grep -q -- "$2" "$out/$1.txt" && { echo "PASS text  $1 contains '$2'" | tee -a "$out/summary.txt"; pass=$((pass+1)); } || { echo "FAIL text  $1 lacks '$2'" | tee -a "$out/summary.txt"; fail=$((fail+1)); }; }
reqnot() { grep -q -- "$2" "$out/$1.txt" && { echo "FAIL text  $1 must not contain '$2'" | tee -a "$out/summary.txt"; fail=$((fail+1)); } || { echo "PASS text  $1 does not contain '$2'" | tee -a "$out/summary.txt"; pass=$((pass+1)); }; }
rc_is() { grep -qE "^(PASS|FAIL) +rc=$2 +[0-9]+s $1\$" "$out/summary.txt" && { echo "PASS rc==$2  $1" | tee -a "$out/summary.txt"; pass=$((pass+1)); } || { echo "FAIL rc!=$2  $1" | tee -a "$out/summary.txt"; fail=$((fail+1)); }; }
# (a) three project shapes: restore (restore rule only), build, run the test assembly. Default xunit v3 entry point = xUnit.net v3's NATIVE in-process runner: `dotnet <assembly>.dll`.
# $5: extra MSBuild switch. Solutions are run with -m:1: at default parallelism, `restore` of a solution HANGS (case a-x6) and `build` of it FAILS at once with no error text (case a-x9)
shape() { local n=$1 target=$2 dll=$3 total=$4 m=${5:-}
  case_ "a-$n-1-restore" 0 "$DR" -- dotnet restore "$target" $NA $m
  case_ "a-$n-2-build"   0 -  -- dotnet build --no-restore "$target" $NA $APP $m
  case_ "a-$n-3-run"     0 -  -- dotnet "$dll"
  req "a-$n-3-run" "xUnit.net v3 In-Process Runner"
  req "a-$n-3-run" "Total: $total, Errors: 0, Failed: 0"; }
shape single single/Single.Tests single/Single.Tests/bin/Debug/net10.0/Single.Tests.dll 4
shape multi  multi/Multi.sln     multi/Lib.Tests/bin/Debug/net10.0/Lib.Tests.dll 1 -m:1
shape shapes shapes/Shapes.sln   shapes/Shapes.Tests/bin/Debug/net10.0/Shapes.Tests.dll 1 -m:1
req a-shapes-2-build "GenTests.cs.*warning SPK001"   # the analyzer ran on the test project in the sandboxed build (not the RS2008 message of the analyzer project); the generated type compiled (the test passed)
case_ a-single-4-red-exit-code nonzero - -- /usr/bin/env SPK_FAIL=1 dotnet single/Single.Tests/bin/Debug/net10.0/Single.Tests.dll
req a-single-4-red-exit-code "Failed: 1"
# (a), the other runner: the same tests with <UseMicrosoftTestingPlatformRunner>true</...> (fixtures/mtp), i.e. Microsoft.Testing.Platform's in-process runner
MD=mtp/Mtp.Tests/bin/Debug/net10.0/Mtp.Tests.dll
case_ a-mtp-1-restore 0 "$DR" -- dotnet restore mtp/Mtp.Tests $NA
case_ a-mtp-2-build   0 -  -- dotnet build --no-restore mtp/Mtp.Tests $NA $APP
case_ a-mtp-3-run     0 -  -- dotnet $MD
req a-mtp-3-run "Test run summary: Passed"
req a-mtp-3-run "total: 4"
req a-mtp-3-run "failed: 0"
reqnot a-mtp-3-run "In-Process Runner"
case_ a-mtp-4-red-exit-code nonzero - -- /usr/bin/env SPK_FAIL=1 dotnet $MD
rc_is a-mtp-4-red-exit-code 2
req a-mtp-4-red-exit-code "failed: 1"
case_ a-mtp-5-dotnet-test-no-socket-rule nonzero - -- dotnet test --no-build --project mtp/Mtp.Tests
req a-mtp-5-dotnet-test-no-socket-rule "NamedPipeServerStream"
case_ a-mtp-6-dotnet-test-unix-socket-rule nonzero "$US" -- dotnet test --no-build --project mtp/Mtp.Tests
req a-mtp-6-dotnet-test-unix-socket-rule "NamedPipeServerStream"
# what does NOT work, and why (each is a measurement, not a decision)
case_ a-x2-dotnet-test-mtp-no-socket-rule nonzero - -- dotnet test --no-build --project single/Single.Tests
req a-x2-dotnet-test-mtp-no-socket-rule "NamedPipeServerStream"
case_ a-x3-dotnet-test-mtp-unix-socket-rule nonzero "$US" -- dotnet test --no-build --project single/Single.Tests
req a-x3-dotnet-test-mtp-unix-socket-rule "NamedPipeServerStream"
case_ a-x4-apphost-exec-denied nonzero - -- "$step/repo/single/Single.Tests/bin/Debug/net10.0/Single.Tests"
req a-x4-apphost-exec-denied "Operation not permitted"
TO=40 case_ a-x6-solution-restore-default-parallelism-hangs nonzero "$DR" -- dotnet restore multi/Multi.sln $NA   # rc 124 = killed by the 40 s limit
rc_is a-x6-solution-restore-default-parallelism-hangs 124   # a hang, not a fast failure
# the Unix-socket facts behind the "not shown why" statement: a Python bind of a Unix socket in the Step tmp/, and the host-side group lookup
cat >"$step/io/in/ub.py" <<'PY'
import os, socket
s = socket.socket(socket.AF_UNIX); s.bind(os.path.join(os.environ["TMPDIR"], "s.sock"))
PY
case_ a-x7-unix-bind-python-no-rule nonzero - -- python3 "$step/io/in/ub.py"
req a-x7-unix-bind-python-no-rule "Operation not permitted"
case_ a-x7-unix-bind-python-narrow-rule 0 "$US" -- python3 "$step/io/in/ub.py"
case_ a-x8-getgroups-python nonzero - -- python3 -c "import os; os.getgroups()"
req a-x8-getgroups-python "Invalid argument"
case_ a-x8-getgroups-size-via-ctypes 0 - -- python3 -c "import ctypes; n = ctypes.CDLL(None).getgroups(0, None); print('getgroups(0,NULL) =', n); raise SystemExit(0 if n > 0 else 1)"
dd="$(xcode-select -p 2>/dev/null)"; case "$dd" in /Applications/Xcode*) dk="an Xcode";; /Library/Developer/CommandLineTools) dk="the Command Line Tools";; *) dk="other";; esac
echo "INFO host: active developer dir is $dk, Command Line Tools present: $([ -x /Library/Developer/CommandLineTools/usr/bin/git ] && echo yes || echo no); /var/select/developer_dir exists: $([ -e /var/select/developer_dir ] && echo yes || echo no); /usr/bin/git size: $(stat -f %z /usr/bin/git) bytes" | tee -a "$out/summary.txt"
# control: the profile really has no loopback rule (a TCP bind on 127.0.0.1 is refused), so the passes above are not an effect of a missing sandbox
cat >"$step/io/in/bind.py" <<'PY'
import socket
s = socket.socket(); s.bind(("127.0.0.1", 0))
PY
case_ a-x5-control-loopback-bind-denied nonzero - -- python3 "$step/io/in/bind.py"
req a-x5-control-loopback-bind-denied "Operation not permitted"
# (c) exec list. Baseline S5 15/16 (without the extension) and with it.
case_ c-0-baseline-cat-denied nonzero - -- /bin/sh -c '/bin/cat /dev/null'
req c-0-baseline-cat-denied "Operation not permitted"
for t in "/bin/cat /dev/null" "/bin/ls ." "/usr/bin/head -n 1 /dev/null" "/usr/bin/tail -n 1 /dev/null" "echo a | /usr/bin/grep -c a" "/usr/bin/sort /dev/null"; do
  w="${t%% *}"; [ "$w" = echo ] && w=grep; n="c-1-exec-$(basename "$w")"; case_ "$n" 0 "$XL" -- /bin/sh -c "$t"; done
case_ c-2-pipeline-dotnet-tail 0 "$XL" -- /bin/sh -c 'set -o pipefail; dotnet build --no-restore single/Single.Tests '"$NA $APP"' | tail -n 3'
case_ c-2-pipeline-ls-sort-head-grep 0 "$XL" -- /bin/sh -c 'set -o pipefail; ls | sort | head -n 3 | grep -c .'
case_ c-2-pipeline-test-grep 0 "$XL" -- /bin/sh -c 'set -o pipefail; dotnet single/Single.Tests/bin/Debug/net10.0/Single.Tests.dll | grep -c "Total: 4"'
case_ c-2-pipeline-cat-grep-sort 0 "$XL" -- /bin/sh -c 'set -o pipefail; cat single/Single.Tests/CalcTests.cs | grep Fact | sort | tail -n 1'
# git: which binary does the name resolve to, and what does it need
case_ c-3-git-resolves 0 "$XL" -- /bin/sh -c 'command -v git'
case_ c-3-git-shim-only nonzero "$XL" -- /usr/bin/git --version
req c-3-git-shim-only "xcode-select"
# before each git group the tree gets real changes (done here, outside the sandbox): a modified tracked file and an untracked one; commit without --allow-empty
dirty() { echo "# change for $1" >>"$step/repo/src/calc.py"; echo "$1" >"$step/repo/new-$1.txt"; }
CM="-c user.name=s -c user.email=s@example.invalid -c commit.gpgsign=false commit -q"
dirty shim
for g in "git --version" "git status --short" "git diff --stat" "git log --oneline -1" "git add -A" "git $CM -m shim-commit" "git rev-parse --short HEAD"; do
  n="c-4-git-shim-$(echo "$g" | tr -c 'a-z\n' '-' | cut -c1-24)"; case_ "$n" 0 "$XL,$GS" -- /usr/bin/env DEVELOPER_DIR=$CLT /bin/sh -c "$g"; done
req c-4-git-shim-git-status---short " M src/calc.py"
req c-4-git-shim-git-status---short "new-shim.txt"
req c-4-git-shim-git-diff---stat "src/calc.py"
case_ c-4-git-shim-log-subject 0 "$XL,$GS" -- /usr/bin/env DEVELOPER_DIR=$CLT /bin/sh -c 'git log -1 --format=%s; git status --short -- src new-shim.txt'
req c-4-git-shim-log-subject "shim-commit"
reqnot c-4-git-shim-log-subject "calc.py"
# why the shim fragment looks the way it does: dropping its /etc line, and a narrower read set, both fail
grep -v '/etc' "$GS" >"$step/io/in/shim-no-etc.sb"
case_ c-4-git-shim-without-etc-metadata nonzero "$XL,$step/io/in/shim-no-etc.sb" -- /usr/bin/env DEVELOPER_DIR=$CLT /usr/bin/git --version
req c-4-git-shim-without-etc-metadata "gitconfig"
cat >"$step/io/in/shim-narrow.sb" <<'SB'
(allow file-read* (literal "/Library/Developer/CommandLineTools") (literal "/Library/Developer/CommandLineTools/usr") (literal "/Library/Developer/CommandLineTools/usr/bin") (literal "/Library/Developer/CommandLineTools/usr/bin/git"))
(allow process-exec (literal "/Library/Developer/CommandLineTools/usr/bin/git"))
(allow file-read-metadata (literal "/etc") (literal "/private/etc/gitconfig"))
SB
case_ c-4-git-shim-narrow-read-set nonzero "$XL,$step/io/in/shim-narrow.sb" -- /usr/bin/env DEVELOPER_DIR=$CLT /usr/bin/git --version
req c-4-git-shim-narrow-read-set "xcrun"
case_ c-4-git-shim-without-developer-dir-env nonzero "$XL,$GS" -- /usr/bin/git --version
req c-4-git-shim-without-developer-dir-env "xcode-select"
G=$CLT/usr/bin/git
sed 's|(literal "/usr/bin/git")||' "$XL" >"$step/io/in/execlist-six.sb"; X6="$step/io/in/execlist-six.sb"   # option 2 is measured in the form it is offered: six coreutils, no /usr/bin/git literal
dirty direct
for g in "--version" "status --short" "diff --stat" "log --oneline -1" "add -A" "$CM -m direct-commit" "rev-parse --short HEAD"; do
  n="c-5-git-direct-$(echo "$g" | tr -c 'a-z\n' '-' | cut -c1-24)"; case_ "$n" 0 "$X6,$GD" -- /bin/sh -c "$G $g"; done
req c-5-git-direct-status---short " M src/calc.py"
req c-5-git-direct-status---short "new-direct.txt"
req c-5-git-direct-diff---stat "src/calc.py"
case_ c-5-git-direct-log-subject 0 "$X6,$GD" -- /bin/sh -c "$G log -1 --format=%s; $G status --short -- src new-direct.txt"
req c-5-git-direct-log-subject "direct-commit"
reqnot c-5-git-direct-log-subject "calc.py"
case_ c-5-git-direct-without-fragment nonzero "$X6" -- /bin/sh -c "$G --version"
req c-5-git-direct-without-fragment "Operation not permitted"
# still refused after the extension
case_ c-6-python3-system-denied nonzero "$XL,$GS" -- /usr/bin/python3 -c 1
case_ c-6-curl-denied           nonzero "$XL,$GS" -- /usr/bin/curl --version
case_ c-6-nc-denied             nonzero "$XL,$GS" -- /usr/bin/nc -h
case_ c-6-rm-denied             nonzero "$XL,$GS" -- /bin/rm -f /nonexistent
case_ c-6-find-denied           nonzero "$XL,$GS" -- /usr/bin/find . -maxdepth 0
for n in c-6-python3-system-denied c-6-curl-denied c-6-nc-denied c-6-rm-denied c-6-find-denied; do req $n "Operation not permitted"; done
case_ c-6-python3-on-path 0 "$XL" -- /bin/sh -c 'command -v python3; python3 -c "print(1)"'   # builder.sb already execs the Python install (PYROOT): not part of this extension
# last: a forced rebuild WITHOUT the apphost workaround (it would otherwise be skipped as up to date); output goes to its own OutDir, so nothing above depends on it
case_ a-x1-rebuild-without-apphost-workaround nonzero - -- dotnet build --no-restore --no-incremental single/Single.Tests $NA -p:OutDir="$step/repo/x1out/"
req a-x1-rebuild-without-apphost-workaround "CreateAppHost"
# can the app host be switched off instead? (`dotnet <assembly>.dll` does not use it, a-x4)
case_ a-x11-rebuild-use-apphost-false nonzero - -- dotnet build --no-restore --no-incremental single/Single.Tests $NA -p:UseAppHost=false -p:OutDir="$step/repo/x11out/"
req a-x11-rebuild-use-apphost-false "must build an app host"
# default parallelism for BUILD (a-x6 is restore only): the solution, then one project with a project reference
TO=60 case_ a-x9-solution-build-default-parallelism-fails nonzero - -- dotnet build --no-restore --no-incremental multi/Multi.sln $NA $APP
rc_is a-x9-solution-build-default-parallelism-fails 1
req a-x9-solution-build-default-parallelism-fails "Build FAILED"
req a-x9-solution-build-default-parallelism-fails "0 Error(s)"
TO=60 case_ a-x10-project-with-reference-build-default-parallelism 0 - -- dotnet build --no-restore --no-incremental multi/Lib.Tests $NA $APP
echo "pass=$pass fail=$fail" | tee -a "$out/summary.txt"
echo "env: macOS $(sw_vers -productVersion) $(uname -m), dotnet $(dotnet --version), xunit.v3 $(grep -o 'xunit.v3" Version="[0-9.]*' "$here/fixtures/single/Single.Tests/Single.Tests.csproj" | grep -o '[0-9.]*$'), Microsoft.Testing.Platform $(/bin/ls "$step/io/in/cache/nuget/microsoft.testing.platform" | tail -1), CLT git: $("$CLT/usr/bin/git" --version)" | tee -a "$out/summary.txt"
exit $((fail>0))

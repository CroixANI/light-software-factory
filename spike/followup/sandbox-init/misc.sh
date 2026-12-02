#!/bin/bash
# Spike throwaway (follow-up task 1.2): API, error-path, nesting and start-up measurements for sbinit vs /usr/bin/sandbox-exec. Prints results; leaves nothing behind.
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd -P)"; spike="$(cd "$here/../.." && pwd -P)"
[[ "$spike" =~ ^[A-Za-z0-9._/-]+$ ]] || { echo "refusing a checkout path with characters outside A-Za-z0-9._/- (it goes into sed)" >&2; exit 2; }
SBI="$("$here/build.sh")"; W="$spike/work/sandbox-init"
echo "## macOS $(sw_vers -productVersion) ($(sw_vers -buildVersion)), $(uname -m), $(clang --version | head -1)"
echo "## header: <SDK>/usr/include/sandbox.h (Xcode $(xcodebuild -version 2>/dev/null | head -1 | cut -d" " -f2) SDK)"; sed -n '7p' "$(xcrun --show-sdk-path)/usr/include/sandbox.h" | sed 's/^ \* //'
grep -n "API_DEPRECATED" "$(xcrun --show-sdk-path)/usr/include/sandbox.h" | sed 's/^/   /'
echo "## symbols visible to a plain C program (dlsym)"; (cd "$W" && cat > sym.c <<'EOS'
#include <dlfcn.h>
#include <stdio.h>
int main(void){ const char*n[]={"sandbox_init","sandbox_init_with_parameters","sandbox_free_error","sandbox_apply","sandbox_compile_file","sandbox_create_params"};
 for(int i=0;i<6;i++) printf("   %s: %s\n",n[i],dlsym(RTLD_DEFAULT,n[i])?"present":"absent"); }
EOS
clang -o sym sym.c && ./sym)
echo "## deprecation warning when compiling a call to the public sandbox_init:"; clang -fsyntax-only -x c - 2>&1 <<'EOS' | grep -m1 warning | sed 's/^<stdin>:[0-9:]* /   /'
#include <sandbox.h>
int f(char**e){return sandbox_init("x",SANDBOX_NAMED,e);}
EOS
echo "## entry points (api-probe.c)"; clang -Wall -o "$W/api-probe" "$here/api-probe.c" && { "$W/api-probe"; echo "   api-probe exit: $?"; }
T="$(mktemp -d "$W/m.XXXXXX")"; T="$(cd "$T" && pwd -P)"
printf '(version 1)(deny default)(allow process-exec*)(allow process-fork)(allow file-read*)(allow file-write* (subpath (param "OUT")))\n' > "$T/p.sb"
echo '(version 1)(deny default)(bogus)' > "$T/bad.sb"; echo '(version 1)(deny default)(allow file-read*)' > "$T/noexec.sb"
echo "## error paths (exit code; first stderr line; stderr size on success)"
for L in /usr/bin/sandbox-exec "$SBI"; do n=$(basename "$L")
  "$L" -f "$T/p.sb" -D OUT="$T" /usr/bin/true 2>"$T/e"; echo "   $n ok-run: rc=$? stderr_bytes=$(wc -c < "$T/e" | tr -d ' ')"
  "$L" -f "$T/bad.sb" /usr/bin/true 2>"$T/e"; echo "   $n syntax error: rc=$? first_line=$(head -1 "$T/e" | sed "s#$T#<dir>#g") stderr_lines=$(wc -l < "$T/e" | tr -d ' ')"
  "$L" -f "$T/noexec.sb" /usr/bin/true 2>"$T/e"; echo "   $n exec denied: rc=$? first_line=$(head -1 "$T/e" | sed -e 's/^[a-z-]*: //')"
  "$L" -f "$T/p.sb" /usr/bin/true 2>"$T/e"; echo "   $n missing -D: rc=$? first_line=$(head -1 "$T/e" | sed -e 's/^[a-z-]*: //')"
  "$L" -f "$T/p.sb" -D OUT="$T" -D UNUSED=1 /usr/bin/true 2>"$T/e"; echo "   $n unused -D: rc=$?"
  "$L" -f "$T/missing.sb" /usr/bin/true 2>"$T/e"; echo "   $n missing profile file: rc=$? first_line=$(head -1 "$T/e" | sed -e 's/^[a-z-]*: //' -e "s#$T#<dir>#g")"
  "$L" -f "$T" /usr/bin/true 2>"$T/e"; echo "   $n profile is a directory (unreadable as a file): rc=$? first_line=$(head -1 "$T/e" | sed -e 's/^[a-z-]*: //' -e "s#$T#<dir>#g")"
  "$L" /usr/bin/true 2>"$T/e"; echo "   $n no -f: rc=$?"
done
echo "## nesting: outer = p.sb ((deny default), exec/fork/read allowed, writes only to OUT); the inner launcher then applies a second profile"
echo '(version 1)(allow default)' > "$T/inner-allow.sb"; echo '(version 1)(deny default)(allow process-exec*)(allow process-fork)(allow file-read*)' > "$T/inner-narrower.sb"
for outer in /usr/bin/sandbox-exec "$SBI"; do for inner in /usr/bin/sandbox-exec "$SBI"; do for ip in p.sb inner-narrower.sb inner-allow.sb; do
  "$outer" -f "$T/p.sb" -D OUT="$T" "$inner" -f "$T/$ip" -D OUT="$T" /usr/bin/true 2>"$T/e"; rc=$?; echo "   outer=$(basename "$outer") inner=$(basename "$inner") inner-profile=$ip: rc=$rc $(head -1 "$T/e" | sed -e "s#$T#<dir>#g" | cut -c1-90)"
done; done; done
echo "## start-up cost: 200 runs of /usr/bin/true under p.sb (seconds, total)"
for L in /usr/bin/sandbox-exec "$SBI"; do s=$(date +%s); for i in $(seq 200); do "$L" -f "$T/p.sb" -D OUT="$T" /usr/bin/true; done; echo "   $(basename "$L"): $(( $(date +%s) - s ))s"; done
echo "## signing: sandbox-exec: $(codesign -dv /usr/bin/sandbox-exec 2>&1 | grep -E 'Identifier|Platform' | tr '\n' ' ')"; echo "   sbinit: $(codesign -dv "$SBI" 2>&1 | grep -E 'Signature|flags' | tr '\n' ' ' | sed "s#$spike##g")"
rm -rf "$T"

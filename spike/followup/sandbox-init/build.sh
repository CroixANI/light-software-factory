#!/bin/bash
# Spike throwaway: build sbinit into the git-ignored spike/work/sandbox-init/ and print the path. Needs the Xcode command line tools (clang).
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd -P)"; out="$here/../../work/sandbox-init"; mkdir -p "$out"; out="$(cd "$out" && pwd -P)"
clang -O1 -Wall -Wextra -o "$out/sbinit" "$here/sbinit.c"
echo "$out/sbinit"

#!/bin/bash
# Task 1.6: run a command under the builder profile with the dotnet toolchain env, no loopback rule unless given with --extra.
# Usage: run.sh <step> [--extra FILE]... [--mach X]... -- <cmd...>     (a copy of spike/sandbox/s5/run.sh; the cli-dir is the fixtures dir)
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; step="$(cd "$1" && pwd -P)"; shift
opts=(); while [ "${1:-}" = --mach ] || [ "${1:-}" = --extra ]; do opts+=("$1" "$2"); shift 2; done; [ "${1:-}" = -- ] && shift
c="$step/io/in/cache"
exec "$here/launcher.sh" --shape builder --step "$step" --port 8999 --cli-dir "$here/fixtures" ${opts[@]+"${opts[@]}"} -- \
  /usr/bin/env NUGET_PACKAGES="$c/nuget" DOTNET_CLI_HOME="$step/home" DOTNET_NOLOGO=1 DOTNET_CLI_TELEMETRY_OPTOUT=1 \
  DOTNET_SKIP_FIRST_TIME_EXPERIENCE=1 DOTNET_GENERATE_ASPNET_CERTIFICATE=false MSBUILDDISABLENODEREUSE=1 DOTNET_CLI_USE_MSBUILD_SERVER=0 \
  NUGET_XMLDOC_MODE=skip \
  "$@"

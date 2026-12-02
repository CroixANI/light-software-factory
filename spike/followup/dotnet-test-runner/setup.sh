#!/bin/bash
# Task 1.6 setup (NOT sandboxed): build a Step folder, copy the fixtures into repo/, fill the read-only NuGet cache in io/in/cache/nuget.
# The packages (xunit.v3 and its dependencies, Microsoft.CodeAnalysis.*) are NOT in the owner's global-packages folder, so the cache is filled from nuget.org
# once, here, exactly as S5 filled the npm cache online. Override with NUGET_FEED=<dir or url> for an offline fill.
# Usage: setup.sh <step-id> [work-root]  -> prints the step dir. A SHORT work-root matters: a Unix-domain socket path is limited to 104 bytes (see findings).
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
step="$("$here/../../harness/build-step-folder.sh" "$1" ${2:+"$2"})"
export DOTNET_CLI_TELEMETRY_OPTOUT=1 DOTNET_NOLOGO=1 MSBUILDDISABLENODEREUSE=1 DOTNET_CLI_USE_MSBUILD_SERVER=0   # leave no reusable MSBuild nodes on the host
# pre-seed the dotnet first-use sentinels (see S5 findings): build/test then never need /tmp/.dotnet
v="$(cd "$here/fixtures/single" && dotnet --version)"
mkdir -p "$step/home/.dotnet"; for f in dotnetFirstUseSentinel toolpath.sentinel aspNetCertificateSentinel; do touch "$step/home/.dotnet/$v.$f"; done
cp "$here/fixtures/global.json" "$step/repo/"   # MTP mode of `dotnet test` (SDK 10): global.json in the working directory
cp -R "$here/fixtures/single" "$here/fixtures/mtp" "$here/fixtures/multi" "$here/fixtures/shapes" "$step/repo/"
# an owned copy of the apphost template: CreateAppHost reads the mode of the SDK pack's root-owned file, which throws under the profile (see findings)
mkdir -p "$step/io/in/apphost"; cp "$(/bin/ls -d /usr/local/share/dotnet/packs/Microsoft.NETCore.App.Host.osx-arm64/10.*/runtimes/osx-arm64/native/apphost | tail -1)" "$step/io/in/apphost/apphost"; chmod 755 "$step/io/in/apphost/apphost"
c="$step/io/in/cache"; mkdir -p "$c/nuget"
for p in single/Single.Tests mtp/Mtp.Tests multi/Multi.sln shapes/Shapes.sln; do
  (cd "$step/repo/$(dirname "$p")" && DOTNET_CLI_HOME="$step/tmp" HOME="$step/tmp" NUGET_PACKAGES="$c/nuget" \
     dotnet restore "$(basename "$p")" -nodeReuse:false ${NUGET_FEED:+--source "$NUGET_FEED"} >/dev/null)
done
find "$step/repo" \( -name obj -o -name bin \) -type d -prune -exec rm -rf {} +
chmod -R a-w "$c"
echo "$step"

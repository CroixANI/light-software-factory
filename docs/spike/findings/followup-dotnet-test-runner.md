# Follow-up 1.6: in-process `dotnet test` runner, loopback for check Steps, builder exec-list extension

Task 1.6 of `spike-followups-sandbox-auth`, issue #51. Inputs: D-80 §3 ((i) in-process runner first, (ii) loopback for check Steps only and only if (i) fails), [sandbox-s5.md](sandbox-s5.md) (cases 03, 04, 15, 16; rule 2), findings §9 (g) 2–3. Evidence: [spike/followup/dotnet-test-runner/](../../../spike/followup/dotnet-test-runner/) (`run-1.6.sh`, `results/<case>.txt`, `results/summary.txt`, candidate profile fragments in `profiles/`). This document records results and options; **the choice is the owner's**.

## Setup
- macOS 27.2.1 (arm64), .NET SDK 10.0.100 (`net10.0`), xunit.v3 3.2.2 (xUnit.net v3 In-Process Runner 3.2.2, Microsoft.Testing.Platform 1.9.1 inside it), Command Line Tools git 2.54.0 (Apple Git-157).
- Profile: the spike's `builder.sb` over `base.sb`, **unchanged and without any loopback rule**, through a copy of the S5 launcher (empty environment, `HTTPS_PROXY` pointing at a port where nothing listens). Fragments appended per case are named in each table. The restore cases add the S5 restore rule (`/tmp/.dotnet`, restore only); no other case adds anything unless the table says so.
- The commands run **directly as the Step's worker process** through the launcher, as in S5; `spike/harness/fake-cli/fake-cli.py` has no option to run an arbitrary command, so it was not used. No provider CLI, no model call, no credential. A run under the profile shows what the sandbox does to a worker's tool shell, not that any provider accepts a credential.
- Caches read-only, as in S5: `<step>/io/in/cache/nuget` (`NUGET_PACKAGES`), filled once **outside** the sandbox. **The cache is not offline-derivable on a default machine:** the owner's global-packages folder has xunit 2.x and VSTest but neither `xunit.v3` nor `Microsoft.Testing.Platform`, so `setup.sh` fills the cache from nuget.org (public packages, one fill, like the npm cache in S5). Every run inside the sandbox is offline from that cache.
- The Step sits under a short root (`/private/tmp/lsf-t16/<id>`): a Unix-domain socket path is limited to 104 bytes and the repository worktree path is longer (a Python `bind` there fails with "AF_UNIX path too long"). The Station's per-Step paths must also be short if anything binds a Unix socket.
- Fixtures (`fixtures/`): `single` (one xunit v3 project, 4 tests, one of which fails only when `SPK_FAIL=1`), `multi` (a `.sln` with a library and a test project), `shapes` (a `.sln` with a Roslyn analyzer + source generator project and a test project that uses both).
- Command of the whole matrix: `spike/followup/dotnet-test-runner/run-1.6.sh`. Result: **68 checks (cases and text checks), 0 failures** (`results/summary.txt`). Timings are seconds per command, from that file; no unsandboxed comparison was made.

## (a) In-process runner under the builder profile, no loopback rule: **pass**

| Check | Command (in the Step's `repo/`, under the profile) | Outcome |
|---|---|---|
| restore, 3 shapes | `dotnet restore <project or .sln> -p:NuGetAudit=false` (+ restore rule; `-m:1` for the solutions) | pass, 1 s each; the `CSSM_ModuleLoad()` line of S5 appears, harmless |
| build, 3 shapes | `dotnet build --no-restore <target> -p:NuGetAudit=false -p:AppHostSourcePath=<step>/io/in/apphost/apphost` (+ `-m:1` for the solutions) | pass: 2 s (single), 4 s (multi), 3 s (shapes: generator and analyzer built and used; analyzer warning `SPK001` shown, the generated type compiled into the test project) |
| **run, single** | `dotnet single/Single.Tests/bin/Debug/net10.0/Single.Tests.dll` | **exit code 0, `Total: 4, Errors: 0, Failed: 0`**, 1 s |
| run, multi-project solution | `dotnet multi/Lib.Tests/bin/Debug/net10.0/Lib.Tests.dll` | exit code 0, `Total: 1, Failed: 0` |
| run, analyzer + source generator | `dotnet shapes/Shapes.Tests/bin/Debug/net10.0/Shapes.Tests.dll` | exit code 0, `Total: 1, Failed: 0` |
| red run | same as single with `SPK_FAIL=1` | exit code non-zero (1), `Failed: 1` |
| control: no loopback rule in force | Python `bind(("127.0.0.1", 0))` under the same profile | `Operation not permitted`, so the passes are not a missing sandbox |

The runner is the one inside the test assembly: xunit v3 test projects are executables (Microsoft.Testing.Platform) and run by `dotnet <assembly>.dll`. There is no VSTest socket and no `dotnet test` host, so no loopback rule is needed. Count and exit code are read from the process: the console summary line and the exit code.

### What did not work, with the reason (none of this is a profile change; each is a fact the Station or the project template has to handle)
| Case | Command | Outcome |
|---|---|---|
| `dotnet test` in Microsoft.Testing.Platform mode (SDK 10, `global.json` `test.runner`) | `dotnet test --no-build --project single/Single.Tests` | **fails**: process aborts (rc 134), `SocketException (13)` from `NamedPipeServerStream` in `TestApplication.WaitConnectionAsync`. On macOS a .NET named pipe is a Unix-domain socket; the `dotnet test` host creates it and the test app connects to it. |
| same with a Unix-socket rule | `(allow network-bind/-inbound/-outbound (local/remote unix-socket (subpath "<step>/tmp")))`, `profiles/extra-unix-socket-step-tmp.sb` | **still fails**, same error. Ad hoc variants (any Unix socket; plus file-write on `/private/tmp` and `/private/var/folders`) also failed; they were not kept as cases. A Python `bind` of a Unix socket in the Step's `tmp/` succeeds with the narrow rule and fails with `Operation not permitted` without it, so the rule form is valid; **why .NET still fails was not found** (the socket path the CLI uses was not identified). So `dotnet test` itself is **not shown to work** without a loopback rule; only the in-process runner is. |
| xunit v3 project build, default | `dotnet build --no-restore --no-incremental single/Single.Tests` | **fails**: xunit v3 test projects must build an app host, and the SDK's `CreateAppHost` task throws `System.OverflowException` in `Interop.Sys.IsMemberOfGroup` (called from `FileStatus.IsModeReadOnlyCore` on the root-owned apphost template in the SDK pack). Not found why the group lookup fails under the profile (Python's `os.getgroups()` also fails there with EINVAL; `getgroups(0, NULL)` through ctypes works). **Workaround that passes:** an owned copy of the apphost template in the Step (`<step>/io/in/apphost/apphost`, made by `setup.sh`) and `-p:AppHostSourcePath=<that file>`. The build then needs no exec of the apphost. |
| exec the built apphost | `<step>/repo/single/Single.Tests/bin/Debug/net10.0/Single.Tests` | denied at exec (`Operation not permitted`, builder exec list). Use `dotnet <assembly>.dll`. |
| solution with several projects, default parallelism | `dotnet restore multi/Multi.sln` | **hangs** (killed by the 40 s limit of the script, rc 124). MSBuild starts worker nodes that talk over a Unix-domain socket (the same denied operation as above). **`-m:1` passes** (restore and build of both solutions). Single-project commands do not hit it. |

Not run: the NuGet-restore-through-the-gateway path, projects with other target frameworks, Playwright, and test projects that start servers (a test that binds a port is refused by this profile by design; that is the purpose of the missing rule).

## (b) Loopback rule for check Steps: **not run**
The task says to measure it only if (a) fails for the sample project. (a) passed, so no loopback rule was measured and no hostile test was written. What (a) does not give is `dotnet test` as a command (see the failed rows above): if the architecture §15 gate must call exactly `dotnet test`, (b) would still be the only known way, and then D-80 §3 (ii) applies (check Steps serialised against every open gateway; measured nowhere yet).

## (c) Builder exec rule extended by exactly `cat ls head tail grep sort git`: measured
Fragment `profiles/extra-builder-execlist.sb` is seven `process-exec` literals: `/bin/cat`, `/bin/ls`, `/usr/bin/head`, `/usr/bin/tail`, `/usr/bin/grep`, `/usr/bin/sort`, `/usr/bin/git`.

| Check | Outcome |
|---|---|
| S5 case 15 baseline (`/bin/cat` without the extension) | denied, `Operation not permitted` |
| exec of each of `cat ls head tail grep sort` with the extension | pass (each rc 0) |
| pipelines in `sh`: `dotnet build … \| tail -n 3`; `ls \| sort \| head -n 3 \| grep -c .`; `dotnet <test dll> \| grep -c "Total: 4"`; `cat <file> \| grep Fact \| sort \| tail -n 1` | pass (rc 0) |
| `command -v git` (the profile's PATH) | `/usr/bin/git` |
| S5 case 16, `/usr/bin/git --version` with only the seven literals | **fails**: `/usr/bin/git` is Apple's shim (about 200 KB; the real binary is in the developer directory), and it stops in `xcode-select` (`unable to read data link at '/var/select/developer_dir'`; on the measured machine that link does not exist, the active developer directory is an Xcode and a Command Line Tools installation also exists) |

So the seven literals make `cat ls head tail grep sort` work and **do not make `git` work**. `git` needs one of two further fragments (both measured; both start `git --version`, `status --short`, `diff --stat`, `log`, `add -A`, `commit --allow-empty` with `-c user.*`, `rev-parse` in the Step's `repo/`, all rc 0):

| Option | Extra rules | Notes |
|---|---|---|
| **1. through the shim** (`profiles/extra-git-shim.sb`) | `file-read*` on the **whole** `/Library/Developer/CommandLineTools` tree; exec literal of `…/CommandLineTools/usr/bin/git`; `file-read-metadata` on `/etc` and `/private/etc/gitconfig` (git stats the system config; without it: `unable to access '/etc/gitconfig': Operation not permitted`); **the Step's environment must carry `DEVELOPER_DIR=/Library/Developer/CommandLineTools`** (without it: the `xcode-select` error, case `c-4-git-shim-without-developer-dir-env`) | Narrower read sets failed: the shim resolves `xcrun` and an SDK inside that tree (`missing xcrun`, `unable to locate a suitable SDK`). With the Xcode developer directory instead of the Command Line Tools, the shim also tries to spawn `xcodebuild` (exec of a build tool: not accepted as a trial, not kept as a case). Needs the Command Line Tools; a machine with only Xcode was not measured. |
| **2. the real binary by its full path** (`profiles/extra-git-direct.sb`) | exec literal `…/CommandLineTools/usr/bin/git` **instead of** the `/usr/bin/git` literal; `file-read*` on that binary, `usr/share/git-core` and `usr/libexec/git-core`; `file-read-metadata` on the Command Line Tools tree and the two `/etc` paths | No shim, no `xcrun`, no `DEVELOPER_DIR`. The worker (or PATH) must name the full path; without the fragment the exec is denied (`c-5-git-direct-without-fragment`). Readable surface is smaller than option 1. |

Still refused with the extension and the shim fragment: `/usr/bin/python3` (the system stub), `/usr/bin/curl`, `/usr/bin/nc`, and also `/bin/rm` and `/usr/bin/find` as a side check, all `Operation not permitted`. **A bare `python3` is not refused**: `builder.sb` already execs the Python install it was started with (`PYROOT`), and PATH resolves `python3` to it (`c-6-python3-on-path`); this is not part of the extension. If "python3 stays refused" is meant literally, that is a change to `builder.sb`, not measured here.

## Result
- (a) **Passes** for the sample project and three project shapes with the in-process runner `dotnet <test assembly>.dll` (xunit v3 / Microsoft.Testing.Platform): no loopback rule, exit code and test count readable. The `dotnet test` command itself does **not** run under the profile (named-pipe/Unix-socket bind denied; a narrow Unix-socket rule did not fix it; cause not found).
- Conditions found for (a): app host from an owned copy (`AppHostSourcePath`), `-m:1` for solutions, short Step paths if a Unix socket is ever allowed, and packages (`xunit.v3` and its dependencies) in the read-only cache, which a default machine does not have.
- (b) not run, because (a) passed.
- (c) The seven literals give `cat ls head tail grep sort` and pipelines; `git` needs more than its literal: option 1 or 2 above.

## Options (owner's choice)
1. **Test command for .NET Steps (D-80 §3 (i)):** (A) the Station runs the in-process runner `dotnet <assembly>.dll` for xunit v3 test projects, and §15's gate check and the red check use it instead of `dotnet test`; this needs xunit v3 as the project standard (a project on xunit 2 / VSTest would still need the loopback rule); (B) keep `dotnet test` and go to D-80 §3 (ii) (loopback for check Steps, serialised against every open gateway), which this task did not measure; (C) find why the Unix-socket rule did not fix `dotnet test` in Microsoft.Testing.Platform mode and, if it can be fixed, allow a Unix socket under the Step's `tmp/` (a further probe, not done here).
2. **Builder exec list:** (A) the seven literals plus git option 1 (shim, a broad read of the developer directory, `DEVELOPER_DIR` in the Step environment); (B) the six coreutils plus git option 2 (the real binary by full path); (C) the six coreutils and no `git` in builder Steps (the Station does the git work, as the diff check already does).
3. **`python3` in builder Steps:** keep the allowed Python install (it is what `builder.sb` has today), or remove it from the builder exec rule (not measured).

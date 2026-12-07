# Design

## Context

See [proposal.md](proposal.md) for the motivation. Current state that shapes the approach:

- Architecture §5 "Process tracking and kill" and ADR-005 decision 7: each Step runs in its own process group with marker `FACTORY_STEP=<id>`; the kill is SIGTERM to the group and the recorded PIDs, SIGKILL after 10 s, then a marker scan. Measured in E11: the tracked set misses a `setsid` double fork; the marker scan found it only on an argv stand-in (`LSFMARK_*`); a scan of the environment "was not tested". Q4 stays open.
- [followup-doctor-probes.md](../../../docs/spike/findings/followup-doctor-probes.md) (#46): Apple platform binaries do not show their environment to `KERN_PROCARGS2` even with no sandbox (`/bin/sleep` returned 36 bytes and no environment); a probe target must be a non-platform process.
- [sandbox-s5.md](../../../docs/spike/findings/sandbox-s5.md): builder Steps set `MSBUILDDISABLENODEREUSE=1` and `DOTNET_CLI_USE_MSBUILD_SERVER=0` "from the start"; "their effect was not measured".
- [followup-dotnet-test-runner.md](../../../docs/spike/findings/followup-dotnet-test-runner.md) (#51): under `builder.sb`, restore and build of a multi-project solution at default parallelism hang or fail; they pass with `-m:1`. The hypothesis is that MSBuild worker nodes need a Unix-domain socket, which the profile denies. So under the builder profile as it is, build servers may never start, and the variables are not what stops them.
- [followup-mock-models.md](../../../docs/spike/findings/followup-mock-models.md) (#48, closed): the scripted mock models drive the tool shell of claude as it is and of codex with the `/bin/zsh` exec rule. `agy` is not covered by #48: it has its own mock (`spike/gemini/mock-api.mjs`), and its tool shell needs a PTY and `/bin/zsh` (`shell.sb`, `pty.sb`) besides `hosts.sb`, `lsbind.sb` and the Mach service `com.apple.trustd.agent` ([antigravity-cli.md](../../../docs/spike/findings/antigravity-cli.md), E5 and part B). The spike launchers start with no Node or Python root (`NODEROOT`, `PYROOT` set to `/nonexistent`), so a non-platform binary in a tool shell needs `--node-root` or an exec fragment of its own.
- Architecture §10: the usage threshold divides CLI-reported usage by "the window limit set in `machine.yaml`"; for `agy` "how the threshold uses that is open (Q5)". The same limits appear in §2 (Provider), §12 (`machine.yaml`) and §13 (`machine show|set`). Spike findings: claude reports `rate_limit_event.rate_limit_info.unifiedWindows.{five_hour,seven_day}.{utilization,resetsAt,status}` (unit unverified), codex `rate_limits.{primary,secondary}.{used_percent,window_minutes,resets_at}` in the rollout file, `agy` `remaining_fraction` and `reset_time` through `/quota`.
- ADR-004 `Probe()`: "installed, version, credential usable without Keychain, usage if obtainable"; it also refreshes credentials outside any Step (D-75 §2). [codex.md](../../../docs/spike/findings/codex.md): `codex login status` is a local check that passes even for a copy with a destroyed access-token signature, so a probe has to be a minimal real call. Architecture §7: a dry run runs `doctor` first and spends 0 tokens by construction (D-38).
- Issue #49 tests a candidate `base.sb` rule that denies `process-info*` inside the sandbox. A worker must not read other processes; the orchestrator, outside the sandbox, must.

## Goals / Non-Goals

**Goals:**
- Turn the Q4 marker scan from "argv stand-in" into a measured environment scan, or show where it cannot work.
- Measure which .NET build servers outlive a builder Step, and what stops them.
- Give the owner three decision proposals with options, each small enough to accept or reject alone.

**Non-Goals:**
- No change to accepted decisions, ADRs or `docs/architecture/**` in this change.
- No adoption of messagebus code. Ideas and measurements only; the probe is written from scratch.
- No new provider (Copilot, OpenCode), no MCP server, no cloud component.

## Source map (messagebus client, commit `82615a72edf90675685f99a5d10ad3bc24ec74df`)

Every claim about messagebus in task 2.1 and in the follow-up proposals cites one of these paths in the public repository (never a local copy). Paths are relative to the repository root.

| Topic | Path |
|---|---|
| Agent registry and scan (installed, version, on `PATH`, MCP entry, sign-in, git readiness) | `src/MessageBus.Cli/Agents/AgentScanner.cs` |
| Product overview (hosted queue, runner, local MCP server) | `README.md` |
| Sign-in checks with status commands; environment of the scan; `CLAUDE_CODE_OAUTH_TOKEN` as the fallback for SSH and service runs on macOS | `src/MessageBus.Cli/Agents/SignInChecks.cs` (`ClaudeTokenVariable`, line 127; SSH hint, lines 201–202) |
| Stored agent sign-ins for the runner service | `src/MessageBus.Cli/Runner/Service/RunnerServiceCommand.cs`, `src/MessageBus.Cli/Runner/Service/AgentEnvironment.cs` |
| Sign-in evidence from files and variables | `src/MessageBus.Cli/Agents/SavedSignIns.cs` |
| `doctor` (model call only with `--smoke`) | `src/MessageBus.Cli/Commands/DoctorCommand.cs` |
| "configured, model access unverified" for codex | `src/MessageBus.Cli/Commands/CommandContext.cs` |
| Writes MCP and skill entries into agent settings | `src/MessageBus.Cli/Connect/AgentConnector.cs`, `src/MessageBus.Cli/Commands/ConnectCommand.cs` |
| Seatbelt profile (`(allow default)` with deny rules, localhost-only egress, Keychain readable for Claude Code's sign-in) | `src/MessageBus.Cli/Runner/Sandbox/MacSandboxProfile.cs` (remarks, lines 35–45) |
| Seatbelt use, start-up probe, run without sandbox when the probe fails | `src/MessageBus.Cli/Runner/Sandbox/MacSandbox.cs`, `src/MessageBus.Cli/Runner/Sandbox/SandboxProbe.cs`, `src/MessageBus.Cli/Runner/Sandbox/RunIsolation.cs` |
| MSBuild and Roslyn server variables for every run | `src/MessageBus.Cli/Runner/Sandbox/RunIsolation.cs` (lines 646–648) |
| Per-run allow-list proxy | `src/MessageBus.Cli/Runner/Sandbox/RunNetworkProxy.cs` |
| Per-run environment marker and scan through `KERN_PROCARGS2` | `src/MessageBus.Cli/Runner/Sandbox/PosixRunProcesses.cs` (comments at lines 8–19 and 30–35; `MacProcessTable` from line 190) |
| Push guards (no push to the default branch, tags, deletions) | `src/MessageBus.Cli/Runner/Sandbox/RepoCredentials.cs` |
| Usage windows read from CLI output | `src/MessageBus.Cli/Runner/Agents/CapacityReadings.cs` |
| Usage window contract (`CapacityWindow` in `AgentCapacity.Windows`) | `src/MessageBus.Contracts/Runner/AgentCapacity.cs` |
| Slot suggestion | `src/MessageBus.Contracts/Machines/Machines.cs` (`SlotAdvice`, lines 461–478) |
| Stopping a running run on a cost cap | `src/MessageBus.Cli/Runner/AgentRun.cs` (`StopReason.CostCapReached`) |
| Bare mirrors and `git clone --no-hardlinks` instead of worktrees | `src/MessageBus.Cli/Runner/RepoMirrors.cs` |
| Structured friction kinds | `src/MessageBus.Contracts/Messaging/Friction.cs` |
| LLM orchestrator skill; workflows and workers (lines 1–16); agents never merge or push to the default branch (lines 184–186) | `skills/mbus-orchestrate/SKILL.md` |
| Workflow file format (steps, roles) | `docs/workflow-file.md` |
| Client-side encryption, key grants | `docs/security-model.md` |

## Decisions

### 1. A new change instead of new tasks in `spike-followups-sandbox-auth`

The open change has approved artifacts and issues #45–#59 with fixed declared files. Adding tasks would reopen what the owner already approved. A separate change keeps that group intact and can be archived on its own.
Alternative: append tasks 1.8 and 2.4 there. Rejected: it changes an approved scope, and its write-up task (#59) would wait for unrelated work.

### 2. Probe shape for A

- **Scan side.** A throwaway scanner runs as the owner, outside any sandbox (as the orchestrator will). It lists the owner's PIDs, reads each process's argument and environment block through `sysctl(KERN_PROCARGS2)`, and matches `FACTORY_STEP=<id>` as an exact environment entry. It sends no signal.
- **Worker side.** A throwaway shape generator in the task's own directory (not `spike/harness/`, which no task edits) runs under the builder profile and produces each hostile shape twice, once with a non-platform binary (for example `python3` or `node`) and once with an Apple platform binary (`/bin/sleep` or `/bin/sh`): a `setsid` double fork, a `nohup` child, a daemon reparented to `launchd` after its marked parent exits, a child started with `env -i` whose marked parent then exits, and a child that rewrites only its argv. Every spawned process has a short self-exit time limit, and the harness ends any process it spawned before it exits (session protocol: stop only processes your own session started).
- **Real CLIs.** The same shapes are produced once from each real CLI's tool shell through the scripted mock models of #48 for claude and codex (codex with the `/bin/zsh` fragment) and through `spike/gemini/mock-api.mjs` for `agy` (with `hosts.sb`, `lsbind.sb`, `shell.sb`, `pty.sb` and `com.apple.trustd.agent`, as in `spike/gemini/part-b-e11.sh`); the non-platform binary is reached with `--node-root` or an exec fragment in the task's directory; all under the deny-default profile with an empty adapter-owned `HOME` and a fabricated dummy credential.
- **Comparison.** For each shape and binary kind: found by the tracked-PID set, by the argv stand-in, by `ps eww`, by the `KERN_PROCARGS2` scan; time of one full scan with N owner processes (N recorded).
- **Build servers.** A sample multi-project .NET solution is built three ways: no variables; the two variables we set today; those two plus `UseSharedCompilation=false`. Each way runs twice: under `builder.sb` as it is (recording whether the build passes, and whether any server starts at all) and in an unsandboxed control in a throwaway directory, where servers can start. After each run, the processes that outlive it are listed by name (MSBuild worker nodes, `VBCSCompiler`, the `dotnet build-server` family), with whether each carries the marker, and whether `dotnet build-server shutdown` run by the orchestrator ends them.
- Alternatives considered: (a) only `ps eww` parsing, rejected as the primary method because its output is parsed text that can be truncated, but measured for comparison; (b) `proc_pidinfo` only, rejected because it does not return the environment.

### 3. Decision proposals run as follow-up `decide` sessions, one after another

Each proposal goes through the Decision kind of the session protocol (interview with `grill-me`, one entry, branch `docs/d<nn>-<slug>`, label `type:decision`). They are not sub-issues: a sub-issue is claimed with `scripts/next-task.sh`, which creates a `<type>/<change>-<issue>` branch, and the orchestrator's session message forbids edits to `docs/decisions.md`; a `decide` session has neither restriction. All three append to `docs/decisions.md`, so they run in sequence. The Q4 proposal waits for A.

### 4. Content outline for the Q5 proposal (C.1)

Options for the session to put to the owner:
- (a) The Provider status keeps, per window, the used fraction (0..1; `agy`'s `remaining_fraction` converted) and the reset time; `machine.yaml` keeps only the threshold (default 80%) and no window limits. Recommended: it matches what all three CLIs report. The messagebus contract (`CapacityWindow`: `UsedPercent`, `Status`, `ResetsAt`, `WindowMinutes`, `MeasuredAt`) has the same shape and no counter or configured limit.
- (b) Keep window limits in `machine.yaml` and derive usage from token counts. Weak: no CLI reports a counter to compare with a limit.
- (c) Both. Weak: two sources that can disagree.
The unit check against each provider's usage page stays open under Q5 whatever is chosen. Supporting evidence for claude's unit: the messagebus reader multiplies `utilization` by 100 (`CapacityReadings.cs`, line 42), so it treats it as a fraction; this is third-party evidence, not a verification.
"Affects" for the entry: architecture §2 (Provider), §10, §12 (`machine.yaml`), §13 (`machine show|set`), §19 Q5; D-19, D-66, D-78.

### 5. Content outline for the `doctor` proposal (C.2)

- One row per configured provider. Local columns, no model call: found, version, on `PATH` or found elsewhere, credential file present in the factory directory (D-75), CLI status command result where one exists, ready under the real profile (the D-78 §2 conditions). Probe columns: the result of the adapter's existing `Probe()` (ADR-004), which already makes the minimal real call because a local status command is not proof (codex.md: `codex login status` passes for a damaged credential).
- `doctor` makes no model call of its own. When it runs as part of a dry run it shows the probe columns as "not run (dry run)", so D-38's 0-token dry run holds.
- The local status command per provider: `codex login status` (measured: local only, not proof); `claude auth status` (not tested by the spike, not tested under `claude.sb` or with the fd 3 token route, so listed under "Not verified"); `agy` has none known. The checks run with the environment a Step will see (empty `HOME`, factory credential), not the owner's shell; messagebus runs its scan with the owner's real home, so its checks are a reference for what to ask, not for where to run it.
- Slot suggestion: `max(1, min(logical CPUs / 2, (memory − 4 GB) / 2 GB))` shown next to the configured `slots` (default 2, D-38); never applied automatically.
- "Affects" for the entry: architecture §4, §7 (dry run), §13 (`doctor`, `provider`), §19 Q2; ADR-004; D-38, D-75, D-78 §2.

### 6. Q4 proposal (C.3) is worded only from A's results

The session states which scan method A measured as reliable and for which binary kinds, every escape A measured (for example `env -i` after the parent exits, Apple platform binaries) and what bounds it (the closed, never reused gateway port), and which build-server variables or profile rules go into builder and check Steps. If A shows that the environment scan does not work on the current macOS, the proposal says so and Q4 stays as it is. Under "Not verified" it records whether #49 and #58 are still open. "Affects": architecture §5, §19 Q4; ADR-005 decision 7; D-63, D-84.

## Risks / Trade-offs

- [`KERN_PROCARGS2` hides the environment of Apple platform binaries, so a reparented `/bin/sh` or `/bin/sleep` is invisible to the scan] → A measures both binary kinds; the proposal names what is not covered and relies on the gateway port bound for it.
- [`KERN_PROCARGS2` behavior differs between macOS versions] → A records the macOS build; the start-of-run self-test (D-84) can include one scan of a known marked non-platform process.
- [The scanner or the harness ends a process that is not the probe's] → the scanner signals nothing; the harness ends only PIDs it spawned; the marker value is unique per Step and matched exactly. No broad `pkill` or `killall`.
- [Third-party source is read as if it were a specification] → every reference is labelled as evidence of a technique; proposals cite our own measurements first.
- [Three proposals arrive at once and stall] → they are independent; the owner can accept, reject or defer each.

## Migration Plan

None. Nothing in the product exists yet. After acceptance, a later session updates the architecture sections and ADRs named in each entry's "Affects" line.

# Proposal

## Why

The owner asked for a comparison of the factory with messagebus.ai, a hosted orchestrator for coding agents. Its client is public under MIT ([Unifinity-Software/messagebus-client](https://github.com/Unifinity-Software/messagebus-client), read at commit `82615a72edf90675685f99a5d10ad3bc24ec74df`), so the comparison could be made against source code instead of screenshots. Three findings touch questions the factory still has open:

- **Q4, escaped processes** (architecture §5 "Process tracking and kill", §19; ADR-005 decision 7). The spike found the marker scan only on an argv stand-in; a scan of process environments "was not tested". The messagebus runner scans the environments of the owner's processes for a per-run marker through `sysctl(KERN_PROCARGS2)` on macOS. Our spike also sets `MSBUILDDISABLENODEREUSE=1` and `DOTNET_CLI_USE_MSBUILD_SERVER=0` in builder Steps, but their effect was never measured ([sandbox-s5.md](../../../docs/spike/findings/sandbox-s5.md)), and the Roslyn compiler server (`UseSharedCompilation`) is not covered at all. The messagebus runner sets all three for every run.
- **Q5, subscription usage** (architecture §2 Provider, §10, §12, §13, §19). `machine.yaml` still holds "provider window limits" to divide usage by, but the spike showed that all three CLIs report a used or remaining fraction per window and a reset time, not a counter. The messagebus capacity contract keeps, per window, a used percent, a status and a reset time, and no counter or configured limit.
- **`doctor` and provider readiness** (architecture §4, §13; ADR-004 `Probe()`; D-75 §2; D-78 §2). The messagebus scanner shows per provider whether the CLI is installed, its version, whether it is on `PATH` and whether its sign-in works, and suggests a slot count from CPU and memory. Our `doctor` and `provider probe` name these checks, and ADR-004 defines what `Probe()` returns, but no document defines what the owner sees per provider or how the local sign-in checks are done.

D-08 stays as it is: the product is not used; this change turns observed ideas into one measurement, one research note and three decision proposals.

## What Changes

This change adds no requirement and decides nothing.

- **A. Spike probe (sub-issue, Attended: no):** measure an orchestrator-side marker scan of process environments through `sysctl(KERN_PROCARGS2)` against the hostile shapes of E11, with non-platform and Apple platform binaries, and measure which .NET build servers outlive a builder Step with and without the three variables, under the builder profile and in an unsandboxed control. Output: `spike/followup/process-marker-scan/` and `docs/spike/findings/followup-process-marker-scan.md`.
- **B. Research note (sub-issue, Attended: no):** replace the short messagebus.ai section of `docs/research-notes.md` with a source-verified summary (what matches our design, what differs, which ideas were taken into this change and which were left out, with reasons). The source map in design.md lists every path the note may cite.
- **C. Three decision proposals (workflow follow-up, not sub-issues):** three `decide` sessions, each appending one `D-NN` entry marked "proposed" to `docs/decisions.md`, with the outlines in design.md §4–§6:
  1. Q5: provider usage is stored as a fraction per window with its reset time; `machine.yaml` keeps only the threshold.
  2. `doctor`: a provider readiness table built from local checks and the adapter's existing `Probe()`, and a slot suggestion shown next to the configured slot count.
  3. Q4: what the kill rule adds after A, worded from A's results.
  They are follow-up sessions, as in `spike-followups-sandbox-auth`, because a `decide` session works on its own `docs/d<nn>-<slug>` branch and only a `decide` session may edit `docs/decisions.md` (session protocol, orchestrator rules).

Left out on purpose, with the reason recorded in B: stopping a running Step when a cap is hit (it contradicts D-28, "a limit stops new work, not calls already running", and needs its own decision if the owner wants it); bare mirrors with `git clone --no-hardlinks` instead of an item worktree (our Step folder has no `.git`, and only the orchestrator runs git); a structured "friction" field in `result.json`; Copilot CLI and OpenCode as providers; writing MCP or skill entries into the owner's own agent settings (D-79).

Phase: **pre-M1**. Only `docs/`, `openspec/` and throwaway `spike/` work (AGENTS.md, D-85). No production code.

## Capabilities

### New Capabilities
None. These are a measurement, a note and decision proposals, not behavior.

### Modified Capabilities
None. The change sets `skip_specs: true` (`openspec/specs/` is empty). Each task carries a "done when" instead of requirement scenarios.

## Impact

- New: `spike/followup/process-marker-scan/**` (throwaway), `docs/spike/findings/followup-process-marker-scan.md`.
- Changed: the messagebus.ai section of `docs/research-notes.md`. Later, by the follow-up `decide` sessions only: `docs/decisions.md` (three appended entries marked "proposed").
- Not changed: `docs/architecture/**` (including the ADRs), accepted decisions, `docs/spike/findings.md`, `spike/harness/**` and earlier `spike/` directories. The architecture is updated only after the owner accepts an entry, by a later session.
- Related open work, not blocked by this change: #49 (S2 rule that denies process information inside the sandbox; the scan in A runs in the orchestrator, outside the sandbox) and #58 (E11 re-run with claude). The Q4 proposal records their state.
- Binding decisions used as inputs: D-08, D-11, D-28, D-38 (slots; dry run spends 0 tokens), D-63, D-66, D-75 §2, D-78 §2, D-79, D-84. ADRs: ADR-004 (`Probe()`), ADR-005 (decision 7, process tracking).
- Values: value 4 (safe by structure) drives A; value 5 (observable) drives the `doctor` table; value 1 (verified outcome per token) keeps every new check free of model calls. Value collision: value 3 (simple) against value 5 (observable) for the `doctor` table; the outline in design.md §5 keeps only columns that change what the factory does.

## GitHub Group

Change slug: `messagebus-lessons`. The Parent Issue body must contain `OpenSpec change: messagebus-lessons`; milestone M0 Spike; two sub-issues (tasks 1.1 and 2.1). Issues and "blocked by" links are created only after the owner approves these artifacts.

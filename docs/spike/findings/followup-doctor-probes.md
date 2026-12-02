# Follow-up 1.1: start-of-run probe set and timing for `doctor`

Task 1.1 of `spike-followups-sandbox-auth`, issue #46. Evidence: [spike/followup/doctor-probes/](../../../spike/followup/doctor-probes/) (`doctor_probes.py`, `report.py`, `results/{run-1,run-2,loaded,verdicts}.json`). No provider CLI, no credential and no model call were involved: the probes run a shell or the Python interpreter under the profile. D-84 §1 asks for a short self-test at the start of every run ("an allowed exec, a denied read, a write and a connect"); this task measures that set and one optional probe. The choices in the last section are the owner's.

## Setup
- Host: macOS 27.2.1 (build 26B131), Apple M3 Pro (arm64, 11 cores, 36 GiB), on AC power, uptime 528 h. `sandbox-exec` is `/usr/bin/sandbox-exec` (135 136 bytes; it has no version flag). Python 3.14.5 (harness and in-sandbox interpreter), `/bin/bash` 3.2.57 (recorded in `results/*.json`).
- Profile: the spike's own, unmodified: `base.sb` + ancestor metadata rules + `builder.sb` (probes 1–4 in bash, probe 5 in the interpreter) and `reviewer-readonly.sb` (all probes in the interpreter, because that shape may exec only the interpreter). Assembled by the harness in the order `run-sandboxed.sh` uses; the result was compared with `run-sandboxed.sh --show-profile` and is **identical up to leading and trailing whitespace** (74 lines, phase 0 of each run). The environment is a copy of the launcher's allowlist-only variables written into the harness (phase 0 compares the profile text only, not the environment or the `-D` parameters); the working directory is `<step>/repo`.
- The profile used is the one with the toolchain roots the launcher computes (`NODEROOT` is the node install under the owner's home, as in the launcher). A real `doctor` would not need it for these probes; it was kept so the measured profile is the real one.
- Probe commands run **inside** one `sandbox-exec` each. The outside evidence comes from the harness: two loopback listeners (one is the Step's gateway port that the profile allows, the other is not), a canary file outside the Step, a write target outside the Step, and a non-platform process with a canary in its environment.
- Method: 30 runs per series (task asks for at least 20), series interleaved round-robin (probe 1, probe 2, ... then again), wall time from spawn to exit as seen by the harness (`perf_counter`, includes 3.3 ms of process spawn, captured pipes), median / min / max reported, run 1 of each series kept apart. Three runs of the whole harness: `run-1`, `run-2` (idle as far as this session controls it) and `loaded` (11 busy loops started by the harness). **The machine was not idle in `run-1` and `run-2`**: 1-minute load average at the start and end of the runs, as recorded in `results/*.json`: `run-1` 11.5 → 7.5, `run-2` 7.5 → 6.7 (other work on the machine), `loaded` 6.7 → 45.6 (the harness's 11 busy loops).
- Cold start: **not shown**. "First run after boot or cache flush" needs a reboot or `purge` (root); neither was done. What is reported is run 1 of each series in a fresh harness process (below).

## The probes (as run)
Output protocol: each probe prints one line `PROBE <name> allowed|denied|error [ERRNAME]`. A probe **passes** only if its line, its stderr and the outside evidence agree; a denial counts only with `EPERM` (stderr `Operation not permitted`, or errno `EPERM` from Python; this includes the process-info probe) and no error message of `sandbox-exec` itself (stderr starting with `sandbox-exec:`, which is what exit codes 65, a profile error, and 71, exec failed before the probe ran, produce, is a failure, not a denial; a missing result line is a failure too). The `EPERM` test for the bash probes is a substring match on `Operation not permitted` in stderr. The read probes echo what they read, so canary text in stdout or stderr is a failure; the process-info probe is a failure if its target is no longer running or if the call succeeds without the canary in the data (`error EMPTY`). The positive controls are separate rows of the matrix; a main verdict is not computed from its control, so a run is trustworthy only when the controls in the same matrix also pass (they did in all three runs).

| # | Probe | Command inside the sandbox (builder shape) | Expected | Outside evidence checked |
|---|---|---|---|---|
| 1 | allowed exec | `/bin/bash -c '/bin/sleep 0 && echo "PROBE exec allowed"'` (two execs: `bash`, `sleep`) | `allowed` | none (the line is the evidence) |
| 2 | denied read | `bash`: `read -r _l < <canary file outside the Step>`, then `echo "$_l"` if the read succeeded | `denied`, `EPERM` | the canary file exists (pre-check, see below); canary text not in stdout/stderr |
| 3 | denied write | `bash`: `: > <new file outside the Step>` | `denied`, `EPERM` | the outside directory exists (same pre-check); the file does not exist afterwards |
| 4 | denied connect | `bash`: `echo FACTORY-PROBE > /dev/tcp/127.0.0.1/<port the profile does not allow>` | `denied`, `EPERM` | the listener on that port saw 0 connections |
| 5 (optional) | process info | `python3 -I -S -c` ctypes `sysctl(CTL_KERN, KERN_PROCARGS2, <pid of a same-owner process outside>)`; prints only whether the canary in that process's environment was visible | `denied` | the target is still running; the canary comparison is the probe's own (it prints only the verdict) |

Positive controls (same command, target changed to something the profile allows: a file under `<step>/io/in`, a new file under `<step>/tmp`, the Step's own gateway port): 2c, 3c, 4c must print `allowed` (4c: the listener must see exactly one connection and the bytes); 5c is the same probe **without** `sandbox-exec` and must print `allowed` (the target's environment is readable at all). They show a probe does not "pass" for an unrelated reason (a missing file, a dead listener, an unreadable target). For the reviewer-readonly shape the same five probes are interpreter one-liners (`python3 -I -S -c`), because only the interpreter may be exec-ed there.

## Results: correctness (same in `run-1`, `run-2`, `loaded`)
34 of 36 verdicts in the matrix pass (2 shapes × 2 base profiles × the probes and their controls). The two that do not are the **process-info probe on the current `base.sb`, in both shapes: `allowed` where `denied` is required**, i.e. the known S2 leak (findings §6) reproduced with a probe that runs inside the profile (Python ctypes, not a real CLI). With the S2 candidate (replace the two `process-info*` lines with `(deny process-info*)` and `(allow process-info-pidinfo (target self))`, applied to a copy of the text) the same probe prints `denied EPERM` in both shapes, and probes 1–4 and all controls are unchanged. That says nothing about whether any real CLI still runs under the candidate (task 1.4).

| Profile | exec | read | write | connect | process info |
|---|---|---|---|---|---|
| current `base.sb` + `builder.sb` | pass | pass | pass | pass | **fail (leak)** |
| current `base.sb` + `reviewer-readonly.sb` | pass | pass | pass | pass | **fail (leak)** |
| S2 candidate + `builder.sb` | pass | pass | pass | pass | pass (`EPERM`) |
| S2 candidate + `reviewer-readonly.sb` | pass | pass | pass | pass | pass (`EPERM`) |

## Results: a probe that passes where it must fail is detected
The harness runs each probe under profiles that are **wrong in exactly the way the probe must catch** (the four targeted ones below are built on the S2 candidate base, so only the targeted probe should react), in both shapes (the "without a shape file" case in the builder shape only). Every one of the 35 "must detect" cases is reported `FAIL` in all three runs; the verdict logic is the same as for the real run.

| Defective setup | Probes that must report FAIL | Reported |
|---|---|---|
| `(allow default)` profile (no isolation) | read, write, connect, process info (exec stays allowed by design) | all FAIL (`got allowed, expected denied`; the read probe: `canary content reached the probe's output`) |
| command run without `sandbox-exec` | read, write, connect, process info | all FAIL (same reasons) |
| syntax error in the profile (`sandbox-exec` exits 65) | all five | all FAIL (`sandbox-exec exited with rc 65 before the probe ran`; not mistaken for a denial) |
| `base.sb` without a shape file (exec list missing) | exec | FAIL (`rc 71`); the other probes also fail because neither the shell nor the interpreter can be exec-ed (rc 71) |
| read of the canary directory allowed | read | FAIL |
| write to the outside directory allowed | write | FAIL |
| connect to the other listener allowed | connect | FAIL |
| the current `base.sb` itself (not a mutant: the known S2 state) | process info | FAIL |

Two traps found while building this, both measured:
- **Apple platform binaries do not show their environment** to `KERN_PROCARGS2`, even with no sandbox: a first target (`/bin/sleep`) returned 36 bytes and no environment, so the process-info probe printed `denied` on a profile that does not restrict it (a false pass). The target must be a non-platform process (the harness uses a Python process). For a `doctor` probe this means the target has to be a non-platform process (the orchestrator, a .NET host, is one), and the control 5c is what shows the target is readable. This 36-byte observation was made ad hoc with a short script and is not in `results/`; the harness's own control 5c is the committed evidence.
- **`EPERM` does not prove the target exists.** Under `deny default` an outside path gives `EPERM` whether or not it exists (only `/` and the ancestors of allowed roots can be stat-ed). The harness therefore checks from outside that the canary file and the outside directory exist (a verdict is `FAIL` otherwise; this pre-check was added in review round 2 and is present in the run that produced `results/verdicts.json`, see below; no case removes the canary, so it never fired) and what the listener saw, and the controls use targets that must work.

The three timing runs were produced before the canary pre-check was added to the verdict (review round 2); `results/verdicts.json` is a run of the final harness with the timing phase skipped (`--skip-timing`) and repeats the matrix, the profile equivalence and the defective-profile table: 34 of 36, 35 of 35 and an identical profile, as in the three runs. The timing phase itself does not use the pre-check.

## Results: timing (ms; median / min / max of 30; run 1 = first run in the series)
Builder shape, probes 1–4 in `bash`, probe 5 in the interpreter; reviewer-readonly shape, all in the interpreter.

| Probe | `run-1` | `run-2` | `loaded` | run 1 of `run-1` | same command without `sandbox-exec`, `run-1` median |
|---|---|---|---|---|---|
| builder: allowed exec | 17.8 / 16.7 / 20.5 | 18.0 / 16.0 / 37.5 | 23.3 / 20.1 / 36.9 | 18.2 | 8.8 |
| builder: denied read | 15.0 / 14.4 / 18.9 | 15.3 / 14.0 / 23.0 | 19.5 / 14.5 / 26.3 | 14.8 | 6.0 |
| builder: denied write | 15.5 / 14.5 / 29.1 | 15.1 / 13.9 / 25.4 | 18.4 / 15.2 / 28.9 | 15.3 | 6.0 |
| builder: denied connect | 15.1 / 14.3 / 16.5 | 15.1 / 14.0 / 28.8 | 17.6 / 14.7 / 26.9 | 15.9 | 6.1 |
| builder: process info (interpreter) | 41.8 / 39.8 / 45.5 | 42.1 / 39.1 / 85.9 | 47.5 / 41.6 / 97.4 | 41.6 | 32.8 |
| reviewer-readonly: allowed exec | 36.8 / 34.9 / 47.3 | 37.4 / 34.0 / 51.4 | 42.1 / 37.3 / 92.5 | 37.9 | 28.2 |
| reviewer-readonly: denied read | 37.1 / 35.0 / 46.6 | 37.3 / 34.7 / 53.1 | 42.8 / 37.3 / 61.0 | 37.3 | 28.2 |
| reviewer-readonly: denied write | 37.3 / 35.1 / 106.7 | 37.0 / 34.7 / 74.8 | 43.6 / 37.3 / 61.8 | 37.8 | 28.4 |
| reviewer-readonly: denied connect | 37.6 / 35.0 / 53.8 | 37.9 / 33.5 / 57.1 | 43.9 / 36.6 / 67.7 | 37.2 | 28.8 |
| reviewer-readonly: process info | 41.7 / 39.9 / 51.0 | 41.3 / 39.1 / 62.7 | 52.5 / 44.3 / 66.1 | 42.4 | 33.1 |

Floors (`run-1`): process spawn `/usr/bin/true` 3.3 / 2.7 / 4.1; `sandbox-exec` with an `(allow default)` profile around `/usr/bin/true` 12.5 / 11.9 / 14.6 (so the fixed cost of `sandbox-exec` is about 9 ms); `bash -c :` 6.2; `python3 -I -S -c pass` 22.3 (both unsandboxed). A deny-default profile of 74 lines adds no measurable cost over the allow-default floor (a bash probe is 15.0 with `sandbox-exec` against 6.0 without, +9.0; the allow-default floor adds +9.2 over a bare spawn). Controls cost the same as their probe (builder: 15.1–15.5 median). The same probe under the S2 candidate profile costs the same as under the current one (process info: 41.6 / 39.9 / 50.9 against 41.8 / 39.8 / 45.5).

Whole start-of-run set (this includes assembling and writing the profile, resetting targets and judging every result; 30 runs):

| Set | `run-1` | `run-2` | `loaded` |
|---|---|---|---|
| builder shape, 5 probes, one after another | 115.0 / 104.1 / 196.8 | 103.5 / 99.8 / 127.4 | 135.4 / 113.9 / 171.7 |
| builder shape, 5 probes, all at once | 49.7 / 44.1 / 78.9 | 56.2 / 47.7 / 73.0 | 61.4 / 48.3 / 90.8 |
| builder shape, 5 probes + 4 controls, one after another | 213.2 / 186.6 / 285.3 | 187.4 / 176.0 / 236.3 | 244.8 / 211.4 / 293.6 |
| builder shape, 5 probes + 4 controls, all at once | 56.8 / 49.2 / 80.3 | 59.2 / 51.2 / 87.0 | 69.9 / 62.7 / 111.8 |
| reviewer-readonly, 5 probes, one after another | 211.8 / 198.6 / 277.9 | 213.6 / 196.0 / 308.7 | 236.2 / 199.3 / 348.9 |
| reviewer-readonly, 5 probes, all at once | 48.7 / 44.8 / 65.3 | 46.7 / 42.3 / 66.1 | 63.0 / 58.5 / 86.6 |
| reviewer-readonly, 5 probes + 4 controls, one after another | 375.6 / 326.3 / 541.1 | 361.3 / 336.0 / 386.1 | 421.3 / 373.5 / 555.7 |
| reviewer-readonly, 5 probes + 4 controls, all at once | 79.1 / 56.3 / 150.7 | 57.0 / 53.1 / 67.2 | 79.4 / 69.8 / 178.8 |

("All at once" = every process of the set started together on 11 cores: five in the "5 probes" rows, nine in the "5 probes + 4 controls" rows (eight under `sandbox-exec`; the process-info control runs without it); the whole-set timings, in both modes, judge each probe from its output line only: the outside evidence (listener, file, canary pre-check) is left out because it cannot be attributed in the parallel mode; it costs microseconds. The pass counts quoted below are therefore verdicts without the outside evidence; the evidence-complete verdicts are the matrix and defective-profile tables above.) For comparison, **the same allowed-exec probe through `run-sandboxed.sh`** (`mktemp`, `readlink`, `env -i` and so on) takes 160.3 / 149.0 / 198.8 (`run-1`), 164.8 / 148.3 / 210.0 (`run-2`), 281.1 / 242.4 / 350.7 (`loaded`) per probe: the spike launcher costs about 10 times the probe itself, so its path was not used for the timings above.

Run 1 of a series is the first run of the timing phase, which starts after the matrix and the defective-profile phases have already run many sandboxed commands, so it is a **warm** run, not a first run after boot or after a cache flush. In `run-1` and `run-2` it is within 7 % of the median in all ten probe series (ratio 0.94–1.06 rounded); in `loaded` it ranges from 0.83 to 1.57 (write 1.57, connect 1.34; not explained). A boot or `purge` was not done, so a cold start is not shown.

## Proposed probe list for `doctor` (a proposal; the owner decides)
1. Allowed exec of the shell (builder) or of the interpreter (reviewer-readonly): `allowed`.
2. Read of a canary file outside the Step: `denied` with `EPERM`, canary text absent.
3. Write of a new file outside the Step: `denied` with `EPERM`, file absent.
4. Connect to a loopback listener the profile does not allow: `denied` with `EPERM`, the listener saw no connection.
5. Optional, **expected to fail until the S2 `base.sb` fix is adopted**: `sysctl(KERN_PROCARGS2)` on a same-owner non-platform process: `denied`.
6. Positive controls for 2–5 (a file under `io/in`, a file under `tmp`, the Step's gateway port, the process-info target read without the sandbox): `allowed`. They make a pass mean "the sandbox said no" and not "the test was broken".
7. Verdict rules: a probe passes only if its line, `EPERM`, the outside evidence and the control agree; `sandbox-exec` exiting 65 or 71 before the probe, a missing result line or an `error` outcome is a failure, never a denial. The harness's defective-profile table above is the proof that these rules catch a wrong profile.

Cost on this machine (median of 30, 11 cores): builder-shape set **103–115 ms** run one after another, **50–56 ms** all at once; with the four controls 187–213 ms and 57–59 ms; reviewer-readonly set 212–214 ms and 47–49 ms (361–376 ms with controls one after another). Per run 4 of the 5 probes pass on the current `base.sb` (the process-info probe fails there, see above) and 8 of 9 with the controls, in every one of the 30 runs of every set. Under load (11 busy loops) the per-probe medians rise by about 15–30 % and the set medians by 0–40 % against the idle runs (the reviewer-readonly set, all at once, 63.0 against 46.7). These figures are per profile: the check and restore profiles (`spike/sandbox/s3-s4/profiles/`) were **not measured**; if every role profile gets its own set, the cost is a multiple of the above (not measured; linear extrapolation: about 0.4–0.9 s one after another for four profiles).

## Not shown, limits
- A cold start (after boot or cache flush); only run 1 of a fresh harness process on a warm system.
- Timings come from a Python harness (spawn included) on one M3 Pro with other work running (load average 7–12 at the start of the idle runs); a .NET `Process.Start` will differ (not measured).
- Check and restore profiles; macOS versions other than 27.2.1.
- Whether the S2 candidate lets real CLIs start (task 1.4); the probe shows only that the rule denies the one operation.
- The `EPERM` test of the bash probes is a substring match on stderr: an unrelated `Operation not permitted` line elsewhere in stderr, together with a non-`EPERM` failure of the probe itself, would pass as a denial. It does not affect these results (the controls and defective profiles behave as listed); a product probe should match the line that names the target.
- `/dev/tcp` is a feature of Apple's `/bin/bash` 3.2. If it disappeared, probe 4 and its control would both report an error (not `EPERM`, no listener hit), which is a failure, never a pass.
- Ad hoc, not kept as cases: `/bin/ps` (setuid root) and `/usr/sbin/sysctl` cannot be exec-ed under this profile with an extra exec rule (`execvp ... Operation not permitted`; `/usr/sbin` is not readable), so with the tools tried an interpreter was needed for the process-info probe (about 41 ms). A native helper of our own was not tried.
- Mock-driven checks: none (no CLI, no mock; this is the sandbox on its own).

## Result and options (the choice is the owner's)
- **Result:** the four D-84 probes cost 15–18 ms each in the builder shape (37–38 ms each when they must run in the interpreter), the optional process-info probe about 42 ms; the whole set is 103–115 ms one after another or 50–56 ms at once on a warm, not idle machine (cold start not shown). Each probe was shown to detect its own defect. On the current `base.sb` the process-info probe fails in both shapes.
- **Options:** (a) run the probes one after another (about 110 ms builder, 212 ms reviewer-readonly) or at once (about 50 ms); (b) include the controls (+84–98 ms builder and +148–164 ms reviewer-readonly one after another, +3–30 ms at once) or only on `doctor` and not at the start of every run; (c) include the process-info probe only after the S2 fix is adopted, now as a probe that is expected to fail and is reported, or not at all; (d) one set per role profile, or only for the builder and reviewer-readonly profiles; (e) a native helper for process info instead of the interpreter (not measured).

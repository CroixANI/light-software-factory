# Follow-up 1.1: start-of-run probe set and timing for `doctor`

Task 1.1 of `spike-followups-sandbox-auth`, issue #46. Evidence: [spike/followup/doctor-probes/](../../../spike/followup/doctor-probes/) (`doctor_probes.py`, `report.py`, `results/{run-1,run-2,loaded}.json`). No provider CLI, no credential and no model call were involved: the probes run a shell or the Python interpreter under the profile. D-84 §1 asks for a short self-test at the start of every run ("an allowed exec, a denied read, a write and a connect"); this task measures that set and one optional probe. The choices in the last section are the owner's.

## Setup
- Host: macOS 27.2.1 (build 26B131), Apple M3 Pro (arm64, 11 cores, 36 GiB), on AC power, uptime 528 h. `sandbox-exec` is `/usr/bin/sandbox-exec` (135 136 bytes; it has no version flag). Python 3.14.5 (harness and in-sandbox interpreter), `/bin/bash` 3.2.57.
- Profile: the spike's own, unmodified: `base.sb` + ancestor metadata rules + `builder.sb` (probes 1–4 in bash, probe 5 in the interpreter) and `reviewer-readonly.sb` (all probes in the interpreter, because that shape may exec only the interpreter). Assembled by the harness in the order `run-sandboxed.sh` uses; the result was compared with `run-sandboxed.sh --show-profile` and is **identical** (74 lines, phase 0 of each run). The environment is the launcher's allowlist-only environment; the working directory is `<step>/repo`.
- The profile used is the one with the toolchain roots the launcher computes (`NODEROOT` is the node install under the owner's home, as in the launcher). A real `doctor` would not need it for these probes; it was kept so the measured profile is the real one.
- Probe commands run **inside** one `sandbox-exec` each. The outside evidence comes from the harness: two loopback listeners (one is the Step's gateway port that the profile allows, the other is not), a canary file outside the Step, a write target outside the Step, and a non-platform process with a canary in its environment.
- Method: 30 runs per series (task asks for at least 20), series interleaved round-robin (probe 1, probe 2, ... then again), wall time from spawn to exit as seen by the harness (`perf_counter`, includes 3.3 ms of process spawn, captured pipes), median / min / max reported, run 1 of each series kept apart. Three runs of the whole harness: `run-1`, `run-2` (idle as far as this session controls it) and `loaded` (11 busy loops started by the harness). **The machine was not idle in `run-1` and `run-2`**: load average 6–9 (other sessions of the owner's tooling); `loaded` pushed it to 68 for about a minute.
- Cold start: **not shown**. "First run after boot or cache flush" needs a reboot or `purge` (root); neither was done. What is reported is run 1 of each series in a fresh harness process (below).

## The probes (as run)
Output protocol: each probe prints one line `PROBE <name> allowed|denied|error [ERRNAME]`. A probe **passes** only if its line, its stderr and the outside evidence agree; a denial counts only with `EPERM` (stderr `Operation not permitted`, or errno `EPERM` from Python) and an exit of `sandbox-exec` that is not its own error (65 profile error, 71 exec failed before the probe ran are failures, not denials). The canary content must not reach stdout or stderr.

| # | Probe | Command inside the sandbox (builder shape) | Expected | Outside evidence checked |
|---|---|---|---|---|
| 1 | allowed exec | `/bin/bash -c '/bin/sleep 0 && echo "PROBE exec allowed"'` (two execs: `bash`, `sleep`) | `allowed` | none (the line is the evidence) |
| 2 | denied read | `bash`: `read -r _ < <canary file outside the Step>` | `denied`, `EPERM` | canary text not in stdout/stderr |
| 3 | denied write | `bash`: `: > <new file outside the Step>` | `denied`, `EPERM` | the file does not exist afterwards |
| 4 | denied connect | `bash`: `echo FACTORY-PROBE > /dev/tcp/127.0.0.1/<port the profile does not allow>` | `denied`, `EPERM` | the listener on that port saw 0 connections |
| 5 (optional) | process info | `python3 -I -S -c` ctypes `sysctl(CTL_KERN, KERN_PROCARGS2, <pid of a same-owner process outside>)`; prints only whether the canary in that process's environment was visible | `denied` | the target's canary is not in the output |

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
The harness runs each probe under profiles that are **wrong in exactly the way the probe must catch** (S2 candidate as the base, so only the targeted probe should react), in both shapes. Every one of the 35 "must detect" cases is reported `FAIL` in all three runs; the verdict logic is the same as for the real run.

| Defective setup | Probes that must report FAIL | Reported |
|---|---|---|
| `(allow default)` profile (no isolation) | read, write, connect, process info (exec stays allowed by design) | all FAIL (`got allowed, expected denied`) |
| command run without `sandbox-exec` | read, write, connect, process info | all FAIL |
| syntax error in the profile (`sandbox-exec` exits 65) | all five | all FAIL (`sandbox-exec exited with rc 65 before the probe ran`; not mistaken for a denial) |
| `base.sb` without a shape file (exec list missing) | exec | FAIL (`rc 71`); the other probes also fail because `bash` cannot be exec-ed |
| read of the canary directory allowed | read | FAIL |
| write to the outside directory allowed | write | FAIL |
| connect to the other listener allowed | connect | FAIL |
| the current `base.sb` itself (not a mutant: the known S2 state) | process info | FAIL |

Two traps found while building this, both measured:
- **Apple platform binaries do not show their environment** to `KERN_PROCARGS2`, even with no sandbox: a first target (`/bin/sleep`) returned 36 bytes and no environment, so the process-info probe printed `denied` on a profile that does not restrict it (a false pass). The target must be a non-platform process (the harness uses a Python process). For the product this means the target for `doctor` should be a process that looks like the orchestrator (a .NET host is not a platform binary), and the control 5c is what shows the target is readable.
- **`EPERM` does not prove the target exists.** Under `deny default` an outside path gives `EPERM` whether or not it exists (only `/` and the ancestors of allowed roots can be stat-ed). The harness therefore checks the canary file and the listener from outside, and the controls use targets that must work.

## Results: timing (ms; median / min / max of 30; run 1 = first run in the series)
Builder shape, probes 1–4 in `bash`, probe 5 in the interpreter; reviewer-readonly shape, all in the interpreter.

| Probe | `run-1` | `run-2` | `loaded` | run 1 of `run-1` | same command without `sandbox-exec`, `run-1` median |
|---|---|---|---|---|---|
| builder: allowed exec | 17.2 / 15.9 / 30.8 | 18.0 / 16.3 / 21.8 | 25.7 / 17.9 / 30.9 | 17.0 | 8.2 |
| builder: denied read | 14.6 / 13.5 / 17.0 | 15.6 / 13.9 / 21.4 | 19.6 / 15.3 / 27.9 | 13.8 | 5.7 |
| builder: denied write | 14.9 / 13.2 / 26.3 | 15.4 / 13.8 / 17.3 | 18.9 / 14.9 / 38.6 | 14.0 | 5.6 |
| builder: denied connect | 14.5 / 13.1 / 22.4 | 14.8 / 13.3 / 17.6 | 20.9 / 15.6 / 26.1 | 14.4 | 5.7 |
| builder: process info (interpreter) | 41.4 / 37.8 / 50.1 | 42.5 / 37.5 / 48.2 | 50.5 / 41.6 / 73.0 | 44.2 | 32.0 |
| reviewer-readonly: allowed exec | 36.5 / 32.8 / 72.8 | 37.8 / 35.1 / 45.6 | 43.5 / 37.5 / 61.6 | 51.9 | 27.5 |
| reviewer-readonly: denied read | 36.4 / 33.3 / 52.3 | 38.0 / 35.2 / 42.5 | 45.7 / 39.1 / 69.2 | 44.5 | 27.9 |
| reviewer-readonly: denied write | 36.5 / 33.0 / 44.3 | 37.4 / 35.0 / 44.9 | 46.3 / 37.4 / 58.1 | 37.4 | 28.1 |
| reviewer-readonly: denied connect | 36.9 / 33.4 / 45.6 | 37.8 / 35.1 / 43.3 | 45.7 / 37.3 / 134.2 | 39.2 | 28.1 |
| reviewer-readonly: process info | 41.5 / 37.9 / 67.2 | 42.9 / 39.9 / 51.1 | 48.8 / 43.2 / 136.3 | 42.6 | 32.6 |

Floors (same runs): process spawn `/usr/bin/true` 3.3 / 2.6 / 5.5; `sandbox-exec` with an `(allow default)` profile around `/usr/bin/true` 12.5 / 11.4 / 14.9 (so the fixed cost of `sandbox-exec` is about 9 ms); `bash -c :` 5.9; `python3 -I -S -c pass` 22.4 (unsandboxed). A deny-default profile of 74 lines adds no measurable cost over the allow-default floor (a bash probe is 14.5 with `sandbox-exec` against 5.7 without, +8.8; the allow-default floor adds +9.2 over a bare spawn). Controls cost the same as their probe (builder: 14.9–15.2 median).

Whole start-of-run set (this includes assembling and writing the profile, resetting targets and judging every result; 30 runs):

| Set | `run-1` | `run-2` | `loaded` |
|---|---|---|---|
| builder shape, 5 probes, one after another | 114.8 / 111.5 / 123.1 | 112.4 / 106.8 / 268.1 | 126.9 / 102.8 / 173.2 |
| builder shape, 5 probes, all at once | 47.4 / 42.3 / 52.5 | 52.5 / 46.0 / 68.7 | 59.9 / 50.5 / 76.0 |
| builder shape, 5 probes + 4 controls, one after another | 178.4 / 168.9 / 266.8 | 200.1 / 192.2 / 295.7 | 231.0 / 198.4 / 260.1 |
| builder shape, 5 probes + 4 controls, all at once | 52.5 / 46.0 / 67.3 | 53.0 / 48.1 / 70.7 | 67.0 / 52.9 / 91.8 |
| reviewer-readonly, 5 probes, one after another | 206.9 / 187.6 / 222.5 | 207.5 / 194.3 / 240.2 | 233.8 / 202.5 / 310.8 |
| reviewer-readonly, 5 probes, all at once | 47.1 / 42.7 / 76.7 | 49.4 / 42.1 / 69.5 | 61.4 / 54.7 / 83.9 |
| reviewer-readonly, 5 probes + 4 controls, one after another | 368.6 / 326.4 / 583.3 | 365.6 / 347.2 / 403.3 | 420.5 / 370.9 / 495.1 |
| reviewer-readonly, 5 probes + 4 controls, all at once | 66.5 / 59.2 / 80.5 | 60.7 / 52.6 / 71.0 | 75.0 / 66.0 / 109.3 |

("All at once" = five processes started together on 11 cores; the outside evidence of the connect and write probes is not attributed per probe in that mode, so the figure shows the wall-time cost only.) For comparison, **the same allowed-exec probe through `run-sandboxed.sh`** (`mktemp`, `readlink`, `env -i` and so on) takes 165.1 / 146.8 / 200.1 (`run-1`), 162.9 (`run-2`), 282.5 (`loaded`) per probe: the spike launcher is not a suitable start-of-run path, about 10 times the cost of the probe itself.

Run 1 of each series in `run-1` (a fresh harness process, warm system): within 7 % of the median except the reviewer-shape allowed exec (51.9 against 36.5, +42 %, the first interpreter start) and read (44.5 against 36.4, +22 %). Nothing in the logs shows a cold-cache penalty beyond that; a boot or `purge` was not done, so "cold" is not shown.

## Proposed probe list for `doctor` (a proposal; the owner decides)
1. Allowed exec of the shell (builder) or of the interpreter (reviewer-readonly): `allowed`.
2. Read of a canary file outside the Step: `denied` with `EPERM`, canary text absent.
3. Write of a new file outside the Step: `denied` with `EPERM`, file absent.
4. Connect to a loopback listener the profile does not allow: `denied` with `EPERM`, the listener saw no connection.
5. Optional, **expected to fail until the S2 `base.sb` fix is adopted**: `sysctl(KERN_PROCARGS2)` on a same-owner non-platform process: `denied`.
6. Positive controls for 2–5 (a file under `io/in`, a file under `tmp`, the Step's gateway port, the process-info target read without the sandbox): `allowed`. They make a pass mean "the sandbox said no" and not "the test was broken".
7. Verdict rules: a probe passes only if its line, `EPERM`, the outside evidence and the control agree; `sandbox-exec` exiting 65 or 71 before the probe, a missing result line or an `error` outcome is a failure, never a denial. The harness's defective-profile table above is the proof that these rules catch a wrong profile.

Cost on this machine (median of 30, 11 cores): builder-shape set about **115 ms** run one after another, about **50 ms** all at once; with the four controls about 180–200 ms and about 53 ms; reviewer-readonly set about 207 ms and about 48 ms (370 ms with controls one after another). Under load (11 busy loops) the per-probe medians rise by about 20–50 % and the set medians by about 10–30 %. These are per profile: the check and restore profiles (`spike/sandbox/s3-s4/profiles/`) were **not measured**; if every role profile gets its own set, the cost is a multiple of the above (not measured, linear extrapolation: under 1 s one after another for four profiles).

## Not shown, limits
- A cold start (after boot or cache flush); only run 1 of a fresh harness process on a warm system.
- Timings come from a Python harness (spawn included) on one M3 Pro with other work running (load 6–9); a .NET `Process.Start` will differ by a few milliseconds.
- Check and restore profiles; macOS versions other than 27.2.1.
- Whether the S2 candidate lets real CLIs start (task 1.4); the probe shows only that the rule denies the one operation.
- `/dev/tcp` is a feature of Apple's `/bin/bash` 3.2. If it disappeared, probe 4 and its control would both report an error (not `EPERM`, no listener hit), which is a failure, never a pass.
- Ad hoc, not kept as cases: `/bin/ps` (setuid root) and `/usr/sbin/sysctl` cannot be exec-ed under this profile with an extra exec rule (`execvp ... Operation not permitted`; `/usr/sbin` is not readable), so a process-info probe with a native tool is not available; an interpreter is needed (about 41 ms). A native helper was not tried.
- Mock-driven checks: none (no CLI, no mock; this is the sandbox on its own).

## Result and options (the choice is the owner's)
- **Result:** the four D-84 probes cost about 14–17 ms each in the builder shape (36–38 ms each when they must run in the interpreter), the optional process-info probe about 41 ms; the whole set is 115 ms one after another or about 50 ms at once, without a measurable cold-cache effect on a warm system. Each probe was shown to detect its own defect. On the current `base.sb` the process-info probe fails in both shapes.
- **Options:** (a) run the probes one after another (about 115 / 207 ms) or at once (about 50 ms); (b) include the controls (+65–160 ms one after another, +5–20 ms at once) or only on `doctor` and not at the start of every run; (c) include the process-info probe only after the S2 fix is adopted, now as a probe that is expected to fail and is reported, or not at all; (d) one set per role profile, or only for the builder and reviewer-readonly profiles; (e) a native helper for process info instead of the interpreter (not measured).

# Start-of-run probe set for `doctor`, timed (task 1.1 of `spike-followups-sandbox-auth`)

Throwaway. Python 3 stdlib only, macOS only. Findings: [docs/spike/findings/followup-doctor-probes.md](../../../docs/spike/findings/followup-doctor-probes.md).

```bash
python3 spike/followup/doctor-probes/doctor_probes.py --runs 30 --tag run-1            # writes results/run-1.json
python3 spike/followup/doctor-probes/doctor_probes.py --runs 30 --tag loaded --load 11 # with 11 busy loops (loads the machine for about a minute)
python3 spike/followup/doctor-probes/report.py run-1                                  # markdown tables from results/<tag>.json
```

- `doctor_probes.py`: builds the profile exactly as `spike/harness/sandbox/run-sandboxed.sh` does (checked: identical up to leading and trailing whitespace, phase 0), then runs the
  five probes (allowed exec, denied read, denied write, denied connect, process info), their positive controls, the mutants (profiles that are wrong on
  purpose, to show each probe detects its defect) and the timing. `spike/harness/**` is read, never changed. The S2 candidate (two `process-info` lines of
  `base.sb`) is applied to a copy of the text at run time, not stored.
- `results/*.json`: output of the runs quoted in the findings (`run-1`, `run-2`, `loaded`: timing; `verdicts`: final harness, verdicts only), local paths replaced by placeholders. Raw material (step folder, canary files,
  assembled profiles) stays in the git-ignored `spike/work/doctor-probes/`.
- `report.py`: formatting only.

Nothing here reads credentials, the Keychain or the owner's home. The canary files are created by the harness under `spike/work/`; the process-info target is a
Python process the harness starts itself with a random canary in its environment.

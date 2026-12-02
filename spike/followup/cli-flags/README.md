# cli-flags (task 2.1, issue #53, change `spike-followups-sandbox-auth`)

Throwaway. Lists and observes which flags and variables exist in the installed `claude`, `codex` and `agy`, **without a model call or a credential**.

- `probe.sh <work-root> <out-file>`: the whole probe. `<work-root>` is a git-ignored scratch directory (a Step folder from `spike/harness/build-step-folder.sh`, extracted `strings` output and the generated codex schema bundle go there).
- `run-probe.sh <claude|codex|agy> <step> [--mach NAME]... [--env NAME=VALUE]... -- <args>`: runs one CLI under the spike profile (`base.sb` plus that CLI's fragment from `spike/claude`, `spike/codex`, `spike/gemini`) with an empty adapter-owned `HOME`, an allowlist-only environment, no credential and a gateway port nothing listens on.
- `strings-ctx.py`, `schema-extract.py`, `help-block.py`: print context around a pattern in `strings` output; summarize the codex app-server schema bundle; print one option's whole help block (run with `python3 -I`).
- Every execution of a CLI goes through `run-probe.sh`. Do not add a control outside Seatbelt without the owner's consent (see the findings, "Setup").
- `results.txt`: the sanitized transcript of the last run (local paths replaced). The findings are in [../../../docs/spike/findings/followup-cli-flags.md](../../../docs/spike/findings/followup-cli-flags.md).

Re-run: `spike/followup/cli-flags/probe.sh spike/work/cli-flags /tmp/cli-flags-results.txt` (about 20 s). Only help, version, feature-listing and config-validation commands, a schema generator and `strings` are run; no sign-in, no `doctor`, the print-mode calls (`claude -p`) have no credential and no reachable gateway, so they stop at `Not logged in` (see the findings, "Setup").

# sandbox_init fallback launcher (follow-up task 1.2, issue #47)

Throwaway measurement of a fallback for the deprecated `/usr/bin/sandbox-exec`. Result and options: [docs/spike/findings/followup-sandbox-init.md](../../../docs/spike/findings/followup-sandbox-init.md). Nothing here is product code.

| File | What it is |
|---|---|
| `sbinit.c` (49 lines), `build.sh` | The launcher. Same command line as `sandbox-exec` (`-f profile`, `-D K=V`, command), so an existing launcher only swaps the binary name. Builds into the git-ignored `spike/work/sandbox-init/`. |
| `run-sets.sh exec\|init s12\|s34` | Runs the archived S1-S2 / S3-S4 hostile-probe sets (S1-S2: reviewer-readonly and builder; S3-S4: those two plus check-step and restore) through either binary. Copies the originals into `spike/work/`, the originals and their results are not touched. |
| `compare.py` | Compares the verdicts of two result trees; exit 0 no difference, 1 difference, 2 nothing to compare. |
| `claude-fd3.sh`, `auth-mock.mjs` | The claude fd 3 route with a dummy token on a pipe, against a mock that logs only whether an `Authorization` header arrived. The `claude` binary is started only under the profile with an empty Step `HOME` (also for `--version`). |
| `api-probe.c`, `misc.sh` | Which libsandbox entry points accept what; error codes, nesting, start-up cost, signing. |
| `results/*.txt` | The outputs quoted in the findings (no raw logs, no tokens, no local paths). |

Reproduce (macOS, Xcode command line tools, python3, node >= 22, optionally `claude`):

```bash
cd spike/followup/sandbox-init
for set in s12 s34; do for mode in exec init; do ./run-sets.sh $mode $set; done; python3 compare.py ../../work/si-$set-exec/results ../../work/si-$set-init/results; done
./claude-fd3.sh
./misc.sh
```
Run the sets one after another (S3-S4 uses fixed local ports).

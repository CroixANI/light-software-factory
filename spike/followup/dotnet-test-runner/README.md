# Task 1.6: in-process `dotnet test` runner, builder exec-list extension (follow-up spike, issue #51)

Throwaway. `./run-1.6.sh` builds a Step folder under a short root (`/private/tmp/lsf-t16`), fills a read-only NuGet cache (setup, NOT sandboxed, one online fill
from nuget.org: `xunit.v3` and `Microsoft.CodeAnalysis.*` are not in a default global-packages folder), then runs the matrix under the spike's `builder.sb`
(unchanged, from `spike/harness/sandbox/`) with the empty-environment launcher. Excerpts: `results/` (paths replaced). Findings: `docs/spike/findings/followup-dotnet-test-runner.md`.

- `launcher.sh`, `run.sh`: copies of the S5 ones (the harness files stay untouched). `setup.sh`: Step folder, fixtures, cache (restored with `-nodeReuse:false`, so no MSBuild node stays on the host), an owned copy of the apphost template.
- `fixtures/`: `single` (one xunit v3 test project, native in-process runner), `mtp` (the same with `UseMicrosoftTestingPlatformRunner=true`), `multi` (solution: library + test project), `shapes` (solution: a Roslyn analyzer and source generator project + test project that uses both). `global.json` selects the Microsoft.Testing.Platform mode of `dotnet test` (SDK 10).
- `profiles/`: candidate fragments appended after `builder.sb`. `extra-dotnet-restore.sb` is the S5 restore rule (copy). `extra-builder-execlist.sb` is the exec list extension (c). `extra-git-shim.sb` and `extra-git-direct.sb` are the two ways to make `git` work. `extra-unix-socket-step-tmp.sb` is an extra measurement for `dotnet test` (it did not help). No loopback rule is used anywhere: part (b) of the task is not run because (a) passed.
- Mock-free: no CLI and no model call. The runs show what the sandbox does to a worker's tool shell, not that any provider accepts a credential.

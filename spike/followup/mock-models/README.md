# Scripted mock models for claude and codex (spike followup 1.3, throwaway)

Two fake model endpoints on `127.0.0.1` that play a scenario file, so a real provider CLI runs its real tool shell under the spike's profiles without a provider credential, quota or network. agy keeps using `spike/gemini/mock-api.mjs`. Findings: [docs/spike/findings/followup-mock-models.md](../../../docs/spike/findings/followup-mock-models.md).

| File | What |
|---|---|
| `mock-anthropic.mjs` | fake Anthropic messages API for `claude -p` (`ANTHROPIC_BASE_URL=http://127.0.0.1:<port>`, test-only) |
| `mock-responses.mjs` | fake OpenAI Responses API for `codex exec` (`model_providers.<id>.base_url=http://127.0.0.1:<port>/v1`) |
| `common.mjs` | scenario file, one JSON log line per request, optional private request dump |
| `run-mock.sh` | one run of a real CLI against a mock: new Step folder (`spike/work/`, git-ignored), builder profile (`builder.sb` + `--extra-sb` files), dummy credential, mock started and stopped |
| `run-matrix.sh`, `logs-matrix.txt` | the measurement matrix of the findings and its content-free output |
| `summarize.py` | one summary line per run (fixed fields only) |
| `make-dummy-auth.py` | writes a fabricated codex `auth.json` (JWT-shaped dummies, nothing real) |
| `scenarios/*.json` | the scenarios used; `profiles/codex-zsh.sb`: the one extra exec rule codex needs under `builder.sb` |

## Scenario file
A JSON array, one turn per **main** model request, in order; afterwards every request gets the text `mock-done`. `status:<http code>` instead of a file answers every request with that error.
```
{"text":"hello"}                                 a text turn
{"shell":"echo $((6*7))","expect":"42"}          a call of the CLI's own shell tool (claude: Bash; codex: exec/shell_command/exec_command/shell, picked from the request's tool list)
{"shell":"..","wait_ms":300000}                  how long the call may run before the CLI hands back a partial result (claude: Bash `timeout`, max 600000, unset = 120000; codex: unset = 120000, polled)
{"call":{"name":"Bash","args":{"command":"id"}}} a raw tool call
{"status":429,"retry_after":1}                   an HTTP error with the API's own error body
{"truncated":true} | {"hang":true}               a stream that stops without its finish event | a request that is never answered
optional "delay_ms":N on any turn
```
For slow commands also give `run-mock.sh --timeout` a value above `wait_ms` (its default is 60 s). claude's Bash tool itself refused a command starting with `sleep 140;`.
`expect` is checked against the **tool-result text of the next request only** (not the echoed command, which sits in the history too); only the boolean `expect_ok` is logged.

## Log (stdout of the mock)
One JSON line per request: `n`, `method`, `path` (no query), `bytes`, `auth` (the **scheme** of the credential header: `bearer`, `basic`, `x-api-key`, `other` or `none`; never its value), a few shape fields (`model`, `stream`, counts, `last_result_bytes`), `turn`, `reply`. Proxy `CONNECT`s are answered `200` and dropped after 3 s (the mock doubles as a gateway port) and logged as `{"ev":"connect","target":"host:port"}`. **Never bodies, never other headers.**
`MOCK_DUMP=<dir>` writes request body *n* to `<dir>/req-<n>.bin` (mode 0600; `run-mock.sh --dump DIR` gives each run its own `DIR/<run id>/`). The directory must be private and **outside the repository**: bodies hold the prompt and what the tool shell printed. `run-mock.sh --dump DIR` refuses a directory inside the repository.
The CLIs' own session files (codex rollout, claude transcript) under `<step>/home` also hold request content: they live in git-ignored `spike/work/` and are removed at the end of a run, except with `--keep` or after a kill -9.

## Run
```bash
spike/followup/mock-models/run-mock.sh --cli claude --scenario spike/followup/mock-models/scenarios/shell-echo.json --summary
spike/followup/mock-models/run-mock.sh --cli codex  --scenario spike/followup/mock-models/scenarios/shell-echo.json --extra-sb spike/codex/shell.sb   # codex: see the findings
spike/followup/mock-models/run-matrix.sh <private-dump-dir>        # needs the CLIs on PATH; writes nothing into the repository
```
Credentials are dummies: claude gets a placeholder without a token shape on fd 3 (a pipe) as in `spike/claude/run-claude.sh`; codex gets `make-dummy-auth.py` output as `CODEX_HOME/auth.json`. The mocks accept anything.

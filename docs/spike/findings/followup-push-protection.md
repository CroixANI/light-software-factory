# Follow-up 2.3: what GitHub push protection and secret scanning cover

Task 2.3 of `spike-followups-sandbox-auth`, issue #55. Documentation reading only: no code, no `spike/` directory, no request to GitHub with a credential, nothing run against a repository.

## What was measured
- **Method:** the public GitHub documentation pages listed below were fetched on **2026-12-01** with the harness's web-fetch tool (anonymous, public pages only; no private page, no sign-in). Each page was read in full by a fetch sub-agent that reported its tables and quotes; the values in this file are what it reported. A reviewer (a different model, 2026-12-02) re-read against the live pages the pattern rows for the three providers, AWS, Azure, GitHub, npm, NuGet, the push-protection availability and channel tables, the bypass rules, the REST 409 and the billing quotes, and found them matching; pages 6, 7, 8 and 10 were not re-read. None of the pages shows a "last updated" date, so the access date is the only date this file can give. GitHub changes these pages without notice: re-read them before relying on a row.
- **Pages (all `docs.github.com`, HTTP 200 on the URL given):**
  1. `/en/code-security/secret-scanning/introduction/supported-secret-scanning-patterns` (the pattern table, "supported patterns")
  2. `/en/code-security/secret-scanning/introduction/about-push-protection`
  3. `/en/code-security/secret-scanning/introduction/about-secret-scanning`
  4. `/en/code-security/secret-scanning/working-with-secret-scanning-and-push-protection/working-with-push-protection-from-the-command-line`
  5. `/en/code-security/concepts/secret-security/push-protection-from-the-rest-api`
  6. `/en/code-security/how-tos/secure-your-secrets/prevent-future-leaks/enable-ai-push-protection`
  7. `/en/code-security/how-tos/secure-your-secrets/prevent-future-leaks/manage-user-push-protection`
  8. `/en/get-started/learning-about-github/about-github-advanced-security`
  9. `/en/billing/concepts/product-billing/github-advanced-security`
  10. `/en/rest/secret-scanning/secret-scanning` (the bypass endpoint)
- **Reading rule for the tables:** `covered` = the page says so; `not covered` = the page says so (a cross, or "not supported"); `not documented` = the pages read say nothing, or the row does not exist. A silent page is never read as "covered". "Push protection" and "secret scanning" are two columns: secret scanning (alerts) scans what is already in the repository (full history, issues, PRs, wikis); push protection refuses a push before the content arrives (page 2, 3).
- **Outcome:** not a pass/fail check. The tables are the input for deciding which patterns a factory-side filter would still have to add. This file does not propose the filter and does not choose anything (the choice stays with the owner).

## 1. Availability and plan (the D-23 / D-41 question)

| Question | Result | Source |
|---|---|---|
| Push protection for a **private** repository without a paid plan | **Not available.** Repository-level push protection needs GitHub Secret Protection (a separate licence, sold with Code Security). It exists only on GitHub Team or GitHub Enterprise plans. Page 9: "You need to pay to use Advanced Security features in private repositories on GitHub.com." This matches D-23 and D-41 ("secret scanning is paid for private repositories, off by default") | 2, 8, 9 |
| Private repository in a **personal** account | **Not covered** on a Free personal account. Page 3: personal-account private repositories are covered only with GitHub Enterprise Cloud with Enterprise Managed Users (or GitHub Enterprise Server with Secret Protection). The pages give no purchase path for a personal account on GitHub.com: Secret Protection is sold to organisations and enterprises (page 9 counts committers holding a Team or Enterprise licence), so for a personal Free account the pages read answer **not available** (apart from the Enterprise Managed Users case) | 3, 9 |
| Price | **Not documented** on the docs pages read (they point to a pricing page outside `docs.github.com`). Unit of billing: the unique active committer (pushed to a covered repository in the last 90 days; page 9 says "GitHub App bots are ignored"; a machine or service user account is not a GitHub App bot and still counts as a committer) | 9 |
| **Public** repository: secret scanning (alerts) | **Covered, free, automatic**: page 3 says secret scanning runs automatically and free on public repositories | 3, 8 |
| **Public** repository: repository-level push protection | **Free, but off by default**: page 8 lists it for public repositories without Secret Protection; page 2 says it is disabled by default and an admin turns it on | 2, 8 |
| **Public** repository: user-level push protection (next row) | **On by default** for every pusher's account on GitHub.com | 2, 7 |
| Push protection **for users** (account-level setting, "Push protection for yourself") | On by default, GitHub.com only; stops the user pushing a supported secret to a **public** repository. It creates no alert unless repository-level push protection is also on. Does nothing for a private repository | 2, 7 |
| Default state of repository-level push protection | Disabled by default; an admin, organisation owner, security manager or enterprise owner enables it | 2 |
| Push protection for AI-detected ("Copilot") generic secrets | Needs Secret Protection and push protection already on, then a separate toggle ("Push protection for AI-detected secrets"). Public preview, "subject to change". Consumes "Secret Protection AI credits" per scanned push, even when nothing is blocked. Default state: **not documented** | 2, 6, 9 |

## 2. Pattern coverage (page 1, "supported patterns")

Columns: **SS** = secret scanning user alert; **PP** = push protection. Result per row: `covered` (Y), `not covered` (N), `not documented` (no row). Validity check (does GitHub test if the token is live) is added where reported.

**Note on versions.** Page 1 says push protection supports only the most recent token versions that secret scanning can identify with confidence, to avoid false blocks on legacy tokens. Rows marked "has token versions" are therefore covered only for the formats the page lists; older formats of the same provider can pass.

### The three providers' own credential formats (the CLIs the factory drives)

| Provider | Token (page name) | SS | PP | Validity |
|---|---|---|---|---|
| Anthropic (claude) | Admin API Key | covered | covered | yes |
| | API Key (has token versions) | covered | covered | yes |
| | Service Account API Key | covered | covered | no |
| | User API Key | covered | covered | no |
| | Session ID | covered | covered | no |
| | OAuth / subscription sign-in tokens (the claude CLI's own credential file) | not documented | not documented | - |
| OpenAI (codex) | OpenAI API Key (has token versions) | covered | covered | yes |
| | The codex CLI's ChatGPT sign-in tokens (access / refresh token in its auth file) | not documented | not documented | - |
| Google (agy / Gemini) | Gemini API Key | covered | **not covered** | no |
| | Google API Key | covered | **not covered** | yes |
| | OAuth Access Token | covered | covered | yes |
| | OAuth Refresh Token (has token versions) | covered | covered | no |
| | OAuth Client ID (row also names the client secret) | covered | covered | no |
| | Cloud Service Account Credentials | covered | covered | yes |
| | GCP API Key Bound to a Service Account | covered | covered | no |
| | Cloud Storage service-account / user access key ID | covered | covered | no |
| | "Cloud Private Key ID" as a separate row | not documented | not documented | - |
| | `agy` sign-in tokens (credential file of the CLI) | not documented | not documented | - |

### Cloud providers

| Provider | Token | SS | PP | Validity |
|---|---|---|---|---|
| AWS | Access Key ID (row also names the secret access key) | covered | covered | yes |
| | API Key ID | covered | covered | no |
| | Session Token | covered | covered | yes |
| Azure | Storage Account Access Key (has token versions) | covered | covered | yes |
| | DevOps Personal Access Token (has token versions) | covered | covered | yes |
| | Active Directory application secret (Entra client secret, has token versions) | covered | covered | no |
| | Entra ID Token | covered | covered | yes |
| | Azure OpenAI Key (has token versions) | covered | covered | no |
| | SAS Token | covered | covered | no |
| | Cosmos DB Key (has token versions) | covered | covered | yes |
| | Service Management Certificate | covered | covered | no |
| Microsoft (listed under "Microsoft", not "Azure") | Power Automate Webhook SAS | **not covered** | **not covered** | no |
| Azure (named by their pattern ids; found in the review round, row names on the page may differ) | `azure_logic_apps_url`, `azure_ml_internal_service_principal_identifiable_key`, `azure_sql_internal_default_cloudsa_key` | **not covered** | **not covered** | no |

### GitHub tokens and package registries (the factory's own pushes and builds)

| Provider | Token | SS | PP | Validity |
|---|---|---|---|---|
| GitHub | Personal Access Token (has token versions; classic and fine-grained are not separate rows) | covered | covered | yes |
| | App Installation Access Token (has token versions) | covered | covered | yes |
| | OAuth Access Token (has token versions) | covered | covered | yes |
| | Refresh Token (has token versions) | covered | covered | yes |
| | SSH Private Key | covered | covered | yes |
| | Test Token | covered | **not covered** | no |
| | `gh` CLI sign-in token (OAuth form) | not documented as its own row; the OAuth Access Token row is the nearest | not documented | - |
| NuGet | API Key (has token versions) | covered | covered | yes |
| npm | Access Token (has token versions) | covered | covered | yes |

### Generic keys and secrets

Generic patterns are an extension that must be turned on (pages 2, 3): the "covered" in the SS column below holds only where generic-pattern scanning is enabled.

| Pattern | SS | PP | Validity |
|---|---|---|---|
| Private keys (EC, RSA, PGP, OpenSSH, generic private key) | covered | covered **only if** generic-pattern push protection is enabled in the repository's security settings and the pattern is enabled at organisation or enterprise level | no |
| HTTP basic and bearer authorization header | covered | same condition as above | no |
| Connection strings: MongoDB, MySQL, Postgres | covered | same condition as above | no |
| MongoDB Atlas database URI with credentials | covered | **not covered** | yes |
| Heroku Postgres connection URL | covered | covered | no |
| AI-detected "password" (from code context) | covered | covered, but only with the AI toggle (section 1) | no |
| Generic "api_key = ..." assignments, "bearer" strings of unknown providers, JWTs | not documented (page 3 says generic patterns extend detection to "generic API keys", but the pattern table has no such row) | not documented | - |
| Custom patterns (regex, defined by the repository or organisation) | covered (user-defined) | covered for command line, UI and REST (page 2) | - |
| Per-pattern default state of the generic patterns | not documented | not documented | - |

## 3. Which pushes are scanned (page 2, 5)

| Channel | Partner, generic and custom patterns | AI-detected secrets |
|---|---|---|
| `git push` over the command line | covered | covered |
| Commits and file uploads in the web UI | covered | covered |
| REST API: "Create a blob" and "Create or update file contents" (page 2's table says "REST API requests: supported" without naming endpoints; page 5 narrows it to these two) | covered | **not covered** |
| REST API: "Create a commit" (Git Data) and other write endpoints | not documented | not documented |
| GitHub MCP server | covered for public repositories only | not covered |

- **What the scan reads:** added content only, or whole files; the size of a push or a file that is skipped; binary files; the number of secrets reported per push: **not documented** on any page read. Page 4 implies commit-level scanning ("remove the secret from all of the commits it appears in").
- **Issue text, PR text, comments, wikis, discussions:** secret scanning (alerts) scans them (page 3); push protection does not (it only sees pushes). So a secret placed in a PR description or comment by an automated writer is a secret-scanning case, not a push-protection case, and is covered only where secret scanning is available (section 1).

## 4. What a block looks like to an automated pusher

| Aspect | Documented | Source |
|---|---|---|
| Output of a blocked `git push` | Lines prefixed `remote:`: a header with the token type (for example "GitHub Personal Access Token"), then `locations:` with the commit id and `path:line` of each hit. The page shows no bypass URL line in its example, although its steps tell the user to visit "the URL GitHub returns in the push output" | 4 |
| Whole push rejected or only the commit | **Not stated in those words.** The page tells the user to remove the secret "from all of the commits it appears in" (implies the push is refused until then) | 4 |
| Exit code of `git push`; error code such as `GH013`; full header text | **Not documented** (nothing in the GitHub pages read) | - |
| Bypass from the command line | None. Bypass is done in a browser by **the same user who pushed** (anyone else gets a 404): choose a reason ("used in tests", "false positive", "fix later"), then repeat the push **within three hours**. A user without bypass privilege submits a request that an approver decides | 2, 4 |
| Who may bypass | By default anyone with write access (with a reason). With delegated bypass, only the listed roles or teams, and others request approval. A listed actor can also be exempt | 2, 8 |
| Non-interactive bypass for a script | None for `git push` (no flag, environment variable or git option on any page). The REST route `POST /repos/{owner}/{repo}/secret-scanning/push-protection-bypasses` takes `reason` (`false_positive`, `used_in_tests`, `will_fix_later`) and a `placeholder_id` "returned on any push protected routes"; the caller must be the original author of the committed secret; it answers 200 with `reason`, `expire_at` (may be null) and `token_type`, or 403, 404, 422, 503 | 5, 10 |
| REST block | HTTP **409** from "Create a blob" and "Create or update file contents" ("a secret has been detected"). The JSON body, the field that carries the `placeholder_id` and a bypass URL: **not documented** | 5 |
| Alert behaviour when a push was bypassed | A "push protection alert" is raised on the repository's security tab; with secret scanning on, a reason is required | 2 |

## 5. Gaps and the questions they leave (not answered here)
- No page documents a Keychain-style or file-based **CLI sign-in credential** (`claude`, `codex`, `agy`, `gh` OAuth) as a pattern. Of the providers' own formats, the listed API-key formats are covered; the sign-in files of the three CLIs are `not documented` rather than `not covered`. Whether the table's OAuth rows match them was not tested (no token was pushed to any repository; that would be a request with a credential and is out of scope for a documentation reading).
- Gemini API Key and Google API Key are covered by secret scanning only, **not** by push protection (section 2). That is a pattern for which a block at push time does not exist, whatever the plan.
- Push protection is a control at `git push` (and two REST endpoints) on the repository host. The worker's other output channels are outside it by design: `io/out` before the diff check, the PR diff before it is pushed, the PR text, and logs, board entries or the journal on the owner's machine. Which of these carry content that reaches GitHub is the factory's design question; this file only records that push protection sees pushes, and that secret scanning also sees issue and PR text where available.
- On a private repository without a paid plan (D-41's default) **none** of the rows above applies: no push protection and no secret scanning alerts. The table then says what GitHub would cover if the owner pays or the repository is public, not what protects the default setup.

## Handoff pointers
- No file outside this one changed; no decision text changed. If the owner wants a factory-side filter's pattern list derived from this table, that is a separate spec step with its own decision.

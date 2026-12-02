# Follow-up 2.3: what GitHub push protection and secret scanning cover

Task 2.3 of `spike-followups-sandbox-auth`, issue #55. Documentation reading only: no code, no `spike/` directory, no request to GitHub with a credential, nothing run against a repository.

## What was measured
- **Method:** public GitHub documentation only (anonymous; no private page, no sign-in). First read on **2026-12-01** with the harness's web-fetch tool, through sub-agents that summarised the pages. Re-read on **2026-12-02** directly, after an external review, with `curl -sSL` (curl 8.7.1) on the page URL and on `https://docs.github.com/api/article/body?pathname=<path>` (the page as Markdown); the pattern rows were extracted from page 1's Markdown table with `python3`. The direct read corrected values and quotations that came from the summaries. It covered page 1 (the rows cited here), pages 2–8 and the cited parts of pages 9 and 10. No "last updated" date was seen on the pages, so the access date is the only date this file can give. GitHub changes these pages without notice: re-read them before relying on a row.
- **Pages (all `docs.github.com`; HTTP 200 on 2026-12-02, pages 1–4 after one redirect):** Redirect targets: 1 → `/en/code-security/reference/secret-security/supported-secret-scanning-patterns`; 2 → `/en/code-security/concepts/secret-security/push-protection`; 3 → `/en/code-security/concepts/secret-security/secret-scanning`; 4 → `/en/code-security/how-tos/secure-your-secrets/work-with-leak-prevention/push-protection-on-the-command-line`. The URLs as first used:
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
- **Reading rule for the tables:** `covered` = the page says so; `not covered` = the page says so (a cross, or "not supported"); `not documented` = the pages read say nothing, or the row does not exist. A silent page is never read as "covered". The tables in section 2 are a **selection** from page 1: a pattern that is on page 1 but not in this file is not "not documented". "Push protection" and "secret scanning" are two columns: secret scanning (alerts) scans what is already in the repository (full history, issues, PRs, wikis); push protection refuses a push before the content arrives (page 2, 3).
- **Outcome:** not a pass/fail check. The tables are the input for deciding which patterns a factory-side filter would still have to add. This file does not propose the filter and does not choose anything (the choice stays with the owner).

## 1. Availability and plan (the D-23 / D-41 question)

| Question | Result | Source |
|---|---|---|
| Push protection for a **private** repository without a paid plan | **Not available.** Repository-level push protection needs GitHub Secret Protection, one of two Advanced Security licence SKUs (the other is GitHub Code Security; page 9 says they can be enabled independently under metered billing). Buying it requires a GitHub Team or GitHub Enterprise plan (page 8). Page 9: "Use of Advanced Security features in **all other repositories requires a license**" (other than public ones). This matches D-23 and D-41: secret scanning is paid for private repositories and off by default | 2, 8, 9 |
| Private repository in a **personal** account | **Not covered** on a Free personal account. Page 3: personal-account private repositories are covered only with GitHub Enterprise Cloud with Enterprise Managed Users (or GitHub Enterprise Server with Secret Protection). The pages give no purchase path for a personal account on GitHub.com: buying requires a Team or Enterprise plan (page 8) and page 9 counts committers holding a Team or Enterprise licence with an organisation or enterprise, so for a personal Free account the pages read answer **not available** (apart from the Enterprise Managed Users case) | 3, 8, 9 |
| Price | **Not documented** on the docs pages read (they point to a pricing page outside `docs.github.com`). Unit of billing: the unique active committer (pushed to a covered repository in the last 90 days; page 9 says "GitHub App bots are ignored"; this file's reading: a machine user account is not a GitHub App bot, so it is not covered by that exemption) | 9 |
| **Public** repository: secret scanning (alerts) | **Covered, free, automatic**: page 3 says secret scanning runs automatically and free on public repositories | 3, 8 |
| **Public** repository: repository-level push protection | **Free, but off by default**: page 8 lists it for public repositories without Secret Protection; page 2 says repository-level push protection is disabled by default and an admin turns it on. Page 2 also says it "Requires GitHub Secret Protection to be enabled" without naming an exception for public repositories; page 8's table is what shows the free public case. Custom patterns, AI-detected secrets and delegated bypass are **not** in the free public set (page 8) | 2, 8 |
| **Public** repository: user-level push protection (next row) | **On by default** for every pusher's account on GitHub.com | 2, 7 |
| Push protection **for users** (account-level setting, "Push protection for yourself") | On by default, GitHub.com only; stops the user pushing a supported secret to a **public** repository. It creates no alert unless repository-level push protection is also on. The pages describe it for public repositories only. (Page 7 gives only the steps to change the setting) | 2, 4, 7 |
| Default state of repository-level push protection | Disabled by default; an admin, organisation owner, security manager or enterprise owner enables it | 2 |
| Push protection for AI-detected secrets (generic secrets such as passwords) | Three prerequisites (page 6): Secret Protection (or GitHub Advanced Security) enabled on the repository; push protection enabled; scanning for AI-detected secrets enabled. Then a separate toggle ("Push protection for AI-detected secrets"). Public preview, "subject to change". Consumes "Secret Protection AI credits"; each scanned push can consume them, even when nothing is blocked (page 9). Not available without Secret Protection, public repositories included (page 8). Default state: **not documented** | 2, 6, 8, 9 |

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
| | OAuth Client ID (has token versions; row also names the client secret) | covered | covered | no |
| | Cloud Service Account Credentials | covered | covered | yes |
| | GCP API Key Bound to a Service Account | covered | covered | no |
| | Cloud Storage service-account / user access key ID | covered | covered | no |
| | "Cloud Private Key ID" as a separate row | not documented | not documented | - |
| | `agy` sign-in tokens (credential file of the CLI) | not documented | not documented | - |

### Cloud providers

AWS: all three "Amazon AWS" rows of page 1. Azure: a **selection**. Page 1 has 74 "Azure" rows (counted 2026-12-02), 71 covered by both secret scanning and push protection and 3 by neither; the eight rows from "Storage Account Access Key" to "Service Management Certificate" are picked from the 71, and all 3 uncovered rows are listed. Other Azure rows (for example Function Key or Cache for Redis Access Key) are on page 1 even though they are not here.

| Provider | Token | SS | PP | Validity |
|---|---|---|---|---|
| AWS | Access Key ID (has token versions; row also names the secret access key) | covered | covered | yes |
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
| Azure | Azure Logic Apps URL (has token versions); Azure ML Internal Service Principal Key; Azure SQL Internal Default CloudSA Key (partner notification only) | **not covered** | **not covered** | no |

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

### Database connection strings of named providers (provider patterns on page 1, not generic)

The generic-pattern conditions of the next table do not apply to these two rows.

| Provider | Token | SS | PP | Validity |
|---|---|---|---|---|
| MongoDB | MongoDB Atlas Database URI with credentials | covered | **not covered** | yes |
| Heroku | Heroku Postgres Connection URL | covered | covered | no |

### Generic keys and secrets (page 1, "generic patterns")

Generic patterns are an extension that must be turned on (pages 2, 3): the "covered" in the SS column below holds only where generic-pattern scanning is enabled. Page 1: validity checks are not supported for generic patterns.

| Pattern | SS | PP | Validity |
|---|---|---|---|
| Private keys (EC, RSA, PGP, OpenSSH, generic private key) | covered | covered **only if** generic-pattern push protection is enabled in the repository's security settings and the pattern is enabled at organisation or enterprise level | no |
| HTTP basic and bearer authorization header | covered | same condition as above | no |
| Connection strings: MongoDB, MySQL, Postgres | covered | same condition as above | no |
| Generic "api_key = ..." assignments, bearer strings outside an HTTP authorization header, JWTs of unknown providers | not documented (page 3 says generic patterns extend detection to "generic API keys", but page 1's generic list has no such row) | not documented | - |
| Per-pattern default state of the generic patterns | not documented | not documented | - |

### AI-detected and custom patterns (separate categories; both need paid Secret Protection, public repositories included, page 8)

| Pattern | SS | PP | Validity |
|---|---|---|---|
| AI-detected "password" (page 1) | covered, only with Secret Protection and AI-detected scanning enabled | covered, only with the three prerequisites and the toggle (section 1); not on the REST API or the GitHub MCP server (section 3) | no |
| Custom patterns (regex defined for the repository, organisation or enterprise) | covered (user-defined), only with Secret Protection | covered, only with Secret Protection and when push protection is enabled for the pattern; surfaces per page 2: command line, UI commits, file uploads, REST API requests, GitHub MCP server (public repositories only) | - |

## 3. Which pushes are scanned (page 2, 5)

| Channel | Partner, generic and custom patterns | AI-detected secrets |
|---|---|---|
| `git push` over the command line | covered | covered |
| Commits and file uploads in the web UI | covered | covered |
| REST API: "Create a blob" and "Create or update file contents" (page 2's table marks "Requests to the REST API" as supported without naming endpoints; page 5 names these two) | covered | **not covered** |
| REST API: "Create a commit" (Git Data) and other write endpoints | not documented | not documented |
| GitHub MCP server | covered for public repositories only (custom patterns additionally need Secret Protection) | not covered |

- **What the scan reads:** added content only, or whole files; the size of a push or a file that is skipped; binary files; the number of secrets reported per push: **not documented** on any page read. Page 4 implies commit-level scanning ("remove the secret from all of the commits it appears in").
- **Issue text, PR text, comments, wikis, discussions:** secret scanning (alerts) scans them (page 3); the pages read list no push-protection surface for them (page 2's table has pushes, UI commits, file uploads, REST API requests and "Interactions with the GitHub MCP server", the last not broken down further). So for a secret placed in a PR description or comment, only the secret-scanning case is documented, and only where secret scanning is available (section 1).

## 4. What a block looks like to an automated pusher

| Aspect | Documented | Source |
|---|---|---|
| Output of a blocked `git push` | Lines prefixed `remote:`: a header with the token type (for example "GitHub Personal Access Token"), then `locations:` with the commit id and `path:line` of each hit. The page shows no bypass URL line in its example, although its steps tell the user to visit "the URL returned by GitHub when your push was blocked" | 4 |
| Whole push rejected or only the commit | **Not stated in those words.** The page tells the user to remove the secret "from all of the commits it appears in" (implies the push is refused until then) | 4 |
| Exit code of `git push`; error code such as `GH013`; full header text | **Not documented** (nothing in the GitHub pages read) | - |
| Bypass from the command line | None. Bypass is done in a browser by **the same user who pushed** (anyone else gets a 404): choose a reason ("It's used in tests", "It's a false positive", "I'll fix it later"), then repeat the push **within three hours**. A user without bypass privilege submits a request that an approver decides | 2, 4 |
| Who may bypass | By default anyone with write access (with a reason). With delegated bypass, chosen "actors" can be granted bypass privileges (they also review and approve other contributors' requests) or exemption from push protection. Delegated bypass needs paid Secret Protection, public repositories included (page 8) | 2, 8 |
| Non-interactive bypass for a script | None for `git push` (no flag, environment variable or git option on any page). The REST route `POST /repos/{owner}/{repo}/secret-scanning/push-protection-bypasses` takes `reason` (`false_positive`, `used_in_tests`, `will_fix_later`) and a `placeholder_id` "returned on any push protected routes"; the caller must be the original author of the committed secret; it answers 200 with `reason`, `expire_at` (may be null) and `token_type`, or 403, 404, 422, 503 | 5, 10 |
| REST block | HTTP **409** from "Create a blob" and "Create or update file contents" ("a secret has been detected"). The JSON body, the field that carries the `placeholder_id` and a bypass URL: **not documented** | 5 |
| Alert behaviour when a push was bypassed | An alert is created on the repository's "Security and quality" tab (page 2); a reason is required if the repository has secret scanning enabled (page 4) | 2, 4 |

## 5. Gaps and the questions they leave (not answered here)
- No page documents a Keychain-style or file-based **CLI sign-in credential** (`claude`, `codex`, `agy`, `gh` OAuth) as a pattern. Of the providers' own formats, the listed Anthropic and OpenAI API-key rows are covered by both secret scanning and push protection (Google's two API-key rows: next bullet); the sign-in files of the three CLIs are `not documented` rather than `not covered`. Whether the table's OAuth rows match them was not tested (no token was pushed to any repository; that would be a request with a credential and is out of scope for a documentation reading).
- Gemini API Key and Google API Key are covered by secret scanning only, **not** by push protection (section 2). Page 1 offers no built-in block at push time for them on any plan; whether a user-defined custom pattern (paid Secret Protection, section 2) would match them was not tested.
- Push protection is a control on the repository host, on the surfaces of section 3 (`git push`, UI commits and uploads, the named REST endpoints, the GitHub MCP server on public repositories). The worker's other output channels are outside it by design: `io/out` before the diff check, the PR diff before it is pushed, the PR text, and logs, board entries or the journal on the owner's machine. Which of these carry content that reaches GitHub is the factory's design question; this file only records push protection's documented surfaces, and that secret scanning also sees issue and PR text where available.
- On a private repository without a paid plan (D-41's default) **none** of the rows above applies: no push protection and no secret scanning alerts. The table then says what GitHub would cover if the owner pays or the repository is public, not what protects the default setup.

## Handoff pointers
- No file outside this one changed; no decision text changed. If the owner wants a factory-side filter's pattern list derived from this table, that is a separate spec step with its own decision.

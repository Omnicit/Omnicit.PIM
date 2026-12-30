# Omnicit.PIM - CLAUDE.md

Working rules for this repo. This file holds the **hard rules** -- the ones that break the build, the
merge gate, a publish or a tenant when they are missed -- and points to `docs/development/` for the
detail. Together they are the single owner of the branch policy, the build, test and publish
process, the CHANGELOG and version model, the authentication architecture and the code,
error-handling, test and security conventions. The Copilot files under `.github/` point here
instead of restating them.

Do not restate project status, roster or release history here: `README.md` owns the cmdlet list,
`CHANGELOG.md` owns release history, and the GitHub issue tracker owns open work.

## Where the detail lives -- read before you touch the area

| Before you change ... | Read |
|---|---|
| branches, the module layout, the CI matrix and its `if:` condition | `docs/development/repository.md` |
| anything under `tests/QA/`, or code a QA pass reads (Az boundary, cloud hosts, MSAL, bearer scrub) | `docs/development/qa-gate.md` |
| the build, the test run, `RequiredModules.psd1` or the manifest's dependencies | `docs/development/build-and-test.md` |
| the workflow, tags, `GitVersion.yml`, `CHANGELOG.md`, or a commit or PR text | `docs/development/release.md` |
| `Initialize-OPIMAuth`, `Connect-`/`Disconnect-OPIM`, either transport, clouds, tokens | `docs/development/authentication.md` |
| a Graph or ARM path, a cmdlet's parameters, name resolution, completers, `TenantMap.psd1` | `docs/development/api-and-parameters.md` |
| an error id, a catch, a converter, `Write-CmdletError` | `docs/development/error-handling.md` |
| any file under `tests/Unit/` | `docs/development/testing.md` |
| naming, output types, analyzer suppressions, a new function, the pitfalls list | `docs/development/code-conventions.md` |
| anything that handles a token, the auth state or a live run | `docs/development/security.md` (the rules below in full) |

A section named in bold in those files (**Error Handling**, **Clouds**, ...) is a `##` section of
this file or of one of them. Do not pull them in with `@` imports: that loads them into every
session and undoes the split.

---

## Branch Policy -- ALWAYS CHECK FIRST

**`main` is protected on GitHub and a direct push to it is REJECTED BY THE SERVER.** Every change
reaches `main` through a pull request; consent does not move a server-side rule.

1. Determine the current branch (`git branch --show-current`).
2. On `main`, create a feature branch before touching any file, named from the table below, and
   say what it is for. Do not wait for permission to leave `main`.
3. On some OTHER shared branch, stop and ask which branch to use.
4. Open a pull request against `main` when the work is ready. **Never merge it without being asked.**

`main` requires four checks (`ubuntu-latest`, `windows-latest`, `macos-latest`, `package` -- the job
names ARE the check names), an up-to-date branch (rebase and force-push), linear history (squash
merge) and every conversation resolved. Renaming a job or changing the matrix orphans the
protection rule. Never add `paths-ignore` to the `pull_request` trigger, and keep the build job a
matrix: see `docs/development/repository.md` for why a skipped or split job breaks the gate.

| Change type | Prefix | Example |
|---|---|---|
| Bug fix | `fix/` | `fix/acrs-bearer-token-leak` |
| New feature | `feat/` | `feat/enable-myrole-parallel` |
| Tests / QA | `test/` | `test/fix-completer-mocks` |
| Documentation | `docs/` | `docs/claude-md-rules` |
| Chore | `chore/` | `chore/update-readme` |
| Refactor | `refactor/` | `refactor/simplify-error-handling` |
| Build / CI pipeline | `ci/` | `ci/publish-on-merge` |

The prefix is read by `GitVersion.yml` (`feat/` builds a Minor, `fix/` a Patch). Never create a
`release/x.y.z` branch.

---

## Project Overview

`Omnicit.PIM` is a PowerShell 7.4+ Core-only module for Privileged Identity Management
SELF-activation: the signed-in user lists, activates and deactivates their own eligible assignments
for **directory roles** (Microsoft Graph), **Azure resource roles** (Azure Resource Manager, through
the module's own transport) and **PIM for Groups** (Microsoft Graph). The command prefix is `OPIM`;
short aliases (`pim`, `unpim`, `Get-PIMRole`, `Connect-PIM`, ...) are declared on the functions.
It began as JAz.PIM by Justin Grote, is maintained by Omnicit, is MIT licensed and is **published
on the public PowerShell Gallery**.

The canonical working tree is the clone whose `origin` is `github.com/Omnicit/Omnicit.PIM`;
identify it with `git remote get-url origin`, never by its directory.

---

## Module Layout

`source/` holds the manifest (`Omnicit.PIM.psd1`, the source of truth for exports and
`RequiredModules`), the dev-mode loader `Omnicit.PIM.psm1` (replaced by ModuleBuilder at build
time), `suffix.ps1`, and `Classes/`, `Private/`, `Public/` (one function per file, filename ==
function name), `Formats/` and `en-US/`. The load order Classes -> Private -> Public is
intentional. `tests/` holds `QA/` (the six-file QA gate), `Unit/` (one `*.Tests.ps1` per source
file, plus `TestHelpers/`) and `Workflow/`. Read the roster from the tree, never from a list here:

```powershell
Get-ChildItem source/Public  -Filter '*.ps1' | Select-Object -ExpandProperty BaseName | Sort-Object
Get-ChildItem source/Private -Filter '*.ps1' | Select-Object -ExpandProperty BaseName | Sort-Object
```

The full layout, the CI condition and what each QA file holds are in
`docs/development/repository.md` and `docs/development/qa-gate.md`.

---

## Build and Test Commands

```powershell
./build.ps1 -ResolveDependency -Tasks noop                 # bootstrap (add -UseModuleFast if it fails)
./build.ps1 -Tasks build                                   # output/module/Omnicit.PIM/<ver>/
./build.ps1 -Tasks test                                    # the authoritative gate, run by every CI leg
Import-Module ./source/Omnicit.PIM.psd1 -Force             # quick dev import
```

- **Build before test, every time you change `source/` or `CHANGELOG.md`**: the test task measures
  the BUILT module and does not build. Never build while the tests run.
- **A local build needs GitVersion 5 on `PATH`**; without it the version falls back to `1.0.0` and
  the release version cap goes red. Never set `$env:ModuleVersion` by hand.
- **Local green is not CI green**: build tools resolve `latest` and a local
  `output/RequiredModules` goes stale. Refresh with
  `./build.ps1 -ResolveDependency -Tasks noop -UseModuleFast` before trusting a run.
- Coverage threshold: 80 %. Detail in `docs/development/build-and-test.md`.

---

## Publishing

**Every merge to `main` publishes a preview to the public PowerShell Gallery, and that is
PERMANENT** -- the Gallery can unlist but never delete. Merging the PR IS the decision to publish;
a documentation-only merge publishes too.

- Only the `publish` job of `.github/workflows/build-and-test.yml` publishes.
  `./build.ps1 -Tasks publish` is deliberately undefined; never restore Sampler's publish tasks.
- **Never create, move or delete a version tag** outside a deliberate release or the documented hand
  repair: a tag changes what gets published. The workflow must never touch a stable tag.
- A full release is a `v<X.Y.Z>` tag that only the repository admin can push; it is the
  maintainer's decision, never an agent's.

The tag mechanics, the hand repair after a failed tag step and the release steps are in
`docs/development/release.md`.

---

## CHANGELOG and Version

- **`[Unreleased]` IS the next published `ReleaseNotes`.** Write it in release-note voice for
  module consumers, within 4,000 characters and above a 50-character body floor -- never padded.
  Per-PR engineering detail goes in the PR body and the commit message.
- **A change under `source/` must touch `CHANGELOG.md`**; a PR that changes nothing there need not.
- **Never convert, rename or delete the `## [Unreleased]` heading.**
- **Close-out after a stable release** is the FIRST merge after the tag: it adds
  `## [X.Y.Z] - <date>` above the previous dated heading, moves the released notes under it, and
  leaves `[Unreleased]` holding exactly this sentence (the first change under `source/` after it
  REPLACES the sentence):

  ```text
  No changes to the module since X.Y.Z. A preview published from this point differs from X.Y.Z only in documentation, tests or the build.
  ```

- **The version stays in `0.x`, at or above `0.5.1`.** Moving to `1.0.0` is a release decision.

**Two message shapes move the version, and both must stay out of commit messages, PR titles and PR
bodies** (a squash merge copies the PR title and body into `main`, and every merge publishes):

1. **Never quote a semver bump token** -- a plus sign, the word semver, a colon and a level. Name it
   in words ("the semver minor token"). A minor bump has NO gate behind it and publishes a version
   line nobody chose.
2. **Never write a conventional-commit breaking subject** -- a type, an optional scope and an
   exclamation mark before the colon. It builds `1.0.0`.

Detail, gate line numbers and how GitVersion computes the version: `docs/development/release.md`.

---

## Authentication Architecture

The rules every change must keep; the full design is in `docs/development/authentication.md`.

- **`Initialize-OPIMAuth` is the single entry point**, called as the first statement of the
  `process` (or `begin`) block of every pillar cmdlet, with `-IncludeARM` for Azure. It is
  idempotent, pins the session to one tenant and keeps its account; naming another cloud is a new
  sign-in, never a reuse of the old cloud's tokens.
- **Both sign-ins go through AzAuth's `Get-AzToken`**, called only in `Initialize-OPIMAuth`. The
  module builds no MSAL client and reflects into no `Microsoft.Identity.Client` assembly. The Graph
  scope lists live only in `Get-OPIMGraphScopeSet`; a new or wider scope is the maintainer's decision.
- **Graph goes through `Invoke-OPIMGraphRequest`, ARM through `Invoke-OPIMArmRequest`.** No other
  code calls `Invoke-MgGraphRequest` or `Invoke-WebRequest`, and nothing calls an Az command.
- **Every cloud host lives in `Get-OPIMCloudEndpoint`** and nowhere else; an unknown cloud is an
  error, never a fallback to `Global`. `AZURE_AUTHORITY_HOST` is written in one place only.
- **Every token's `tid` (and the ARM token's `oid`) is checked** before it is used or kept; a token
  for another tenant or account is refused, never adopted.
- **The error ids `TenantMismatch`, `AccountMismatch`, `GraphSessionChanged` and `SignInRefused`
  have single owners** (`New-OPIM*Error`); build those records nowhere else.
- **`Lock-OPIMSignIn` and `Unlock-OPIMSignIn` are called only in `Initialize-OPIMAuth`**, which is
  called directly in the command's own block, never from a nested function or script block (the
  transports' three retries are the documented exceptions).

---

## API Mapping

Every Graph path is `v1.0`; every ARM path carries `api-version=2020-10-01` and no host. Activation
and deactivation requests name exactly one eligibility (SECURITY 4). The resource tables, the scope
rules for Azure reads and the request bodies are in `docs/development/api-and-parameters.md`.

---

## Standard Parameter Patterns

The `Enable-`, `Disable-` and `Get-OPIM*` parameter contracts, `-Environment`, name resolution
(`Resolve-OPIMSchedule`, never the first of several matches), tab completion (keep the
`& ([scriptblock]::Create('Get-OPIM...'))` call form) and the `*-OPIMConfiguration` cmdlets with
their stored keys (`ConvertTo-OPIMTenantMapKey` is the single owner) are in
`docs/development/api-and-parameters.md`. Read it before changing a public parameter.

---

## Code Style

- PascalCase for variables, functions and parameters; one function per file, filename == function
  name; declare with `function`, never `filter`.
- `[CmdletBinding(SupportsShouldProcess)]` on every state-changing function; call
  `$PSCmdlet.ShouldProcess`.
- `[OutputType()]` on every exported function; tag every returned object with an
  `Omnicit.PIM.*` type name that has a `<View>` in `Omnicit.PIM.Format.ps1xml`. Never return a raw
  Graph hashtable.
- List exports explicitly in the manifest (never `*`); no `DefaultCommandPrefix`; aliases via
  `[Alias()]` plus `AliasesToExport`.
- Zero PSScriptAnalyzer findings; a suppression only for a known false positive, with a
  `Justification`.

Naming table, output tagging, suppressions in use and the new-function checklist:
`docs/development/code-conventions.md`.

---

## CRITICAL: ASCII-Only Source Files

Every authored `.ps1`, `.psd1`, `.psm1` and `.ps1xml` file under `source/` and `tests/`, and the
about topic, is UTF-8 **without BOM** and **ASCII only** -- no em-dashes, arrows, smart quotes or
curly apostrophes. Write `--` for a dash and `->` for an arrow; inside an XML comment in a
`.ps1xml` file draw a rule with `=`. `tests/QA/sourcehygiene.tests.ps1` enforces both halves.

---

## Error Handling

- **Public functions never `throw`.** Write `$PSCmdlet.WriteError()` and then `return` (in a
  `process` block) or `continue` (in a loop over several items).
- **`Remove-OPIMErrorRecord -Record $PSItem` is the FIRST statement of every catch in a file that
  reaches a transport command**, directly or through any module function. A failed request's record
  carries the bearer token; never print, log or persist it.
- **A list that cannot be read is reported as itself, never as "not found".**
- `Write-CmdletError -Message` takes an `[Exception]`; set `ErrorDetails` with
  `[System.Management.Automation.ErrorDetails]::new(...)`.
- Every named error id has one owner; build its record nowhere else.

Owners, converters and flow patterns: `docs/development/error-handling.md`.

---

## Testing Conventions

Every unit test file opens with this root form, outside every `Describe`, importing the module BY
NAME and installing the transport tripwire after the import (`tests/QA/testhygiene.tests.ps1` checks
the wiring):

```powershell
BeforeAll {
    Remove-Module Omnicit.PIM -Force -ErrorAction SilentlyContinue
    Import-Module Omnicit.PIM -Force
    . "$PSScriptRoot/../TestHelpers/OPIMTransportTripwire.ps1"
    Install-OPIMTransportTripwire
}

AfterAll {
    try { Assert-OPIMTransportTripwire } finally { Uninstall-OPIMTransportTripwire }
}

Describe 'Get-OPIMDirectoryRole' {
    # Context blocks ...
}
```

- Always `Mock -ModuleName Omnicit.PIM Initialize-OPIMAuth {}`; mock `Invoke-OPIMGraphRequest` and
  `Invoke-OPIMArmRequest`, not the raw SDK or `Invoke-WebRequest`. Never mock with a function of
  your own.
- `Should -Invoke -Times N` with `N >= 1` needs `-Exactly`.
- Pin `-ErrorAction` on any call whose non-terminating error the test observes.
- Build token fixtures with `New-OPIMTestAccessToken` and failed-request records with
  `New-ScrubFixture`, never as literals.

Everything else -- the tripwire, mock shapes, simulated errors, clocks, completer tests:
`docs/development/testing.md`.

---

## SECURITY (Hard Rules - High Privilege)

This module activates **privileged Entra ID directory roles, Azure resource roles and PIM group
memberships** for the signed-in user. These rules are non-negotiable; rules 2 and 5 are condensed
here and stated in full, with every exception, in `docs/development/security.md`:

1. **Claude never makes live calls against a customer tenant, and CI never authenticates to a
   tenant.** Live verification happens only in the operator's designated test tenant, only as a
   dedicated test identity -- never with the operator's own account -- and only when the operator
   has asked for that run.
2. **Every unit test mocks authentication and the transport at the module boundary**:
   `Initialize-OPIMAuth` always, `Invoke-OPIMGraphRequest` for Graph, `Invoke-OPIMArmRequest` for
   Azure, and the raw SDK calls, `Invoke-WebRequest` and AzAuth's `Get-AzToken` only where a
   function makes them directly (see **Testing Conventions**). The transport tripwire, which every
   unit test file installs, records and refuses any unmocked call that reaches a transport command
   and fails the file. Nothing in CI or tests authenticates.
3. **Every state change supports `-WhatIf` and `-Confirm`** via
   `[CmdletBinding(SupportsShouldProcess)]` -- every Enable- and Disable- cmdlet, and
   `Install`/`Set`/`Remove-OPIMConfiguration` (`ConfirmImpact = 'High'`).
4. **The module never activates more than the user asked for.** An activation request names one
   eligibility -- one role definition at one scope for one principal, or one group and access type
   -- for the requested duration. A broader activation (another role, a wider scope, another group
   or access type, a longer duration, another tenant) is always a defect, never a feature; so is a
   deactivation the user did not ask for.
5. **Never log or write tokens.** `$script:_OPIMAuthState` holds no Graph token, and the Azure
   Resource Manager token only as a SecureString, in memory and never on disk. A plaintext token
   reaches .NET only, never a command parameter. Never ask AzAuth for a persistent token cache.
   Never write the auth state, an access or refresh token or an `Authorization` header to output, a
   stream, a file or a test fixture, and never print or persist an error record from a failed
   request (see **Error Handling**).

---

## Language

All code, comment-based help and command output in **English**. Chat with the team may be Swedish.

---

## Dependencies

Runtime: `Microsoft.Graph.Authentication` 2.36.0 and `AzAuth` 2.11.0, declared as floors in the
manifest's `RequiredModules` and pinned exactly in `RequiredModules.psd1` -- keep the two equal.
No Az module, and no other `Microsoft.Graph.*` SDK module. Detail:
`docs/development/build-and-test.md`.

---

## Checklist: Adding a New Function

File named after the function; export and `[OutputType()]` if public; `Initialize-OPIMAuth` first;
calls only through the two transports; scrub first in every catch; tagged output with a format
view; full comment-based help; a unit test file with the root form; a `CHANGELOG.md` note (and
README plus about-topic roster for a public cmdlet); ASCII only; build, then test. The full list is
in `docs/development/code-conventions.md`.

---

## Common Pitfalls

The full list is in `docs/development/code-conventions.md`. The ones that cost the most:

- A help line starting with `.word` silently wipes the whole comment-based help block.
- `TypesToProcess` stays empty; types load from `suffix.ps1`, mirrored byte-identical in the
  dev-mode psm1.
- A local `$Filter` shadows the `-Filter` parameter -- name it `$OdataFilter`.
- Build paths from `$HOME`, never `$env:USERPROFILE`; the module is cross-platform.
- `Install-OPIMConfiguration` is create-only and has no `-Force`.
- Never answer a QA pass (Az boundary, cloud hosts, MSAL reflection) with an exemption.

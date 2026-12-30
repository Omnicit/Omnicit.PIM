# Code conventions

Moved verbatim out of `CLAUDE.md`, which keeps the hard rules and a table of these files.
A section named in bold, such as **Error Handling**, is a `##` section of `CLAUDE.md` or of a
file in `docs/development/`; the table in `CLAUDE.md` says which file holds it. A file:line
reference was measured when the text was written and can drift; re-measure before relying on it.

## Code Style

- **PascalCase for all variables, functions, and parameters** -- `$Response`, `$Request`,
  `$FakeRole`, `$ScheduleId`. Exceptions: automatic variables (`$PSCmdlet`, `$PSItem`, `$_`),
  preference variables (`$ErrorActionPreference`), boolean/null literals (`$null`, `$true`,
  `$false`), and the module-scope caches (`$script:_OPIMAuthState`, `$script:_OPIMSignInLatch`,
  `$script:_OPIMLastAuthorityHost`, the authority AzAuth was last asked for, and
  `$script:_OPIMInteractiveCredential`, the client id and tenant of the interactive credential AzAuth
  holds, both written only by `Initialize-OPIMAuth`) and the completion flag (`$script:_OPIMCompletionInProgress`, written only
  by `Set-OPIMCompletionState`). Older code --
  `Wait-OPIMDirectoryRole` in particular -- still has camelCase locals; new and edited lines follow
  the rule.
- **One function per file; filename must equal function name.**
- `[CmdletBinding(SupportsShouldProcess)]` on every state-changing function (every Enable- and
  Disable- cmdlet, and the configuration writers). Call `$PSCmdlet.ShouldProcess`, not
  `$PSCmdlet.ShouldContinue`.
- `[OutputType([PSCustomObject])]` on every function that returns type-tagged objects, and
  `[OutputType([void])]` on an exported one that emits nothing -- the QA gate requires an
  `[OutputType()]` on every export, and checks that it is declared, not what it says. Do not
  declare `[OutputType([System.Collections.Hashtable])]`.
- **Output tagging is mandatory** -- never return a raw `Invoke-OPIMGraphRequest` hashtable (the
  default Key/Value formatter applies to it):
  ```powershell
  $Out = [PSCustomObject]$Response
  $Out.PSObject.TypeNames.Insert(0, 'Omnicit.PIM.SomeTypeName')
  $Out
  ```
  The type name needs a matching `<View>` in `source/Formats/Omnicit.PIM.Format.ps1xml` and, if it
  needs ScriptProperty members, a `<Type>` entry in `source/Formats/Omnicit.PIM.Types.ps1xml`.
- **Never use `*` in `FunctionsToExport`** -- always list explicitly. ModuleBuilder rewrites
  `FunctionsToExport` (from the `Public/` file names) and `AliasesToExport` in the BUILT manifest,
  but the source manifest lists both explicitly too and governs an import from source, so keep it
  in step.
- `DefaultCommandPrefix` is NOT used in the manifest. Function names carry the `OPIM` prefix
  explicitly; adding it would double-prefix to `Get-OPIMOPIMDirectoryRole`.
- **Aliases are declared with the `[Alias()]` attribute on the function.** The dev-mode psm1
  exports them with `Export-ModuleMember -Alias *` (there is no alias map), and ModuleBuilder writes
  them into the built manifest's `AliasesToExport`. Add a new alias to the source manifest's
  `AliasesToExport` as well.
- **Naming:**

  | Concept | Pattern | Example |
  |---|---|---|
  | Function prefix | `OPIM` | `Get-OPIMDirectoryRole` |
  | Short aliases | `PIM` | `Get-PIMRole`, `Get-PIMADRole` |
  | Directory role noun | `DirectoryRole` | `Enable-OPIMDirectoryRole` |
  | Azure RBAC noun | `AzureRole` | `Enable-OPIMAzureRole` |
  | PIM for Groups noun | `EntraIDGroup` | `Enable-OPIMEntraIDGroup` |
  | Configuration CRUD | `*-OPIMConfiguration` | `Install`/`Get`/`Set`/`Remove-OPIMConfiguration` |
  | Authentication | `Connect`/`Disconnect-OPIM` | `Connect-OPIM` (alias `Connect-PIM`) |
  | Convenience activation | `Enable`/`Disable-OPIMMyRole` | `Enable-OPIMMyRole` (alias `pim`) |
  | Filename | `Verb-OPIMNoun.ps1` | `Disable-OPIMDirectoryRole.ps1` |

- **`$OdataFilter` for a built OData filter.** In a function with a `-Filter` parameter, a local
  `$Filter` shadows the parameter; name the local variable `$OdataFilter`.
- **ISO 8601 durations:** `[System.Xml.XmlConvert]::ToString([TimeSpan]::FromHours($Hours))`, which
  gives `PT1H`, as the three `Enable-OPIM*` cmdlets do.
- **PSScriptAnalyzer:** the QA gate requires zero findings, with the default rules, for every
  function's source file. A targeted suppression is acceptable only for a known false positive and
  only with a `Justification` string; **never suppress a rule that hides a real bug.** Ten
  function files carry suppressions today, measured with a search for `SuppressMessageAttribute`
  over `source/` on 2026-12-28: `Remove-OPIMErrorRecord` suppresses `PSAvoidGlobalVars` (the
  caller's `$global:Error` is the list it must edit) and
  `PSUseShouldProcessForStateChangingFunctions` (it runs unconditionally first in a catch),
  `New-OPIMTenantMismatchError`, `New-OPIMAccountMismatchError`, `New-OPIMGraphSessionChangedError`,
  `New-OPIMSignInRefusedError`, `New-OPIMReadOnlySessionError`, `New-OPIMScheduleNameError` and
  `New-OPIMRequestError` each suppress `PSUseShouldProcessForStateChangingFunctions` (a pure record
  builder that the `New-` verb draws the rule onto), `Set-OPIMCompletionState` suppresses it too
  (an internal flag only the transports read, which the completers must set and clear
  unconditionally; no state a user sees), and `Test-OPIMWriteRequest` suppresses
  `PSReviewUnusedParameter` twice, for `Uri` and for `Transport` (both are part of the interface
  both transports call, ported from EntraRBAC, where the address and the transport pick out a read
  that the service takes as a `POST`; this module sends no such read, so `GET` is the only read and
  neither changes the answer).
  The six completer classes carry two each (`PSAvoidUsingWriteHost` and
  `PSUseDeclaredVarsMoreThanAssignments`). Each suppression carries a `Justification`.

---

## CRITICAL: ASCII-Only Source Files

Every authored `.ps1`, `.psd1`, `.psm1` and `.ps1xml` file under `source/` and `tests/` is UTF-8
**without BOM** and **contains only ASCII characters** -- no em-dashes, no box-drawing characters,
no arrows, no smart quotes, no curly apostrophes. `tests/QA/sourcehygiene.tests.ps1` enforces both
halves on every one of them, with no allow-list: no file in this tree is a verbatim copy that has
to keep a BOM. The about topic, `source/en-US/about_Omnicit.PIM.help.txt`, is held to the same two
rules by `tests/QA/about.tests.ps1`.

Without a BOM, PowerShell and PSScriptAnalyzer treat the file as ASCII. A non-ASCII character in
a BOM-less file fails PSScriptAnalyzer's `PSUseBOMForUnicodeEncodedFile` rule, which the QA gate
runs on every function's source file -- but a BOM switches that rule off, and the analyzer never
reads `tests/`, which is why the source-hygiene gate checks the bytes itself.

Use `--` (two hyphens) for em-dash contexts in comments and help text and `->` for an arrow. Use
straight quotes `'` and `"` only. Inside an XML comment in a `.ps1xml` file `--` is illegal, so a
rule there is drawn with `=`. A malformed Types file would stop loading SILENTLY, since
`suffix.ps1` loads it with `-ErrorAction SilentlyContinue`; the same gate therefore parses every
`.ps1xml` under `source/` as XML.

- **New files** are ASCII and UTF-8 without BOM.
- **New or edited lines** in an existing file are ASCII.

## Language

All code, comment-based help, and command output must be in **English**. Chat and communication
with the team may be in Swedish.

## Checklist: Adding a New Function

1. **Create the file:** `source/Public/Verb-OPIMNoun.ps1` for a public function, or
   `source/Private/<FunctionName>.ps1` for a private helper (several, such as
   `Convert-GraphHttpException` and `Write-CmdletError`, carry no OPIM prefix). Either way the
   filename must match the function name exactly. Declare it with `function`, not `filter` (see
   **Common Pitfalls**).
2. **If public:** add it to `FunctionsToExport` in `source/Omnicit.PIM.psd1`, declare its
   `[OutputType()]`, declare any alias with `[Alias()]` on the function, and add the alias to
   `AliasesToExport` there.
3. **If tab completion is needed:** add an `IArgumentCompleter` class in `source/Classes/` that
   calls the `Get-OPIM*` cmdlet through `& ([scriptblock]::Create('...'))`, and cover it in
   `tests/Unit/Classes/ArgumentCompleters.Tests.ps1`.
4. **Call `Initialize-OPIMAuth`** as the first statement of the `begin` or `process` block of any
   function that calls Graph or Azure. Pass `-IncludeARM` for a function that calls Azure Resource
   Manager.
5. **Route all Graph calls through `Invoke-OPIMGraphRequest` and all ARM calls through
   `Invoke-OPIMArmRequest`**, with a path that carries the pinned `api-version`. Never call
   `Invoke-MgGraphRequest` or `Invoke-WebRequest` directly, and call no Az command. Start every
   catch on a transport path with `Remove-OPIMErrorRecord -Record $PSItem`, and write a record the
   transport throws as itself: the ARM transport runs the ARM gate before every request, so a
   caller adds no gate of its own (see **Authentication Architecture** and **Error Handling**).
6. **Tag output:** convert the response to `[PSCustomObject]`, insert a type name, add a `<View>`
   in `source/Formats/Omnicit.PIM.Format.ps1xml` and, if ScriptProperty members are needed, a
   `<Type>` in `source/Formats/Omnicit.PIM.Types.ps1xml`.
7. **Add full comment-based help:** `.SYNOPSIS`, a `.DESCRIPTION` over 40 characters, one
   `.PARAMETER` per parameter, and at least one `.EXAMPLE` -- the QA gate checks all four.
8. **Add a unit test file:** `tests/Unit/{Public|Private}/<FunctionName>.Tests.ps1`. Open it with
   the root form, which imports the module by name and installs the transport tripwire, and mock
   `Initialize-OPIMAuth` and `Invoke-OPIMGraphRequest` or `Invoke-OPIMArmRequest` (the shapes are
   under **Testing Conventions**).
9. **Document a change to the shipped module** in `CHANGELOG.md`'s `[Unreleased]` section, in
   release-note voice -- replacing the close-out sentence if it still stands. For a public cmdlet,
   document its usage in `README.md` and roster it under its cohort in both README's
   `## Available Cmdlets` (raising that cohort's count) and the about topic's `COMMAND COHORTS`.
10. **Keep the file ASCII-only** and UTF-8 without BOM -- `tests/QA/sourcehygiene.tests.ps1`
    fails it otherwise.
11. **Run `./build.ps1 -Tasks build`, then `./build.ps1 -Tasks test`,** before committing -- it is
    the authoritative gate.

---

## Common Pitfalls

- **`DefaultCommandPrefix` is absent** from the manifest, on purpose -- see **Code Style**.
- **`Write-CmdletError -Message` expects an `[Exception]`**, not a string. Wrap bare strings:
  `[System.Exception]::new('message')`.
- **The source psm1 is the dev-mode loader only.** ModuleBuilder replaces it during the build with
  a merged psm1. Initialization that must survive in the built module belongs in `suffix.ps1`, and
  is mirrored in the dev-mode psm1; `tests/QA/sourcehygiene.tests.ps1` holds the mirrored region
  byte-identical.
- **`FormatsToProcess` is active; `TypesToProcess` is intentionally empty.** `Remove-Module` does
  not clean type data, so `TypesToProcess` made a second `Import-Module -Force` fail with "member
  is already present". Types are loaded by a single
  `Update-TypeData -AppendPath ... -ErrorAction SilentlyContinue` in `suffix.ps1` (`:4`), mirrored
  in the dev-mode psm1 (`:37`).
- **Parallel runspaces need an explicit Graph import.** `source/` holds no
  `ForEach-Object -Parallel` block today; a new one must call
  `Import-Module 'Microsoft.Graph.Authentication'` itself, since module functions -- the wrapper,
  its gates and its bearer scrub included -- mocks and `$script:` state (the auth state and the
  sign-in latch) are not available there. A new block also goes on testhygiene's named list, and
  it may import nothing else and call no transport command but the four Graph ones -- that is all
  the tripwire's stand-in covers.
- **`Invoke-MgGraphRequest` must run with `-Verbose:$false -ErrorAction Stop`** -- it suppresses
  SDK noise and makes the failure catchable. `Invoke-OPIMGraphRequest` does it for every caller; all
  new code calls the wrapper instead.
- **Call no Az command.** Azure Resource Manager is reached only through `Invoke-OPIMArmRequest`,
  whose `Invoke-WebRequest` carries the ARM token as a SecureString with `-SkipHttpErrorCheck`, and
  signed in to only through AzAuth's `Get-AzToken` in `Initialize-OPIMAuth`. The Az boundary in
  `tests/QA/sourcehygiene.tests.ps1` refuses every Az call it can see under `source/` -- also one
  run from a string -- and every Az module named there, in a `#requires` line or the manifest; its
  known limits are listed under **Module Layout**, and review has to catch those shapes. Do not
  answer it with an entry in its allow list, since a new Az dependency is a design decision.
- **Never write a cloud host outside `Get-OPIMCloudEndpoint`.** Every Graph, Azure Resource Manager
  and sign-in authority host of the four clouds lives in that one table (A11); read it
  (`GraphServiceRoot`, `ArmHost`, `AuthorityHost`, ...) instead of typing `graph.microsoft.us` or
  `login.chinacloudapi.cn` anywhere else under `source/`. The cloud-host pass of
  `tests/QA/sourcehygiene.tests.ps1` refuses a second copy in a string of any kind and exempts only
  the table and the one ARM fallback literal in `Invoke-OPIMArmRequest.ps1`, by its shape; do not
  answer it with a third exemption. A new cloud is a row in the table, an entry in every
  `-Environment` `ValidateSet`, and an update of the pass's written control and of every place that
  documents the hosts, in one change. An unknown cloud is an error, never a fallback to `Global`, and
  Microsoft 365 GCC is `Global`, not a cloud of its own.
- **`AZURE_AUTHORITY_HOST` is written in one place**: once around both `Get-AzToken` calls in
  `Initialize-OPIMAuth`, after the both-cached return and only off `Global`, with the previous value
  read into an untyped variable, the override flag set before the write, and the value put back (or
  the variable deleted with `[NullString]::Value`) in a `finally` (see **Clouds** under
  **Authentication Architecture**). Never leave the process pinned to a sovereign authority, and
  never write it for `Global`.
- **Never reflect into MSAL, and never build a sign-in client of the module's own.** Microsoft
  Graph and Azure sign in only through AzAuth's `Get-AzToken` in `Initialize-OPIMAuth` (A16). An
  assembly lookup, a type or a method of `Microsoft.Identity.Client` is what broke 0.7.0 beside a
  newer Graph SDK, and the MSAL reflection pass of `tests/QA/sourcehygiene.tests.ps1` refuses it
  wherever it can see it (its known limits are listed under **Module Layout**); do not answer it
  with an exemption.
- **Every device code token request passes `-Force`**, the Graph and the ARM one alike, since a
  device code credential AzAuth reuses never returns; and `$script:_OPIMLastAuthorityHost` is
  recorded before the token call and never cleared by `Disconnect-OPIM`, since AzAuth's credential
  keeps the authority it was built at and outlives the command (see **The AzAuth credential and
  `-Force`** under **Authentication Architecture**).
- **The silent renewal is one shape only**: `Get-AzToken` without `-Interactive` and `-ClientId`,
  with `-CredentialPrecedence Environment`, its token accepted only for the session's own `oid` and
  `tid`, and an interactive request exactly once otherwise (see **The silent renewal** under
  **Authentication Architecture**). Never widen it to AzAuth's default credential chain, which can
  answer as another identity (Azure CLI, Azure PowerShell, a managed identity), never drop the
  identity check, and never ask for AzAuth's persistent token cache, which puts tokens on disk
  (SECURITY 5).
- **`ErrorRecord.ErrorDetails` requires `[ErrorDetails]::new()`** -- see **Error Handling**.
- **Never use bare `throw` in public functions** -- see **Error Handling**.
- **A local `$Filter` shadows the `-Filter` parameter** -- name it `$OdataFilter`.
- **PowerShell 7.4+ Core only** (`CompatiblePSEditions = @('Core')`). Do not suggest Windows
  PowerShell 5.x or Desktop-compatible code.
- **`Install-OPIMConfiguration` is create-only** and has no `-Force` parameter; do not add one back.
  An existing alias is updated with `Set-OPIMConfiguration`.
- **`Export-OPIMTenantMap` (private) owns the PSD1 serialization** -- call it from `Install`, `Set`
  and `Remove` instead of inlining the StringBuilder block.
- **The `-TenantMapPath` default is built from `$HOME`**, written exactly
  `(Join-Path $HOME '.config/Omnicit.PIM/TenantMap.psd1')` (OPIM-21) in `Connect-OPIM`, the four
  `*-OPIMConfiguration` cmdlets and `Enable`/`Disable-OPIMMyRole`; each cmdlet's unit test reads the
  parameter's default text from the AST, so the parentheses and the forward slashes are part of the
  contract. On Windows `Join-Path` turns the `/` into `\`, so the path is byte-identical to the old
  `"$env:USERPROFILE\.config\..."` one. Never build a path from `$env:USERPROFILE`: it is set on
  Windows only, and this module is Core-only and cross-platform.
- **`Restore-GraphProperty` is a `filter`, not a `function`.** The QA gate enumerates commands with
  `-CommandType Function`, so a filter gets no unit-test-file or PSScriptAnalyzer check from it.
  Declare new commands with `function`.
- **A help line starting with `.word`** is parsed as a help keyword and silently wipes the whole
  comment-based help block. Reword it.
- **Never commit module code directly to `main`.** Always work on a feature branch and PR -- see
  **Branch Policy**.

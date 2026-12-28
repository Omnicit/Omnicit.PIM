# The QA gate

Moved verbatim out of `CLAUDE.md`, which keeps the hard rules and a table of these files.
A section named in bold, such as **Error Handling**, is a `##` section of `CLAUDE.md` or of a
file in `docs/development/`; the table in `CLAUDE.md` says which file holds it. A file:line
reference was measured when the text was written and can drift; re-measure before relying on it.

## The QA gate (part of Module Layout)

**The QA gate is six files under `tests/QA/`**, run with everything else by
`./build.ps1 -Tasks test`:

- **`module.tests.ps1`** -- the changelog gates and the release version cap, which read
  `CHANGELOG.md`, the git diff against `origin/main` and the BUILT manifest (see **CHANGELOG and
  Version**); module import and removal; for every function the module defines -- public and private
  alike, since the cases are enumerated from inside the module with
  `Get-Command -CommandType Function` (58 on 2026-10-28, counted from the files: the 18 under
  `source/Public` and 40 functions in the 41 files under `source/Private`, where the filter
  `Restore-GraphProperty` is the one that does not count) -- a unit test file under `tests/`, a
  clean `Invoke-ScriptAnalyzer` run on its source file, and help quality: `.SYNOPSIS`, a
  `.DESCRIPTION` over 40 characters, at least one `.EXAMPLE`, every parameter described; an
  `[OutputType()]` on every EXPORTED function; and a `README.md` that names every exported cmdlet
  and no `Verb-OPIM` name that is not an exported function or alias. Its `Runtime dependencies`
  tests read the BUILT manifest: it declares exactly `AzAuth` and `Microsoft.Graph.Authentication`,
  each floor equal to its exact pin in `RequiredModules.psd1` (never `latest`), which names no Az
  module; the install loops of the package and the publish job each name exactly the declared set;
  its `PowerShellVersion` is at least 7.4, and at least what each declared dependency's own manifest
  requires at its pinned version (read with `Get-Module -ListAvailable`, which imports nothing); and
  the built module, imported by path in a clean `pwsh -NoProfile` process, loads both dependencies
  and no `Az` or `Az.*` module. A dependency on an Az module turns that test red either way: where
  an Az module can be found, the import loads it and the Az list is not empty; where none can be
  found, the import fails. And the sign-in path in a clean process (decision A16; the Context
  `The sign-in path in a clean process, beside each Microsoft.Graph.Authentication`): four cases,
  the built module beside AzAuth at its pin and `Microsoft.Graph.Authentication` at its floor and at
  the newest release on the PowerShell Gallery, each imported Graph first and AzAuth first, in a
  child `pwsh -NoProfile` whose `PSModulePath` holds only PowerShell's own module folder and which
  imports the three manifests by path. The newest release is saved from the Gallery into
  `$TestDrive` when the test runs, with the PSResourceGet the test process holds, else the newest
  one installed; a Gallery that cannot be reached turns the two `latest` cases red with the cause,
  never a skip, while the two floor cases still run, and every CI leg downloads it (about 39 MB for
  2.41.1, measured 2026-10-11). No request leaves the child: the proxy variables, in upper and
  lower case, name a closed local port from process start and again in the probe, which imports
  nothing unless .NET's default proxy names that port; `Get-AzToken` is a
  stand-in that records its parameters and throws a sentinel, and `Connect-MgGraph`,
  `Invoke-MgGraphRequest`, `Disconnect-MgGraph`, `Invoke-WebRequest` and `Invoke-RestMethod` are
  refusing recorders; no mode runs unless the module resolves `Get-AzToken` to the stand-in and its
  `.psm1` calls no module-qualified `Get-AzToken`, the system-browser mode runs only after the
  device code mode reached the stand-in, and the child is killed after 180 seconds. `Connect-OPIM`
  runs once with `-DeviceCode` and once without, and each case asserts exactly the modules loaded
  (the version asked for, AzAuth at its pin, the build under test), exactly two `Get-AzToken` calls,
  each for `https://graph.microsoft.com/` as the Microsoft Graph Command Line Tools client with the
  requested tenant and the six scopes of the built-in client's read and write list in order, read
  from `Get-OPIMGraphScopeSet` in the build under test -- the device code one with `-Force` and without
  `-Interactive`, the browser one with `-Interactive` and without `-Force` -- the ids
  `DeviceCodeAuthFailed` and `InteractiveAuthFailed` around the sentinel, and no transport call. The
  published 0.7.0 fails it beside 2.41.1, in either order: no `Get-AzToken` call, and the
  `Microsoft.IdentityModel.Abstractions` load failure (measured 2026-10-11, device code mode only).
  Its comment states its KNOWN LIMIT: an AzAuth call written neither plain nor qualified (found
  through `Get-Command -Module AzAuth`, or by a name assembled at run time) at the system-browser
  call site alone would still reach AzAuth, so review keeps both call sites plain. It proves the
  import and the path to `Get-AzToken`, not a real AzAuth sign-in beside a newer Graph SDK, which
  only a live run shows.
- **`testhygiene.tests.ps1`** -- the transport tripwire, held by presence: in every
  `tests/Unit/**/*.Tests.ps1` the root `BeforeAll` calls `Install-OPIMTransportTripwire` after
  `Import-Module`, and the root `AfterAll` calls `Assert-OPIMTransportTripwire` in a `try` with no
  `catch` whose `finally` calls `Uninstall-OPIMTransportTripwire` -- it checks that wiring, not the
  exact root form (see **Testing Conventions**); `source/` holds `ForEach-Object -Parallel` only in
  a named list -- empty today, so no `-Parallel` block is allowed anywhere -- each block importing
  only `Microsoft.Graph.Authentication`; and every `Should -Invoke` whose `-Times` is not the
  constant 0 carries `-Exactly`. Its rule R3, which confined a run of `Get-OPIMMsalApplication`,
  and of an unmocked `Initialize-OPIMAuth` beside a `Get-MgContext` mock that returns, to the files
  where neither could build a real MSAL client, was retired in 0.7.1 with the MSAL client it
  guarded: the real `Initialize-OPIMAuth` now reaches only `Get-AzToken` and
  `Connect-MgGraph`, which the tripwire replaces and refuses. No static rule holds that the real
  `Initialize-OPIMAuth` runs only in its own test file and in the tripwire suite's known-answer
  case; review has to (see **Testing Conventions**).
- **`sourcehygiene.tests.ps1`** -- every `.ps1`, `.psd1`, `.psm1` and `.ps1xml` under `source/` and
  `tests/` is ASCII without a BOM; every `Verb-OPIM` name in `source/**/*.ps1` resolves to a
  function file, an exported alias, or a function defined inside another function in a function
  file (found through the AST, such as `Invoke-OPIMGraphSingle`); the region `suffix.ps1` shares
  with the dev-mode psm1 is byte-identical; every `.ps1xml` under `source/` parses as XML, and no
  ScriptProperty of `Omnicit.PIM.Types.ps1xml` reads a member of its own name through `$this` (see
  **Testing Conventions**); and the bearer scrub: in every file under `source/` that reaches a transport command -- directly or
  through any module function it calls -- every `catch` starts with
  `Remove-OPIMErrorRecord -Record $PSItem`, with floors on the files and catches scanned and the
  exact catch count of `Invoke-OPIMGraphRequest.ps1` as its named control. The six completer
  classes are inside that call closure, through its run-string edge -- a command in a constant
  string handed to `[scriptblock]::Create` is a call, so the `Get-OPIM*` listing each class runs
  puts it on a transport path -- and a second named control holds all six there, beside a
  known-answer `It` for the edge (see **Error Handling**). And the Az boundary (decision
  A7): on the AST of every `.ps1`, `.psm1` and `.psd1` under `source/`, the manifest included, it
  refuses three shapes -- a command whose static name matches `-Az` or is qualified with an Az
  module, other than AzAuth's `Get-AzToken` (bare or `AzAuth\`-qualified), the one entry of its
  allow list; a quoted string that parses as such a call (the form a command takes through
  `[scriptblock]::Create('...')` or `Invoke-Expression`), an expandable string that builds such a
  name included (`& "Connect-AzAccount$Suffix"`); and an Az module (`Az`, `Az.Accounts`,
  `Az.Resources`, ...) named as a quoted string or a bareword, or in `#requires -Modules`. A
  comment or help text is no AST node, so prose may name an Az command. Its positive controls are a
  known-answer `It` that runs the detector, `Get-SourceHygieneAzFinding`, over a text holding every
  refused shape and both allowed calls, and the named control: the two `Get-AzToken` calls of
  `Initialize-OPIMAuth.ps1`; floors on the files parsed and the command nodes walked guard the walk
  itself. Its comment states its KNOWN LIMITS, which review has to catch: a command name assembled
  at run time, an Az command named by a bareword argument (`Get-Command Connect-AzAccount`), and an
  Az alias without `-Az` in its name, called bare. The pass also reads the `.ps1xml` files under
  `source/`: every script block of the Types and Format files (`GetScriptBlock`, `SetScriptBlock`,
  `ScriptBlock`, `Script`), which run at property access, as a method and at formatting, is parsed
  on its own and held to the same three shapes, with a known-answer `It` and a floor on the script
  blocks read. And the cloud hosts (decision A11; Describe `Cloud hosts`, the
  pass after the Az boundary): every Graph, Azure Resource Manager and sign-in authority host of
  the four clouds is written in ONE place, `source/Private/Get-OPIMCloudEndpoint.ps1`, and the pass
  refuses a second copy anywhere else under `source/`, since a copy can drift from the table and
  send a request or a credential across the wrong cloud boundary on a sovereign tenant -- a failure
  no unit test sees, as a test mocks the transport and never reads a host. The host list is DERIVED
  from the table's own AST (every string constant that starts with `https://`, its host by
  `[uri]`), not retyped, so a fifth cloud is scanned for at once; the first `It` compares it with
  the written control `$script:CloudHostDocumented` (ten hosts, since `USGovDoD` shares the ARM and
  authority hosts of `USGov`) and stays red until a person updates the control, and the places that
  document the hosts, in the same change. The scan falls back to the control only when the
  derivation yields nothing, so it is never an empty alternation. It reads every
  `StringConstantExpressionAst` and `ExpandableStringExpressionAst` of every `.ps1`, `.psm1` and
  `.psd1` under `source/` -- quoted, here-string, bareword and interpolated -- ignoring case; a
  comment or help text is no node, so prose may name a host. TWO exemptions, and nothing else: the
  table file, whole-file; and ONE literal in `Invoke-OPIMArmRequest.ps1`, found by its SHAPE and
  exact value and never by the file -- the sole statement of the `else` branch of the `if` assigned
  (plain `=`, not `+=`) to `$ArmBaseUrl`, the only element of its pipeline, exactly
  `'https://management.azure.com'` -- which is the public-cloud fallback
  for a call with no auth state at all (the request is then refused for its missing token). A
  file-level key would unguard every other literal the transport might carry. Its positive controls
  are a known-answer `It` over in-memory texts holding every refused shape and both exemptions
  (probes in the transport file that must stay refused: another variable, the body of an `if` or an
  `elseif`, a sovereign host in the fallback slot, an expandable string, the literal as the second
  statement of the `else` block or the first element of a longer pipeline, an appending `+=`), and
  two named controls on the real tree: the one exempt fallback literal and the ten distinct hosts of
  the table; the files parsed are held equal to the Az pass's count. Its comment states its KNOWN LIMITS, which review
  has to catch: a host assembled at run time (`'https://graph.' + 'microsoft.us'`, a `-f` format, a
  `[uri]` built from parts), a host escaped for a regular expression (`'graph\.microsoft\.us'` in a
  pattern), and the `.ps1xml` files under `source/`, which the pass does not read. A host that is
  only part of a longer name is reported, which errs on the side of refusing. And MSAL reflection
  (decision A16; Describe `MSAL reflection`, the pass after the cloud hosts): the module signs in
  through AzAuth's `Get-AzToken` and reaches into no `Microsoft.Identity.Client` (MSAL) assembly of
  its own, since 0.7.0's own client, built by reflection into whichever copy a load context held,
  broke beside a newer Microsoft.Graph.Authentication. On the AST Pass 1 has already parsed of every
  `.ps1`, `.psm1` and `.psd1` under `source/`, and on every script block of the `.ps1xml` files
  there, it refuses three shapes, each node reported once, by the first it matches: (a) a string of
  any kind -- quoted, here-string, bareword or expandable -- whose text names
  `Microsoft.Identity.Client`, also escaped for a regular expression; (b) a type literal or a type
  constraint whose full name lies in `Microsoft.Identity.Client`, a generic argument included; and
  (c) a string constant -- a member name or any other -- equal, ignoring case, to one of the 20
  MSAL method and type names of `$script:MsalMemberNames` (`AcquireTokenSilent`,
  `AcquireTokenInteractive`, `AcquireTokenWithDeviceCode`, `WithClaims`,
  `PublicClientApplicationBuilder`, `GetAccountsAsync`, ...), the form 0.7.0's reflection took. A
  comment or help text is no AST node, so prose may name MSAL. Its positive controls are two
  known-answer `It`s -- an in-memory text holding every refused shape (lines lifted from 0.7.0's
  `Get-OPIMMsalApplication`, `Initialize-OPIMAuth` and `Invoke-OPIMDeviceCodeAuth`), a one-line
  `using namespace Microsoft.Identity.Client` of its own (a `using` statement must come first in a
  script), which must yield exactly one finding of shape (a), beside the shapes the AzAuth sign-in
  uses, which must yield nothing, and an in-memory Types file -- and the
  walk is guarded by the files and `.ps1xml` script blocks it reads, held equal to the Az pass's
  counts, and by floors on the string and type nodes its own walk is offered (5,400 and 160, under
  the 5,576 nodes in 66 files and 171 in 37 script blocks measured on 2026-10-11). Its comment
  states its KNOWN LIMITS, which review has to catch: a name assembled at run time
  (`'Microsoft.Identity.' + 'Client'`, a `-f` format), a method found by a computed name, an MSAL
  method or type not on the list (`WithBroker`, `WithTenantId`, `ExecuteAsync` and `Build` are not,
  being common names), and MSAL reached through another assembly (`Add-Type -Path` of a DLL that
  wraps it); MSAL inside AzAuth and Microsoft.Graph.Authentication themselves is not its concern.
- **`dochygiene.tests.ps1`** -- over every tracked file under `docs/`, `specs/`, `source/` and
  `tests/`, plus `README.md` and `CHANGELOG.md`: object ids (only placeholders under `docs/` and
  `specs/`; elsewhere no version-4 id outside a pinned register of four public constants), email
  domains (`example.com`, `contoso.com`, `fabrikam.com`), tenant labels (`contoso`, `fabrikam`),
  and no credentials. The placeholder register in `docs/live-verification/README.md` must agree
  with itself, and every placeholder used in `source/`, `tests/`, `README.md` or `CHANGELOG.md` --
  not in a checklist, which numbers its own -- must be registered there. In the tracked Markdown
  under `docs/` and `specs/`, and in `README.md` and `CHANGELOG.md`, no angle bracket may render as
  an HTML tag outside code (README's line-1 logo is the one exception). It does not read
  `CLAUDE.md`.
- **`about.tests.ps1`** -- the about topic exists, ships byte-identical in the built module, is
  ASCII without a BOM, names every exported cmdlet and no `Verb-OPIM` name that is not an exported
  function or alias, and names at least one cmdlet in each of the four cohorts.
- **`docsync.tests.ps1`** -- README's `## Available Cmdlets` and the about topic's
  `COMMAND COHORTS` roster the same cmdlets, every exported one, and README's `### <Cohort> (N)`
  counts match what each cohort lists; and every membership comparison
  (`-in`/`-notin`/`-contains`/`-notcontains`, in any case form) whose operand is a roster variable
  uses the case-sensitive form, held statically.

The QA files sit outside the tripwire on purpose: they call help, the analyzer and pure maps only,
and `testhygiene`, `sourcehygiene`, `dochygiene` and `docsync` read files statically.
`module.tests.ps1`'s clean-process import imports the built module in a child `pwsh` and lists the
loaded modules, calling no command of the module; its clean-process sign-in test runs
`Connect-OPIM` in a child `pwsh` of its own, behind the closed proxy and against the stand-ins
described above, never in the test process.

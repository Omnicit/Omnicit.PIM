# Testing conventions

Moved verbatim out of `CLAUDE.md`, which keeps the hard rules and a table of these files.
A section named in bold, such as **Error Handling**, is a `##` section of `CLAUDE.md` or of a
file in `docs/development/`; the table in `CLAUDE.md` says which file holds it. A file:line
reference was measured when the text was written and can drift; re-measure before relying on it.

## Testing Conventions

- **Tests are written in Pester 5 syntax** under `tests/Unit/{Classes,Formats,Private,Public}/`. The
  build resolves the newest Pester (`RequiredModules.psd1` asks for `latest`), and CI resolves it
  afresh on every run, so no version is a standing fact here; 6.2.0 was resolved when measured on
  2026-10-06. One `*.Tests.ps1` per source file -- the six completer classes share
  `Unit/Classes/ArgumentCompleters.Tests.ps1`, and `Unit/Formats/Omnicit.PIM.Types.Tests.ps1`
  holds the type data's ScriptProperties on typed fakes -- plus the three test helpers' own suites:
  the tripwire's known-answer suite, `Unit/TestHelpers/OPIMTransportTripwire.Tests.ps1`,
  `Unit/TestHelpers/OPIMTestToken.Tests.ps1`, which pins the claims `New-OPIMTestAccessToken`
  writes, and `Unit/TestHelpers/OPIMScrubFixture.Tests.ps1`, which pins what `New-ScrubFixture`
  builds. The QA gate (`tests/QA/module.tests.ps1`) requires a unit test file for every function.
- **Structure:** one `Describe` per file, named exactly after the function under test. Group
  scenarios (happy path, error cases, parameter sets) in `Context` blocks, with a `BeforeAll`
  inside each `Context` for shared arrangement; use `BeforeEach` only for state that must reset
  per `It`. `It` names start with a third-person singular verb: "calls", "returns", "writes",
  "throws". Write the scope prefix in lower case, `$script:_OPIMAuthState`, never `$SCRIPT:`.
- **Every unit test file opens with the root form**, at the top of the file and outside every
  `Describe`. It imports the module BY NAME, never by path -- importing by path breaks the Sampler
  coverage measurement, which targets the built module -- and installs the transport tripwire
  AFTER the import:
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
  A new unit test file carries it too. `tests/QA/testhygiene.tests.ps1` checks the wiring in every
  `tests/Unit/**/*.Tests.ps1`, with no exemption list -- the install in the root `BeforeAll` after
  `Import-Module`, and the assert in a `try` with no `catch` (a catch would swallow the assert's
  throw) whose `finally` uninstalls -- but not the exact block, so copy the block rather than write
  your own. The tripwire suite itself dot-sources `"$PSScriptRoot/OPIMTransportTripwire.ps1"`.
- **The transport tripwire** (`tests/Unit/TestHelpers/OPIMTransportTripwire.ps1`) replaces the
  seven commands through which module code reaches, or could reach, a tenant or the network --
  the four `Microsoft.Graph.Authentication` commands, AzAuth's `Get-AzToken`, `Invoke-WebRequest`
  and `Invoke-RestMethod` -- with functions that record the call (parameter NAMES only, never a
  value) and throw, and the root `AfterAll` fails the file on any record, so a module `catch` that
  swallows the throw cannot hide it. All seven are compiled cmdlets without `IDynamicParameters`,
  and each is replaced the one way the helper knows (`Cmdlet`): by a global function built from its
  metadata, measured 2026-10-06 on Microsoft.Graph.Authentication 2.36.0 and, for `Get-AzToken`,
  2026-10-09 on AzAuth 2.9.0. The helper checks that form before it builds a replacement and throws
  when a command no longer has it. AzAuth is a `RequiredModule`, so it is loaded whenever
  Omnicit.PIM was imported first; the helper still imports it inside Pester when it is not loaded,
  which is load-bearing only when module autoloading is off. No Az module command is on the list:
  module code calls none, and the Az boundary in `tests/QA/sourcehygiene.tests.ps1` refuses every
  call of one it can see in the source text under `source/` (see its known limits in the QA gate
  list under **Module Layout**). A reintroduced Az call is therefore not refused at run time --
  where the Az modules are installed, as in a local profile, a unit test would reach the real
  command -- and the Az boundary fails the same run when it can see the call. A
  `Mock -ModuleName Omnicit.PIM` outranks every replacement, so the mocks below work unchanged, and
  the replacements refuse whether or not the process holds a Graph or Az context -- run the suite in
  a fresh `pwsh` process all the same.
- **A `ForEach-Object -Parallel` block is mocked through the stand-in.** `source/` holds no such
  block today (testhygiene's named list is empty); this is the form a future one is tested with.
  No Pester mock and no global function reaches such a runspace, so the tripwire puts a generated
  stand-in `Microsoft.Graph.Authentication` first on `PSModulePath`; the block's own
  `Import-Module 'Microsoft.Graph.Authentication'` loads it, and its four commands refuse and
  record unless a response is registered for them:
  ```powershell
  $Response = @{ value = @(@{ status = 'PendingProvisioning' }) }
  Register-OPIMParallelTransportStandIn -Name 'Invoke-MgGraphRequest' -Response $Response
  try {
      # Invoke-ParallelThing stands for the command under test that holds the -Parallel block.
      { $Items | Invoke-ParallelThing 2>$null } | Should -Throw
      @(Get-OPIMParallelTransportStandInCall).Count | Should -Be 1
  } finally {
      Unregister-OPIMParallelTransportStandIn
  }
  ```
  One registered response answers every call to that name, in every runspace.
  `Get-OPIMParallelTransportStandInCall` returns the calls (`Command`, `Caller`, `Parameters`);
  assert on it, which also proves the parallel path was reached.
- **Never mock around the tripwire with a function of your own.** It never works as a mock.
  Defined in the module scope, or globally under one of the seven names the tripwire replaces with
  a global function, it displaces the replacement, and the root `AfterAll` fails the file with "no
  longer resolves to the tripwire from the module scope". Use `Mock -ModuleName Omnicit.PIM`, which
  outranks the replacement without removing it, or the stand-in inside a `-Parallel` block.
- **Always mock `Initialize-OPIMAuth`** -- every pillar cmdlet and `Wait-OPIMDirectoryRole` calls it
  first (see **Authentication Architecture**), so without the mock the test would start a real
  sign-in; the tripwire records and refuses its first transport call and fails the file, but only
  the mock makes the test test anything:
  ```powershell
  Mock -ModuleName Omnicit.PIM Initialize-OPIMAuth {}
  ```
  A test that runs the REAL `Initialize-OPIMAuth` mocks `Test-OPIMHostNonInteractive` to `$false`
  (`$true` where it tests the refusal), so the suite answers the same under `pwsh -NonInteractive`.
- **Mock `Invoke-OPIMGraphRequest`, not `Invoke-MgGraphRequest`**, scoped to the module and to the
  call with a `-ParameterFilter`:
  ```powershell
  Mock -ModuleName Omnicit.PIM Invoke-OPIMGraphRequest {
      @{ value = @(
          @{ id = 'elig-001'; roleDefinitionId = 'role-def-001'; directoryScopeId = '/' }
      ) }
  } -ParameterFilter { $Uri -like '*roleEligibilitySchedules*' }

  Should -Invoke -ModuleName Omnicit.PIM Invoke-OPIMGraphRequest -Times 1 -Exactly -Scope It
  ```
  The mock returns what the wrapper returns: the hashtable `Invoke-MgGraphRequest` parsed from the
  response. Earlier versions of `.github/instructions/pester-tests.instructions.md` and
  `.github/prompts/generate-pester-tests.prompt.md` said to mock `Invoke-MgGraphRequest`, mostly
  WITHOUT `-ModuleName`. That is wrong for every function that goes through the wrapper. A mock
  without `-ModuleName` does not intercept a call made from inside the module at all, so the call
  goes on to the tripwire, which refuses it and fails the file; a module-scoped mock of the raw
  call does intercept it, but then drives the real wrapper -- its retries, its
  `Initialize-OPIMAuth` step-up and refresh calls, its error conversion -- instead of testing the
  function at the module boundary. Mock the raw SDK only where the test is about that layer itself
  or the function calls it directly: `Invoke-OPIMGraphRequest.Tests.ps1` (the wrapper, mocked
  inside `InModuleScope`), `Get-OPIMCurrentTenantInfo.Tests.ps1` (`Invoke-MgGraphRequest`, and
  `Get-MgContext` to prove it is not read), `Get-OPIMGraphSessionFingerprint.Tests.ps1` and
  `Get-OPIMGraphSessionState.Tests.ps1` (`Get-MgContext`), `Initialize-OPIMAuth.Tests.ps1`
  (`Connect-MgGraph`, AzAuth's `Get-AzToken`, `Get-MgContext`, and, in its end-to-end contexts for
  the wrapper's step-up and retries, `Invoke-MgGraphRequest` under the real wrapper),
  `Invoke-OPIMArmRequest.Tests.ps1` (`Invoke-WebRequest`, the one file that runs the real ARM
  transport), `Disconnect-OPIM.Tests.ps1` (`Disconnect-MgGraph`), and the end-to-end
  contexts in `Get-OPIMDirectoryRole.Tests.ps1` -- the bearer scrub, whose module-scoped
  `Invoke-MgGraphRequest` mock throws a record pointing at a request with an `Authorization`
  header, and the two paging failures -- where the real wrapper, its scrub and
  `Convert-GraphHttpException` run underneath the cmdlet. `Get-AzToken` is mocked only in
  `Initialize-OPIMAuth.Tests.ps1` and the tripwire suite. No test mocks an Az command: module code
  calls none, so there is nothing to answer, and the Az boundary in
  `tests/QA/sourcehygiene.tests.ps1` holds that absence from the source text, within its known
  limits. The `-Times 0` mocks that once proved it ran only while the Az modules were installed,
  since Pester's `Mock` throws for a command it cannot resolve.
- **Mock `Invoke-OPIMArmRequest`, not `Invoke-WebRequest`**, scoped to the module and to the call
  with a `-ParameterFilter` on `$Method` and `$Path`. The three `*-OPIMAzureRole` cmdlets send every
  ARM request through it, so their tests answer it with what the transport returns -- the parsed
  ARM JSON, built from the `api-version` 2020-10-01 examples in
  `tests/Unit/TestHelpers/ArmResponse/` -- and let `ConvertFrom-OPIMArmSchedule` run for real. A
  catch-all mock that throws keeps a call no context answers from reaching the real transport. To
  simulate an ARM error or a refusal, throw from the mock what the transport throws, as below. The
  refusal contexts of `Enable-` and `Disable-OPIMAzureRole` ('When the transport refuses the
  request') throw `SignInRefused`, `TenantMismatch` and `AccountMismatch` and assert that the cmdlet
  writes each as itself, sends nothing more and calls no gate of its own.
- **The real `Initialize-OPIMAuth` runs in two places only**: its own test file, with
  `Get-AzToken`, `Connect-MgGraph`, `Get-MgContext` or `Get-OPIMGraphSessionFingerprint`, and the
  transports at the module boundary mocked, and the tripwire suite's known-answer case, where
  the tripwire itself refuses `Get-AzToken`. Every other test mocks it. The end-to-end proofs that
  the wrapper's step-up and token-rejected retry sign in again, latch `Invoke-OPIMGraphSingle` and
  keep the device code mode therefore live in `Initialize-OPIMAuth.Tests.ps1` (the real wrapper over
  a mocked `Invoke-MgGraphRequest`), while `Invoke-OPIMGraphRequest.Tests.ps1` mocks
  `Initialize-OPIMAuth`. No static rule holds this since testhygiene's rule R3 was retired, so
  review has to: a new test that runs the real function elsewhere cannot reach a host, since the
  tripwire refuses an unmocked `Get-AzToken`, but it moves a proof out of the one file allowed to
  make it.
- **AzAuth is answered by a stand-in that records.** `Initialize-OPIMAuth.Tests.ps1` mocks
  `Get-AzToken` mostly with one script block, `$script:AzTokenMock`, which tells the two sign-ins
  apart by the resource asked for, records each request (its kind, its resource, the NAMES of the
  parameters it bound and the `AZURE_AUTHORITY_HOST` it saw) and answers with AzAuth's `AzToken`
  shape (`Token` from `New-OPIMTestAccessToken`, `ExpiresOn`, `Identity`, `TenantId`);
  `Assert-AzTokenCall` counts the Graph and ARM requests exactly and checks `-Force` and the other
  keys on each. The contexts that prove something else of a sign-in -- the device code mode of a
  first sign-in and of a retry, the tenant pin, the `Connect-MgGraph` hand-off, the session gate
  and the latch -- answer with a body of their own that returns a token and records nothing, and
  the failure paths with one that throws or returns no token. The device code
  message is proved by having the stand-in write AzAuth's warning, and a bound `-WarningAction` sets
  no preference inside a mock body, which runs in the test scope, so the body takes it from
  `$PesterBoundParameters` and writes through `Microsoft.PowerShell.Utility\Write-Warning`. No test
  runs a real MSAL client: the module has none (A16).
- **To simulate a Graph error, throw what the wrapper throws** -- an `ErrorRecord` whose
  `FullyQualifiedErrorId` is the Graph error code -- with `$PSCmdlet.ThrowTerminatingError()`; the
  same pattern as for the ARM transport below.
- **To simulate an ARM error, throw what `Invoke-OPIMArmRequest` throws** -- an `ErrorRecord`
  whose `FullyQualifiedErrorId` is the ARM error code (or `ArmTransportError`, or a gate's id) --
  from its mock, with `$PSCmdlet.ThrowTerminatingError()` -- **not** `throw [ErrorRecord]`, which
  PowerShell re-wraps on catch, losing the original id. Pester's mock wrapper has
  `[CmdletBinding()]`, so `$PSCmdlet` is available:
  ```powershell
  Mock -ModuleName Omnicit.PIM Invoke-OPIMArmRequest {
      $PSCmdlet.ThrowTerminatingError(
          [System.Management.Automation.ErrorRecord]::new(
              [System.Exception]::new('The following policy rules failed: ["JustificationRule"]'),
              'RoleAssignmentRequestPolicyValidationFailed',
              [System.Management.Automation.ErrorCategory]::InvalidOperation,
              $null
          )
      )
  } -ParameterFilter { $Method -eq 'PUT' }
  ```
  `Write-Error -ErrorId ... -ErrorAction Stop` also works where the code reads the id with
  `.Split(',')[0]`. The tests of `ConvertTo-PolicyValidationError` and
  `ConvertTo-ActiveDurationTooShortError` build their ARM records with the real
  `Convert-OPIMArmHttpException`, from the error bodies in `tests/Unit/TestHelpers/ArmResponse/`.
- **Name resolution is tested at its own boundary, and through the real resolver.** Most of a pillar
  cmdlet's argument-contract tests mock `Resolve-OPIMSchedule` (`Mock -ModuleName Omnicit.PIM`) and
  assert the arguments it was called with -- `Pillar`, `Name`, `Status`, `Scope` or `AccessType`,
  `FilterParameter` -- since the resolver is where a wrong filter would activate the wrong post.
  The cmdlets' behaviour contexts (an ambiguous name sends 0 requests, a name that is already
  deactivated, a failed listing) run the REAL resolver against mocked `Get-OPIM*` listings, which is
  what proves what the whole command does; `Resolve-OPIMSchedule.Tests.ps1` mocks the listings
  too. `Find-OPIMScheduleMatch`, `Get-OPIMScheduleName`, `New-OPIMScheduleNameError` and
  `Get-OPIMCompletionText` are pure and are called with typed fixtures.
- **Private functions** are called inside `InModuleScope Omnicit.PIM { ... }`. A public function's
  test needs only `-ModuleName Omnicit.PIM` on its mocks.
- **Reset module-scoped caches** in `BeforeEach` when the function under test uses them -- not as a
  blanket pattern:
  ```powershell
  BeforeEach {
      InModuleScope Omnicit.PIM {
          $script:_OPIMAuthState             = $null
          $script:_OPIMLastAuthorityHost     = $null
          $script:_OPIMInteractiveCredential = $null
      }
  }
  ```
  `$script:_OPIMInteractiveCredential` needs it as much: a test that leaves it set makes the next
  test's renewal try a silent request first, which changes its `Get-AzToken` count.
  `$script:_OPIMLastAuthorityHost` needs it most: nothing in the module resets it (`Disconnect-OPIM`
  leaves it alone, by design), so a sovereign test would leak its authority into the next one,
  which would then gain a `-Force`.
- **Completer classes.** The completers call `Get-OPIM*` through
  `& ([scriptblock]::Create('Get-OPIMDirectoryRole'))`, which resolves the command through the
  normal pipeline where a mock can intercept it -- **do not revert that to a direct call.**
  Measured 2026-10-08 (Pester 6.2.0, PowerShell 7.6.6): in a fresh `pwsh` process a
  direct call from a class method IS intercepted, by `Mock -ModuleName` and by
  `InModuleScope { Mock }` alike, but in a second `./build.ps1 -Tasks test` in the same process the
  class methods stay bound to the FIRST module instance and no mock intercepts them any more; the
  scriptblock form keeps working there. The text a completer returns is built by the private,
  pure `Get-OPIMCompletionText`, which has a test file of its own. Mock with `-ModuleName` OUTSIDE
  `InModuleScope`, and instantiate and call the class INSIDE it, since a module's class types are
  not visible to the test scope:
  ```powershell
  It 'returns completion results' {
      Mock -ModuleName Omnicit.PIM Get-OPIMDirectoryRole { return $FakeData }
      InModuleScope Omnicit.PIM {
          $Completer = [DirectoryEligibleRoleCompleter]::new()
          $Result = $Completer.CompleteArgument(
              'Enable-OPIMDirectoryRole', 'RoleName', '', $null, @{})
          $Result | Should -Not -BeNullOrEmpty
      }
  }
  ```
- **A `Mock -ModuleName` covers only calls made from inside the module.** A command the test body
  calls itself runs for real unless it has its own test-scope `Mock`. Mocks do not cross
  `ForEach-Object -Parallel` runspaces either -- the stand-in above is what answers there.
- **`Wait-OPIMDirectoryRole` is tested at the module boundary like every other cmdlet.** It polls
  in sequence through `Invoke-OPIMGraphRequest`, so its tests mock that wrapper per URI (the
  `roleAssignmentScheduleRequests` status query and the `roleAssignmentScheduleInstances` query)
  and need no stand-in; the `-PassThru` test runs. Its tests read every outcome through
  `-ErrorVariable`, `-WarningVariable` and the request objects themselves, and mock no
  `Write-CmdletError`.
- **The waits are tested on a mocked clock.** `Wait-OPIMDirectoryRole` and the `-Wait` polls of
  `Enable-OPIMEntraIDGroup` and `Enable-OPIMAzureRole` read the time with `Get-Date -AsUTC`, never
  `[DateTime]::UtcNow`, so a test drives every deadline with
  `Mock -ModuleName Omnicit.PIM Get-Date { $Clock.Now = $Clock.Now.AddSeconds($Clock.Step); $Clock.Now }`
  and mocks `Start-Sleep` in every test that reaches a poll. Give the clock a step of at least one
  second even where the test expects the wait to end on its own, so a regression (or a mutant)
  that never ends the loop still reaches the deadline instead of hanging the run; the poll counts
  then follow exactly from the step and `-TimeoutSeconds`.
- **A nested command's errors reach a caller's `-ErrorVariable` only when it is the last command
  of its pipeline, or when its output is captured by an assignment or a parenthesised expression**
  (measured 2026-10-10, PowerShell 7.6.6, OPIM-52). The list is registered on the caller's output
  pipe, so a nested command feeds it only when its own output pipe is that one; in the middle of a
  pipeline its errors reach the error stream (under `Continue`) and `$Error`, never the list; under
  `SilentlyContinue` they reach only `$Error` (`1 | Inner | Conv` leaves the list empty; `1 | Inner`
  and `(1 | Inner) | Conv` fill it; a terminating error reaches it too). That is why `Enable-` and
  `Disable-OPIMMyRole` redirect each pillar's error stream into `ConvertTo-OPIMMyRoleResult`
  (see **Error Handling**). A test that expects a nested command's record in `-ErrorVariable`
  has to shape the call the same way.
- **`-ErrorVariable` also collects more than the command's own error.** The engine fills it from
  the error stream of every nested frame that reaches it (see the bullet above), so a mock that
  throws can leave several entries -- wrapper
  exceptions first -- before the record the command itself wrote, which is the LAST entry.
  Assert on the entry you mean, not on `$Errs[0]` by habit.
- **Pin `-ErrorAction` on any call whose non-terminating error the test observes or has to
  survive.** Module code reads the GLOBAL `$ErrorActionPreference`, which the workflow's
  `shell: pwsh` steps and many operator profiles set to Stop, and a test-local
  `$ErrorActionPreference` does not pin it. Capture errors with
  `-ErrorVariable Errors -ErrorAction SilentlyContinue`; never use `Should -Throw` for an API error
  from a public function, which emits non-terminating errors.
- **A mock that WRITES an error must take its preference from `$PesterBoundParameters`.** A
  module-scoped mock body reads the test scope's `$ErrorActionPreference` (Stop under the build),
  never the caller's, and `$PSCmdlet` in the body is Pester's own: a bare `$PSCmdlet.WriteError()`
  there ends the call whether or not the module passed `-ErrorAction Stop`, so a test cannot see
  that `-ErrorAction Stop` is missing. Set the preference first, as the OPIM-12 listing mocks do
  (measured on Pester 6.2.0, 2026-10-07):
  ```powershell
  $ErrorActionPreference = if ($PesterBoundParameters.ContainsKey('ErrorAction')) {
      $PesterBoundParameters['ErrorAction']
  } else { 'Continue' }
  ```
- **No ScriptProperty in `Omnicit.PIM.Types.ps1xml` reads a member of its own name through
  `$this`**, and `tests/QA/sourcehygiene.tests.ps1` (Describe 'Format and type data') holds it. An
  object's own NoteProperty shadows a type-data ScriptProperty of the same name, compared without
  regard to case, so such a property runs only on an object WITHOUT the note -- a hand-built
  object or a test fake -- and there a `$this.<same name>` read resolves to the ScriptProperty
  itself and recurses until the stack overflows and the test process dies (formatting the object,
  which a failing `Should -Invoke` does with every piped argument, is enough). A property that
  echoes a note of its own name -- `MemberType`, `AccessId`, `AssignmentType` and the two
  `EndDateTime` of the instance types -- reads it with
  `$this.PSObject.Properties.Match('<name>', 'NoteProperty')`, so a typed fake needs no note it
  does not use. `tests/Unit/Formats/Omnicit.PIM.Types.Tests.ps1` holds the behaviour for the
  seven properties.
- **Test `-WhatIf` by invocation count**, not by catching an exception:
  `Should -Invoke -ModuleName Omnicit.PIM Invoke-OPIMGraphRequest -Times 0 -Scope It`.
- **`Should -Invoke -Times N` is AT LEAST N for `N >= 1` -- add `-Exactly`.** `-Times 0` already
  means exactly zero: Pester implies `-Exactly` at zero (Pester 6.2.0, `Pester.psm1:17761`,
  `($Exactly -or ($Times -eq 0))`). Do not "fix" a bare `-Times 0`.
- **Never write the word "because" inside a `-Because` string.** Pester deletes EVERY occurrence of
  `because` plus the whitespace after it from the rendered message (Pester 6.2.0,
  `Pester.psm1:14345`), so the failure reads as scrambled prose. Use "since", or restructure.
- **Build a token-shaped fixture with `New-OPIMTestAccessToken`, never write one as a literal.**
  Dot-source `tests/Unit/TestHelpers/OPIMTestToken.ps1` in the root `BeforeAll`, after the
  tripwire. `New-OPIMTestAccessToken -TenantId <guid>` builds `header.payload.signature` at runtime,
  with placeholder claims and the signature segment `NOT-A-REAL-TOKEN`; `-ObjectId <guid>` sets the
  `oid` claim, and `-NoTenant` and `-NoObjectId` leave the `tid` or the `oid` claim out, for a token
  whose tenant or account cannot be read.
- **Build a failed-request record with `New-ScrubFixture`, never a local copy.** Dot-source
  `tests/Unit/TestHelpers/OPIMScrubFixture.ps1` in the root `BeforeAll`, after the tripwire.
  `New-ScrubFixture` returns `Request` (an `HttpRequestMessage` carrying an `Authorization` header
  built at runtime and ending in `NOT-A-REAL-TOKEN`), `Exception` (an `HttpResponseException`
  whose response points back at that request) and `Record` (the `ErrorRecord` `HttpFail`, with the
  request as its target); `-Status`, `-Content`, `-RetryAfter`, `-Uri` and `-TokenShape` (`Plain`,
  or `Jwt` for a test that looks for `eyJ` in a rendered error) shape it.
- **Test data:** typed `PSCustomObject` input carrying the module's type names
  (`Omnicit.PIM.DirectoryEligibilitySchedule`, `Omnicit.PIM.AzureEligibilitySchedule`,
  `Omnicit.PIM.GroupEligibilitySchedule`), PascalCase variables, `contoso`/`fabrikam` for any
  tenant label, and an assertion on the output type tag rather than on a raw hashtable. Durations
  in a request body are ISO 8601 (`PT1H`).

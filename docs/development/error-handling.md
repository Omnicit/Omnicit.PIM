# Error handling

Moved verbatim out of `CLAUDE.md`, which keeps the hard rules and a table of these files.
A section named in bold, such as **Error Handling**, is a `##` section of `CLAUDE.md` or of a
file in `docs/development/`; the table in `CLAUDE.md` says which file holds it. A file:line
reference was measured when the text was written and can drift; re-measure before relying on it.

## Error Handling

- **Non-terminating errors** in public functions: `$PSCmdlet.WriteError()` followed by `return` (in
  a `process` block) or `continue` (inside a `foreach` loop over multiple items). Never use bare
  `throw` in a public function -- it terminates the pipeline and prevents
  `-ErrorAction SilentlyContinue` from working. No public function holds a `throw`: the ARM gate
  stands inside `Invoke-OPIMArmRequest`, so its refusal reaches the three `*-OPIMAzureRole`
  cmdlets as a record the transport threw, which the catch around the request writes as itself
  (see **Authentication Architecture**). `Wait-OPIMDirectoryRole` holds no
  `throw`, and every outcome is per request and non-terminating: a failed request is
  `ActivationRequestFailed` (through `Write-OPIMRequestOutcome`), a request still in progress at its
  deadline is `ActivationWaitTimedOut` (Ruling P3: the timeout used to end the command; one slow
  request no longer ends the wait for the others, though under `-ErrorAction Stop` it still ends the
  command), and a failed poll is written as itself. The expiry error in its `process` block -- a
  request whose end date has already passed, which is not polled -- is `ActivationAlreadyExpired`
  (Ruling R-P5: no existing id says "nothing to wait for"), category `InvalidArgument`, with the
  request as its target, written through `Write-CmdletError -Cmdlet $PSCmdlet` so the record
  carries the command's own name (`ActivationAlreadyExpired,Wait-OPIMDirectoryRole`).
- **Private helpers** such as `Resolve-OPIMSchedule` and `Restore-GraphProperty` may
  `throw` on caller error, and `Invoke-OPIMGraphRequest` and `Invoke-OPIMArmRequest` throw the
  converted error, or a gate's refusal, by design: the caller is responsible for catching and
  routing it.
- **The account check has one owner.** `New-OPIMAccountMismatchError` builds `AccountMismatch`
  (category `AuthenticationError`, the session tenant as its target): an ARM token whose `oid` is
  not the account of the session's Graph token, or, with `-Unreadable`, one whose account cannot be
  read or compared; and, with `-Source Graph`, a new Microsoft Graph token of a sign-in that
  continues the session but answers for another account (EntraRBAC BL-119). Its message names only
  the tenant, never an account or an object id. `Initialize-OPIMAuth` raises it for a new ARM token
  and a continuing Graph token, and `Get-OPIMArmRefusal` returns it before an ARM request; build the
  record nowhere else. `InteractiveSignInUnavailable` (category `AuthenticationError`) is built in
  `Initialize-OPIMAuth` only. `ArmTokenAcquisitionFailed` is built in
  `Invoke-OPIMArmRequest` only, and `ArmTransportError` there and in `Convert-OPIMArmHttpException`
  only.
- **The access gate has one owner for each half.** `Test-OPIMWriteRequest` decides what a write is
  (every method but `GET`; it fails closed), and `New-OPIMReadOnlySessionError -Method` builds
  `ReadOnlySession` (category `PermissionDenied`, the upper-cased method as its target, `unknown`
  for an empty one); its message names only the method -- never a token, a body, an address or a
  query string -- and says to run `Connect-OPIM` to sign in with write permissions. Only the two
  transports raise it, terminating and followed by a `return`, for a write on a session whose
  `Access` is not exactly `ReadWrite` (see **Access mode and client id** under **Authentication
  Architecture**); build the record nowhere else. It reaches a pillar cmdlet as a record the
  transport threw, which the existing catch scrubs first and writes as itself
  (`ReadOnlySession,Enable-OPIMDirectoryRole`), going on with the next item. The two refusals of a
  client id -- one that is not a GUID, and an own client id with no tenant -- are `InvalidArgument`
  records with no error id, as the module's other validation errors; `Get-OPIMTenantMapClientId`
  raises the stored form's.
- **Name errors have one owner.** `New-OPIMScheduleNameError` builds `AmbiguousName` (category
  `InvalidArgument`) and `EligibleRoleNotFound` and `ActiveRoleNotFound` (`ObjectNotFound`), with
  their messages; build those records nowhere else. `AmbiguousName` lists every candidate in its old
  form and never names one as the answer; `Resolve-OPIMSchedule` throws all three with
  `ThrowTerminatingError`, and the pillar cmdlet's catch writes them (non-terminating), so a name
  that cannot be resolved ends neither the pipeline nor the next name. `IdentityNotFound` stays the
  id for an `-Identity` that matches nothing; an `-Identity` that matches several is written as
  `AmbiguousName` (the message says "identity"), and the cmdlet returns without acting. An entry of
  a tenant alias that matches several active posts is written by `Disable-OPIMMyRole` as the same
  `AmbiguousName`, built with `-Configuration` (the message says "configured entry").
  `ActiveRoleNotFound` has one more message of its own, built with `-JustDeactivated` (OPIM-50): the
  service reports that the assignment does not exist, it was deactivated moments ago, and the list
  of active assignments can still show it for a short while (Microsoft Graph for a directory role or
  a group, Azure Resource Manager for an Azure role). The switch takes the place of
  `-AlreadyInactive` and `-ActiveForm`. Only `Disable-OPIMEntraIDGroup` uses it today, in its
  catch, for the Graph code `RoleAssignmentDoesNotExist` alone (R-50a, recorded live 2026-10-07 in
  `docs/live-verification/fix-pin-the-tenant-and-scrub-the-token-checklist.md`): `BadRequest` (the
  second code seen live, generic for any refused request) and every other refusal are written as
  themselves, and `ActiveDurationTooShort` still goes through its converter first. A new match
  needs a measured code AND message, never a status.
- **`LinkedEligibilityNotFound` has one owner.** `ConvertTo-OPIMTenantMapKey` builds it (category
  `ObjectNotFound`, the instance as its target) and throws it with `ThrowTerminatingError` when an
  active Azure role cannot be stored in the tenant map (OPIM-22): its
  `LinkedRoleEligibilityScheduleId` names no eligibility (empty, missing, or ending in `/`), or it is
  a full ARM id whose scope (the text before
  `/providers/Microsoft.Authorization/roleEligibilitySchedules/`, found and compared
  `OrdinalIgnoreCase`) differs from the instance's `ScopeId` -- an activation at a narrower scope. A
  bare link, or the provider-only form, is not refused: it is stored with the instance's scope, and
  the scope is proven when the entry is read (see **The stored keys** under **Configuration CRUD**).
  The two cases carry messages of their own; build the record nowhere else.
  `Install-OPIMConfiguration` and `Set-OPIMConfiguration` call the helper with `-ErrorAction Stop`
  in a `try` whose catch scrubs first, writes the record (non-terminating) and skips only that piped
  object; the others are still stored.
- **Request status has one owner.** `Get-OPIMRequestOutcome` classifies a status (Succeeded,
  InProgress, AwaitingDecision, Failed; table in its help; `-Deactivate` for SelfDeactivate, whose
  success is `Revoked`); `Write-OPIMRequestOutcome` writes the status back onto the request and
  returns it, returns it with a warning, or writes `ActivationRequestFailed`; `New-OPIMRequestError`
  is the single owner of `ActivationRequestFailed` and `ActivationWaitTimedOut`; build those records
  nowhere else. An unknown status is a failure, never a success.
- **A list that cannot be read is reported as itself, never as "not found" (OPIM-12).** A command
  that lists in order to resolve or act calls the `Get-OPIM*` listing with `-ErrorAction Stop` in
  a `try` whose catch scrubs first. `Resolve-OPIMSchedule` rethrows the listing's own record
  (`throw $PSItem` keeps its id, such as `Forbidden,Get-OPIMDirectoryRole`), and every pillar
  cmdlet catches what the resolver throws, scrubs first and writes it as itself -- an error of that
  NAME. The `Enable-` cmdlets resolve each name of `-RoleName` / `-GroupName` in a `try` of its own,
  so a failed name (unreadable listing, ambiguous or not found) never stops the next one; a
  `Disable-` or `Get-` cmdlet takes one name and returns. Under the `Stop` error preference the
  first such write ends the command, as for any non-terminating error. The `-Identity` paths of the
  six `Enable-`/`Disable-` cmdlets write the record and stop for that identity, with no
  `IdentityNotFound`; a written record keeps the listing's id with the writing cmdlet as its suffix
  (`Forbidden,Enable-OPIMDirectoryRole`, measured 2026-10-07). Each pillar of
  `Enable-`/`Disable-OPIMMyRole` writes it and skips the rest of that pillar only: nothing the
  failed listing read is acted on, no "no eligible" or "not currently activated" message is
  written for it, and the other pillars still run -- except under the `Stop` error preference,
  where the first such write ends the command.
- **Every refusal inside `pim` and `unpim` reaches the caller (OPIM-52).** Each of the six pillar
  calls of `Enable-OPIMMyRole` and the nine of `Disable-OPIMMyRole` redirects the pillar's error
  stream into the converter, `... 2>&1 | ConvertTo-OPIMMyRoleResult -Cmdlet $PSCmdlet`, which
  removes the pillar's own entry of each error record from `$global:Error`
  (`Remove-OPIMErrorRecord`) and writes the record through the calling command
  (`$Cmdlet.WriteError`). A pillar piped into the converter is not the last command of its
  pipeline, so without this its errors never reached the caller's `-ErrorVariable`. A refusal is now
  in `-ErrorVariable` and on the error stream with the ErrorId and message the pillar gave it and
  `pim`'s or `unpim`'s own name as the suffix
  (`RoleAssignmentRequestPolicyValidationFailed,Enable-OPIMMyRole`).
  The pillar runs with `-ErrorAction Continue` when the caller's preference is `SilentlyContinue`
  (its errors would never reach the error stream to be redirected) or `Inquire` (so the user is
  asked once, by the command, and never twice), and with the inherited preference otherwise: `Stop`
  still ends the command at the first refusal, after the results already emitted, and `Ignore`
  still records nothing. A new pillar call in either command takes the same shape.
- **`Write-CmdletError`** (private) emits a structured record. Its `-Message` expects an
  `[Exception]`, not a string (`Write-CmdletError.ps1:76`) -- always wrap bare strings:
  `[System.Exception]::new('message')`. `-InnerException` chains a caught exception, `-Terminating`
  throws instead of writing, and `-ErrorRecord` re-emits a record unchanged.
- **`ErrorDetails` must be set via the constructor** -- plain string assignment is silently ignored
  in some PowerShell versions:
  ```powershell
  $Err.ErrorDetails = [System.Management.Automation.ErrorDetails]::new('Your message here.')
  ```
- **Graph errors and ARM errors each have a converter of their own.** A Graph failure reaches the
  caller as the record `Convert-GraphHttpException` built inside the wrapper: the Graph `error.code`
  as `FullyQualifiedErrorId` and `"<code>: <message>"` as `ErrorDetails`. Without a Graph code it
  keeps the input record's id string (else its exception's type name) and reads
  `"HTTP <n>: <message>"` when there is a status -- a status is never turned into an id of its own
  (no new ErrorId). It never chains the original exception -- that exception reaches the request
  message and its token -- and it is never the raw record itself.
  An ARM failure reaches the caller as the record `Convert-OPIMArmHttpException` built inside
  `Invoke-OPIMArmRequest` from the status and the body only -- it never reads a header: the ARM
  `error.code` as `FullyQualifiedErrorId` and `"<code>: <message>"` as its message and
  `ErrorDetails`, with each `error.details` entry appended in parentheses; without a code the id is
  `ArmTransportError` and the text `"HTTP <n>: <message>"`. It chains no exception, its category is
  `OperationStopped` and its target the request path. A cmdlet inspects
  `$PSItem.FullyQualifiedErrorId` (`.Split(',')[0]` where the id carries a suffix, as
  `Get-OPIMAzureRole.ps1:146` does) and passes the record to `$PSCmdlet.WriteError()` or rewraps it
  with `Write-CmdletError`.
- **Special error codes have converters.** `ConvertTo-ActiveDurationTooShortError` turns
  `ActiveDurationTooShort` (a deactivation within 5 minutes of the activation) into a readable
  error in the three `Disable-` cmdlets; `ConvertTo-PolicyValidationError` does the same for
  `RoleAssignmentRequestPolicyValidationFailed` in the three `Enable-` cmdlets. Each reads the
  record's id and message only, never an inner exception, since neither transport's record chains
  one, and returns `$false` when the error is not its kind; the caller then writes the original.
  `Get-OPIMAzureRole` rewraps `InsufficientPermissions` with the rights it needs, in a new record
  that keeps no reference to the caught record: no inner exception, and the scope as its target
  object (never `Write-CmdletError`'s default `$PSItem`, which is the caught record).
- **Never print, log or persist an error record from a failed request, or anything reached through
  it.** The record `Invoke-MgGraphRequest` throws carries the raw `HttpRequestMessage`, whose
  `Authorization: Bearer` header holds the token in plain text, as its target object and through
  its exception's response. **`Remove-OPIMErrorRecord -Record $PSItem` is the FIRST statement of
  every catch in a file that reaches a transport command** -- directly or through any module
  function it calls -- and `tests/QA/sourcehygiene.tests.ps1` holds that rule over the whole call
  closure, nested functions included. It clears the `Authorization` header ON the shared request
  object, which also disarms every copy of the record that already escaped (the caller's
  `-ErrorVariable`, a nested frame's republished record), and then removes the entry from the
  caller's `$global:Error` whose `Exception` is the same object. It never throws and emits
  nothing. Never use `$null = $Error.Remove($PSItem)` instead: it removes nothing, since a
  module's `$Error` is a private list and the record bound to `$PSItem` is not the instance
  PowerShell stored in `$global:Error`. The gate's exemption table is empty, and an entry there
  needs a structural predicate on the catch's try body, never a file name alone. Two things lie
  outside the gate. It checks catches, not that a raw call HAS one: a raw transport call outside
  any `try` is not scrubbed -- none is left today, since the `Connect-MgGraph -AccessToken` hand-off
  in `Initialize-OPIMAuth` sits in a `try` whose `catch` scrubs first and rethrows, AzAuth's
  `Get-AzToken` runs inside the `try` around its nested `Invoke-OPIMAzTokenCall`, and
  `Invoke-WebRequest` inside the one in `Invoke-OPIMArmSingle` -- so wrap any new raw call. And its
  call closure follows command names, string constants that name a PRIVATE function, and every
  command in a constant string handed to `[scriptblock]::Create`, public or private, since that
  string is run -- but never a public name in a plain string, a string built at run time or one
  run by `Invoke-Expression`, so review has to catch a call made that way. The run-string edge is
  what brings the six completer classes inside the closure: they reach the `Get-OPIM*` cmdlets
  through `[scriptblock]::Create('Get-OPIM...')`, and their catches scrub first, like every other,
  before they print the message with `Write-Host`. A request behind the error they catch has
  normally been scrubbed already by a catch inside the cmdlet that failed; theirs makes sure of it.
- **Error flow patterns:**
  ```powershell
  # In process blocks (single-item cmdlets: Disable-*, Get-*): use return
  process {
      try { ... } catch {
          $PSCmdlet.WriteError($Err)
          return   # <-- not continue
      }
  }

  # In foreach loops (Enable-* with multiple roles): use continue to try the next one
  foreach ($Role in $ResolvedRoles) {
      try { ... } catch {
          $PSCmdlet.WriteError($Err)
          continue   # <-- not return
      }
  }
  ```

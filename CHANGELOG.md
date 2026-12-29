# Changelog for Omnicit.PIM

The format is based on and uses the types of changes according to [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

Sign in with an app registration of your own, or read-only.

- `Connect-OPIM -ClientId` signs in to Microsoft Graph with an app registration of your own instead
  of Microsoft Graph Command Line Tools. In a tenant where users may not consent to that app, an
  administrator consents yours once and the "Approval required" prompt goes away.
  `Install-OPIMConfiguration` and `Set-OPIMConfiguration` take `-ClientId` to store it with a tenant
  alias, and `Connect-OPIM -TenantAlias`, `pim` and `unpim` then sign in with it.
  `Set-OPIMConfiguration -ClientId ''` removes it, and `Get-OPIMConfiguration` returns it as the
  `ClientId` property. A client id that is not a GUID, given or stored, is refused before any
  sign-in, and an own client id needs a tenant (`-TenantId`, `-TenantAlias` or a signed-in session).
  A command that names no client id keeps the client of a session in the same tenant; every new
  session without one uses Microsoft Graph Command Line Tools, as before. Azure Resource Manager
  signs in as before and needs no permission on your app. A device code sign-in with your own app
  needs a multitenant app, since AzAuth asks for the code without naming the tenant: with a
  single-tenant app it waits until Ctrl+C, so the module warns first. To use a single-tenant app,
  sign in without `-DeviceCode`.
- An app registration of your own is asked for narrower write permissions: the eligibility
  schedules as read permissions (`RoleEligibilitySchedule.Read.Directory`,
  `PrivilegedEligibilitySchedule.Read.AzureADGroup`), since the module only lists them, and the
  assignment schedules as read and write. The built-in client asks for the same six permissions as
  before, so a tenant that consented them sees no new prompt. The README lists the delegated
  permissions to grant for each mode.
- `Connect-OPIM -ReadOnly` signs in with read permissions only and makes the session read-only: the
  `Get-` cmdlets list as usual, and every request that would change something, to Microsoft Graph
  or to Azure, is refused with the new error `ReadOnlySession` before it is sent. An `Enable-` or
  `Disable-` cmdlet on such a session writes the error and sends nothing. The PIM read permissions
  of Microsoft Graph need an administrator's consent too, so `-ReadOnly` with the built-in client
  can still ask for approval.
- `pim` and `unpim` sign in read-write: on a read-only session they sign in again with the
  write permissions before they act. `-WhatIf` keeps a read-only session read-only. `Connect-OPIM`
  without `-ReadOnly` signs in read-write as well, and another mode or another client id than the
  session's is a new sign-in.

## [0.7.3] - 2026-12-04

The listings now show what the PIM portal's My roles shows, and a deactivation never touches a
permanent assignment.

- `Get-OPIMDirectoryRole`, `Get-OPIMEntraIDGroup` and `Get-OPIMAzureRole` with `-Activated` (and the
  active rows of `-All`) list every active assignment, as the portal's Active assignments tab does:
  your activations and your permanent assignments, held directly or through a group. A role that a
  role-assignable group gives you while its membership is active is listed as a permanent
  assignment held through that group. Before, only your own activations were listed.
- Every active row carries `CanDeactivate`: true for an activation, false for a permanent assignment.
  `Get-OPIMDirectoryRole -Activated | Where-Object CanDeactivate` lists what you can deactivate.
- The `Disable-` cmdlets and `Disable-OPIMMyRole` deactivate activations only. A permanent assignment
  that is named, piped or given by `-Identity` is left as it is, with a warning, and no request is
  sent; a name held only permanently is reported as such. Piping a listing into a `Disable-` cmdlet
  therefore deactivates the activations and leaves the rest. Tab completion for the `Disable-`
  cmdlets offers activations only.
- `Install-OPIMConfiguration` and `Set-OPIMConfiguration` do not store a permanent assignment piped
  from `-Activated`: it is skipped with a warning, as `pim` has nothing to activate for it.
- A permanent assignment does not count as already active: `Enable-` cmdlets still request the
  activation of an eligibility you also hold permanently, as before.
- Listing a role by name returns every active row of it, an activation and a permanent assignment of
  the same role at the same scope, instead of refusing the name as ambiguous.
- The default tables show the portal's columns: Role, Scope (Resource and Resource type for Azure,
  Group and Role for groups), Membership, Condition (Azure), State and End time, which reads
  `Permanent` for a post without an end. The principal column is gone; every property is still on
  the object. Rows gain `Membership`, `State` and `EndTime`, and Azure rows `ResourceType` and
  `ViaGroup`, the group an Azure eligibility or permanent assignment is held through. The portal's
  Group type column is not shown: the module's Microsoft Graph permissions cannot read it.
- `Enable-OPIMAzureRole` activates an Azure role you are eligible for through a group. Azure Resource
  Manager refused the request before, as it named the group; it now names your own account, and the
  role is activated for you alone.

## [0.7.2] - 2026-11-04

The sign-in fixes that Omnicit.EntraRBAC published after 0.7.1, and AzAuth 2.11.0 or later is now
required.

- A session signed in through the system browser is renewed without a prompt when a command starts
  near the token's expiry, where AzAuth can answer from the sign-in it already holds: for the same
  account and tenant only, and otherwise the browser opens once, as before. A session that signs in
  to both Microsoft Graph and Azure, and a token that Microsoft Graph or Azure rejects, still sign in
  again. This is read from AzAuth's source, not yet measured against a tenant, and it means fewer
  prompts, not none. Device code sessions are unchanged.
- A new sign-in that continues the session -- a renewal, a sign-in after a rejected token or an ACRS
  step-up -- answered by another account than the one the session signed in with is refused with
  `AccountMismatch`. The token is not used and the session stays the account it was; run
  `Disconnect-OPIM` first to sign in as another account. Before, the session quietly continued as
  the account picked in the browser.
- In a PowerShell started with `pwsh -NonInteractive` a sign-in in the system browser is refused with
  the new `InteractiveSignInUnavailable` before any token is requested, instead of waiting for a
  browser. Use `-DeviceCode` there.
- A Microsoft Graph or Azure listing that cannot be read to its end is an error, never a shorter
  list: a later Graph page that carries no list at all, a Graph next link back to a page already read and a listing past
  100000 pages are now refused as well. A claims challenge is stepped up only while the module holds
  a sign-in.

## [0.7.1] - 2026-10-11

Microsoft Graph now signs in through AzAuth's `Get-AzToken`, as Azure already did, and the module
builds no MSAL client of its own. 0.7.0 could not sign in when a Microsoft.Graph.Authentication
newer than 2.36.0 was loaded beside AzAuth: `Connect-OPIM`, `pim` and every other command that signs
in failed with "Could not load file or assembly 'Microsoft.IdentityModel.Abstractions,
Version=8.14.0.0, ...'" and "Failed to build MSAL PublicClientApplication via reflection". This
version signs in with any Microsoft.Graph.Authentication from 2.36.0 on, imported before or after
AzAuth, so the workaround for 0.7.0
(`Import-Module Microsoft.Graph.Authentication -RequiredVersion 2.36.0` before Omnicit.PIM) is no
longer needed. A first sign-in asks as before: one browser window or one device code for Microsoft
Graph, and one more for Azure with `-IncludeARM`, and a token with more than five minutes left is
still reused without asking. What changes is the renewal: a token near its expiry, or one Microsoft
Graph rejects, now signs in again, in a browser window or with a new device code, where 0.7.0 often
renewed it silently, and a token Azure rejects now signs in to both Microsoft Graph and Azure again.
A failed Microsoft Graph sign-in is still `InteractiveAuthFailed` or `DeviceCodeAuthFailed`; the
MSAL errors `MsalAssemblyNotFound`, `MsalBuilderTypeNotFound`, `MsalBuildFailed` and
`MsalWithClaimsNotFound` no longer occur.

## [0.7.0] - 2026-10-11

Azure roles (`Get-`, `Enable-` and `Disable-OPIMAzureRole`, and the Azure part of `pim` and `unpim`)
now sign in with AzAuth and send their requests themselves. Installing the module brings AzAuth
(2.9.0 or later) and Microsoft.Graph.Authentication instead of Az.Resources and Az.Accounts,
importing it loads no Az module, and it now requires PowerShell 7.4 or later. A script that used an
Az command only because this module brought it along must install and import that module itself.
The Azure sign-in leaves your own Az context alone, and its token must be for the Graph session's
tenant and account, else `TenantMismatch` or the new `AccountMismatch`, and nothing is sent. Output
keeps its property names, but Az's .NET type names are gone: instead of `-is` against an Az type,
test `$Obj.PSObject.TypeNames -contains 'Omnicit.PIM.AzureEligibilitySchedule'` (or another
`Omnicit.PIM.Azure*` name). `Disconnect-OPIM` clears the module's Azure token, not AzAuth's own
sign-in in the PowerShell process.

`Connect-OPIM`, `pim` and `unpim` take `-Environment`: `Global` (the default, also for a Microsoft
365 GCC tenant), `USGov` (GCC High), `USGovDoD` or `China` (21Vianet), and every sign-in and request
then goes to that cloud. A command for the session's tenant keeps the session's cloud, and naming
another cloud signs in again. `Install-` and `Set-OPIMConfiguration -Environment` store a cloud
other than `Global` on a tenant alias, which `-TenantAlias` then signs in to (`Global` when it
stores none); a stored cloud the module does not know is refused before any sign-in. A 0.6.x module,
like 0.7.0-preview0001 to 0003, ignores the stored cloud: it signs in to the global cloud, where the
tenant does not exist, so the sign-in fails, and when it changes the map it writes it back without
the cloud of every alias, which this version then reads as `Global`. Only `Global` is verified live;
the sovereign clouds are covered by unit tests only, and a China sign-in may need an application of
the tenant's own, which the module does not yet take.

`pim` and `unpim` now pass on every refusal of the activations and deactivations they make, such as
an activation the policy refuses for a missing justification: it is written as their own error and
reaches `-ErrorVariable`, also under `-ErrorAction SilentlyContinue`. The seconds right after a
change are handled too. An Azure activation refused with `RoleAssignmentExists` because an earlier
assignment has just ended is sent again, as a new request, for up to a minute (or reported as
already active); no other refusal starts that retry, and a role assigned to you permanently,
refused the same way, is reported only when the minute is up. A group deactivation that Graph
refuses with `RoleAssignmentDoesNotExist`, as it does when the group was deactivated moments
before, is `ActiveRoleNotFound`. And `Get-OPIMAzureRole -Activated -Scope` reads at the root and
keeps only that scope, so a new activation shows at once.

Microsoft Graph requests now wait out throttling that outlasts the Graph SDK's own retries, within
the bounds Azure requests use: a 429, or a read's 503 with `Retry-After`, is sent again after the
wait the service names (or a short, growing one), at most two minutes each and five minutes per
request, with at most ten retries; a change is sent again only after a 429, which comes before the
service acts. Beyond those SDK retries, tab completion never waits out throttling and a `-Wait` poll
never waits past `-TimeoutSeconds`; completing role and group names is fast for hundreds of them.
Each GitHub release and its version tag now always point at the commit whose build was published.

## [0.6.0] - 2026-10-09

Roles and groups can be named by display name, as `Enable-OPIMEntraIDGroup 'Finance Team' -AccessType Owner` (a group name alone means membership), and completion offers the bare name when unique. A name or `-Identity` matching several is refused with the candidates (`AmbiguousName`) and nothing changes; `-Scope` (a role, where the command has it), `-AccessType` (a group) or the tab-completed form picks one. A name matching nothing is `EligibleRoleNotFound` (`ActiveRoleNotFound` when deactivating, saying if the role is only eligible or active under another name); neither stops the command or the next name. `Get-OPIMAzureRole -RoleName` and `-Identity` work below the root scope without extra rights, `-All -Scope` returns only that scope's roles, and a `-Scope` ending in a slash is refused.

A failed or denied request is an error (`ActivationRequestFailed`), and one awaiting approval or provisioning returns with a warning. `-Wait` stops after `-TimeoutSeconds` (default 300, `ActivationWaitTimedOut`); `Wait-OPIMDirectoryRole` checks requests in turn (`-ThrottleLimit` is ignored) and writes an expired one as `ActivationAlreadyExpired`. An active role or group is not requested again, `-Activated` lists activations only, `-Hours` is 1-24, `-NotBefore` works for Azure, and a time without an offset is local. Lists read every page; an unreadable list is its own error, not "not found", and a directory role whose administrative unit is unreadable is listed, with a warning, instead of ending the list. An ownership held as a group's only owner cannot be deactivated and does not end: activate ownership only of a group with another owner.

`pim` and `unpim` act on a directory role only at the scope its tenant map entry names (`roleDefinitionId|directoryScopeId`). An old entry, the role id alone, means `/` only and activates nothing for a role eligible only below it: pipe the alias's directory roles to `Set-OPIMConfiguration` again. An active Azure role from `-Activated` is stored with its eligibility and its own scope; one activated at another scope than its eligibility is refused (`LinkedEligibilityNotFound`) or matches nothing. A 0.5.x module reading a 0.6.0 map acts on no directory role, or Azure role from `-Activated`, whose entry names a scope. `unpim` refuses an entry matching several (`AmbiguousName`). The map's default path is `$HOME/.config/Omnicit.PIM/TenantMap.psd1` everywhere (unchanged on Windows), an apostrophe no longer breaks it, and `Set-OPIMConfiguration` keeps the tenant of an old string-form alias. `Install-OPIMConfiguration` without `-TenantId` takes its tenant only from the module's own sign-in, or refuses (`TenantIdNotResolvable`).

`-DeviceCode` on `Connect-OPIM`, `pim` and `unpim` signs in with a code entered on any device, for Azure too with `-IncludeARM`; the session keeps the mode until `Disconnect-OPIM`.

A session stays on its tenant: a command naming none keeps it, a token for another is refused (`TenantMismatch`), and Azure signs in to it, reuses a sign-in only for the same account and asks for no subscription. Nothing is sent under a Graph session another `Connect-MgGraph` started (`GraphSessionChanged`): run `Disconnect-OPIM`, which also disconnects that session, and sign in again. A command whose sign-in was refused sends nothing more (`SignInRefused`), and after a failed Azure sign-in (`AzureConnectFailed`) nothing goes to Azure under an earlier one. `pim` and `unpim` stop if the Graph sign-in fails and skip only Azure if the Azure one does, unless the error preference is `Stop`. Errors from a failed Graph request or Azure role command no longer carry your sign-in token.

Messages and help are ASCII (`--` and `->` mean a dash or arrow), and `Get-Help about_Omnicit.PIM` lists every command by area.

## [0.5.1] - 2026-05-29

This section collects every change up to and including 0.5.1. Until that release the notes were kept under a single Unreleased heading, so they are not split per version.

### Added

- `Get-OPIMCurrentTenantInfo` private helper — resolves the current tenant GUID and display name from the active Graph session. Used by `Install-`, `Set-`, and `Remove-OPIMConfiguration` to enrich the confirmation prompt.
- `Install-OPIMConfiguration` now auto-resolves `-TenantId` from the active Graph context when the parameter is omitted. A non-terminating error is emitted when no `-TenantId` is supplied and no active Graph session is available.
- `ConvertTo-ActiveDurationTooShortError` and `ConvertTo-PolicyValidationError` private helpers centralise the cooldown and PIM-policy error-handling patterns previously duplicated across all six `Enable-/Disable-OPIM*` cmdlets.
- PSScriptAnalyzer suppressions added to all six argument-completer classes (`AzureEligibleRoleCompleter`, `AzureActivatedRoleCompleter`, `DirectoryEligibleRoleCompleter`, `DirectoryActivatedRoleCompleter`, `GroupEligibleCompleter`, `GroupActivatedCompleter`).
- `Connect-OPIM` (alias `Connect-PIM`) — new public cmdlet to pre-authenticate against Microsoft Graph and optionally Azure. A single browser prompt covers all PIM surfaces (directory roles, Entra ID groups, Azure RBAC). All `Get-/Enable-/Disable-OPIM*` cmdlets call this automatically on first use.
- `Disconnect-OPIM` (alias `Disconnect-PIM`) — new public cmdlet to clear all cached session tokens and disconnect from Graph and Azure.
- Centralized MSAL-based authentication layer (`Initialize-OPIMAuth`, `Get-OPIMMsalApplication` private helpers). All PIM cmdlets now share a single token-acquisition flow that caches the result and is idempotent when called multiple times in the same session.
- ACRS Conditional Access claims-challenge handling moved into `Invoke-OPIMGraphRequest`. A single reactive browser re-prompt is issued when Graph returns a step-up challenge, eliminating repeated browser windows when activating multiple roles in one `Enable-OPIMMyRole` call.
- `Invoke-OPIMGraphRequest` private wrapper replaces direct `Invoke-MgGraphRequest` calls throughout the module. Provides bearer-token security (removes raw error records before any processing), ACRS retry, and consistent `Convert-GraphHttpException` error conversion.
- `-Identity` parameter (ParameterSetName `ByIdentity`) added to all six `Enable-OPIM*` and `Disable-OPIM*` cmdlets. Activates or deactivates a role/group by schedule ID (or schedule `Name` for Azure) without tab completion. For `Disable-*` cmdlets, the ID must correspond to an active schedule instance (from `Get-OPIM* -Activated`). For Azure RBAC the identity is the `Name` property.
- `Get-OPIMDirectoryRole`, `Get-OPIMEntraIDGroup`, and `Get-OPIMAzureRole` gain a new `-All` ParameterSet that returns **both** eligible and active schedules for the current user in a single call. `-All` and `-Activated` are mutually exclusive.
- `Get-OPIMDirectoryRole` — new `-RoleName` positional parameter (`[Position = 0]`) with tab completion via `DirectoryEligibleRoleCompleter`. Extracts the schedule ID from the trailing `(id)` and performs a dual-search across eligible and active endpoints.
- `Get-OPIMEntraIDGroup` — new `-GroupName` positional parameter (`[Position = 0]`) with tab completion via `GroupEligibleCompleter`. Extracts the schedule ID from the trailing `(id)` and performs a dual-search across eligible and active endpoints.
- `Get-OPIMAzureRole` — new `-RoleName` positional parameter (`[Position = 0]`) with tab completion via `AzureEligibleRoleCompleter`, and new `-Identity` parameter for direct look-up by schedule `Name`. Both perform dual-search across eligible and active endpoints.
- Combined schedule view: When `-All`, `-RoleName`/`-GroupName`/`-Identity` trigger dual-search, all three `Get-OPIM*` cmdlets now return `Omnicit.PIM.*CombinedSchedule` typed objects with a `Status` column (`Eligible` or `Active`) for consistent table output across both result types.
- New format/type files for combined schedule views: `Omnicit.PIM.DirectoryCombinedSchedule`, `Omnicit.PIM.GroupCombinedSchedule`, `Omnicit.PIM.AzureCombinedSchedule` — each with a `Status` column in the default table view.
- `Invoke-GraphWithAcrsRetry` (private) — wraps `Invoke-MgGraphRequest` for PIM activation POST requests with automatic ACRS claims-challenge retry via MSAL interactive authentication. Used by `Enable-OPIMDirectoryRole` and `Enable-OPIMEntraIDGroup`.
- `Enable-OPIMMyRole` gains four new switch parameters: `-AllEligible`, `-AllEligibleDirectoryRoles`, `-AllEligibleEntraIDGroups`, `-AllEligibleAzureRoles`. These bypass the TenantMap filter and activate all eligible roles in the selected categories, each requiring interactive ShouldProcess confirmation (supports `-WhatIf`/`-Confirm`).
- `Omnicit.PIM.AzureAssignmentScheduleRequest` type with matching `Format.ps1xml` and `Types.ps1xml` — enables consistent table output for `Enable-OPIMAzureRole` and `Disable-OPIMAzureRole` results.
- `Get-OPIMConfiguration` — reads the TenantMap.psd1 file and returns typed `Omnicit.PIM.TenantConfiguration` objects (one per alias). Supports `-TenantAlias` filter and `-TenantMapPath` override. Alias: `Get-PIMConfig`.
- `Set-OPIMConfiguration` — updates an existing tenant alias entry. Accepts `-TenantId` to change the GUID and pipeline input from `Get-OPIMDirectoryRole`, `Get-OPIMEntraIDGroup`, or `Get-OPIMAzureRole` to replace stored role/group lists. Categories not supplied via pipeline are preserved. Supports `-WhatIf`/`-Confirm`. Alias: `Set-PIMConfig`.
- `Remove-OPIMConfiguration` — removes a single tenant alias from the TenantMap.psd1 file while preserving all other entries. Supports `-WhatIf`/`-Confirm`. Alias: `Remove-PIMConfig`.
- `Export-OPIMTenantMap` (private) — shared PSD1 serializer extracted from `Install-OPIMConfiguration` and reused by `Set-OPIMConfiguration` and `Remove-OPIMConfiguration`.
- `Omnicit.PIM.TenantConfiguration` type with script properties `DirectoryRoleCount`, `EntraIDGroupCount`, and `AzureRoleCount` for concise table display.
- Pipeline safety guards: `Enable-OPIMDirectoryRole`, `Enable-OPIMEntraIDGroup`, `Enable-OPIMAzureRole` now skip pipeline objects already tagged as active assignment instances (e.g. objects piped from `Get-OPIM* -All` that have `Status = Active`), emitting a `Write-Verbose` message instead of attempting an activation that would fail.
- Pipeline safety guards: `Disable-OPIMDirectoryRole`, `Disable-OPIMEntraIDGroup`, `Disable-OPIMAzureRole` now skip pipeline objects tagged as eligible-only schedules (e.g. objects piped from `Get-OPIM* -All` that have `Status = Eligible`), emitting a `Write-Verbose` message instead of attempting a deactivation that would fail.

### Changed

- `Initialize-OPIMAuth` now disables the Web Account Manager (WAM) broker at **process scope** (`Update-AzConfig -EnableLoginByWam $false -Scope Process`) immediately before `Connect-AzAccount`, so Azure RBAC sign-in uses the system browser consistently with the Graph side instead of the WAM account picker that hangs in some terminals. The user's persisted Az config is never modified. (Unlike the previously removed Graph-side `Set-MgGraphOption -DisableLoginByWAM`, the Az-side `Update-AzConfig -EnableLoginByWam` toggle is honoured by `Connect-AzAccount`.)
- `Initialize-OPIMAuth` gains a `-ForceRefresh` switch that bypasses the cached-token idempotency check and forces MSAL to mint a fresh access token from the refresh token.
- `Install-OPIMConfiguration`, `Set-OPIMConfiguration`, and `Remove-OPIMConfiguration` now have `ConfirmImpact = 'High'`. The `ShouldProcess` confirmation prompt includes the tenant alias, display name, and resolved GUID, making it clear which tenant is being modified before any write occurs.
- `-TenantId` in `Install-OPIMConfiguration` is no longer `[Mandatory]`; it is auto-resolved from `Get-MgContext` when omitted.
- `Write-CmdletError` revamped: new `ErrorRecord` parameter set (pass-through), `InnerException` parameter for exception chaining, `[CmdletBinding()]` added. All public and private functions now use `Write-CmdletError` as the single error-emission entry point.
- All variable names across `Convert-GraphHttpException`, `Get-MyId`, `Invoke-OPIMGraphRequest`, `Export-OPIMTenantMap`, and completer classes updated to PascalCase per module code-style rules.
- **BREAKING** — `Get-OPIMDirectoryRole -All`, `Get-OPIMEntraIDGroup -All`, and `Get-OPIMAzureRole -All` no longer remove `filterByCurrentUser` / `asTarget()` to list all principals. They now return **both** eligible and active schedules for the **current user**. Admins seeking all-principals data should query the Graph API directly with elevated permissions.
- **BREAKING** — `-All` and `-Activated` are now mutually exclusive on all three `Get-OPIM*` cmdlets. Combining them raises a parameter binding error.
- `Enable-OPIMDirectoryRole`, `Enable-OPIMEntraIDGroup`, `Enable-OPIMAzureRole` — `-Justification` is now positional `[Position = 1]` and `-Hours` is positional `[Position = 2]`, enabling: `Enable-OPIMDirectoryRole 'Role (id)' 'Justification' 4`.
- **BREAKING** — `Enable-OPIMMyRole` now requires explicit activation intent. Calling it without `-TenantAlias` or an `-AllEligible*` switch emits a non-terminating error (`NoActivationTargetSpecified`) and exits immediately. Previously it silently activated all eligible roles using the current Graph context.
- `Enable-OPIMMyRole` — when `-TenantAlias` is used with a hashtable Config that omits a category key (`DirectoryRoles`, `EntraIDGroups`, `AzureRoles`), a `Write-Verbose` message is now emitted and that category is skipped instead of activating all eligible roles in it.
- `Enable-OPIMMyRole` — replaced bare `throw` calls (for TenantMap-not-found and alias-not-found errors) with `$PSCmdlet.WriteError()` + `return`, making the function honour `-ErrorAction SilentlyContinue`.
- `Enable-OPIMAzureRole` and `Disable-OPIMAzureRole` — output is now tagged with the `Omnicit.PIM.AzureAssignmentScheduleRequest` type name so the new format file applies.
- **BREAKING** — `Install-OPIMConfiguration` is now a create-only operation. It emits a non-terminating error if the alias already exists and instructs the user to call `Set-OPIMConfiguration` instead.
- **BREAKING** — the `-Force` parameter has been removed from `Install-OPIMConfiguration`. Update semantics (including category preservation) are now handled by `Set-OPIMConfiguration`.
- `Install-OPIMConfiguration` now delegates PSD1 serialization to the new private helper `Export-OPIMTenantMap`.

### Removed

- The `-Force` switch on `Install-OPIMConfiguration` has been removed (see Changed above).

### Fixed

- `Enable-OPIMMyRole`/`Get-OPIMAzureRole` no longer skip the Azure sign-in when a stale autosaved Az context exists in a fresh session. `Initialize-OPIMAuth` now validates the cached Az context with a silent `Get-AzAccessToken` before trusting it; if no token can be acquired it reconnects via `Connect-AzAccount` (restoring the expected second browser prompt for Azure RBAC).
- `Invoke-OPIMGraphRequest` now recovers from the PIM `RoleAssignmentRequestAcrsValidationFailed` activation error automatically. The claims challenge in this 400 response body is URL-encoded (`&claims=%7B...%7D`), a different encoding from the base64url `WWW-Authenticate: claims="..."` 401 form the parser previously handled. `Get-ClaimsFromException` now decodes both encodings (and raw JSON) and feeds the result to the existing MSAL `AcquireTokenInteractive().WithClaims()` step-up, so activations requiring a Conditional Access authentication context succeed with a single browser prompt and **no** manual `Disconnect-OPIM`.
- `Invoke-OPIMGraphRequest` ACRS retry no longer gates on the session-sticky `$script:_OPIMAuthState.ClaimsSatisfied` flag. Each call performs at most one step-up retry on its own, so a second activation in the same session that requires a claims challenge is no longer silently skipped.
- `Invoke-OPIMGraphRequest` now transparently re-authenticates and retries once when Graph rejects a bearer token as invalid/expired (HTTP 401 or `InvalidAuthenticationToken`/`CompactToken`/`token is expired`/`Lifetime validation failed`), via the new `Initialize-OPIMAuth -ForceRefresh` path (MSAL `AcquireTokenSilent().WithForceRefresh($true)`) — recovering without a destructive full disconnect.
- CI build (`Build & Package Module`) no longer fails with "The required module 'Configuration' is not loaded" when importing `ModuleBuilder`. `Configuration` and `Metadata` (ModuleBuilder's transitive runtime dependencies) are now listed explicitly in `RequiredModules.psd1` because PSResourceGet 1.0.1 does not install transitive `RequiredModules` during the bootstrap on a clean agent.
- `Get-OPIMDirectoryRole -Activated` no longer applies a post-filter of `assignmentType -eq 'Activated'`. All items returned by `roleAssignmentScheduleInstances` are inherently active assignments; the filter suppressed results when the real Graph API response omitted or differed in that field.
- `Get-OPIMEntraIDGroup -All` no longer throws `MissingParameters: The required parameters GroupId or PrincipalId is missing`. The PIM Groups API requires `filterByCurrentUser(on='principal')` even when listing all types; this is now preserved.
- `Get-OPIMAzureRole -All` no longer throws `InsufficientPermissions`. The `asTarget()` filter is now preserved with `-All`, restricting results to the current user at scope `/`.
- `Get-OPIMAzureRole -Activated -Scope '<specific-scope>'` now returns only instances at that exact scope. Previously, `Get-AzRoleAssignmentScheduleInstance` returned inherited parent-scope instances; these are now filtered out client-side when scope is not `/`.
- `Get-OPIMDirectoryRole`, `Get-OPIMEntraIDGroup` — improved `.PARAMETER Filter` documentation with OData examples. Added `.EXAMPLE` blocks for `-Filter` and `-Identity` usage.
- `Get-OPIMEntraIDGroup` — `-AccessType` filter now applies correctly when `-All` is combined with `-AccessType member` or `-AccessType owner`. Previously the filter was silently ignored in `-All` mode.
- `Get-OPIMAzureRole` — removed `[Alias('Id')]` from the `-Scope` parameter. PowerShell's prefix-matching treated `Id` as an abbreviation of `-Identity`, causing "Parameter set cannot be resolved" errors when `-Identity` was specified alongside the default `$Scope = '/'` binding.
- `Get-OPIMAzureRole` — `Add-Member -NotePropertyName Status` now uses `-Force` to prevent "Cannot add a member with the name 'Status' because a member already exists" errors when the same object is processed more than once (e.g. across multiple pipeline invocations).
- `Get-OPIMAzureRole` dual-search now correctly separates the `-Name` (Get parameter set) and `-Filter` (List parameter set) calls to `Get-AzRoleEligibilitySchedule` and `Get-AzRoleAssignmentScheduleInstance`. These are mutually exclusive parameter sets in Az.Resources; previously passing both parameters caused a parameter binding error.
- **Security**: All Graph API `catch` blocks now call `$null = $Error.Remove($PSItem)` as the first statement, removing the raw `HttpRequestMessage` (which contains the `Authorization: Bearer <token>`) from `$Error` before any further processing. Previously the bearer token could be inspected via `$Error` after a failed Graph call.
- `Enable-OPIMEntraIDGroup` and `Enable-OPIMDirectoryRole` now surface `RoleAssignmentRequestAcrsValidationFailed` (CAE/ACRS claims challenge) as a direct, non-terminating `AuthenticationError` with an actionable message directing the user to run `Connect-MgGraph` in a new PowerShell session. The previous WAM-disable/disconnect/retry logic has been removed because `Set-MgGraphOption -DisableLoginByWAM $true` is silently ignored when using the default Graph ClientId, making the retry ineffective and causing unnecessary session disconnection.
- All `IArgumentCompleter` class methods now invoke `Get-OPIM*` functions via `[scriptblock]::Create()` to ensure Pester mocks can intercept calls from .NET class method bodies.

### Performance

- **Module load time reduced by ~8 seconds** (~55% of total import time). Consolidated 13 individual `*.Format.ps1xml` files into a single `Omnicit.PIM.Format.ps1xml` and 13 `*.Types.ps1xml` files into a single `Omnicit.PIM.Types.ps1xml`. Previously each file triggered a full format/type table rebuild (~0.49s and ~0.11s per call respectively).
- `FormatsToProcess` re-enabled in the module manifest — format data is now loaded natively by PowerShell at zero extra cost. This was previously disabled because `Update-FormatData -PrependPath` was needed to override Az.Resources native types; that override (`RoleAssignmentScheduleRequest`) is no longer needed since all output is wrapped as `Omnicit.PIM.*` custom types.
- `suffix.ps1` now loads a single consolidated `Omnicit.PIM.Types.ps1xml` file (1 call to `Update-TypeData`) instead of enumerating and loading 13 individual files (14 calls). `TypesToProcess` remains disabled in the manifest because `Remove-Module` does not clean type data, causing "member already present" errors on `Import-Module -Force`.
- Removed orphaned `RoleAssignmentScheduleRequest.Format.ps1xml` and `RoleAssignmentScheduleRequest.Types.ps1xml` — these targeted the native Az `Microsoft.Azure.PowerShell.Cmdlets.Resources.Authorization.Models.Api20201001Preview.RoleAssignmentScheduleRequest` type, but all Azure output is now wrapped with `Omnicit.PIM.AzureAssignmentScheduleRequest`.

# Authentication architecture

Moved verbatim out of `CLAUDE.md`, which keeps the hard rules and a table of these files.
A section named in bold, such as **Error Handling**, is a `##` section of `CLAUDE.md` or of a
file in `docs/development/`; the table in `CLAUDE.md` says which file holds it. A file:line
reference was measured when the text was written and can drift; re-measure before relying on it.

## Authentication Architecture

**Public:** `Connect-OPIM` (alias `Connect-PIM`), `Disconnect-OPIM` (alias `Disconnect-PIM`).
**Private:** `Initialize-OPIMAuth` (the single entry point, and the only caller of AzAuth's
`Get-AzToken`), `Invoke-OPIMGraphRequest` (the Graph transport), `Invoke-OPIMArmRequest` (the Azure
Resource Manager transport),
`Get-OPIMTokenTenantId` and `Get-OPIMTokenObjectId` (the tenant and account checks),
`Test-OPIMHostNonInteractive` (whether the host was started with `-NonInteractive`),
`Get-OPIMGraphSessionFingerprint` and `Get-OPIMGraphSessionState` (the session gate),
`Lock-OPIMSignIn`, `Unlock-OPIMSignIn` and `Get-OPIMSignInRefusal` (the sign-in latch),
`Get-OPIMArmRefusal` (the ARM gate), `Remove-OPIMErrorRecord` (the bearer scrub),
`Get-OPIMCloudEndpoint` (the cloud table), `Get-OPIMTenantMapEnvironment` (the cloud a tenant
map entry stores), `Get-OPIMTenantMapClientId` (the client id a tenant map entry stores),
`Get-OPIMGraphScopeSet` (the Graph scope lists), `Test-OPIMWriteRequest` (which request is a write,
for the access gate) and `Get-OPIMPageWalkLimit` (the page limit of both transports' `-All` walks).
`New-OPIMTenantMismatchError`, `New-OPIMAccountMismatchError`, `New-OPIMGraphSessionChangedError`,
`New-OPIMSignInRefusedError` and `New-OPIMReadOnlySessionError` are the single owners of the
`TenantMismatch`, `AccountMismatch`, `GraphSessionChanged`, `SignInRefused` and `ReadOnlySession`
ids and messages; build those records nowhere else.

**`Initialize-OPIMAuth` is the single entry point.** The nine pillar cmdlets -- `Get-`, `Enable-`
and `Disable-` for `DirectoryRole`, `AzureRole` and `EntraIDGroup` -- and `Wait-OPIMDirectoryRole`
call it as the first statement of their `process` block (of their `begin` block in
`Enable-OPIMDirectoryRole` and `Wait-OPIMDirectoryRole`), and the three `*-OPIMAzureRole` cmdlets
pass `-IncludeARM`. `Connect-OPIM` resolves `-TenantAlias` from `TenantMap.psd1` and passes its
`-TenantId`, `-IncludeARM`, `-DeviceCode`, the cloud (`-Environment`, or the cloud the alias
stores; see **Clouds** below), the access mode (always: `-Access Read` with `-ReadOnly`, else
`-Access ReadWrite`) and the client id (`-ClientId`, else the one the alias stores, else none; see
**Access mode and client id** below) on; it is an optional pre-authentication shortcut, since
every pillar cmdlet authenticates on first use. The pillar cmdlets take no `-Environment`,
`-Access` or `-ClientId` and pass none, so they keep the session's cloud, mode and client. The
`*-OPIMConfiguration` cmdlets do not authenticate.

**`Enable-OPIMMyRole` and `Disable-OPIMMyRole` sign in twice**, handing on their own `-DeviceCode`,
cloud (the `-Environment` they were given, else the one their `-TenantAlias` stores, else none) and
client id (the one their `-TenantAlias` stores, else none). A real run never passes `-ReadOnly`, so
both sign-ins are read-write and a read-only session signs in again (ruling: running them asks to
activate or deactivate). A `-WhatIf` run (`$WhatIfPreference`, so the parameter or an inherited
preference) on a session whose `Access` is exactly `Read` passes `-ReadOnly`, so a preview, which
changes nothing, keeps the session read-only:
first `Connect-OPIM` for Microsoft Graph, then -- only when an Azure pillar runs (an `-All*` Azure
switch, a hashtable alias that lists `AzureRoles`, or the plain string form of an alias) --
`Connect-OPIM -IncludeARM` for the same tenant and cloud, and only then the pillar cmdlets
(`Enable-OPIMMyRole.ps1:209-260`, `Disable-OPIMMyRole.ps1:193-244`). Each sign-in runs with
`-ErrorAction Stop` in a `try` whose catch scrubs first and writes the record. A failed Graph
sign-in stops the command before anything is listed or changed. A failed Azure sign-in is written
as a non-terminating error and skips the Azure pillar only -- except under the `Stop` error
preference (a global `$ErrorActionPreference = 'Stop'`, or `-ErrorAction Stop`), where that write
ends the command; Azure signs in before the first pillar runs, so nothing is then activated or
deactivated.

**It is idempotent, and the session is pinned to one tenant.** It returns without a network call
or a prompt when the request matches the module's own session, the Graph SDK session in the process
is still the one the module connected (or the state records no fingerprint), the cached Graph token
has more than 5 minutes left, and neither `-ClaimsChallenge` nor `-ForceRefresh` was passed
(`Initialize-OPIMAuth.ps1:543-550`), and, with `-IncludeARM`, the cached ARM token passes the reuse
check as well (`:586`; see **Azure is signed in separately** below). That return comes before the
`AZURE_AUTHORITY_HOST` block, so a cached session writes and warns about nothing (`:588-595`); with
the Graph token cached and the ARM token not, only Azure signs in. A call that names no tenant keeps
the session's tenant (`:426-434`): `organizations` is the authority only for a first sign-in that
names none -- AzAuth is then asked for no tenant (`:700`) -- and the session is then pinned to the
`tid` of that sign-in's token (`:931`). A request matches the session when it names the session's
tenant label, or a GUID equal to the `tid` of the session's Graph token, so a GUID for a session
signed in by domain needs no new sign-in, AND it is for the session's cloud (see **Clouds** below).
A tenant named by domain is not resolved: the first token's `tid` is recorded, and every later token
of the session is compared with it. A renewal is a new sign-in for the tenant the session is pinned
to, so a session first signed in under `organizations` renews for the GUID it was pinned to. Only
the module's own session counts: a Graph context made outside the module is never adopted.

**A renewal is a new sign-in, unless AzAuth can answer it silently.** AzAuth, called as the module
calls it, has no refresh-token path of its own, so every Graph token after the first comes from a
new sign-in -- a browser window, or a new device code -- with the same tenant, cloud and mode: a
renewal at a command's start (5 minutes or less left), the token-rejected retry and the ACRS step-up
in `Invoke-OPIMGraphRequest`, and the ARM transport's refresh after a 401. That refresh calls
`Initialize-OPIMAuth -IncludeARM -ForceRefresh`, and `-ForceRefresh` bypasses the cached Graph token
too, so it signs in to Microsoft Graph AND to Azure again: two windows or two codes. A persistent
token cache is never asked for: it would put tokens on disk (SECURITY 5).

**The silent renewal (EntraRBAC A22, BL-115).** In the system browser, before the interactive
request for either token, `Initialize-OPIMAuth` tries ONE non-interactive `Get-AzToken` (its nested
`Invoke-OPIMSilentRenewal`) that AzAuth 2.11.0 and later answer from the interactive credential it
already holds -- read in EntraRBAC from the AzAuth 2.11.0 and Azure.Identity 1.21.0 sources, and
MEASURED LIVE for Microsoft Graph on 2026-11-04 (0.7.2-preview0002, the global cloud, a
system-browser session, AzAuth 2.11.0, run by the operator): with `GraphTokenExpiry` moved to two
minutes ahead in the module scope, `Get-OPIMDirectoryRole -Verbose` wrote `Renewed the session
silently.`, opened no browser and returned a new token with about 77 minutes left, AzAuth's verbose
stream naming only the `Environment` source. The silent ARM renewal, a stored credential whose
refresh token no longer works and the sovereign clouds are not measured. The request is the
interactive one without `-Interactive`
and `-ClientId` and with `-CredentialPrecedence Environment`, so AzAuth's chain holds the stored
credential and the one source that sends nothing unless `AZURE_*` variables are set -- never the
default chain, which could answer as another identity (Azure CLI, Azure PowerShell, a managed
identity). It is tried only when every term holds, each on its own line: the system browser; a
state that is a dictionary and a request that matches the session (`$SessionMatches`: tenant and
cloud); no `-ClaimsChallenge`; no `-Force` (so no `-ForceRefresh`, device code, moved authority or
changed client, each of which clears AzAuth's stored credential); the tracker
`$script:_OPIMInteractiveCredential` names the client id and tenant the interactive request would
pass (`-ceq`); and the state's
`ObjectId` and `TokenTenantId` are GUIDs. Its token is accepted only when its own `oid` and `tid`
claims are those two (R10: never the `TenantId` AzAuth reports); otherwise, or on a throw (scrubbed
first, a verbose line naming only the exception type) or no token, it is discarded and the
interactive request runs exactly once. An accepted token takes every check an interactive one takes.
The tracker (a client id and a tenant, never a token) is cleared before every non-silent request,
set after a system-browser request returns (Graph: the request's client id -- the Microsoft Graph
Command Line Tools client id or an own client id -- and the request's tenant; Azure: no client id
and the session tenant), never set in device code mode, and cleared again when a returned token is
refused (`TenantMismatch`, `AccountMismatch`).
AzAuth holds ONE interactive credential, the one the last interactive request built, so a session
that signs in to both Microsoft Graph and Azure alternates it and still prompts for each renewal;
a Graph-only session renews silently from its second renewal on. A stored credential whose refresh
token no longer works can still open the browser from the silent request itself, with no timeout
the module can bound: fewer prompts, never none. `Connect-OPIM` takes the silent renewal like every
other caller (ruling: unlike EntraRBAC's `Connect-OER`, it is an idempotent shortcut here, not an
instruction to sign in). `Disconnect-OPIM` leaves the tracker alone, as AzAuth's credential outlives
the command, and a session with no state is never renewed silently.

**A browser sign-in is refused in a `-NonInteractive` host (EntraRBAC BL-100).** When the session
is not in device code mode and `Test-OPIMHostNonInteractive` (the console host's
`_throwOnReadAndPrompt`, read by reflection; `$false` for any other host or a failed read) answers
`$true`, `Initialize-OPIMAuth` ends with the terminating `InteractiveSignInUnavailable` (category
`AuthenticationError`, the effective tenant as target, a message that points to `-DeviceCode`):
after the both-cached return, before the `AZURE_AUTHORITY_HOST` block, the authority tracker and
every token request, the silent one included. The caller stays latched. KNOWN LIMIT: a service or
scheduled task that runs `pwsh` without `-NonInteractive`, or a host that is not the console host,
is not detected. The clean-process sign-in test of `tests/QA/module.tests.ps1` runs its child with
`-NonInteractive`, asserts that the built module's check sees it, and then answers the check
`$false` in the module scope, so its system-browser mode still reaches the stand-in.

**A sign-in that continues the session keeps its account (EntraRBAC BL-119).** After the Graph
tenant check and before `Connect-MgGraph`, `$ContinuesSession` holds when the previous state is a
dictionary whose `TokenTenantId` is a GUID equal to the new token's `tid`, in the same cloud --
however the tenant was named, a domain against its GUID or any label after `organizations`
included. When it holds and the new token's `oid` and the state's `ObjectId` are both GUIDs and
differ, the sign-in ends with the terminating `AccountMismatch`, built by
`New-OPIMAccountMismatchError -Source Graph`: the token is not used, `Connect-MgGraph` does not run,
and the state (account, ARM token, fingerprint) stays as it was; the tracker is cleared and the
caller stays latched. A token without an `oid`, on either side, never refuses, and a continuation
whose new token carries none keeps the state's `ObjectId` (D2). Signing in as another account
takes `Disconnect-OPIM` first. EntraRBAC raises this as `SignInSuperseded -AccountChanged`; PIM has
no sign-in identity memory, so its own account owner, `AccountMismatch`, carries it (ruling), and
EntraRBAC's supersession of an outer command (BL-91) has no counterpart here.

**Clouds (OPIM-29, A11, A12).** `Get-OPIMCloudEndpoint` is the single owner of every cloud host: a
pure table, ported from Omnicit.EntraRBAC, for `Global`, `USGov`, `USGovDoD` and `China` (Microsoft
365 GCC is a commercial-cloud tenant and is `Global`). For a cloud it returns the canonical
`Environment` name and `GraphResource`, `GraphEnvironment`, `GraphServiceRoot`, `ArmResource`,
`ArmHost` and `AuthorityHost`. It matches the name without regard to letter case and throws for any
other value, an empty string included -- never a fallback to `Global`, since that would send the
credential and the request of a sovereign tenant across the wrong cloud boundary (A11). It carries no
`ValidateSet` on purpose, so that throw is reachable and provable; the closed set is enforced at the
public boundary, where `Connect-OPIM`, `Enable-OPIMMyRole`, `Disable-OPIMMyRole`,
`Install-OPIMConfiguration`, `Set-OPIMConfiguration` and `Initialize-OPIMAuth` each carry
`[ValidateSet('Global', 'USGov', 'USGovDoD', 'China')]` on `-Environment`, and its unit test holds
every one of them to the table. Write a cloud host nowhere else (see the cloud-host pass of
`sourcehygiene.tests.ps1` under **Module Layout** and **Common Pitfalls**). Only `Global` is verified
live; the three sovereign clouds are covered by unit tests only (P-12), apart from one live
measurement of the US Government authority refusing a global tenant (below), so do not describe one
as verified until a live run has covered it.

`Initialize-OPIMAuth` resolves ONE effective cloud per call (`:438-461`): the explicit
`-Environment`; else the session's cloud when the request names the session's tenant
(`$SessionTenantMatches`, by label or by the `tid` GUID, so a call that names no tenant counts);
else `Global`. The cloud follows the tenant. A state written before the cloud was recorded is
`Global`. `$SessionMatches` is the same tenant AND the same cloud (`:468`), so naming another cloud
is a new Graph sign-in, also for the same tenant, and `-Environment Global` against a session signed
in without `-Environment` is the same session: no new sign-in, no `Get-AzToken`, no
`Connect-MgGraph`. The cloud is recorded as `Environment` in the auth state and joins the session
match, the ARM reuse check and the decision to pass `-Force` (below), so a switch of cloud never
reuses a token of the old cloud, nor an AzAuth credential built at another authority. A session
pinned by a tenant GUID (which a
first sign-in under `organizations` also ends up as) that switches cloud without `-TenantId` is
held to that GUID, and an organisation has a separate tenant, with its own GUID, in each cloud, so
the switch fails at the other cloud's authority, which refuses a tenant of another cloud
(AADSTS90038, measured on 2026-10-10 for `USGov` in device code mode through 0.7.0's own MSAL
client, where the module raised `DeviceCodeAuthFailed`; through AzAuth the failure is
`DeviceCodeAuthFailed`, or `InteractiveAuthFailed` in the browser, carrying AzAuth's message, not
yet measured live), and a token it did issue for another tenant would be refused with
`TenantMismatch`. A switch of cloud names the tenant (or an alias) of the target cloud.

What the cloud selects, all from the table, after `Get-OPIMCloudEndpoint` has validated the cloud
(`:460`) and before any token is asked for: the Graph sign-in asks AzAuth for the table's
`GraphResource` (`https://graph.microsoft.com/` for `Global`, with its trailing slash; `:567`,
`:694`), at the cloud's sign-in authority, which reaches AzAuth through `AZURE_AUTHORITY_HOST`
(below). `Connect-MgGraph -AccessToken` gets `-Environment` (the table's `GraphEnvironment`) only
off `Global`, so the `Global` call keeps no `-Environment` key at all
(`Initialize-OPIMAuth.ps1:886-887`). The resource the ARM sign-in passes to AzAuth,
`Get-AzToken -Resource`, is the table's `ArmHost` (`https://management.azure.com` for `Global`,
unchanged; `:465`, `:982`), and the state's `ArmResourceUrl` is that same host (`:1098`). The ARM
token of one cloud is never reused or carried into another, even for the same tenant and account: a
new Graph token keeps the ARM token only for the same cloud (`:924-929`), and a cached ARM token is
reused only when its `ArmResourceUrl` is the cloud's `ArmHost` (`:584`). AzAuth's one process-wide
credential bakes the authority in when it is built, so a token request whose cloud's
`AuthorityHost` differs from the authority the module last asked AzAuth for passes `-Force` (the
tracker `$script:_OPIMLastAuthorityHost`; see **The AzAuth credential and `-Force`** below).

AzAuth's `Get-AzToken` has no authority parameter: Azure.Identity reads the environment variable
`AZURE_AUTHORITY_HOST` when the credential is built. Off `Global`, `Initialize-OPIMAuth` sets it to
the table's `AuthorityHost` ONCE, around both token calls -- the Microsoft Graph and the ARM one --
and restores it in a `finally` on every path, every terminating error included (`:653-660`,
`:1110-1121`). The both-cached return comes before that block (`:588-595`), so a cached session
writes and warns about nothing. The previous value is read with `GetEnvironmentVariable` into
an UNTYPED variable (`:653`; an absent variable is `$null`, and `[string]` would turn it into `''`),
the override flag is set BEFORE the write so a pipeline stop between the two statements never
leaves the variable set, and the `finally` writes the previous value back exactly, or deletes the
variable with `[NullString]::Value` when it was absent (`''` would leave it in existence, measured on
Windows with PowerShell 7.6). `Global` never writes the variable; when the operator's own value
names another authority than the global one, a WARNING says that the Microsoft Entra ID sign-in,
for Microsoft Graph and for Azure, follows it (`:661-668`) -- once per sign-in, before the first
token call, so a Graph-only sign-in warns too. KNOWN LIMIT: the variable is process-wide, so a
sign-in through AzAuth that another runspace of the same process makes during a sovereign sign-in
would read it too. The transports read the cloud from the state: `Invoke-OPIMGraphRequest` takes
the host a next link must stay on from `-Uri` when that is an absolute https URI, else from the
table's `GraphServiceRoot` for the state's `Environment` (`Global` for a state that records none;
`Invoke-OPIMGraphRequest.ps1:705-723`), and `Invoke-OPIMArmRequest` takes `$ArmBaseUrl` from the
state's `ArmResourceUrl`, else the table's `ArmHost` for the state's cloud, else -- with no state at
all -- the literal `https://management.azure.com` (`Invoke-OPIMArmRequest.ps1:142-149`), the one
literal the cloud-host pass exempts.

**The cloud of a tenant alias (A12).** A `TenantMap.psd1` entry may carry `Environment`.
`Get-OPIMTenantMapEnvironment` is the single interpreter of the stored cloud for a sign-in (the
`*-OPIMConfiguration` cmdlets read the raw key by design; see below): `Global` for the old string
form, `$null`, a table without the key or a blank value; otherwise the cloud under its canonical
name, matched without regard to letter case through `Get-OPIMCloudEndpoint`; any other value is a
terminating record (`ThrowTerminatingError`) in the category `InvalidArgument`, the alias as its
target and NO error id (the shape of the module's other validation errors that name none), whose
message names the alias, the file, the value and the four clouds, suggests a `Set-OPIMConfiguration`
command with the alias as a single-quoted string (quotes doubled through
`CodeGeneration.EscapeSingleQuotedStringContent`) and says that nothing was signed in.
`Connect-OPIM`,
`Enable-OPIMMyRole` and `Disable-OPIMMyRole` call it for a `-TenantAlias` only when `-Environment`
was not given (so an explicit `-Environment` also gets past a bad stored value), in a `try` whose
catch scrubs first and writes the record non-terminating, before anything is signed in or listed.
An alias ALWAYS passes a cloud down (`Global` when it stores none), so it never inherits the cloud of
a session in another tenant; without an alias and without `-Environment` nothing is passed, and
`Initialize-OPIMAuth` keeps the session's cloud for the session's tenant.

**A Graph SDK session the module did not connect is refused, never taken back (OPIM-09).** The Graph
SDK keeps one session per process, and every Graph call goes out under it. Straight after its own
`Connect-MgGraph`, `Initialize-OPIMAuth` records `Get-OPIMGraphSessionFingerprint` in the auth state
(`:897`, `:941`). The fingerprint is the module's only read of the session's values.
`Get-OPIMGraphSessionState` compares the process's session with the
fingerprint -- `Untracked` (no fingerprint recorded), `Own`, `Absent` or `Changed` -- at every entry
of `Initialize-OPIMAuth` (`:533`) and, in `Invoke-OPIMGraphRequest`, before every request and
retry. `Changed` is the terminating `GraphSessionChanged`, raised before any cached return, token or
`Connect-MgGraph` (`:557-560`). Nothing takes the session back -- connecting again would move the
other session's calls to this module's tenant -- so the user runs `Disconnect-OPIM`, which
disconnects that session too, and signs in again. `Absent` (no session at all, for example after
`Disconnect-MgGraph`) means the cached token does not count: the function signs in and connects
again. The configuration cmdlets do not authenticate and stand outside the gate, but they take a
tenant only from the module's own sign-in, never from a Graph context another `Connect-MgGraph`
started (OPIM-45). `Get-OPIMCurrentTenantInfo` returns the auth state's `TokenTenantId` whatever
`Get-OPIMGraphSessionState` says -- `$null` while the module holds no sign-in: no state, a state
that is not a dictionary, or the device-code-only state -- and calls no `Get-MgContext` itself. It
also returns the state's `Environment`, the cloud of that sign-in (`Global` for a state that records
none, `$null` without a sign-in), again whatever the session state says. It
reads the tenant's display name (a raw `Invoke-MgGraphRequest` for `v1.0/organization`) only when
the session state is `Own` and the organization's `id` is that tenant, else returns `''`.
`Install-OPIMConfiguration` without `-TenantId` takes that tenant, and without one writes
`TenantIdNotResolvable` and stores nothing; `Set-OPIMConfiguration` keeps the stored tenant and
needs no sign-in. Both show the display name in the confirmation prompt only for the tenant they
write, and `N/A` for any other.

**A refused sign-in closes the transport for its command (EntraRBAC A19).** Outside any `try` a
cmdlet carries on past a terminating error `Initialize-OPIMAuth` raises, and would then send under
the session or the ARM token an earlier sign-in left. So `Initialize-OPIMAuth` first refuses a
sign-in when a latched command stands on the call stack OUTSIDE the one that called it
(`Get-OPIMSignInRefusal -OutsideCaller`, BL-74, `:379-383`): the terminating `SignInRefused`,
before any prompt, latching nothing. Otherwise it latches the calling command (`Lock-OPIMSignIn`,
`:394`) and releases it only on a success (`Unlock-OPIMSignIn`): at the cached return (`:593`) and
as the last statement of the `try` around both sign-ins (`:1109`), never in its `finally`. Every
refusal and terminating error, and a failed Azure sign-in,
leave it latched, and both transports then refuse that command's requests with `SignInRefused`:
`Invoke-OPIMGraphRequest` reads the latch before each request, straight after the session gate (a
changed session is still `GraphSessionChanged`) and outside the `try` that sends, and
`Invoke-OPIMArmRequest` reads it through the ARM gate before every request it sends. The latch,
`$script:_OPIMSignInLatch`, is a `ConditionalWeakTable` keyed on the calling command's invocation
and holding only `$true`, so a nested command's or a pipeline neighbour's success releases only its
own entry, and a finished command is on no call stack. **The rule:** call `Lock-OPIMSignIn` and
`Unlock-OPIMSignIn` only in `Initialize-OPIMAuth`, and call `Initialize-OPIMAuth` directly in the
command's own block -- never from a nested function or a script block, which would latch a frame
that ends at once. The exceptions are the transports' own retries, three sign-ins in all: the
claims step-up and the token-rejected retry latch `Invoke-OPIMGraphSingle`, the function nested in
`Invoke-OPIMGraphRequest` that makes every Graph request, whose retry gates then find it, and the
ARM transport's one refresh after a 401 latches `Invoke-OPIMArmWithRefresh`, the function nested in
`Invoke-OPIMArmRequest` that calls `Initialize-OPIMAuth -IncludeARM -ForceRefresh`
(`Invoke-OPIMArmRequest.ps1:375-387`), whose retry's ARM gate then finds it. Static tests in
`tests/Unit/Private/Lock-OPIMSignIn.Tests.ps1` hold both halves.

**The ARM gate.** `Invoke-OPIMArmRequest` calls `Get-OPIMArmRefusal` before every request it sends
-- the first attempt, each throttled retry, the retry after a 401 refresh and every page
(`Invoke-OPIMArmRequest.ps1:160-168`) -- and throws what it returns instead of sending. It returns
`SignInRefused` for a latched command -- reading the latch only once the latch table exists -- and
then reads the claims of the ARM token itself, not a record of them (OPIM-08, A3): `TenantMismatch`
(`New-OPIMTenantMismatchError -Source Azure`) when its `tid` is not the tenant of the session's
Graph token (`TokenTenantId`), or cannot be read, and then `AccountMismatch`
(`New-OPIMAccountMismatchError`) when its `oid` is not the account of the Graph token (`ObjectId`),
or either cannot be read (`Get-OPIMArmRefusal.ps1:49-86`). No Az context is read. While the module
holds no sign-in (no state, a state that is not a dictionary, or a state with only `DeviceCode`, as
in unit tests that mock `Initialize-OPIMAuth`), or the state holds no ARM token, it reads nothing
and returns nothing; the transport then refuses the request itself, for its missing token, with
`ArmTokenAcquisitionFailed` (`Invoke-OPIMArmRequest.ps1:170-186`). The three `*-OPIMAzureRole`
cmdlets call no gate of their own: the refusal reaches them as a record thrown by the transport,
which the catch around the request scrubs and writes as itself. In the `Enable-OPIMAzureRole -Wait`
poll that catch ends the wait for that role only: nothing is returned for it -- the activation
request was already sent and stays submitted -- and the next role still runs.

**Graph tokens come from AzAuth (A16), as in Omnicit.EntraRBAC.** The module builds no MSAL client
and reflects into no `Microsoft.Identity.Client` assembly of its own, and the MSAL reflection pass
of `sourcehygiene.tests.ps1` holds that (see **Module Layout**). 0.7.0 did: it took the first MSAL
assembly any load context held -- the copy Microsoft.Graph.Authentication ships, or the one AzAuth
ships -- and built a public client from it by reflection, which failed beside a
Microsoft.Graph.Authentication newer than 2.36.0 ("Could not load file or assembly
'Microsoft.IdentityModel.Abstractions, Version=8.14.0.0, ...'"). A Graph sign-in is now ONE
`Get-AzToken` call through the nested `Invoke-OPIMAzTokenCall` (`Initialize-OPIMAuth.ps1:291-304`,
called at `:767`), with these parameters (`:693-706`):

- `-Resource`: the table's `GraphResource` for the session's cloud.
- `-Scope`: the scope list of the session's mode and client, from `Get-OPIMGraphScopeSet` (below).
- `-ClientId`: the effective client -- the Microsoft Graph Command Line Tools public client id (no
  app registration, `$DefaultGraphClientId`, the one place it is named), or an own client id (see
  **Access mode and client id** below).
- `-TimeoutSeconds 900`: AzAuth's own default, 120 seconds, is less than a device code lives.
- `-Tenant`: the effective tenant, left out for `organizations`, so that AzAuth signs in the
  account's home tenant.
- `-Claim`: the decoded claims challenge of an ACRS step-up, which is then that one sign-in.
- `-DeviceCode` in device code mode, else `-Interactive`, the system browser -- never both, and
  AzAuth's WAM broker (`-Broker`) is never asked for.
- `-Force` under the rules of **The AzAuth credential and `-Force`** below, and
  `-ErrorAction Stop`.

A failed Graph `Get-AzToken` is caught, scrubbed first, and ends the function with the terminating
`InteractiveAuthFailed` in the system browser (its message adds that a headless system cannot
launch the browser) or `DeviceCodeAuthFailed` in device code mode (its message adds that a code
expires after about 15 minutes) (`:768-792`): each keeps AzAuth's message but neither its
exception nor its record, and its target object is the tenant asked for. When `Get-AzToken` cannot
be found at all (a `CommandNotFoundException`, read by the nested `Test-OPIMAzAuthMissing`,
`:308-311`, for both sign-ins), the message says instead that AzAuth is not installed or could not
be loaded and that it needs PowerShell 7.4 or later. A result without a token is the terminating
`NoAccessToken` (`:802-810`). The state's `Account` is the `Identity` AzAuth reports (`:820`).
0.7.0's four MSAL ids -- `MsalAssemblyNotFound`, `MsalBuilderTypeNotFound`, `MsalBuildFailed` and
`MsalWithClaimsNotFound` -- can no longer occur; every other id kept its meaning.

**The AzAuth credential and `-Force` (EntraRBAC A17).** AzAuth keeps one credential per
process, in a static field keyed on neither the tenant nor the authority, shared by both sign-ins
and by any `Get-AzToken` a user runs, and `-Force` is the only way to make it build a new one. A
token request, Graph or ARM, passes `-Force` for any of three reasons, each its own term (`:706`,
`:986`), and the Graph request for a fourth, a changed client (`$ClientChanged`, `:620-622`; see
**Access mode and client id** below):

1. `-ForceRefresh`: the token-rejected retry of the Graph transport and the ARM transport's
   refresh after a 401.
2. Device code mode, on EVERY request (`$DeviceCodeForced`, `:603`): AzAuth reuses the device code
   credential it built, and a reused device code credential never returns (decompiled in
   EntraRBAC, measured live there), while a new one prints a new code. A device code session whose
   tokens are still valid answers from the cached return, with no request at all.
3. A moved authority (`$AuthorityMoved`, `:608-611`): the cloud's `AuthorityHost` differs from
   `$script:_OPIMLastAuthorityHost`, the authority the module last asked AzAuth for. The tracker is
   seeded with the global authority, so a session that only ever uses `Global` gains no `-Force`;
   it is recorded inside the `try`, BEFORE either token call (`:673`), since `Get-AzToken` builds
   the credential and THEN asks for the token, so a sovereign attempt that fails still leaves
   AzAuth's credential at the new authority; and `Disconnect-OPIM` never clears it, since the
   credential outlives the command. After a Graph sign-in in the same call the move is done
   (`$AuthorityMoved = $false`, `:953`, inside the Graph branch and nowhere else), so the ARM
   request after it keeps `-Force` only for the first two reasons, while an ARM-only request after
   a failed sovereign attempt still has it.

Nothing else passes `-Force`: a system-browser sign-in at an authority that has not moved -- the
first ARM sign-in after `Disconnect-OPIM` included, which 0.7.0 forced -- gets none, since AzAuth
builds a new interactive credential on every call (decompiled in EntraRBAC, not executed), and A3
refuses an ARM token for another tenant or account whatever AzAuth reuses.

**Every token's tenant is checked, in either mode.** `Get-OPIMTokenTenantId` reads the `tid` claim
from the token's payload segment only -- it never validates, logs or writes the token. It takes the
token as a SecureString and handles the plaintext and the payload through .NET calls alone
(`System.Text.Json`, never `ConvertFrom-Json`), since PowerShell module logging records every value
bound to a command parameter. `Get-OPIMTokenObjectId` reads the `oid` claim the same way. In
`Initialize-OPIMAuth` the plaintext Graph token, `$GraphResult.Token`, is read only by the
`NoAccessToken` check (`:802`) and by the `NetworkCredential` constructor that turns it into the
SecureString (`:817`), and the plaintext ARM token, `$ArmResult.Token`, only by its own empty check
(`:1048`) and constructor (`:1059`); neither is bound to a command parameter, and every command
receives the SecureString. Static tests hold both rules: 'binds no plaintext token to a command' in
`Get-OPIMTokenTenantId.Tests.ps1` and `Get-OPIMTokenObjectId.Tests.ps1`, and 'binds the plaintext
token to no command' in `Initialize-OPIMAuth.Tests.ps1`, which first requires its walk to reach the
one `Connect-MgGraph` and both `Get-AzToken` calls, then restricts EVERY read of `.Token` in the
function -- in a splatted hashtable, behind a variable or in a method call as much as in a
command's own arguments, and quoted (`$Result.'AccessToken'`) as much as bare, since it reads the
member's string value and not its source text, though not a member named by an expression -- to
the `NetworkCredential` constructor (once for each token) and a truthiness test in an `if` (once
for each), refuses any read of `.AccessToken` (the member of the MSAL result 0.7.0 read), and holds
the constructor's result to `.SecurePassword`, never `.Password`.
`Initialize-OPIMAuth` compares the Graph token's `tid` -- the token's own claim, never the
`TenantId` AzAuth reports beside it, which AzAuth can echo from the request -- with the tenant
asked for: the GUID requested, else the session's recorded `TokenTenantId` (`:679-685`,
`:828-842`). A token for another tenant, or one whose `tid` cannot be read, ends the function with
the terminating `TenantMismatch`, whose message names only the requested tenant, before the token
reaches `Connect-MgGraph` or the auth state. A first sign-in under `organizations` or a new domain
has nothing to compare with yet; its token's `tid` is recorded instead. The same SecureString is
then handed to `Connect-MgGraph -AccessToken` inside a `try` whose `catch` scrubs the record first
and rethrows it as terminating (`:888-893`), so a failed hand-off still writes no auth state. The
Graph token's `oid` is recorded as `ObjectId` (`:860`, `:935`), the account every ARM token is then
held to.

**Device code (`-DeviceCode`).** A machine without a browser signs in with a device code instead of
the system browser. `Connect-OPIM`, `Enable-OPIMMyRole` and `Disable-OPIMMyRole` take the switch
(the one parameter after it is `-Environment`, which is last) and hand it down to
`Initialize-OPIMAuth`; without it nothing changes.

- **The mode is remembered.** `Initialize-OPIMAuth` stores it as `DeviceCode` in
  `$script:_OPIMAuthState` (`Initialize-OPIMAuth.ps1:519-526`, and in a new state at `:938`), and
  every later sign-in reads it from there: the renewal at a command's start, the token-rejected
  retry and the ACRS step-up in `Invoke-OPIMGraphRequest`, and the ARM transport's refresh after a
  401, pass no `-DeviceCode` and still sign in with a code. `-DeviceCode` on a session whose token is
  still valid starts no Graph sign-in; it only sets the mode for the next one (`:519-525`), while
  with `-IncludeARM` Azure can still sign in, and then with a device code. `Disconnect-OPIM` clears
  the state, and the mode with it.
- **Before the first sign-in the state holds only `DeviceCode`** (`:523`). The session match
  (`:441-443`) and the cache check (`:543-550`) need `TenantId` and `GraphTokenExpiry`, so such a
  state never counts as a cached token, and a failed first sign-in -- a declined or expired code --
  keeps the mode: the next call asks for a code again instead of opening the system browser, until
  `Disconnect-OPIM`. The token-rejected retry and the claims step-up in `Invoke-OPIMGraphRequest`
  sign in again only for a state that records a `TenantId` (`Invoke-OPIMGraphRequest.ps1:632`), so
  such a state is never signed in by the transport; a pillar cmdlet does not reach the transport on
  it anyway, since the failed sign-in left the cmdlet latched and the wrapper refuses its requests
  with `SignInRefused` before sending.
- **The mode lives in the module instance of the runspace that signed in.** A
  `Connect-OPIM -DeviceCode` inside a job does not carry over to the window's runspace, where the
  next cmdlet would sign in with the system browser.
- **Both sign-ins.** In device code mode the Graph and the ARM token request each pass
  `-DeviceCode` in place of `-Interactive` (`:704`, `:983`), the ARM one with `-Tenant` set to the
  tenant of the session's Graph token, and each passes `-Force` (A17; see **The AzAuth credential
  and `-Force`** above), so every sign-in shows a new code. A session in device code mode NEVER
  falls back to the system browser, which a machine without one could not open. A failed or expired
  code is the terminating `DeviceCodeAuthFailed` for Microsoft Graph and `AzureConnectFailed` for
  Azure, each with AzAuth's message and no inner exception (`:768-792`, `:1017-1038`); a result
  without a token is `NoAccessToken` or `AzureConnectFailed`. An ACRS step-up in device code mode is
  one Graph `Get-AzToken -DeviceCode -Claim <json> -Force`, never a browser and never an ARM
  request.
- **The instruction goes to the Information stream.** AzAuth writes its sign-in instruction, with
  the code and the address, as a WARNING. `Invoke-OPIMAzTokenCall`, the function nested in
  `Initialize-OPIMAuth` (`:291-304`), calls `Get-AzToken` in device code mode with
  `-WarningAction Continue 3>&1` and writes each warning's message with
  `Write-Information -Tags 'OPIMDeviceCode' -InformationAction Continue` while `Get-AzToken` still
  waits, so the Graph code and then the Azure code reach the Information stream with the same tag
  and show under a silenced warning or information preference too; `-WarningAction Continue` is
  what keeps a silenced warning from being dropped before it can be redirected. A caller reads them
  with `6>&1`. Outside device code mode an AzAuth warning stays on the warning stream, and no
  `-WarningAction` is passed. The pipeline ends in a script block, not `ForEach-Object`, so the
  token object AzAuth returns is bound to no command parameter. Unit tests in
  `Initialize-OPIMAuth.Tests.ps1` pin the re-emission for both sign-ins, the renewal, the
  token-rejected retry and the step-up included; it has not been measured live in this module yet.

**The Graph scope lists live only in `Get-OPIMGraphScopeSet`; a new or wider scope is the
maintainer's decision.** `Initialize-OPIMAuth` reads the list for the session's mode and client
(`Get-OPIMGraphScopeSet -Access <mode> -OwnClient:<own client>`) and passes it to AzAuth as
`-Scope`; spell a scope list nowhere else. One prompt covers every PIM surface, in every cloud
(Microsoft Learn lists the short names such as `User.Read` as valid in a national cloud). As the
function returns them:

```text
-Access ReadWrite (the built-in client)               -Access ReadWrite -OwnClient
RoleEligibilitySchedule.ReadWrite.Directory           RoleEligibilitySchedule.Read.Directory
RoleAssignmentSchedule.ReadWrite.Directory            RoleAssignmentSchedule.ReadWrite.Directory
PrivilegedEligibilitySchedule.ReadWrite.AzureADGroup  PrivilegedEligibilitySchedule.Read.AzureADGroup
PrivilegedAssignmentSchedule.ReadWrite.AzureADGroup   PrivilegedAssignmentSchedule.ReadWrite.AzureADGroup
AdministrativeUnit.Read.All                           AdministrativeUnit.Read.All
User.Read                                             User.Read

-Access Read (with or without -OwnClient)
RoleEligibilitySchedule.Read.Directory
RoleAssignmentSchedule.Read.Directory
PrivilegedEligibilitySchedule.Read.AzureADGroup
PrivilegedAssignmentSchedule.Read.AzureADGroup
AdministrativeUnit.Read.All
User.Read
```

- **The built-in client's read and write list is the one the module has always asked for**, the
  eligibility scopes at `ReadWrite` included, so a tenant whose administrator consented exactly
  that list to Microsoft Graph Command Line Tools sees no new prompt after an upgrade. Whether a
  consent to the `ReadWrite` eligibility scopes also covers a request for the `.Read` names is not
  measured, so the narrower list applies only to an own client id, which an administrator consents
  fresh.
- **The own client's read and write list is the narrower one.** The module never writes an
  eligibility, so the eligibility schedules are `.Read`; the activation and deactivation requests
  are written to the assignment schedules, so those are `ReadWrite`.
  `PrivilegedAssignmentSchedule.ReadWrite.AzureADGroup` also covers the one group read that needs
  it, the GET of `assignmentScheduleRequests` that `Enable-OPIMEntraIDGroup` makes after its own
  POST, which sits in a write flow only.
- **The read list narrows what is asked for at the first consent, never the token.** Microsoft Entra
  ID can return scopes consented earlier, so a read-only token can carry write scopes; the access
  gate in the transports is the guarantee (see **Access mode and client id**).
- **Every PIM scope needs admin consent, the read ones included** (Microsoft Learn), so
  `Connect-OPIM -ReadOnly` with the built-in client can still meet "Approval required"; an own app
  registration that an administrator consents once removes it. Measured live 2026-12-29 (finding F2
  of `docs/live-verification/feat-client-id-read-only-checklist.md`): with a tenant-wide grant of the
  six read-write scopes only, the read set ended on "Approval required"; with `opim-s4-client`
  consented for its own sets, the read-only and the read-write sign-in raised no prompt (2026-12-30).
- `tests/QA/module.tests.ps1` reads the built-in read and write list from the function in the build
  under test, and `Get-OPIMGraphScopeSet.Tests.ps1` pins the three lists.

**Access mode and client id.** `Initialize-OPIMAuth` takes `-Access Read|ReadWrite` and
`-ClientId`; only `Connect-OPIM` passes `-Access`, and `Connect-OPIM`, `Enable-OPIMMyRole` and
`Disable-OPIMMyRole` pass `-ClientId`.

- **Both follow the tenant, as the cloud does.** The effective mode is the one asked for; else the
  session's when the request names the session's tenant or none (`$SessionTenantMatches`); else
  `ReadWrite`. The effective client is the one asked for (validated as a GUID and kept in its
  lower-case `D` form, so every comparison is one of equal strings); else the session's on the same
  terms; else the built-in Microsoft Graph Command Line Tools client. So a cmdlet's own first
  sign-in is read-write with the built-in client, and a cmdlet on a session connected with
  `-ReadOnly`, or with an own client id, keeps that mode and that client. An alias without a stored
  `ClientId` passes none, so on the same tenant it reuses the session's client (an own client from
  an earlier `Connect-OPIM -ClientId` included); every NEW session -- a first sign-in, another
  tenant, a sign-in after `Disconnect-OPIM` -- without a stored or given client id uses the
  built-in client.
- **Both join the cache check.** The cached return needs the state's `Access` equal (`-ceq`) to the
  effective mode and its `ClientId` equal to the effective client, so another mode or another
  client than the cached session's signs in again, and a state written without either key (an
  earlier build in the same process) never answers from the cache. The new state records both.
- **A change of client is forced and never silent.** `$ClientChanged` -- the state records a client
  and it is not the effective one -- sets `-Force` on the Graph token request as its own term (R8),
  so no AzAuth credential built for one client answers for another, and since the silent renewal
  needs no `-Force` (and its tracker names the client) a changed client never renews silently. The
  ARM token request names no client id and asks for the same token whatever the mode.
- **An own client id needs a tenant.** A customer's app registration is normally single-tenant and
  Entra refuses it at `organizations` (AADSTS50194) only after the browser or the device code. So an
  effective client other than the built-in one with an effective tenant of `organizations` is
  refused before the cached return and every token request, as a terminating `InvalidArgument` with
  no error id, as is a `-ClientId` that is not a GUID; the caller stays latched like every refusal
  in the function. `Connect-OPIM` checks that its `-ClientId` is a GUID itself, before the tenant
  map is read, and writes that refusal non-terminating. In both, and in the `*-OPIMConfiguration`
  cmdlets, a `-ClientId` that is null, empty or only white space (`[string]::IsNullOrWhiteSpace`)
  names no client id and is not refused.
- **Device code with an own client id.** Measured in the test tenant on 2026-12-29:
  `Get-AzToken -DeviceCode -ClientId <app> -Tenant <tenant>` (AzAuth 2.11.0) never names the tenant
  in the device code request. AzAuth builds `DeviceCodeCredential` with the client id only and
  passes `-Tenant` only as `TokenRequestContext.TenantId`, which Azure.Identity 1.21.0 (the copy
  AzAuth ships) ignores for the device code request, so it goes to `/organizations`. For a
  single-tenant app Entra answers HTTP 400 AADSTS50059, the device code callback never runs, and
  `Get-AzToken` waits in `TryTake(Timeout.Infinite)`; `-TimeoutSeconds` does not end that wait, only
  Ctrl+C does. Tried: a direct POST to the tenant's devicecode endpoint answers 200 and to
  `/organizations` 400 AADSTS50059; a credential with `TenantId` on its options issues a code;
  `AZURE_TENANT_ID` does not help; the multitenant built-in clients (Microsoft Graph Command Line
  Tools, Azure CLI) issue a code. The module cannot name the tenant itself: AzAuth's persistent
  token cache, whose path does, is forbidden by SECURITY 5. So `Initialize-OPIMAuth` writes one
  `Write-Warning` directly before each device code Graph token request whose effective client is
  not the built-in one -- never on the cached return, never on the silent renewal (which a device
  code session never takes) and never for the ARM request, which names no client id -- and the
  README, the about topic and `Connect-OPIM`'s help say a device code needs a multitenant app. The
  interactive (system browser) path with a single-tenant own client id works: measured live
  2026-12-30 (checks 3.1, 2, 4 and 5 of the checklist above), with no sign-in error.
- **The stored client id (A12's model).** `Get-OPIMTenantMapClientId` is the single interpreter of a
  tenant map entry's `ClientId` for a sign-in, modelled on `Get-OPIMTenantMapEnvironment`: `$null`
  for the old string form, `$null`, a table without the key or a blank value; the GUID in its
  lower-case `D` form; any other value a terminating `InvalidArgument` with the alias as its target
  and no error id, whose message names the alias, the file and the value, says nothing was signed
  in and suggests the `Set-OPIMConfiguration -ClientId` command (alias quoted as for the cloud).
  `Connect-OPIM` calls it for a `-TenantAlias` only when `-ClientId` was not given;
  `Enable-OPIMMyRole` and `Disable-OPIMMyRole` always call it for a `-TenantAlias`; each in the
  same `try` as the cloud interpreter, whose catch scrubs first and writes the record
  non-terminating, before anything is signed in or listed.
- **The access gate.** Both transports refuse a write on a session that is not read and write:
  before every send, `Test-OPIMWriteRequest` (the single owner of what a write is: every method but
  `GET`, in any letter case, fails closed -- `POST`, `PUT`, `PATCH`, `DELETE`, an unknown or empty
  method; the module sends no read as a `POST`, so there is no list of read actions, and a read POST
  would join here, never at a call site) is asked, and a write is refused unless
  `$script:_OPIMAuthState.Access -ceq 'ReadWrite'` -- a read-only sign-in, a state without
  `Access` and no state at all are all refused. The refusal is the terminating `ReadOnlySession`
  (`New-OPIMReadOnlySessionError -Method`, category `PermissionDenied`, the method as its target;
  its message names only the method and says to run `Connect-OPIM`), thrown and followed by a
  `return`, so nothing is sent. `Invoke-OPIMGraphRequest` asks straight after the session and latch
  gates, outside the `try` that sends, before the first attempt (each throttled retry included), the
  claims retry and the token-rejected retry -- a sign-in during a retry that leaves the session
  read-only stops the retry of a write. `Invoke-OPIMArmRequest` reads the latch first (so a refused
  sign-in is still `SignInRefused`) and asks before the ARM gate's read of the token claims, the
  token check and the host check, so a refused write reads no token; before every send, the 401
  retry and every page included. No call site is exempted. A pillar cmdlet's existing catch scrubs
  first and writes the record as itself and goes on with the next item. `-WhatIf` sends nothing and
  is not refused, since the gate stands past `ShouldProcess`.

**Azure is signed in separately, through AzAuth too.** The Microsoft Graph Command Line Tools app is
not authorised for Azure Resource Manager, so `-IncludeARM` acquires an ARM token with a second
`Get-AzToken` call, which names no client id or scope:
`Get-AzToken -Resource <ArmHost of the session's cloud> -Tenant <TokenTenantId>` -- the resource is
`https://management.azure.com` for `Global`, the table's host for the other clouds (see **Clouds**):
with `-Interactive` (a browser; AzAuth's WAM broker, `-Broker`, is never asked for), or with
`-DeviceCode` in device code mode (`Initialize-OPIMAuth.ps1:956-1103`). It runs after Graph, cached
or not, since it needs the session's tenant: the `tid` of the Graph token (`TokenTenantId`), always
a GUID, also for a session pinned by domain or first signed in under `organizations`. A state
without one is refused with `TenantMismatch` rather than signed in to Azure without a tenant
(`:961-967`). A state that records no `ObjectId` is refused with `AccountMismatch -Unreadable`
before `Get-AzToken` is called (`:968-975`): no ARM token could be kept for it, so AzAuth shows no
sign-in. The session's ARM token is reused without a call only when the state is a dictionary that
records the Graph token's tenant and account, no `-ForceRefresh` was given, and the ARM token was
issued for that tenant and that account (`ArmTokenTenantId`, `ArmTokenObjectId`), for the resource
of the session's cloud (`ArmResourceUrl`), and has more than 5 minutes left: one predicate, the
nested `Test-OPIMArmReuse` (`:575-585`), read for the cached return (`:586`) and again in the ARM
step on the state a Graph sign-in left (`:979`), so the two cannot drift apart. `Get-AzToken` waits
up to 900 seconds for the sign-in (`TimeoutSeconds`, `:982`), as long as a device code lives, as the
Graph sign-in does; AzAuth's own default is 120. It passes `-Force` under the three reasons of
**The AzAuth credential and `-Force`** above (`:986`). Every new ARM token is checked before it is
kept (A3, OPIM-47; `:1063-1092`): its `tid` must be the session's tenant -- `TenantMismatch`
(`New-OPIMTenantMismatchError -Source Azure`) otherwise, with `-Unreadable` when it cannot be read
-- and its `oid` the Graph token's `ObjectId` -- `AccountMismatch` (`New-OPIMAccountMismatchError`)
otherwise, with `-Unreadable` when it cannot be read. Each refusal is terminating, names only the
session tenant and stores nothing of the token, and it also sets the state's five ARM keys to
`$null`: AzAuth's credential has just answered for another tenant or account, so no earlier ARM
token outlives the refusal and the next `-IncludeARM` asks AzAuth again. Only then is the token
kept, as a SecureString in the auth state and never on disk, with its expiry, tenant, account and
resource (`:1094-1098`). A new Graph token keeps the ARM token only when it is for the same `tid`,
`oid` and cloud; otherwise the ARM token is dropped, never carried, and the next `-IncludeARM` signs
in again (`:920-946`). A failed `Get-AzToken`, or one that returns no token, is the terminating
`AzureConnectFailed` (`:1017-1057`), which keeps AzAuth's message but
neither its exception nor its record (its target object is the session tenant); when `Get-AzToken`
cannot be found at all (a `CommandNotFoundException`), its message says instead that AzAuth is not
installed or could not be loaded and that AzAuth 2.11.0 needs PowerShell 7.4 or later. It ends
`Initialize-OPIMAuth`, not a caller outside any `try`, and leaves the calling command latched, so
its ARM requests are refused with `SignInRefused`. No Az context, no Az
configuration (WAM, the login experience) and no subscription prompt take part: every ARM request
names its scope in its path, and the module sends it itself (see the ARM transport below).

**State.** `$script:_OPIMAuthState` holds `TenantId`, `TokenTenantId`, `Environment`, `Account`,
`ObjectId`, `GraphTokenExpiry`, `ClaimsSatisfied`, `DeviceCode`, `Access` (`Read` or `ReadWrite`,
read by the cache check and the transports' access gate), `ClientId` (the client the Graph token
was issued to, the built-in one when none was asked for; never a secret),
`GraphSessionFingerprint`, and for
Azure `ArmToken`, `ArmTokenExpiry`, `ArmTokenTenantId`, `ArmTokenObjectId` and `ArmResourceUrl`
(`Initialize-OPIMAuth.ps1:930-947`, filled at `:1094-1098`) -- no Graph token, and the ARM token
only as a SecureString (A6) -- except that before the first Graph sign-in it holds `DeviceCode`
alone, when `-DeviceCode` was given (`:519-525`). `AuthorityTenant`, the tenant 0.7.0's MSAL application
was built for, is gone with that application. `TenantId` is
the label the session is pinned to: as requested, or the token's `tid` after a first sign-in under
`organizations`. `TokenTenantId` is the `tid` of the current Graph token, `ObjectId` its `oid`,
`Account` the `Identity` AzAuth reported for the sign-in, and `Environment` the canonical name of
the cloud the session signed in to (`Global`, `USGov`, `USGovDoD` or `China`; a state without the
key is `Global`). `GraphSessionFingerprint` is the
Graph SDK session the module connected: eight properties of its context as compact JSON, written
even when it is `$null`; a state without the key is `Untracked` and is never compared. `ArmToken` is
the module's only copy of the ARM token, which `Invoke-OPIMArmRequest` hands to
`Invoke-WebRequest -Token` as the SecureString it is, without making it plaintext, while
`Get-OPIMTokenTenantId` and `Get-OPIMTokenObjectId` decode its payload claims through .NET calls
only, never binding the plaintext to a command; `ArmTokenExpiry` is its expiry in UTC,
`ArmTokenTenantId` and `ArmTokenObjectId` the `tid` and `oid` it was issued for, and
`ArmResourceUrl` the host it is sent to. All five are `$null` until Azure signs in, and again after
a refused ARM token. The sign-in latch is kept apart, in `$script:_OPIMSignInLatch`, and so is the
authority tracker, `$script:_OPIMLastAuthorityHost`, and the interactive credential tracker,
`$script:_OPIMInteractiveCredential` (a client id and a tenant, never a token), both of which
`Disconnect-OPIM` leaves alone. The
Graph token itself lives in the Graph SDK's context, and AzAuth's process-wide credential signs in
for both; see **SECURITY**.

**`Disconnect-OPIM`** clears the module's tokens, the Azure Resource Manager token included, and
disconnects the Microsoft Graph session; AzAuth keeps its own sign-in, for Microsoft Graph and for
Azure, in the PowerShell process until the module's next sign-in rebuilds it or the process ends. It
sets `$script:_OPIMAuthState` to `$null` -- which forgets the ARM token, the cloud, a device code
mode, the access mode and the client id with the rest of the state -- then calls
`Disconnect-MgGraph` with `-ErrorAction SilentlyContinue` inside a `try` whose `catch` discards the
error (`Disconnect-OPIM.ps1:46-48`). It leaves `$script:_OPIMLastAuthorityHost` as it is: the
tracker records where AzAuth's credential was last built, and that credential outlives the command.
`Disconnect-MgGraph` ends whatever Graph session the process holds, which is why it is the way out
of `GraphSessionChanged`. The module calls no Az command, so it ends no Az context, and its ARM token
lived only in the state. AzAuth's own credential is process-wide and `Disconnect-OPIM` cannot clear
it: AzAuth builds a new one for every system-browser sign-in, the module passes `-Force` for every
device code request, every `-ForceRefresh`, every moved authority and every Microsoft Graph sign-in
with another client id than the session's, and otherwise it ends with the process.

**`Invoke-OPIMGraphRequest` owns the Graph transport.** Every request goes through its nested
`Invoke-OPIMGraphSingle` (`Invoke-OPIMGraphRequest.ps1:445-697`), which calls
`Invoke-MgGraphRequest` with `-Verbose:$false -ErrorAction Stop` (`:447-452`). Before the first
attempt, each throttled retry and each other retry it runs the session gate, the latch gate and
the access gate (see **Access mode and client id**), outside the `try` that sends, and throws
`GraphSessionChanged`, `SignInRefused` or `ReadOnlySession` without sending
(`:491-517`, `:615-633`, `:665-682`); the `return` after each throw keeps a caller under
`-ErrorAction SilentlyContinue` from sending anyway. For the same reason each retry's catch sets a
flag (`$ClaimsRetryFailed`, `$RefreshRetryFailed`) before its throw, read straight after the `try`
(`:642`, `:692`): under `SilentlyContinue` with no `try` up the call stack a throw inside a catch
resumes after the whole `try` statement, and a failed claims retry would otherwise fall on into the
token-rejected retry -- a new sign-in and a third send. On a failure:

1. **Throttling (OPIM-28).** A 429 is always waited out, and a 503 only when it carries
   `Retry-After` and the request is a `GET`: a write is sent again only when every response recorded
   for the failure was a 429, which Graph returns before it acts (a 503 or 504 anywhere in the
   chain can have come after it did). The wait is the `Retry-After` value (delta-seconds or an
   HTTP-date) or, for a 429 without one, an exponential fallback, each wait held to 1-120 seconds,
   within a 300-second wait budget per request (per page under `-All`), a 900-second deadline per
   call and at most 10 throttle retries per request, as in the ARM transport. The status and the
   header are read by one walk, `Get-GraphResponseFact`, from either form the Graph SDK raises a
   failure in: an `HttpResponseException`'s `Response`, or the Kiota `ApiException`
   (`ResponseStatusCode`, `ResponseHeaders`) inside the `AggregateException` the SDK's retry handler
   throws when it gives up, which holds one exception per attempt, oldest first. The newest response
   decides: the walk takes the attempts newest first, and the first status it finds and that same
   exception's own `Retry-After` are the ones used, never a header borrowed from another exception.
   `Retry-After` is the only header the throttle step reads. The loop wraps only the first attempt:
   the claims step-up and the token-rejected sign-in below run on the last attempt's failure, once
   each, and a
   bound that is reached ends the request with the converted error of item 4, so a `-All` read fails
   whole. One verbose line per retry names the status, the wait, its source and the budgets, never a
   header or the uri. Two callers wait less (scope 5b), by two rules read after the delay is computed
   and before those bounds, each ending the request the way a spent budget does: during a tab
   completion (`$script:_OPIMCompletionInProgress`) a throttle is never waited out, and with the
   private `-WaitDeadline` the Graph `-Wait` polls pass (`Wait-OPIMDirectoryRole`,
   `Enable-OPIMEntraIDGroup`), a wait is shortened to the time left and, with less than a second
   left, the request ends with the converted error, which the poll writes as itself; the deadline is
   read only at a decision to wait, so a poll past it still sends once. Both rules bound the
   module's own waits only: the Graph SDK's retry handler, inside `Invoke-MgGraphRequest`, retries a
   429 (honouring `Retry-After`) before the module sees the failure, and neither rule reaches it.
2. **ACRS claims-challenge retry.** It looks for `claims=` in the `WWW-Authenticate` header, the
   response body and the exception message, and decodes the value as URL-encoded JSON (the PIM 400
   `RoleAssignmentRequestAcrsValidationFailed` body form), base64url JSON (the 401 step-up header
   form) or raw JSON (`Get-ClaimsFromException`, `:169-206`). It then calls
   `Initialize-OPIMAuth -ClaimsChallenge` for one step-up -- a new Microsoft Graph sign-in through
   `Get-AzToken -Claim`, in the system browser or, in device code mode, which it does not pass but
   the auth state remembers, with a new device code -- and retries exactly once; a second failure is
   converted and thrown, and ends the request (`:574-616`).
3. **Token-rejected retry.** A 401 that is not a claims challenge -- its status read from either
   form the Graph SDK raises a failure in, an `HttpResponseException`'s `Response` or the
   `ResponseStatusCode` of the Kiota `ApiException` inside the `AggregateException` the SDK's retry
   handler throws (OPIM-28) -- or a message matching `InvalidAuthenticationToken`, `CompactToken`,
   `token is expired` or `Lifetime validation failed`, calls `Initialize-OPIMAuth -ForceRefresh` --
   a new sign-in, a browser window or a new device code -- and retries once (`:618-658`).
4. **Error conversion.** Anything else is thrown as `Convert-GraphHttpException`'s record, whose
   `FullyQualifiedErrorId` is the Graph `error.code` -- or, when the body carries none, the input
   record's own `FullyQualifiedErrorId` string (its exception's type name when that is empty), with
   the HTTP status in the message, `HTTP 403: ...` (`:662`). No error id is invented. It is always a
   NEW record that never chains the raw exception. A caller receives a response or a thrown
   `ErrorRecord` -- there is no side-channel protocol.

Every one of its catches calls `Remove-OPIMErrorRecord -Record $PSItem` first; see **Error
Handling** for what that does.

**A Graph list is read to its last page (OPIM-13).** With `-All` the wrapper follows
`@odata.nextLink`, each page one request through `Invoke-OPIMGraphSingle` and so through every gate
and retry above, and returns `@{ value = <every page's items> }`; the four listings in
`Get-OPIMDirectoryRole` and `Get-OPIMEntraIDGroup` pass it. A failed page throws its own error,
never a shorter list, with `PartialValue`, `NextLink` and `PageNumber` as note properties on its
`Exception`, which survives the throw where the record does not. A later page that comes back with
no body is a failed read too, raised with the same three facts and no error id (category
`InvalidResult`); a first page with no body is an empty list. A next link is followed only when it
is an absolute https URI on the first request's host (OPIM-46) -- the host of `-Uri` when that is an
absolute https URI, else the Graph host of the session's cloud (OPIM-29), the host of the cloud
table's `GraphServiceRoot` for the auth state's `Environment`: `graph.microsoft.com` in the global
cloud, and also for a state that records no cloud (`:705-723`), since the module's tokens are for
the Microsoft Graph of the cloud the session signed in to only; a cloud the table does not know is
an error before anything is sent, never the global host. Any other link would carry the session's
bearer token elsewhere, so it is an
error with no error id (category `SecurityError`), with the same three facts (`PageNumber` is the
page that would have been read), and is never sent. Its message names neither the link nor its
host. Three more conditions end a walk the same way, with no error id (category `InvalidResult`)
and the three facts (EntraRBAC #67): a later page without a `value` member (a page whose `value` is
an empty array is a page), a next link already requested in the walk (an ordinal `HashSet` of the
links sent, `-Uri` included; the repeat is never sent), and a walk past the page limit
(`Get-OPIMPageWalkLimit`, 100000 pages, read once per call; the page after it is never requested).
The limit is a backstop, not a cap: it FAILS the walk and never cuts a list short. Verbose output
never prints a next link. The ACRS step-up runs only while the auth state is a dictionary that
records a `TenantId`; without one a claims challenge is not stepped up and the request ends with its
error after the one send.

**`Invoke-OPIMArmRequest` owns the Azure Resource Manager transport.** It is the module's only ARM
call site. The caller passes a path that carries its pinned `api-version` and no host, and the
transport sends it with `Invoke-WebRequest`, `-Authentication Bearer`, `-Token` (the state's
`ArmToken`) and `-SkipHttpErrorCheck` (`Invoke-OPIMArmRequest.ps1:209-226`): the SecureString goes
to `Invoke-WebRequest` as it is, so the module never makes the token plaintext,
`-Authentication Bearer` refuses a uri that is not https, and the header is not replayed on a
redirect. Every send is made by the nested `Invoke-OPIMArmSingle`, which before each one -- the
first attempt, each throttled retry, the retry after a 401 and every page -- runs its checks
outside the `try` that sends: the latch read and the access gate (see **Access mode and client
id**), so a write on a read-only session is `ReadOnlySession` before any token is read; the ARM
gate (above); a token check,
`ArmTokenAcquisitionFailed` when the state holds no `TokenTenantId` or no non-empty `ArmToken`; and
a host check, which refuses a uri built from the host and the path that is not an absolute https
uri on the session's ARM host (`ArmResourceUrl`, else the table's `ArmHost` for the state's cloud,
else `https://management.azure.com` when there is no state at all; `:142-149`) and on that
url's port (443), with a terminating error with no error id (category `SecurityError`) whose message
names neither the path nor a host. A body is sent as JSON with the content type
`application/json; charset=utf-8`, so text outside ASCII reaches ARM as written. Every `throw` is
followed by a `return`, and the catch around the send sets a flag read straight after the `try`
(`:224-245`), since under `-ErrorAction SilentlyContinue` with no `try` up the call stack a function
carries on past its own throw. Every one of its catches calls
`Remove-OPIMErrorRecord -Record $PSItem` first. On a response:

1. **Throttling (A5).** A 429, and a 503 that carries `Retry-After`, are retried: the wait is the
   `Retry-After` value (delta-seconds or an HTTP-date) or, for a 429 without one, an exponential
   fallback, each wait held to 1-120 seconds, within a 300-second wait budget per request (per page
   under `-All`), a 900-second deadline per call and at most 10 throttle retries per request
   (`:325-353`, `:427-502`). `Retry-After` is the only header ever read, by one helper
   (`:299-312`). A spent budget ends in the converted error, never a shorter list. The two rules of
   scope 5b stand in `Invoke-OPIMArmWithBackoff` as in the Graph transport, after the delay and
   before those bounds, on every page: no wait during a tab completion
   (`$script:_OPIMCompletionInProgress`), and none past the private `-WaitDeadline` the
   `Enable-OPIMAzureRole -Wait` poll passes (a longer wait is shortened to it; with less than a
   second left the throttled response is converted and thrown).
2. **One refresh per call.** A 401 calls `Initialize-OPIMAuth -IncludeARM -ForceRefresh` in the
   nested `Invoke-OPIMArmWithRefresh` and retries once; that budget of one is shared by every page
   of the call (`:371-387`). The throttle loop wraps the refresh, so a throttled response never
   spends it. Since 0.7.1 that refresh is a new sign-in to Microsoft Graph AND to Azure, two windows
   or two codes, since `-ForceRefresh` bypasses the cached Graph token too (see **A renewal is a new
   sign-in** above).
3. **Error conversion.** Any other non-2xx answer is thrown as `Convert-OPIMArmHttpException`'s
   record (`:526-530`; see **Error Handling**). A request that gets no response at all is
   `ArmTransportError` (category `ConnectionError`), and a 2xx body that does not parse is
   `ArmTransportError` (category `InvalidResult`). So is a 2xx answer with no body to a `PUT`,
   `POST` or `PATCH`, whose message says the request may have been accepted; an empty answer to a
   `GET` or a `DELETE` without `-All` is `$null`. A caller receives the parsed JSON or a thrown
   `ErrorRecord`.

**An ARM list is read to its last page (A5).** With `-All` the transport follows `nextLink` (or
`@nextLink`) and returns `[PSCustomObject]@{ value = <every page's items> }` (`:581-682`). A next
link is followed only when it is an absolute https URI on the session's ARM host, and then by its
path and query on that host; any other link would carry the ARM token elsewhere, so it is a
terminating error with no error id (category `SecurityError`) whose message names neither the link
nor its host, and it is never sent. Every page, the first included, must carry a body that parses
into an object with a `value` property, since an ARM list always answers with a `value` array: a
page with no body, one that does not parse or one without `value` is `ArmTransportError` (category
`InvalidResult`, the caller's path as its target), and a page that fails throws its own error. So
is a next link to a page the call already requested, the first page included -- the path and query
of every page are kept in a `HashSet` compared `OrdinalIgnoreCase` -- so no page is read twice and
a walk that points back into itself ends. So does a walk past the page limit
(`Get-OPIMPageWalkLimit`, read once per call): the page after it is never requested and the walk is
`ArmTransportError` (category `InvalidResult`, the caller's path as its target). Nothing is returned
for a list that was not read to its end. The verbose stream names each request by its method and its path without the query string,
where a next link's skip token would sit.

**The places that call a transport command directly today**, from a `Select-String` over
`source/` on 2026-10-11, listed as they are:

| File:line (under `source/`) | Call |
|---|---|
| `Private/Invoke-OPIMGraphRequest.ps1:499, 608, 647` | `Invoke-MgGraphRequest` -- the Graph wrapper itself |
| `Private/Get-OPIMCurrentTenantInfo.ps1:72` | `Invoke-MgGraphRequest` for `v1.0/organization` (tenant display name) |
| `Private/Initialize-OPIMAuth.ps1:889` | `Connect-MgGraph -AccessToken` (with `-Environment` off `Global`) |
| `Private/Initialize-OPIMAuth.ps1:293, 295` | AzAuth's `Get-AzToken`, in the nested `Invoke-OPIMAzTokenCall`, for both sign-ins (`:295` in device code mode; the Graph one called at `:767`, the ARM one at `:1018`, the silent renewal of either at `:353`) |
| `Private/Invoke-OPIMArmRequest.ps1:226` | `Invoke-WebRequest` -- the ARM transport itself |
| `Public/Disconnect-OPIM.ps1:44` | `Disconnect-MgGraph` |

`Get-OPIMCurrentTenantInfo` makes its call best-effort, and only under the module's own Graph
session. `Wait-OPIMDirectoryRole` is not in the table: it polls in sequence through
`Invoke-OPIMGraphRequest`. No MSAL method is called anywhere under `source/` (0.7.0's
`Get-OPIMMsalApplication` and `Invoke-OPIMDeviceCodeAuth` are gone), and the MSAL reflection pass
of `tests/QA/sourcehygiene.tests.ps1` refuses the MSAL assembly name, an MSAL type and every MSAL
method or type name on its list wherever it can see them there. No Az command is called anywhere
under `source/`, no Az module is required by a `#requires` line or declared in the manifest, and
the Az boundary in the same file refuses every Az call, string that runs one and Az module name it
can see in the source text under `source/` (see the known limits of both passes in the QA gate list
under **Module Layout**).

Beside these, the module reads `Get-MgContext` in one place,
`Get-OPIMGraphSessionFingerprint.ps1:47`, and it reads no Az context.

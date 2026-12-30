# Live verification checklist -- an own client id, a read-only session and least-privilege scopes (feat/client-id-read-only)

**This branch does not merge until every box below has a written result.** A box with no result
line filled in is not a passed check -- it is an unrun one. If a check turns out to be impossible
to run, write "cannot be verified, and therefore we do not know" on its result line and say why; do
not leave it blank and do not tick it. A check that could not run for a stated reason is marked
`[~]`, never `[x]`.

Where a check says **Record:** instead of **Expect:**, the outcome is genuinely not known in
advance. Write down what actually happened rather than what looked plausible.

**This file runs only in the operator's designated test tenant** -- never a customer tenant -- and
only when the operator has asked for the run. The module runs there as the dedicated delegated test
user of the `opim-s3-` fixture, never as the operator's own account. Setup and teardown of the app
registration `opim-s4-client` run as the operator's dedicated app identity, whose only credential is
a certificate. The run writes to nothing outside the prefixes `opim-s3-` and `opim-s4-`, apart from
the test user's membership of the tenant's Conditional Access exclusion group, which the operator's
harness sets and removes. Only the low-risk role Usage Summary Reports Reader is activated, and only
in check 3.

The operator's values live outside the repository. Set them in the window before any block:
`$env:OPIM_LIVE_TEST_USER` (the test user), `$env:OPIM_LIVE_TEST_TENANT` (the test tenant id) and
`$env:OPIM_LIVE_S4_CLIENT_ID` (the application (client) id of `opim-s4-client`).

## What changed and why this needs a live tenant

- **A. Least-privilege scopes, one owner** ("read the Graph scopes from one owner and ask for read on
  eligibilities"). `Get-OPIMGraphScopeSet` owns the lists: the built-in client keeps the six scopes
  of 0.7.3, an own client id asks for the narrower ReadWrite set (eligibilities `.Read`), and a
  read-only session for the read set. Only Microsoft Entra ID can show which set raises a consent
  page (M1).
- **B. A read-only session refuses every write at both transports** ("refuse every write on a
  read-only session at both transports"). Mocks prove the gate; only a live session shows that the
  read scopes are enough for the three listings.
- **C. An own client id** ("carry the access mode and the client id in the sign-in", "store an own
  client id per tenant alias", "connect read-only or with an own client id"): `Connect-OPIM
  -ClientId`, the client id per tenant alias, and a new sign-in when the client id changes.
- **D. A device code sign-in with an own client id warns first** ("warn before a device code
  sign-in with an own client id"), after finding F1 below.

## What this file does not check, and why

- **The Azure Resource Manager sign-in** takes no client id and is unchanged by the branch.
- **`Set-`/`Install-OPIMConfiguration -ClientId`** validation and storage are proven by their
  mocked tests; check 4 reads a tenant map written by hand.
- **A device code sign-in with the own client id** (F1): AzAuth 2.11.0 cannot do it for a
  single-tenant app, so checks 2 to 5 run in the browser, by the operator, as the test user.

## Findings of this run

### F1. A device code sign-in with an own single-tenant app waits until Ctrl+C (measured 2026-12-29)

`Get-AzToken -DeviceCode -ClientId <opim-s4-client> -Tenant <test tenant>` (AzAuth 2.11.0) showed no
device code and did not return within 25 minutes; `-TimeoutSeconds` did not end it. Measured cause:

- AzAuth builds `DeviceCodeCredential` with `ClientId` only and passes `-Tenant` only in the token
  request context. With AzAuth's own copy of Azure.Identity (1.21.0), built the same way, the
  device code request fails with `AADSTS50059: No tenant-identifying information found`; with the
  tenant on the credential's options it issues a code; `AZURE_TENANT_ID` does not change it; the
  multi-tenant client Microsoft Graph Command Line Tools issues a code.
- A direct request to the device code endpoint for `opim-s4-client` returns HTTP 200 at the test
  tenant and HTTP 400 `AADSTS50059` at `organizations`.
- AzAuth waits for the device code message with no timeout and only learns of the failed request
  after that wait, so the failure is never shown (read in AzAuth's source, `GetAzToken.cs`).

So `Connect-OPIM -ClientId <single-tenant app> -DeviceCode` waits until Ctrl+C. The module cannot
name the tenant to AzAuth's device code credential; it now warns before such a sign-in (D), and
the documentation says a single-tenant app signs in in the browser. The operator chose to keep
`opim-s4-client` single-tenant and to run checks 2 to 5 in the browser.

### F2. A read-only session with the built-in client asks for admin approval (measured 2026-12-29)

`Connect-OPIM -ReadOnly -DeviceCode` as the test user, with the built-in Microsoft Graph client,
ended on the page "Approval required" after the password (harness status `consent-required`). The
test tenant's tenant-wide grant for Microsoft Graph Command Line Tools holds exactly the six scopes
of 0.7.3 (`...ReadWrite...`, `AdministrativeUnit.Read.All`, `User.Read`) and none of the four
`.Read` scopes. A narrower scope than the one an admin consented is its own permission and needs its
own consent.

## M1. Does a narrower scope set raise a consent page? (merge gate)

- [x] **M1** With an admin consent for the six scopes of 0.7.3 only, a sign-in that asks for the read set raises a consent page.

**Record:** whether a sign-in for the read set, with only the six scopes of 0.7.3 consented, ends
on a consent page.

Result: **PROMPT.** Measured 2026-12-29 with the built-in client (F2): the read set ended on
"Approval required" for the test user, while the tenant-wide grant held only the six scopes of
0.7.3. The planned measurement with `opim-s4-client` by device code could not run (F1). The consent
rule is the same for every client: a scope is granted only by name. So the shape the branch ships
holds -- the built-in client keeps the six scopes of 0.7.3, and an own client id or a read-only
session needs an admin consent for its own set -- and `-OwnClient` stays. The documentation already
says both. Check 2 and check 3 confirm the own client's sets once consented.

## Setup, once

The operator's prerequisite script (kept with the operator's notes, outside the repository) created
`opim-s4-client` on 2026-12-28 as the app identity: single tenant, public client flows on, no
secret, no certificate, delegated Microsoft Graph permissions only. On 2026-12-29 it replaced the
permission list with the union of the read set and the narrower ReadWrite set (8 scopes). **The
operator grants admin consent for that list before check 2** (Microsoft Entra admin center, App
registrations, `opim-s4-client`, API permissions, Grant admin consent).

**The sign-ins below open the system browser.** Choose the test user there -- "Use another
account" if the browser offers the operator's own account -- and never the operator's account.

### S.1. Find the build under test and tie it to the branch head

- [x] **S.1** The newest build in `output/module/Omnicit.PIM/` was made after the branch head was committed.

```powershell
$Built = Get-ChildItem -Path 'output/module/Omnicit.PIM/*/Omnicit.PIM.psd1' | Sort-Object LastWriteTime -Descending | Select-Object -First 1
$HeadTime = [datetimeoffset]::Parse((git log -1 --format=%cI))
"Branch head: $(git log -1 --format='%h %s')"
"Built version folder: $($Built.Directory.Name)"
"Built after the branch head was committed: $([datetimeoffset]$Built.LastWriteTime -gt $HeadTime)"
$Tracked = @(git status --porcelain --untracked-files=no)
"Tracked changes in the working tree: $($Tracked.Count)"
```

**Expect:** `Built after the branch head was committed: True`; `Tracked changes in the working tree: 0`.
**Failure looks like:** `False` or a tracked change -- build again before any check below.

Result: **passed** (2026-12-30). Branch head `3c2186b`, built version folder `0.8.0`, `Built after the
branch head was committed: True`, `Tracked changes in the working tree: 0`.

### Prologue, in every new window

```powershell
$Built = Get-ChildItem -Path 'output/module/Omnicit.PIM/*/Omnicit.PIM.psd1' | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if ((Get-Module Omnicit.PIM) -and (Get-Module Omnicit.PIM).ModuleBase -ne $Built.DirectoryName) { throw 'A different build of Omnicit.PIM is loaded; use a fresh window.' }
if (-not (Get-Module Omnicit.PIM)) { Import-Module $Built.FullName }
$T = $env:OPIM_LIVE_TEST_TENANT; $U = $env:OPIM_LIVE_TEST_USER; $App = $env:OPIM_LIVE_S4_CLIENT_ID
if (-not $T -or -not $U -or -not $App) { throw 'Set OPIM_LIVE_TEST_TENANT, OPIM_LIVE_TEST_USER and OPIM_LIVE_S4_CLIENT_ID from the operator notes first.' }
```

## 3. The own client id activates and deactivates one low-risk role (C)

### 3.1. Sign in with the own client id and activate

- [x] **3.1** `Connect-OPIM -ClientId` signs the test user in through `opim-s4-client` in the browser, and Usage Summary Reports Reader is activated.

```powershell
Connect-OPIM -TenantId $T -ClientId $App
$Context = Get-MgContext
"Signed in as the test user: $($Context.Account -eq $U)"
"Signed in to the test tenant: $($Context.TenantId -eq $T)"
"The Graph session's client is opim-s4-client: $($Context.ClientId -eq $App)"
"Graph scopes: $((@($Context.Scopes) | Sort-Object) -join ' ')"
Enable-OPIMDirectoryRole -RoleName 'Usage Summary Reports Reader' -Justification 'opim-s4 own client verification' -Hours 1 -Wait -Confirm:$false
(Get-Date).ToString('HH:mm')
```

**Expect:** no consent page; the three lines `True`; the activation `Provisioned`; the time.
**Record:** whether the browser showed a sign-in error such as `AADSTS50059` -- the browser path with
an own single-tenant app is not measured before this check (F1) -- and the scope list. Microsoft
Entra ID puts every delegated scope consented for the app into the token, not only the ones asked
for, so the list shows the grant: on 2026-12-29 it held the 8 scopes of the union and, from the
first consent, `RoleEligibilitySchedule.ReadWrite.Directory` and
`PrivilegedEligibilitySchedule.ReadWrite.AzureADGroup`.
**Failure looks like:** a consent page (the admin consent is missing), `False`, or a wider scope.

Result: **passed** (2026-12-30, run by the operator in the browser as the test user). No consent page
and no sign-in error: the browser path works with the single-tenant `opim-s4-client` (F1 concerns the
device code only). The three lines `True`. Scope list: `AdministrativeUnit.Read.All email openid
PrivilegedAssignmentSchedule.Read.AzureADGroup PrivilegedAssignmentSchedule.ReadWrite.AzureADGroup
PrivilegedEligibilitySchedule.Read.AzureADGroup PrivilegedEligibilitySchedule.ReadWrite.AzureADGroup
profile RoleAssignmentSchedule.Read.Directory RoleAssignmentSchedule.ReadWrite.Directory
RoleEligibilitySchedule.Read.Directory RoleEligibilitySchedule.ReadWrite.Directory User.Read` -- the 8
scopes of the union and the two leftovers of the first consent, as recorded above, plus the OpenID
scopes; nothing wider. Usage Summary Reports Reader `Activated` at 10:38, ending 11:38.

### 3.2. Deactivate (at least five minutes after 3.1)

- [x] **3.2** The activation of 3.1 is deactivated, and nothing else.

```powershell
Disable-OPIMDirectoryRole -RoleName 'Usage Summary Reports Reader' -Confirm:$false
Get-OPIMDirectoryRole -Activated
```

**Expect:** the deactivation request succeeds; the active list holds only the permanent Message
Center Privacy Reader.
**Failure looks like:** an error, or Usage Summary Reports Reader still active.

Result: **passed** (2026-12-30, after 10:43). `selfDeactivate`, status `Revoked`, for Usage Summary
Reports Reader at Directory; the active list then held only Message Center Privacy Reader (`Assigned`,
`Permanent`).

## 5. The session's client is kept, and a change of mode signs in again (C)

- [x] **5** In a fresh window, `Connect-OPIM` for the session's tenant without `-ClientId` keeps `opim-s4-client` and signs in nothing; the same `-ClientId` again signs in nothing; `-ReadOnly` signs in again.

The first run of this check (2026-12-30, in the session of check 3) expected `Connect-OPIM` without
`-ClientId` to return to the built-in client. That expectation was wrong, not the module: the shipped
contract (Connect-OPIM help, `-ClientId`) is that a call for the session's tenant without `-ClientId`
keeps the session's client, like the cloud and the mode; only another tenant or `Disconnect-OPIM`
returns to the built-in client. That run showed the contract (`... no longer opim-s4-client: False`,
app name `opim-s4-client`), but whether each call signed in could not be seen: the browser held the
test user's session and completed every sign-in without a prompt. So the check was run again, reading
the module's own verbose line instead of the eye.

```powershell
# Fresh window, then the prologue.
function Test-OPIMCachedCall { param([scriptblock]$Call)
    [bool](& $Call 4>&1 | Where-Object { $_ -is [System.Management.Automation.VerboseRecord] -and $_.Message -like '*Returning cached auth state*' }) }
"d1 -ClientId, reused the session: $(Test-OPIMCachedCall { Connect-OPIM -TenantId $T -ClientId $App -Verbose })"
"d2 no -ClientId, reused the session: $(Test-OPIMCachedCall { Connect-OPIM -TenantId $T -Verbose })"
"   client is opim-s4-client: $((Get-MgContext).ClientId -eq $App)"
"d3 -ClientId again, reused the session: $(Test-OPIMCachedCall { Connect-OPIM -TenantId $T -ClientId $App -Verbose })"
"d4 -ClientId -ReadOnly, reused the session: $(Test-OPIMCachedCall { Connect-OPIM -TenantId $T -ClientId $App -ReadOnly -Verbose })"
"   access: $(& (Get-Module Omnicit.PIM) { $script:_OPIMAuthState.Access }); test user: $((Get-MgContext).Account -eq $U)"
```

**Expect:** d1 `False` (the first sign-in); d2 `True` and the client `True`; d3 `True`; d4 `False`
(another mode), access `Read`, test user `True`.
**Failure looks like:** d2 or d3 `False` (a needless sign-in), or another client after d2.

Result: **passed** (2026-12-30, re-run). d1 `False`; d2 `True`, client `opim-s4-client`; d3 `True`; d4
`False`, access `Read`; the test user and `opim-s4-client` after every call.

## 2. A read-only session lists everything and writes nothing (B)

- [x] **2** `Connect-OPIM -ReadOnly -ClientId` lists the three pillars, refuses every activation with `ReadOnlySession`, and nothing is activated.

```powershell
Disconnect-OPIM
Connect-OPIM -TenantId $T -ClientId $App -ReadOnly -IncludeARM
"Graph scopes: $((@((Get-MgContext).Scopes) | Sort-Object) -join ' ')"
Get-OPIMDirectoryRole; Get-OPIMEntraIDGroup; Get-OPIMAzureRole
$Before = @(Get-OPIMDirectoryRole -Activated) + @(Get-OPIMEntraIDGroup -Activated) + @(Get-OPIMAzureRole -Activated)
Enable-OPIMDirectoryRole -RoleName 'Usage Summary Reports Reader' -Justification 'opim-s4 read-only verification' -Confirm:$false -ErrorAction Continue
Enable-OPIMEntraIDGroup -GroupName 'opim-s3-grp' -AccessType Member -Justification 'opim-s4 read-only verification' -Confirm:$false -ErrorAction Continue
Get-OPIMAzureRole | Where-Object { $_.RoleDefinitionDisplayName -eq 'Reader' -and -not $_.ViaGroup } | Select-Object -First 1 | Enable-OPIMAzureRole -Justification 'opim-s4 read-only verification' -Confirm:$false -ErrorAction Continue
$After = @(Get-OPIMDirectoryRole -Activated) + @(Get-OPIMEntraIDGroup -Activated) + @(Get-OPIMAzureRole -Activated)
"Active rows before and after: $($Before.Count) and $($After.Count)"
Enable-OPIMMyRole -AllEligibleDirectoryRoles -WhatIf | Out-Null
"Session still read-only after pim -WhatIf: $((& (Get-Module Omnicit.PIM) { $script:_OPIMAuthState.Access }) -eq 'Read')"
```

**Expect:** no consent page; the scope list as in 3.1 (the token carries the whole grant, see 3.1;
the read-only session is enforced by the module's gate, not by the token); the three eligible
tables as in the portal-parity run; three errors `ReadOnlySession` ("The session
was signed in read-only, so the module does not send this POST request. ..."); equal counts; `True`.
**Failure looks like:** a consent page, a listing that fails with a permission error, an
activation, or `False`.

Result (2026-12-30): no consent page; the scope list as in 3.1; the three eligible tables (three
directory roles, three groups, two Azure roles, the fixture's names); three errors "The session was
signed in read-only, so the module does not send this POST request" (two) and "... this PUT request"
(Azure); `Active rows before and after: 3 and 3`. The first run's pim line named no target, so it
ended on `NoActivationTargetSpecified` before any sign-in and its `True` showed nothing; the line now
names `-AllEligibleDirectoryRoles`. Re-run in the fresh window of check 5, after its d4 (read-only):
`What if: Performing the operation "Activate" on target "all eligible directory roles".`, the session
reused without a sign-in, access still `Read`; `Get-OPIMDirectoryRole -Activated` then held only
Message Center Privacy Reader. **Passed.**

## 4. `pim -TenantAlias` signs in with the stored client id (C)

- [x] **4** In a fresh window, `pim -TenantAlias` with a tenant map entry that holds `ClientId` signs in through `opim-s4-client`.

```powershell
# Fresh window, then the prologue.
$Map = Join-Path ([System.IO.Path]::GetTempPath()) 'opim-s4-TenantMap.psd1'
Set-Content -Path $Map -Value "@{ 'opim-s4' = @{ TenantId = '$T'; ClientId = '$App' } }"
Enable-OPIMMyRole -TenantAlias 'opim-s4' -TenantMapPath $Map -WhatIf
"The Graph session's client is opim-s4-client: $((Get-MgContext).ClientId -eq $App)"
"Session access: $(& (Get-Module Omnicit.PIM) { $script:_OPIMAuthState.Access })"
Remove-Item -Path $Map
```

**Expect:** one browser sign-in as the test user; no activation (WhatIf, and the entry names no
roles); `True`; `Session access: ReadWrite`.
**Failure looks like:** `False` -- the alias's client id was not used.

Result: **passed** (2026-12-30). `The Graph session's client is opim-s4-client: True`,
`Session access: ReadWrite`; no activation. The browser completed the sign-in without a prompt (the
test user's browser session from 3.1).

## Teardown (the operator's go)

- [ ] **T.1** The prerequisite script removes `opim-s4-client` (`-Teardown`), as the app identity.

Result:

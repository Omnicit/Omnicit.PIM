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

- [ ] **S.1** The newest build in `output/module/Omnicit.PIM/` was made after the branch head was committed.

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

Result:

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

- [ ] **3.1** `Connect-OPIM -ClientId` signs the test user in through `opim-s4-client` in the browser, and Usage Summary Reports Reader is activated.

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

Result:

### 3.2. Deactivate (at least five minutes after 3.1)

- [ ] **3.2** The activation of 3.1 is deactivated, and nothing else.

```powershell
Disable-OPIMDirectoryRole -RoleName 'Usage Summary Reports Reader' -Confirm:$false
Get-OPIMDirectoryRole -Activated
```

**Expect:** the deactivation request succeeds; the active list holds only the permanent Message
Center Privacy Reader.
**Failure looks like:** an error, or Usage Summary Reports Reader still active.

Result:

## 5. A change of client id in one session signs in again (C)

- [ ] **5** In the session of check 3, `Connect-OPIM` without `-ClientId` signs in again with the built-in client, and `-ClientId` again switches back.

```powershell
Connect-OPIM -TenantId $T
$Context = Get-MgContext
"Client after Connect-OPIM without -ClientId is no longer opim-s4-client: $($Context.ClientId -ne $App)"
"App name of the Graph session: $($Context.AppName)"
Connect-OPIM -TenantId $T -ClientId $App
"Client after -ClientId again is opim-s4-client: $((Get-MgContext).ClientId -eq $App)"
```

**Expect:** both client lines `True`; the app name `Microsoft Graph Command Line Tools` (or empty,
if the Graph SDK does not read it from the token).
**Record:** whether each of the two calls opened the browser (a new sign-in) or returned without
one, and whether the second showed a page at all.
**Failure looks like:** `False` -- the session kept the earlier client.

Result:

## 2. A read-only session lists everything and writes nothing (B)

- [ ] **2** `Connect-OPIM -ReadOnly -ClientId` lists the three pillars, refuses every activation with `ReadOnlySession`, and nothing is activated.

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
Enable-OPIMMyRole -WhatIf | Out-Null
"Session still read-only after pim -WhatIf: $((& (Get-Module Omnicit.PIM) { $script:_OPIMAuthState.Access }) -eq 'Read')"
```

**Expect:** no consent page; the scope list as in 3.1 (the token carries the whole grant, see 3.1;
the read-only session is enforced by the module's gate, not by the token); the three eligible
tables as in the portal-parity run; three errors `ReadOnlySession` ("The session
was signed in read-only, so the module does not send this POST request. ..."); equal counts; `True`.
**Failure looks like:** a consent page, a listing that fails with a permission error, an
activation, or `False`.

Result:

## 4. `pim -TenantAlias` signs in with the stored client id (C)

- [ ] **4** In a fresh window, `pim -TenantAlias` with a tenant map entry that holds `ClientId` signs in through `opim-s4-client`.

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

Result:

## Teardown (the operator's go)

- [ ] **T.1** The prerequisite script removes `opim-s4-client` (`-Teardown`), as the app identity.

Result:

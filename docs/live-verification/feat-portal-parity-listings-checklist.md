# Live verification checklist -- the listings show what the PIM portal shows, and a deactivation never touches a permanent assignment (feat/portal-parity-listings)

**This branch does not merge until every box below has a written result.** A box with no result
line filled in is not a passed check -- it is an unrun one. If a check turns out to be impossible
to run, write "cannot be verified, and therefore we do not know" on its result line and say why; do
not leave it blank and do not tick it. A check that could not run for a stated reason is marked
`[~]`, never `[x]`.

Where a check says **Record:** instead of **Expect:**, the outcome is genuinely not known in
advance. Write down what actually happened rather than what looked plausible.

**This file runs only in the operator's designated test tenant** -- never a customer tenant -- and
only when the operator has asked for the run. The module runs there as the dedicated delegated test
user, and setup and teardown run as a dedicated app identity whose only credential is a
certificate; neither is ever the operator's own account. The run writes to nothing outside the
prefix `opim-s3-`, apart from the test user's membership of the tenant's Conditional Access
exclusion group, which the operator's harness sets and removes. Check 0.1 proves the identity
before any other check calls the module. If a sign-in prompt appears mid-run, STOP and run check
0.1 again: the module signs in again, interactively, when its Graph token nears expiry, and the
proof of 0.1 holds only for the sign-in it checked.

## What changed and why this needs a live tenant

- **A. Every active assignment is listed** ("list every active assignment, as the portal's Active
  tab does"). `-Activated` and the active rows of `-All` return permanent assignments, held directly
  or through a group, beside the activations, each with `CanDeactivate`. A mock cannot show what
  `filterByCurrentUser` and `asTarget()` return for a row held through a group, or that a
  role-assignable group's permanent role appears while its membership is active.
- **B. A deactivation never touches a permanent assignment** ("never deactivate a permanent
  assignment", "keep the actors on activations only"). Piping a listing into a `Disable-` cmdlet
  deactivates the activations and sends nothing for the permanent rows.
- **C. An Azure role held through a group can be activated** ("activate an Azure role held through
  a group for the signed-in user"). The request names the signed-in user, not the group. Only the
  service can show that ARM accepts it.
- **D. The portal's columns** ("show the listings with the portal's columns"): the default tables,
  with `Permanent` for a post without an end and no principal.

The run uses the operator's prerequisite fixture `opim-s3-`: a test user; an administrative unit
`opim-s3-au`; the groups `opim-s3-grp` (security), `opim-s3-m365` (Microsoft 365, the user its
permanent owner), `opim-s3-rag-active` (role-assignable, permanently Directory Readers) and
`opim-s3-rag-elig` (role-assignable, eligible for Insights Business Leader and for Monitoring Reader
on `opim-s3-rg`, the user a plain member); the resource groups `opim-s3-rg` and `opim-s3-rg2`
(`opim-s3-grp` permanently Monitoring Reader on the second). The user is eligible for Usage Summary
Reports Reader at the root, License Administrator at `opim-s3-au`, the memberships of `opim-s3-grp`,
`opim-s3-rag-active` and `opim-s3-m365`, and Reader on `opim-s3-rg`; and permanently Message Center
Privacy Reader at the root and Reader on `opim-s3-rg2`. The prerequisite script creates all of it
(see Setup); no check here does.

## What this file does not check, and why

- **The completers' filter and the tab completion of a role held both ways** are proven by the
  mocked tests in `tests/Unit/Classes/ArgumentCompleters.Tests.ps1`; check 3.3 shows only that
  nothing permanent is offered.
- **The `Enable-` cmdlets' already-active check with a permanent row**, and `Disable-OPIMMyRole`
  with a configured alias, are proven in the three `Enable-*` test files and
  `tests/Unit/Public/Disable-OPIMMyRole.Tests.ps1`; section 4 runs `unpim -AllActivated` live.
- **`Install-`/`Set-OPIMConfiguration` skipping a permanent row** is proven in their test files; it
  writes only to the local tenant map.
- **The Group type column of the portal** is not implemented: it is not readable under the module's
  fixed Graph scopes. That was measured before the change (`$expand=group($select=...)` refused with
  `InvalidFilter`, `v1.0/groups/{id}` refused, `me/transitiveMemberOf` rows empty) and is recorded in
  `docs/development/api-and-parameters.md`.

## Setup, once

The test user's credentials live in the operator's SecretStore, outside the repository; the
operator's OpimLive harness signs the module in with `-DeviceCode` and completes the code in a
browser as the test user. The prerequisite script, run as the dedicated app identity, created the
fixture on 2026-12-03 and was planned with `-WhatIf` first.

**How the checks were run.** The harness's scripts (kept with the operator's notes, outside the
repository) ran the module calls of each block below, in four sessions: A (17:13, checks 1.1 to
3.3), B (17:26, check 3.4), T (17:34, check T.1) and C (17:39 and 17:45, section 4, on the build
of the clean branch head that S.1 records). Each session began with the harness's sign-in, which
prints the lines of check 0.1. The result lines record what those scripts printed.

### S.1. Find the build under test and tie it to the branch head

- [x] **S.1** The newest build in `output/module/Omnicit.PIM/` was made after the branch head was committed.

```powershell
$Built = Get-ChildItem -Path 'output/module/Omnicit.PIM/*/Omnicit.PIM.psd1' | Sort-Object LastWriteTime -Descending | Select-Object -First 1
$HeadTime = [datetimeoffset]::Parse((git log -1 --format=%cI))
"Branch head: $(git log -1 --format='%h %s')"
"Built version folder: $($Built.Directory.Name)"
"Built after the branch head was committed: $([datetimeoffset]$Built.LastWriteTime -gt $HeadTime)"
$Tracked = @(git status --porcelain --untracked-files=no)
if ($LASTEXITCODE -ne 0) { throw "git status exited with $LASTEXITCODE, so the working tree could not be read; repair the clone before any check below." }
"Tracked changes in the working tree: $($Tracked.Count)"
```

**Expect:** the branch head's subject; the version folder; `Built after the branch head was
committed: True`; `Tracked changes in the working tree: 0`.
**Failure looks like:** `False` or a tracked change -- build again before any check below.

Result: at 17:39 (session C), `Branch head: feat: store no permanent assignment in the tenant
map`, `Built version folder: 0.8.0`, `Built after the branch head was committed: True`, `Tracked
changes in the working tree: 0`. Sessions A, B and T ran at 17:13 to 17:34 on an earlier build
of this branch, whose head was "show the listings with the portal's columns" and whose working
tree held this branch's then uncommitted documentation; the only source change after it is the
tenant-map skip of a permanent assignment, which those checks do not reach.

### 0. Preparation

### 0.1. Identity check

- [x] **0.1** The signed-in account is the test user and the tenant is the test tenant.

```powershell
$Built = Get-ChildItem -Path 'output/module/Omnicit.PIM/*/Omnicit.PIM.psd1' | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if ((Get-Module Omnicit.PIM) -and (Get-Module Omnicit.PIM).ModuleBase -ne $Built.DirectoryName) { throw 'A different build of Omnicit.PIM is loaded; use a fresh window.' }
if (-not (Get-Module Omnicit.PIM)) { Import-Module $Built.FullName }
$TestUser = $env:OPIM_LIVE_TEST_USER
$TestTenant = $env:OPIM_LIVE_TEST_TENANT
if (-not $TestUser -or -not $TestTenant) { throw 'Set OPIM_LIVE_TEST_USER and OPIM_LIVE_TEST_TENANT from the operator notes first.' }
Connect-OPIM -TenantId $TestTenant -IncludeARM -DeviceCode
$Context = Get-MgContext
"Signed in as the test user: $($Context.Account -eq $TestUser)"
"Signed in to the test tenant: $($Context.TenantId -eq $TestTenant)"
```

**Expect:** both lines `True`. **Failure looks like:** `False` or a `throw` -- STOP.

Result: the OpimLive harness ran this sign-in for both runs (A at 17:13, B at 17:26) and printed
`Signed in to Graph as the test user (Get-MgContext): True`, `Signed in to the test tenant: True`,
`Azure token is the test user (the Graph sign-in's object id): True` and `Azure token is the test
tenant: True`.

### 1. The listings (A, D)

### 1.1. Eligible directory roles, one of them through a group

- [x] **1.1** `Get-OPIMDirectoryRole` lists the three eligibilities with the portal's columns, Insights Business Leader as `Group`.

```powershell
$Built = Get-ChildItem -Path 'output/module/Omnicit.PIM/*/Omnicit.PIM.psd1' | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if ((Get-Module Omnicit.PIM) -and (Get-Module Omnicit.PIM).ModuleBase -ne $Built.DirectoryName) { throw 'A different build of Omnicit.PIM is loaded; use a fresh window.' }
if (-not (Get-Module Omnicit.PIM)) { Import-Module $Built.FullName }
Get-OPIMDirectoryRole
```

**Expect:** columns `Role Scope Membership End time`; License Administrator at `opim-s3-au (AU)`,
Usage Summary Reports Reader and Insights Business Leader at `Directory`, the last with Membership
`Group`; no principal column.
**Failure looks like:** a missing row, or Insights Business Leader without `Group`.

Result: as expected. The end times show in local time.

### 1.2. Active directory roles before any activation

- [x] **1.2** `Get-OPIMDirectoryRole -Activated` lists the permanent assignment, which it left out before.

```powershell
$Built = Get-ChildItem -Path 'output/module/Omnicit.PIM/*/Omnicit.PIM.psd1' | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if ((Get-Module Omnicit.PIM) -and (Get-Module Omnicit.PIM).ModuleBase -ne $Built.DirectoryName) { throw 'A different build of Omnicit.PIM is loaded; use a fresh window.' }
if (-not (Get-Module Omnicit.PIM)) { Import-Module $Built.FullName }
Get-OPIMDirectoryRole -Activated
```

**Expect:** `Message Center Privacy Reader Directory Direct Assigned Permanent`.
**Failure looks like:** an empty list (the old behaviour).

Result: as expected, one row.

### 1.3. A role-assignable group's permanent role appears while its membership is active

- [x] **1.3** After the membership of `opim-s3-rag-active` is activated, Directory Readers is listed as `Group`, `Assigned`, `Permanent`, and not deactivatable.

```powershell
$Built = Get-ChildItem -Path 'output/module/Omnicit.PIM/*/Omnicit.PIM.psd1' | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if ((Get-Module Omnicit.PIM) -and (Get-Module Omnicit.PIM).ModuleBase -ne $Built.DirectoryName) { throw 'A different build of Omnicit.PIM is loaded; use a fresh window.' }
if (-not (Get-Module Omnicit.PIM)) { Import-Module $Built.FullName }
Enable-OPIMEntraIDGroup -GroupName 'opim-s3-rag-active' -AccessType Member -Justification 'opim-s3 portal parity verification' -Hours 1 -Wait -Confirm:$false
Get-OPIMDirectoryRole -Activated
Get-OPIMDirectoryRole -Activated | Select-Object RoleName, Membership, State, CanDeactivate
```

**Expect:** the activation `Provisioned`; the rows Message Center Privacy Reader (`Direct`,
`Assigned`) and Directory Readers (`Group`, `Assigned`), both `Permanent`, both `CanDeactivate`
`False`.
**Failure looks like:** no Directory Readers row, or `CanDeactivate` `True` on either.

Result: as expected (17:20).

### 1.4. Group listings

- [x] **1.4** `Get-OPIMEntraIDGroup -Activated` lists the permanent ownership and, after activation, the two memberships.

```powershell
$Built = Get-ChildItem -Path 'output/module/Omnicit.PIM/*/Omnicit.PIM.psd1' | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if ((Get-Module Omnicit.PIM) -and (Get-Module Omnicit.PIM).ModuleBase -ne $Built.DirectoryName) { throw 'A different build of Omnicit.PIM is loaded; use a fresh window.' }
if (-not (Get-Module Omnicit.PIM)) { Import-Module $Built.FullName }
Enable-OPIMEntraIDGroup -GroupName 'opim-s3-grp' -AccessType Member -Justification 'opim-s3 portal parity verification' -Hours 1 -Wait -Confirm:$false
Get-OPIMEntraIDGroup
Get-OPIMEntraIDGroup -Activated
```

**Expect:** the eligible table `Group Role Membership End time` with three `Member` rows; the active
table `opim-s3-grp Member Direct Activated`, `opim-s3-rag-active Member Direct Activated` (end one
hour ahead) and `opim-s3-m365 Owner Direct Assigned Permanent`.
**Failure looks like:** no ownership row, or lower-case `member` / `activated` in the table.

Result: as expected. Before the activations the active table held only the ownership.

### 1.5. Azure listings

- [x] **1.5** `Get-OPIMAzureRole` names the resource type and the membership; `-Activated` lists the permanent Reader.

```powershell
$Built = Get-ChildItem -Path 'output/module/Omnicit.PIM/*/Omnicit.PIM.psd1' | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if ((Get-Module Omnicit.PIM) -and (Get-Module Omnicit.PIM).ModuleBase -ne $Built.DirectoryName) { throw 'A different build of Omnicit.PIM is loaded; use a fresh window.' }
if (-not (Get-Module Omnicit.PIM)) { Import-Module $Built.FullName }
Get-OPIMAzureRole
Get-OPIMAzureRole -Activated
```

**Expect:** columns `Role Resource Resource type Membership Condition End time`; Monitoring Reader
on `opim-s3-rg` as `Group`, Reader on `opim-s3-rg` as `Direct`, both `Resource group`, Condition
`None`; the active table `Reader opim-s3-rg2 Resource group Direct None Assigned Permanent`.
**Failure looks like:** an empty active table (the old behaviour) or the group's name in a
principal column.

Result: as expected.

### 1.6. `-All` and a listing by name

- [x] **1.6** `-All` shows the eligible and the active rows with Status and State; a role held only permanently is found by its name.

```powershell
$Built = Get-ChildItem -Path 'output/module/Omnicit.PIM/*/Omnicit.PIM.psd1' | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if ((Get-Module Omnicit.PIM) -and (Get-Module Omnicit.PIM).ModuleBase -ne $Built.DirectoryName) { throw 'A different build of Omnicit.PIM is loaded; use a fresh window.' }
if (-not (Get-Module Omnicit.PIM)) { Import-Module $Built.FullName }
Get-OPIMDirectoryRole -All
Get-OPIMAzureRole -All
Get-OPIMDirectoryRole 'Directory Readers'
```

**Expect:** `Status` first, `State` empty on the eligible rows and set on the active ones; the name
lookup returns `Active Directory Readers Directory Group Assigned Permanent`.
**Failure looks like:** an `AmbiguousName` or `EligibleRoleNotFound` for Directory Readers.

Result: as expected (taken while `opim-s3-rag-active` was active).

### 2. Azure activation of a role held through a group (C)

### 2.1. The request names the signed-in user and ARM accepts it

- [x] **2.1** Monitoring Reader on `opim-s3-rg`, eligible through `opim-s3-rag-elig`, is activated, and the request names the user.

```powershell
$Built = Get-ChildItem -Path 'output/module/Omnicit.PIM/*/Omnicit.PIM.psd1' | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if ((Get-Module Omnicit.PIM) -and (Get-Module Omnicit.PIM).ModuleBase -ne $Built.DirectoryName) { throw 'A different build of Omnicit.PIM is loaded; use a fresh window.' }
if (-not (Get-Module Omnicit.PIM)) { Import-Module $Built.FullName }
$Me = (& (Get-Module Omnicit.PIM) { [string]$script:_OPIMAuthState.ObjectId }).ToLowerInvariant()
$A3 = @(Get-OPIMAzureRole | Where-Object { $_.RoleDefinitionDisplayName -eq 'Monitoring Reader' -and $_.ViaGroup })
"Eligibility via group: $($A3.Count) ($($A3[0].ViaGroup)); its principal is the group: $(([string]$A3[0].PrincipalId).ToLowerInvariant() -ne $Me)"
$R = $A3[0] | Enable-OPIMAzureRole -Justification 'opim-s3 portal parity verification' -Wait -Confirm:$false
"Request status $($R.Status); request principal is me: $(([string]$R.PrincipalId).ToLowerInvariant() -eq $Me)"
Get-OPIMAzureRole -Activated
```

**Expect:** `Eligibility via group: 1 (opim-s3-rag-elig); its principal is the group: True`;
`Request status Provisioned; request principal is me: True`; the active table shows Monitoring
Reader on `opim-s3-rg` as `Group`, `Activated`.
**Failure looks like:** `InsufficientPermissions` (the request named the group, as before this
branch) -- STOP.

Result: as expected. Before this branch the same eligibility was refused with
`InsufficientPermissions` (measured earlier the same day with the previous build).

### 3. Nothing permanent is deactivated (B)

### 3.1. A piped directory listing of permanent rows sends nothing

- [x] **3.1** `Get-OPIMDirectoryRole -Activated | Disable-OPIMDirectoryRole` returns no request and warns once per permanent row.

```powershell
$Built = Get-ChildItem -Path 'output/module/Omnicit.PIM/*/Omnicit.PIM.psd1' | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if ((Get-Module Omnicit.PIM) -and (Get-Module Omnicit.PIM).ModuleBase -ne $Built.DirectoryName) { throw 'A different build of Omnicit.PIM is loaded; use a fresh window.' }
if (-not (Get-Module Omnicit.PIM)) { Import-Module $Built.FullName }
$Out = @(Get-OPIMDirectoryRole -Activated | Disable-OPIMDirectoryRole -Confirm:$false -WarningVariable W -WarningAction SilentlyContinue)
"Requests returned: $($Out.Count)"
$W | ForEach-Object { "WARNING: $_" }
```

**Expect:** `Requests returned: 0` and two warnings, `Message Center Privacy Reader is a permanent
assignment (State Assigned), not an activation, so it is left as it is and no request was sent. ...`
and the same for `Directory Readers`.
**Failure looks like:** a request, or a permanent row gone from the next listing -- STOP and report.

Result: as expected (17:21).

### 3.2. A name held only permanently is reported as such

- [x] **3.2** `Disable-OPIMDirectoryRole -RoleName 'Directory Readers'` sends nothing and says the role is assigned permanently.

```powershell
$Built = Get-ChildItem -Path 'output/module/Omnicit.PIM/*/Omnicit.PIM.psd1' | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if ((Get-Module Omnicit.PIM) -and (Get-Module Omnicit.PIM).ModuleBase -ne $Built.DirectoryName) { throw 'A different build of Omnicit.PIM is loaded; use a fresh window.' }
if (-not (Get-Module Omnicit.PIM)) { Import-Module $Built.FullName }
Disable-OPIMDirectoryRole -RoleName 'Directory Readers' -Confirm:$false -ErrorVariable E -ErrorAction SilentlyContinue
$E | ForEach-Object { $_.Exception.Message }
```

**Expect:** `No active directory role matches the name 'Directory Readers'. It is assigned
permanently (State Assigned), not activated, so it cannot be deactivated: it ends when its
assignment, or the group membership that gives it, ends.`
**Failure looks like:** a request, or "already deactivated".

Result: as expected.

### 3.3. Tab completion offers no permanent assignment

- [x] **3.3** With only permanent directory rows active, the completion of `Disable-OPIMDirectoryRole -RoleName` offers nothing.

```powershell
$Built = Get-ChildItem -Path 'output/module/Omnicit.PIM/*/Omnicit.PIM.psd1' | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if ((Get-Module Omnicit.PIM) -and (Get-Module Omnicit.PIM).ModuleBase -ne $Built.DirectoryName) { throw 'A different build of Omnicit.PIM is loaded; use a fresh window.' }
if (-not (Get-Module Omnicit.PIM)) { Import-Module $Built.FullName }
$Line = 'Disable-OPIMDirectoryRole -RoleName '
"Offered: [$((@((TabExpansion2 -inputScript $Line -cursorColumn $Line.Length).CompletionMatches.CompletionText)) -join ', ')]"
```

**Expect:** `Offered: []`. **Failure looks like:** Message Center Privacy Reader or Directory Readers offered.

Result: as expected.

### 3.4. Piping each listing deactivates the activations and leaves the rest

- [x] **3.4** Five minutes after the activations, each `-Activated` listing piped into its `Disable-` cmdlet revokes the activations only.

```powershell
$Built = Get-ChildItem -Path 'output/module/Omnicit.PIM/*/Omnicit.PIM.psd1' | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if ((Get-Module Omnicit.PIM) -and (Get-Module Omnicit.PIM).ModuleBase -ne $Built.DirectoryName) { throw 'A different build of Omnicit.PIM is loaded; use a fresh window.' }
if (-not (Get-Module Omnicit.PIM)) { Import-Module $Built.FullName }
foreach ($Pair in @(
        @{ List = { Get-OPIMEntraIDGroup -Activated }; Disable = 'Disable-OPIMEntraIDGroup' }
        @{ List = { Get-OPIMAzureRole -Activated }; Disable = 'Disable-OPIMAzureRole' }
        @{ List = { Get-OPIMDirectoryRole -Activated }; Disable = 'Disable-OPIMDirectoryRole' })) {
    $Rows = @(& $Pair.List)
    "$($Pair.Disable): active rows $($Rows.Count), deactivatable $(@($Rows | Where-Object CanDeactivate).Count)"
    $Rows | & $Pair.Disable -Confirm:$false -WarningVariable W -WarningAction SilentlyContinue | ForEach-Object { "  request $(@($_.action, $_.RequestType) | Where-Object { $_ } | Select-Object -First 1) $(@($_.status, $_.Status) | Where-Object { $_ } | Select-Object -First 1)" }
    $W | ForEach-Object { "  WARNING: $_" }
}
Get-OPIMEntraIDGroup -Activated
Get-OPIMAzureRole -Activated
Get-OPIMDirectoryRole -Activated
```

**Expect:** groups: 3 rows, 2 deactivatable, two `selfDeactivate Revoked`, one warning for
`opim-s3-m365 - owner`; Azure: 2 rows, 1 deactivatable, one `SelfDeactivate Revoked`, one warning
for `Reader -> opim-s3-rg2`; directory: 1 row, 0 deactivatable, one warning. Afterwards only the
permanent rows are listed.
**Record:** what ARM lists for the revoked Azure activation right afterwards.
**Failure looks like:** a request for a permanent row, or a permanent row gone -- STOP and report.

Result: as expected (17:27). Directory Readers was gone from the directory listing once the
membership of `opim-s3-rag-active` was revoked. Recorded: right after the revocation ARM listed
Monitoring Reader on `opim-s3-rg` as `Direct`, `Assigned`, `Permanent` -- the row ARM keeps for a
few minutes after a revocation, the same one the recorded fixture of the ARM transport holds. It
carries `CanDeactivate` `False`, so nothing acts on it. See T.1 for when it was gone.

### 4. `unpim` and an activation held through a group (B, on the clean head)

### 4.1. An activation of a group-derived directory eligibility is the user's to deactivate

- [x] **4.1** After the group-derived Insights Business Leader is activated, `-Activated` lists it as `Group`, `Activated`, deactivatable, beside the permanent role.

```powershell
$Built = Get-ChildItem -Path 'output/module/Omnicit.PIM/*/Omnicit.PIM.psd1' | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if ((Get-Module Omnicit.PIM) -and (Get-Module Omnicit.PIM).ModuleBase -ne $Built.DirectoryName) { throw 'A different build of Omnicit.PIM is loaded; use a fresh window.' }
if (-not (Get-Module Omnicit.PIM)) { Import-Module $Built.FullName }
Enable-OPIMEntraIDGroup -GroupName 'opim-s3-grp' -AccessType Member -Justification 'opim-s3 portal parity verification' -Hours 1 -Wait -Confirm:$false
Enable-OPIMDirectoryRole -RoleName 'Insights Business Leader' -Justification 'opim-s3 portal parity verification' -Wait -Confirm:$false
Get-OPIMDirectoryRole -Activated | Select-Object RoleName, Scope, Membership, State, CanDeactivate
```

**Expect:** both requests `Provisioned`; Insights Business Leader `Directory Group Activated True`
and Message Center Privacy Reader `Directory Direct Assigned False`.
**Failure looks like:** the role listed as `Direct`, or `CanDeactivate` `False` for it.

Result: as expected (17:39).

### 4.2. `unpim -AllActivated` deactivates the activations only

- [x] **4.2** Five minutes later, `Disable-OPIMMyRole -AllActivated` revokes the two activations and leaves every permanent assignment.

```powershell
$Built = Get-ChildItem -Path 'output/module/Omnicit.PIM/*/Omnicit.PIM.psd1' | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if ((Get-Module Omnicit.PIM) -and (Get-Module Omnicit.PIM).ModuleBase -ne $Built.DirectoryName) { throw 'A different build of Omnicit.PIM is loaded; use a fresh window.' }
if (-not (Get-Module Omnicit.PIM)) { Import-Module $Built.FullName }
Disable-OPIMMyRole -AllActivated -DeviceCode -Confirm:$false
Get-OPIMDirectoryRole -Activated | Select-Object RoleName, Membership, State
Get-OPIMEntraIDGroup -Activated | Select-Object GroupDisplayName, AccessId, State
Get-OPIMAzureRole -Activated | Select-Object RoleDefinitionDisplayName, ScopeDisplayName, State
```

**Expect:** two results, `DirectoryRole selfDeactivate Revoked Insights Business Leader` and
`EntraIDGroup selfDeactivate Revoked opim-s3-grp`, nothing for a permanent row; afterwards Message
Center Privacy Reader, the ownership of `opim-s3-m365` and Reader on `opim-s3-rg2`, all `Assigned`.
**Record:** whether the revoked membership still shows right afterwards.
**Failure looks like:** a result for a permanent row, or a permanent row gone -- STOP and report.

Result: as expected (17:45). Recorded: in the read right after the revocation Graph still listed
the membership of `opim-s3-grp` as `Assigned` -- the lag after a group deactivation that OPIM-50
describes; it carries `CanDeactivate` `False`. It was gone at 17:46.

## Teardown

### T.1. No activation is left, and the revoked Azure row has gone

- [x] **T.1** Every active row is permanent and belongs to the fixture.

```powershell
$Built = Get-ChildItem -Path 'output/module/Omnicit.PIM/*/Omnicit.PIM.psd1' | Sort-Object LastWriteTime -Descending | Select-Object -First 1
if ((Get-Module Omnicit.PIM) -and (Get-Module Omnicit.PIM).ModuleBase -ne $Built.DirectoryName) { throw 'A different build of Omnicit.PIM is loaded; use a fresh window.' }
if (-not (Get-Module Omnicit.PIM)) { Import-Module $Built.FullName }
Get-OPIMEntraIDGroup -Activated -ErrorAction Stop | Select-Object GroupDisplayName, State
Get-OPIMAzureRole -Activated -ErrorAction Stop | Select-Object RoleDefinitionDisplayName, ScopeDisplayName, State
Get-OPIMDirectoryRole -Activated -ErrorAction Stop | Select-Object RoleName, State
```

**Expect:** `opim-s3-m365 Assigned`; `Reader opim-s3-rg2 Assigned`; `Message Center Privacy Reader
Assigned`; no `Activated` row and no Monitoring Reader.
**Failure looks like:** an `Activated` row; a terminating error is a failed read, never a pass.

Result: as expected at 17:34, about six minutes after the revocation in 3.4: the revoked
Monitoring Reader row had gone from ARM's listing. Read again at 17:46, after section 4: the same
three permanent rows and nothing else.

### T.2. The fixture is removed

- [ ] **T.2** The prerequisite script's teardown removes every `opim-s3-` object and eligibility, the Azure eligibilities before their resource groups.

**Expect:** the teardown, planned with `-WhatIf` first, reports every object of the fixture removed,
and a sweep for the prefix finds nothing. **Failure looks like:** an object left -- remove it by hand
as the app identity and record which.

Result:

Nothing is left in the tenant on purpose.

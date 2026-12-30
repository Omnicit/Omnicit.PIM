# API mapping and parameter patterns

Moved verbatim out of `CLAUDE.md`, which keeps the hard rules and a table of these files.
A section named in bold, such as **Error Handling**, is a `##` section of `CLAUDE.md` or of a
file in `docs/development/`; the table in `CLAUDE.md` says which file holds it. A file:line
reference was measured when the text was written and can drift; re-measure before relying on it.

## API Mapping

Terminology differs from the PIM portal. Every Graph path is `v1.0`.

**Directory roles** (Graph, `roleManagement/directory/`):

| Graph resource | PIM concept |
|---|---|
| `roleEligibilitySchedules` | Roles eligible to activate (inactive) |
| `roleAssignmentScheduleInstances` | Currently active role assignments |
| `roleAssignmentScheduleRequests` | Activate (`SelfActivate`) or deactivate (`SelfDeactivate`) |

Reads use `filterByCurrentUser(on='principal')` and `$expand=principal,roledefinition`. Graph
`v1.0` cannot expand `directoryScope`, so `Get-OPIMDirectoryRole` fetches
`v1.0/directory<directoryScopeId>` through the wrapper for every item not at the root scope `/`
(`Get-OPIMDirectoryRole.ps1:156`, `:212`), and a lookup that fails (OPIM-19) never ends the listing:
its catch scrubs first, the post keeps its scope id as the scope's name, and a WARNING carries the
caught message and id -- not an error record, which would end `pim`, since it lists with
`-ErrorAction Stop`. A `SelfDeactivate` request is built from the ACTIVE
instance, never from an eligibility schedule: it sends the instance's `roleDefinitionId`,
`directoryScopeId` and `principalId`, and its `roleAssignmentScheduleId` as `targetScheduleId`
(`Disable-OPIMDirectoryRole.ps1:112-118`). After a request, `Restore-GraphProperty` copies
`roleDefinition`, `principal` and `directoryScope` from the source object into the response; it
makes no Graph call.

**Azure resource roles** (Azure Resource Manager, `Microsoft.Authorization`, through
`Invoke-OPIMArmRequest`). Every path carries `api-version=2020-10-01`. `<prefix>` is empty for the
root scope `/`, so a root path starts with `/providers` and never with `//providers`, and is the
scope itself for any other:

| ARM request | PIM concept |
|---|---|
| `GET <prefix>/providers/Microsoft.Authorization/roleEligibilitySchedules?$filter=asTarget()` | Eligible (inactive) RBAC roles |
| `GET <prefix>/providers/Microsoft.Authorization/roleAssignmentScheduleInstances?$filter=asTarget()` | Active RBAC assignments (`AssignmentType` `Activated`) |
| `PUT <prefix>/providers/Microsoft.Authorization/roleAssignmentScheduleRequests/<new guid>` | Activate (`SelfActivate`) or deactivate (`SelfDeactivate`) |
| `GET <prefix>/providers/Microsoft.Authorization/roleAssignmentScheduleRequests?$filter=asTarget()` | `Enable-OPIMAzureRole -Wait` polling at the request's scope, keeping the item whose `name` is the request's |

Every list is read with `-All`, to its last page. `ConvertFrom-OPIMArmSchedule` is the single owner
of the mapping from the ARM JSON to the objects the three cmdlets return (A4): they keep the
property NAMES and value TYPES the `Az.Resources` cmdlets returned -- 27 properties for an
eligibility, 30 for an instance and 35 for a request, each a string except the dates, which are
`[datetime]` values of Kind Utc, and `$null` for a property ARM does not return -- while Az's .NET
type names are gone; the cmdlets tag the objects with the module's own type names.

The `-Wait` poll uses `asTarget()`, never `asRequestor()`: `asTarget()` lists the requests made for
the signed-in user and needs no role at the scope, while ARM refuses `asRequestor()` to a user who
holds no active role there (`InsufficientPermissions`, "Please use $filter=asTarget() to filter on
the requestor's assignments", measured live 2026-10-08). A poll runs exactly while the request is
still in progress, before the role is active, so `asRequestor()` would fail every real poll.

Reads use the filter `asTarget()` at scope `/` unless `-Scope` names another. `Get-OPIMAzureRole`
reads at `-Scope` for a plain listing (no switch, name or `-Identity`) only, which hands the scope
to Azure as it is and filters nothing itself. `-Activated` (with or without `-Identity`) reads at
`/` and keeps the instances whose `ScopeId` equals `-Scope` (OPIM-41): ARM's list at a narrower
scope lags a new activation by about 20 seconds, while the root list shows it at once. With `-All`,
`-RoleName` or `-Identity` (without `-Activated`) it always reads at `/` and keeps the posts whose
`ScopeId` equals `-Scope` (a `-Scope` of `/` keeps all); `-RoleName` reads at `/` also with
`-Activated`, since the resolver calls `Get-OPIMAzureRole -Activated` with no scope. So a `Name` is
found among the listed posts and never requested by itself, which a normal user is refused at `/`
(OPIM-23). The `-Scope` of `Enable-` and `Disable-OPIMAzureRole` does the same: it selects among the
posts of the root listing and changes what is read in no way. For a plain listing, the `<prefix>`
`Get-OPIMAzureRole` reads at is the scope with exactly one leading slash (an `-Activated` read has
no prefix: it reads at the root), so a `-Scope` typed without it
(`subscriptions/...`) is read at that scope and its path stays on the ARM host; only the path
changes, and the module's own scope filters compare `-Scope` as it was given. A role object that
`Enable-` or `Disable-OPIMAzureRole` gets with a `ScopeId` that does not start with `/` (empty, or
without its slash) names no scope, and its path would land at the root or off the ARM host: the
cmdlet writes `"<Label>: the role names no Azure scope, so no request was sent."` (no error id,
category `InvalidArgument`, no target object), sends nothing for it and goes on to the next role;
`Enable-OPIMAzureRole` checks it before the OPIM-39 bookkeeping, so such a role reads no active list
and is never counted as requested. An Azure schedule's id is its `Name`,
not `id`; an activation is a PUT at the eligibility's own scope whose body names the principal,
the role definition, `requestType` `SelfActivate` and `linkedRoleEligibilityScheduleId = $Role.Name`
(`Enable-OPIMAzureRole.ps1:228-261`), with `scheduleInfo.startDateTime` (UTC) only when `-NotBefore`
is given (without it Azure starts the activation now) and `scheduleInfo.expiration` as an ISO 8601
`AfterDuration`, or as `AfterDateTime` with its `endDateTime` in UTC under `-Until` (OPIM-15); a
justification and ticket information are added only when given. A deactivation sends
`principalId`, `roleDefinitionId` and `requestType` `SelfDeactivate` and nothing else -- no
`linkedRoleEligibilityScheduleId` (OPIM-24) and no schedule (`Disable-OPIMAzureRole.ps1:119-132`):
ARM documents the link for an activation only, and the request names the active instance by the
scope in its path, its principal and its role definition.

**PIM for Groups** (Graph, `identityGovernance/privilegedAccess/group/`):

| Graph resource | PIM concept |
|---|---|
| `eligibilitySchedules` | Eligible (inactive) group assignments |
| `assignmentScheduleInstances` | Active group assignments |
| `assignmentScheduleRequests` | `selfActivate` / `selfDeactivate` |

`accessId` is `member` or `owner`. A request carries `accessId`, `groupId` and `principalId`; reads
expand `group,principal`.

---

## Standard Parameter Patterns

**`Enable-OPIM*`** (`Enable-OPIMDirectoryRole`, `Enable-OPIMAzureRole`, `Enable-OPIMEntraIDGroup`):

- `-Role` / `-Group` -- schedule objects piped from the matching `Get-OPIM*` cmdlet.
- `-RoleName` / `-GroupName` (`[string[]]`, position 0) -- the display name of the role or group,
  or the old tab-completed form `'<name> (<schedule id>)'`, which the `IArgumentCompleter` class in
  `source/Classes/` offers. `Resolve-OPIMSchedule` resolves each name on its own (see **Name
  resolution** below), so one name that fails never stops the next.
- `-Scope` [string] on `Enable-OPIMDirectoryRole` and `Enable-OPIMAzureRole` -- picks one post when
  a name matches the role at more than one scope; `-AccessType` (`Member` or `Owner`) on
  `Enable-OPIMEntraIDGroup`, where a display name means the membership unless `Owner` is given.
  Both exist in the `RoleName` / `GroupName` parameter set only, and apply to EVERY name in the list.
- `-Identity` -- a schedule id (the Azure `Name`); an id that matches more than one schedule is
  `AmbiguousName`, never the first.
- `-Justification`, `-TicketNumber`, `-TicketSystem` -- the optional PIM policy fields.
- `-Hours` [int] -- 1 to 24 (`ValidateRange`), default 1; users override it through
  `$PSDefaultParameterValues`. A value outside the range is refused at binding with
  `ParameterArgumentValidationError`, before a sign-in, a resolver call or a request.
- `-NotBefore` [DateTime] -- activation start, default now. A time without an offset (such as
  `'4pm'`, which binds as Kind Unspecified) is local time; it is sent in UTC (OPIM-18). All three
  cmdlets send `.ToUniversalTime().ToString('o')`, since an Unspecified time rendered with `'o'`
  carries no offset and Graph refused it (400 `InvalidRoleAssignmentRequest`, measured live).
- `-Until` [DateTime] (alias `-NotAfter`) -- explicit end; takes precedence over `-Hours`. Sent in UTC
  the same way: a time without an offset is local time.
- `-Wait` [switch] and `-TimeoutSeconds` [int] (1-86400, default 300) -- on all three, and on
  `Enable-OPIMMyRole`, which hands both to `Enable-OPIMDirectoryRole`. Groups poll the request every
  2 seconds and Azure roles poll their requests (`asTarget()`, see **API Mapping**) every 5
  seconds; these two poll only while `Get-OPIMRequestOutcome` says `InProgress` -- a request whose
  answer is already final is not polled -- and before each poll check the deadline,
  `-TimeoutSeconds` after the start of the wait counted in UTC (`Get-Date -AsUTC`), and then sleep.
  Directory roles hand every request
  that has not failed -- `Provisioned`, `Granted` and `PendingApproval` answers included -- to
  `Wait-OPIMDirectoryRole -PassThru -TimeoutSeconds` (whose old `-Timeout` is an alias), which
  ignores the status a request carries and reads each one at least once, in rounds with a sleep of
  `-Interval` (default 1 second) between them, waits for the role assignment after `Provisioned`,
  and checks each request's deadline after its read: `-TimeoutSeconds` after its `createdDateTime`
  (read as UTC by `ConvertTo-OPIMUtcDateTime`), or after the start of the wait when it has none
  that can be read. In all three, a request awaiting a decision ends its wait at once, returned with
  a warning. Each request is reported on its own, with its last status written back:
  `ActivationRequestFailed` for a failure, `ActivationWaitTimedOut` at the limit (nothing returned
  for it; it stays submitted), and a failed poll written as itself -- all non-terminating, so the
  next role or group still runs. Every poll read hands its deadline (the request's own in
  `Wait-OPIMDirectoryRole`) to the transport as the private `-WaitDeadline` (scope 5b), so a
  throttled read is never waited out by the module past it (a Graph read's SDK retries come first):
  it then fails with the transport's converted error,
  written as itself like any failed poll and never as `ActivationWaitTimedOut`. The bound covers
  the reads DURING the wait only (each status read, and each read of a directory role's
  assignment). The `-PassThru` listing of the activated instances after the wait
  (`Get-OPIMDirectoryRole -Activated` in `Wait-OPIMDirectoryRole`, so `Enable-OPIMDirectoryRole -Wait`
  and `pim -Wait` too) passes no deadline, by decision: it is an ordinary listing and waits out
  throttling as any listing does, since a bounded listing would end in an error with no object for
  an activation that succeeded.
- `-WhatIf` / `-Confirm` through `[CmdletBinding(SupportsShouldProcess)]`.
- An already-active object piped in (from `Get-OPIM* -All`) is skipped with a verbose message.
- A post that is already active (by `Get-OPIM* -Activated`) is not requested again (OPIM-39): a
  warning, `"<Label> is already active, so no new request was sent and the active assignment is left
  as it is."`, and no request. The check stands after the skip above and before `ShouldProcess`, and
  reads the active list lazily, at most once per command invocation (its state is set in `begin`;
  the one exception is the `RoleAssignmentExists` re-read of `Enable-OPIMAzureRole` in the next
  bullet), at the first role or group that reaches it, so a pipeline of N posts reads it once. The keys are
  `roleDefinitionId` and `directoryScopeId`, `groupId` and `accessId`, and `RoleDefinitionId` and
  `ScopeId`, compared with `OrdinalIgnoreCase`. A failed read of the active list is written as
  itself once and the command sends nothing more, for every later name or piped post: a list that
  cannot be read is no proof that nothing is active. The list is filtered through
  `Test-OPIMSelfDeactivatable`, so a permanent assignment does not count as active: the request is
  still sent, and Graph or ARM refuses it (`RoleAssignmentExists`) where it must; a directory-role or group activation
  the listing does not show yet (about 30 seconds for a group, OPIM-50) is requested again by a later
  command.
- **An Azure activation refused with `RoleAssignmentExists` is settled by `Enable-OPIMAzureRole`
  itself (OPIM-53).** ARM can still see an assignment that ended or began moments ago, and refuses
  the request with that code -- a 400, so nothing was created. The cmdlet reads
  `Get-OPIMAzureRole -Activated -ErrorAction Stop` again (no `-Scope`): a role that is active gets
  the "already active" warning above and no request; otherwise it waits 10 seconds and sends a NEW
  request (a new GUID name, the path rebuilt, the body unchanged) -- the refused name was never
  created. The 60 seconds of the window start at the first refusal, read in the catch before the
  re-read, so the re-reads count against it; a retry is made only while `now + 10 s` is strictly
  before the end of the window (`-ge` gives up), so at most six requests go out however long a round
  takes. After the window it writes `RoleAssignmentExists` (ARM's own code, category
  `ResourceExists`, the label as target) with a message saying that ARM still sees an earlier
  assignment, the active list does not show it, the cause is a role deactivated or activated moments
  ago OR one assigned to you permanently, and nothing was activated (try again in a minute unless it
  is permanent). The two cases cannot be told apart, since the re-read keeps activations only
  (`Test-OPIMSelfDeactivatable`) and ARM also lists a just-revoked activation as `Assigned` for
  minutes, so a permanent Azure
  assignment ends in that error after the minute. A failed re-read is written as itself, sets
  `$ActiveReadFailed` (nothing more is sent by this command) and ends that role.
  **Only that code starts a retry**: `ArmTransportError` (a 2xx answer with no body, or no answer,
  may have been accepted), a policy refusal, a 5xx and every other error are written as themselves
  and not retried by this loop, since a write is repeated only after an answer that proves it was
  not carried out (the transport's own throttle and 401 retries are separate and unchanged). The
  retry does not ask `ShouldProcess` again, and `-Wait` polls the request finally accepted. A direct
  caller's `-ErrorVariable` also holds every intermediate `RoleAssignmentExists`
  record the transport threw and the cmdlet caught (one per refused request, up to six), even when
  the retry finally succeeds, since the engine collects a caught nested record; the cmdlet writes
  none of them, and `pim` and `unpim` take only what the pillar cmdlet writes, so these records do
  not reach theirs. The role loop is labelled `:RoleLoop` for the retry; a `continue` inside the
  inner `while` that means the next role is `continue RoleLoop`, since a bare one would send the
  request again.
- The same post is requested at most once per command (OPIM-39): a `HashSet[string]`
  (`OrdinalIgnoreCase`, created in `begin`) holds the key pair above of every post the command has
  requested, added as soon as `ShouldProcess` returns true and BEFORE the request is sent, so a
  request that failed still counts. A post named twice (a name and its old form, say), passed twice
  or piped twice is skipped the second time with the warning `"<Label> was already requested by this
  command, so no second request was sent."` -- never the "already active" text, which would be false
  for a request that is pending or failed.

**`Disable-OPIM*`:**

- `-Role` / `-Group` (piped), `-RoleName` / `-GroupName` -- a single `[string]`: the display name of
  an *active* assignment or its old tab-completed form -- and `-Identity`.
- `-Scope` on `Disable-OPIMDirectoryRole` and `Disable-OPIMAzureRole`, `-AccessType` on
  `Disable-OPIMEntraIDGroup`, as on the `Enable-` cmdlets (the `RoleName` / `GroupName` parameter
  set only).
- A name that matches no active post is the NON-terminating `ActiveRoleNotFound`, written and
  followed by `return`; when the name still matches an eligible post, its message says the role is
  eligible but not active (already deactivated, or its activation has not finished yet) -- unless an
  active post carries the same label under another key, when it names that active form instead.
- A group deactivation that Graph refuses with `RoleAssignmentDoesNotExist` (OPIM-50: the assignment
  was deactivated moments ago and the active list still shows it, about 30 seconds) is the same
  non-terminating `ActiveRoleNotFound` (target the group's label, category `ObjectNotFound`), with the
  message that says so; `Disable-OPIMEntraIDGroup` maps that one code and no other (see **Name
  errors have one owner**), after the `ActiveDurationTooShort` converter.
- An eligible-only object piped in is skipped with a verbose message.
- **Only an activation is deactivated (SECURITY 4, ruling of 2026-12-03).** `Test-OPIMSelfDeactivatable`
  is the single owner of the rule: an active row is the user's to deactivate when its
  `assignmentType` is `Activated` (OrdinalIgnoreCase; groups write `activated`), whatever its
  `memberType` -- the user's own activation of a group-derived eligibility is `memberType Group` on
  its instance and was deactivated live. A piped row, an `-Identity` match or anything else it
  refuses -- a permanent assignment, or a row without an assignment type -- gets the warning
  `Get-OPIMDeactivationRefusal` builds and no request. A name resolves with
  `Resolve-OPIMSchedule -Status Active -Deactivatable`: among the activations only, and a name that
  matches only a permanent assignment is `ActiveRoleNotFound` with `-PermanentOnly` (no eligible
  re-read). `Disable-OPIMMyRole` reads every active list through the predicate, and the three
  `*ActivatedCompleter` classes, which cannot call a private function, filter on the listing's
  `CanDeactivate`.
- `-WhatIf` / `-Confirm` through `[CmdletBinding(SupportsShouldProcess)]`.
- `Disable-OPIMMyRole -TenantAlias` matches every configured entry of a hashtable alias against
  every active post (the `-Activated` listings through the predicate, so activations only) -- never the first match. An
  entry that matches more than one is refused: `AmbiguousName`, built by
  `New-OPIMScheduleNameError ... -Configuration` (the message says "configured entry", and the hint
  names `Disable-OPIM<Noun>` and the tab-completed form) and written non-terminating, and none of
  its matches is deactivated; the next entry still runs (OPIM-17).

**`Get-OPIM*`:**

- `-Activated` [switch] -- every active assignment instead of eligibility schedules, as the PIM
  portal's Active assignments tab lists it (ruling of 2026-12-03, which replaces OPIM-17): the
  activations and the permanent assignments (`Assigned`), held directly or through a group, on all
  three pillars. Measured live: `filterByCurrentUser(on='principal')` returns a directory row held
  through a group with `memberType Group` and the USER as `principalId` (which group is not
  returned), and a role-assignable group's permanent role shows as `Group` + `Assigned` while its
  membership is active; ARM's `asTarget()` returns a group-held row with the GROUP as principal, and
  a group-given permanent role can show minutes after the membership is activated. Every active row
  carries the note `CanDeactivate`, `Test-OPIMSelfDeactivatable`'s answer.
- `-All` [switch] -- BOTH eligible and active in one call, tagged `Omnicit.PIM.*CombinedSchedule`
  with a `Status` column; the active rows are every active assignment, as with `-Activated`.
  Mutually exclusive with `-Activated`.
- A listing by name (`-RoleName` / `-GroupName`) returns every active row of one post -- one role at
  one scope, or one group and access type -- since the portal lists an activation and a permanent
  assignment of the same post as two rows; `Resolve-OPIMSchedule` counts those rows as one candidate
  unless `-Deactivatable` is given. Eligible rows are compared one by one, as before.
- The default views show the portal's columns (`source/Formats/README.md`). The portal's Group type
  is not readable under the fixed scopes: `$expand=group` gives `displayName`, `id` and `mail` only,
  `$expand=group($select=...)` is refused (`InvalidFilter`), `v1.0/groups/{id}` is refused and
  `me/transitiveMemberOf` returns the group rows empty (measured 2026-12-03).
- `Enable-OPIMAzureRole` names the signed-in account (`$script:_OPIMAuthState.ObjectId`) as the
  request's `principalId`, never the eligibility's: ARM refused a SelfActivate that named the group
  of a group-held eligibility (`InsufficientPermissions`) and accepted it with the user's object id
  (measured 2026-12-03). Without a known object id nothing is sent.
- `-RoleName` / `-GroupName` (position 0) -- a display name or the old tab-completed form, resolved
  like on the `Enable-` cmdlets (`Status` `Both`, or `Active` with `-Activated`): the eligible and
  the active post of the name, or only the active one with `-Activated`. Several matches are
  `AmbiguousName` and none `EligibleRoleNotFound` (`ActiveRoleNotFound` with `-Activated`), both
  written non-terminating. `-Identity` and `-Filter` are ignored when a name is given.
- `-Identity` -- one schedule.
- `-Filter` [string] -- an OData filter passed through, on `Get-OPIMDirectoryRole` and
  `Get-OPIMEntraIDGroup`; without `-Activated` both eligible and active are searched.
- `-Scope` [string] on `Get-OPIMAzureRole` -- default `/`, which has always meant EVERY scope, so
  `/` is no filter here (unlike on `Enable-`/`Disable-OPIMAzureRole`, where it is the root scope
  itself); any other scope is an exact, case-insensitive match in the modes the module filters
  itself (`-Activated`, `-All`, `-RoleName`, `-Identity`), while a plain listing passes it to Azure
  as it is. See **API Mapping** for where each mode reads.
- `-AccessType` on `Get-OPIMEntraIDGroup` -- `member` or `owner`; with `-GroupName`, a display name
  means the membership unless `owner` is given.

**`-Environment`** (OPIM-29) is the one public parameter that names a cloud, and it exists on
`Connect-OPIM`, `Enable-OPIMMyRole`, `Disable-OPIMMyRole`, `Install-OPIMConfiguration` and
`Set-OPIMConfiguration` only (`Initialize-OPIMAuth` carries it too):

- `[ValidateSet('Global', 'USGov', 'USGovDoD', 'China')] [string]` with NO default, and the LAST
  parameter of its command -- after `-DeviceCode` on `Connect-OPIM`, `Enable-OPIMMyRole` and
  `Disable-OPIMMyRole`, after `-InputObject` on the two configuration writers. "Was it named" is
  `if ($Environment)`, and the variable is never assigned inside the function: it carries the
  `ValidateSet`. The pillar cmdlets take none and pass none, so they keep the session's cloud.
- On the sign-in commands it names the cloud to sign in to (Microsoft 365 GCC is `Global`). Without
  it, `Connect-OPIM` passes none and `Initialize-OPIMAuth` keeps the session's cloud for the
  session's tenant (and `Global` for any other); a `-TenantAlias` passes the cloud the alias stores
  (`Global` when it stores none), and `-Environment` wins over it. `Enable-OPIMMyRole` and
  `Disable-OPIMMyRole` hand the same cloud to both of their sign-ins.
- On `Install-OPIMConfiguration` and `Set-OPIMConfiguration` it names the cloud the alias stores; see
  **Configuration CRUD**. No new error id and no new output type came with it.

**`-ReadOnly` and `-ClientId`** (the own client id and read-only session):

- `Connect-OPIM -ReadOnly` is a `[switch]`. `Connect-OPIM` always passes the mode on: `-Access Read`
  with it, `-Access ReadWrite` without it, so a plain `Connect-OPIM` returns a read-only session to
  read-write. No other public command takes or passes a mode: the pillar cmdlets keep the
  session's, and `Enable-OPIMMyRole`/`Disable-OPIMMyRole` call `Connect-OPIM` without `-ReadOnly`,
  so they always sign in read-write. `Connect-OPIM` stays `[OutputType([void])]`; its verbose line
  names the mode and whether an own client id signs in, never the id or a token.
- `-ClientId` is a `[string]` on `Connect-OPIM`, `Install-OPIMConfiguration` and
  `Set-OPIMConfiguration` (and `Initialize-OPIMAuth`), validated in the function body with
  `[guid]::TryParse` rather than by a parameter attribute, so the refusal is the module's own
  `InvalidArgument` record, written non-terminating, and nothing is signed in or written. A GUID is
  passed on and stored in its lower-case `D` form. On `Connect-OPIM` it wins over the client id the
  alias stores; an empty value names none. `Set-OPIMConfiguration` carries `[AllowEmptyString()]`
  so that `-ClientId ''` removes the stored key. The access gate and the scope lists are in
  **Access mode and client id** under **Authentication Architecture**.

**Name resolution.** `Resolve-OPIMSchedule` (private) is the single resolver behind `-RoleName` /
`-GroupName` on all nine pillar cmdlets; they call it with `-ErrorAction Stop` inside a `try` whose
catch scrubs first and writes the record. It lists the pillar's posts through the `Get-OPIM*`
cmdlet, matches them with the pure `Find-OPIMScheduleMatch`, and returns the post or throws one of
three terminating records built by `New-OPIMScheduleNameError`, their single owner (see **Error
Handling**). `Get-OPIMScheduleName` is the single owner of the display name, key, scope, access type
and old form of a post on each pillar; the matcher, the error builder and the completer text all
read them there.

- **The old form wins when it is a listed key.** When the name ends in parentheses and the text in
  the LAST pair is the key of a listed post (directory and group `id`, Azure `Name`), that post is the
  match -- under the explicit `-Scope` / `-AccessType` filters only, never under the Member default.
  Otherwise the whole string is a display name (`roleDefinition.displayName`, `group.displayName`,
  `RoleDefinitionDisplayName`), compared with `[string]::Equals(..., OrdinalIgnoreCase)`: exact, no
  trimming, no wildcards, never `-like`. A name that merely ends in parentheses (`Contoso Ops (EU)`)
  is a display name.
- **`-Scope`** is the ARM scope for an Azure role and the `directoryScopeId` (`/` or
  `/administrativeUnits/<id>`) for a directory role, where an administrative unit's display name is
  accepted too, since the completer shows it. It is exact and case-insensitive, and a trailing slash
  other than the root `/` is refused by the parameter's own validation
  (`ParameterArgumentValidationError`), not by an id of the module. **`-AccessType`** is lower-cased
  before it reaches the resolver.
- **Never the first of several.** More than one match is `AmbiguousName` and nothing is activated or
  deactivated. With `Both`, an eligible and an active post for one name are two states of the same
  thing and are both returned.
- **Not found is told apart from a failed read** (OPIM-12, **Error Handling**). The not-found message
  names what the resolver saw: the access type a group name matches instead, the scopes a name
  matches at instead, or -- for `Active` -- that the name is eligible but not active (OPIM-40, a
  best-effort second listing that only leaves the hint out when it fails). That sentence is only
  true when the role is not active under the same LABEL (`Get-OPIMScheduleName`'s `Label`) with
  another key, which a name typed from the 0.5.1-era completers (the eligibility's own key) or a
  stale instance key leads to: the resolver then checks the active list it already read, under the
  same explicit filters, and `New-OPIMScheduleNameError -ActiveForm` names the active form instead
  of saying "already deactivated". An activation still pending approval or provisioning is no
  active instance yet, so the sentence says "already deactivated, or its activation has not
  finished yet".

**Tab completion.** The six completers build their text with the private, pure
`Get-OPIMCompletionText`, which offers a post's bare display name when that name, under the filters
already typed (`-Scope`, `-AccessType`) and the Member default for groups, names exactly that post,
and otherwise its old form, which is unique. A post the typed filters exclude is not offered, and
on a `Get-` command a typed `-Scope /` filters nothing. Every text is single-quoted with
`[System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent` (OPIM-26),
which doubles every kind of single quote the tokenizer knows -- the straight apostrophe and
U+2018, U+2019, U+201A and U+201B -- not only `'`, so `Partner<U+2019>s Admins` stays one string.
The word typed so far is a case-insensitive `StartsWith` prefix, never a wildcard: the engine hands
it over as an opening quote, the UNESCAPED value and a closing quote (typographic delimiters
arrive as straight ones), which the helper strips; a caller that passes the word as typed has its
doubled quotes of any of the five kinds undone. The old form ends in the schedule id in
parentheses, in a different format per pillar:

- Directory roles: `'<role> -> <scope display name> (<id>)'`, the scope part omitted at the root
  scope `/`.
- Azure roles: `'<role> -> <scope display name> (<Name>)'` -- the id is the schedule's `Name`.
- Groups: `'<group> - <accessId> (<id>)'` -- a dash, not an arrow.

The completers call the `Get-OPIM*` cmdlets through `& ([scriptblock]::Create('Get-OPIM...'))`, so a
completion authenticates and calls Graph or ARM on the prompt path. Keep that call form -- see
**Testing Conventions**. The two directory completers and the two Azure completers pass
`-WarningAction SilentlyContinue` in that string, since `Get-OPIMDirectoryRole` warns about an
administrative unit it cannot read and the Azure sign-in behind `Get-OPIMAzureRole` can warn about
an `AZURE_AUTHORITY_HOST` that names another authority, and a completion must not print a warning
into the prompt. Each completer's warning context in `ArgumentCompleters.Tests.ps1` holds it.
A completion never waits out throttling itself (scope 5b; the Graph SDK's own retries come first,
see **Authentication Architecture**): each completer sets the module flag
`$script:_OPIMCompletionInProgress` with `& ([scriptblock]::Create('Set-OPIMCompletionState -InProgress $true'))`
before its listing and clears it the same way in a `finally` block, so a failed listing clears it
too, and while it is set both transports end a throttled request at once with the converted error.
For a directory completion that holds by design for each scope lookup of `Get-OPIMDirectoryRole`
as well: a throttled lookup fails at once, its OPIM-19 warning is silenced by the completer's
`-WarningAction SilentlyContinue`, and the role is offered with its scope id (the old form names
the scope by its id) instead of the administrative unit's display name.

**Configuration CRUD.** The four `*-OPIMConfiguration` cmdlets manage `TenantMap.psd1`, which
`Connect-OPIM -TenantAlias` and `pim`/`unpim` read:

| Cmdlet | Operation | Notes |
|---|---|---|
| `Install-OPIMConfiguration` | Create | Mandatory `-TenantAlias`; `-TenantId` (the tenant of the module's own sign-in when omitted, never a Graph context started outside the module; `TenantIdNotResolvable` without a sign-in); optional `-Environment` and `-ClientId`; accepts pipeline input from `Get-OPIM*`. Error if the alias exists. `ConfirmImpact = 'High'`. |
| `Get-OPIMConfiguration` | Read | Optional `-TenantAlias` filter. Returns `Omnicit.PIM.TenantConfiguration` objects, with an `Environment` property (and column) beside `TenantId`, and a `ClientId` property with NO table column, kept out so the table fits 120 columns. |
| `Set-OPIMConfiguration` | Update | Mandatory `-TenantAlias`; optional `-TenantId`, `-Environment` and `-ClientId` (`''` removes it); accepts pipeline input from `Get-OPIM*`. Error if the alias is missing. `ConfirmImpact = 'High'`. |
| `Remove-OPIMConfiguration` | Delete | Mandatory `-TenantAlias`. Error if the alias or the file is missing. `ConfirmImpact = 'High'`. |

`Install-OPIMConfiguration` is create-only and has no `-Force`; an existing alias is changed with
`Set-OPIMConfiguration`. The private `Export-OPIMTenantMap` owns the PSD1 serialization and is
called by `Install`, `Set` and `Remove`; never inline it.

**The stored cloud (A12).** An entry may carry `Environment`, written by `Export-OPIMTenantMap`
straight after `TenantId` with the same single-quote doubling and only when the entry has one;
`Install` and `Set` never write `Global`, so a file with no key means the global cloud and every
existing map keeps working. `Get-OPIMTenantMapEnvironment` is the single interpreter of the stored
cloud for a sign-in (`Get-` and `Set-OPIMConfiguration` read the raw key by design, as just below),
and the sign-in commands call it (see **Clouds** under **Authentication Architecture**).
`Install-OPIMConfiguration` resolves the cloud from `-Environment` (canonical name through `Get-OPIMCloudEndpoint`); without it
the alias takes the cloud of the module's own sign-in (`Get-OPIMCurrentTenantInfo`) only when it
also takes that sign-in's tenant -- no `-TenantId`, or one equal to the sign-in's tenant ID,
compared `OrdinalIgnoreCase` -- and is `Global` for any other tenant, and `-Environment Global`
stores no cloud, also for the tenant of a sovereign sign-in. `Set-OPIMConfiguration` resolves it
from `-Environment`; without it the stored value stays as written, an unknown cloud included (the
sign-in commands refuse the value), except a stored `Global` (any letter case), which is dropped
since `Global` is never written -- an alias without the key is `Global` too, so Set changes no cloud
it is not asked to -- and `-Environment Global` removes the key. The confirmation prompt of both
names the cloud the alias will store (`in cloud '<cloud>'`, `Global` when it stores none).
`Get-OPIMConfiguration` shows the stored value as written and `Global` for an alias that stores
none. A 0.6.x module ignores the key and writes the file back without it (so do 0.7.0-preview0001
to 0.7.0-preview0003; preview0004 reads and writes it), and this version then signs in to `Global`
for those aliases.

**The stored client id (modelled on A12).** An entry may carry `ClientId`, the application (client)
id of an own app registration the alias signs in to Microsoft Graph with. `Export-OPIMTenantMap`
writes it straight after `Environment`, with the same single-quote doubling and only when the entry
has one, so a file with no key means no own client and every existing map keeps working.
`Get-OPIMTenantMapClientId` is the single interpreter of the stored client id for a sign-in
(`Get-` and `Set-OPIMConfiguration` read the raw key by design): `$null` for the old string form,
`$null`, a table without the key or a blank value; the GUID in its lower-case `D` form, whatever
form and letter case the file holds; any other value a terminating `InvalidArgument` with the alias
as its target and no error id. `Connect-OPIM` calls it for a `-TenantAlias` only when `-ClientId`
was not given, and `Enable-OPIMMyRole` and `Disable-OPIMMyRole` for every `-TenantAlias` (see
**Access mode and client id** under **Authentication Architecture**). An alias that stores none
passes no client id, so it keeps the client of a session in the same tenant and uses the built-in
client otherwise -- unlike the cloud, which an alias always passes. `Install-OPIMConfiguration`
stores `-ClientId` only when it is given and not blank. `Set-OPIMConfiguration` replaces it with
`-ClientId <GUID>`, removes the key with `-ClientId ''` (or white space) -- a client id has no
neutral value like `-Environment Global` -- and, without `-ClientId`, keeps the stored value as
written, one that is not a GUID included (the sign-in commands refuse it), except a blank one,
which is dropped. Both refuse a value that is not a GUID before the file is read and write nothing.
The confirmation prompt of both adds `with client id '<id>'` when the alias will store one.
`Get-OPIMConfiguration` shows the stored value as written and `$null` for an alias that stores
none. A module older than this feature ignores the key, signs in with the built-in client for that
alias, and writes the file back without it whenever it changes the file.

**The stored keys (OPIM-10, A13, OPIM-22).** `DirectoryRoles` holds
`roleDefinitionId|directoryScopeId`, `EntraIDGroups` holds `groupId_accessId`, and `AzureRoles` the
eligibility schedule's `Name` -- or, for an active Azure role piped from `-Activated` (or an active
row of `-All`), `Name|ScopeId`: the eligibility it was activated from (the last segment of its
`LinkedRoleEligibilityScheduleId`, which ARM returned as a full ARM id at the role's own scope when
measured live on 2026-10-08, while Microsoft's reference sample shows a bare name; both are read)
and the instance's OWN `ScopeId`. A role can be activated at a narrower scope than its eligibility, and `pim` activates an
eligibility at the eligibility's own scope, so an eligible post matches an Azure entry only when the
entry equals its `Name` or its `-WithScope` key `Name|ScopeId`: an entry from a narrower activation
matches nothing and activates nothing, never the wider eligibility (SECURITY 4). The private
`ConvertTo-OPIMTenantMapKey` is the single owner of these formats and of how a stored entry is
read: `-InputObject` returns a post's key, `-InputObject -WithScope` an Azure eligibility's
`Name|ScopeId` (any other post's key unchanged), and `-Entry` an entry as the key to compare with,
where a directory entry without `|` -- the form 0.5.x wrote -- means the role at `/` only, never
every scope of the role, and a blank entry returns nothing and matches no post. Build or read a key
nowhere else: `Enable-OPIMMyRole` and `Disable-OPIMMyRole` read every configured entry of all three
lists through `-Entry` and every listed post through `-InputObject` (an Azure post with and without
`-WithScope`). `Install` and `Set` store each key once (`OrdinalIgnoreCase`, in the order first
piped), comparing by the `-WithScope` key, so an eligible Azure role and its activation at its own
scope are stored once; `Enable-OPIMMyRole` keeps only the eligible posts whose key is configured,
and `Disable-OPIMMyRole` reads each distinct directory key once, in the order configured, and
matches the active posts by key -- a group entry is matched the same way, entry by entry, and an
Azure entry selects the eligible schedules whose active instances it then finds by
`RoleDefinitionId` and `ScopeId`; keys compare `OrdinalIgnoreCase`. So a configured directory role
is activated and deactivated only at the scope its entry names, and an Azure role only at its
eligibility's scope.

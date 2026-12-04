function Resolve-OPIMSchedule {
    <#
    .SYNOPSIS
    Resolves a role or group name to exactly one PIM schedule, or refuses it.

    .DESCRIPTION
    Lists the user's eligible (or active, or both) posts for one pillar through Get-OPIMDirectoryRole,
    Get-OPIMEntraIDGroup or Get-OPIMAzureRole, and matches the name with Find-OPIMScheduleMatch:
    the old tab-completed form 'Name (id)' when its id is listed, otherwise the display name,
    case-insensitively and exactly, under -Scope and -AccessType (a group name means the
    membership unless -AccessType says otherwise).

    Outcomes:
    - one match: the post is returned. With -Status Both one eligible and one active post may both
      be returned, since they are different states of the same thing.
    - no match: the terminating EligibleRoleNotFound (ActiveRoleNotFound for -Status Active). For
      -Status Active the eligible list is read once more, and a name that still matches an eligible
      post (under the same -Scope and -AccessType) is reported as already deactivated -- unless an
      active post that those filters admit carries the label of that eligible post, in which case
      the role IS active under another key and the message names its active form instead. That
      read is best effort: if it fails, the hint is left out and the error is still
      ActiveRoleNotFound.
    - several: the terminating AmbiguousName, listing the candidates. The first match is never taken.

    A listing that fails is thrown as its own record, never reported as not found (OPIM-12).

    .PARAMETER Pillar
    Directory, Group or Azure.

    .PARAMETER Name
    A display name, or the old tab-completed form.

    .PARAMETER Status
    Eligible (default), Active, or Both.

    .PARAMETER Scope
    A directoryScopeId or administrative unit display name (Directory), or an ARM scope (Azure). A
    scope that ends in a slash, other than the root '/', is refused.

    .PARAMETER AccessType
    member or owner, for groups.

    .PARAMETER FilterParameter
    The filter parameters the calling command offers, so that an AmbiguousName message suggests
    only what the user can type.

    .PARAMETER Deactivatable
    With -Status Active, for the Disable- cmdlets: only the rows Test-OPIMSelfDeactivatable admits
    (the activations) are candidates. A name that matches only a permanent assignment is refused
    with ActiveRoleNotFound, whose message says it is assigned permanently. Without it, the active
    rows of one post -- one role at one scope, or one group and access type, held as an activation
    and permanently, or directly and through a group -- are one candidate, and all of them are
    returned, as the portal lists them.

    .EXAMPLE
    Resolve-OPIMSchedule -Pillar Azure -Name 'Reader' -Scope '/subscriptions/sub-001/resourceGroups/rg-one' -FilterParameter Scope

    Returns the Reader eligibility at that resource group.
    #>
    [CmdletBinding()]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(Mandatory)][ValidateSet('Directory', 'Group', 'Azure')][string]$Pillar,
        [Parameter(Mandatory)][string]$Name,
        [ValidateSet('Eligible', 'Active', 'Both')][string]$Status = 'Eligible',
        [ValidateNotNullOrEmpty()]
        [ValidateScript({ $_ -eq '/' -or -not $_.EndsWith('/') }, ErrorMessage = "The scope '{0}' ends with '/'. Give it without the trailing slash; only the root scope is written '/'.")]
        [string]$Scope,
        [ValidateSet('member', 'owner')][string]$AccessType,
        [string[]]$FilterParameter = @(),
        [switch]$Deactivatable
    )
    $Filters = @{}
    if ($PSBoundParameters.ContainsKey('Scope'))      { $Filters.Scope = $Scope }
    if ($PSBoundParameters.ContainsKey('AccessType')) { $Filters.AccessType = $AccessType }

    $ListParams = @{ ErrorAction = 'Stop' }
    if ($Status -eq 'Active')   { $ListParams.Activated = $true }
    elseif ($Status -eq 'Both') { $ListParams.All = $true }

    # OPIM-12: a listing that fails is thrown as itself; -ErrorAction Stop turns the error it writes
    # into one that ends it, and the rethrow keeps its id.
    try {
        $Items = @(switch ($Pillar) {
            'Directory' { Get-OPIMDirectoryRole @ListParams }
            'Group'     { Get-OPIMEntraIDGroup @ListParams }
            'Azure'     { Get-OPIMAzureRole @ListParams }
        })
    } catch {
        Remove-OPIMErrorRecord -Record $PSItem
        throw $PSItem
    }

    # -Deactivatable (the Disable- cmdlets): only an activation can be named. A permanent assignment
    # is kept aside, so a name that matches nothing else is reported as permanent, not as not found.
    $Permanent = @()
    if ($Deactivatable) {
        $Permanent = @($Items | Where-Object { -not (Test-OPIMSelfDeactivatable -InputObject $PSItem) })
        $Items = @($Items | Where-Object { Test-OPIMSelfDeactivatable -InputObject $PSItem })
    }

    $Found = @(Find-OPIMScheduleMatch -Pillar $Pillar -Name $Name -InputObject $Items @Filters)

    # An eligible post and an active post for the same name are two states, not two candidates. Within
    # the active state, rows of one post -- one role at one scope, or one group and access type -- are
    # one candidate too: the portal lists an activation and a permanent assignment of the same post
    # (held directly and through a group) as two rows, and a listing by name returns both. Eligible
    # rows are compared one by one as before, so an activation never names two eligibilities, and so are
    # the activations a Disable- cmdlet resolves among (-Deactivatable): it acts on exactly one.
    $PostKey = {
        param($Post)
        $StatusProperty = $Post.PSObject.Properties['Status']
        [string]$State = if ($StatusProperty) { $StatusProperty.Value } elseif ($Status -eq 'Active') { 'Active' } else { 'Eligible' }
        # A key of its own: the row is never one candidate with another.
        if ($State -ne 'Active' -or $Deactivatable) { return "$State|$([guid]::NewGuid())" }
        switch ($Pillar) {
            'Directory' { "Active|$($Post.roleDefinitionId)|$($Post.directoryScopeId)".ToLowerInvariant() }
            'Group'     { "Active|$($Post.groupId)|$($Post.accessId)".ToLowerInvariant() }
            'Azure'     { "Active|$($Post.RoleDefinitionId)|$($Post.ScopeId)".ToLowerInvariant() }
        }
    }
    $Ambiguous = if ($Status -eq 'Both') {
        @($Found | Group-Object -Property { [string]$PSItem.Status } | Where-Object {
                @($PSItem.Group | ForEach-Object { & $PostKey $PSItem } | Sort-Object -Unique).Count -gt 1
            }).Count -gt 0
    } else {
        @($Found | ForEach-Object { & $PostKey $PSItem } | Sort-Object -Unique).Count -gt 1
    }
    if ($Ambiguous) {
        $PSCmdlet.ThrowTerminatingError((New-OPIMScheduleNameError -ErrorId AmbiguousName -Pillar $Pillar `
            -Name $Name -Status $Status -Candidate $Found -FilterParameter $FilterParameter))
    }
    if ($Found.Count -gt 0) {
        # One output per post. PSUseOutputTypeCorrectly reads a returned array as an object[] output.
        foreach ($Post in $Found) { $Post }
        return
    }

    $Hint = @{}
    if ($Deactivatable -and @(Find-OPIMScheduleMatch -Pillar $Pillar -Name $Name -InputObject $Permanent @Filters).Count -gt 0) {
        # The name is held, but only permanently: never deactivated, and never called inactive.
        $Hint.PermanentOnly = $true
    }
    if ($Pillar -eq 'Group') {
        $Asked = if ($Filters.ContainsKey('AccessType')) { $AccessType } else { 'member' }
        $Other = if ($Asked -eq 'member') { 'owner' } else { 'member' }
        if (@(Find-OPIMScheduleMatch -Pillar Group -Name $Name -InputObject $Items -AccessType $Other).Count -gt 0) {
            $Hint.OtherAccessType = $Other
        }
    } elseif ($Filters.ContainsKey('Scope')) {
        $Elsewhere = @(Find-OPIMScheduleMatch -Pillar $Pillar -Name $Name -InputObject $Items)
        if ($Elsewhere.Count -gt 0) { $Hint.OtherScope = $Elsewhere }
    }
    if ($Status -eq 'Active' -and -not $Hint.PermanentOnly) {
        # OPIM-40: an active name that is not active may still be eligible -- then it is already
        # deactivated. The hint is best effort: the active list WAS read, and a failed read of the
        # eligible list only leaves the hint out.
        $EligibleParams = @{ ErrorAction = 'Stop' }
        try {
            $Eligible = @(switch ($Pillar) {
                'Directory' { Get-OPIMDirectoryRole @EligibleParams }
                'Group'     { Get-OPIMEntraIDGroup @EligibleParams }
                'Azure'     { Get-OPIMAzureRole @EligibleParams }
            })
        } catch {
            Remove-OPIMErrorRecord -Record $PSItem
            Write-Verbose "The eligible list could not be read for the hint: $($PSItem.FullyQualifiedErrorId)"
            $Eligible = @()
        }
        $StillEligible = @(Find-OPIMScheduleMatch -Pillar $Pillar -Name $Name -InputObject $Eligible @Filters)
        if ($StillEligible.Count -eq 0 -and $Name -match '^(.*\S)\s*\(([^()]+)\)\s*$') {
            # The old form of an active post ends in the instance key, which no eligible post carries;
            # its label in front of the key is the same. The explicit filters hold for it as for a key
            # that is listed: a post they exclude is not the one the user named.
            $Label = $Matches[1]
            $StillEligible = @($Eligible | Where-Object {
                $Post = $PSItem
                $Known = Get-OPIMScheduleName -Pillar $Pillar -InputObject $Post
                [string]::Equals($Known.Label, $Label, [System.StringComparison]::OrdinalIgnoreCase) -and
                    @(Find-OPIMScheduleMatch -Pillar $Pillar -Name $Known.OldForm -InputObject $Eligible @Filters) -contains $Post
            })
        }
        if ($StillEligible.Count -gt 0) {
            # An eligible post does not make the name deactivated: the name may carry the key of the
            # eligibility (what the 0.5.1 completers offered) or the stale instance key of a role that
            # IS active under the same label. So "already deactivated" is claimed only when no active
            # post that the explicit filters admit carries the label of an eligible match; otherwise
            # the message names the active form.
            $EligibleLabels = @($StillEligible | ForEach-Object {
                (Get-OPIMScheduleName -Pillar $Pillar -InputObject $PSItem).Label
            })
            $ActiveForm = @($Items | Where-Object {
                $Active = $PSItem
                $Known = Get-OPIMScheduleName -Pillar $Pillar -InputObject $Active
                $SameLabel = $false
                foreach ($EligibleLabel in $EligibleLabels) {
                    if ([string]::Equals($Known.Label, $EligibleLabel, [System.StringComparison]::OrdinalIgnoreCase)) { $SameLabel = $true }
                }
                $SameLabel -and @(Find-OPIMScheduleMatch -Pillar $Pillar -Name $Known.OldForm -InputObject $Items @Filters) -contains $Active
            })
            if ($ActiveForm.Count -gt 0) { $Hint.ActiveForm = $ActiveForm } else { $Hint.AlreadyInactive = $true }
        }
    }
    $NotFoundId = if ($Status -eq 'Active') { 'ActiveRoleNotFound' } else { 'EligibleRoleNotFound' }
    $PSCmdlet.ThrowTerminatingError((New-OPIMScheduleNameError -ErrorId $NotFoundId -Pillar $Pillar `
        -Name $Name -Status $Status @Hint))
}

function Get-OPIMDirectoryRole {
    <#
    .SYNOPSIS
    Get eligible or activated Azure AD PIM directory roles for the current user.
    .DESCRIPTION
    Retrieves eligible or active role assignment schedules for the current user via the Microsoft
    Graph API. Authentication is handled automatically on first use. Call Connect-OPIM to
    pre-authenticate or to specify a target tenant. Call Disconnect-OPIM to clear cached tokens.

    Without any switch: returns eligible (inactive) directory roles for the current user.
    With -Activated: returns every active role assignment, as the PIM portal's Active assignments tab
    lists it: your activations (State Activated) and your permanent assignments (State Assigned),
    held directly or through a group (Membership Direct or Group). A role-assignable group whose
    membership you activate makes you permanently assigned to the group's roles, and those are
    listed too. Only an activation can be deactivated: CanDeactivate is true for it and false for a
    permanent assignment, which the Disable- cmdlets leave as it is.
    With -All: returns BOTH eligible and active schedules for the current user; the active ones are
    every active assignment, as with -Activated.
    With -RoleName (the first positional argument): returns one role named by its display name, or by
    the tab-completed form, as its eligible and its active post.

    -All and -Activated are mutually exclusive.

    A role at an administrative unit is listed with the unit's display name; when the unit cannot be
    read, the role is still listed, with the unit's id in place of its name, and a warning reports the
    error.
    .EXAMPLE
    Get-OPIMDirectoryRole
    List all eligible (inactive) directory roles for yourself.
    .EXAMPLE
    Get-OPIMDirectoryRole 'Usage Summary Reports Reader'
    Retrieve a role by its display name: its eligible and its active post, if it has both. A name that
    matches the role at more than one scope is refused with AmbiguousName.
    .EXAMPLE
    Get-OPIMDirectoryRole -Activated
    List all currently activated directory roles for yourself.
    .EXAMPLE
    Get-OPIMDirectoryRole -All
    List both eligible and active directory roles for yourself.
    .EXAMPLE
    Get-OPIMDirectoryRole -Identity 'elig-001'
    Retrieve a single eligible role schedule by its schedule ID (the id property from output).
    .EXAMPLE
    Get-OPIMDirectoryRole -Filter "roleDefinitionId eq '62e90394-69f5-4237-9190-012177145e10'"
    Return both eligible and active roles matching an OData filter (dual-search).
    Common filter properties:
      roleDefinitionId eq '<guid>'  -- filter by role definition
      principalId eq '<guid>'       -- filter by a specific principal (requires elevated permissions)
    .EXAMPLE
    Get-OPIMDirectoryRole 'Global Administrator -> Directory (elig-001)'
    Retrieve a role by the tab-completed form, with its schedule id in parentheses (dual-search:
    returns eligible and/or active).
    .OUTPUTS
    PSCustomObject tagged as Omnicit.PIM.DirectoryEligibilitySchedule,
    Omnicit.PIM.DirectoryAssignmentScheduleInstance, or Omnicit.PIM.DirectoryCombinedSchedule
    (when -All, -Identity, -Filter, or -RoleName is used without -Activated).
    .PARAMETER All
    Return BOTH eligible and active role schedules for the current user in a single call.
    Objects are emitted with the Omnicit.PIM.DirectoryCombinedSchedule type for consistent
    table formatting with a Status column. Mutually exclusive with -Activated.
    .PARAMETER Activated
    Return the active role assignment schedule instances instead of the eligible (inactive) role
    eligibility schedules: activations and permanent assignments (assignment type Assigned), held
    directly or through a group. Each carries CanDeactivate, true only for an activation.
    Mutually exclusive with -All.
    .PARAMETER RoleName
    The display name of the directory role, or the tab-completed form the argument completer offers.
    Returns the eligible and the active post of that role (only the active instance with -Activated);
    several matches (the role at more than one scope) are refused with AmbiguousName, which lists them;
    give the tab-completed form of the one you mean, since this cmdlet has no -Scope. No match is
    EligibleRoleNotFound (ActiveRoleNotFound with -Activated). A display name is compared exactly,
    without regard to letter case. -Identity and -Filter are ignored when -RoleName is given.
    .PARAMETER Identity
    The schedule item ID used to retrieve a single specific role record by its unique identifier.
    The ID corresponds to the id property on objects returned by this cmdlet.
    When supplied, both eligible and active schedules are searched (dual-search) unless -Activated
    is also specified.
    .PARAMETER Filter
    An OData filter string appended to the Graph API request to narrow the result set.
    When specified without -Activated, both eligible and active are searched (dual-search).
    Common examples:
      -Filter "roleDefinitionId eq '<guid>'"
      -Filter "principalId eq '<guid>'"
    #>
    [Alias('Get-PIMADRole', 'Get-PIMRole')]
    [CmdletBinding(DefaultParameterSetName = 'Default')]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(ParameterSetName = 'All')][Switch]$All,
        [Parameter(ParameterSetName = 'Activated')][Switch]$Activated,
        [Parameter(Position = 0)]
        [ArgumentCompleter([DirectoryEligibleRoleCompleter])]
        [String]$RoleName,
        [String]$Identity,
        [String]$Filter
    )
    process {
        Initialize-OPIMAuth
        if ($RoleName) {
            # A name -- display name or the old tab-completed form -- resolves like on Enable and
            # Disable: one post per state, AmbiguousName for several, EligibleRoleNotFound for none.
            $ResolveParams = @{ Pillar = 'Directory'; ErrorAction = 'Stop' }
            $ResolveParams.Status = if ($Activated) { 'Active' } else { 'Both' }
            try {
                Resolve-OPIMSchedule -Name $RoleName @ResolveParams
            } catch {
                Remove-OPIMErrorRecord -Record $PSItem
                $PSCmdlet.WriteError($PSItem)
            }
            return
        }

        [string]$UserFilter = "/filterByCurrentUser(on='principal')"

        if ($Identity) {
            $OdataFilter = "id eq '$Identity'"
        } elseif ($Filter) {
            $OdataFilter = $Filter
        } else {
            $OdataFilter = [String]::Empty
        }

        [string]$ObjectFilter = if ($OdataFilter) {
            "&`$filter=$OdataFilter"
        } else {
            [String]::Empty
        }

        $Expand = '?$expand=principal,roledefinition'

        # Dual mode: -All, or a specific filter was given and -Activated was not explicitly requested
        [bool]$IsDual = $All -or (-not $Activated -and $OdataFilter)

        if ($IsDual) {
            # Return both eligible and active with DirectoryCombinedSchedule type for consistent formatting
            foreach ($TypeConfig in @(
                @{ Type = 'roleEligibilitySchedules';        TypeName = 'Omnicit.PIM.DirectoryEligibilitySchedule';        Status = 'Eligible' }
                @{ Type = 'roleAssignmentScheduleInstances'; TypeName = 'Omnicit.PIM.DirectoryAssignmentScheduleInstance'; Status = 'Active'   }
            )) {
                [string]$RequestUri = "v1.0/roleManagement/directory/$($TypeConfig.Type)${UserFilter}${Expand}${ObjectFilter}"
                try {
                    $Items = Invoke-OPIMGraphRequest -Uri $RequestUri -All |
                        Select-Object -ExpandProperty Value
                } catch {
                    Remove-OPIMErrorRecord -Record $PSItem
                    $PSCmdlet.WriteError($PSItem)
                    continue
                }
                foreach ($Item in $Items) {
                    if ($Item.directoryScopeId -eq '/') {
                        $Item['directoryScope'] = @{ id = '/' }
                    } else {
                        try {
                            $Item['directoryScope'] = Invoke-OPIMGraphRequest -Method Get -Uri "v1.0/directory$($Item.directoryScopeId)"
                        } catch {
                            Remove-OPIMErrorRecord -Record $PSItem
                            # OPIM-19: a scope that cannot be read never ends the listing. The post keeps
                            # its scope id as the scope's name, and the error is reported as itself.
                            $Item['directoryScope'] = @{ id = $Item.directoryScopeId; displayName = $Item.directoryScopeId }
                            Write-Warning "The scope '$($Item.directoryScopeId)' of the role '$($Item.roleDefinition.displayName)' could not be read, so the role is listed with its scope id in place of the scope's name: $($PSItem.Exception.Message) (error id $($PSItem.FullyQualifiedErrorId))"
                        }
                    }
                    $Obj = [PSCustomObject]$Item
                    $Obj | Add-Member -NotePropertyName Status -NotePropertyValue $TypeConfig.Status -Force
                    if ($TypeConfig.Status -eq 'Active') {
                        # Every active row is listed, as the portal's Active assignments tab lists it:
                        # activations and permanent assignments, direct and through a group. Only an
                        # activation is the user's to deactivate (Test-OPIMSelfDeactivatable).
                        $Obj | Add-Member -NotePropertyName CanDeactivate -NotePropertyValue (Test-OPIMSelfDeactivatable -InputObject $Obj) -Force
                    }
                    $Obj.PSObject.TypeNames.Insert(0, $TypeConfig.TypeName)
                    $Obj.PSObject.TypeNames.Insert(0, 'Omnicit.PIM.DirectoryCombinedSchedule')
                    $Obj
                }
            }
            return
        }

        [string]$Type = if ($Activated) {
            'roleAssignmentScheduleInstances'
        } else {
            'roleEligibilitySchedules'
        }

        $RequestUri = "v1.0/roleManagement/directory/${Type}${UserFilter}${Expand}${ObjectFilter}"

        try {
            $Items = Invoke-OPIMGraphRequest -Uri $RequestUri -All |
                Select-Object -ExpandProperty Value
        } catch {
            Remove-OPIMErrorRecord -Record $PSItem
            $PSCmdlet.WriteError($PSItem)
            return
        }

        $TypeName = if ($Activated) {
            'Omnicit.PIM.DirectoryAssignmentScheduleInstance'
        } else {
            'Omnicit.PIM.DirectoryEligibilitySchedule'
        }

        foreach ($Item in $Items) {
            # Rehydrate directoryScope -- v1.0 API does not support $expand for directoryScopeId
            # Ref: https://github.com/microsoftgraph/microsoft-graph-docs/issues/16936
            if ($Item.directoryScopeId -eq '/') {
                $Item['directoryScope'] = @{ id = '/' }
            } else {
                try {
                    $Item['directoryScope'] = Invoke-OPIMGraphRequest -Method Get -Uri "v1.0/directory$($Item.directoryScopeId)"
                } catch {
                    Remove-OPIMErrorRecord -Record $PSItem
                    # OPIM-19: a scope that cannot be read never ends the listing. The post keeps
                    # its scope id as the scope's name, and the error is reported as itself.
                    $Item['directoryScope'] = @{ id = $Item.directoryScopeId; displayName = $Item.directoryScopeId }
                    Write-Warning "The scope '$($Item.directoryScopeId)' of the role '$($Item.roleDefinition.displayName)' could not be read, so the role is listed with its scope id in place of the scope's name: $($PSItem.Exception.Message) (error id $($PSItem.FullyQualifiedErrorId))"
                }
            }
            # Cast to PSCustomObject so custom Format views are used instead of the
            # built-in hashtable Key/Value formatter.
            $Obj = [PSCustomObject]$Item
            if ($Activated) {
                # Every active row is listed, as the portal lists it; only an activation is the user's
                # to deactivate (Test-OPIMSelfDeactivatable).
                $Obj | Add-Member -NotePropertyName CanDeactivate -NotePropertyValue (Test-OPIMSelfDeactivatable -InputObject $Obj) -Force
            }
            $Obj.PSObject.TypeNames.Insert(0, $TypeName)
            $Obj
        }
    }
}

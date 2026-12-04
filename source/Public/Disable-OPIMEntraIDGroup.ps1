function Disable-OPIMEntraIDGroup {
    <#
    .SYNOPSIS
    Deactivate an active PIM group membership or ownership.
    .DESCRIPTION
    Submits a selfDeactivate request for an active PIM for Groups assignment.
    The group is named by its display name, or by the form tab completion offers for the GroupName
    parameter for your currently active group assignments. A display name means the membership: add
    -AccessType Owner for the ownership. Two groups with the same display name are refused with
    AmbiguousName and nothing is deactivated. A name that matches no active assignment is written as
    a (non-terminating) ActiveRoleNotFound error; when the assignment is eligible but not active, the
    message says it is already deactivated. A deactivation that Graph refuses with the error
    RoleAssignmentDoesNotExist (as it does when the assignment was deactivated moments ago and the
    list of active assignments still shows it, for about 30 seconds) is written as ActiveRoleNotFound
    too, as when the list has caught up. Any other refusal, BadRequest included, is written as itself.
    The request is reported by the status Graph gives it: a deactivation that does not end Revoked
    is written as an ActivationRequestFailed error, and one that waits for approval or is still
    being processed is returned with a warning.
    .EXAMPLE
    Get-OPIMEntraIDGroup -Activated | Disable-OPIMEntraIDGroup
    Deactivate all currently active PIM group assignments.
    .EXAMPLE
    Disable-OPIMEntraIDGroup 'Finance Team'
    Deactivates the membership of the group by its display name.
    .EXAMPLE
    Disable-OPIMEntraIDGroup 'Finance Team' -AccessType Owner
    Deactivates the ownership of the group. Without -AccessType a group name means the membership.
    .EXAMPLE
    Disable-OPIMEntraIDGroup <tab>
    Tab complete active PIM group assignments. A name that is unique is offered bare.
    .OUTPUTS
    PSCustomObject (tagged as Omnicit.PIM.GroupAssignmentScheduleRequest): the deactivation request,
    with the status Graph gave it.
    .PARAMETER Group
    Active PIM group assignment schedule instance object piped from Get-OPIMEntraIDGroup -Activated.
    .PARAMETER GroupName
    The display name of the active PIM group assignment to deactivate, or the tab-completed form the
    argument completer offers for your currently active group assignments. A display name means the
    membership unless -AccessType says otherwise, is compared exactly, without regard to letter
    case, and takes no wildcards. Several matches are refused with AmbiguousName.
    .PARAMETER Identity
    The schedule instance ID from Get-OPIMEntraIDGroup -Activated (the id property) to deactivate
    directly without a name. An id that matches more than one instance is refused with
    AmbiguousName. Mutually exclusive with -Group and -GroupName.
    .PARAMETER AccessType
    Member or Owner. A group display name means the membership unless -AccessType Owner is given;
    a group you hold only as owner is then written as ActiveRoleNotFound, and the message names
    -AccessType Owner. The tab-completed form names its access type itself and needs no -AccessType,
    but a form that -AccessType excludes is not found. Applies to a name, and cannot be combined
    with piped objects (-Group) or -Identity: piping objects in together with -AccessType selects
    the -GroupName parameter set, so an interactive host asks for -GroupName instead of failing to
    bind.
    When you are the group's only owner, PIM for Groups refuses to deactivate your ownership: the
    command writes the Graph error CannotDeleteLastAdminAssignment (non-terminating) and the ownership
    stays active. It does not end at its end time either. Adding a service principal as a direct
    owner of the group did not change this in testing. Activate an ownership only of a group that
    has another owner.
    #>
    [Alias('Disable-PIMGroup')]
    [CmdletBinding(SupportsShouldProcess, DefaultParameterSetName = 'GroupName')]
    [OutputType([PSCustomObject])]
    param(
        [Parameter(ParameterSetName = 'GroupObject', Mandatory, ValueFromPipeline)]
        $Group,
        [ArgumentCompleter([GroupActivatedCompleter])]
        [Parameter(ParameterSetName = 'GroupName', Mandatory, Position = 0)]
        [String]$GroupName,
        [Parameter(ParameterSetName = 'ByIdentity', Mandatory)]
        [String]$Identity,
        [Parameter(ParameterSetName = 'GroupName')]
        [ValidateSet('Member', 'Owner')]
        [string]$AccessType
    )
    process {
        Initialize-OPIMAuth
        if ($Identity) {
            try {
                $FoundByIdentity = @(Get-OPIMEntraIDGroup -Activated -Identity $Identity -ErrorAction Stop)
            } catch {
                # OPIM-12: the listing failed; report it as itself and stop for this identity.
                Remove-OPIMErrorRecord -Record $PSItem
                $PSCmdlet.WriteError($PSItem)
                return
            }
            if ($FoundByIdentity.Count -gt 1) {
                # Never the first of several: refuse with the candidates and act on none.
                $PSCmdlet.WriteError((New-OPIMScheduleNameError -ErrorId AmbiguousName -Pillar Group `
                    -Name $Identity -Status Active -Candidate $FoundByIdentity -Identity))
                return
            }
            $Group = $FoundByIdentity | Select-Object -First 1
            if (-not $Group) {
                Write-CmdletError `
                    -Message ([System.Exception]::new("No active PIM group assignment found with identity '$Identity'.")) `
                    -ErrorId 'IdentityNotFound' `
                    -Category ObjectNotFound `
                    -TargetObject $Identity `
                    -Cmdlet $PSCmdlet
                return
            }
        }
        if ($GroupName) {
            $ResolveParams = @{ Pillar = 'Group'; Status = 'Active'; Deactivatable = $true; FilterParameter = 'AccessType'; ErrorAction = 'Stop' }
            if ($PSBoundParameters.ContainsKey('AccessType')) { $ResolveParams.AccessType = $AccessType.ToLowerInvariant() }
            try {
                $Group = Resolve-OPIMSchedule -Name $GroupName @ResolveParams
            } catch {
                Remove-OPIMErrorRecord -Record $PSItem
                $PSCmdlet.WriteError($PSItem)
                return
            }
        }

        # Skip eligible-only schedules piped from Get-OPIMEntraIDGroup -All
        if ($Group.PSObject.TypeNames -contains 'Omnicit.PIM.GroupEligibilitySchedule') {
            Write-Verbose "Skipping eligible-only group assignment: $($Group.group.displayName) ($($Group.accessId))"
            return
        }
        # SECURITY 4: only an activation is deactivated. A permanent membership or ownership -- listed
        # by -Activated since the listings show what the portal shows -- is left as it is, named or
        # piped (Test-OPIMSelfDeactivatable).
        $Refusal = Get-OPIMDeactivationRefusal -InputObject $Group -Label (Get-OPIMScheduleName -Pillar Group -InputObject $Group).Label
        if ($Refusal) {
            $PSCmdlet.WriteWarning($Refusal)
            return
        }

        $Request = @{
            action      = 'selfDeactivate'
            accessId    = $Group.accessId
            groupId     = $Group.groupId
            principalId = $Group.principalId
        }

        $DisplayName = $Group.group.displayName
        if ($PSCmdlet.ShouldProcess(
                "$DisplayName ($($Group.accessId))",
                'Deactivate PIM Group'
            )) {
            $Response = try {
                Invoke-OPIMGraphRequest -Method POST -Uri 'v1.0/identityGovernance/privilegedAccess/group/assignmentScheduleRequests' -Body $Request
            } catch {
                Remove-OPIMErrorRecord -Record $PSItem
                $Err = $PSItem
                if (ConvertTo-ActiveDurationTooShortError -CaughtError $Err -ResourceType 'group' -Cmdlet $PSCmdlet) { return }
                if ($Err.FullyQualifiedErrorId.Split(',')[0] -eq 'RoleAssignmentDoesNotExist') {
                    # OPIM-50 (R-50a): Graph answers RoleAssignmentDoesNotExist when the assignment was
                    # deactivated moments ago and its active list still shows it (about 30 seconds). That is
                    # the outcome of a name that is no longer active: ActiveRoleNotFound. Only this code,
                    # measured live; BadRequest and every other refusal are written as themselves.
                    $Label = (Get-OPIMScheduleName -Pillar Group -InputObject $Group).Label
                    $PSCmdlet.WriteError((New-OPIMScheduleNameError -ErrorId ActiveRoleNotFound -Pillar Group `
                        -Name $Label -Status Active -JustDeactivated))
                    return
                }
                $PSCmdlet.WriteError($Err)
                return
            }

            if (-not $Response.group) { $Response['group'] = $Group.group }
            # Convert to PSCustomObject so custom Format views apply (hashtable uses Key/Value formatter).
            $Out = [PSCustomObject]$Response
            $Out.PSObject.TypeNames.Insert(0, 'Omnicit.PIM.GroupAssignmentScheduleRequest')
            $Label = (Get-OPIMScheduleName -Pillar Group -InputObject $Group).Label
            Write-OPIMRequestOutcome -Request $Out -Status $Out.status -Name $Label -Deactivate -Cmdlet $PSCmdlet
            return
        }
    }
}

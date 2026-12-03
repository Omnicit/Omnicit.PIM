function Test-OPIMSelfDeactivatable {
    <#
    .SYNOPSIS
    Returns whether the signed-in user can deactivate an active row themselves.

    .DESCRIPTION
    The single owner of the rule that decides which active assignment a deactivation may name;
    decide it nowhere else. Every command that acts on the active rows of Get-OPIMDirectoryRole,
    Get-OPIMEntraIDGroup or Get-OPIMAzureRole -- the Disable- cmdlets, Disable-OPIMMyRole, the
    already-active checks of the Enable- cmdlets -- filters them through this function, and the
    listings stamp its answer on every active row as CanDeactivate, which the argument completers
    read.

    A row is deactivatable when its assignment type is Activated (compared without regard to
    letter case: PIM for Groups writes 'activated'). Membership is no part of the rule: measured
    live on 2026-12-03, the user's own activation of an eligibility held through a group is
    memberType Group on its instance, and Microsoft Graph accepts its SelfDeactivate. A permanent
    assignment (Assigned), held directly or through a group, is never deactivatable by the user:
    it ends when an administrator removes it, or when the group membership that gives it ends.
    Deactivating one would be a deactivation the user did not ask for (SECURITY 4).

    The assignment type is read as the note assignmentType (Graph) or AssignmentType (Azure
    Resource Manager, as ConvertFrom-OPIMArmSchedule names it), or as a hashtable key. An
    eligibility has none and is not deactivatable. It calls nothing.

    .PARAMETER InputObject
    One row as a listing returns it, a hashtable, or $null.

    .EXAMPLE
    Get-OPIMDirectoryRole -Activated | Where-Object { Test-OPIMSelfDeactivatable -InputObject $PSItem }

    Returns the user's activations only, without the permanent assignments.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)][AllowNull()]$InputObject
    )
    if ($null -eq $InputObject) { return $false }
    [string]$AssignmentType = if ($InputObject -is [System.Collections.IDictionary]) {
        $InputObject['assignmentType']
    } else {
        $Property = $InputObject.PSObject.Properties['assignmentType']
        if ($Property) { $Property.Value }
    }
    [string]::Equals($AssignmentType, 'Activated', [System.StringComparison]::OrdinalIgnoreCase)
}

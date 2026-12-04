function Get-OPIMDeactivationRefusal {
    <#
    .SYNOPSIS
    Returns why an active row may not be deactivated, or nothing when it may.

    .DESCRIPTION
    The single owner of the text the Disable- cmdlets write when they leave a row as it is because
    Test-OPIMSelfDeactivatable refuses it. Returns $null for a row the user may deactivate; for any
    other row, one sentence naming the row by -Label and saying that no request was sent:

    - a permanent assignment (an assignment type other than Activated): it ends when its assignment,
      or the group membership that gives it, ends;
    - a row without an assignment type, which no listing returns: it cannot be shown to be an
      activation, so it is not deactivated.

    It calls nothing but Test-OPIMSelfDeactivatable.

    .PARAMETER InputObject
    One active row, as Get-OPIMDirectoryRole, Get-OPIMEntraIDGroup or Get-OPIMAzureRole -Activated
    returns it, or as it was piped.

    .PARAMETER Label
    The row's name for the message, as Get-OPIMScheduleName gives it.

    .EXAMPLE
    Get-OPIMDeactivationRefusal -InputObject $Row -Label 'Directory Readers -> Directory'

    Returns 'Directory Readers -> Directory is a permanent assignment (State Assigned), ...' for a
    permanent row, and nothing for an activation.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][AllowNull()]$InputObject,
        [Parameter(Mandatory)][AllowEmptyString()][string]$Label
    )
    if (Test-OPIMSelfDeactivatable -InputObject $InputObject) { return }
    $Property = if ($null -ne $InputObject) { $InputObject.PSObject.Properties['assignmentType'] }
    [string]$AssignmentType = if ($Property) { $Property.Value }
    if ([string]::IsNullOrWhiteSpace($AssignmentType)) {
        return "$Label carries no assignment type, so it cannot be shown to be an activation: it is left as it is and no request was sent. Pipe the rows of the listing's -Activated instead."
    }
    # PIM for Groups writes the type in lower case; the State column shows it capitalised.
    $State = $AssignmentType.Substring(0, 1).ToUpperInvariant() + $AssignmentType.Substring(1).ToLowerInvariant()
    "$Label is a permanent assignment (State $State), not an activation, so it is left as it is and no request was sent. It ends when its assignment, or the group membership that gives it, ends."
}

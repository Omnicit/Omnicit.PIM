function Get-OPIMGraphScopeSet {
    <#
    .SYNOPSIS
    Returns the delegated Microsoft Graph permission scopes a sign-in requests for an access mode.

    .DESCRIPTION
    The single owner of the delegated Microsoft Graph scope lists. Initialize-OPIMAuth reads the list
    for the session's access mode and client; never spell a scope list anywhere else.

    'Read' returns the read-only set: the four PIM schedule scopes at Read, AdministrativeUnit.Read.All
    (to name administrative unit scopes in the listings) and User.Read. It is the same with or without
    -OwnClient.

    'ReadWrite' returns the set an activation or a deactivation needs. With the built-in client,
    Microsoft Graph Command Line Tools, it is the set the module has always requested, including the
    two eligibility schedule scopes at ReadWrite: a tenant whose administrator consented exactly that
    set to Microsoft Graph Command Line Tools must not see a new consent prompt after an upgrade. With
    -OwnClient, an own app registration that is consented fresh, it is the narrower set: the
    eligibility schedules at Read, since the module only lists them, and the assignment schedules at
    ReadWrite, since the activation and deactivation requests are written there.

    The 'Read' set asks only for read permissions at first consent. It does not make the token
    read-only: Microsoft Entra ID can return write permissions consented earlier, so the guarantee that
    a read-only session writes nothing is the transports' access gate, not the token.

    .PARAMETER Access
    The access mode: 'Read' or 'ReadWrite'.

    .PARAMETER OwnClient
    The sign-in uses the caller's own app registration instead of Microsoft Graph Command Line Tools.
    It narrows the 'ReadWrite' set and leaves the 'Read' set as it is.

    .EXAMPLE
    Get-OPIMGraphScopeSet -Access ReadWrite

    Returns the scopes the built-in client requests for an activation or a deactivation.

    .EXAMPLE
    Get-OPIMGraphScopeSet -Access ReadWrite -OwnClient

    Returns the narrower scopes an own app registration requests for an activation or a deactivation.
    #>
    [CmdletBinding()]
    [OutputType([string[]])]
    param(
        [Parameter(Mandatory)]
        [ValidateSet('Read', 'ReadWrite')]
        [string]$Access,

        [switch]$OwnClient
    )

    if ($Access -eq 'ReadWrite') {
        if ($OwnClient) {
            return [string[]]@(
                'RoleEligibilitySchedule.Read.Directory'
                'RoleAssignmentSchedule.ReadWrite.Directory'
                'PrivilegedEligibilitySchedule.Read.AzureADGroup'
                'PrivilegedAssignmentSchedule.ReadWrite.AzureADGroup'
                'AdministrativeUnit.Read.All'
                'User.Read'
            )
        }
        return [string[]]@(
            'RoleEligibilitySchedule.ReadWrite.Directory'
            'RoleAssignmentSchedule.ReadWrite.Directory'
            'PrivilegedEligibilitySchedule.ReadWrite.AzureADGroup'
            'PrivilegedAssignmentSchedule.ReadWrite.AzureADGroup'
            'AdministrativeUnit.Read.All'
            'User.Read'
        )
    }

    [string[]]@(
        'RoleEligibilitySchedule.Read.Directory'
        'RoleAssignmentSchedule.Read.Directory'
        'PrivilegedEligibilitySchedule.Read.AzureADGroup'
        'PrivilegedAssignmentSchedule.Read.AzureADGroup'
        'AdministrativeUnit.Read.All'
        'User.Read'
    )
}

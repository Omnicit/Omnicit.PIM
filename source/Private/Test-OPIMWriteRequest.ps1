function Test-OPIMWriteRequest {
    <#
    .SYNOPSIS
    Tells whether a request the module is about to send changes something, so a read-only session must
    not send it.

    .DESCRIPTION
    The single owner of which Microsoft Graph and Azure Resource Manager requests are writes. Both
    transports ask it directly before they send -- Invoke-OPIMGraphRequest after its session and latch
    gates, Invoke-OPIMArmRequest after its latch read and before the ARM token is read -- and refuse a
    write on a session whose access mode is not exactly 'ReadWrite' with ReadOnlySession
    (New-OPIMReadOnlySessionError).

    The rule fails closed. A GET, in any letter case and with surrounding white space, is the only
    read: the module sends no read as a POST, so there is no list of read actions. Every other method
    -- POST, PUT, PATCH, DELETE, an unknown method, and an empty or null one -- is a write.

    The address does not change the answer. It is taken so both transports call the same interface as
    the EntraRBAC model this is ported from, where a read the service takes as a POST joins a list in
    this one function; a read like that would join here, never at a call site. The function never
    returns or writes the address.

    .PARAMETER Method
    The HTTP method of the request, in any letter case. An empty or null value counts as a write.

    .PARAMETER Uri
    The request's address as the transport holds it: a Graph path or address, or an Azure Resource
    Manager path, with or without a query string. It does not change the answer.

    .PARAMETER Transport
    Which transport the request goes through: Graph or Arm. Any other value is refused; neither
    changes the answer.

    .EXAMPLE
    Test-OPIMWriteRequest -Method GET -Uri 'v1.0/roleManagement/directory/roleEligibilitySchedules' -Transport Graph

    Returns $false: a GET reads.

    .EXAMPLE
    Test-OPIMWriteRequest -Method PUT -Uri '/providers/Microsoft.Authorization/roleAssignmentScheduleRequests/x?api-version=2020-10-01' -Transport Arm

    Returns $true.

    .OUTPUTS
    [bool]
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Uri',
        Justification = 'Part of the interface both transports call, ported from EntraRBAC, where a read the service takes as a POST is judged by its path; this module sends no such read, so the answer does not depend on the address.')]
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSReviewUnusedParameter', 'Transport',
        Justification = 'Part of the interface both transports call, ported from EntraRBAC, where it selects the read POST actions of each service; this module has none, so GET is the only read on both.')]
    [CmdletBinding()]
    [OutputType([bool])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [AllowNull()]
        [string]$Method,

        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [AllowNull()]
        [string]$Uri,

        [Parameter(Mandatory)]
        [ValidateSet('Graph', 'Arm')]
        [string]$Transport
    )

    # A [string] parameter turns $null into '', so Trim() is safe here.
    return (-not [string]::Equals($Method.Trim(), 'GET', [System.StringComparison]::OrdinalIgnoreCase))
}

function New-OPIMReadOnlySessionError {
    <#
    .SYNOPSIS
    Builds the ReadOnlySession error record.

    .DESCRIPTION
    The single owner of the ReadOnlySession id and message. Both transports raise it, terminating,
    when a request that Test-OPIMWriteRequest calls a write is about to be sent on a session whose
    access mode is not exactly 'ReadWrite' -- a session signed in read-only, a state without an access
    mode, or no state at all -- so nothing is sent. Invoke-OPIMGraphRequest raises it after its
    session and latch gates, before each of its three requests; Invoke-OPIMArmRequest after its latch
    read and before the ARM token is read, before every request it sends. A public cmdlet catches the
    record and writes it as itself, a non-terminating error, and goes on to its next item.

    The record names the method and tells the operator how to get a session that may write. It
    carries no token, no body, no address and no query string: the method is the only value in the
    text, and the record's target.

    .PARAMETER Method
    The HTTP method of the refused request (for example POST). It is written trimmed and in upper
    case into the message and becomes the record's target object; an empty or null method is written
    as 'unknown'.

    .EXAMPLE
    throw (New-OPIMReadOnlySessionError -Method 'POST')

    Refuses a POST request on a read-only session.

    .OUTPUTS
    [System.Management.Automation.ErrorRecord]
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Pure in-memory error-record builder; returns an ErrorRecord and performs no state change, so ShouldProcess does not apply.')]
    [CmdletBinding()]
    [OutputType([System.Management.Automation.ErrorRecord])]
    param(
        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [AllowNull()]
        [string]$Method
    )

    # The method is an argument of -f, never part of the format string, so it is written as passed.
    [string]$Shown = ([string]$Method).Trim().ToUpperInvariant()
    if ([string]::IsNullOrEmpty($Shown)) { $Shown = 'unknown' }
    [string]$Message = ('The session was signed in read-only, so the module does not send this {0} request. ' +
        'Run Connect-OPIM to sign in with write permissions.') -f $Shown
    [System.Management.Automation.ErrorRecord]::new(
        [System.Exception]::new($Message),
        'ReadOnlySession',
        [System.Management.Automation.ErrorCategory]::PermissionDenied,
        $Shown)
}

function Get-OPIMTenantMapClientId {
    <#
    .SYNOPSIS
    Reads the client id a tenant alias stores in the tenant map, or refuses one that is not a GUID.

    .DESCRIPTION
    Single owner of how a tenant map entry names its own client id. The tenant map can remember, in
    an optional ClientId key, the application (client) id of an app registration that an alias signs
    in with, so that Connect-OPIM, Enable-OPIMMyRole (pim) and Disable-OPIMMyRole (unpim) sign in
    to Microsoft Graph with that app instead of the default client. This helper reads that key and
    returns the client id as a GUID in its lower-case 'D' form
    (00000000-0000-0000-0000-000000000000), whatever form and letter case the file holds. It makes
    no Graph or ARM call and reads and writes no module state.

    An entry names no client id, and the answer is $null, when it is in the old string form
    ('alias' = 'tenant id'), when it is $null, when it is a table without a ClientId key, or when
    the key is empty or only white space. Such an alias signs in with the default client, as it
    always has.

    A value that is not a GUID is never ignored: a sign-in with the default client in its place
    would ask for other permissions than the app the alias names. The helper throws a terminating
    error through $PSCmdlet.ThrowTerminatingError instead, in the category InvalidArgument with the
    alias as its target and NO error id, as the module's other validation errors that name no id. A
    caller that catches it writes it with its own $PSCmdlet.WriteError, and the record then reads as
    the caller's command in its FullyQualifiedErrorId, such as Connect-OPIM. The message names the
    alias, the file and the value, says that nothing was signed in, and shows the
    Set-OPIMConfiguration command that stores a client id or removes it.

    .PARAMETER Entry
    The tenant map value of the alias, as Import-PowerShellDataFile returned it: a table (a
    dictionary) in the current form, or a string in the old form. $null is allowed and names no
    client id.

    .PARAMETER TenantAlias
    The alias the entry belongs to. It is the target of the error and named in its message.

    .PARAMETER TenantMapPath
    The path of the tenant map file, named in the message of the error. Optional; without it the
    message says 'the tenant map' instead of a path.

    .EXAMPLE
    $ClientId = Get-OPIMTenantMapClientId -Entry $Map['contoso'] -TenantAlias 'contoso' -TenantMapPath $TenantMapPath

    Returns '11111111-2222-3333-4444-555555555555' for an entry that stores
    ClientId = '11111111-2222-3333-4444-555555555555' in any letter case, $null for an entry that
    stores none, and throws the terminating error for an entry that stores ClientId = 'abc'.
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)]
        [AllowNull()]
        [object]$Entry,

        [Parameter(Mandatory)]
        [string]$TenantAlias,

        [string]$TenantMapPath
    )

    # No client id stored: the old string form, $null, or a table without a usable ClientId key.
    if ($Entry -isnot [System.Collections.IDictionary]) { return $null }
    [string]$Stored = [string]$Entry['ClientId']
    if ([string]::IsNullOrWhiteSpace($Stored)) { return $null }

    # The canonical form is the lower-case 'D' form, the one the sign-in compares client ids in.
    $Parsed = [guid]::Empty
    if ([guid]::TryParse($Stored, [ref]$Parsed)) {
        return $Parsed.ToString('D')
    }

    $Where = if ($TenantMapPath) { "'$TenantMapPath'" } else { 'the tenant map' }
    # The suggested command is meant to be pasted, so the alias is a single-quoted string of its own,
    # with every kind of single quote in it doubled; an alias with a space or an apostrophe then still
    # runs as written.
    $QuotedAlias = "'" + [System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent($TenantAlias) + "'"
    $Message = "Tenant alias '$TenantAlias' in $Where names the client id '$Stored', which is not a GUID, " +
        'so nothing was signed in. Store the application (client) id of the app registration, for example with ' +
        "Set-OPIMConfiguration -TenantAlias $QuotedAlias -ClientId '00000000-0000-0000-0000-000000000000', or remove it with -ClientId ''."
    $Record = [System.Management.Automation.ErrorRecord]::new(
        [System.ArgumentException]::new($Message),
        $null,
        [System.Management.Automation.ErrorCategory]::InvalidArgument,
        $TenantAlias
    )
    $PSCmdlet.ThrowTerminatingError($Record)
}

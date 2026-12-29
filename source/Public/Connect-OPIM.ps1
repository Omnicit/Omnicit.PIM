function Connect-OPIM {
    <#
    .SYNOPSIS
    Authenticate to Microsoft Graph (and optionally Azure) for Omnicit.PIM.

    .DESCRIPTION
    Pre-authenticates the session before running Get-/Enable-/Disable-OPIM* cmdlets.
    All PIM cmdlets sign in automatically on first use, so running Connect-OPIM explicitly
    is optional -- use it when you want to control when the sign-in prompt appears.

    One Microsoft Graph sign-in covers directory roles and Entra ID groups. Microsoft Graph and
    Azure both sign in through AzAuth's Get-AzToken, in the system browser, which works the same on
    Windows, macOS and Linux, or, with -DeviceCode, with a device code for a machine without a
    browser; WAM is never used. Azure RBAC signs in separately, for the tenant of the Graph session:
    with -IncludeARM here, or when an Azure role cmdlet first needs it. It opens its own browser
    window or, in device code mode, shows its own code. Its token must be issued for the tenant and
    the account of the Graph sign-in (TenantMismatch, AccountMismatch otherwise), and Omnicit.PIM
    sends every Azure request itself with it: no Az context and no subscription choice are involved.

    The session state is cached in memory. Subsequent calls are idempotent: while the token for the
    same tenant and cloud has more than 5 minutes left, no sign-in prompt is shown. A token closer
    to its expiry, or one that Microsoft Graph rejects, is replaced by a new sign-in: a browser
    window, or a new device code. A token that Azure rejects signs in to both again, Microsoft Graph
    and Azure: two windows, or two codes. A browser session near its expiry is first renewed without
    a prompt where AzAuth (2.11.0 and later) can answer from the sign-in it already holds, for the
    same account and tenant only; otherwise the browser opens once. That is read from AzAuth's
    source, not yet measured, and means fewer prompts, not none: a session that signs in to both
    Microsoft Graph and Azure still prompts for each renewal.

    A new sign-in that continues the session -- a renewal, a sign-in after a rejected token or an
    ACRS step-up -- answered by another account than the one the session signed in with is refused
    with AccountMismatch: the token is not used and the session stays the account it was. Run
    Disconnect-OPIM first to sign in as another account. In a PowerShell started with
    pwsh -NonInteractive a sign-in in the system browser is refused with InteractiveSignInUnavailable
    before any token is requested; use -DeviceCode there.

    Disconnect-OPIM clears the module's tokens, the Azure Resource Manager token included, and
    disconnects the Microsoft Graph session; AzAuth keeps its own sign-in, for Microsoft Graph and
    for Azure, in the PowerShell process until the module's next sign-in rebuilds it or the process
    ends.

    Connect-OPIM always names the access mode: read-only with -ReadOnly, else read-write. A call in
    another mode than the session's, or with another client id, is a new sign-in. A verbose line
    names the mode and whether an own client id or the built-in Microsoft Graph Command Line Tools
    application signs in; it never shows a token or the client id itself.

    .EXAMPLE
    Connect-OPIM -TenantId 'contoso.onmicrosoft.com'
    Sign in to Microsoft Graph for the Contoso tenant and cache the token (directory roles and
    Entra ID groups).

    .EXAMPLE
    Connect-OPIM -TenantAlias corp
    Resolve the 'corp' alias from TenantMap.psd1 and authenticate.

    .EXAMPLE
    Connect-OPIM -TenantAlias corp -Environment China
    Sign in to the tenant of the 'corp' alias in the China cloud, whatever cloud the alias stores.

    .EXAMPLE
    Connect-OPIM -TenantAlias corp -IncludeARM
    Authenticate and also sign in to Azure Resource Manager, for the Azure role cmdlets.

    .EXAMPLE
    Connect-OPIM -TenantId 'contoso.onmicrosoft.com' -DeviceCode -IncludeARM
    Sign in with device codes instead of the system browser, for example in a remote session. The
    command shows a code and the address to open; open the address on any device and enter the
    code. With -IncludeARM, Azure shows a second code.

    .EXAMPLE
    Connect-OPIM -TenantId 'contoso.onmicrosoft.us' -Environment USGov
    Sign in to the Contoso tenant in the US Government (GCC High) cloud, where the initial domain of
    a tenant ends in .onmicrosoft.us. Later commands for that tenant keep the cloud until
    Disconnect-OPIM, a call for another tenant, or a call that names another cloud.

    .EXAMPLE
    Connect-OPIM -TenantAlias corp -ReadOnly
    Sign in read-only to the tenant of the 'corp' alias. Get-OPIMDirectoryRole and the other Get-
    cmdlets list as usual, and an Enable- or Disable- cmdlet for one role or group is refused with
    ReadOnlySession. pim and unpim sign in again read-write, except with -WhatIf, which keeps the
    session read-only.

    .EXAMPLE
    Connect-OPIM -TenantId 'contoso.onmicrosoft.com' -ClientId '00000000-0000-0000-0000-000000000000'
    Sign in to Microsoft Graph with the app registration whose application (client) ID is given,
    instead of the built-in Microsoft Graph Command Line Tools application. Add -ReadOnly to ask
    that app for the read permissions only.

    .PARAMETER TenantAlias
    Short alias for the target tenant, resolved from the TenantMap.psd1 managed by
    Install-OPIMConfiguration. Mutually exclusive with -TenantId.

    .PARAMETER TenantId
    The Entra ID tenant GUID or verified domain name, e.g. 'contoso.onmicrosoft.com'.
    Mutually exclusive with -TenantAlias.

    .PARAMETER IncludeARM
    Also sign in to Azure Resource Manager, through AzAuth's Get-AzToken, for the tenant and the
    account of the Microsoft Graph session. The session's Azure token is reused when it was issued
    for that tenant and the same account and has more than 5 minutes left. Optional: without it,
    Get-/Enable-/Disable-OPIMAzureRole sign in to Azure on first use; use it to have the Azure
    prompt appear now.

    .PARAMETER TenantMapPath
    Path to TenantMap.psd1. Defaults to .config/Omnicit.PIM/TenantMap.psd1 under your home
    folder ($HOME; on Windows the same file as before, under $env:USERPROFILE).

    .PARAMETER DeviceCode
    Sign in with a device code instead of the system browser, for a machine without one, such as a
    cloud PC. AzAuth hands over the sign-in message, with the code and the address, as a warning;
    Omnicit.PIM writes it on the Information stream instead, with the tag OPIMDeviceCode, so it
    shows whatever the information preference is and even where warnings are silenced. With
    -IncludeARM, Azure shows a second code the same way. A script reads both as they arrive by
    merging the Information stream into a pipeline that only shows them, for example 6>&1 |
    ForEach-Object { Write-Host $PSItem.ToString() }. The sign-in waits while the pipeline handles a
    message, so run the rest of the script after the command has returned. Capturing the output in a
    variable shows nothing until the flow ends (up to 15 minutes). The mode is remembered until
    Disconnect-OPIM, and each new sign-in shows a new code: a renewal of a token near its expiry, a
    sign-in after a token was rejected and an ACRS step-up included. With an own -ClientId the
    device code works only for a multitenant app; see Get-Help Connect-OPIM -Parameter ClientId.

    .PARAMETER Environment
    The cloud to sign in to: 'Global', 'USGov' (US Government, GCC High), 'USGovDoD' (US Government,
    DoD) or 'China', in any letter case. Microsoft 365 GCC is a commercial-cloud tenant and is
    'Global'. The cloud follows the tenant: without -Environment, a call for the tenant the session
    is signed in to keeps the session's cloud, and any other tenant is 'Global'. Naming a cloud other
    than the session's signs in again, also for the same tenant. The session keeps its cloud for
    that tenant until Disconnect-OPIM, a call for another tenant, or a call that names another cloud.

    A tenant alias (-TenantAlias) signs in to the cloud it stores in the tenant map (see
    Install-OPIMConfiguration -Environment and Set-OPIMConfiguration -Environment), and to 'Global'
    when it stores none, whatever cloud the session is in. -Environment overrides the cloud of the
    alias. A cloud stored in the file that Omnicit.PIM does not know is refused with an error
    before anything is signed in, unless -Environment names the cloud.

    .PARAMETER ReadOnly
    Sign in read-only: Microsoft Graph is asked for the read permissions of the eligibility and
    assignment schedules instead of the write permissions, and the session refuses every request
    that would change anything. The Get- cmdlets list as usual; an Enable- or Disable- cmdlet for one
    directory role, group or Azure role is refused with the error ReadOnlySession and sends nothing.
    -WhatIf still shows what would be done. The read set narrows what is asked for at the first
    consent, not the token: Entra can return permissions that were consented earlier, so the
    module's own refusal of writes is the guarantee, not the token.

    Without -ReadOnly, Connect-OPIM signs in read-write, so it returns a read-only session to
    read-write. The other cmdlets keep the session's mode, except pim (Enable-OPIMMyRole) and unpim
    (Disable-OPIMMyRole), which sign in again read-write; -WhatIf keeps a read-only session
    read-only, so pim -WhatIf and unpim -WhatIf sign in read-only there. With the built-in
    Microsoft Graph Command Line Tools application, -ReadOnly may still need an administrator's
    consent to the read permissions in a tenant where only the write permissions were consented;
    see the README.

    .PARAMETER ClientId
    The application (client) ID of your own app registration to sign in to Microsoft Graph with,
    instead of the built-in Microsoft Graph Command Line Tools application. A GUID; any other value is
    refused with an error, and nothing is signed in. A value that is empty or only white space names
    no client id, as if -ClientId were not given. It wins over a client id the tenant alias stores
    (Install-OPIMConfiguration -ClientId, Set-OPIMConfiguration -ClientId). Without it, a tenant alias
    signs in with the client id it stores, if any; otherwise a call for the session's tenant keeps the
    session's client, and any other call uses the built-in application. Another client id than the
    session's is a new sign-in. An own client id needs a tenant (-TenantId, -TenantAlias or a signed-in
    session). Azure Resource Manager always signs in with AzAuth's own client. With -DeviceCode the
    app must accept accounts in any organizational directory (multitenant): AzAuth asks for the
    device code without naming the tenant, so for a single-tenant app the sign-in waits until you
    press Ctrl+C, and Omnicit.PIM writes a warning before it asks. Sign in without -DeviceCode to use
    a single-tenant app.
    #>
    [Alias('Connect-PIM')]
    [CmdletBinding(DefaultParameterSetName = 'ByTenantId')]
    [OutputType([void])]
    param(
        [Parameter(ParameterSetName = 'ByAlias', Mandatory)]
        [string]$TenantAlias,

        [Parameter(ParameterSetName = 'ByTenantId')]
        [string]$TenantId,

        [switch]$IncludeARM,

        [string]$TenantMapPath = (Join-Path $HOME '.config/Omnicit.PIM/TenantMap.psd1'),

        [switch]$DeviceCode,

        [ValidateSet('Global', 'USGov', 'USGovDoD', 'China')]
        [string]$Environment,

        [switch]$ReadOnly,

        [string]$ClientId
    )

    # -- Validate -ClientId -------------------------------------------------------
    # SEC: an own client id is never ignored or guessed at. A value that is not a GUID is refused
    # before the tenant map is read or anything is signed in, as an InvalidArgument with no error id,
    # like Initialize-OPIMAuth's own refusal -- but non-terminating, since a public function never
    # throws. A GUID is passed on in its canonical form ('D', lower case). A value that is empty or
    # only white space names none, as in Initialize-OPIMAuth and the *-OPIMConfiguration cmdlets.
    [string]$RequestedClientId = ''
    if (-not [string]::IsNullOrWhiteSpace($ClientId)) {
        $ParsedClientId = [guid]::Empty
        if (-not [guid]::TryParse($ClientId, [ref]$ParsedClientId)) {
            Write-CmdletError `
                -Message ([System.ArgumentException]::new(
                    "The client id '$ClientId' is not a GUID. -ClientId takes the application (client) ID of an app " +
                    'registration, for example 00000000-0000-0000-0000-000000000000. Nothing was signed in.')) `
                -Category InvalidArgument `
                -TargetObject $ClientId `
                -Cmdlet $PSCmdlet
            return
        }
        $RequestedClientId = $ParsedClientId.ToString('D')
    }

    # -- Resolve TenantAlias -> TenantId ----------------------------------------
    $AliasEnvironment = $null
    $AliasClientId = $null
    if ($TenantAlias) {
        if (-not (Test-Path $TenantMapPath)) {
            Write-CmdletError `
                -Message ([System.Exception]::new(
                    "TenantMap file not found at '$TenantMapPath'. " +
                    'Run: Install-OPIMConfiguration -TenantAlias <alias> -TenantId <guid>')) `
                -ErrorId 'TenantMapNotFound' `
                -Category ObjectNotFound `
                -TargetObject $TenantMapPath `
                -Cmdlet $PSCmdlet
            return
        }
        $Map    = Import-PowerShellDataFile $TenantMapPath
        $Config = $Map[$TenantAlias]
        if (-not $Config) {
            $Available = ($Map.Keys | Sort-Object) -join ', '
            Write-CmdletError `
                -Message ([System.Exception]::new(
                    "Tenant alias '$TenantAlias' not found in '$TenantMapPath'. Available aliases: $Available")) `
                -ErrorId 'TenantAliasNotFound' `
                -Category ObjectNotFound `
                -TargetObject $TenantAlias `
                -Cmdlet $PSCmdlet
            return
        }
        $TenantId = if ($Config -is [hashtable]) { $Config.TenantId } else { [string]$Config }

        # A12: a tenant alias signs in to the cloud it stores, unless -Environment names one, and with
        # the client id it stores, unless -ClientId names one. An unknown stored cloud and a stored
        # client id that is not a GUID are refused before anything is signed in.
        try {
            if (-not $Environment) {
                $AliasEnvironment = Get-OPIMTenantMapEnvironment -Entry $Config -TenantAlias $TenantAlias -TenantMapPath $TenantMapPath -ErrorAction Stop
            }
            if (-not $RequestedClientId) {
                $AliasClientId = Get-OPIMTenantMapClientId -Entry $Config -TenantAlias $TenantAlias -TenantMapPath $TenantMapPath -ErrorAction Stop
            }
        } catch {
            Remove-OPIMErrorRecord -Record $PSItem
            $PSCmdlet.WriteError($PSItem)
            return
        }
    }

    # The access mode is always named: Read with -ReadOnly, else ReadWrite, so a Connect-OPIM without
    # -ReadOnly on a read-only session signs in again read-write, and never inherits the read-only mode.
    [string]$RequestedAccess = if ($ReadOnly) { 'Read' } else { 'ReadWrite' }
    $AuthParams = @{ TenantId = $TenantId; IncludeARM = $IncludeARM; DeviceCode = $DeviceCode; Access = $RequestedAccess }
    # The cloud the caller named, else the cloud of the alias, else none: without one,
    # Initialize-OPIMAuth keeps the session's cloud for the session's tenant (OPIM-29). An alias always
    # names one (Global when it stores none), so it never inherits the cloud of a session in another
    # tenant. $Environment itself is not assigned: it carries the ValidateSet.
    if ($Environment) {
        $AuthParams.Environment = $Environment
    } elseif ($AliasEnvironment) {
        $AuthParams.Environment = $AliasEnvironment
    }
    # The client the caller named, else the client the alias stores, else none: without one,
    # Initialize-OPIMAuth keeps the session's client for the session's tenant, else the built-in one.
    if ($RequestedClientId) {
        $AuthParams.ClientId = $RequestedClientId
    } elseif ($AliasClientId) {
        $AuthParams.ClientId = $AliasClientId
    }
    # The mode and the kind of client only: never a token, and not the client id itself.
    [string]$ModeText = if ($RequestedAccess -eq 'Read') { 'read-only' } else { 'read-write' }
    [string]$ClientText = if ($AuthParams.ContainsKey('ClientId')) {
        'an own client id'
    } else {
        'the client of the session for this tenant, else the built-in Microsoft Graph Command Line Tools'
    }
    Write-Verbose "[Connect-OPIM] Signing in $ModeText (Access '$RequestedAccess') with $ClientText."
    Initialize-OPIMAuth @AuthParams
}

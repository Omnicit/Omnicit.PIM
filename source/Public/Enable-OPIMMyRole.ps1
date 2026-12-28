function Enable-OPIMMyRole {
    <#
    .SYNOPSIS
    Connect to Microsoft Graph and activate PIM roles and groups for the current user.
    .DESCRIPTION
    Activates directory roles, Entra ID group assignments, and Azure RBAC roles for the current
    user. Requires either a -TenantAlias (resolved from TenantMap.psd1 managed by
    Install-OPIMConfiguration) or an explicit -AllEligible* switch.

    When -TenantAlias is used, only roles and groups explicitly defined in the tenant configuration
    are activated -- except for an alias in the old string form ('alias' = 'tenant id'), which
    lists no categories and activates every eligible directory role, group and Azure role.
    Categories not listed in the configuration are skipped with a verbose message, so an entry
    that lists none activates nothing. Use Set-OPIMConfiguration to add roles to a tenant alias. A
    directory role is activated only at the scope its entry names
    (roleDefinitionId|directoryScopeId); an entry written by 0.5.x holds the roleDefinitionId alone
    and means the role at the root scope '/' only.

    When an -AllEligible* switch is used without -TenantAlias, all eligible assignments in the
    selected categories are activated. Confirmation is required -- use -WhatIf to preview or
    -Confirm:$false to suppress the prompt.

    The command signs in to Microsoft Graph first and then, when Azure RBAC roles are to be
    activated, to Azure for the same tenant. A failed Graph sign-in stops the command before any
    role or group is listed or activated. A failed Azure sign-in is written as an error and skips
    the Azure RBAC roles only -- except under the error preference Stop ($ErrorActionPreference or
    -ErrorAction), where that error ends the command before any category runs. A list of roles or
    groups that cannot be read is written as its own error, and nothing of that category is
    activated; the other categories still run, except under the error preference Stop, where the
    first such error ends the command. Every refusal of an activation is written as an error of
    this command -- in -ErrorVariable too, also under -ErrorAction SilentlyContinue -- with the
    error id the role or group cmdlet gave it.

    Use the 'pim' alias for daily quick activation:

        pim -TenantAlias contoso
        pim -TenantAlias contoso -Hours 4 -Justification 'Incident response'
        pim -AllEligible

    The default activation duration is 1 hour. Override persistently in your profile:

        $PSDefaultParameterValues['Enable-OPIM*:Hours'] = 4

    pim signs in read-write: on a session connected with Connect-OPIM -ReadOnly it signs in
    again with the write permissions before it activates anything, while the per-role cmdlets such as
    Enable-OPIMDirectoryRole keep the read-only mode and are refused with ReadOnlySession. With
    -TenantAlias it signs in with the client id the alias stores (Install-OPIMConfiguration -ClientId
    or Set-OPIMConfiguration -ClientId); an alias that stores none, and the -AllEligible* forms, keep
    the client of a session in the same tenant, else use the built-in Microsoft Graph Command Line
    Tools application. A stored client id that is not a GUID is refused before any sign-in.

    -WhatIf keeps a read-only session read-only: a pim -WhatIf run (the parameter or an inherited
    $WhatIfPreference) on a session connected with Connect-OPIM -ReadOnly signs in read-only, since
    a preview changes nothing. Any other session, and every run without -WhatIf, signs in read-write.

    .EXAMPLE
    Enable-OPIMMyRole -TenantAlias contoso
    Activate all roles and groups configured for the 'contoso' alias in TenantMap.psd1.
    .EXAMPLE
    pim -TenantAlias contoso -Hours 4 -Justification 'Incident response'
    Activate configured roles for the 'contoso' tenant for 4 hours with a justification.
    .EXAMPLE
    pim -TenantAlias fabrikam -Wait
    Activate configured roles for the 'fabrikam' tenant and wait until directory roles are provisioned.
    .EXAMPLE
    Enable-OPIMMyRole -AllEligible -Confirm:$false
    Activate all eligible directory roles, Entra ID groups, and Azure RBAC roles without prompting.
    .EXAMPLE
    Enable-OPIMMyRole -AllEligibleDirectoryRoles -AllEligibleAzureRoles
    Activate all eligible directory roles and Azure RBAC roles, prompting per category.
    .EXAMPLE
    pim -TenantAlias contoso -DeviceCode
    Sign in with a device code instead of the system browser, then activate the configured roles.
    .EXAMPLE
    Enable-OPIMMyRole -AllEligibleDirectoryRoles -Environment USGov -Confirm:$false
    In a new session, or one already signed in to that cloud, sign in to the US Government (GCC High)
    cloud and activate all eligible directory roles there.
    .PARAMETER TenantAlias
    Short alias for the target tenant matched against TenantMap.psd1. Run Install-OPIMConfiguration
    to create or update tenant aliases. Only categories explicitly listed in the configuration are
    activated; categories without configuration are skipped with a verbose message. An alias in the
    old string form ('alias' = 'tenant id') is the exception and activates everything eligible. A
    directory role is activated only at its configured scope, and an entry without a scope means
    the role at '/' only. The alias also names the cloud to sign in to (Install-OPIMConfiguration
    -Environment): the sovereign cloud it stores, else the global cloud.
    .PARAMETER AllEligible
    Activate all eligible directory roles, Entra ID group assignments, and Azure RBAC roles.
    Requires confirmation per category. Use -Confirm:$false to suppress prompts.
    .PARAMETER AllEligibleDirectoryRoles
    Activate all eligible directory roles. Requires confirmation. May be combined with other
    -AllEligible* switches.
    .PARAMETER AllEligibleEntraIDGroups
    Activate all eligible Entra ID PIM group assignments. Requires confirmation. May be combined
    with other -AllEligible* switches.
    .PARAMETER AllEligibleAzureRoles
    Activate all eligible Azure RBAC roles. Signs in to Azure Resource Manager as well (AzAuth's
    Get-AzToken). Requires confirmation. May be combined with other -AllEligible* switches.
    .PARAMETER Hours
    Activation duration in hours applied to all role and group activations. Defaults to 1.
    Make it persistent with: $PSDefaultParameterValues['Enable-OPIM*:Hours'] = 4
    .PARAMETER Justification
    Free-text justification passed to all activation requests. May be required by your PIM policy.
    .PARAMETER TicketNumber
    Ticket or work item number passed to all activation requests for auditing purposes.
    .PARAMETER TicketSystem
    Name of the ticket system that issued the above ticket number, e.g. ServiceNow or Jira.
    .PARAMETER TenantMapPath
    Path to the TenantMap.psd1 file managed by Install-OPIMConfiguration.
    Defaults to .config/Omnicit.PIM/TenantMap.psd1 under your home folder ($HOME; on Windows the
    same file as before, under $env:USERPROFILE).
    .PARAMETER Wait
    Wait until all directory role activations are fully provisioned before returning.
    .PARAMETER TimeoutSeconds
    With -Wait, the most seconds to wait for each directory role activation. Defaults to 300.
    .PARAMETER DeviceCode
    Sign in with a device code instead of the system browser. Passed to Connect-OPIM, which
    remembers the mode for the session; see Get-Help Connect-OPIM -Parameter DeviceCode.
    .PARAMETER Environment
    The cloud to sign in to: 'Global', 'USGov', 'USGovDoD' or 'China'. Passed to both sign-ins,
    Graph and Azure; see Get-Help Connect-OPIM -Parameter Environment. Without it, a -TenantAlias
    signs in to the cloud the alias stores in the tenant map ('Global' when it stores none), and a
    stored cloud Omnicit.PIM does not know is refused before any sign-in. Without it and without an
    alias, the session's cloud is kept for the tenant it is signed in to, and any other tenant is
    'Global'.
    #>
    [Alias('pim', 'Enable-OPIMMyRoles')]
    [CmdletBinding(SupportsShouldProcess)]
    [OutputType([PSCustomObject])]
    param(
        [string]$TenantAlias,
        [Switch]$AllEligible,
        [Switch]$AllEligibleDirectoryRoles,
        [Switch]$AllEligibleEntraIDGroups,
        [Switch]$AllEligibleAzureRoles,
        [ValidateRange(1, 24)][int]$Hours = 1,
        [string]$Justification,
        [string]$TicketNumber,
        [string]$TicketSystem,
        [string]$TenantMapPath = (Join-Path $HOME '.config/Omnicit.PIM/TenantMap.psd1'),
        [Switch]$Wait,
        [ValidateRange(1, 86400)][int]$TimeoutSeconds = 300,
        [Switch]$DeviceCode,
        [ValidateSet('Global', 'USGov', 'USGovDoD', 'China')]
        [string]$Environment
    )

    # -- Guard: require explicit activation target ------------------------------
    if (-not $TenantAlias -and -not $AllEligible -and -not $AllEligibleDirectoryRoles -and
        -not $AllEligibleEntraIDGroups -and -not $AllEligibleAzureRoles) {
        Write-CmdletError `
            -Message ([System.Exception]::new(
                'No activation target specified. Supply -TenantAlias or use ' +
                '-AllEligible, -AllEligibleDirectoryRoles, -AllEligibleEntraIDGroups, or -AllEligibleAzureRoles.')) `
            -ErrorId 'NoActivationTargetSpecified' `
            -Category InvalidArgument `
            -Cmdlet $PSCmdlet
        return
    }

    # -- Resolve tenant config and connect -------------------------------------
    $Config = $null
    $AliasEnvironment = $null
    $AliasClientId = $null
    [string]$ResolvedTenantId = $null
    if ($TenantAlias) {
        if (-not (Test-Path $TenantMapPath)) {
            Write-CmdletError `
                -Message ([System.Exception]::new(
                    "TenantMap file not found at '$TenantMapPath'. Run: Install-OPIMConfiguration -TenantAlias <alias> -TenantId <guid>")) `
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
        $ResolvedTenantId = if ($Config -is [hashtable]) { $Config.TenantId } else { [string]$Config }

        # A12: a tenant alias signs in to the cloud it stores, unless -Environment names one, and with
        # the client id it stores. An unknown stored cloud and a stored client id that is not a GUID are
        # refused here, before any sign-in and before anything is listed.
        try {
            if (-not $Environment) {
                $AliasEnvironment = Get-OPIMTenantMapEnvironment -Entry $Config -TenantAlias $TenantAlias -TenantMapPath $TenantMapPath -ErrorAction Stop
            }
            $AliasClientId = Get-OPIMTenantMapClientId -Entry $Config -TenantAlias $TenantAlias -TenantMapPath $TenantMapPath -ErrorAction Stop
        } catch {
            Remove-OPIMErrorRecord -Record $PSItem
            $PSCmdlet.WriteError($PSItem)
            return
        }
    }

    # The Azure pillar runs for -AllEligible, -AllEligibleAzureRoles, a hashtable alias that lists
    # AzureRoles, and the plain string form of an alias, whose Azure pillar activates every eligible
    # Azure role.
    [bool]$NeedsArm = $AllEligible -or $AllEligibleAzureRoles -or
                      ($TenantAlias -and ($Config -isnot [hashtable] -or $Config.AzureRoles))

    # -- Progress --------------------------------------------------------------
    [int]$ProgressPillarCount = ([int][bool]($TenantAlias -or $AllEligible -or $AllEligibleDirectoryRoles)) +
                                ([int][bool]($TenantAlias -or $AllEligible -or $AllEligibleEntraIDGroups)) +
                                ([int][bool]($TenantAlias -or $AllEligible -or $AllEligibleAzureRoles))
    [int]$ProgressShare       = [int](80 / [math]::Max($ProgressPillarCount, 1))
    [int]$ProgressPillarIndex = 0
    Write-Progress -Id 51807 -Activity 'Activating PIM roles' -Status 'Connecting...' -PercentComplete 3

    # OPIM-08: Graph first. A failed Graph sign-in stops the command: nothing is listed or activated,
    # not even in the tenant an earlier sign-in pinned.
    # OPIM-29: only a cloud the caller named, or the cloud an alias stores, is passed on, so the -All*
    # form keeps the session's own cloud. An alias always names one (Global when it stores none).
    $ConnectParams = @{ TenantId = $ResolvedTenantId; DeviceCode = $DeviceCode; ErrorAction = 'Stop' }
    if ($Environment) {
        $ConnectParams.Environment = $Environment
    } elseif ($AliasEnvironment) {
        $ConnectParams.Environment = $AliasEnvironment
    }
    # The client id an alias stores is passed on; the -All* form passes none, so the session's client
    # is kept. A real run never passes -ReadOnly: Connect-OPIM then asks for ReadWrite, so pim on a
    # read-only session signs in again read-write (Philip's ruling B). A -WhatIf run (the parameter or
    # an inherited preference) on a read-only session passes -ReadOnly, so a preview, which changes
    # nothing, never turns the session read-write.
    if ($AliasClientId) {
        $ConnectParams.ClientId = $AliasClientId
    }
    if ($WhatIfPreference -and [string]$script:_OPIMAuthState.Access -ceq 'Read') {
        $ConnectParams.ReadOnly = $true
    }
    try {
        Connect-OPIM @ConnectParams
    } catch {
        Remove-OPIMErrorRecord -Record $PSItem
        $PSCmdlet.WriteError($PSItem)
        Write-Progress -Id 51807 -Activity 'Activating PIM roles' -Completed
        return
    }
    # Then Azure, for the same tenant, only when an Azure pillar runs. A failed Azure sign-in skips
    # the Azure pillar only.
    [bool]$ArmConnected = $false
    if ($NeedsArm) {
        try {
            Connect-OPIM @ConnectParams -IncludeARM
            $ArmConnected = $true
        } catch {
            Remove-OPIMErrorRecord -Record $PSItem
            $PSCmdlet.WriteError($PSItem)
        }
    }

    $ActivateParams = @{ Hours = $Hours }
    if ($Justification) { $ActivateParams.Justification = $Justification }
    if ($TicketNumber)  { $ActivateParams.TicketNumber   = $TicketNumber }
    if ($TicketSystem)  { $ActivateParams.TicketSystem   = $TicketSystem }

    # OPIM-52: each pillar cmdlet's error stream is redirected into ConvertTo-OPIMMyRoleResult, which
    # writes every refusal through this command, so it reaches the caller's -ErrorVariable (a pillar
    # piped into the converter is not the last command of its pipeline, and the errors of such a
    # command never reach it). Under SilentlyContinue the pillar runs with Continue, or its errors would
    # never reach its error stream to be redirected; under Inquire too, so the user is asked once, by this
    # command. Any other preference (Stop, Ignore) is inherited unchanged.
    if ($ErrorActionPreference -in 'SilentlyContinue', 'Inquire') { $ActivateParams.ErrorAction = 'Continue' }

    # OPIM-12: in every pillar below, a listing that fails is written as its own error and ends that
    # pillar only. $ListRead is set only after the listing returned, so nothing a failed listing
    # read is activated and the failure is never reported as "no eligible ..."; the other pillars
    # still run.

    # -- Directory Roles -------------------------------------------------------
    if ($TenantAlias -or $AllEligible -or $AllEligibleDirectoryRoles) {
        if ($TenantAlias) {
            if ($Config -is [hashtable] -and -not $Config.DirectoryRoles) {
                Write-Verbose "No DirectoryRoles configured for alias '$TenantAlias'. Use Set-OPIMConfiguration to add roles, or run with -AllEligibleDirectoryRoles."
            } else {
                Write-Progress -Id 51807 -Activity 'Activating PIM roles' -Status "Directory roles ($($ProgressPillarIndex + 1) of $ProgressPillarCount) -- fetching eligible roles..." -PercentComplete (10 + $ProgressPillarIndex * $ProgressShare)
                [bool]$ListRead = $false
                try {
                    $DirectoryRoles = Get-OPIMDirectoryRole -ErrorAction Stop
                    $ListRead = $true
                } catch {
                    Remove-OPIMErrorRecord -Record $PSItem
                    $PSCmdlet.WriteError($PSItem)
                }
                if ($ListRead) {
                    if ($Config -is [hashtable] -and $Config.DirectoryRoles) {
                        # OPIM-10 (A13): a role is activated only at the scope its entry names; an entry from before
                        # 0.6.0 names no scope and means the role at '/' only.
                        $ConfiguredKeys = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
                        foreach ($Entry in $Config.DirectoryRoles) {
                            $Key = ConvertTo-OPIMTenantMapKey -Pillar Directory -Entry $Entry
                            if (-not $Key) { continue }
                            [void]$ConfiguredKeys.Add($Key)
                        }
                        $DirectoryRoles = $DirectoryRoles | Where-Object { $ConfiguredKeys.Contains((ConvertTo-OPIMTenantMapKey -Pillar Directory -InputObject $PSItem)) }
                    }
                    if ($DirectoryRoles) {
                        Write-Progress -Id 51807 -Activity 'Activating PIM roles' -Status "Directory roles ($($ProgressPillarIndex + 1) of $ProgressPillarCount) -- activating $($DirectoryRoles.Count) role(s)..." -PercentComplete (10 + $ProgressPillarIndex * $ProgressShare + [int]($ProgressShare / 2))
                        $DirectoryRoles | Enable-OPIMDirectoryRole @ActivateParams -Wait:$Wait -TimeoutSeconds $TimeoutSeconds 2>&1 | ConvertTo-OPIMMyRoleResult -Cmdlet $PSCmdlet
                    } else {
                        Write-Verbose 'No eligible directory roles matched the configured set.'
                    }
                }
            }
        } elseif ($PSCmdlet.ShouldProcess('all eligible directory roles', 'Activate')) {
            Write-Progress -Id 51807 -Activity 'Activating PIM roles' -Status "Directory roles ($($ProgressPillarIndex + 1) of $ProgressPillarCount) -- fetching eligible roles..." -PercentComplete (10 + $ProgressPillarIndex * $ProgressShare)
            [bool]$ListRead = $false
            try {
                $DirectoryRoles = Get-OPIMDirectoryRole -ErrorAction Stop
                $ListRead = $true
            } catch {
                Remove-OPIMErrorRecord -Record $PSItem
                $PSCmdlet.WriteError($PSItem)
            }
            if ($ListRead) {
                if ($DirectoryRoles) {
                    Write-Progress -Id 51807 -Activity 'Activating PIM roles' -Status "Directory roles ($($ProgressPillarIndex + 1) of $ProgressPillarCount) -- activating $($DirectoryRoles.Count) role(s)..." -PercentComplete (10 + $ProgressPillarIndex * $ProgressShare + [int]($ProgressShare / 2))
                    $DirectoryRoles | Enable-OPIMDirectoryRole @ActivateParams -Wait:$Wait -TimeoutSeconds $TimeoutSeconds 2>&1 | ConvertTo-OPIMMyRoleResult -Cmdlet $PSCmdlet
                } else {
                    Write-Verbose 'No eligible directory roles found.'
                }
            }
        }
        $ProgressPillarIndex++
    }

    # -- Entra ID PIM Groups ---------------------------------------------------
    if ($TenantAlias -or $AllEligible -or $AllEligibleEntraIDGroups) {
        if ($TenantAlias) {
            if ($Config -is [hashtable] -and -not $Config.EntraIDGroups) {
                Write-Verbose "No EntraIDGroups configured for alias '$TenantAlias'. Use Set-OPIMConfiguration to add groups, or run with -AllEligibleEntraIDGroups."
            } else {
                Write-Progress -Id 51807 -Activity 'Activating PIM roles' -Status "Entra ID groups ($($ProgressPillarIndex + 1) of $ProgressPillarCount) -- fetching eligible groups..." -PercentComplete (10 + $ProgressPillarIndex * $ProgressShare)
                [bool]$ListRead = $false
                try {
                    $Groups = Get-OPIMEntraIDGroup -ErrorAction Stop
                    $ListRead = $true
                } catch {
                    Remove-OPIMErrorRecord -Record $PSItem
                    $PSCmdlet.WriteError($PSItem)
                }
                if ($ListRead) {
                    if ($Config -is [hashtable] -and $Config.EntraIDGroups) {
                        # groupId_accessId, read through the tenant map's key helper; a blank entry yields no key and
                        # is skipped, so it matches nothing.
                        $ConfiguredGroupKeys = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
                        foreach ($Entry in $Config.EntraIDGroups) {
                            $Key = ConvertTo-OPIMTenantMapKey -Pillar Group -Entry $Entry
                            if (-not $Key) { continue }
                            [void]$ConfiguredGroupKeys.Add($Key)
                        }
                        $Groups = $Groups | Where-Object { $ConfiguredGroupKeys.Contains((ConvertTo-OPIMTenantMapKey -Pillar Group -InputObject $PSItem)) }
                    }
                    if ($Groups) {
                        Write-Progress -Id 51807 -Activity 'Activating PIM roles' -Status "Entra ID groups ($($ProgressPillarIndex + 1) of $ProgressPillarCount) -- activating $($Groups.Count) group(s)..." -PercentComplete (10 + $ProgressPillarIndex * $ProgressShare + [int]($ProgressShare / 2))
                        $Groups | Enable-OPIMEntraIDGroup @ActivateParams 2>&1 | ConvertTo-OPIMMyRoleResult -Cmdlet $PSCmdlet
                    } else {
                        Write-Verbose 'No eligible Entra ID group assignments matched the configured set.'
                    }
                }
            }
        } elseif ($PSCmdlet.ShouldProcess('all eligible Entra ID group assignments', 'Activate')) {
            Write-Progress -Id 51807 -Activity 'Activating PIM roles' -Status "Entra ID groups ($($ProgressPillarIndex + 1) of $ProgressPillarCount) -- fetching eligible groups..." -PercentComplete (10 + $ProgressPillarIndex * $ProgressShare)
            [bool]$ListRead = $false
            try {
                $Groups = Get-OPIMEntraIDGroup -ErrorAction Stop
                $ListRead = $true
            } catch {
                Remove-OPIMErrorRecord -Record $PSItem
                $PSCmdlet.WriteError($PSItem)
            }
            if ($ListRead) {
                if ($Groups) {
                    Write-Progress -Id 51807 -Activity 'Activating PIM roles' -Status "Entra ID groups ($($ProgressPillarIndex + 1) of $ProgressPillarCount) -- activating $($Groups.Count) group(s)..." -PercentComplete (10 + $ProgressPillarIndex * $ProgressShare + [int]($ProgressShare / 2))
                    $Groups | Enable-OPIMEntraIDGroup @ActivateParams 2>&1 | ConvertTo-OPIMMyRoleResult -Cmdlet $PSCmdlet
                } else {
                    Write-Verbose 'No eligible Entra ID group assignments found.'
                }
            }
        }
        $ProgressPillarIndex++
    }

    # -- Azure RBAC Roles ------------------------------------------------------
    # Only when Azure is signed in. Without $NeedsArm this is the verbose skip of a hashtable alias
    # that lists no AzureRoles.
    if (($TenantAlias -or $AllEligible -or $AllEligibleAzureRoles) -and (-not $NeedsArm -or $ArmConnected)) {
        if ($TenantAlias) {
            if ($Config -is [hashtable] -and -not $Config.AzureRoles) {
                Write-Verbose "No AzureRoles configured for alias '$TenantAlias'. Use Set-OPIMConfiguration to add roles, or run with -AllEligibleAzureRoles."
            } else {
                Write-Progress -Id 51807 -Activity 'Activating PIM roles' -Status "Azure RBAC roles ($($ProgressPillarIndex + 1) of $ProgressPillarCount) -- fetching eligible roles..." -PercentComplete (10 + $ProgressPillarIndex * $ProgressShare)
                [bool]$ListRead = $false
                try {
                    $AzureRoles = Get-OPIMAzureRole -ErrorAction Stop
                    $ListRead = $true
                } catch {
                    Remove-OPIMErrorRecord -Record $PSItem
                    $PSCmdlet.WriteError($PSItem)
                }
                if ($ListRead) {
                    if ($Config -is [hashtable] -and $Config.AzureRoles) {
                        # The eligibility schedule Name, read through the tenant map's key helper; a blank entry
                        # yields no key and is skipped, as above. OPIM-22: an entry stored from an active role
                        # is Name|ScopeId and matches the eligibility only at that scope -- an activation at a
                        # narrower scope than its eligibility matches nothing, never the wider eligibility.
                        $ConfiguredAzureKeys = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
                        foreach ($Entry in $Config.AzureRoles) {
                            $Key = ConvertTo-OPIMTenantMapKey -Pillar Azure -Entry $Entry
                            if (-not $Key) { continue }
                            [void]$ConfiguredAzureKeys.Add($Key)
                        }
                        $AzureRoles = $AzureRoles | Where-Object {
                            $ConfiguredAzureKeys.Contains((ConvertTo-OPIMTenantMapKey -Pillar Azure -InputObject $PSItem)) -or
                            $ConfiguredAzureKeys.Contains((ConvertTo-OPIMTenantMapKey -Pillar Azure -InputObject $PSItem -WithScope))
                        }
                    }
                    if ($AzureRoles) {
                        Write-Progress -Id 51807 -Activity 'Activating PIM roles' -Status "Azure RBAC roles ($($ProgressPillarIndex + 1) of $ProgressPillarCount) -- activating $($AzureRoles.Count) role(s)..." -PercentComplete (10 + $ProgressPillarIndex * $ProgressShare + [int]($ProgressShare / 2))
                        $AzureRoles | Enable-OPIMAzureRole @ActivateParams 2>&1 | ConvertTo-OPIMMyRoleResult -Cmdlet $PSCmdlet
                    } else {
                        Write-Verbose 'No eligible Azure roles matched the configured set.'
                    }
                }
            }
        } elseif ($PSCmdlet.ShouldProcess('all eligible Azure RBAC roles', 'Activate')) {
            Write-Progress -Id 51807 -Activity 'Activating PIM roles' -Status "Azure RBAC roles ($($ProgressPillarIndex + 1) of $ProgressPillarCount) -- fetching eligible roles..." -PercentComplete (10 + $ProgressPillarIndex * $ProgressShare)
            [bool]$ListRead = $false
            try {
                $AzureRoles = Get-OPIMAzureRole -ErrorAction Stop
                $ListRead = $true
            } catch {
                Remove-OPIMErrorRecord -Record $PSItem
                $PSCmdlet.WriteError($PSItem)
            }
            if ($ListRead) {
                if ($AzureRoles) {
                    Write-Progress -Id 51807 -Activity 'Activating PIM roles' -Status "Azure RBAC roles ($($ProgressPillarIndex + 1) of $ProgressPillarCount) -- activating $($AzureRoles.Count) role(s)..." -PercentComplete (10 + $ProgressPillarIndex * $ProgressShare + [int]($ProgressShare / 2))
                    $AzureRoles | Enable-OPIMAzureRole @ActivateParams 2>&1 | ConvertTo-OPIMMyRoleResult -Cmdlet $PSCmdlet
                } else {
                    Write-Verbose 'No eligible Azure RBAC roles found.'
                }
            }
        }
    }

    Write-Progress -Id 51807 -Activity 'Activating PIM roles' -Completed
}

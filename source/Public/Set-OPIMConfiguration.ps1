using namespace System.Collections.Generic
function Set-OPIMConfiguration {
    <#
    .SYNOPSIS
    Update an existing tenant alias entry in the TenantMap configuration file.
    .DESCRIPTION
    Updates an existing entry in the TenantMap.psd1 file managed by Install-OPIMConfiguration.
    Use this cmdlet to change the TenantId, the cloud (-Environment) or the client id of your own
    app registration (-ClientId) for an alias or to replace the stored role/group activation lists
    by piping new objects from Get-OPIMDirectoryRole, Get-OPIMEntraIDGroup, or Get-OPIMAzureRole.

    Categories not supplied via pipeline retain their existing stored values, and so does the
    stored cloud when -Environment is omitted, a cloud Omnicit.PIM does not know included, except
    a stored Global, which means the same as none and is dropped: Set changes no cloud it is not
    asked to. -Environment Global removes the stored cloud, since the global cloud is the default
    and is not written. The stored client id (-ClientId) is kept as written when -ClientId is
    omitted, a value that is not a GUID included; -ClientId '' removes it, so the alias signs in
    with the default client again. To remove a stored list for a category, use
    Remove-OPIMConfiguration followed by Install-OPIMConfiguration, or edit the TenantMap.psd1 file
    directly.

    An alias in the old string form ('alias' = 'tenant id') is rewritten in the table form, with
    its tenant kept. From then on pim and unpim act only on the categories it lists, no longer on
    everything eligible or active, so an alias updated without piped roles or groups activates
    nothing.

    All file operations support -WhatIf and -Confirm.

    Use Install-OPIMConfiguration to create a new alias. Set-OPIMConfiguration requires the alias
    to exist and will emit a non-terminating error if it does not.
    .EXAMPLE
    Set-OPIMConfiguration -TenantAlias contoso -TenantId '00000000-0000-0000-0000-000000000000'
    Update only the TenantId for the 'contoso' alias, preserving all stored role lists.
    .EXAMPLE
    Get-OPIMDirectoryRole | Where-Object { $_.roleDefinition.displayName -like 'Compliance*' } |
        Set-OPIMConfiguration -TenantAlias contoso
    Replace the stored DirectoryRoles list for 'contoso' with filtered directory roles.
    .EXAMPLE
    Get-OPIMEntraIDGroup | Set-OPIMConfiguration -TenantAlias contoso
    Replace the stored EntraIDGroups list for 'contoso' with all eligible group assignments.
    .EXAMPLE
    Get-OPIMAzureRole | Set-OPIMConfiguration -TenantAlias contoso -WhatIf
    Preview what the AzureRoles update would write without making changes.
    .EXAMPLE
    Set-OPIMConfiguration -TenantAlias contoso -Environment USGov
    Store the US Government (GCC High) cloud for the 'contoso' alias, keeping its tenant and its
    role and group lists. Connect-OPIM, pim and unpim then sign in to that cloud for 'contoso'.
    .EXAMPLE
    Set-OPIMConfiguration -TenantAlias contoso -ClientId '11111111-2222-3333-4444-555555555555'
    Store the application (client) id of your own app registration for the 'contoso' alias, keeping
    everything else it stores. Connect-OPIM, pim and unpim then sign in to Microsoft Graph with that
    app for 'contoso'.
    .EXAMPLE
    Set-OPIMConfiguration -TenantAlias contoso -ClientId ''
    Remove the stored client id, so that 'contoso' signs in with the default client again.
    .PARAMETER TenantAlias
    Short alias for the tenant to update. Must already exist in the TenantMap file.
    .PARAMETER TenantId
    New Azure Tenant ID (GUID) to store for this alias. When omitted the existing TenantId is preserved.
    .PARAMETER TenantMapPath
    Path to the TenantMap.psd1 configuration file. Defaults to .config/Omnicit.PIM/TenantMap.psd1
    under your home folder ($HOME; on Windows the same file as before, under $env:USERPROFILE).
    .PARAMETER InputObject
    Role, group, or Azure role eligibility objects piped from Get-OPIMDirectoryRole, Get-OPIMEntraIDGroup,
    or Get-OPIMAzureRole. The piped category replaces the stored list; categories not supplied via pipeline
    retain their existing values. A directory role is stored with its scope, as
    roleDefinitionId|directoryScopeId, so pim and unpim act on it only at that scope; a group is stored as
    groupId_accessId, and an Azure role as the Name of its eligibility schedule. An active Azure role (from
    Get-OPIMAzureRole -Activated, or an active row of -All) is stored as the eligibility schedule it was
    activated from plus its own scope (Name|ScopeId), and pim activates it only while that eligibility is
    at that scope. One activated at another scope than its eligibility is refused when its link names the
    eligibility's scope -- the error LinkedEligibilityNotFound, and nothing stored -- and otherwise matches
    no eligible role, so pim activates nothing for it; one that names no eligibility is refused the same
    way. Pipe the eligible role to activate it at its own scope. A permanent assignment (an active row
    whose State is Assigned, listed by -Activated) is not stored, with a warning: pim has nothing to
    activate for it. The other piped objects still are stored.
    Each key is stored once, without regard to letter case, in the order first piped; an eligible role and
    its activation at its own scope are one key. Objects not matching a known Omnicit.PIM type are
    silently ignored.
    .PARAMETER Environment
    The cloud the alias signs in to: 'Global', 'USGov' (US Government, GCC High), 'USGovDoD'
    (US Government, DoD) or 'China', in any letter case. Microsoft 365 GCC is a commercial-cloud
    tenant and is 'Global'. The cloud is written to the file only when it is not 'Global', so
    -Environment Global removes the stored cloud. When omitted, the stored cloud is kept as it is
    written, except a stored Global, which means the same as none and is dropped.
    .PARAMETER ClientId
    The application (client) id of the app registration the alias signs in to Microsoft Graph with,
    as a GUID in any of its forms and letter cases; it is stored in its lower-case form
    (00000000-0000-0000-0000-000000000000) and replaces the stored one. -ClientId '' (or only white
    space) removes the stored client id, so the alias signs in with the default client. When
    omitted, the stored client id is kept as it is written. A value that is not a GUID writes an
    error and writes nothing to the file.
    #>
    [Alias('Set-PIMConfig')]
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    [OutputType([void])]
    param(
        [Parameter(Mandatory)]
        [string]$TenantAlias,

        [ValidatePattern('^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$',
            ErrorMessage = "'{0}' does not look like a valid GUID.")]
        [string]$TenantId,

        [string]$TenantMapPath = (Join-Path $HOME '.config/Omnicit.PIM/TenantMap.psd1'),

        [Parameter(ValueFromPipeline)]
        $InputObject,

        [ValidateSet('Global', 'USGov', 'USGovDoD', 'China')]
        [string]$Environment,

        [AllowEmptyString()]
        [string]$ClientId
    )

    begin {
        # One ordered list per pillar, and a case-insensitive set beside it so that each key is stored
        # once (Get-OPIM* -All returns the eligible and the active post of one role).
        $StoredKeys = @{
            Directory = [List[string]]::new()
            Group     = [List[string]]::new()
            Azure     = [List[string]]::new()
        }
        $SeenKeys = @{
            Directory = [HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
            Group     = [HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
            Azure     = [HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        }
    }
    process {
        if ($null -eq $InputObject) { return }
        $Pillar = switch ($true) {
            { $InputObject.PSTypeNames -contains 'Omnicit.PIM.DirectoryEligibilitySchedule' -or
              $InputObject.PSTypeNames -contains 'Omnicit.PIM.DirectoryAssignmentScheduleInstance' } {
                'Directory'; break
            }
            { $InputObject.PSTypeNames -contains 'Omnicit.PIM.GroupEligibilitySchedule' -or
              $InputObject.PSTypeNames -contains 'Omnicit.PIM.GroupAssignmentScheduleInstance' } {
                'Group'; break
            }
            { $null -ne $InputObject.RoleDefinitionId -and $null -ne $InputObject.ScopeId } {
                'Azure'; break
            }
        }
        if (-not $Pillar) { return }
        # A permanent assignment -- an active row whose assignment type is not Activated, which -Activated
        # lists since the listings show what the portal shows -- is no post that pim activates or unpim
        # deactivates (Test-OPIMSelfDeactivatable). It is skipped with a warning; the other piped objects
        # are stored.
        $TypeProperty = $InputObject.PSObject.Properties['assignmentType']
        if ($TypeProperty -and $TypeProperty.Value -and -not (Test-OPIMSelfDeactivatable -InputObject $InputObject)) {
            $PSCmdlet.WriteWarning("$((Get-OPIMScheduleName -Pillar $Pillar -InputObject $InputObject).Label) is a permanent assignment, not an activation, so it is not stored: pim has nothing to activate for it.")
            return
        }
        # OPIM-22: an active Azure role that names no eligibility, or names it at another scope, is refused
        # by the key helper with LinkedEligibilityNotFound; it is written and skipped, and the other piped
        # objects are stored.
        try {
            $Key = ConvertTo-OPIMTenantMapKey -Pillar $Pillar -InputObject $InputObject -ErrorAction Stop
            # An Azure eligibility (stored as its Name) and an active role of it at its own scope (stored as
            # Name|ScopeId) are one post, so both are seen under the scoped key and the first piped is stored.
            $SeenKey = ConvertTo-OPIMTenantMapKey -Pillar $Pillar -InputObject $InputObject -WithScope -ErrorAction Stop
        } catch {
            Remove-OPIMErrorRecord -Record $PSItem
            $PSCmdlet.WriteError($PSItem)
            return
        }
        if ($SeenKeys[$Pillar].Add($SeenKey)) { $StoredKeys[$Pillar].Add($Key) }
    }
    end {
        # -- Validate -ClientId before anything is read or written --------------
        # A GUID replaces the stored client id in the lower-case 'D' form, the form the sign-in compares
        # client ids in; an empty one (or white space) removes it; one that is not a GUID is refused
        # here and nothing is written.
        $ClientIdGiven = $PSBoundParameters.ContainsKey('ClientId')
        $GivenClientId = $null
        if ($ClientIdGiven -and -not [string]::IsNullOrWhiteSpace($ClientId)) {
            $ParsedClientId = [guid]::Empty
            if (-not [guid]::TryParse($ClientId, [ref]$ParsedClientId)) {
                $Message = "-ClientId '$ClientId' is not a GUID, so nothing was written. " +
                    "Give the application (client) id of the app registration, for example -ClientId '00000000-0000-0000-0000-000000000000'."
                $Err = [System.Management.Automation.ErrorRecord]::new(
                    [System.ArgumentException]::new($Message),
                    $null,
                    [System.Management.Automation.ErrorCategory]::InvalidArgument,
                    $ClientId
                )
                $Err.ErrorDetails = [System.Management.Automation.ErrorDetails]::new($Message)
                $PSCmdlet.WriteError($Err)
                return
            }
            $GivenClientId = $ParsedClientId.ToString('D')
        }

        if (-not (Test-Path $TenantMapPath)) {
            $Err = [System.Management.Automation.ErrorRecord]::new(
                [System.IO.FileNotFoundException]::new("TenantMap file not found at '$TenantMapPath'. Run Install-OPIMConfiguration to create it."),
                'TenantMapNotFound',
                [System.Management.Automation.ErrorCategory]::ObjectNotFound,
                $TenantMapPath
            )
            $Err.ErrorDetails = [System.Management.Automation.ErrorDetails]::new("TenantMap file not found at '$TenantMapPath'. Run Install-OPIMConfiguration to create it.")
            $PSCmdlet.WriteError($Err)
            return
        }

        $MapData = Import-PowerShellDataFile $TenantMapPath

        if (-not $MapData.ContainsKey($TenantAlias)) {
            $Available = ($MapData.Keys | Sort-Object) -join ', '
            $Err = [System.Management.Automation.ErrorRecord]::new(
                [System.Collections.Generic.KeyNotFoundException]::new("Tenant alias '$TenantAlias' not found in '$TenantMapPath'. Use Install-OPIMConfiguration to add a new alias. Available aliases: $Available"),
                'TenantAliasNotFound',
                [System.Management.Automation.ErrorCategory]::ObjectNotFound,
                $TenantAlias
            )
            $Err.ErrorDetails = [System.Management.Automation.ErrorDetails]::new("Tenant alias '$TenantAlias' not found in '$TenantMapPath'. Use Install-OPIMConfiguration to add a new alias. Available aliases: $Available")
            $PSCmdlet.WriteError($Err)
            return
        }

        # OPIM-20: an alias stored in the 0.4-era string form (contoso = '<tenant id>') is not a dictionary;
        # its value IS the tenant id, so carry it over instead of starting from an empty entry (which wrote
        # TenantId = '' and sent pim -TenantAlias to 'organizations').
        $Stored = $MapData[$TenantAlias]
        $ExistingEntry = if ($Stored -is [System.Collections.IDictionary]) { $Stored } else { @{ TenantId = [string]$Stored } }

        $ResolvedTenantId  = if ($TenantId)                  { $TenantId                  } else { $ExistingEntry.TenantId }
        $ResolvedDirRoles  = if ($StoredKeys.Directory.Count) { @($StoredKeys.Directory) } elseif ($ExistingEntry.DirectoryRoles) { @($ExistingEntry.DirectoryRoles) }
        $ResolvedGroups    = if ($StoredKeys.Group.Count)     { @($StoredKeys.Group)     } elseif ($ExistingEntry.EntraIDGroups)  { @($ExistingEntry.EntraIDGroups)  }
        $ResolvedAzureRole = if ($StoredKeys.Azure.Count)     { @($StoredKeys.Azure)     } elseif ($ExistingEntry.AzureRoles)     { @($ExistingEntry.AzureRoles)     }

        # A12: -Environment sets the cloud, -Environment Global removes it (Global is the default and is
        # never written), and without -Environment the stored one stays as written -- an unknown cloud
        # too, which the sign-in commands refuse -- except Global in any letter case, dropped below.
        $ResolvedEnvironment = if ($Environment) {
            (Get-OPIMCloudEndpoint -Environment $Environment).Environment
        } elseif (-not [string]::IsNullOrWhiteSpace([string]$ExistingEntry.Environment)) {
            [string]$ExistingEntry.Environment
        } else {
            $null
        }

        # -ClientId sets the client id, -ClientId '' removes it, and without -ClientId the stored one
        # stays as written -- one that is not a GUID too, which the sign-in commands refuse -- except
        # white space, which means the same as none and is dropped.
        $ResolvedClientId = if ($ClientIdGiven) {
            $GivenClientId
        } elseif (-not [string]::IsNullOrWhiteSpace([string]$ExistingEntry.ClientId)) {
            [string]$ExistingEntry.ClientId
        } else {
            $null
        }

        $Entry = [ordered]@{ TenantId = $ResolvedTenantId }
        if ($ResolvedEnvironment -and $ResolvedEnvironment -ne 'Global') { $Entry.Environment = $ResolvedEnvironment }
        if ($ResolvedClientId) { $Entry.ClientId = $ResolvedClientId }
        if ($ResolvedDirRoles)  { $Entry.DirectoryRoles = $ResolvedDirRoles  }
        if ($ResolvedGroups)    { $Entry.EntraIDGroups  = $ResolvedGroups    }
        if ($ResolvedAzureRole) { $Entry.AzureRoles     = $ResolvedAzureRole }

        Write-Verbose "Updating tenant alias '$TenantAlias' in $TenantMapPath"

        # -- Get tenant display name for the confirmation prompt (best-effort) ---
        # OPIM-45: the display name of the module's sign-in tenant, shown only when that is the tenant
        # this alias is written with. Set needs no sign-in: it keeps the stored tenant (OPIM-20).
        $TenantInfo = Get-OPIMCurrentTenantInfo
        [string]$SessionTenantId = $TenantInfo.TenantId
        $TenantDisplayName = if ($TenantInfo.DisplayName -and $SessionTenantId -and
            [string]::Equals([string]$ResolvedTenantId, $SessionTenantId, [System.StringComparison]::OrdinalIgnoreCase)) {
            $TenantInfo.DisplayName
        } else {
            'N/A'
        }

        $MapData[$TenantAlias] = $Entry

        # The confirmation names the cloud the alias will store, Global when it stores none, and the
        # client id when it stores one.
        $CloudName = if ($ResolvedEnvironment -and $ResolvedEnvironment -ne 'Global') { $ResolvedEnvironment } else { 'Global' }
        $ClientIdText = if ($ResolvedClientId) { " with client id '$ResolvedClientId'" } else { '' }
        if ($PSCmdlet.ShouldProcess($TenantMapPath, "Update alias '$TenantAlias' -> tenant '$TenantDisplayName' ($ResolvedTenantId) in cloud '$CloudName'$ClientIdText")) {
            Export-OPIMTenantMap -MapData $MapData -Path $TenantMapPath
            Write-Information "Updated tenant alias '$TenantAlias' in $TenantMapPath"
        }
    }
}

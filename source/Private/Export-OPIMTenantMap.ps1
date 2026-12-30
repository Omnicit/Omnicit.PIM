function Export-OPIMTenantMap {
    <#
    .SYNOPSIS
    Serializes a TenantMap hashtable to PSD1 format and writes it to disk.

    .DESCRIPTION
    Shared internal helper used by Install-OPIMConfiguration, Set-OPIMConfiguration, and
    Remove-OPIMConfiguration to serialize the in-memory TenantMap to a PowerShell data file.
    All entries are sorted alphabetically by alias key. The alias, the TenantId, the Environment,
    the ClientId and every role or group value are written between single quotes with each
    single-quote character doubled (the straight apostrophe and U+2018, U+2019, U+201A and U+201B),
    so the file reads back whatever they hold.

    .PARAMETER MapData
    The full TenantMap hashtable to serialize. Each value must be a hashtable with at minimum
    a TenantId key. Optional keys: Environment (the cloud of the alias, written straight after the
    TenantId and only when it is not empty), ClientId (the application (client) id the alias signs
    in with, written straight after the Environment and only when it is not empty), DirectoryRoles,
    EntraIDGroups, AzureRoles (each an array).

    .PARAMETER Path
    Absolute path to the target .psd1 file.

    .EXAMPLE
    Export-OPIMTenantMap -MapData $MapData -Path (Join-Path $HOME '.config/Omnicit.PIM/TenantMap.psd1')
    Serialize the in-memory tenant map hashtable to the default PSD1 configuration file.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param(
        [Parameter(Mandatory)]
        [hashtable]$MapData,

        [Parameter(Mandatory)]
        [string]$Path
    )

    # OPIM-26: every value is written between single quotes, and the tokenizer ends such a string on
    # the straight apostrophe and on U+2018, U+2019, U+201A and U+201B. EscapeSingleQuotedStringContent
    # doubles all five, so the file reads back whatever the alias, the TenantId or a value holds. A
    # missing TenantId ($null) is still written as an empty string.
    $StringBuilder = [System.Text.StringBuilder]::new()
    [void]$StringBuilder.AppendLine('@{')
    foreach ($Kv in $MapData.GetEnumerator() | Sort-Object Key) {
        $ConfigValue = $Kv.Value
        $AliasText = [System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent([string]$Kv.Key)
        [void]$StringBuilder.AppendLine("    '$AliasText' = @{")
        # Support both legacy flat-string format and current nested hashtable/OrderedDictionary
        $TenantIdVal = if ($ConfigValue -is [System.Collections.IDictionary]) { $ConfigValue.TenantId } else { $ConfigValue }
        $TenantIdText = [System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent([string]$TenantIdVal)
        [void]$StringBuilder.AppendLine("        TenantId       = '$TenantIdText'")
        # A12: the cloud of the alias, written only when the entry has one. Install- and
        # Set-OPIMConfiguration leave it out for Global, so a file with no key means the global cloud.
        if ($ConfigValue -is [System.Collections.IDictionary] -and $ConfigValue['Environment']) {
            $EnvironmentText = [System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent([string]$ConfigValue['Environment'])
            [void]$StringBuilder.AppendLine("        Environment    = '$EnvironmentText'")
        }
        # The own client id of the alias, written straight after the cloud and only when the entry has
        # one, so a file with no key means the default client.
        if ($ConfigValue -is [System.Collections.IDictionary] -and $ConfigValue['ClientId']) {
            $ClientIdText = [System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent([string]$ConfigValue['ClientId'])
            [void]$StringBuilder.AppendLine("        ClientId       = '$ClientIdText'")
        }
        if ($ConfigValue -is [System.Collections.IDictionary]) {
            foreach ($RoleKey in 'DirectoryRoles', 'EntraIDGroups', 'AzureRoles') {
                if ($ConfigValue[$RoleKey]) {
                    $RoleValues = ($ConfigValue[$RoleKey] | ForEach-Object {
                            "'" + [System.Management.Automation.Language.CodeGeneration]::EscapeSingleQuotedStringContent([string]$_) + "'"
                        }) -join ', '
                    [void]$StringBuilder.AppendLine("        $(($RoleKey).PadRight(14)) = @($RoleValues)")
                }
            }
        }
        [void]$StringBuilder.AppendLine('    }')
    }
    [void]$StringBuilder.AppendLine('}')

    $StringBuilder.ToString() | Set-Content -Path $Path -Encoding UTF8
}

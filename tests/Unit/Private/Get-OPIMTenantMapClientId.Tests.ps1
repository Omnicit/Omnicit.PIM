BeforeAll {
    Remove-Module Omnicit.PIM -Force -ErrorAction SilentlyContinue
    Import-Module Omnicit.PIM -Force
    . "$PSScriptRoot/../TestHelpers/OPIMTransportTripwire.ps1"
    Install-OPIMTransportTripwire
}

AfterAll {
    try { Assert-OPIMTransportTripwire } finally { Uninstall-OPIMTransportTripwire }
}

Describe 'Get-OPIMTenantMapClientId' {
    Context 'When the entry names no client id' {
        It 'returns $null for <Name>' -ForEach @(
            @{ Name = 'an entry in the old string form'; Entry = 'aaaaaaaa-0000-0000-0000-00000000000a' }
            @{ Name = 'a null entry'; Entry = $null }
            @{ Name = 'a table without the key'; Entry = @{ TenantId = '00000000-0000-0000-0000-000000000001' } }
            @{ Name = 'an ordered table without the key'; Entry = [ordered]@{ TenantId = '00000000-0000-0000-0000-000000000001' } }
            @{ Name = 'an empty ClientId'; Entry = @{ TenantId = '00000000-0000-0000-0000-000000000001'; ClientId = '' } }
            @{ Name = 'a ClientId of white space'; Entry = @{ TenantId = '00000000-0000-0000-0000-000000000001'; ClientId = '  ' } }
            @{ Name = 'a null ClientId'; Entry = @{ TenantId = '00000000-0000-0000-0000-000000000001'; ClientId = $null } }
        ) {
            $ClientId = InModuleScope Omnicit.PIM -Parameters @{ Entry = $Entry } {
                param($Entry)
                Get-OPIMTenantMapClientId -Entry $Entry -TenantAlias 'contoso' -TenantMapPath 'TestDrive:\TenantMap.psd1'
            }
            $ClientId | Should -BeNullOrEmpty
            $null -eq $ClientId | Should -BeTrue
        }
    }

    Context 'When the entry names a client id' {
        It 'returns the client id in its D form for a stored <Name>' -ForEach @(
            @{ Name = 'lower-case GUID'; Stored = '11111111-2222-3333-4444-555555555555' }
            @{ Name = 'upper-case GUID'; Stored = 'AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE' }
            @{ Name = 'mixed-case GUID'; Stored = 'AaAaAaAa-bBbB-cCcC-dDdD-eEeEeEeEeEeE' }
        ) {
            $ClientId = InModuleScope Omnicit.PIM -Parameters @{ Stored = $Stored } {
                param($Stored)
                Get-OPIMTenantMapClientId -Entry @{ TenantId = '00000000-0000-0000-0000-000000000001'; ClientId = $Stored } -TenantAlias 'contoso' -TenantMapPath 'TestDrive:\TenantMap.psd1'
            }
            $ClientId | Should -BeExactly ([guid]$Stored).ToString('D')
            $ClientId | Should -BeExactly $Stored.ToLowerInvariant()
        }

        It 'reads the client id of an ordered table' {
            $ClientId = InModuleScope Omnicit.PIM {
                Get-OPIMTenantMapClientId -Entry ([ordered]@{ TenantId = '00000000-0000-0000-0000-000000000001'; ClientId = '11111111-2222-3333-4444-555555555555' }) -TenantAlias 'contoso'
            }
            $ClientId | Should -BeExactly '11111111-2222-3333-4444-555555555555'
        }

        It 'returns a string, not a GUID object' {
            $ClientId = InModuleScope Omnicit.PIM {
                Get-OPIMTenantMapClientId -Entry @{ ClientId = '11111111-2222-3333-4444-555555555555' } -TenantAlias 'contoso'
            }
            $ClientId | Should -BeOfType [string]
        }

        It 'declares a string as its output' {
            $OutputType = InModuleScope Omnicit.PIM { (Get-Command Get-OPIMTenantMapClientId).OutputType.Type.FullName }
            $OutputType | Should -BeExactly 'System.String'
        }
    }

    Context 'When the entry names a client id that is not a GUID' {
        BeforeAll {
            # Everything the error is made of is read in the module and handed out as plain values, since a
            # module's types are not visible here and the record must be caught where it is thrown.
            $script:Facts = InModuleScope Omnicit.PIM {
                $Result = $null
                $Threw = $false
                $Record = $null
                try {
                    $Result = Get-OPIMTenantMapClientId -Entry @{ TenantId = '00000000-0000-0000-0000-000000000001'; ClientId = 'abc' } `
                        -TenantAlias 'contoso' -TenantMapPath 'TestDrive:\TenantMap.psd1' -ErrorAction Stop
                } catch {
                    $Threw = $true
                    $Record = $PSItem
                }
                [PSCustomObject]@{
                    Threw         = $Threw
                    Result        = $Result
                    Id            = [string]$Record.FullyQualifiedErrorId
                    Category      = [string]$Record.CategoryInfo.Category
                    Target        = $Record.TargetObject
                    ExceptionType = $Record.Exception.GetType().FullName
                    Message       = $Record.Exception.Message
                }
            }
        }

        It 'throws an error with no error id' {
            $script:Facts.Threw | Should -BeTrue
            # An id-less record is named after the command that threw it, and carries nothing else.
            $script:Facts.Id | Should -BeExactly 'Get-OPIMTenantMapClientId'
        }

        It 'throws a terminating error of the category InvalidArgument with the alias as its target' {
            $script:Facts.Category | Should -BeExactly 'InvalidArgument'
            $script:Facts.Target | Should -BeExactly 'contoso'
            $script:Facts.ExceptionType | Should -BeExactly 'System.ArgumentException'
        }

        It 'names the alias, the path and the value, says nothing was signed in and shows the fix' {
            $script:Facts.Message | Should -BeExactly ("Tenant alias 'contoso' in 'TestDrive:\TenantMap.psd1' names the client id 'abc', which is not a GUID, " +
                'so nothing was signed in. Store the application (client) id of the app registration, for example with ' +
                "Set-OPIMConfiguration -TenantAlias 'contoso' -ClientId '00000000-0000-0000-0000-000000000000', or remove it with -ClientId ''.")
        }

        It 'throws instead of returning a value' {
            $script:Facts.Result | Should -BeNullOrEmpty
        }

        It 'refuses <Stored> as not a GUID' -ForEach @(
            @{ Stored = 'not-a-guid' }
            @{ Stored = '11111111-2222-3333-4444-55555555555' }
            @{ Stored = '11111111-2222-3333-4444-555555555555,22222222-2222-3333-4444-555555555555' }
        ) {
            $Outcome = InModuleScope Omnicit.PIM -Parameters @{ Stored = $Stored } {
                param($Stored)
                try {
                    $Value = Get-OPIMTenantMapClientId -Entry @{ ClientId = $Stored } -TenantAlias 'contoso' -TenantMapPath 'TestDrive:\TenantMap.psd1' -ErrorAction Stop
                    "returned $Value"
                } catch {
                    "threw $($PSItem.Exception.Message)"
                }
            }
            $Outcome | Should -BeLike "threw Tenant alias 'contoso' in 'TestDrive:\TenantMap.psd1' names the client id '$Stored', which is not a GUID*"
        }

        It 'suggests a command whose alias is a single-quoted string, doubling every kind of single quote' -ForEach @(
            @{ Alias = 'contoso'; Quoted = "'contoso'" }
            @{ Alias = 'gov cloud'; Quoted = "'gov cloud'" }
            @{ Alias = "o'brien"; Quoted = "'o''brien'" }
            @{ Alias = "partner$([char]0x2019)s"; Quoted = "'partner$([char]0x2019)$([char]0x2019)s'" }
        ) {
            $Message = InModuleScope Omnicit.PIM -Parameters @{ Alias = $Alias } {
                param($Alias)
                try {
                    Get-OPIMTenantMapClientId -Entry @{ ClientId = 'abc' } -TenantAlias $Alias -ErrorAction Stop
                } catch {
                    $PSItem.Exception.Message
                }
            }
            $Message | Should -BeLike "*for example with Set-OPIMConfiguration -TenantAlias $Quoted -ClientId '00000000-0000-0000-0000-000000000000', or remove it*"
            # The suggestion parses as one command whose alias argument is the alias itself.
            $Start = $Message.IndexOf('Set-OPIMConfiguration')
            $Suggested = $Message.Substring($Start, $Message.IndexOf(', or remove it') - $Start)
            $Ast = [System.Management.Automation.Language.Parser]::ParseInput($Suggested, [ref]$null, [ref]$null)
            $Command = $Ast.Find({ param($Node) $Node -is [System.Management.Automation.Language.CommandAst] }, $true)
            $Command.CommandElements[2].Value | Should -BeExactly $Alias
        }

        It 'says the tenant map instead of a path when no path was given' {
            $Message = InModuleScope Omnicit.PIM {
                try {
                    Get-OPIMTenantMapClientId -Entry @{ ClientId = 'abc' } -TenantAlias 'contoso' -ErrorAction Stop
                } catch {
                    $PSItem.Exception.Message
                }
            }
            $Message | Should -BeLike "Tenant alias 'contoso' in the tenant map names the client id 'abc'*"
        }

        It 'reads as the command that writes it when that command passes it on' {
            $Written = InModuleScope Omnicit.PIM {
                function Test-OPIMCaller {
                    [CmdletBinding()]
                    param()
                    try {
                        Get-OPIMTenantMapClientId -Entry @{ ClientId = 'abc' } -TenantAlias 'contoso' -ErrorAction Stop
                    } catch {
                        $PSCmdlet.WriteError($PSItem)
                    }
                }
                $Errs = $null
                Test-OPIMCaller -ErrorVariable Errs -ErrorAction SilentlyContinue
                [string]$Errs[-1].FullyQualifiedErrorId
            }
            $Written | Should -BeExactly 'Test-OPIMCaller'
        }
    }

    Context 'When it runs' {
        It 'reads and writes no module state' {
            InModuleScope Omnicit.PIM {
                $script:_OPIMAuthState = @{ TenantId = 'contoso.onmicrosoft.com'; ClientId = '99999999-0000-0000-0000-000000000000' }
                try {
                    $ClientId = Get-OPIMTenantMapClientId -Entry @{ ClientId = '11111111-2222-3333-4444-555555555555' } -TenantAlias 'contoso'
                    $ClientId | Should -BeExactly '11111111-2222-3333-4444-555555555555'
                    $script:_OPIMAuthState.ClientId | Should -BeExactly '99999999-0000-0000-0000-000000000000'
                    $script:_OPIMAuthState.Count | Should -Be 2
                } finally {
                    $script:_OPIMAuthState = $null
                }
            }
        }
    }
}

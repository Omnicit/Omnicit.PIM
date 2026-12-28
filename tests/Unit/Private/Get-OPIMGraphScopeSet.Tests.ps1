BeforeAll {
    Remove-Module Omnicit.PIM -Force -ErrorAction SilentlyContinue
    Import-Module Omnicit.PIM -Force
    . "$PSScriptRoot/../TestHelpers/OPIMTransportTripwire.ps1"
    Install-OPIMTransportTripwire
}

AfterAll {
    try { Assert-OPIMTransportTripwire } finally { Uninstall-OPIMTransportTripwire }
}

Describe 'Get-OPIMGraphScopeSet' {
    # Ported from Omnicit.EntraRBAC (Get-OERGraphScopeSet, #111) with the module's own PIM scopes. The
    # built-in client keeps today's ReadWrite set, so a tenant that consented it sees no new prompt; an
    # own app registration is consented fresh and gets the narrower set.
    Context 'When the read set is asked for' {
        It "'Read' returns the read set in order" {
            InModuleScope Omnicit.PIM {
                @(Get-OPIMGraphScopeSet -Access 'Read') | Should -Be @(
                    'RoleEligibilitySchedule.Read.Directory'
                    'RoleAssignmentSchedule.Read.Directory'
                    'PrivilegedEligibilitySchedule.Read.AzureADGroup'
                    'PrivilegedAssignmentSchedule.Read.AzureADGroup'
                    'AdministrativeUnit.Read.All'
                    'User.Read'
                )
            }
        }

        It "'Read' -OwnClient returns the same read set" {
            InModuleScope Omnicit.PIM {
                (@(Get-OPIMGraphScopeSet -Access 'Read' -OwnClient) -join '|') |
                    Should -BeExactly (@(Get-OPIMGraphScopeSet -Access 'Read') -join '|')
            }
        }

        It 'holds no write scope in the read set, with or without -OwnClient' {
            InModuleScope Omnicit.PIM {
                @(Get-OPIMGraphScopeSet -Access 'Read' | Where-Object { $_ -match 'Write' }) | Should -BeNullOrEmpty
                @(Get-OPIMGraphScopeSet -Access 'Read' -OwnClient | Where-Object { $_ -match 'Write' }) | Should -BeNullOrEmpty
            }
        }
    }

    Context 'When the read and write set is asked for' {
        It "'ReadWrite' returns the write set in order" {
            InModuleScope Omnicit.PIM {
                @(Get-OPIMGraphScopeSet -Access 'ReadWrite') | Should -Be @(
                    'RoleEligibilitySchedule.ReadWrite.Directory'
                    'RoleAssignmentSchedule.ReadWrite.Directory'
                    'PrivilegedEligibilitySchedule.ReadWrite.AzureADGroup'
                    'PrivilegedAssignmentSchedule.ReadWrite.AzureADGroup'
                    'AdministrativeUnit.Read.All'
                    'User.Read'
                )
            }
        }

        It "'ReadWrite' -OwnClient returns the narrower set" {
            InModuleScope Omnicit.PIM {
                @(Get-OPIMGraphScopeSet -Access 'ReadWrite' -OwnClient) | Should -Be @(
                    'RoleEligibilitySchedule.Read.Directory'
                    'RoleAssignmentSchedule.ReadWrite.Directory'
                    'PrivilegedEligibilitySchedule.Read.AzureADGroup'
                    'PrivilegedAssignmentSchedule.ReadWrite.AzureADGroup'
                    'AdministrativeUnit.Read.All'
                    'User.Read'
                )
            }
        }

        It 'every ReadWrite scope not in the Read set ends in ReadWrite.Directory or ReadWrite.AzureADGroup (<Label>)' -ForEach @(
            @{ Label = 'built-in client'; OwnClient = $false }
            @{ Label = 'own client'; OwnClient = $true }
        ) {
            InModuleScope Omnicit.PIM -Parameters @{ OwnClient = $OwnClient } {
                param([bool]$OwnClient)
                $Read = @(Get-OPIMGraphScopeSet -Access 'Read')
                $Write = @(Get-OPIMGraphScopeSet -Access 'ReadWrite' -OwnClient:$OwnClient)
                $Extra = @($Write | Where-Object { $_ -notin $Read })
                $Extra.Count | Should -BeGreaterThan 0 -Because 'the write set asks for at least one write scope'
                foreach ($Scope in $Extra) {
                    $Scope | Should -Match '\.ReadWrite\.(Directory|AzureADGroup)$'
                }
            }
        }
    }

    Context 'When the command is inspected' {
        It '-Access outside the set is refused by validation' {
            InModuleScope Omnicit.PIM {
                { Get-OPIMGraphScopeSet -Access 'Admin' } | Should -Throw -ErrorId 'ParameterArgumentValidationError,Get-OPIMGraphScopeSet'
            }
        }

        It 'requires -Access' {
            InModuleScope Omnicit.PIM {
                (Get-Command -Name Get-OPIMGraphScopeSet).Parameters['Access'].Attributes.Where({
                        $_ -is [System.Management.Automation.ParameterAttribute] }).Mandatory | Should -Contain $true
            }
        }

        It 'returns strings and declares [string[]] as its output type' {
            InModuleScope Omnicit.PIM {
                Get-OPIMGraphScopeSet -Access 'ReadWrite' | Should -BeOfType ([string])
                @((Get-Command -Name Get-OPIMGraphScopeSet).OutputType.Type) | Should -Be @([string[]])
            }
        }
    }

    Context 'When the source is read' {
        It 'is the only file under source that spells a PIM schedule scope' {
            $SourceRoot = (Resolve-Path -Path (Join-Path -Path $PSScriptRoot -ChildPath '../../../source')).Path
            $Spellers = @(Get-ChildItem -Path $SourceRoot -Recurse -File -Filter '*.ps1' |
                    Where-Object { (Get-Content -LiteralPath $_.FullName -Raw) -match "'(Role|Privileged)(Eligibility|Assignment)Schedule\.Read" } |
                    ForEach-Object { $_.Name } | Sort-Object)
            $Spellers | Should -Be @('Get-OPIMGraphScopeSet.ps1')
        }
    }
}

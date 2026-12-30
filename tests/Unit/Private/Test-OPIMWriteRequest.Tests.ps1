BeforeAll {
    Remove-Module Omnicit.PIM -Force -ErrorAction SilentlyContinue
    Import-Module Omnicit.PIM -Force
    . "$PSScriptRoot/../TestHelpers/OPIMTransportTripwire.ps1"
    Install-OPIMTransportTripwire
}

AfterAll {
    try { Assert-OPIMTransportTripwire } finally { Uninstall-OPIMTransportTripwire }
}

Describe 'Test-OPIMWriteRequest' {
    # The module sends no read as a POST, so GET is its only read: there is no read-action list, and
    # every other method, an empty or unknown one included, is a write (fail closed).
    Context 'When the method is GET' {
        It 'returns $false for GET is a read in any case and with spaces (<Method>, <Transport>)' -ForEach @(
            @{ Method = 'GET'; Transport = 'Graph' }
            @{ Method = 'get'; Transport = 'Graph' }
            @{ Method = 'Get'; Transport = 'Arm' }
            @{ Method = ' GET '; Transport = 'Arm' }
            @{ Method = "`tgEt "; Transport = 'Graph' }
        ) {
            InModuleScope Omnicit.PIM -Parameters @{ M = $Method; T = $Transport } {
                param($M, $T)
                Test-OPIMWriteRequest -Method $M -Uri 'v1.0/roleManagement/directory/roleEligibilitySchedules' -Transport $T | Should -BeFalse
            }
        }
    }

    Context 'When the method is anything but GET' {
        It 'returns $true: POST, PUT, PATCH, DELETE, '''' and $null are writes (<Label>, <Transport>)' -ForEach @(
            @{ Label = 'POST'; Method = 'POST'; Transport = 'Graph' }
            @{ Label = 'post'; Method = 'post'; Transport = 'Graph' }
            @{ Label = 'PUT'; Method = 'PUT'; Transport = 'Arm' }
            @{ Label = 'PATCH'; Method = 'PATCH'; Transport = 'Graph' }
            @{ Label = 'DELETE'; Method = 'DELETE'; Transport = 'Arm' }
            @{ Label = 'delete'; Method = 'delete'; Transport = 'Graph' }
            @{ Label = 'an empty method'; Method = ''; Transport = 'Graph' }
            @{ Label = 'a blank method'; Method = '   '; Transport = 'Arm' }
            @{ Label = 'a null method'; Method = $null; Transport = 'Arm' }
            @{ Label = 'an unknown method'; Method = 'FROBNICATE'; Transport = 'Graph' }
            @{ Label = 'GET with a suffix'; Method = 'GETX'; Transport = 'Arm' }
        ) {
            InModuleScope Omnicit.PIM -Parameters @{ M = $Method; T = $Transport } {
                param($M, $T)
                Test-OPIMWriteRequest -Method $M -Uri '/providers/Microsoft.Authorization/roleAssignmentScheduleRequests/x?api-version=2020-10-01' -Transport $T | Should -BeTrue
            }
        }

        It 'returns a [bool]' {
            $Answer = InModuleScope Omnicit.PIM { Test-OPIMWriteRequest -Method POST -Uri 'v1.0/x' -Transport Graph }
            $Answer | Should -BeOfType ([bool])
        }
    }

    Context 'When the Uri changes' {
        It 'returns the same answer whatever the Uri: the Uri does not change the answer (<Uri>)' -ForEach @(
            @{ Uri = 'v1.0/directoryObjects/getByIds' }
            @{ Uri = 'v1.0/users/x/getMemberGroups' }
            @{ Uri = '/providers/Microsoft.Management/getEntities?api-version=2020-05-01' }
            @{ Uri = 'https://graph.microsoft.com/v1.0/roleManagement/directory/roleAssignmentScheduleRequests' }
            @{ Uri = '' }
            @{ Uri = $null }
        ) {
            InModuleScope Omnicit.PIM -Parameters @{ U = $Uri } {
                param($U)
                foreach ($T in 'Graph', 'Arm') {
                    Test-OPIMWriteRequest -Method POST -Uri $U -Transport $T | Should -BeTrue
                    Test-OPIMWriteRequest -Method GET -Uri $U -Transport $T | Should -BeFalse
                }
            }
        }
    }

    Context 'When it is read as a command' {
        It 'refuses a Transport outside Graph and Arm' {
            InModuleScope Omnicit.PIM {
                { Test-OPIMWriteRequest -Method GET -Uri 'x' -Transport Soap } | Should -Throw
            }
        }

        It 'takes Method, Uri and Transport and no other parameter of its own' {
            $Own = InModuleScope Omnicit.PIM {
                $Common = [System.Management.Automation.Cmdlet]::CommonParameters + [System.Management.Automation.Cmdlet]::OptionalCommonParameters
                @((Get-Command Test-OPIMWriteRequest).Parameters.Keys | Where-Object { $Common -notcontains $_ } | Sort-Object)
            }
            ($Own -join ', ') | Should -BeExactly 'Method, Transport, Uri'
        }
    }
}

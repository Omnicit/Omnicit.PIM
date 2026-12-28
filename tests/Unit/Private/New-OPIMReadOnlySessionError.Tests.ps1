BeforeAll {
    Remove-Module Omnicit.PIM -Force -ErrorAction SilentlyContinue
    Import-Module Omnicit.PIM -Force
    . "$PSScriptRoot/../TestHelpers/OPIMTransportTripwire.ps1"
    Install-OPIMTransportTripwire
}

AfterAll {
    try { Assert-OPIMTransportTripwire } finally { Uninstall-OPIMTransportTripwire }
}

Describe 'New-OPIMReadOnlySessionError' {
    Context 'When it builds the record for a refused write' {
        BeforeAll {
            $script:Record = InModuleScope Omnicit.PIM { New-OPIMReadOnlySessionError -Method 'post' }
        }

        It 'returns the id, category, target and exact message' {
            $script:Record | Should -BeOfType ([System.Management.Automation.ErrorRecord])
            $script:Record.FullyQualifiedErrorId | Should -BeExactly 'ReadOnlySession'
            $script:Record.CategoryInfo.Category | Should -Be ([System.Management.Automation.ErrorCategory]::PermissionDenied)
            $script:Record.TargetObject | Should -BeOfType ([string])
            $script:Record.TargetObject | Should -BeExactly 'POST'
            $script:Record.Exception | Should -BeOfType ([System.Exception])
            $script:Record.Exception.Message | Should -BeExactly (
                'The session was signed in read-only, so the module does not send this POST request. ' +
                'Run Connect-OPIM to sign in with write permissions.')
        }

        It 'writes the method trimmed and in upper case (<Method>)' -ForEach @(
            @{ Method = 'PUT'; Shown = 'PUT' }
            @{ Method = ' delete '; Shown = 'DELETE' }
            @{ Method = 'Patch'; Shown = 'PATCH' }
        ) {
            $Record = InModuleScope Omnicit.PIM -Parameters @{ M = $Method } { param($M) New-OPIMReadOnlySessionError -Method $M }
            $Record.TargetObject | Should -BeExactly $Shown
            $Record.Exception.Message | Should -BeExactly (
                "The session was signed in read-only, so the module does not send this $Shown request. " +
                'Run Connect-OPIM to sign in with write permissions.')
        }

        It 'writes a method holding format characters exactly as given' {
            $Record = InModuleScope Omnicit.PIM { New-OPIMReadOnlySessionError -Method '{0}%s' }
            $Record.Exception.Message | Should -BeLike '*this {0}%S request.*'
        }
    }

    Context 'When the method is empty' {
        It 'returns a record whose empty method reads unknown (<Label>)' -ForEach @(
            @{ Label = 'empty'; Method = '' }
            @{ Label = 'blank'; Method = '   ' }
            @{ Label = 'null'; Method = $null }
        ) {
            $Record = InModuleScope Omnicit.PIM -Parameters @{ M = $Method } { param($M) New-OPIMReadOnlySessionError -Method $M }
            $Record.FullyQualifiedErrorId | Should -BeExactly 'ReadOnlySession'
            $Record.TargetObject | Should -BeExactly 'unknown'
            $Record.Exception.Message | Should -BeExactly (
                'The session was signed in read-only, so the module does not send this unknown request. ' +
                'Run Connect-OPIM to sign in with write permissions.')
        }
    }

    Context 'When the record is read for what it carries' {
        It 'returns a record that carries no Uri or body: the method is the only value' {
            $Record = InModuleScope Omnicit.PIM { New-OPIMReadOnlySessionError -Method 'PUT' }
            $Record.Exception.Message | Should -Not -Match 'https?:|Bearer|v1\.0|api-version|\?|/'
            $Record.Exception.InnerException | Should -BeNullOrEmpty
            $Record.ErrorDetails | Should -BeNullOrEmpty
            $Record.TargetObject | Should -BeExactly 'PUT'
        }

        It 'takes Method and no other parameter of its own' {
            $Own = InModuleScope Omnicit.PIM {
                $Common = [System.Management.Automation.Cmdlet]::CommonParameters + [System.Management.Automation.Cmdlet]::OptionalCommonParameters
                @((Get-Command New-OPIMReadOnlySessionError).Parameters.Keys | Where-Object { $Common -notcontains $_ })
            }
            ($Own -join ', ') | Should -BeExactly 'Method'
        }
    }
}

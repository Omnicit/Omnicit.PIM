BeforeAll {
    Remove-Module Omnicit.PIM -Force -ErrorAction SilentlyContinue
    Import-Module Omnicit.PIM -Force
    . "$PSScriptRoot/../TestHelpers/OPIMTransportTripwire.ps1"
    Install-OPIMTransportTripwire
}

AfterAll {
    try { Assert-OPIMTransportTripwire } finally { Uninstall-OPIMTransportTripwire }
}

Describe 'Test-OPIMSelfDeactivatable' {
    Context 'When the row is an activation' {
        It 'returns true for a directory activation held directly' {
            InModuleScope Omnicit.PIM {
                $Row = [PSCustomObject]@{ assignmentType = 'Activated'; memberType = 'Direct' }
                Test-OPIMSelfDeactivatable -InputObject $Row | Should -BeTrue
            }
        }

        It 'returns true for a directory activation of an eligibility held through a group' {
            InModuleScope Omnicit.PIM {
                # Measured live: the user's own activation of a group-derived eligibility is
                # memberType Group on the instance, and the user deactivates it.
                $Row = [PSCustomObject]@{ assignmentType = 'Activated'; memberType = 'Group' }
                Test-OPIMSelfDeactivatable -InputObject $Row | Should -BeTrue
            }
        }

        It 'returns true for a group activation, written in lower case' {
            InModuleScope Omnicit.PIM {
                $Row = [PSCustomObject]@{ assignmentType = 'activated'; memberType = 'direct'; accessId = 'member' }
                Test-OPIMSelfDeactivatable -InputObject $Row | Should -BeTrue
            }
        }

        It 'returns true for an Azure activation held through a group' {
            InModuleScope Omnicit.PIM {
                $Row = [PSCustomObject]@{ AssignmentType = 'Activated'; MemberType = 'Group'; PrincipalType = 'User' }
                Test-OPIMSelfDeactivatable -InputObject $Row | Should -BeTrue
            }
        }
    }

    Context 'When the row is no activation' {
        It 'returns false for a permanent directory assignment held directly' {
            InModuleScope Omnicit.PIM {
                $Row = [PSCustomObject]@{ assignmentType = 'Assigned'; memberType = 'Direct' }
                Test-OPIMSelfDeactivatable -InputObject $Row | Should -BeFalse
            }
        }

        It 'returns false for a permanent assignment held through a group' {
            InModuleScope Omnicit.PIM {
                $Row = [PSCustomObject]@{ assignmentType = 'Assigned'; memberType = 'Group' }
                Test-OPIMSelfDeactivatable -InputObject $Row | Should -BeFalse
            }
        }

        It 'returns false for a permanent group ownership, written in lower case' {
            InModuleScope Omnicit.PIM {
                $Row = [PSCustomObject]@{ assignmentType = 'assigned'; memberType = 'direct'; accessId = 'owner' }
                Test-OPIMSelfDeactivatable -InputObject $Row | Should -BeFalse
            }
        }

        It 'returns false for a permanent Azure assignment' {
            InModuleScope Omnicit.PIM {
                $Row = [PSCustomObject]@{ AssignmentType = 'Assigned'; MemberType = 'Group'; PrincipalType = 'Group' }
                Test-OPIMSelfDeactivatable -InputObject $Row | Should -BeFalse
            }
        }

        It 'returns false for an eligibility, which has no assignment type' {
            InModuleScope Omnicit.PIM {
                $Row = [PSCustomObject]@{ memberType = 'Direct'; roleDefinitionId = 'role-def-001' }
                Test-OPIMSelfDeactivatable -InputObject $Row | Should -BeFalse
            }
        }

        It 'returns false for a hashtable row' {
            InModuleScope Omnicit.PIM {
                Test-OPIMSelfDeactivatable -InputObject @{ assignmentType = 'Assigned' } | Should -BeFalse
            }
        }

        It 'returns false for null' {
            InModuleScope Omnicit.PIM {
                Test-OPIMSelfDeactivatable -InputObject $null | Should -BeFalse
            }
        }
    }

    Context 'When the row is a hashtable activation' {
        It 'returns true' {
            InModuleScope Omnicit.PIM {
                Test-OPIMSelfDeactivatable -InputObject @{ assignmentType = 'Activated' } | Should -BeTrue
            }
        }
    }
}

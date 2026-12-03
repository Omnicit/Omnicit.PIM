BeforeAll {
    Remove-Module Omnicit.PIM -Force -ErrorAction SilentlyContinue
    Import-Module Omnicit.PIM -Force
    . "$PSScriptRoot/../TestHelpers/OPIMTransportTripwire.ps1"
    Install-OPIMTransportTripwire
}

AfterAll {
    try { Assert-OPIMTransportTripwire } finally { Uninstall-OPIMTransportTripwire }
}

Describe 'Get-OPIMDeactivationRefusal' {
    It 'returns nothing for an activation' {
        InModuleScope Omnicit.PIM {
            $Row = [PSCustomObject]@{ assignmentType = 'Activated'; memberType = 'Group' }
            Get-OPIMDeactivationRefusal -InputObject $Row -Label 'Reader -> Directory' | Should -BeNullOrEmpty
        }
    }

    It 'names a permanent assignment, its state and that no request was sent' {
        InModuleScope Omnicit.PIM {
            $Row = [PSCustomObject]@{ assignmentType = 'Assigned'; memberType = 'Group' }
            Get-OPIMDeactivationRefusal -InputObject $Row -Label 'Directory Readers -> Directory' |
                Should -BeExactly 'Directory Readers -> Directory is a permanent assignment (State Assigned), not an activation, so it is left as it is and no request was sent. It ends when its assignment, or the group membership that gives it, ends.'
        }
    }

    It 'capitalises the lower case state of a group row' {
        InModuleScope Omnicit.PIM {
            $Row = [PSCustomObject]@{ assignmentType = 'assigned'; accessId = 'owner' }
            Get-OPIMDeactivationRefusal -InputObject $Row -Label 'Team - owner' | Should -BeLike '*(State Assigned)*'
        }
    }

    It 'says a row without an assignment type cannot be shown to be an activation' {
        InModuleScope Omnicit.PIM {
            $Row = [PSCustomObject]@{ roleAssignmentScheduleId = 'sched-001' }
            Get-OPIMDeactivationRefusal -InputObject $Row -Label 'Reader -> Directory' |
                Should -BeExactly "Reader -> Directory carries no assignment type, so it cannot be shown to be an activation: it is left as it is and no request was sent. Pipe the rows of the listing's -Activated instead."
        }
    }
}

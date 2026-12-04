BeforeDiscovery {
    # The seven ScriptProperties of Omnicit.PIM.Types.ps1xml that echo a note of their own name
    # (OPIM-48). Without the note they return $null; EndDateTime returns 'Never'.
    $script:NoNoteCases = @(
        @{ TypeName = 'Omnicit.PIM.DirectoryAssignmentScheduleInstance'; Property = 'MemberType'; Expected = $null }
        @{ TypeName = 'Omnicit.PIM.DirectoryAssignmentScheduleInstance'; Property = 'EndDateTime'; Expected = 'Never' }
        @{ TypeName = 'Omnicit.PIM.GroupEligibilitySchedule'; Property = 'AccessId'; Expected = $null }
        @{ TypeName = 'Omnicit.PIM.GroupEligibilitySchedule'; Property = 'MemberType'; Expected = $null }
        @{ TypeName = 'Omnicit.PIM.GroupAssignmentScheduleInstance'; Property = 'AccessId'; Expected = $null }
        @{ TypeName = 'Omnicit.PIM.GroupAssignmentScheduleInstance'; Property = 'AssignmentType'; Expected = $null }
        @{ TypeName = 'Omnicit.PIM.GroupAssignmentScheduleInstance'; Property = 'EndDateTime'; Expected = 'Never' }
    )
    $script:TypeCases = @(
        @{ TypeName = 'Omnicit.PIM.DirectoryAssignmentScheduleInstance' }
        @{ TypeName = 'Omnicit.PIM.GroupEligibilitySchedule' }
        @{ TypeName = 'Omnicit.PIM.GroupAssignmentScheduleInstance' }
    )
    $script:NoteCases = @(
        @{
            TypeName = 'Omnicit.PIM.DirectoryAssignmentScheduleInstance'
            Notes    = @{ id = 'inst-001'; memberType = 'Direct'; endDateTime = '2026-10-10T12:00:00Z' }
            Property = 'MemberType'
            Expected = 'Direct'
        }
        @{
            TypeName = 'Omnicit.PIM.DirectoryAssignmentScheduleInstance'
            Notes    = @{ id = 'inst-001'; memberType = 'Direct'; endDateTime = '2026-10-10T12:00:00Z' }
            Property = 'EndDateTime'
            Expected = '2026-10-10T12:00:00Z'
        }
        @{
            TypeName = 'Omnicit.PIM.GroupEligibilitySchedule'
            Notes    = @{ id = 'elig-001'; accessId = 'member'; memberType = 'Direct' }
            Property = 'AccessId'
            Expected = 'member'
        }
        @{
            TypeName = 'Omnicit.PIM.GroupEligibilitySchedule'
            Notes    = @{ id = 'elig-001'; accessId = 'member'; memberType = 'Direct' }
            Property = 'MemberType'
            Expected = 'Direct'
        }
        @{
            TypeName = 'Omnicit.PIM.GroupAssignmentScheduleInstance'
            Notes    = @{ id = 'inst-002'; accessId = 'owner'; assignmentType = 'Activated'; endDateTime = '2026-10-10T12:00:00Z' }
            Property = 'AccessId'
            Expected = 'owner'
        }
        @{
            TypeName = 'Omnicit.PIM.GroupAssignmentScheduleInstance'
            Notes    = @{ id = 'inst-002'; accessId = 'owner'; assignmentType = 'Activated'; endDateTime = '2026-10-10T12:00:00Z' }
            Property = 'AssignmentType'
            Expected = 'Activated'
        }
        @{
            TypeName = 'Omnicit.PIM.GroupAssignmentScheduleInstance'
            Notes    = @{ id = 'inst-002'; accessId = 'owner'; assignmentType = 'Activated'; endDateTime = '2026-10-10T12:00:00Z' }
            Property = 'EndDateTime'
            Expected = '2026-10-10T12:00:00Z'
        }
    )
    $script:NullEndCases = @(
        @{
            TypeName = 'Omnicit.PIM.DirectoryAssignmentScheduleInstance'
            Notes    = @{ id = 'inst-003'; memberType = 'Direct'; endDateTime = $null }
        }
        @{
            TypeName = 'Omnicit.PIM.GroupAssignmentScheduleInstance'
            Notes    = @{ id = 'inst-004'; accessId = 'member'; assignmentType = 'Assigned'; endDateTime = $null }
        }
    )
}

BeforeAll {
    Remove-Module Omnicit.PIM -Force -ErrorAction SilentlyContinue
    Import-Module Omnicit.PIM -Force
    . "$PSScriptRoot/../TestHelpers/OPIMTransportTripwire.ps1"
    Install-OPIMTransportTripwire
}

AfterAll {
    try { Assert-OPIMTransportTripwire } finally { Uninstall-OPIMTransportTripwire }
}

Describe 'Omnicit.PIM.Types.ps1xml' {
    BeforeAll {
        # A typed fake: a PSCustomObject that carries the given notes and the module's type name.
        function New-TypedFake {
            param(
                [string]$TypeName,
                [hashtable]$Notes
            )
            $Fake = [PSCustomObject]$Notes
            $Fake.PSObject.TypeNames.Insert(0, $TypeName)
            $Fake
        }
    }

    # The type data is read from the module's own load (suffix.ps1), so these tests also prove that
    # the Types file still loads: without it the 'Never' of EndDateTime would not be there.
    Context 'When an object lacks the notes its ScriptProperties echo' {
        # An object's own note of the same name shadows a ScriptProperty of that name, so these
        # ScriptProperties run only on an object without the note (a hand-built object, a test
        # fake). A property that read $this.<its own name> there would call itself until the stack
        # overflowed and the process died.
        It 'returns <Expected> from <Property> of a <TypeName> without the note' -ForEach $script:NoNoteCases {
            $Fake = New-TypedFake -TypeName $TypeName -Notes @{ id = 'fake-001' }
            $Value = $Fake.$Property
            if ($null -eq $Expected) {
                $null -eq $Value | Should -BeTrue -Because 'without the note the echo returns $null, not an empty string'
            } else {
                $Value | Should -BeExactly $Expected
            }
        }

        It 'formats a <TypeName> without the notes as a table' -ForEach $script:TypeCases {
            $Fake = New-TypedFake -TypeName $TypeName -Notes @{ id = 'fake-001' }
            $Text = $Fake | Format-Table | Out-String -Width 200
            $Text | Should -Not -BeNullOrEmpty
            # The portal-parity views show Membership for every eligibility and active row.
            $Text | Should -Match 'Membership'
        }

        It 'formats a <TypeName> without the notes as a list' -ForEach $script:TypeCases {
            $Fake = New-TypedFake -TypeName $TypeName -Notes @{ id = 'fake-001' }
            $Text = $Fake | Format-List | Out-String -Width 200
            $Text | Should -Not -BeNullOrEmpty
            $Text | Should -Match 'EndDateTime'
        }
    }

    Context 'When an object carries the notes its ScriptProperties echo' {
        # The note shadows the ScriptProperty, so the value is the note's own, as for every object
        # the module returns.
        It 'returns <Expected> from <Property> of a <TypeName> with the note' -ForEach $script:NoteCases {
            $Fake = New-TypedFake -TypeName $TypeName -Notes $Notes
            $Fake.$Property | Should -BeExactly $Expected
        }

        It 'returns null from EndDateTime of a <TypeName> whose endDateTime note is null' -ForEach $script:NullEndCases {
            $Fake = New-TypedFake -TypeName $TypeName -Notes $Notes
            $null -eq $Fake.EndDateTime | Should -BeTrue -Because 'the null note shadows the ScriptProperty, so the value is $null, not an empty string'
        }

        It 'formats a <TypeName> with the notes as a table' -ForEach $script:NoteCases.Where({ $_.Property -eq 'EndDateTime' }) {
            $Fake = New-TypedFake -TypeName $TypeName -Notes $Notes
            $Text = $Fake | Format-Table | Out-String -Width 200
            $Text | Should -Not -BeNullOrEmpty
            # The portal-parity views show Membership for every eligibility and active row.
            $Text | Should -Match 'Membership'
        }
    }

    Context 'When a row is shown with the portal''s columns (portal parity)' {
        It 'capitalises the membership of a <TypeName>' -ForEach @(
            @{ TypeName = 'Omnicit.PIM.DirectoryEligibilitySchedule'; Notes = @{ memberType = 'Group' }; Expected = 'Group' }
            @{ TypeName = 'Omnicit.PIM.DirectoryAssignmentScheduleInstance'; Notes = @{ memberType = 'Direct' }; Expected = 'Direct' }
            @{ TypeName = 'Omnicit.PIM.GroupEligibilitySchedule'; Notes = @{ memberType = 'direct' }; Expected = 'Direct' }
            @{ TypeName = 'Omnicit.PIM.GroupAssignmentScheduleInstance'; Notes = @{ memberType = 'direct' }; Expected = 'Direct' }
            @{ TypeName = 'Omnicit.PIM.AzureEligibilitySchedule'; Notes = @{ MemberType = 'Inherited' }; Expected = 'Inherited' }
            @{ TypeName = 'Omnicit.PIM.AzureAssignmentScheduleInstance'; Notes = @{ MemberType = 'Group' }; Expected = 'Group' }
        ) {
            (New-TypedFake -TypeName $TypeName -Notes $Notes).Membership | Should -BeExactly $Expected
        }

        It 'capitalises the state of a <TypeName>' -ForEach @(
            @{ TypeName = 'Omnicit.PIM.DirectoryAssignmentScheduleInstance'; Notes = @{ assignmentType = 'Assigned' }; Expected = 'Assigned' }
            @{ TypeName = 'Omnicit.PIM.GroupAssignmentScheduleInstance'; Notes = @{ assignmentType = 'activated' }; Expected = 'Activated' }
            @{ TypeName = 'Omnicit.PIM.GroupAssignmentScheduleInstance'; Notes = @{ assignmentType = 'assigned' }; Expected = 'Assigned' }
            @{ TypeName = 'Omnicit.PIM.AzureAssignmentScheduleInstance'; Notes = @{ AssignmentType = 'Activated' }; Expected = 'Activated' }
        ) {
            (New-TypedFake -TypeName $TypeName -Notes $Notes).State | Should -BeExactly $Expected
        }

        It 'returns the end of a <TypeName> as a local time' -ForEach @(
            @{ TypeName = 'Omnicit.PIM.DirectoryAssignmentScheduleInstance'; Notes = @{ endDateTime = '2026-10-10T12:00:00Z' } }
            @{ TypeName = 'Omnicit.PIM.GroupAssignmentScheduleInstance'; Notes = @{ endDateTime = '2026-10-10T12:00:00Z' } }
            @{ TypeName = 'Omnicit.PIM.AzureAssignmentScheduleInstance'; Notes = @{ EndDateTime = [datetime]::new(2026, 10, 10, 12, 0, 0, [System.DateTimeKind]::Utc) } }
            @{ TypeName = 'Omnicit.PIM.DirectoryEligibilitySchedule'; Notes = @{ scheduleInfo = @{ expiration = @{ type = 'afterDateTime'; endDateTime = '2026-10-10T12:00:00Z' } } } }
            @{ TypeName = 'Omnicit.PIM.GroupEligibilitySchedule'; Notes = @{ scheduleInfo = @{ expiration = @{ type = 'afterDateTime'; endDateTime = '2026-10-10T12:00:00Z' } } } }
        ) {
            $End = (New-TypedFake -TypeName $TypeName -Notes $Notes).EndTime
            $End | Should -BeOfType [datetime]
            $End.ToUniversalTime() | Should -Be ([datetime]::new(2026, 10, 10, 12, 0, 0, [System.DateTimeKind]::Utc))
        }

        It 'returns no end for a permanent <TypeName>' -ForEach @(
            @{ TypeName = 'Omnicit.PIM.DirectoryAssignmentScheduleInstance'; Notes = @{ endDateTime = $null } }
            @{ TypeName = 'Omnicit.PIM.AzureAssignmentScheduleInstance'; Notes = @{ EndDateTime = $null } }
            @{ TypeName = 'Omnicit.PIM.DirectoryEligibilitySchedule'; Notes = @{ scheduleInfo = @{ expiration = @{ type = 'noExpiration'; endDateTime = $null } } } }
            @{ TypeName = 'Omnicit.PIM.GroupEligibilitySchedule'; Notes = @{ id = 'no-schedule' } }
        ) {
            $null -eq (New-TypedFake -TypeName $TypeName -Notes $Notes).EndTime | Should -BeTrue
        }

        It 'names the Azure resource type as the portal does' -ForEach @(
            @{ ScopeType = 'subscription'; Expected = 'Subscription' }
            @{ ScopeType = 'resourcegroup'; Expected = 'Resource group' }
            @{ ScopeType = 'managementgroup'; Expected = 'Management group' }
            @{ ScopeType = 'resource'; Expected = 'Resource' }
        ) {
            (New-TypedFake -TypeName 'Omnicit.PIM.AzureEligibilitySchedule' -Notes @{ ScopeType = $ScopeType }).ResourceType | Should -BeExactly $Expected
        }

        It 'names the group an Azure row is held through, and nothing for a user' {
            (New-TypedFake -TypeName 'Omnicit.PIM.AzureEligibilitySchedule' -Notes @{ PrincipalType = 'Group'; PrincipalDisplayName = 'Ops Team' }).ViaGroup | Should -BeExactly 'Ops Team'
            $null -eq (New-TypedFake -TypeName 'Omnicit.PIM.AzureAssignmentScheduleInstance' -Notes @{ PrincipalType = 'User'; PrincipalDisplayName = 'Jane Doe' }).ViaGroup | Should -BeTrue
        }

        It 'shows a permanent group-held directory assignment as the portal does, without the principal' {
            $Fake = New-TypedFake -TypeName 'Omnicit.PIM.DirectoryAssignmentScheduleInstance' -Notes @{
                id = 'perm-001'; directoryScopeId = '/'; memberType = 'Group'; assignmentType = 'Assigned'; endDateTime = $null
                roleDefinition = [PSCustomObject]@{ displayName = 'Directory Readers' }; principal = [PSCustomObject]@{ displayName = 'Jane Doe' }
            }
            $Text = $Fake | Format-Table | Out-String -Width 200
            $Text | Should -Match 'Role\s+Scope\s+Membership\s+State\s+End time'
            $Text | Should -Match 'Directory Readers\s+Directory\s+Group\s+Assigned\s+Permanent'
            $Text | Should -Not -Match 'Jane Doe'
        }

        It 'shows a group ownership with the portal''s role name' {
            $Fake = New-TypedFake -TypeName 'Omnicit.PIM.GroupAssignmentScheduleInstance' -Notes @{
                id = 'perm-grp-001'; accessId = 'owner'; memberType = 'direct'; assignmentType = 'assigned'; endDateTime = $null
                group = [PSCustomObject]@{ displayName = 'Team' }
            }
            $Text = $Fake | Format-Table | Out-String -Width 200
            $Text | Should -Match 'Team\s+Owner\s+Direct\s+Assigned\s+Permanent'
        }

        It 'shows an Azure row with its resource type and condition' {
            $Fake = New-TypedFake -TypeName 'Omnicit.PIM.AzureAssignmentScheduleInstance' -Notes @{
                Name = 'inst-001'; RoleDefinitionDisplayName = 'Monitoring Reader'; ScopeDisplayName = 'rg-two'; ScopeType = 'resourcegroup'
                MemberType = 'Group'; AssignmentType = 'Assigned'; Condition = $null; EndDateTime = $null
            }
            $Text = $Fake | Format-Table | Out-String -Width 250
            $Text | Should -Match 'Role\s+Resource\s+Resource type\s+Membership\s+Condition\s+State\s+End time'
            $Text | Should -Match 'Monitoring Reader\s+rg-two\s+Resource group\s+Group\s+None\s+Assigned\s+Permanent'
        }
    }
}

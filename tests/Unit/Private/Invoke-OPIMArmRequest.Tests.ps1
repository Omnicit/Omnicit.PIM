BeforeAll {
    Remove-Module Omnicit.PIM -Force -ErrorAction SilentlyContinue
    Import-Module Omnicit.PIM -Force
    . "$PSScriptRoot/../TestHelpers/OPIMTransportTripwire.ps1"
    Install-OPIMTransportTripwire
    . "$PSScriptRoot/../TestHelpers/OPIMTestToken.ps1"

    # The session's tenant and account, and another of each. Digit- and letter-repeat placeholders:
    # none is a version-4 id.
    $SessionTenant = '22222222-2222-2222-2222-222222222222'
    $OtherTenant = '33333333-3333-3333-3333-333333333333'
    $SessionAccount = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
    $OtherAccount = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb'

    # The root-scope eligibility listing: '' is the prefix of the scope '/'.
    $ListPath = '/providers/Microsoft.Authorization/roleEligibilitySchedules?$filter=asTarget()&api-version=2020-10-01'

    # An ARM token as Initialize-OPIMAuth keeps it: a SecureString of a NOT-A-REAL-TOKEN fixture.
    function script:New-ArmTestToken {
        param(
            [string]$TenantId = '22222222-2222-2222-2222-222222222222',
            [string]$ObjectId = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
        )
        [System.Net.NetworkCredential]::new('', (New-OPIMTestAccessToken -TenantId $TenantId -ObjectId $ObjectId)).SecurePassword
    }

    # The auth state of a module sign-in with an ARM token for the session's tenant and account. A
    # cmdlet's own sign-in is ReadWrite, so the state may send a write; the access gate's context
    # changes Access where it tests the gate.
    function script:New-ArmTestState {
        param([AllowNull()]$ArmToken = (New-ArmTestToken))
        @{
            Access           = 'ReadWrite'
            TenantId         = 'contoso.onmicrosoft.com'
            TokenTenantId    = '22222222-2222-2222-2222-222222222222'
            ObjectId         = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
            ArmToken         = $ArmToken
            ArmTokenExpiry   = [DateTime]::UtcNow.AddHours(1)
            ArmTokenTenantId = '22222222-2222-2222-2222-222222222222'
            ArmTokenObjectId = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'
            ArmResourceUrl   = 'https://management.azure.com'
        }
    }

    function script:Set-ArmTestState {
        param([AllowNull()]$State)
        & (Get-Module Omnicit.PIM) { param($S) $script:_OPIMAuthState = $S } $State
    }

    # Replaces the state's ARM token, as a refresh or another sign-in in the process would.
    function script:Set-ArmTestToken {
        param([string]$TenantId, [string]$ObjectId)
        $Token = New-ArmTestToken -TenantId $TenantId -ObjectId $ObjectId
        & (Get-Module Omnicit.PIM) { param($T) $script:_OPIMAuthState['ArmToken'] = $T } $Token
    }

    # Latches the innermost frame of the named command on the current call stack, as Lock-OPIMSignIn
    # latches the command that called Initialize-OPIMAuth. The 401 refresh calls Initialize-OPIMAuth
    # from Invoke-OPIMArmWithRefresh, so a refused refresh latches that frame. A Pester mock body runs
    # several frames further in than that caller, so a mock of Initialize-OPIMAuth cannot call
    # Lock-OPIMSignIn itself.
    function script:Lock-NamedFrame {
        param([Parameter(Mandatory)][string]$Name)
        $Frame = @(Get-PSCallStack | Where-Object { $null -ne $_.InvocationInfo -and $_.InvocationInfo.MyCommand.Name -eq $Name })[0]
        if ($null -eq $Frame) { throw "Lock-NamedFrame: no frame of '$Name' is on the call stack." }
        & (Get-Module Omnicit.PIM) {
            param($Invocation)
            if ($null -eq $script:_OPIMSignInLatch) {
                $script:_OPIMSignInLatch = [System.Runtime.CompilerServices.ConditionalWeakTable[object, object]]::new()
            }
            $script:_OPIMSignInLatch.AddOrUpdate($Invocation, $true)
        } $Frame.InvocationInfo
    }

    # Runs a script in Omnicit.PIM's scope in a nested pipeline of this runspace and returns what it
    # wrote, and the ids of the records it added to $global:Error. Pester runs every It inside a try,
    # and while any try is up the call stack a throw always propagates; a nested pipeline has none
    # above it, so it shows what a caller outside any try receives: under -ErrorAction
    # SilentlyContinue a function carries on past its own throw, and a throw inside a catch resumes
    # after that try. The mocks stay in force, since the nested pipeline shares this runspace and the
    # module's session state. SilentlyContinue keeps a record off the error stream, not out of
    # $global:Error, which is read from its newest entry back to the entry that was newest before
    # the run (by reference, so a full $Error list still reads right). The nested script starts from
    # $ErrorActionPreference = 'Continue', a console's default, so the GLOBAL preference of a
    # shell: pwsh step (Stop) does not reach it.
    function script:Invoke-OutsideAnyTry {
        param([Parameter(Mandatory)][string]$Script)
        $Marker = if ($global:Error.Count -gt 0) { $global:Error[0] } else { $null }
        $Shell = [powershell]::Create([System.Management.Automation.RunspaceMode]::CurrentRunspace)
        try {
            $null = $Shell.AddScript('param($Module) & $Module { $ErrorActionPreference = ''Continue''; ' + $Script + '}').AddArgument((Get-Module Omnicit.PIM))
            $Output = $Shell.Invoke()
            $Added = foreach ($Record in @($global:Error)) {
                if ($null -ne $Marker -and [object]::ReferenceEquals($Record, $Marker)) { break }
                $Record
            }
            [pscustomobject]@{
                Output   = @($Output | Where-Object { $null -ne $_ })
                ErrorIds = @($Added | ForEach-Object { [string]$_.FullyQualifiedErrorId })
            }
        } finally {
            $Shell.Dispose()
        }
    }
}

AfterAll {
    try { Assert-OPIMTransportTripwire } finally { Uninstall-OPIMTransportTripwire }
}

Describe 'Invoke-OPIMArmRequest' {
    BeforeAll {
        # Never a real sign-in and never a real wait: every test that reaches either overrides these.
        Mock -ModuleName Omnicit.PIM Initialize-OPIMAuth {}
        Mock -ModuleName Omnicit.PIM Start-Sleep {}
    }
    BeforeEach {
        Set-ArmTestState -State (New-ArmTestState)
        InModuleScope Omnicit.PIM { $script:_OPIMSignInLatch = $null }
    }
    AfterAll {
        InModuleScope Omnicit.PIM {
            $script:_OPIMAuthState = $null
            $script:_OPIMSignInLatch = $null
        }
    }

    Context 'When the request succeeds' {
        It 'returns the parsed JSON body' {
            InModuleScope Omnicit.PIM {
                Mock Invoke-WebRequest {
                    [PSCustomObject]@{ StatusCode = 200; Content = '{"value":[{"id":"/subscriptions/22222222-2222-2222-2222-222222222222"}]}' }
                }
                $Result = Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01'
                @($Result.value)[0].id | Should -BeExactly '/subscriptions/22222222-2222-2222-2222-222222222222'
                Should -Invoke Invoke-WebRequest -Times 1 -Exactly -Scope It -ParameterFilter {
                    $Method -eq 'GET' -and
                    $Uri.OriginalString -ceq 'https://management.azure.com/subscriptions?api-version=2022-12-01' -and
                    $SkipHttpErrorCheck -eq $true
                }
            }
        }

        It 'hands the session''s own SecureString to -Token with -Authentication Bearer, and sets no Authorization header' {
            InModuleScope Omnicit.PIM {
                $script:_OPIMTestSentToken = $null
                Mock Invoke-WebRequest {
                    $script:_OPIMTestSentToken = $Token
                    [PSCustomObject]@{ StatusCode = 200; Content = '{}' }
                }
                $null = Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01'
                Should -Invoke Invoke-WebRequest -Times 1 -Exactly -Scope It -ParameterFilter {
                    $Authentication -eq 'Bearer' -and
                    $Token -is [securestring] -and
                    $null -eq $Headers
                }
                # The very object the state holds: the module never made a plaintext copy to send.
                [object]::ReferenceEquals($script:_OPIMTestSentToken, $script:_OPIMAuthState['ArmToken']) | Should -BeTrue
                $script:_OPIMTestSentToken = $null
            }
        }

        It 'serializes -Body to a JSON payload with the json content type, in UTF-8' {
            InModuleScope Omnicit.PIM {
                Mock Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 201; Content = '{"id":"x"}' } }
                $null = Invoke-OPIMArmRequest -Method PUT -Path '/x?api-version=2020-10-01' -Body @{ properties = @{ principalId = 'p1'; scheduleInfo = @{ expiration = @{ type = 'AfterDuration' } } } }
                Should -Invoke Invoke-WebRequest -Times 1 -Exactly -Scope It -ParameterFilter {
                    $Method -eq 'PUT' -and
                    ($Body | ConvertFrom-Json).properties.principalId -eq 'p1' -and
                    ($Body | ConvertFrom-Json).properties.scheduleInfo.expiration.type -eq 'AfterDuration' -and
                    $ContentType -ceq 'application/json; charset=utf-8'
                }
            }
        }

        It 'sends no body and no content type without -Body' {
            InModuleScope Omnicit.PIM {
                Mock Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 200; Content = '{}' } }
                $null = Invoke-OPIMArmRequest -Path '/x?api-version=2020-10-01'
                Should -Invoke Invoke-WebRequest -Times 1 -Exactly -Scope It -ParameterFilter {
                    $null -eq $Body -and -not $ContentType
                }
            }
        }

        It 'returns $null for an empty 204 response' {
            InModuleScope Omnicit.PIM {
                Mock Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 204; Content = '' } }
                Invoke-OPIMArmRequest -Method DELETE -Path '/x?api-version=2020-10-01' | Should -BeNullOrEmpty
            }
        }

        It 'requests the root scope without a double slash (<Name>)' -ForEach @(
            @{ Name = 'a resource url without a trailing slash'; Url = 'https://management.azure.com' }
            @{ Name = 'a resource url with a trailing slash'; Url = 'https://management.azure.com/' }
        ) {
            $State = New-ArmTestState
            $State.ArmResourceUrl = $Url
            Set-ArmTestState -State $State
            InModuleScope Omnicit.PIM -Parameters @{ ListPath = $ListPath } {
                param($ListPath)
                Mock Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 200; Content = '{"value":[]}' } }
                $null = Invoke-OPIMArmRequest -Path $ListPath
                Should -Invoke Invoke-WebRequest -Times 1 -Exactly -Scope It -ParameterFilter {
                    $Uri.OriginalString -ceq 'https://management.azure.com/providers/Microsoft.Authorization/roleEligibilitySchedules?$filter=asTarget()&api-version=2020-10-01'
                }
            }
        }

        It 'sends to the session''s ArmResourceUrl' {
            $State = New-ArmTestState
            $State.ArmResourceUrl = 'https://management.contoso.com/'
            Set-ArmTestState -State $State
            InModuleScope Omnicit.PIM {
                Mock Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 200; Content = '{}' } }
                $null = Invoke-OPIMArmRequest -Path '/x?api-version=2020-10-01'
                Should -Invoke Invoke-WebRequest -Times 1 -Exactly -Scope It -ParameterFilter {
                    $Uri.OriginalString -ceq 'https://management.contoso.com/x?api-version=2020-10-01'
                }
            }
        }

        It 'sends to https://management.azure.com when the state records no ArmResourceUrl (<Name>)' -ForEach @(
            @{ Name = 'no key'; Remove = $true; Url = $null }
            @{ Name = 'a null value'; Remove = $false; Url = $null }
            @{ Name = 'an empty value'; Remove = $false; Url = '' }
        ) {
            $State = New-ArmTestState
            if ($Remove) { $State.Remove('ArmResourceUrl') } else { $State.ArmResourceUrl = $Url }
            Set-ArmTestState -State $State
            InModuleScope Omnicit.PIM {
                Mock Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 200; Content = '{}' } }
                $null = Invoke-OPIMArmRequest -Path '/x?api-version=2020-10-01'
                Should -Invoke Invoke-WebRequest -Times 1 -Exactly -Scope It -ParameterFilter {
                    $Uri.OriginalString -ceq 'https://management.azure.com/x?api-version=2020-10-01'
                }
            }
        }

        It 'sends to https://management.azure.com for a state with no ArmResourceUrl and the cloud <Name>' -ForEach @(
            @{ Name = 'Global'; Cloud = 'Global' }
            @{ Name = 'a null value'; Cloud = $null }
            @{ Name = 'an empty value'; Cloud = '' }
        ) {
            $State = New-ArmTestState
            $State.Remove('ArmResourceUrl')
            $State.Environment = $Cloud
            Set-ArmTestState -State $State
            InModuleScope Omnicit.PIM {
                Mock Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 200; Content = '{}' } }
                $null = Invoke-OPIMArmRequest -Path '/x?api-version=2020-10-01'
                Should -Invoke Invoke-WebRequest -Times 1 -Exactly -Scope It -ParameterFilter {
                    $Uri.OriginalString -ceq 'https://management.azure.com/x?api-version=2020-10-01'
                }
            }
        }

        It 'sends to the ARM host of the state''s cloud when the state records no ArmResourceUrl (<Name>)' -ForEach @(
            @{ Name = 'USGov, no key'; Cloud = 'USGov'; Remove = $true; Url = $null; Expected = 'https://management.usgovcloudapi.net/x?api-version=2020-10-01' }
            @{ Name = 'USGov, a null value'; Cloud = 'USGov'; Remove = $false; Url = $null; Expected = 'https://management.usgovcloudapi.net/x?api-version=2020-10-01' }
            @{ Name = 'USGov, an empty value'; Cloud = 'USGov'; Remove = $false; Url = ''; Expected = 'https://management.usgovcloudapi.net/x?api-version=2020-10-01' }
            @{ Name = 'USGovDoD'; Cloud = 'USGovDoD'; Remove = $true; Url = $null; Expected = 'https://management.usgovcloudapi.net/x?api-version=2020-10-01' }
            @{ Name = 'China'; Cloud = 'China'; Remove = $true; Url = $null; Expected = 'https://management.chinacloudapi.cn/x?api-version=2020-10-01' }
            @{ Name = 'a cloud in another letter case'; Cloud = 'usgov'; Remove = $true; Url = $null; Expected = 'https://management.usgovcloudapi.net/x?api-version=2020-10-01' }
        ) {
            # Defence in depth: every state Initialize-OPIMAuth builds with an ARM token records its
            # ArmResourceUrl, but a state without one takes the host of its own cloud, never the global
            # host for a sovereign session.
            $State = New-ArmTestState
            if ($Remove) { $State.Remove('ArmResourceUrl') } else { $State.ArmResourceUrl = $Url }
            $State.Environment = $Cloud
            Set-ArmTestState -State $State
            InModuleScope Omnicit.PIM -Parameters @{ Expected = $Expected } {
                param($Expected)
                Mock Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 200; Content = '{}' } }
                $null = Invoke-OPIMArmRequest -Path '/x?api-version=2020-10-01'
                Should -Invoke Invoke-WebRequest -Times 1 -Exactly -Scope It -ParameterFilter {
                    $Uri.OriginalString -ceq $Expected
                }
            }
        }

        It 'prefers the state''s ArmResourceUrl to the host of its cloud' {
            $State = New-ArmTestState
            $State.Environment = 'USGov'
            $State.ArmResourceUrl = 'https://management.contoso.com/'
            Set-ArmTestState -State $State
            InModuleScope Omnicit.PIM {
                Mock Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 200; Content = '{}' } }
                $null = Invoke-OPIMArmRequest -Path '/x?api-version=2020-10-01'
                Should -Invoke Invoke-WebRequest -Times 1 -Exactly -Scope It -ParameterFilter {
                    $Uri.OriginalString -ceq 'https://management.contoso.com/x?api-version=2020-10-01'
                }
            }
        }

        It 'sends nothing, and does not fall back to the global host, for a state whose cloud is unknown and which records no ArmResourceUrl' {
            $State = New-ArmTestState
            $State.Remove('ArmResourceUrl')
            $State.Environment = 'Atlantis'
            Set-ArmTestState -State $State
            $Caught = InModuleScope Omnicit.PIM {
                Mock Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 200; Content = '{}' } }
                try { $null = Invoke-OPIMArmRequest -Path '/x?api-version=2020-10-01' } catch { $PSItem }
            }
            Should -Invoke -ModuleName Omnicit.PIM Invoke-WebRequest -Times 0 -Scope It
            $Caught | Should -Not -BeNullOrEmpty
            $Caught.Exception.Message | Should -BeLike "*no endpoint table entry for the cloud 'Atlantis'*"
        }
    }

    Context 'When Azure Resource Manager answers with an error' {
        It 'throws a converted ErrorRecord on a non-2xx response' {
            InModuleScope Omnicit.PIM {
                Mock Invoke-WebRequest {
                    [PSCustomObject]@{ StatusCode = 403; Content = '{"error":{"code":"AuthorizationFailed","message":"denied"}}' }
                }
                $Caught = $null
                try { $null = Invoke-OPIMArmRequest -Path '/x?api-version=2020-10-01' } catch { $Caught = $PSItem }
                $Caught.FullyQualifiedErrorId | Should -BeExactly 'AuthorizationFailed'
                $Caught.Exception.Message | Should -BeExactly 'AuthorizationFailed: denied'
                $Caught.TargetObject | Should -BeExactly '/x?api-version=2020-10-01'
                Should -Invoke Invoke-WebRequest -Times 1 -Exactly -Scope It
            }
        }

        It 'throws ArmTransportError for an error answer without an ARM error code' {
            InModuleScope Omnicit.PIM {
                Mock Invoke-WebRequest {
                    [PSCustomObject]@{ StatusCode = 502; Content = '<html><body>Bad Gateway</body></html>' }
                }
                $Caught = $null
                try { $null = Invoke-OPIMArmRequest -Path '/x?api-version=2020-10-01' } catch { $Caught = $PSItem }
                $Caught.FullyQualifiedErrorId | Should -BeExactly 'ArmTransportError'
                $Caught.Exception.Message | Should -BeExactly 'HTTP 502: Azure Resource Manager returned no error code.'
            }
        }

        It 'converts a non-2xx response that carries headers' {
            InModuleScope Omnicit.PIM {
                Mock Invoke-WebRequest {
                    [PSCustomObject]@{
                        StatusCode = 403
                        Content    = '{"error":{"code":"AuthorizationFailed","message":"denied"}}'
                        Headers    = @{ 'x-ms-request-id' = @('r1'); 'Authorization' = @('Bearer NOT-A-REAL-TOKEN') }
                    }
                }
                { Invoke-OPIMArmRequest -Path '/x?api-version=2020-10-01' } | Should -Throw -ErrorId 'AuthorizationFailed'
            }
        }

        It 'wraps a transport-level exception as ArmTransportError without chaining or leaving the raw record' {
            InModuleScope Omnicit.PIM {
                $script:_OPIMTestTransportException = [System.Exception]::new('No such host is known.')
                Mock Invoke-WebRequest { throw $script:_OPIMTestTransportException }

                $Caught = $null
                try {
                    $null = Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01'
                } catch {
                    Remove-OPIMErrorRecord -Record $PSItem
                    $Caught = $PSItem
                }

                $Caught.FullyQualifiedErrorId | Should -BeExactly 'ArmTransportError'
                $Caught.CategoryInfo.Category | Should -Be ([System.Management.Automation.ErrorCategory]::ConnectionError)
                $Caught.TargetObject | Should -BeExactly '/subscriptions'
                $Caught.Exception.Message | Should -BeExactly 'Azure Resource Manager request failed before a response was received: No such host is known.'
                $Caught.Exception.InnerException | Should -BeNullOrEmpty
                @($global:Error | Where-Object { [object]::ReferenceEquals($PSItem.Exception, $script:_OPIMTestTransportException) }) |
                    Should -BeNullOrEmpty
                Should -Invoke Invoke-WebRequest -Times 1 -Exactly -Scope It
                $script:_OPIMTestTransportException = $null
            }
        }
    }

    Context 'When Azure Resource Manager rejects the token (401)' {
        It 'refreshes with Initialize-OPIMAuth -IncludeARM -ForceRefresh and retries once' {
            InModuleScope Omnicit.PIM {
                $script:ArmCallCount = 0
                Mock Initialize-OPIMAuth {}
                Mock Invoke-WebRequest {
                    $script:ArmCallCount++
                    if ($script:ArmCallCount -eq 1) { [PSCustomObject]@{ StatusCode = 401; Content = '' } }
                    else { [PSCustomObject]@{ StatusCode = 200; Content = '{"value":["after-refresh"]}' } }
                }
                $Result = Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01'
                @($Result.value) | Should -Be @('after-refresh')
                Should -Invoke Invoke-WebRequest -Times 2 -Exactly -Scope It
                Should -Invoke Initialize-OPIMAuth -Times 1 -Exactly -Scope It
                # Exactly the two switches: no -TenantId, so the refresh keeps the session's tenant.
                Should -Invoke Initialize-OPIMAuth -Times 1 -Exactly -Scope It -ParameterFilter {
                    $IncludeARM -and $ForceRefresh -and
                    (@($PesterBoundParameters.Keys | Sort-Object) -join ',') -eq 'ForceRefresh,IncludeARM'
                }
            }
        }

        It 'converts a second 401 after the retry instead of looping' {
            InModuleScope Omnicit.PIM {
                Mock Initialize-OPIMAuth {}
                Mock Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 401; Content = '' } }
                $Caught = $null
                try { $null = Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01' } catch { $Caught = $PSItem }
                $Caught.FullyQualifiedErrorId | Should -BeExactly 'ArmTransportError'
                $Caught.Exception.Message | Should -BeExactly 'HTTP 401: Azure Resource Manager returned no error code.'
                Should -Invoke Invoke-WebRequest -Times 2 -Exactly -Scope It
                Should -Invoke Initialize-OPIMAuth -Times 1 -Exactly -Scope It
            }
        }

        It 'refreshes and retries once on 401 when the response carries headers' {
            InModuleScope Omnicit.PIM {
                Mock Initialize-OPIMAuth {}
                $script:ArmCallCount = 0
                Mock Invoke-WebRequest {
                    $script:ArmCallCount++
                    if ($script:ArmCallCount -eq 1) {
                        [PSCustomObject]@{ StatusCode = 401; Content = ''; Headers = @{ 'x-ms-request-id' = @('r1') } }
                    } else {
                        [PSCustomObject]@{ StatusCode = 200; Content = '{"value":[]}'; Headers = @{ 'x-ms-request-id' = @('r2') } }
                    }
                }
                $null = Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01'
                Should -Invoke Invoke-WebRequest -Times 2 -Exactly -Scope It
                Should -Invoke Initialize-OPIMAuth -Times 1 -Exactly -Scope It -ParameterFilter { $ForceRefresh -and $IncludeARM }
            }
        }

        It 'does not refresh when the session state is gone by the time the 401 arrives' {
            InModuleScope Omnicit.PIM {
                Mock Initialize-OPIMAuth {}
                Mock Invoke-WebRequest {
                    $script:_OPIMAuthState = $null
                    [PSCustomObject]@{ StatusCode = 401; Content = '{"error":{"code":"InvalidAuthenticationToken","message":"expired"}}' }
                }
                { Invoke-OPIMArmRequest -Path '/x?api-version=2020-10-01' } | Should -Throw -ErrorId 'InvalidAuthenticationToken'
                Should -Invoke Initialize-OPIMAuth -Times 0 -Scope It
                Should -Invoke Invoke-WebRequest -Times 1 -Exactly -Scope It
            }
        }
    }

    Context 'When -All reads several pages' {
        It 'aggregates the pages of nextLink, requesting each next page by its path and query' {
            InModuleScope Omnicit.PIM {
                $script:ArmCallCount = 0
                Mock Invoke-WebRequest {
                    $script:ArmCallCount++
                    if ($script:ArmCallCount -eq 1) {
                        [PSCustomObject]@{ StatusCode = 200; Content = '{"value":[{"id":"a"}],"nextLink":"https://management.azure.com/subscriptions?api-version=2022-12-01&$skipToken=t1"}' }
                    } else {
                        [PSCustomObject]@{ StatusCode = 200; Content = '{"value":[{"id":"b"}]}' }
                    }
                }
                $Result = Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01' -All
                @($Result.value.id) | Should -Be @('a', 'b')
                , $Result.value | Should -BeOfType ([object[]])
                Should -Invoke Invoke-WebRequest -Times 2 -Exactly -Scope It
                Should -Invoke Invoke-WebRequest -Times 1 -Exactly -Scope It -ParameterFilter {
                    $Uri.OriginalString -ceq 'https://management.azure.com/subscriptions?api-version=2022-12-01&$skipToken=t1'
                }
            }
        }

        It 'follows @nextLink' {
            InModuleScope Omnicit.PIM {
                $script:ArmCallCount = 0
                Mock Invoke-WebRequest {
                    $script:ArmCallCount++
                    if ($script:ArmCallCount -eq 1) {
                        [PSCustomObject]@{ StatusCode = 200; Content = '{"value":[{"id":"mg1"}],"@nextLink":"https://management.azure.com/providers/Microsoft.Management/managementGroups?api-version=2020-05-01&$skiptoken=t2"}' }
                    } else {
                        [PSCustomObject]@{ StatusCode = 200; Content = '{"value":[{"id":"mg2"}],"@nextLink":null}' }
                    }
                }
                $Result = Invoke-OPIMArmRequest -Path '/providers/Microsoft.Management/managementGroups?api-version=2020-05-01' -All
                @($Result.value.id) | Should -Be @('mg1', 'mg2')
                Should -Invoke Invoke-WebRequest -Times 2 -Exactly -Scope It
            }
        }

        It 'requests a next link on the session''s ARM host by its path and query, skip token included (<Name>)' -ForEach @(
            @{ Name = 'the same host'; Link = 'https://management.azure.com/providers/Microsoft.Authorization/roleEligibilitySchedules?$filter=asTarget()&api-version=2020-10-01&$skiptoken=abc%3D%3D' }
            @{ Name = 'the host in other letter case'; Link = 'https://MANAGEMENT.azure.com/providers/Microsoft.Authorization/roleEligibilitySchedules?$filter=asTarget()&api-version=2020-10-01&$skiptoken=abc%3D%3D' }
            @{ Name = 'the default https port'; Link = 'https://management.azure.com:443/providers/Microsoft.Authorization/roleEligibilitySchedules?$filter=asTarget()&api-version=2020-10-01&$skiptoken=abc%3D%3D' }
        ) {
            InModuleScope Omnicit.PIM -Parameters @{ Link = $Link; ListPath = $ListPath } {
                param($Link, $ListPath)
                $script:_OPIMTestLink = $Link
                $script:ArmCallCount = 0
                Mock Invoke-WebRequest {
                    $script:ArmCallCount++
                    if ($script:ArmCallCount -eq 1) {
                        [PSCustomObject]@{ StatusCode = 200; Content = (@{ value = @(@{ id = 'a' }); nextLink = $script:_OPIMTestLink } | ConvertTo-Json -Compress) }
                    } else {
                        [PSCustomObject]@{ StatusCode = 200; Content = '{"value":[{"id":"b"}]}' }
                    }
                }
                $Result = Invoke-OPIMArmRequest -Path $ListPath -All
                @($Result.value.id) | Should -Be @('a', 'b')
                Should -Invoke Invoke-WebRequest -Times 1 -Exactly -Scope It -ParameterFilter {
                    $Uri.OriginalString -ceq 'https://management.azure.com/providers/Microsoft.Authorization/roleEligibilitySchedules?$filter=asTarget()&api-version=2020-10-01&$skiptoken=abc%3D%3D'
                }
                $script:_OPIMTestLink = $null
            }
        }

        It 'throws the converted error of a later page, naming the caller''s path, and returns no partial list' {
            InModuleScope Omnicit.PIM {
                $script:ArmCallCount = 0
                Mock Invoke-WebRequest {
                    $script:ArmCallCount++
                    if ($script:ArmCallCount -eq 1) {
                        [PSCustomObject]@{ StatusCode = 200; Content = '{"value":[{"id":"a"}],"nextLink":"https://management.azure.com/subscriptions?api-version=2022-12-01&$skipToken=t1"}' }
                    } else {
                        [PSCustomObject]@{ StatusCode = 500; Content = '{"error":{"code":"InternalServerError","message":"boom"}}' }
                    }
                }
                $Result = $null
                $Caught = $null
                try { $Result = Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01' -All } catch { $Caught = $PSItem }
                $Caught.FullyQualifiedErrorId | Should -BeExactly 'InternalServerError'
                # The caller's path, never the next link, which can carry a skip token.
                $Caught.TargetObject | Should -BeExactly '/subscriptions?api-version=2022-12-01'
                $Result | Should -BeNullOrEmpty
            }
        }

        It 'refreshes and retries once when a PAGE fetch 401s' {
            InModuleScope Omnicit.PIM {
                Mock Initialize-OPIMAuth {}
                $script:Call = 0
                Mock Invoke-WebRequest {
                    $script:Call++
                    switch ($script:Call) {
                        1 { [PSCustomObject]@{ StatusCode = 200; Content = '{"value":[{"id":"a"}],"nextLink":"https://management.azure.com/subs?api-version=2022-12-01&$skip=1"}' } }
                        2 { [PSCustomObject]@{ StatusCode = 401; Content = '{"error":{"code":"ExpiredAuthenticationToken"}}' } }
                        default { [PSCustomObject]@{ StatusCode = 200; Content = '{"value":[{"id":"b"}]}' } }
                    }
                }
                $Result = Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01' -All
                @($Result.value.id) | Should -Be @('a', 'b')
                Should -Invoke Initialize-OPIMAuth -Times 1 -Exactly -Scope It -ParameterFilter { $ForceRefresh -and $IncludeARM }
                Should -Invoke Invoke-WebRequest -Times 3 -Exactly -Scope It
            }
        }

        It 'budgets exactly one refresh across a two-page 401 walk, not one refresh per page' {
            InModuleScope Omnicit.PIM {
                # Counted in the mock body as well: the counter proves the body ran at all.
                $script:RefreshCount = 0
                Mock Initialize-OPIMAuth { $script:RefreshCount++ }
                # Page 1 OK (nextLink), page 2 401 once then OK (nextLink), page 3 401 again. The single
                # per-call refresh budget was already spent recovering page 2, so page 3's 401 is NOT
                # retried -- it converts to a thrown error instead of a second refresh.
                $script:Call = 0
                Mock Invoke-WebRequest {
                    $script:Call++
                    switch ($script:Call) {
                        1 { [PSCustomObject]@{ StatusCode = 200; Content = '{"value":[{"id":"a"}],"nextLink":"https://management.azure.com/subs?api-version=2022-12-01&$skip=1"}' } }
                        2 { [PSCustomObject]@{ StatusCode = 401; Content = '{"error":{"code":"ExpiredAuthenticationToken"}}' } }
                        3 { [PSCustomObject]@{ StatusCode = 200; Content = '{"value":[{"id":"b"}],"nextLink":"https://management.azure.com/subs?api-version=2022-12-01&$skip=2"}' } }
                        default { [PSCustomObject]@{ StatusCode = 401; Content = '{"error":{"code":"ExpiredAuthenticationToken"}}' } }
                    }
                }
                { Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01' -All } |
                    Should -Throw -ErrorId 'ExpiredAuthenticationToken'
                $script:RefreshCount | Should -Be 1
                Should -Invoke Initialize-OPIMAuth -Times 1 -Exactly -Scope It
                Should -Invoke Invoke-WebRequest -Times 4 -Exactly -Scope It
            }
        }

        It 'aggregates pages when every page carries headers' {
            InModuleScope Omnicit.PIM {
                $script:ArmCallCount = 0
                Mock Invoke-WebRequest {
                    $script:ArmCallCount++
                    if ($script:ArmCallCount -eq 1) {
                        [PSCustomObject]@{
                            StatusCode = 200
                            Content    = '{"value":[{"id":"a"}],"nextLink":"https://management.azure.com/subscriptions?api-version=2022-12-01&$skipToken=t1"}'
                            Headers    = @{ 'x-ms-request-id' = @('r1') }
                        }
                    } else {
                        [PSCustomObject]@{ StatusCode = 200; Content = '{"value":[{"id":"b"}]}'; Headers = @{ 'x-ms-request-id' = @('r2') } }
                    }
                }
                $Result = Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01' -All
                @($Result.value).Count | Should -Be 2
            }
        }
    }

    Context 'When a next link leaves the session''s ARM host (Review Focus 4)' {
        # A next link is followed only when it is an absolute https URI on the session's ARM host. Any
        # other would carry the session's ARM token elsewhere: it is never sent, the call throws a
        # terminating error with no error id (category SecurityError), and nothing is returned. The
        # mock answers page n with the item id n and the n-th link of $script:_OPIMTestLinks, and
        # records every URI it is asked for.
        BeforeAll {
            InModuleScope Omnicit.PIM {
                Mock Invoke-WebRequest {
                    $script:_OPIMTestSent.Add($Uri.OriginalString)
                    $Index = $script:_OPIMTestSent.Count
                    $Page = [ordered]@{ value = @(@{ id = [string]$Index }) }
                    if ($Index -le @($script:_OPIMTestLinks).Count -and $script:_OPIMTestLinks[$Index - 1]) {
                        $Page['nextLink'] = $script:_OPIMTestLinks[$Index - 1]
                    }
                    [PSCustomObject]@{ StatusCode = 200; Content = ($Page | ConvertTo-Json -Compress -Depth 5) }
                }
            }
        }
        BeforeEach {
            InModuleScope Omnicit.PIM {
                $script:_OPIMTestSent = [System.Collections.Generic.List[string]]::new()
                $script:_OPIMTestLinks = @()
            }
        }
        AfterAll {
            InModuleScope Omnicit.PIM {
                $script:_OPIMTestSent = $null
                $script:_OPIMTestLinks = $null
            }
        }

        It 'refuses <Name> and sends nothing for it' -ForEach @(
            @{ Name = 'a link to another host'; Link = 'https://evil.example.com/providers/x?$skiptoken=2' }
            @{ Name = 'a link over http'; Link = 'http://management.azure.com/providers/x?$skiptoken=2' }
            @{ Name = 'a relative link'; Link = '/providers/x?$skiptoken=2' }
            @{ Name = 'a scheme-relative link'; Link = '//evil.example.com/providers/x?$skiptoken=2' }
            @{ Name = 'a link on a host that starts with the right name'; Link = 'https://management.azure.com.evil.example.com/providers/x?$skiptoken=2' }
            @{ Name = 'a link whose user info names the right host'; Link = 'https://management.azure.com@evil.example.com/providers/x?$skiptoken=2' }
            @{ Name = 'a link with another scheme'; Link = 'ftp://management.azure.com/providers/x?$skiptoken=2' }
            @{ Name = 'a link that is no URI'; Link = 'not a uri $skiptoken=2' }
        ) {
            InModuleScope Omnicit.PIM -Parameters @{ Link = $Link } {
                param($Link)
                $script:_OPIMTestLinks = @($Link)
                $Result = $null
                $Caught = $null
                try { $Result = Invoke-OPIMArmRequest -Path '/providers/x?api-version=2020-10-01' -All } catch { $Caught = $PSItem }
                $Caught | Should -Not -BeNullOrEmpty -Because 'a link that is not followed leaves the list incomplete'
                $Caught.Exception.Message | Should -BeExactly 'Page 2: Azure Resource Manager returned a next link that is not an https link on the session''s Azure Resource Manager host, so it was not followed and the list is incomplete.'
                $Caught.Exception.Message | Should -Not -Match 'evil|example|skiptoken|://|\.com'
                $Caught.CategoryInfo.Category | Should -Be ([System.Management.Automation.ErrorCategory]::SecurityError)
                # No error id: the record's id is only the name of the command that raised it.
                $Caught.FullyQualifiedErrorId | Should -BeExactly 'Invoke-OPIMArmRequest'
                $Caught.TargetObject | Should -BeNullOrEmpty
                $Result | Should -BeNullOrEmpty
                Should -Invoke Invoke-WebRequest -Times 1 -Exactly -Scope It
                @($script:_OPIMTestSent) | Should -Be @('https://management.azure.com/providers/x?api-version=2020-10-01')
            }
        }

        It 'numbers the page that would have been read' {
            InModuleScope Omnicit.PIM {
                $script:_OPIMTestLinks = @(
                    'https://management.azure.com/providers/x?api-version=2020-10-01&$skiptoken=2'
                    'https://evil.example.com/providers/x?$skiptoken=3'
                )
                $Caught = $null
                try { $null = Invoke-OPIMArmRequest -Path '/providers/x?api-version=2020-10-01' -All } catch { $Caught = $PSItem }
                $Caught.Exception.Message | Should -BeLike 'Page 3: Azure Resource Manager returned a next link that is not an https link*'
                Should -Invoke Invoke-WebRequest -Times 2 -Exactly -Scope It
            }
        }

        It 'follows a link on the session''s own ArmResourceUrl host and refuses one on management.azure.com' {
            $State = New-ArmTestState
            $State.ArmResourceUrl = 'https://management.contoso.com'
            Set-ArmTestState -State $State
            InModuleScope Omnicit.PIM {
                $script:_OPIMTestLinks = @(
                    'https://management.contoso.com/providers/x?api-version=2020-10-01&$skiptoken=2'
                    'https://management.azure.com/providers/x?api-version=2020-10-01&$skiptoken=3'
                )
                $Caught = $null
                try { $null = Invoke-OPIMArmRequest -Path '/providers/x?api-version=2020-10-01' -All } catch { $Caught = $PSItem }
                $Caught.Exception.Message | Should -BeLike 'Page 3: *'
                @($script:_OPIMTestSent) | Should -Be @(
                    'https://management.contoso.com/providers/x?api-version=2020-10-01'
                    'https://management.contoso.com/providers/x?api-version=2020-10-01&$skiptoken=2'
                )
            }
        }

        It 'follows a link on the ARM host of the state''s cloud, with no ArmResourceUrl, and refuses one on management.azure.com' {
            $State = New-ArmTestState
            $State.Remove('ArmResourceUrl')
            $State.Environment = 'China'
            Set-ArmTestState -State $State
            InModuleScope Omnicit.PIM {
                $script:_OPIMTestLinks = @(
                    'https://management.chinacloudapi.cn/providers/x?api-version=2020-10-01&$skiptoken=2'
                    'https://management.azure.com/providers/x?api-version=2020-10-01&$skiptoken=3'
                )
                $Caught = $null
                try { $null = Invoke-OPIMArmRequest -Path '/providers/x?api-version=2020-10-01' -All } catch { $Caught = $PSItem }
                $Caught.Exception.Message | Should -BeLike 'Page 3: *'
                @($script:_OPIMTestSent) | Should -Be @(
                    'https://management.chinacloudapi.cn/providers/x?api-version=2020-10-01'
                    'https://management.chinacloudapi.cn/providers/x?api-version=2020-10-01&$skiptoken=2'
                )
            }
        }

        It 'returns nothing outside any try when a next link leaves the host' {
            InModuleScope Omnicit.PIM { $script:_OPIMTestLinks = @('https://evil.example.com/providers/x?$skiptoken=2') }
            $Run = Invoke-OutsideAnyTry -Script '$R = Invoke-OPIMArmRequest -Path ''/providers/x?api-version=2020-10-01'' -All -ErrorAction SilentlyContinue; $R'
            $Run.Output.Count | Should -Be 0
            $Run.ErrorIds | Should -Be @('Invoke-OPIMArmRequest')
            Should -Invoke -ModuleName Omnicit.PIM Invoke-WebRequest -Times 1 -Exactly -Scope It
        }

        It 'writes neither the link nor its host to the verbose stream' {
            InModuleScope Omnicit.PIM { $script:_OPIMTestLinks = @('https://evil.example.com/providers/x?$skiptoken=2') }
            $Run = Invoke-OutsideAnyTry -Script 'Invoke-OPIMArmRequest -Path ''/providers/x?api-version=2020-10-01'' -All -ErrorAction SilentlyContinue -Verbose 4>&1'
            $Records = @($Run.Output | Where-Object { $_ -is [System.Management.Automation.VerboseRecord] })
            $Records.Count | Should -BeGreaterOrEqual 1 -Because 'the page that was read is still reported'
            $Text = ($Records | ForEach-Object { $_.Message }) -join "`n"
            $Text | Should -Match '\[Invoke-OPIMArmRequest\] GET /providers/x'
            $Text | Should -Not -Match 'evil|example|skiptoken|api-version'
        }
    }

    Context 'When the verbose stream is written' {
        It 'names the method and the path without its query string' {
            InModuleScope Omnicit.PIM -Parameters @{ ListPath = $ListPath } {
                param($ListPath)
                Mock Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 200; Content = '{"value":[]}' } }
                $Verbose = (Invoke-OPIMArmRequest -Method GET -Path $ListPath -Verbose 4>&1) |
                    Where-Object { $_ -is [System.Management.Automation.VerboseRecord] }
                @($Verbose.Message) | Should -Be @('[Invoke-OPIMArmRequest] GET /providers/Microsoft.Authorization/roleEligibilitySchedules')
            }
        }

        It 'writes no request body or token to the verbose stream' {
            InModuleScope Omnicit.PIM {
                Mock Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 200; Content = '{}' } }
                $Verbose = (Invoke-OPIMArmRequest -Method PUT -Path '/x?api-version=2020-10-01' -Body @{ secretish = 'do-not-log-me' } -Verbose 4>&1) |
                    Where-Object { $_ -is [System.Management.Automation.VerboseRecord] }
                $Text = $Verbose.Message -join "`n"
                # Control: the verbose stream is not empty, so the negatives below are not vacuous.
                $Text | Should -Match '\[Invoke-OPIMArmRequest\] PUT /x'
                $Text | Should -Not -Match 'do-not-log-me'
                $Text | Should -Not -Match 'NOT-A-REAL-TOKEN'
                $Text | Should -Not -Match '(?i)bearer'
            }
        }

        It 'emits one line per page when paging, without the skip token' {
            InModuleScope Omnicit.PIM {
                $script:ArmCallCount = 0
                Mock Invoke-WebRequest {
                    $script:ArmCallCount++
                    if ($script:ArmCallCount -eq 1) {
                        [PSCustomObject]@{ StatusCode = 200; Content = '{"value":[1],"nextLink":"https://management.azure.com/next?api-version=2022-12-01&$skiptoken=secret-skip"}' }
                    } else {
                        [PSCustomObject]@{ StatusCode = 200; Content = '{"value":[2]}' }
                    }
                }
                $Verbose = (Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01' -All -Verbose 4>&1) |
                    Where-Object { $_ -is [System.Management.Automation.VerboseRecord] }
                @($Verbose.Message) | Should -Be @('[Invoke-OPIMArmRequest] GET /subscriptions', '[Invoke-OPIMArmRequest] GET /next')
            }
        }

        It 'writes no header material to the verbose stream' {
            InModuleScope Omnicit.PIM {
                Mock Invoke-WebRequest {
                    [PSCustomObject]@{
                        StatusCode = 200
                        Content    = '{}'
                        Headers    = @{
                            'Authorization'               = @('Bearer NOT-A-REAL-TOKEN-super-secret')
                            'x-ms-request-id'             = @('44444444-4444-4444-4444-444444444444')
                            'client-request-id'           = @('55555555-5555-5555-5555-555555555555')
                            'x-ms-correlation-request-id' = @('66666666-6666-6666-6666-666666666666')
                        }
                    }
                }
                $Verbose = (Invoke-OPIMArmRequest -Path '/x?api-version=2020-10-01' -Verbose 4>&1) |
                    Where-Object { $_ -is [System.Management.Automation.VerboseRecord] }
                $Text = $Verbose.Message -join "`n"
                $Text | Should -Match '\[Invoke-OPIMArmRequest\] GET /x'
                $Text | Should -Not -Match '(?i)bearer'
                $Text | Should -Not -Match '44444444-4444-4444-4444-444444444444'
                $Text | Should -Not -Match '55555555-5555-5555-5555-555555555555'
                $Text | Should -Not -Match '66666666-6666-6666-6666-666666666666'
            }
        }
    }

    Context 'When Azure Resource Manager throttles (A5)' {
        It 'retries a 429 and honours Retry-After in seconds' {
            InModuleScope Omnicit.PIM {
                Mock Start-Sleep {}
                $script:Call = 0
                Mock Invoke-WebRequest {
                    $script:Call++
                    if ($script:Call -eq 1) {
                        [PSCustomObject]@{ StatusCode = 429; Content = '{"error":{"code":"TooManyRequests"}}'; Headers = @{ 'Retry-After' = @('60') } }
                    } else {
                        [PSCustomObject]@{ StatusCode = 200; Content = '{"value":[{"id":"a"}]}'; Headers = @{} }
                    }
                }
                $Result = Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01'
                @($Result.value)[0].id | Should -Be 'a'
                Should -Invoke Invoke-WebRequest -Times 2 -Exactly -Scope It
                Should -Invoke Start-Sleep -Times 1 -Exactly -Scope It
                Should -Invoke Start-Sleep -Times 1 -Exactly -Scope It -ParameterFilter { $Seconds -eq 60 }
            }
        }

        It 'carries the response headers through the normalization to the status logic' {
            InModuleScope Omnicit.PIM {
                # The header survived exactly when a 429 whose Retry-After says 7 produces a 7-second
                # wait; without the Headers property on the normalized shape the wait would be the
                # exponential fallback of 1 s.
                Mock Start-Sleep {}
                $script:Call = 0
                Mock Invoke-WebRequest {
                    $script:Call++
                    if ($script:Call -eq 1) {
                        [PSCustomObject]@{ StatusCode = 429; Content = '{"error":{"code":"TooManyRequests","message":"slow down"}}'; Headers = @{ 'Retry-After' = @('7') } }
                    } else {
                        [PSCustomObject]@{ StatusCode = 200; Content = '{"value":[]}'; Headers = @{} }
                    }
                }
                $null = Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01'
                Should -Invoke Start-Sleep -Times 1 -Exactly -Scope It -ParameterFilter { $Seconds -eq 7 }
            }
        }

        It 'reads Retry-After case-insensitively' {
            InModuleScope Omnicit.PIM {
                Mock Start-Sleep {}
                $script:Call = 0
                Mock Invoke-WebRequest {
                    $script:Call++
                    if ($script:Call -eq 1) {
                        [PSCustomObject]@{ StatusCode = 429; Content = '{}'; Headers = @{ 'retry-after' = @('11') } }
                    } else {
                        [PSCustomObject]@{ StatusCode = 200; Content = '{}'; Headers = @{} }
                    }
                }
                $null = Invoke-OPIMArmRequest -Path '/x?api-version=2020-10-01'
                Should -Invoke Start-Sleep -Times 1 -Exactly -Scope It -ParameterFilter { $Seconds -eq 11 }
            }
        }

        It 'reads Retry-After from a header dictionary as Invoke-WebRequest returns it' {
            InModuleScope Omnicit.PIM {
                Mock Start-Sleep {}
                $script:Call = 0
                Mock Invoke-WebRequest {
                    $script:Call++
                    if ($script:Call -eq 1) {
                        $Headers = [System.Collections.Generic.Dictionary[string, System.Collections.Generic.IEnumerable[string]]]::new()
                        $Headers['Retry-After'] = [string[]]@('13')
                        [PSCustomObject]@{ StatusCode = 429; Content = '{}'; Headers = $Headers }
                    } else {
                        [PSCustomObject]@{ StatusCode = 200; Content = '{}'; Headers = @{} }
                    }
                }
                $null = Invoke-OPIMArmRequest -Path '/x?api-version=2020-10-01'
                Should -Invoke Start-Sleep -Times 1 -Exactly -Scope It -ParameterFilter { $Seconds -eq 13 }
            }
        }

        It 'honours an HTTP-date Retry-After rather than reading it as zero seconds' {
            InModuleScope Omnicit.PIM {
                Mock Start-Sleep {}
                $script:_OPIMTestHttpDate = [DateTime]::UtcNow.AddSeconds(45).ToString('R')
                $script:Call = 0
                Mock Invoke-WebRequest {
                    $script:Call++
                    if ($script:Call -eq 1) {
                        [PSCustomObject]@{ StatusCode = 429; Content = '{}'; Headers = @{ 'Retry-After' = @($script:_OPIMTestHttpDate) } }
                    } else {
                        [PSCustomObject]@{ StatusCode = 200; Content = '{}'; Headers = @{} }
                    }
                }
                $null = Invoke-OPIMArmRequest -Path '/x?api-version=2020-10-01'
                # A ~45 s date, allowing for clock drift and rounding across the call.
                Should -Invoke Start-Sleep -Times 1 -Exactly -Scope It
                Should -Invoke Start-Sleep -Times 1 -Exactly -Scope It -ParameterFilter { $Seconds -ge 40 -and $Seconds -le 46 }
                $script:_OPIMTestHttpDate = $null
            }
        }

        It 'clamps an HTTP-date Retry-After that is already past up to one second' {
            InModuleScope Omnicit.PIM {
                Mock Start-Sleep {}
                $script:_OPIMTestHttpDate = [DateTime]::UtcNow.AddMinutes(-10).ToString('R')
                $script:Call = 0
                Mock Invoke-WebRequest {
                    $script:Call++
                    if ($script:Call -eq 1) {
                        [PSCustomObject]@{ StatusCode = 429; Content = '{}'; Headers = @{ 'Retry-After' = @($script:_OPIMTestHttpDate) } }
                    } else {
                        [PSCustomObject]@{ StatusCode = 200; Content = '{}'; Headers = @{} }
                    }
                }
                $null = Invoke-OPIMArmRequest -Path '/x?api-version=2020-10-01'
                Should -Invoke Start-Sleep -Times 1 -Exactly -Scope It
                Should -Invoke Start-Sleep -Times 1 -Exactly -Scope It -ParameterFilter { $Seconds -eq 1 }
                $script:_OPIMTestHttpDate = $null
            }
        }

        It 'falls back to exponential backoff when a 429 carries no Retry-After' {
            InModuleScope Omnicit.PIM {
                Mock Start-Sleep {}
                $script:Call = 0
                Mock Invoke-WebRequest {
                    $script:Call++
                    if ($script:Call -le 2) {
                        [PSCustomObject]@{ StatusCode = 429; Content = '{}'; Headers = @{} }
                    } else {
                        [PSCustomObject]@{ StatusCode = 200; Content = '{}'; Headers = @{} }
                    }
                }
                $null = Invoke-OPIMArmRequest -Path '/x?api-version=2020-10-01'
                # 2^0 = 1, then 2^1 = 2.
                Should -Invoke Start-Sleep -Times 2 -Exactly -Scope It
                Should -Invoke Start-Sleep -Times 1 -Exactly -Scope It -ParameterFilter { $Seconds -eq 1 }
                Should -Invoke Start-Sleep -Times 1 -Exactly -Scope It -ParameterFilter { $Seconds -eq 2 }
            }
        }

        It 'falls back to exponential backoff when Retry-After cannot be parsed, never to zero' {
            InModuleScope Omnicit.PIM {
                Mock Start-Sleep {}
                $script:Call = 0
                Mock Invoke-WebRequest {
                    $script:Call++
                    if ($script:Call -eq 1) {
                        [PSCustomObject]@{ StatusCode = 429; Content = '{}'; Headers = @{ 'Retry-After' = @('not-a-number') } }
                    } else {
                        [PSCustomObject]@{ StatusCode = 200; Content = '{}'; Headers = @{} }
                    }
                }
                $null = Invoke-OPIMArmRequest -Path '/x?api-version=2020-10-01'
                Should -Invoke Start-Sleep -Times 1 -Exactly -Scope It
                Should -Invoke Start-Sleep -Times 1 -Exactly -Scope It -ParameterFilter { $Seconds -eq 1 }
                Should -Invoke Start-Sleep -Times 0 -Scope It -ParameterFilter { $Seconds -le 0 }
            }
        }

        It 'clamps a single wait to 120 seconds' {
            InModuleScope Omnicit.PIM {
                Mock Start-Sleep {}
                $script:Call = 0
                Mock Invoke-WebRequest {
                    $script:Call++
                    if ($script:Call -eq 1) {
                        [PSCustomObject]@{ StatusCode = 429; Content = '{}'; Headers = @{ 'Retry-After' = @('100000') } }
                    } else {
                        [PSCustomObject]@{ StatusCode = 200; Content = '{}'; Headers = @{} }
                    }
                }
                $null = Invoke-OPIMArmRequest -Path '/x?api-version=2020-10-01'
                # The unfiltered total first: the filtered assertions alone could not see a second
                # sleep at some other value.
                Should -Invoke Start-Sleep -Times 1 -Exactly -Scope It
                Should -Invoke Start-Sleep -Times 1 -Exactly -Scope It -ParameterFilter { $Seconds -eq 120 }
                Should -Invoke Start-Sleep -Times 0 -Scope It -ParameterFilter { $Seconds -gt 120 }
            }
        }

        It 'clamps a Retry-After of 0 up to one second so the budget is always spent' {
            InModuleScope Omnicit.PIM {
                Mock Start-Sleep {}
                $script:Call = 0
                Mock Invoke-WebRequest {
                    $script:Call++
                    if ($script:Call -eq 1) {
                        [PSCustomObject]@{ StatusCode = 429; Content = '{}'; Headers = @{ 'Retry-After' = @('0') } }
                    } else {
                        [PSCustomObject]@{ StatusCode = 200; Content = '{}'; Headers = @{} }
                    }
                }
                $null = Invoke-OPIMArmRequest -Path '/x?api-version=2020-10-01'
                Should -Invoke Start-Sleep -Times 1 -Exactly -Scope It
                Should -Invoke Start-Sleep -Times 1 -Exactly -Scope It -ParameterFilter { $Seconds -eq 1 }
            }
        }

        It 'retries a 503 that carries Retry-After' {
            InModuleScope Omnicit.PIM {
                Mock Start-Sleep {}
                $script:Call = 0
                Mock Invoke-WebRequest {
                    $script:Call++
                    if ($script:Call -eq 1) {
                        [PSCustomObject]@{ StatusCode = 503; Content = '{}'; Headers = @{ 'Retry-After' = @('5') } }
                    } else {
                        [PSCustomObject]@{ StatusCode = 200; Content = '{"ok":true}'; Headers = @{} }
                    }
                }
                $Result = Invoke-OPIMArmRequest -Path '/x?api-version=2020-10-01'
                $Result.ok | Should -BeTrue
                Should -Invoke Start-Sleep -Times 1 -Exactly -Scope It -ParameterFilter { $Seconds -eq 5 }
                Should -Invoke Invoke-WebRequest -Times 2 -Exactly -Scope It
            }
        }

        It 'does NOT retry a 503 with no Retry-After' {
            InModuleScope Omnicit.PIM {
                Mock Start-Sleep {}
                Mock Invoke-WebRequest {
                    [PSCustomObject]@{ StatusCode = 503; Content = '{"error":{"code":"ServiceUnavailable","message":"down"}}'; Headers = @{} }
                }
                { Invoke-OPIMArmRequest -Path '/x?api-version=2020-10-01' } | Should -Throw -ErrorId 'ServiceUnavailable'
                Should -Invoke Invoke-WebRequest -Times 1 -Exactly -Scope It
                Should -Invoke Start-Sleep -Times 0 -Scope It
            }
        }

        It 'does not retry an ordinary failure such as 403, even with a Retry-After' {
            InModuleScope Omnicit.PIM {
                Mock Start-Sleep {}
                Mock Invoke-WebRequest {
                    [PSCustomObject]@{ StatusCode = 403; Content = '{"error":{"code":"AuthorizationFailed","message":"denied"}}'; Headers = @{ 'Retry-After' = @('30') } }
                }
                { Invoke-OPIMArmRequest -Path '/x?api-version=2020-10-01' } | Should -Throw -ErrorId 'AuthorizationFailed'
                Should -Invoke Invoke-WebRequest -Times 1 -Exactly -Scope It
                Should -Invoke Start-Sleep -Times 0 -Scope It
            }
        }

        It 'gives up when the per-REQUEST wait budget cannot cover the next wait' {
            InModuleScope Omnicit.PIM {
                Mock Start-Sleep {}
                # 120 s per wait (clamped from 300). 300 s of budget buys exactly two waits; the third
                # request's 120 s wait does not fit in the 60 s left, so the loop gives up.
                Mock Invoke-WebRequest {
                    [PSCustomObject]@{ StatusCode = 429; Content = '{"error":{"code":"TooManyRequests"}}'; Headers = @{ 'Retry-After' = @('300') } }
                }
                { Invoke-OPIMArmRequest -Path '/x?api-version=2020-10-01' } | Should -Throw -ErrorId 'TooManyRequests'
                Should -Invoke Start-Sleep -Times 2 -Exactly -Scope It
                Should -Invoke Invoke-WebRequest -Times 3 -Exactly -Scope It
            }
        }

        It 'spends the per-REQUEST budget to its last second' {
            InModuleScope Omnicit.PIM {
                Mock Start-Sleep {}
                # Three waits of 100 s spend exactly 300 s; the fourth answer asks for 1 s, which no
                # longer fits. A budget one second larger would take it, one second smaller would
                # refuse the third.
                $script:Call = 0
                Mock Invoke-WebRequest {
                    $script:Call++
                    $Wait = if ($script:Call -le 3) { '100' } else { '1' }
                    [PSCustomObject]@{ StatusCode = 429; Content = '{"error":{"code":"TooManyRequests"}}'; Headers = @{ 'Retry-After' = @($Wait) } }
                }
                { Invoke-OPIMArmRequest -Path '/x?api-version=2020-10-01' } | Should -Throw -ErrorId 'TooManyRequests'
                Should -Invoke Start-Sleep -Times 3 -Exactly -Scope It
                Should -Invoke Invoke-WebRequest -Times 4 -Exactly -Scope It
            }
        }

        It 'names the per-REQUEST budget in the give-up verbose line' {
            InModuleScope Omnicit.PIM {
                Mock Start-Sleep {}
                Mock Invoke-WebRequest {
                    [PSCustomObject]@{ StatusCode = 429; Content = '{"error":{"code":"TooManyRequests"}}'; Headers = @{ 'Retry-After' = @('300') } }
                }
                # Streamed into a List: the call ends by throwing, so "$Records = <expr>" would never
                # complete and would leave $Records empty.
                $Records = [System.Collections.Generic.List[object]]::new()
                try { Invoke-OPIMArmRequest -Path '/x?api-version=2020-10-01' -Verbose 4>&1 | ForEach-Object { $Records.Add($PSItem) } }
                catch { Remove-OPIMErrorRecord -Record $PSItem }
                $Text = (@($Records | Where-Object { $_ -is [System.Management.Automation.VerboseRecord] }).Message) -join "`n"
                # Control first, so the give-up assertion cannot pass on an empty capture.
                $Text | Should -Match 'Throttled'
                $Text | Should -Match 'per-REQUEST budget remain\. Giving up\.'
            }
        }

        It 'stops at the hard cap of 10 retries when Retry-After stays small' {
            InModuleScope Omnicit.PIM {
                Mock Start-Sleep {}
                Mock Invoke-WebRequest {
                    [PSCustomObject]@{ StatusCode = 429; Content = '{"error":{"code":"TooManyRequests"}}'; Headers = @{ 'Retry-After' = @('1') } }
                }
                $Records = [System.Collections.Generic.List[object]]::new()
                try { Invoke-OPIMArmRequest -Path '/x?api-version=2020-10-01' -Verbose 4>&1 | ForEach-Object { $Records.Add($PSItem) } }
                catch { $Caught = $PSItem; Remove-OPIMErrorRecord -Record $PSItem }
                $Caught.FullyQualifiedErrorId | Should -BeExactly 'TooManyRequests'
                # 10 waits of 1 s spend only 10 s of the 300 s budget: the cap is what binds.
                Should -Invoke Start-Sleep -Times 10 -Exactly -Scope It
                Should -Invoke Invoke-WebRequest -Times 11 -Exactly -Scope It
                $Text = (@($Records | Where-Object { $_ -is [System.Management.Automation.VerboseRecord] }).Message) -join "`n"
                $Text | Should -Match 'Reached the hard cap of 10 throttle retries'
            }
        }

        It 'backs off on the -All paging path too' {
            InModuleScope Omnicit.PIM {
                Mock Start-Sleep {}
                $script:Call = 0
                Mock Invoke-WebRequest {
                    $script:Call++
                    switch ($script:Call) {
                        1 { [PSCustomObject]@{ StatusCode = 200; Content = '{"value":[{"id":"a"}],"nextLink":"https://management.azure.com/subs?api-version=2022-12-01&$skip=1"}'; Headers = @{} } }
                        2 { [PSCustomObject]@{ StatusCode = 429; Content = '{}'; Headers = @{ 'Retry-After' = @('9') } } }
                        default { [PSCustomObject]@{ StatusCode = 200; Content = '{"value":[{"id":"b"}]}'; Headers = @{} } }
                    }
                }
                $Result = Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01' -All
                @($Result.value.id) | Should -Be @('a', 'b')
                Should -Invoke Start-Sleep -Times 1 -Exactly -Scope It -ParameterFilter { $Seconds -eq 9 }
            }
        }

        It 'gives each PAGE its own per-request budget while sharing the per-call deadline' {
            InModuleScope Omnicit.PIM {
                Mock Start-Sleep {}
                # Two pages, each throttled twice for 120 s (240 s each). One per-request budget of
                # 300 s shared by both pages would refuse page 2's waits; a budget per page allows them.
                $script:Call = 0
                Mock Invoke-WebRequest {
                    $script:Call++
                    switch ($script:Call) {
                        { $_ -in 1, 2 } { [PSCustomObject]@{ StatusCode = 429; Content = '{}'; Headers = @{ 'Retry-After' = @('120') } } }
                        3 { [PSCustomObject]@{ StatusCode = 200; Content = '{"value":[{"id":"a"}],"nextLink":"https://management.azure.com/subs?api-version=2022-12-01&$skip=1"}'; Headers = @{} } }
                        { $_ -in 4, 5 } { [PSCustomObject]@{ StatusCode = 429; Content = '{}'; Headers = @{ 'Retry-After' = @('120') } } }
                        default { [PSCustomObject]@{ StatusCode = 200; Content = '{"value":[{"id":"b"}]}'; Headers = @{} } }
                    }
                }
                $Result = Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01' -All
                @($Result.value.id) | Should -Be @('a', 'b')
                Should -Invoke Start-Sleep -Times 4 -Exactly -Scope It -ParameterFilter { $Seconds -eq 120 }
            }
        }

        It 'enforces the per-CALL deadline across pages and never returns a truncated collection' {
            InModuleScope Omnicit.PIM {
                Mock Start-Sleep {}
                # Each page is throttled once for 120 s and then answers with the next link. The 900 s
                # per-CALL deadline fits 7 waits (840 s); the 8th does not, so the whole call fails --
                # it must THROW, not return the pages already read.
                $script:Call = 0
                Mock Invoke-WebRequest {
                    $script:Call++
                    # Hang guard: a deadline that no longer binds fails here instead of paging forever.
                    if ($script:Call -gt 40) { throw 'hang guard: the per-CALL deadline did not end the walk' }
                    if ($script:Call % 2 -eq 1) {
                        # A link of its own for every page: a link already followed is a failed read.
                        [PSCustomObject]@{ StatusCode = 200; Content = ('{{"value":[{{"id":"p"}}],"nextLink":"https://management.azure.com/subs?api-version=2022-12-01&$skip={0}"}}' -f $script:Call); Headers = @{} }
                    } else {
                        [PSCustomObject]@{ StatusCode = 429; Content = '{"error":{"code":"TooManyRequests"}}'; Headers = @{ 'Retry-After' = @('120') } }
                    }
                }
                $Result = $null
                $Caught = $null
                try { $Result = Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01' -All } catch { $Caught = $PSItem }
                $Caught.FullyQualifiedErrorId | Should -BeExactly 'TooManyRequests'
                $Result | Should -BeNullOrEmpty
                Should -Invoke Start-Sleep -Times 7 -Exactly -Scope It
            }
        }

        It 'names the per-CALL deadline in the give-up verbose line' {
            InModuleScope Omnicit.PIM {
                Mock Start-Sleep {}
                $script:Call = 0
                Mock Invoke-WebRequest {
                    $script:Call++
                    # Hang guard: a deadline that no longer binds fails here instead of paging forever.
                    if ($script:Call -gt 40) { throw 'hang guard: the per-CALL deadline did not end the walk' }
                    if ($script:Call % 2 -eq 1) {
                        # A link of its own for every page: a link already followed is a failed read.
                        [PSCustomObject]@{ StatusCode = 200; Content = ('{{"value":[{{"id":"p"}}],"nextLink":"https://management.azure.com/subs?api-version=2022-12-01&$skip={0}"}}' -f $script:Call); Headers = @{} }
                    } else {
                        [PSCustomObject]@{ StatusCode = 429; Content = '{"error":{"code":"TooManyRequests"}}'; Headers = @{ 'Retry-After' = @('120') } }
                    }
                }
                $Records = [System.Collections.Generic.List[object]]::new()
                try { Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01' -All -Verbose 4>&1 | ForEach-Object { $Records.Add($PSItem) } }
                catch { Remove-OPIMErrorRecord -Record $PSItem }
                $Text = (@($Records | Where-Object { $_ -is [System.Management.Automation.VerboseRecord] }).Message) -join "`n"
                # Only the give-up line ends with "Giving up."; an ordinary retry line names both budgets.
                $Text | Should -Match 'per-CALL budget remain\. Giving up\.'
            }
        }

        It 'emits one verbose line per retry naming the delay, the attempt and the value source' {
            InModuleScope Omnicit.PIM {
                Mock Start-Sleep {}
                $script:Call = 0
                Mock Invoke-WebRequest {
                    $script:Call++
                    if ($script:Call -eq 1) {
                        [PSCustomObject]@{ StatusCode = 429; Content = '{}'; Headers = @{ 'Retry-After' = @('30') } }
                    } elseif ($script:Call -eq 2) {
                        [PSCustomObject]@{ StatusCode = 429; Content = '{}'; Headers = @{} }
                    } else {
                        [PSCustomObject]@{ StatusCode = 200; Content = '{}'; Headers = @{} }
                    }
                }
                $Verbose = (Invoke-OPIMArmRequest -Path '/x?api-version=2020-10-01' -Verbose 4>&1) |
                    Where-Object { $_ -is [System.Management.Automation.VerboseRecord] }
                $Lines = @($Verbose.Message | Where-Object { $_ -match 'Throttled' })
                $Lines.Count | Should -Be 2
                $Lines[0] | Should -Match 'Waiting 30 s \(server-directed\) before retry 1'
                # Attempt 1 already spent, so the fallback exponent is 2^1 = 2.
                $Lines[1] | Should -Match 'Waiting 2 s \(exponential fallback\) before retry 2'
            }
        }

        It 'writes no header material to the verbose stream while backing off' {
            InModuleScope Omnicit.PIM {
                Mock Start-Sleep {}
                $script:Call = 0
                Mock Invoke-WebRequest {
                    $script:Call++
                    if ($script:Call -eq 1) {
                        [PSCustomObject]@{
                            StatusCode = 429
                            Content    = '{}'
                            Headers    = @{
                                'Retry-After'                                 = @('3')
                                'Authorization'                               = @('Bearer NOT-A-REAL-TOKEN-super-secret')
                                'x-ms-request-id'                             = @('44444444-4444-4444-4444-444444444444')
                                'client-request-id'                           = @('55555555-5555-5555-5555-555555555555')
                                'x-ms-ratelimit-remaining-subscription-reads' = @('11999')
                            }
                        }
                    } else {
                        [PSCustomObject]@{ StatusCode = 200; Content = '{}'; Headers = @{} }
                    }
                }
                $Verbose = (Invoke-OPIMArmRequest -Path '/x?api-version=2020-10-01' -Verbose 4>&1) |
                    Where-Object { $_ -is [System.Management.Automation.VerboseRecord] }
                $Text = $Verbose.Message -join "`n"
                # Control first: the backoff did run, so the negatives below are not vacuous.
                $Text | Should -Match 'Waiting 3 s'
                $Text | Should -Not -Match '(?i)bearer'
                $Text | Should -Not -Match '44444444-4444-4444-4444-444444444444'
                $Text | Should -Not -Match '55555555-5555-5555-5555-555555555555'
                $Text | Should -Not -Match 'x-ms-ratelimit'
                $Text | Should -Not -Match '11999'
            }
        }

        It 'does not let a throttled response consume the 401 refresh budget' {
            InModuleScope Omnicit.PIM {
                Mock Start-Sleep {}
                $script:RefreshCount = 0
                Mock Initialize-OPIMAuth { $script:RefreshCount++ }
                $script:Call = 0
                Mock Invoke-WebRequest {
                    $script:Call++
                    if ($script:Call -le 3) {
                        [PSCustomObject]@{ StatusCode = 429; Content = '{}'; Headers = @{ 'Retry-After' = @('2') } }
                    } elseif ($script:Call -eq 4) {
                        [PSCustomObject]@{ StatusCode = 401; Content = '{}'; Headers = @{} }
                    } else {
                        [PSCustomObject]@{ StatusCode = 200; Content = '{"ok":true}'; Headers = @{} }
                    }
                }
                # Three throttles, then a 401 that the unspent refresh budget still recovers.
                (Invoke-OPIMArmRequest -Path '/x?api-version=2020-10-01').ok | Should -BeTrue
                $script:RefreshCount | Should -Be 1
                Should -Invoke Start-Sleep -Times 3 -Exactly -Scope It
                Should -Invoke Invoke-WebRequest -Times 5 -Exactly -Scope It
            }
        }

        It 'allows exactly one 401 refresh after a throttle, and does not compound the two loops' {
            InModuleScope Omnicit.PIM {
                Mock Start-Sleep {}
                $script:RefreshCount = 0
                Mock Initialize-OPIMAuth { $script:RefreshCount++ }
                # 429 -> retry -> 401 -> refresh -> 401 again (budget spent) -> converts and throws.
                $script:Call = 0
                Mock Invoke-WebRequest {
                    $script:Call++
                    if ($script:Call -eq 1) {
                        [PSCustomObject]@{ StatusCode = 429; Content = '{}'; Headers = @{ 'Retry-After' = @('2') } }
                    } else {
                        [PSCustomObject]@{ StatusCode = 401; Content = '{"error":{"code":"ExpiredAuthenticationToken"}}'; Headers = @{} }
                    }
                }
                { Invoke-OPIMArmRequest -Path '/x?api-version=2020-10-01' } | Should -Throw -ErrorId 'ExpiredAuthenticationToken'
                $script:RefreshCount | Should -Be 1
                Should -Invoke Start-Sleep -Times 1 -Exactly -Scope It
                # 1 (429) + 1 (401) + 1 (retry after refresh) = 3. Bounded.
                Should -Invoke Invoke-WebRequest -Times 3 -Exactly -Scope It
            }
        }

        Context 'When the caller may not wait out the throttle (scope 5b)' {
            # A tab completion never waits (the module flag the completers set), and a -Wait poll never
            # waits past its deadline (-WaitDeadline). Time is the mocked clock: every Get-Date read
            # moves it by Step seconds, and every wait moves it by the seconds waited. The clock starts
            # at T0, so the first read is T0 + 1. Invoke-WebRequest answers 429 for the first
            # $script:_ThrottledSends sends (every send when it is $null), then 200; a send past 40
            # fails the test instead of looping.
            BeforeAll {
                InModuleScope Omnicit.PIM {
                    $script:_TestClock = @{ Now = [datetime]::new(2026, 10, 10, 12, 0, 0, [DateTimeKind]::Utc); Step = 1 }
                    Mock Get-Date { $script:_TestClock.Now = $script:_TestClock.Now.AddSeconds($script:_TestClock.Step); $script:_TestClock.Now }
                    Mock Start-Sleep { $script:_TestClock.Now = $script:_TestClock.Now.AddSeconds($Seconds) }
                    Mock Invoke-WebRequest {
                        $script:Call++
                        if ($script:Call -gt 40) { throw 'hang guard: the throttle loop did not end' }
                        if ($null -eq $script:_ThrottledSends -or $script:Call -le $script:_ThrottledSends) {
                            [PSCustomObject]@{ StatusCode = 429; Content = '{"error":{"code":"TooManyRequests","message":"Too many requests."}}'; Headers = @{ 'Retry-After' = @($script:_RetryAfter) } }
                        } else {
                            [PSCustomObject]@{ StatusCode = 200; Content = '{"value":[{"id":"after-wait"}]}'; Headers = @{} }
                        }
                    }
                }
            }
            BeforeEach {
                InModuleScope Omnicit.PIM {
                    $script:_TestClock.Now = [datetime]::new(2026, 10, 10, 12, 0, 0, [DateTimeKind]::Utc)
                    $script:_TestClock.Step = 1
                    $script:_OPIMCompletionInProgress = $null
                    $script:Call = 0
                    $script:_ThrottledSends = 1
                    $script:_RetryAfter = '5'
                }
            }
            AfterAll {
                InModuleScope Omnicit.PIM {
                    $script:_TestClock = $null
                    $script:_OPIMCompletionInProgress = $null
                    $script:_ThrottledSends = $null
                    $script:_RetryAfter = $null
                }
            }

            It 'does not wait out a 429 during tab completion and throws the converted error at once' {
                # One throttle, then an answer: a transport that waited would return the answer.
                InModuleScope Omnicit.PIM -Parameters @{ ListPath = $ListPath } {
                    param($ListPath)
                    $script:_OPIMCompletionInProgress = $true
                    $Records = [System.Collections.Generic.List[object]]::new()
                    $Caught = $null
                    try { Invoke-OPIMArmRequest -Path $ListPath -All -Verbose 4>&1 | ForEach-Object { $Records.Add($PSItem) } } catch { $Caught = $PSItem }
                    $Caught.FullyQualifiedErrorId | Should -BeExactly 'TooManyRequests'
                    @($Records | Where-Object { $_ -isnot [System.Management.Automation.VerboseRecord] }).Count | Should -Be 0
                    Should -Invoke Invoke-WebRequest -Times 1 -Exactly -Scope It
                    Should -Invoke Start-Sleep -Times 0 -Scope It
                    $Text = (@($Records | Where-Object { $_ -is [System.Management.Automation.VerboseRecord] }).Message) -join "`n"
                    $Text | Should -Match 'Throttled during tab completion; tab completion does not wait\. Giving up\.'
                }
            }

            It 'waits out a 429 again once the completion flag is cleared' {
                InModuleScope Omnicit.PIM {
                    $script:_OPIMCompletionInProgress = $false
                    @((Invoke-OPIMArmRequest -Path '/x?api-version=2020-10-01').value)[0].id | Should -Be 'after-wait'
                    Should -Invoke Invoke-WebRequest -Times 2 -Exactly -Scope It
                    Should -Invoke Start-Sleep -Times 1 -Exactly -Scope It -ParameterFilter { $Seconds -eq 5 }
                }
            }

            It 'clamps the wait to a -WaitDeadline 3 s ahead, sends once more, and then gives up without another wait' {
                # The first read is T0 + 1, so a deadline of T0 + 4 leaves 3 s: the 30 s Retry-After is
                # clamped to 3. The wait moves the clock to T0 + 4; the next read is T0 + 5, past it.
                InModuleScope Omnicit.PIM -Parameters @{ ListPath = $ListPath } {
                    param($ListPath)
                    $script:_ThrottledSends = $null
                    $script:_RetryAfter = '30'
                    $Deadline = [datetime]::new(2026, 10, 10, 12, 0, 4, [DateTimeKind]::Utc)
                    $Records = [System.Collections.Generic.List[object]]::new()
                    $Caught = $null
                    try { Invoke-OPIMArmRequest -Path $ListPath -All -WaitDeadline $Deadline -Verbose 4>&1 | ForEach-Object { $Records.Add($PSItem) } } catch { $Caught = $PSItem }
                    $Caught.FullyQualifiedErrorId | Should -BeExactly 'TooManyRequests'
                    Should -Invoke Start-Sleep -Times 1 -Exactly -Scope It
                    Should -Invoke Start-Sleep -Times 1 -Exactly -Scope It -ParameterFilter { $Seconds -eq 3 }
                    Should -Invoke Invoke-WebRequest -Times 2 -Exactly -Scope It
                    $Text = (@($Records | Where-Object { $_ -is [System.Management.Automation.VerboseRecord] }).Message) -join "`n"
                    $Text | Should -Match 'Waiting 3 s \(server-directed, clamped to the -Wait deadline\) before retry 1;'
                    $Text | Should -Match 'Throttled\. The -Wait deadline leaves no time for the next wait of 30 s \(server-directed\)\. Giving up\.'
                }
            }

            It 'waits the full Retry-After when the -WaitDeadline leaves room for it' {
                InModuleScope Omnicit.PIM -Parameters @{ ListPath = $ListPath } {
                    param($ListPath)
                    $script:_RetryAfter = '30'
                    $Deadline = [datetime]::new(2026, 10, 10, 12, 5, 0, [DateTimeKind]::Utc)
                    @((Invoke-OPIMArmRequest -Path $ListPath -All -WaitDeadline $Deadline).value)[0].id | Should -Be 'after-wait'
                    Should -Invoke Start-Sleep -Times 1 -Exactly -Scope It
                    Should -Invoke Start-Sleep -Times 1 -Exactly -Scope It -ParameterFilter { $Seconds -eq 30 }
                }
            }

            It 'does not wait out a 429 when the -WaitDeadline has already passed, and throws the converted error' {
                # One throttle, then an answer: a transport that waited would return the answer.
                InModuleScope Omnicit.PIM -Parameters @{ ListPath = $ListPath } {
                    param($ListPath)
                    $Deadline = [datetime]::new(2026, 10, 10, 11, 59, 50, [DateTimeKind]::Utc)
                    { Invoke-OPIMArmRequest -Path $ListPath -All -WaitDeadline $Deadline } | Should -Throw -ErrorId 'TooManyRequests'
                    Should -Invoke Invoke-WebRequest -Times 1 -Exactly -Scope It
                    Should -Invoke Start-Sleep -Times 0 -Scope It
                }
            }

            It 'sends the request once when the -WaitDeadline has already passed' {
                # Review Focus 5: the deadline is read only at a decision to wait, so a poll past it
                # still reads once.
                InModuleScope Omnicit.PIM -Parameters @{ ListPath = $ListPath } {
                    param($ListPath)
                    $script:_ThrottledSends = 0
                    $Deadline = [datetime]::new(2026, 10, 10, 11, 59, 50, [DateTimeKind]::Utc)
                    @((Invoke-OPIMArmRequest -Path $ListPath -All -WaitDeadline $Deadline).value)[0].id | Should -Be 'after-wait'
                    Should -Invoke Invoke-WebRequest -Times 1 -Exactly -Scope It
                    Should -Invoke Start-Sleep -Times 0 -Scope It
                }
            }

            It 'applies the -WaitDeadline to a later page of a -All read as well' {
                # Page 1 answers with a next link; page 2 is throttled with the deadline already
                # passed. The read fails whole, with no wait and no shorter list.
                InModuleScope Omnicit.PIM -Parameters @{ ListPath = $ListPath } {
                    param($ListPath)
                    $script:Call = 0
                    Mock Invoke-WebRequest {
                        $script:Call++
                        if ($script:Call -gt 40) { throw 'hang guard: the throttle loop did not end' }
                        if ($script:Call -eq 1) {
                            [PSCustomObject]@{ StatusCode = 200; Content = '{"value":[{"id":"a"}],"nextLink":"https://management.azure.com/subs?api-version=2020-10-01&$skip=1"}'; Headers = @{} }
                        } elseif ($script:Call -eq 2) {
                            [PSCustomObject]@{ StatusCode = 429; Content = '{"error":{"code":"TooManyRequests","message":"Too many requests."}}'; Headers = @{ 'Retry-After' = @('5') } }
                        } else {
                            [PSCustomObject]@{ StatusCode = 200; Content = '{"value":[{"id":"b"}]}'; Headers = @{} }
                        }
                    }
                    $Deadline = [datetime]::new(2026, 10, 10, 11, 59, 50, [DateTimeKind]::Utc)
                    $Result = $null
                    $Caught = $null
                    try { $Result = Invoke-OPIMArmRequest -Path $ListPath -All -WaitDeadline $Deadline } catch { $Caught = $PSItem }
                    $Caught.FullyQualifiedErrorId | Should -BeExactly 'TooManyRequests'
                    $Result | Should -BeNullOrEmpty
                    Should -Invoke Invoke-WebRequest -Times 2 -Exactly -Scope It
                    Should -Invoke Start-Sleep -Times 0 -Scope It
                }
            }
        }
    }

    Context 'When the session holds no ARM token' {
        BeforeAll {
            $NoTokenMessage = 'No Azure Resource Manager request was sent: the module''s session holds no Azure Resource Manager token. Run Connect-OPIM -IncludeARM to sign in to Azure, and run the command again.'
        }

        It 'refuses a session with <Name> before any request, with ArmTokenAcquisitionFailed' -ForEach @(
            @{ Name = 'no auth state'; Shape = 'NoState' }
            @{ Name = 'a state that is not a dictionary'; Shape = 'NotDictionary' }
            @{ Name = 'no ArmToken key'; Shape = 'NoKey' }
            @{ Name = 'a null ArmToken'; Shape = 'Null' }
            @{ Name = 'an empty SecureString'; Shape = 'Empty' }
            @{ Name = 'an ArmToken that is not a SecureString'; Shape = 'String' }
            @{ Name = 'an ArmToken but no token tenant'; Shape = 'NoTokenTenant' }
        ) {
            $State = switch ($Shape) {
                'NoState' { $null }
                'NotDictionary' { [pscustomobject](New-ArmTestState) }
                'NoKey' { $S = New-ArmTestState; $S.Remove('ArmToken'); $S }
                'Null' { New-ArmTestState -ArmToken $null }
                'Empty' { New-ArmTestState -ArmToken ([securestring]::new()) }
                'String' { New-ArmTestState -ArmToken (New-OPIMTestAccessToken -TenantId $SessionTenant -ObjectId $SessionAccount) }
                'NoTokenTenant' { $S = New-ArmTestState; $S.Remove('TokenTenantId'); $S }
            }
            Set-ArmTestState -State $State
            $Caught = InModuleScope Omnicit.PIM {
                Mock Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 200; Content = '{}' } }
                try { $null = Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01' } catch { $PSItem }
            }
            Should -Invoke -ModuleName Omnicit.PIM Invoke-WebRequest -Times 0 -Scope It
            $Caught | Should -Not -BeNullOrEmpty
            $Caught.FullyQualifiedErrorId | Should -BeExactly 'ArmTokenAcquisitionFailed'
            $Caught.CategoryInfo.Category | Should -Be ([System.Management.Automation.ErrorCategory]::AuthenticationError)
            $Caught.TargetObject | Should -BeExactly '/subscriptions'
            $Caught.Exception.Message | Should -BeExactly $NoTokenMessage
        }

        It 'reads SignInRefused, not ArmTokenAcquisitionFailed, for a latched command without a token (the gate comes first)' {
            $State = New-ArmTestState
            $State.Remove('ArmToken')
            Set-ArmTestState -State $State
            $Caught = InModuleScope Omnicit.PIM {
                Mock Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 200; Content = '{}' } }
                function Initialize-StandIn { $null = Lock-OPIMSignIn }
                function Invoke-RefusedCommand {
                    [CmdletBinding()]
                    param()
                    Initialize-StandIn
                    $Caught = $null
                    try { $null = Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01' } catch { $Caught = $PSItem }
                    $Caught
                }
                Invoke-RefusedCommand
            }
            Should -Invoke -ModuleName Omnicit.PIM Invoke-WebRequest -Times 0 -Scope It
            $Caught.FullyQualifiedErrorId | Should -BeLike 'SignInRefused*'
            $Caught.TargetObject | Should -BeExactly 'Invoke-RefusedCommand'
        }

        It 'sends one request, then refuses the 401 retry, when the refresh leaves the session without an ARM token' {
            Mock -ModuleName Omnicit.PIM Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 401; Content = '{}' } }
            # A refresh that succeeds but leaves no ARM token behind: the retry has nothing to send.
            Mock -ModuleName Omnicit.PIM Initialize-OPIMAuth { & (Get-Module Omnicit.PIM) { $script:_OPIMAuthState.Remove('ArmToken') } }
            $Caught = InModuleScope Omnicit.PIM {
                try { $null = Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01' } catch { $PSItem }
            }
            Should -Invoke -ModuleName Omnicit.PIM Initialize-OPIMAuth -Times 1 -Exactly -Scope It -ParameterFilter { $ForceRefresh -and $IncludeARM }
            # The rejected first request only: the retry is never sent.
            Should -Invoke -ModuleName Omnicit.PIM Invoke-WebRequest -Times 1 -Exactly -Scope It
            $Caught.FullyQualifiedErrorId | Should -BeExactly 'ArmTokenAcquisitionFailed'
        }
    }

    Context 'When the ARM gate refuses a request (OPIM-08, A3, EntraRBAC A19)' {
        # Get-OPIMArmRefusal stands before every request: the first attempt, the 401 retry and every
        # page. A latched command is SignInRefused; an ARM token for another tenant is TenantMismatch,
        # for another account AccountMismatch. A refused request is never sent.
        It 'refuses a request made for a latched command with SignInRefused, sending nothing' {
            Mock -ModuleName Omnicit.PIM Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 200; Content = '{}' } }
            $Caught = InModuleScope Omnicit.PIM {
                function Initialize-StandIn { $null = Lock-OPIMSignIn }
                function Invoke-RefusedCommand {
                    [CmdletBinding()]
                    param()
                    Initialize-StandIn
                    $Caught = $null
                    try { $null = Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01' } catch { $Caught = $PSItem }
                    $Caught
                }
                Invoke-RefusedCommand
            }
            $Caught | Should -Not -BeNullOrEmpty
            $Caught.FullyQualifiedErrorId | Should -BeLike 'SignInRefused*'
            $Caught.CategoryInfo.Category | Should -Be 'AuthenticationError'
            $Caught.TargetObject | Should -BeExactly 'Invoke-RefusedCommand'
            Should -Invoke -ModuleName Omnicit.PIM Invoke-WebRequest -Times 0 -Scope It
        }

        It 'refuses a request a latched command makes through a nested command whose own sign-in succeeded' {
            Mock -ModuleName Omnicit.PIM Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 200; Content = '{}' } }
            $Caught = InModuleScope Omnicit.PIM {
                function Initialize-StandIn { Lock-OPIMSignIn }
                function Invoke-NestedCommand {
                    [CmdletBinding()]
                    param()
                    $Own = Initialize-StandIn
                    Unlock-OPIMSignIn -Invocation $Own
                    $Caught = $null
                    try { $null = Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01' } catch { $Caught = $PSItem }
                    $Caught
                }
                function Invoke-RefusedCommand {
                    [CmdletBinding()]
                    param()
                    $null = Initialize-StandIn
                    Invoke-NestedCommand
                }
                Invoke-RefusedCommand
            }
            $Caught.FullyQualifiedErrorId | Should -BeLike 'SignInRefused*'
            $Caught.TargetObject | Should -BeExactly 'Invoke-RefusedCommand'
            Should -Invoke -ModuleName Omnicit.PIM Invoke-WebRequest -Times 0 -Scope It
        }

        It 'sends the request when the latch table does not exist' {
            Mock -ModuleName Omnicit.PIM Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 200; Content = '{"id":"sent"}' } }
            $Result = InModuleScope Omnicit.PIM {
                Remove-Variable -Scope Script -Name _OPIMSignInLatch -ErrorAction Ignore
                Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01'
            }
            $Result.id | Should -Be 'sent'
            Should -Invoke -ModuleName Omnicit.PIM Invoke-WebRequest -Times 1 -Exactly -Scope It
        }

        It 'sends the request when the table holds only a command that is not on the call stack' {
            Mock -ModuleName Omnicit.PIM Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 200; Content = '{"id":"sent"}' } }
            $R = InModuleScope Omnicit.PIM {
                function Initialize-StandIn { Lock-OPIMSignIn }
                function Invoke-RefusedCommand {
                    [CmdletBinding()]
                    param()
                    Initialize-StandIn
                }
                function Invoke-LaterCommand {
                    [CmdletBinding()]
                    param()
                    Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01'
                }
                # Held here, so the weak table cannot drop the entry before the call below.
                $Other = Invoke-RefusedCommand
                $Value = $null
                $Held = $script:_OPIMSignInLatch.TryGetValue($Other, [ref]$Value)
                @{ Held = $Held; Result = (Invoke-LaterCommand) }
            }
            # Not vacuous: the table holds the other command while the later one sends.
            $R.Held | Should -BeTrue
            $R.Result.id | Should -Be 'sent'
            Should -Invoke -ModuleName Omnicit.PIM Invoke-WebRequest -Times 1 -Exactly -Scope It
        }

        It 'reads no claims of the ARM token for a refused request' {
            Mock -ModuleName Omnicit.PIM Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 200; Content = '{}' } }
            $R = InModuleScope Omnicit.PIM {
                Mock Get-OPIMTokenTenantId { '22222222-2222-2222-2222-222222222222' }
                Mock Get-OPIMTokenObjectId { 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa' }
                function Initialize-StandIn { $null = Lock-OPIMSignIn }
                function Invoke-RefusedCommand {
                    [CmdletBinding()]
                    param()
                    Initialize-StandIn
                    $Caught = $null
                    try { $null = Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01' } catch { $Caught = $PSItem }
                    $Caught
                }
                function Invoke-OpenCommand {
                    [CmdletBinding()]
                    param()
                    $null = Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01'
                }
                $Caught = Invoke-RefusedCommand
                Should -Invoke Get-OPIMTokenTenantId -Times 0 -Scope It
                Should -Invoke Get-OPIMTokenObjectId -Times 0 -Scope It
                Invoke-OpenCommand
                # Not vacuous: the same state's token is read once for a request that is sent.
                Should -Invoke Get-OPIMTokenTenantId -Times 1 -Exactly -Scope It
                Should -Invoke Get-OPIMTokenObjectId -Times 1 -Exactly -Scope It
                $Caught
            }
            $R.FullyQualifiedErrorId | Should -BeLike 'SignInRefused*'
            Should -Invoke -ModuleName Omnicit.PIM Invoke-WebRequest -Times 1 -Exactly -Scope It
        }

        It 'refuses <Kind> on the first attempt and sends nothing' -ForEach @(
            @{ Kind = 'TenantMismatch'; What = 'tenant'; TenantId = '33333333-3333-3333-3333-333333333333'; ObjectId = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa' }
            @{ Kind = 'AccountMismatch'; What = 'account'; TenantId = '22222222-2222-2222-2222-222222222222'; ObjectId = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb' }
        ) {
            Mock -ModuleName Omnicit.PIM Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 200; Content = '{}' } }
            Set-ArmTestToken -TenantId $TenantId -ObjectId $ObjectId
            $Caught = InModuleScope Omnicit.PIM {
                try { $null = Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01' } catch { $PSItem }
            }
            $Caught.FullyQualifiedErrorId | Should -BeExactly $Kind
            $Caught.TargetObject | Should -BeExactly $SessionTenant
            Should -Invoke -ModuleName Omnicit.PIM Invoke-WebRequest -Times 0 -Scope It
        }

        It 'refuses a blank token with TenantMismatch, since its tenant cannot be read, and sends nothing' {
            Mock -ModuleName Omnicit.PIM Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 200; Content = '{}' } }
            Set-ArmTestState -State (New-ArmTestState -ArmToken ([System.Net.NetworkCredential]::new('', '   ').SecurePassword))
            $Caught = InModuleScope Omnicit.PIM {
                try { $null = Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01' } catch { $PSItem }
            }
            $Caught.FullyQualifiedErrorId | Should -BeExactly 'TenantMismatch'
            $Caught.Exception.Message | Should -BeLike 'The tenant of the Azure Resource Manager token could not be read*'
            Should -Invoke -ModuleName Omnicit.PIM Invoke-WebRequest -Times 0 -Scope It
        }

        It 'refuses the retry after a 401 refresh with SignInRefused when the refresh leaves the wrapper latched' {
            Mock -ModuleName Omnicit.PIM Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 401; Content = '{}' } }
            # The refresh's sign-in is refused: Initialize-OPIMAuth latches its caller, and that caller
            # carries on past the refusal when no try is active up the call stack.
            Mock -ModuleName Omnicit.PIM Initialize-OPIMAuth { Lock-NamedFrame -Name 'Invoke-OPIMArmWithRefresh' }
            $Caught = InModuleScope Omnicit.PIM {
                try { $null = Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01' } catch { $PSItem }
            }
            $Caught.FullyQualifiedErrorId | Should -BeLike 'SignInRefused*'
            $Caught.TargetObject | Should -BeExactly 'Invoke-OPIMArmWithRefresh'
            Should -Invoke -ModuleName Omnicit.PIM Initialize-OPIMAuth -Times 1 -Exactly -Scope It -ParameterFilter { $ForceRefresh -and $IncludeARM }
            Should -Invoke -ModuleName Omnicit.PIM Invoke-WebRequest -Times 1 -Exactly -Scope It
        }

        It 'refuses the retry after a 401 refresh with <Kind> when the refresh brings a token for another <What>' -ForEach @(
            @{ Kind = 'TenantMismatch'; What = 'tenant'; TenantId = '33333333-3333-3333-3333-333333333333'; ObjectId = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa' }
            @{ Kind = 'AccountMismatch'; What = 'account'; TenantId = '22222222-2222-2222-2222-222222222222'; ObjectId = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb' }
        ) {
            Mock -ModuleName Omnicit.PIM Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 401; Content = '{}' } }
            Mock -ModuleName Omnicit.PIM Initialize-OPIMAuth { Set-ArmTestToken -TenantId $TenantId -ObjectId $ObjectId }
            $Caught = InModuleScope Omnicit.PIM {
                try { $null = Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01' } catch { $PSItem }
            }
            $Caught.FullyQualifiedErrorId | Should -BeExactly $Kind
            Should -Invoke -ModuleName Omnicit.PIM Initialize-OPIMAuth -Times 1 -Exactly -Scope It
            # The rejected first request only: the retry is never sent.
            Should -Invoke -ModuleName Omnicit.PIM Invoke-WebRequest -Times 1 -Exactly -Scope It
        }

        It 'refuses page 2 with <Kind> and returns no partial list' -ForEach @(
            @{ Kind = 'SignInRefused'; TenantId = $null; ObjectId = $null }
            @{ Kind = 'TenantMismatch'; What = 'tenant'; TenantId = '33333333-3333-3333-3333-333333333333'; ObjectId = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa' }
            @{ Kind = 'AccountMismatch'; What = 'account'; TenantId = '22222222-2222-2222-2222-222222222222'; ObjectId = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb' }
        ) {
            # Page 1 is answered, and while it is answered the session changes the way the case names:
            # the command is latched, or the ARM token is replaced by one for another tenant or account.
            # A page 2 that got through would end the list, so a missing gate fails instead of looping.
            InModuleScope Omnicit.PIM { $script:_OPIMTestCalls = 0 }
            Mock -ModuleName Omnicit.PIM Invoke-WebRequest {
                $Count = & (Get-Module Omnicit.PIM) { $script:_OPIMTestCalls++; $script:_OPIMTestCalls }
                if ($Count -gt 1) { return [PSCustomObject]@{ StatusCode = 200; Content = '{"value":[{"id":"b"}]}' } }
                if ($Kind -eq 'SignInRefused') { Lock-NamedFrame -Name 'Invoke-OPIMArmRequest' }
                else { Set-ArmTestToken -TenantId $TenantId -ObjectId $ObjectId }
                [PSCustomObject]@{ StatusCode = 200; Content = '{"value":[{"id":"a"}],"nextLink":"https://management.azure.com/subscriptions?api-version=2022-12-01&$skipToken=t1"}' }
            }
            $R = InModuleScope Omnicit.PIM {
                $Result = $null
                $Caught = $null
                try { $Result = Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01' -All } catch { $Caught = $PSItem }
                @{ Result = $Result; Caught = $Caught }
            }
            $R.Caught.FullyQualifiedErrorId | Should -BeLike "$Kind*"
            $R.Result | Should -BeNullOrEmpty
            Should -Invoke -ModuleName Omnicit.PIM Invoke-WebRequest -Times 1 -Exactly -Scope It
        }
    }

    Context 'When the session was signed in read-only (the access gate)' {
        # A write -- any method but GET (Test-OPIMWriteRequest) -- is sent only on a state whose Access
        # is exactly 'ReadWrite'. The gate stands after the latch read and before the ARM gate's token
        # claims, the token check and the host check, so a refused write reads no token and sends
        # nothing. Every send of the wrapper passes it: the first attempt, each throttled retry, the
        # 401 retry and every page.
        It 'refuses a <Method> write on a state with Access Read with ReadOnlySession, sends nothing and never converts the ARM token' -ForEach @(
            @{ Method = 'PUT' }
            @{ Method = 'POST' }
            @{ Method = 'PATCH' }
            @{ Method = 'DELETE' }
            @{ Method = 'delete' }
        ) {
            $State = New-ArmTestState
            $State.Access = 'Read'
            Set-ArmTestState -State $State
            $Caught = InModuleScope Omnicit.PIM -Parameters @{ M = $Method } {
                param($M)
                Mock Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 200; Content = '{"id":"x"}' } }
                Mock Get-OPIMTokenTenantId { '22222222-2222-2222-2222-222222222222' }
                Mock Get-OPIMTokenObjectId { 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa' }
                $Caught = $null
                try { $null = Invoke-OPIMArmRequest -Method $M -Path '/x/providers/Microsoft.Authorization/roleAssignmentScheduleRequests/y?api-version=2020-10-01' -Body @{ properties = @{} } } catch { $Caught = $PSItem }
                Should -Invoke Get-OPIMTokenTenantId -Times 0 -Exactly -Scope It
                Should -Invoke Get-OPIMTokenObjectId -Times 0 -Exactly -Scope It
                $Caught
            }
            Should -Invoke -ModuleName Omnicit.PIM Invoke-WebRequest -Times 0 -Exactly -Scope It
            $Caught | Should -Not -BeNullOrEmpty
            $Caught.FullyQualifiedErrorId | Should -BeExactly 'ReadOnlySession'
            $Caught.CategoryInfo.Category | Should -Be ([System.Management.Automation.ErrorCategory]::PermissionDenied)
            $Caught.TargetObject | Should -BeExactly $Method.ToUpperInvariant()
        }

        It 'refuses a write on a state without Access (<Name>) with ReadOnlySession' -ForEach @(
            @{ Name = 'no Access key'; Shape = 'NoKey' }
            @{ Name = 'a null Access'; Shape = 'Null' }
            @{ Name = 'an empty Access'; Shape = 'Empty' }
            @{ Name = 'readwrite in another letter case'; Shape = 'Case' }
            @{ Name = 'no auth state at all'; Shape = 'NoState' }
        ) {
            $State = New-ArmTestState
            switch ($Shape) {
                'NoKey' { $State.Remove('Access') }
                'Null' { $State.Access = $null }
                'Empty' { $State.Access = '' }
                'Case' { $State.Access = 'readwrite' }
                'NoState' { $State = $null }
            }
            Set-ArmTestState -State $State
            $Caught = InModuleScope Omnicit.PIM {
                Mock Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 200; Content = '{"id":"x"}' } }
                Mock Get-OPIMTokenTenantId { '22222222-2222-2222-2222-222222222222' }
                try { $null = Invoke-OPIMArmRequest -Method PUT -Path '/x?api-version=2020-10-01' -Body @{ properties = @{} } } catch { $PSItem }
                Should -Invoke Get-OPIMTokenTenantId -Times 0 -Exactly -Scope It
            }
            Should -Invoke -ModuleName Omnicit.PIM Invoke-WebRequest -Times 0 -Exactly -Scope It
            # Not ArmTokenAcquisitionFailed for the state without a token: the gate comes before the token read.
            $Caught.FullyQualifiedErrorId | Should -BeExactly 'ReadOnlySession'
        }

        It 'sends a GET on a Read state' {
            $State = New-ArmTestState
            $State.Access = 'Read'
            Set-ArmTestState -State $State
            Mock -ModuleName Omnicit.PIM Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 200; Content = '{"value":[{"id":"a"}]}' } }
            $Result = InModuleScope Omnicit.PIM { Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01' -All }
            @($Result.value)[0].id | Should -BeExactly 'a'
            Should -Invoke -ModuleName Omnicit.PIM Invoke-WebRequest -Times 1 -Exactly -Scope It -ParameterFilter { $Method -eq 'GET' }
        }

        It 'sends a write on a ReadWrite state' {
            $State = New-ArmTestState
            $State.Access = 'ReadWrite'
            Set-ArmTestState -State $State
            Mock -ModuleName Omnicit.PIM Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 201; Content = '{"id":"x"}' } }
            $Result = InModuleScope Omnicit.PIM { Invoke-OPIMArmRequest -Method PUT -Path '/x?api-version=2020-10-01' -Body @{ properties = @{} } }
            $Result.id | Should -BeExactly 'x'
            Should -Invoke -ModuleName Omnicit.PIM Invoke-WebRequest -Times 1 -Exactly -Scope It -ParameterFilter { $Method -eq 'PUT' }
        }

        It 'refuses a write on a Read state from a latched command as SignInRefused (the latch comes first)' {
            $State = New-ArmTestState
            $State.Access = 'Read'
            Set-ArmTestState -State $State
            Mock -ModuleName Omnicit.PIM Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 200; Content = '{}' } }
            $Caught = InModuleScope Omnicit.PIM {
                function Initialize-StandIn { $null = Lock-OPIMSignIn }
                function Invoke-RefusedCommand {
                    [CmdletBinding()]
                    param()
                    Initialize-StandIn
                    $Caught = $null
                    try { $null = Invoke-OPIMArmRequest -Method PUT -Path '/x?api-version=2020-10-01' -Body @{} } catch { $Caught = $PSItem }
                    $Caught
                }
                Invoke-RefusedCommand
            }
            $Caught.FullyQualifiedErrorId | Should -BeLike 'SignInRefused*'
            $Caught.TargetObject | Should -BeExactly 'Invoke-RefusedCommand'
            Should -Invoke -ModuleName Omnicit.PIM Invoke-WebRequest -Times 0 -Exactly -Scope It
        }

        It 'never sends the 401 retry of a write when the refresh leaves the session read-only' {
            # The first PUT goes out on a ReadWrite state and is rejected; the refresh signs in again
            # read-only. The retry passes the gate again and is refused: only the first PUT is sent.
            Mock -ModuleName Omnicit.PIM Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 401; Content = '{}' } }
            Mock -ModuleName Omnicit.PIM Initialize-OPIMAuth { & (Get-Module Omnicit.PIM) { $script:_OPIMAuthState['Access'] = 'Read' } }
            $Caught = InModuleScope Omnicit.PIM {
                try { $null = Invoke-OPIMArmRequest -Method PUT -Path '/x?api-version=2020-10-01' -Body @{ properties = @{} } } catch { $PSItem }
            }
            Should -Invoke -ModuleName Omnicit.PIM Initialize-OPIMAuth -Times 1 -Exactly -Scope It -ParameterFilter { $ForceRefresh -and $IncludeARM }
            Should -Invoke -ModuleName Omnicit.PIM Invoke-WebRequest -Times 1 -Exactly -Scope It
            $Caught.FullyQualifiedErrorId | Should -BeExactly 'ReadOnlySession'
        }

        It 'sends nothing and leaves ReadOnlySession as the only record when no try stands up the call stack' {
            $State = New-ArmTestState
            $State.Access = 'Read'
            Set-ArmTestState -State $State
            Mock -ModuleName Omnicit.PIM Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 201; Content = '{"id":"sent"}' } }
            $Run = Invoke-OutsideAnyTry -Script '$R = Invoke-OPIMArmRequest -Method PUT -Path ''/x?api-version=2020-10-01'' -Body @{ properties = @{} } -ErrorAction SilentlyContinue; $R'
            $Run.Output.Count | Should -Be 0
            $Run.ErrorIds | Should -Be @('ReadOnlySession')
            Should -Invoke -ModuleName Omnicit.PIM Invoke-WebRequest -Times 0 -Exactly -Scope It
        }

        It 'checks the access gate in the request function after the latch read and before the ARM gate' {
            # Static check on the function as the module loaded it: Invoke-OPIMArmSingle holds every
            # send, so the order there is the order of every request.
            $Ast = InModuleScope Omnicit.PIM { (Get-Command Invoke-OPIMArmRequest).ScriptBlock.Ast }
            $Single = @($Ast.Body.FindAll({
                        param($Node)
                        $Node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $Node.Name -eq 'Invoke-OPIMArmSingle'
                    }, $true))
            $Single.Count | Should -Be 1
            $Statements = @($Single[0].Body.EndBlock.Statements)
            $Find = {
                param([scriptblock]$Test)
                for ($I = 0; $I -lt $Statements.Count; $I++) { if (& $Test $Statements[$I]) { return $I } }
                return -1
            }
            $Latch = & $Find { param($S) $S.Extent.Text -match '^\$SignInRefusal\s*=\s*Get-OPIMSignInRefusal' }
            $Access = & $Find { param($S) $S -is [System.Management.Automation.Language.IfStatementAst] -and $S.Clauses[0].Item1.Extent.Text -match 'Test-OPIMWriteRequest' }
            $ArmGate = & $Find { param($S) $S.Extent.Text -match '^\$ArmRefusal\s*=\s*Get-OPIMArmRefusal' }
            $TokenRead = & $Find { param($S) $S.Extent.Text -match '^\$ArmToken\s*=\s*\$null' }
            $Latch | Should -BeGreaterOrEqual 0
            $Access | Should -BeGreaterThan $Latch
            $ArmGate | Should -BeGreaterThan $Access
            $TokenRead | Should -BeGreaterThan $ArmGate
            $Gate = $Statements[$Access]
            $Gate.Clauses[0].Item1.Extent.Text | Should -Match "-Transport\s+'Arm'"
            $Gate.Clauses[0].Item1.Extent.Text | Should -Match "-ceq\s+'ReadWrite'"
            $Body = $Gate.Clauses[0].Item2.Statements
            $Body.Count | Should -Be 2
            $Body[0] | Should -BeOfType [System.Management.Automation.Language.ThrowStatementAst]
            $Body[0].Extent.Text | Should -Match 'New-OPIMReadOnlySessionError\s+-Method\s+\$CallMethod'
            $Body[1] | Should -BeOfType [System.Management.Automation.Language.ReturnStatementAst]
        }
    }

    Context 'When no try stands up the call stack (Review Focus 3)' {
        # Under -ErrorAction SilentlyContinue with no try up the call stack a function carries on past
        # its own throw, and a throw inside a catch resumes after that try (Invoke-OutsideAnyTry). Every
        # throw of the wrapper is followed by a return, so nothing is sent after it and nothing is
        # returned. Each test counts the sends, reads what came back and the ids the run left in
        # $global:Error. A mock body that runs in the nested pipeline calls no helper of this file:
        # the file's script scope is not on that pipeline's scope chain, so state is kept in the
        # module's scope instead.
        It 'a request that gets no response leaves ArmTransportError as the only record, and returns nothing' {
            Mock -ModuleName Omnicit.PIM Invoke-WebRequest { throw [System.Exception]::new('No such host is known.') }
            $Run = Invoke-OutsideAnyTry -Script '$R = Invoke-OPIMArmRequest -Path ''/subscriptions?api-version=2022-12-01'' -ErrorAction SilentlyContinue; $R'
            $Run.Output.Count | Should -Be 0
            $Run.ErrorIds | Should -Be @('ArmTransportError')
            Should -Invoke -ModuleName Omnicit.PIM Invoke-WebRequest -Times 1 -Exactly -Scope It
        }

        It 'a non-2xx answer ends the call without handing back its error body as data' {
            Mock -ModuleName Omnicit.PIM Invoke-WebRequest {
                [PSCustomObject]@{ StatusCode = 403; Content = '{"error":{"code":"AuthorizationFailed","message":"denied"}}'; Headers = @{} }
            }
            $Run = Invoke-OutsideAnyTry -Script '$R = Invoke-OPIMArmRequest -Path ''/subscriptions?api-version=2022-12-01'' -ErrorAction SilentlyContinue; $R'
            $Run.Output.Count | Should -Be 0
            $Run.ErrorIds | Should -Be @('AuthorizationFailed')
            Should -Invoke -ModuleName Omnicit.PIM Invoke-WebRequest -Times 1 -Exactly -Scope It
        }

        It 'a non-2xx later page ends the paged read without the partial collection' {
            InModuleScope Omnicit.PIM { $script:_OPIMTestCalls = 0 }
            Mock -ModuleName Omnicit.PIM Invoke-WebRequest {
                $Count = & (Get-Module Omnicit.PIM) { $script:_OPIMTestCalls++; $script:_OPIMTestCalls }
                if ($Count -eq 1) {
                    return [pscustomobject]@{
                        StatusCode = 200; Headers = @{}
                        Content    = '{"value":["a","b"],"nextLink":"https://management.azure.com/subscriptions?api-version=2022-12-01&$skiptoken=p2"}'
                    }
                }
                [pscustomobject]@{ StatusCode = 500; Content = '{"error":{"code":"InternalServerError","message":"boom"}}'; Headers = @{} }
            }
            $Run = Invoke-OutsideAnyTry -Script '$R = Invoke-OPIMArmRequest -Path ''/subscriptions?api-version=2022-12-01'' -All -ErrorAction SilentlyContinue; $R'
            # Nothing on the success channel: two items must never read as the whole collection.
            $Run.Output.Count | Should -Be 0
            $Run.ErrorIds | Should -Be @('InternalServerError')
            Should -Invoke -ModuleName Omnicit.PIM Invoke-WebRequest -Times 2 -Exactly -Scope It
        }

        It 'a later page that gets no response leaves ArmTransportError as the only record, and returns nothing' {
            InModuleScope Omnicit.PIM { $script:_OPIMTestCalls = 0 }
            Mock -ModuleName Omnicit.PIM Invoke-WebRequest {
                $Count = & (Get-Module Omnicit.PIM) { $script:_OPIMTestCalls++; $script:_OPIMTestCalls }
                if ($Count -eq 1) {
                    return [pscustomobject]@{
                        StatusCode = 200; Headers = @{}
                        Content    = '{"value":["a","b"],"nextLink":"https://management.azure.com/subscriptions?api-version=2022-12-01&$skiptoken=p2"}'
                    }
                }
                throw [System.Exception]::new('The response ended prematurely.')
            }
            $Run = Invoke-OutsideAnyTry -Script '$R = Invoke-OPIMArmRequest -Path ''/subscriptions?api-version=2022-12-01'' -All -ErrorAction SilentlyContinue; $R'
            $Run.Output.Count | Should -Be 0
            $Run.ErrorIds | Should -Be @('ArmTransportError')
            Should -Invoke -ModuleName Omnicit.PIM Invoke-WebRequest -Times 2 -Exactly -Scope It
        }

        It 'a latched command sends nothing and returns nothing' {
            Mock -ModuleName Omnicit.PIM Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 200; Content = '{"value":["sent"]}' } }
            $Run = Invoke-OutsideAnyTry -Script @'
function Initialize-StandIn { $null = Lock-OPIMSignIn }
function Invoke-RefusedCommand {
    [CmdletBinding()]
    param()
    Initialize-StandIn
    Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01' -ErrorAction SilentlyContinue
}
$R = Invoke-RefusedCommand
$R
'@
            $Run.Output.Count | Should -Be 0
            $Run.ErrorIds | Should -Be @('SignInRefused')
            Should -Invoke -ModuleName Omnicit.PIM Invoke-WebRequest -Times 0 -Scope It
        }

        It 'a token for another <What> sends nothing and returns nothing' -ForEach @(
            @{ Kind = 'TenantMismatch'; What = 'tenant'; TenantId = '33333333-3333-3333-3333-333333333333'; ObjectId = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa' }
            @{ Kind = 'AccountMismatch'; What = 'account'; TenantId = '22222222-2222-2222-2222-222222222222'; ObjectId = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb' }
        ) {
            Mock -ModuleName Omnicit.PIM Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 200; Content = '{"value":["sent"]}' } }
            Set-ArmTestToken -TenantId $TenantId -ObjectId $ObjectId
            $Run = Invoke-OutsideAnyTry -Script '$R = Invoke-OPIMArmRequest -Path ''/subscriptions?api-version=2022-12-01'' -ErrorAction SilentlyContinue; $R'
            $Run.Output.Count | Should -Be 0
            $Run.ErrorIds | Should -Be @($Kind)
            Should -Invoke -ModuleName Omnicit.PIM Invoke-WebRequest -Times 0 -Scope It
        }

        It 'a refused refresh sends no retry and returns nothing' {
            Mock -ModuleName Omnicit.PIM Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 401; Content = '{}'; Headers = @{} } }
            InModuleScope Omnicit.PIM {
                # Lock-NamedFrame inline, in the module's scope: the refused refresh latches its caller.
                Mock Initialize-OPIMAuth {
                    $Frame = @(Get-PSCallStack | Where-Object { $null -ne $_.InvocationInfo -and $_.InvocationInfo.MyCommand.Name -eq 'Invoke-OPIMArmWithRefresh' })[0]
                    if ($null -eq $script:_OPIMSignInLatch) {
                        $script:_OPIMSignInLatch = [System.Runtime.CompilerServices.ConditionalWeakTable[object, object]]::new()
                    }
                    $script:_OPIMSignInLatch.AddOrUpdate($Frame.InvocationInfo, $true)
                }
            }
            $Run = Invoke-OutsideAnyTry -Script '$R = Invoke-OPIMArmRequest -Path ''/subscriptions?api-version=2022-12-01'' -ErrorAction SilentlyContinue; $R'
            $Run.Output.Count | Should -Be 0
            $Run.ErrorIds | Should -Be @('SignInRefused')
            Should -Invoke -ModuleName Omnicit.PIM Initialize-OPIMAuth -Times 1 -Exactly -Scope It
            # One request, the rejected one: the retry after the refused refresh never goes out.
            Should -Invoke -ModuleName Omnicit.PIM Invoke-WebRequest -Times 1 -Exactly -Scope It
        }

        It 'a session with <Name> sends no request and leaves ArmTokenAcquisitionFailed as the only record' -ForEach @(
            @{ Name = 'no ArmToken key'; Shape = 'NoKey' }
            @{ Name = 'an empty ArmToken'; Shape = 'Empty' }
            @{ Name = 'no auth state at all'; Shape = 'NoState' }
        ) {
            $State = switch ($Shape) {
                'NoKey' { $S = New-ArmTestState; $S.Remove('ArmToken'); $S }
                'Empty' { New-ArmTestState -ArmToken ([securestring]::new()) }
                'NoState' { $null }
            }
            Set-ArmTestState -State $State
            Mock -ModuleName Omnicit.PIM Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 200; Content = '{"value":["sent"]}' } }
            $Run = Invoke-OutsideAnyTry -Script '$R = Invoke-OPIMArmRequest -Path ''/subscriptions?api-version=2022-12-01'' -ErrorAction SilentlyContinue; $R'
            $Run.Output.Count | Should -Be 0
            $Run.ErrorIds | Should -Be @('ArmTokenAcquisitionFailed')
            Should -Invoke -ModuleName Omnicit.PIM Invoke-WebRequest -Times 0 -Scope It
        }
    }

    Context 'When a request path would leave the session''s ARM host' {
        # The caller's path is appended to the session's ARM host, so a path that starts with '@', '.'
        # or ':' would move the uri -- and the token -- to another host. Every request's uri is checked
        # before it is sent: absolute, https, and the session's ARM host. A refusal is a terminating
        # error with no error id (category SecurityError) that names neither the path nor any host.
        BeforeAll {
            $HostRefusal = 'No Azure Resource Manager request was sent: the request path does not stay on the session''s Azure Resource Manager host.'
        }

        It 'refuses <Name> and sends nothing' -ForEach @(
            @{ Name = 'a path that starts with user info'; Path = '@evil.example.com/providers/x?api-version=2020-10-01' }
            @{ Name = 'a path that extends the host name'; Path = '.evil.example.com/providers/x?api-version=2020-10-01' }
            @{ Name = 'a path with a port and user info'; Path = ':8443@evil.example.com/providers/x?api-version=2020-10-01' }
            @{ Name = 'a path that names another port on the session''s host'; Path = ':8443/providers/x?api-version=2020-10-01' }
            @{ Name = 'a path without a leading slash'; Path = 'providers/x?api-version=2020-10-01' }
            @{ Name = 'a path that makes the uri unparsable'; Path = ':notaport/providers/x?api-version=2020-10-01' }
        ) {
            Mock -ModuleName Omnicit.PIM Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 200; Content = '{"value":["sent"]}' } }
            $R = InModuleScope Omnicit.PIM -Parameters @{ Path = $Path } {
                param($Path)
                $Result = $null
                $Caught = $null
                try { $Result = Invoke-OPIMArmRequest -Path $Path } catch { $Caught = $PSItem }
                @{ Result = $Result; Caught = $Caught }
            }
            Should -Invoke -ModuleName Omnicit.PIM Invoke-WebRequest -Times 0 -Scope It
            $R.Result | Should -BeNullOrEmpty
            $R.Caught | Should -Not -BeNullOrEmpty
            $R.Caught.CategoryInfo.Category | Should -Be ([System.Management.Automation.ErrorCategory]::SecurityError)
            # No error id: the record's id is only the name of the command that raised it.
            $R.Caught.FullyQualifiedErrorId | Should -BeExactly 'Invoke-OPIMArmRequest'
            $R.Caught.Exception.Message | Should -BeExactly $HostRefusal
            $R.Caught.Exception.Message | Should -Not -Match 'evil'
            $R.Caught.Exception.Message.Contains($Path) | Should -BeFalse
            $R.Caught.TargetObject | Should -BeNullOrEmpty
        }

        It 'refuses a session whose ARM resource url is not https, and sends nothing' {
            $State = New-ArmTestState
            $State.ArmResourceUrl = 'http://management.azure.com'
            Set-ArmTestState -State $State
            Mock -ModuleName Omnicit.PIM Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 200; Content = '{"value":["sent"]}' } }
            $Caught = InModuleScope Omnicit.PIM {
                try { $null = Invoke-OPIMArmRequest -Path '/providers/x?api-version=2020-10-01' } catch { $PSItem }
            }
            Should -Invoke -ModuleName Omnicit.PIM Invoke-WebRequest -Times 0 -Scope It
            $Caught.CategoryInfo.Category | Should -Be ([System.Management.Automation.ErrorCategory]::SecurityError)
            $Caught.Exception.Message | Should -BeExactly $HostRefusal
        }

        It 'sends a path on the session''s ARM host' {
            Mock -ModuleName Omnicit.PIM Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 200; Content = '{"value":["sent"]}' } }
            $Result = InModuleScope Omnicit.PIM { Invoke-OPIMArmRequest -Path '/providers/x?api-version=2020-10-01' }
            @($Result.value) | Should -Be @('sent')
            Should -Invoke -ModuleName Omnicit.PIM Invoke-WebRequest -Times 1 -Exactly -Scope It -ParameterFilter {
                $Uri.Host -eq 'management.azure.com' -and
                $Uri.OriginalString -ceq 'https://management.azure.com/providers/x?api-version=2020-10-01'
            }
        }

        It 'sends a path that names the default https port of the session''s host' {
            # Control for the port refusal: the port is compared, not merely refused when written.
            Mock -ModuleName Omnicit.PIM Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 200; Content = '{"value":["sent"]}' } }
            $Result = InModuleScope Omnicit.PIM { Invoke-OPIMArmRequest -Path ':443/providers/x?api-version=2020-10-01' }
            @($Result.value) | Should -Be @('sent')
            Should -Invoke -ModuleName Omnicit.PIM Invoke-WebRequest -Times 1 -Exactly -Scope It -ParameterFilter {
                $Uri.Host -eq 'management.azure.com' -and $Uri.Port -eq 443
            }
        }

        It 'sends nothing and returns nothing outside any try under -ErrorAction SilentlyContinue' {
            Mock -ModuleName Omnicit.PIM Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 200; Content = '{"value":["sent"]}' } }
            $Run = Invoke-OutsideAnyTry -Script '$R = Invoke-OPIMArmRequest -Path ''@evil.example.com/providers/x?api-version=2020-10-01'' -ErrorAction SilentlyContinue; $R'
            $Run.Output.Count | Should -Be 0
            $Run.ErrorIds | Should -Be @('Invoke-OPIMArmRequest')
            Should -Invoke -ModuleName Omnicit.PIM Invoke-WebRequest -Times 0 -Scope It
        }
    }

    Context 'When a 2xx body cannot be read' {
        # A 2xx body that does not parse, and with -All a page with no body at all, a page without value
        # or a next link to a page already requested, is a failed read: ArmTransportError, category
        # InvalidResult, the caller's path as its target -- never a partial or a duplicated list, and
        # never a second request for the same page. Without -All an empty body is still no content
        # ($null). The mock answers request n with the n-th body of
        # $script:_OPIMTestBodies, records every uri, and past the list answers a last page with no next
        # link, so a walk that goes wrong ends instead of hanging.
        BeforeAll {
            InModuleScope Omnicit.PIM {
                Mock Invoke-WebRequest {
                    $script:_OPIMTestSent.Add($Uri.OriginalString)
                    $Index = $script:_OPIMTestSent.Count
                    $Content = if ($Index -le @($script:_OPIMTestBodies).Count) { $script:_OPIMTestBodies[$Index - 1] } else { '{"value":[{"id":"late"}]}' }
                    [PSCustomObject]@{ StatusCode = 200; Content = $Content }
                }
            }
        }
        BeforeEach {
            InModuleScope Omnicit.PIM {
                $script:_OPIMTestSent = [System.Collections.Generic.List[string]]::new()
                $script:_OPIMTestBodies = @()
            }
        }
        AfterAll {
            InModuleScope Omnicit.PIM {
                $script:_OPIMTestSent = $null
                $script:_OPIMTestBodies = $null
            }
        }

        It 'fails <Name> with one ArmTransportError inside a try, and returns nothing' -ForEach @(
            @{ Name = 'an empty later page'; All = $true; Sends = 3; Message = 'Page 3: Azure Resource Manager returned a body that could not be read, so the list is incomplete.'
                Bodies = @('{"value":[{"id":"a"}],"nextLink":"https://management.azure.com/subs?api-version=2022-12-01&$skiptoken=2"}', '{"value":[{"id":"b"}],"nextLink":"https://management.azure.com/subs?api-version=2022-12-01&$skiptoken=3"}', '') }
            @{ Name = 'an unparsable later page'; All = $true; Sends = 3; Message = 'Page 3: Azure Resource Manager returned a body that could not be read, so the list is incomplete.'
                Bodies = @('{"value":[{"id":"a"}],"nextLink":"https://management.azure.com/subs?api-version=2022-12-01&$skiptoken=2"}', '{"value":[{"id":"b"}],"nextLink":"https://management.azure.com/subs?api-version=2022-12-01&$skiptoken=3"}', '<html>not json</html>') }
            @{ Name = 'an empty first page under -All'; All = $true; Sends = 1; Message = 'Page 1: Azure Resource Manager returned a body that could not be read, so the list is incomplete.'
                Bodies = @('') }
            @{ Name = 'an unparsable single response'; All = $false; Sends = 1; Message = 'Azure Resource Manager returned a body that could not be read.'
                Bodies = @('<html>not json</html>') }
            @{ Name = 'a first page without value under -All'; All = $true; Sends = 1; Message = 'Page 1: Azure Resource Manager returned a body that could not be read, so the list is incomplete.'
                Bodies = @('{"items":[{"id":"a"}]}') }
            @{ Name = 'a later page without value'; All = $true; Sends = 2; Message = 'Page 2: Azure Resource Manager returned a body that could not be read, so the list is incomplete.'
                Bodies = @('{"value":[{"id":"a"}],"nextLink":"https://management.azure.com/subscriptions?api-version=2022-12-01&$skiptoken=2"}', '{"items":[{"id":"b"}],"nextLink":"https://management.azure.com/subscriptions?api-version=2022-12-01&$skiptoken=3"}') }
            @{ Name = 'a later page whose next link points back to the first page'; All = $true; Sends = 2; Message = 'Page 2: Azure Resource Manager returned a body that could not be read, so the list is incomplete.'
                Bodies = @('{"value":[{"id":"a"}],"nextLink":"https://management.azure.com/subscriptions?api-version=2022-12-01&$skiptoken=2"}', '{"value":[{"id":"b"}],"nextLink":"https://management.azure.com/subscriptions?api-version=2022-12-01"}') }
            @{ Name = 'a later page whose next link points back to the first page in other letter case'; All = $true; Sends = 2; Message = 'Page 2: Azure Resource Manager returned a body that could not be read, so the list is incomplete.'
                Bodies = @('{"value":[{"id":"a"}],"nextLink":"https://management.azure.com/subscriptions?api-version=2022-12-01&$skiptoken=2"}', '{"value":[{"id":"b"}],"nextLink":"https://management.azure.com/SUBSCRIPTIONS?api-version=2022-12-01"}') }
            @{ Name = 'a later page whose next link points to itself'; All = $true; Sends = 2; Message = 'Page 2: Azure Resource Manager returned a body that could not be read, so the list is incomplete.'
                Bodies = @('{"value":[{"id":"a"}],"nextLink":"https://management.azure.com/subscriptions?api-version=2022-12-01&$skiptoken=2"}', '{"value":[{"id":"b"}],"nextLink":"https://management.azure.com/subscriptions?api-version=2022-12-01&$skiptoken=2"}') }
        ) {
            InModuleScope Omnicit.PIM -Parameters @{ Bodies = $Bodies } { param($Bodies) $script:_OPIMTestBodies = @($Bodies) }
            $R = InModuleScope Omnicit.PIM -Parameters @{ All = $All } {
                param($All)
                $Result = $null
                $Caught = $null
                try { $Result = Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01' -All:$All } catch { $Caught = $PSItem }
                @{ Result = $Result; Caught = $Caught; Sent = @($script:_OPIMTestSent) }
            }
            $R.Result | Should -BeNullOrEmpty
            $R.Caught.FullyQualifiedErrorId | Should -BeExactly 'ArmTransportError'
            $R.Caught.CategoryInfo.Category | Should -Be ([System.Management.Automation.ErrorCategory]::InvalidResult)
            $R.Caught.Exception.Message | Should -BeExactly $Message
            # The caller's path, never a next link.
            $R.Caught.TargetObject | Should -BeExactly '/subscriptions?api-version=2022-12-01'
            @($R.Sent).Count | Should -Be $Sends
            @($R.Sent | Select-Object -Unique).Count | Should -Be $Sends -Because 'no link is requested twice'
        }

        It 'fails <Name> outside any try under -ErrorAction SilentlyContinue: no link twice, nothing returned' -ForEach @(
            @{ Name = 'an empty later page'; All = $true; Sends = 3
                Bodies = @('{"value":[{"id":"a"}],"nextLink":"https://management.azure.com/subs?api-version=2022-12-01&$skiptoken=2"}', '{"value":[{"id":"b"}],"nextLink":"https://management.azure.com/subs?api-version=2022-12-01&$skiptoken=3"}', '') }
            @{ Name = 'an unparsable later page'; All = $true; Sends = 3
                Bodies = @('{"value":[{"id":"a"}],"nextLink":"https://management.azure.com/subs?api-version=2022-12-01&$skiptoken=2"}', '{"value":[{"id":"b"}],"nextLink":"https://management.azure.com/subs?api-version=2022-12-01&$skiptoken=3"}', '<html>not json</html>') }
            @{ Name = 'an empty first page under -All'; All = $true; Sends = 1; Bodies = @('') }
            @{ Name = 'an unparsable single response'; All = $false; Sends = 1; Bodies = @('<html>not json</html>') }
            @{ Name = 'a first page without value under -All'; All = $true; Sends = 1; Bodies = @('{"items":[{"id":"a"}]}') }
            @{ Name = 'a later page without value'; All = $true; Sends = 2
                Bodies = @('{"value":[{"id":"a"}],"nextLink":"https://management.azure.com/subscriptions?api-version=2022-12-01&$skiptoken=2"}', '{"items":[{"id":"b"}],"nextLink":"https://management.azure.com/subscriptions?api-version=2022-12-01&$skiptoken=3"}') }
            @{ Name = 'a later page whose next link points back to the first page'; All = $true; Sends = 2
                Bodies = @('{"value":[{"id":"a"}],"nextLink":"https://management.azure.com/subscriptions?api-version=2022-12-01&$skiptoken=2"}', '{"value":[{"id":"b"}],"nextLink":"https://management.azure.com/subscriptions?api-version=2022-12-01"}') }
            @{ Name = 'a later page whose next link points to itself'; All = $true; Sends = 2
                Bodies = @('{"value":[{"id":"a"}],"nextLink":"https://management.azure.com/subscriptions?api-version=2022-12-01&$skiptoken=2"}', '{"value":[{"id":"b"}],"nextLink":"https://management.azure.com/subscriptions?api-version=2022-12-01&$skiptoken=2"}') }
        ) {
            InModuleScope Omnicit.PIM -Parameters @{ Bodies = $Bodies } { param($Bodies) $script:_OPIMTestBodies = @($Bodies) }
            $Switch = if ($All) { ' -All' } else { '' }
            $Run = Invoke-OutsideAnyTry -Script ('$R = Invoke-OPIMArmRequest -Path ''/subscriptions?api-version=2022-12-01''' + $Switch + ' -ErrorAction SilentlyContinue; $R')
            $Run.Output.Count | Should -Be 0
            $Run.ErrorIds | Should -Be @('ArmTransportError')
            $Sent = InModuleScope Omnicit.PIM { @($script:_OPIMTestSent) }
            @($Sent).Count | Should -Be $Sends
            @($Sent | Select-Object -Unique).Count | Should -Be $Sends -Because 'no link is requested twice'
        }

        It 'returns $null for an empty 200 body without -All' {
            InModuleScope Omnicit.PIM {
                $script:_OPIMTestBodies = @('')
                Invoke-OPIMArmRequest -Path '/x?api-version=2020-10-01' | Should -BeNullOrEmpty
                @($script:_OPIMTestSent).Count | Should -Be 1
            }
        }
    }

    Context 'When a write is answered with no body' {
        # A 2xx answer to a PUT, POST or PATCH with no body says nothing of what ARM made of the request,
        # so it is a failed read: ArmTransportError, category InvalidResult, the caller's path as its
        # target, and nothing returned. The request may have been accepted, and the message says so.
        BeforeAll {
            $NoBodyMessage = 'Azure Resource Manager returned no body for the request, so its answer could not be read; the request may have been accepted.'
        }

        It 'fails a <Method> answered <Status> with <Name> inside a try, and returns nothing' -ForEach @(
            @{ Method = 'PUT'; Status = 201; Name = 'an empty body'; Content = '' }
            @{ Method = 'PUT'; Status = 200; Name = 'a body of white space'; Content = "  `r`n" }
            @{ Method = 'POST'; Status = 202; Name = 'an empty body'; Content = '' }
            @{ Method = 'PATCH'; Status = 200; Name = 'an empty body'; Content = '' }
        ) {
            Mock -ModuleName Omnicit.PIM Invoke-WebRequest { [PSCustomObject]@{ StatusCode = $Status; Content = $Content } }
            $R = InModuleScope Omnicit.PIM -Parameters @{ Method = $Method } {
                param($Method)
                $Result = $null
                $Caught = $null
                try { $Result = Invoke-OPIMArmRequest -Method $Method -Path '/x/providers/y/z?api-version=2020-10-01' -Body @{ properties = @{} } } catch { $Caught = $PSItem }
                @{ Result = $Result; Caught = $Caught }
            }
            $R.Result | Should -BeNullOrEmpty
            $R.Caught.FullyQualifiedErrorId | Should -BeExactly 'ArmTransportError'
            $R.Caught.CategoryInfo.Category | Should -Be ([System.Management.Automation.ErrorCategory]::InvalidResult)
            $R.Caught.Exception.Message | Should -BeExactly $NoBodyMessage
            $R.Caught.TargetObject | Should -BeExactly '/x/providers/y/z?api-version=2020-10-01'
            Should -Invoke -ModuleName Omnicit.PIM Invoke-WebRequest -Times 1 -Exactly -Scope It
        }

        It 'fails a PUT answered with no body outside any try under -ErrorAction SilentlyContinue, and returns nothing' {
            Mock -ModuleName Omnicit.PIM Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 201; Content = '' } }
            $Run = Invoke-OutsideAnyTry -Script '$R = Invoke-OPIMArmRequest -Method PUT -Path ''/x?api-version=2020-10-01'' -Body @{ properties = @{} } -ErrorAction SilentlyContinue; $R'
            $Run.Output.Count | Should -Be 0
            $Run.ErrorIds | Should -Be @('ArmTransportError')
            Should -Invoke -ModuleName Omnicit.PIM Invoke-WebRequest -Times 1 -Exactly -Scope It
        }

        It 'returns $null for a <Method> answered with no body' -ForEach @(
            @{ Method = 'GET' }
            @{ Method = 'DELETE' }
        ) {
            # Control: only a write has an answer that must be read.
            Mock -ModuleName Omnicit.PIM Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 200; Content = '' } }
            $R = InModuleScope Omnicit.PIM -Parameters @{ Method = $Method } {
                param($Method)
                Invoke-OPIMArmRequest -Method $Method -Path '/x?api-version=2020-10-01'
            }
            $R | Should -BeNullOrEmpty
            Should -Invoke -ModuleName Omnicit.PIM Invoke-WebRequest -Times 1 -Exactly -Scope It
        }

        It 'returns the answer of a PUT that carries a body' {
            Mock -ModuleName Omnicit.PIM Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 201; Content = '{"name":"r1"}' } }
            $R = InModuleScope Omnicit.PIM { Invoke-OPIMArmRequest -Method PUT -Path '/x?api-version=2020-10-01' -Body @{ properties = @{} } }
            $R.name | Should -BeExactly 'r1'
        }
    }

    Context 'When a record of a page request names its request' {
        # ArmTransportError and ArmTokenAcquisitionFailed name the path without its query string: a
        # page is requested by its next link's path and query, and that query can carry a skip token.
        It 'names a page that gets no response by its path without the query' {
            InModuleScope Omnicit.PIM {
                $script:ArmCallCount = 0
                Mock Invoke-WebRequest {
                    $script:ArmCallCount++
                    if ($script:ArmCallCount -gt 1) { throw [System.Exception]::new('The response ended prematurely.') }
                    [PSCustomObject]@{ StatusCode = 200; Content = '{"value":[{"id":"a"}],"nextLink":"https://management.azure.com/next?api-version=2022-12-01&$skiptoken=secret-skip"}' }
                }
                $Caught = $null
                try { $null = Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01' -All } catch { $Caught = $PSItem }
                $Caught.FullyQualifiedErrorId | Should -BeExactly 'ArmTransportError'
                $Caught.TargetObject | Should -BeExactly '/next'
                Should -Invoke Invoke-WebRequest -Times 2 -Exactly -Scope It
            }
        }

        It 'names a page refused for a missing token by its path without the query' {
            InModuleScope Omnicit.PIM {
                $script:ArmCallCount = 0
                Mock Invoke-WebRequest {
                    $script:ArmCallCount++
                    # A page 2 that got through ends the list, so a missing check fails instead of looping.
                    if ($script:ArmCallCount -gt 1) { return [PSCustomObject]@{ StatusCode = 200; Content = '{"value":[{"id":"b"}]}' } }
                    # The session loses its ARM token while page 1 is answered.
                    $script:_OPIMAuthState.Remove('ArmToken')
                    [PSCustomObject]@{ StatusCode = 200; Content = '{"value":[{"id":"a"}],"nextLink":"https://management.azure.com/next?api-version=2022-12-01&$skiptoken=secret-skip"}' }
                }
                $Caught = $null
                try { $null = Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01' -All } catch { $Caught = $PSItem }
                $Caught.FullyQualifiedErrorId | Should -BeExactly 'ArmTokenAcquisitionFailed'
                $Caught.TargetObject | Should -BeExactly '/next'
                Should -Invoke Invoke-WebRequest -Times 1 -Exactly -Scope It
            }
        }
    }

    Context 'When -All reaches the page limit (EntraRBAC #67)' {
        # The walk reads Get-OPIMPageWalkLimit once per call and refuses the page after the limit
        # before it is requested: ArmTransportError, category InvalidResult, the caller's path as its
        # target and a message that names the page and the limit -- never a list cut short. The limit
        # is mocked in the module scope to the number each test sets. The mock of Invoke-WebRequest
        # answers request n with the n-th body of $script:_OPIMTestBodies, records every uri, and past
        # the list answers a last page with no next link, so a walk that goes wrong ends.
        BeforeAll {
            InModuleScope Omnicit.PIM {
                Mock Invoke-WebRequest {
                    $script:_OPIMTestSent.Add($Uri.OriginalString)
                    $Index = $script:_OPIMTestSent.Count
                    $Content = if ($Index -le @($script:_OPIMTestBodies).Count) { $script:_OPIMTestBodies[$Index - 1] } else { '{"value":[{"id":"late"}]}' }
                    [PSCustomObject]@{ StatusCode = 200; Content = $Content }
                }
                Mock Get-OPIMPageWalkLimit { $script:_OPIMTestPageLimit }
            }
            $script:LimitBodies = @(
                '{"value":[{"id":"a"}],"nextLink":"https://management.azure.com/subscriptions?api-version=2022-12-01&$skiptoken=2"}'
                '{"value":[{"id":"b"}],"nextLink":"https://management.azure.com/subscriptions?api-version=2022-12-01&$skiptoken=3"}'
                '{"value":[{"id":"c"}],"nextLink":"https://management.azure.com/subscriptions?api-version=2022-12-01&$skiptoken=4"}'
                '{"value":[{"id":"d"}]}'
            )
        }
        BeforeEach {
            InModuleScope Omnicit.PIM -Parameters @{ Bodies = $script:LimitBodies } {
                param($Bodies)
                $script:_OPIMTestSent = [System.Collections.Generic.List[string]]::new()
                $script:_OPIMTestBodies = @($Bodies)
                # The real limit unless a test sets a smaller one.
                $script:_OPIMTestPageLimit = 100000
            }
        }
        AfterAll {
            InModuleScope Omnicit.PIM {
                $script:_OPIMTestSent = $null
                $script:_OPIMTestBodies = $null
                $script:_OPIMTestPageLimit = $null
            }
        }

        It 'refuses page <Page> at a limit of <Limit> before it is requested' -ForEach @(
            @{ Limit = 2; Page = 3 }
            @{ Limit = 1; Page = 2 }
        ) {
            $R = InModuleScope Omnicit.PIM -Parameters @{ Limit = $Limit } {
                param($Limit)
                $script:_OPIMTestPageLimit = $Limit
                $Result = $null
                $Caught = $null
                try { $Result = Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01' -All } catch { $Caught = $PSItem }
                @{ Result = $Result; Caught = $Caught; Sent = @($script:_OPIMTestSent) }
            }
            $R.Result | Should -BeNullOrEmpty
            $R.Caught | Should -Not -BeNullOrEmpty -Because 'a walk past the limit fails, it is never cut short'
            $R.Caught.FullyQualifiedErrorId | Should -BeExactly 'ArmTransportError'
            $R.Caught.CategoryInfo.Category | Should -Be ([System.Management.Automation.ErrorCategory]::InvalidResult)
            $R.Caught.Exception.Message | Should -BeExactly "Page $Page`: the list reached the limit of $Limit pages and the page after it was not requested, so the list is incomplete."
            $R.Caught.Exception.Message | Should -Not -Match 'skiptoken|://'
            # The caller's path, never a next link.
            $R.Caught.TargetObject | Should -BeExactly '/subscriptions?api-version=2022-12-01'
            @($R.Sent).Count | Should -Be $Limit
            @($R.Sent | Where-Object { $_ -like "*skiptoken=$Page" }).Count | Should -Be 0 -Because 'the page after the limit is never requested'
            Should -Invoke -ModuleName Omnicit.PIM Invoke-WebRequest -Times $Limit -Exactly -Scope It
            Should -Invoke -ModuleName Omnicit.PIM Get-OPIMPageWalkLimit -Times 1 -Exactly -Scope It
        }

        It 'returns a list of exactly as many pages as the limit' {
            InModuleScope Omnicit.PIM {
                $script:_OPIMTestPageLimit = 2
                $script:_OPIMTestBodies = @(
                    '{"value":[{"id":"a"}],"nextLink":"https://management.azure.com/subscriptions?api-version=2022-12-01&$skiptoken=2"}'
                    '{"value":[{"id":"b"}]}'
                )
                $Result = Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01' -All
                @($Result.value.id) | Should -Be @('a', 'b')
                Should -Invoke Invoke-WebRequest -Times 2 -Exactly -Scope It
            }
        }

        It 'reads the limit once per call, however many pages it reads' {
            InModuleScope Omnicit.PIM {
                $script:_OPIMTestPageLimit = 5
                $Result = Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01' -All
                @($Result.value.id) | Should -Be @('a', 'b', 'c', 'd')
                Should -Invoke Invoke-WebRequest -Times 4 -Exactly -Scope It
                Should -Invoke Get-OPIMPageWalkLimit -Times 1 -Exactly -Scope It
            }
        }

        It 'does not read the limit for a request without -All' {
            InModuleScope Omnicit.PIM {
                $null = Invoke-OPIMArmRequest -Path '/subscriptions?api-version=2022-12-01'
                Should -Invoke Invoke-WebRequest -Times 1 -Exactly -Scope It
                Should -Invoke Get-OPIMPageWalkLimit -Times 0 -Scope It
            }
        }

        It 'returns nothing outside any try at the page limit, and leaves ArmTransportError as the only record' {
            InModuleScope Omnicit.PIM { $script:_OPIMTestPageLimit = 1 }
            $Run = Invoke-OutsideAnyTry -Script '$R = Invoke-OPIMArmRequest -Path ''/subscriptions?api-version=2022-12-01'' -All -ErrorAction SilentlyContinue; $R'
            $Run.Output.Count | Should -Be 0
            $Run.ErrorIds | Should -Be @('ArmTransportError')
            Should -Invoke -ModuleName Omnicit.PIM Invoke-WebRequest -Times 1 -Exactly -Scope It
        }
    }
}

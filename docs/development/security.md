# Security rules in full

Moved verbatim out of `CLAUDE.md`, which keeps the hard rules and a table of these files.
A section named in bold, such as **Error Handling**, is a `##` section of `CLAUDE.md` or of a
file in `docs/development/`; the table in `CLAUDE.md` says which file holds it. A file:line
reference was measured when the text was written and can drift; re-measure before relying on it.

## SECURITY (Hard Rules - High Privilege)

This module activates **privileged Entra ID directory roles, Azure resource roles and PIM group
memberships** for the signed-in user. These rules are non-negotiable:

1. **Claude never makes live calls against a customer tenant, and CI never authenticates to a
   tenant.** Live verification happens only in the operator's designated test tenant, only as a
   dedicated test identity -- never with the operator's own account -- and only when the operator
   has asked for that run.
2. **Every unit test mocks authentication and the transport at the module boundary**:
   `Initialize-OPIMAuth` always, `Invoke-OPIMGraphRequest` for Graph, `Invoke-OPIMArmRequest` for
   Azure, and the raw SDK calls, `Invoke-WebRequest` and AzAuth's `Get-AzToken` only where a
   function makes them directly (see **Testing Conventions**). `Initialize-OPIMAuth`'s own test
   file runs the real function with every transport mocked, the tripwire suite's known-answer case
   runs it with only the tripwire in front of `Get-AzToken`, and `Invoke-OPIMArmRequest`'s runs the
   real transport with `Invoke-WebRequest` mocked. The clean-process sign-in test of
   `tests/QA/module.tests.ps1` imports the built module in a child process behind a closed proxy,
   with stand-ins for `Get-AzToken` and the transport commands. Nothing in CI or tests
   authenticates. The
   transport tripwire, which every unit test file installs and `tests/QA/testhygiene.tests.ps1`
   holds in place, records and refuses any
   unmocked call that reaches a transport command -- in a `-Parallel` runspace too, through its
   stand-in -- and fails the file. It closed the one known exception: `Wait-OPIMDirectoryRole`'s
   tests used to run a real `Invoke-MgGraphRequest` in a thread job; the command now polls through
   `Invoke-OPIMGraphRequest`, which its tests mock.
3. **Every state change supports `-WhatIf` and `-Confirm`** via
   `[CmdletBinding(SupportsShouldProcess)]` -- every Enable- and Disable- cmdlet, and
   `Install`/`Set`/`Remove-OPIMConfiguration` (`ConfirmImpact = 'High'`).
4. **The module never activates more than the user asked for.** An activation request names one
   eligibility -- one role definition at one scope for one principal, or one group and access type
   -- for the requested duration. A broader activation (another role, a wider scope, another group
   or access type, a longer duration, another tenant) is always a defect, never a feature; so is a
   deactivation the user did not ask for.
5. **Never log or write tokens.** `$script:_OPIMAuthState` holds no Graph token, and the Azure
   Resource Manager token only as a SecureString, `ArmToken` (A6), in memory and never on disk.
   The transport hands that SecureString to `Invoke-WebRequest -Token` without making it
   plaintext, while `Get-OPIMTokenTenantId` and `Get-OPIMTokenObjectId` decode its payload claims
   through .NET calls only, never bound to a command. The plaintext of each token AzAuth returns
   (`.Token`) reaches .NET only, through the `NetworkCredential` constructor that makes the
   SecureString. Tokens also live in the process: in the Graph SDK's context, which
   `Connect-MgGraph -AccessToken` receives as a SecureString, and in AzAuth's own process-wide
   credential, which signs in to Microsoft Graph and to Azure alike; the module builds no MSAL
   client and keeps no token cache of its own, and it never asks AzAuth for a persistent cache,
   which would put tokens on disk. Never write the auth state or any of these objects out, log it
   or put it in an error record. Never write an access token, a refresh token or an
   `Authorization` header to output, to a verbose or debug stream, to a file or to a test fixture,
   and never print or persist an error record from a failed request (see **Error Handling**).

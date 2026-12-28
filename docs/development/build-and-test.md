# Build, test and dependencies

Moved verbatim out of `CLAUDE.md`, which keeps the hard rules and a table of these files.
A section named in bold, such as **Error Handling**, is a `##` section of `CLAUDE.md` or of a
file in `docs/development/`; the table in `CLAUDE.md` says which file holds it. A file:line
reference was measured when the text was written and can drift; re-measure before relying on it.

## Build and Test Commands

```powershell
# Bootstrap build dependencies (first time or after a clean clone)
./build.ps1 -ResolveDependency -Tasks noop

# If the PSResourceGet bootstrap fails (for example with "Requested value 'V2' was not found"),
# use the ModuleFast resolver instead:
./build.ps1 -ResolveDependency -Tasks noop -UseModuleFast

# Build the module (output lands in output/module/Omnicit.PIM/<ver>/)
./build.ps1 -Tasks build

# Full test suite -- the authoritative gate, and the command every CI leg runs.
# QA tests + unit tests + per-function PSScriptAnalyzer + 80% code coverage enforcement
# (measured 2026-10-11 on 0.7.1: 3,679 passed, 0 failed, 0 skipped; coverage 98.69% over 3,803
#  analysed commands; Pester 6.2.0)
./build.ps1 -Tasks test

# Import from source for quick local development
# (needs Microsoft.Graph.Authentication and AzAuth, the manifest's RequiredModules, on
#  PSModulePath; prepend output/RequiredModules if needed)
Import-Module ./source/Omnicit.PIM.psd1 -Force

# Import the built module
Import-Module ./output/module/Omnicit.PIM/<ver>/Omnicit.PIM.psd1 -Force
```

The Sampler test task measures coverage against the **built** module output, not `source/`, and
`build.yaml`'s `test` workflow does not include `build` (`build.yaml:63-70`; only the default
workflow, `./build.ps1` with no `-Tasks`, runs both). Always run `-Tasks build` before `-Tasks test`
after changing source files -- and never build while the tests are running. The coverage threshold
is 80 % (`build.yaml:152`): measured on 2026-10-11, 3,753 of 3,803 commands are covered, 710 more
than the 3,043 that 80 % requires. The margin was once only four commands: the MSAL reflection
lines of 0.7.0's own sign-in client (`Get-OPIMMsalApplication`) could not be run by a unit test,
since reaching them built a real MSAL client, and that took coverage from 83.7 % to 80.28 % and
the threshold from 85 to 80. That code is gone since 0.7.1 (decision A16), though the comment
above the threshold (`build.yaml:149-151`) still gives it as the reason. It is 710 today, but a
change that adds untested commands can still bring it close.

**The build stamps the version GitVersion computes, and a local build needs GitVersion to do it.**
Sampler (`Get-SamplerBuildVersion`, Sampler 0.120.1) takes `$env:ModuleVersion` when it is set,
else runs `gitversion` or `dotnet-gitversion` from `PATH`, and else falls back to the source
manifest's placeholder `ModuleVersion = '1.0.0'` -- which the release version cap refuses, so the
QA gate goes red. CI installs `GitVersion.Tool` 5.12.0 and exports `ModuleVersion` before it
builds; locally, put GitVersion 5 on `PATH` and do not set `$env:ModuleVersion` by hand.

**Build tooling resolves `latest`, so a local `output/RequiredModules` goes stale and LOCAL GREEN IS
NOT CI GREEN.** `RequiredModules.psd1` asks for the newest release of every build tool
(InvokeBuild, PSScriptAnalyzer, Pester, ModuleBuilder, Configuration, Metadata,
ChangelogManagement, Sampler, Sampler.GitHubTasks), but a local tree is resolved once and then left
alone, while every CI run resolves afresh on a clean runner. The RUNTIME modules are the
exception: `Microsoft.Graph.Authentication` 2.36.0 and `AzAuth` 2.11.0 are pinned there, equal to
the manifest's floors, and the package and publish jobs install exactly those versions, read from
that file (see **Dependencies**). So a full local pass proves the suite against whatever
build tooling happens to be on disk, not against what the merge gate will run. Refresh before
trusting a local run, especially before opening or updating a PR:

```powershell
./build.ps1 -ResolveDependency -Tasks noop -UseModuleFast
```

`-UseModuleFast` is a DIFFERENT resolver from CI's (PSResourceGet, per `Resolve-Dependency.psd1`),
so the two trees can still differ in shape. The workflow's "Report resolved dependency versions"
step prints the versions each CI run actually resolved, and is the authority on what the gate
tested.

**A refresh ADDS versions and removes nothing.** PowerShell loads the HIGHEST version available when
importing by name, so a refreshed tree does test the new one -- but the directory is a growing
record of every version ever resolved, not a picture of what is currently requested. Confirm the
version under test with `Get-Module <name> -ListAvailable` rather than by reading the folder
listing, and delete the directory outright if a genuinely clean resolve is needed.

## Dependencies

| Module | Version | Used for |
|---|---|---|
| `Microsoft.Graph.Authentication` | 2.36.0 | `Connect-MgGraph -AccessToken`, `Invoke-MgGraphRequest` (inside the wrapper), `Get-MgContext` (the session fingerprint) and `Disconnect-MgGraph`; the module reaches into none of its assemblies |
| `AzAuth` | 2.11.0 | `Get-AzToken`, BOTH sign-ins in `Initialize-OPIMAuth` -- Microsoft Graph (with the Microsoft Graph Command Line Tools client id or an own client id, and the scope list of `Get-OPIMGraphScopeSet`) and Azure Resource Manager -- with `-Interactive`, or `-DeviceCode` in device code mode (see **Authentication Architecture**) |

The manifest declares both as `RequiredModules` (`source/Omnicit.PIM.psd1:54-57`), where a
`ModuleVersion` is a FLOOR, never an exact pin. `RequiredModules.psd1` (`:38-39`) pins the same two
versions EXACTLY for the build, the tests and the workflow's package and publish installs, which
read them from that file and refuse a missing or `latest` value. Keep the two files equal --
`tests/QA/module.tests.ps1` holds each floor equal to its pin and both install loops equal to the
declared set; every other entry in `RequiredModules.psd1` is build tooling and stays `latest`.

The Graph SDK's floor is a floor in practice too: since 0.7.1 the module signs in through AzAuth
and builds no MSAL client of its own, so any Microsoft.Graph.Authentication from 2.36.0 on works
beside AzAuth, imported before or after it. 0.7.0 did not: its own MSAL client, built by
reflection into whichever `Microsoft.Identity.Client` a load context held, failed beside a newer
Graph SDK. The clean-process sign-in test of `tests/QA/module.tests.ps1` holds the floor and the
newest Gallery release of Microsoft.Graph.Authentication, in both import orders, at every run;
AzAuth is tested at its pin only.

AzAuth 2.11.0 requires PowerShell 7.4 (its own manifest's `PowerShellVersion`), and so does this
module (`PowerShellVersion = '7.4'`, `source/Omnicit.PIM.psd1:36`), so that on PowerShell 7.2 or
7.3 the import is refused with Omnicit.PIM's own requirement named. AzAuth's floor alone would also
stop the import there, through `RequiredModules`. `tests/QA/module.tests.ps1` holds the built
manifest's `PowerShellVersion` at 7.4 or more and at least at every declared dependency's own.

No Az module is declared, resolved or installed: not in the manifest, not in `RequiredModules.psd1`
and not in the workflow's install loops. None is needed for a test either. The module calls,
declares and loads no Az module (A7), and two tests hold that: the Az boundary in
`tests/QA/sourcehygiene.tests.ps1` refuses every Az call, Az module name and `#requires` of one it
can see in the source text (see its known limits under **Module Layout**), and the clean-process
import in `tests/QA/module.tests.ps1` proves that importing the built module loads none. So no
test mocks an Az command with `-Times 0`, which would need the Az modules installed for Pester to
resolve it.

Do not add other `Microsoft.Graph.*` SDK modules. The module intentionally uses raw
`Invoke-MgGraphRequest` (through `Invoke-OPIMGraphRequest`) to avoid typed SDK coupling and SDK
version drift.

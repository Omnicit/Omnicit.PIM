# Repository, branches and module layout

Moved verbatim out of `CLAUDE.md`, which keeps the hard rules and a table of these files.
A section named in bold, such as **Error Handling**, is a `##` section of `CLAUDE.md` or of a
file in `docs/development/`; the table in `CLAUDE.md` says which file holds it. A file:line
reference was measured when the text was written and can drift; re-measure before relying on it.

## Branch Policy -- ALWAYS CHECK FIRST

**`main` is protected on GitHub and a direct push to it is REJECTED BY THE SERVER.** That is
deliberate. It is not a lock to be worked around, and "continue on the current branch" is not an
option a user can consent to on `main` -- consent does not move a server-side rule. Every change
reaches `main` through a pull request.

**Before making any code change, Claude must:**

1. Determine the current branch (`git branch --show-current`).
2. If the current branch is `main`, create a feature branch before touching any files:
   `git checkout -b <branch-name>`, named from the table below. Propose the name and say what it is
   for; do not stop and wait for permission to leave `main`, since staying there cannot produce a
   push.
3. If the current branch is some OTHER shared branch, stop and ask the user which branch to use --
   there the old rule still holds, because the push would succeed.
4. Open a pull request against `main` when the work is ready. Never merge it without being asked to.

**Merge requirements, enforced by GitHub on `main`:**

- **Four status checks are required: `ubuntu-latest`, `windows-latest`, `macos-latest` and
  `package`.** The first three names come from the build-and-test matrix's
  `name: ${{ matrix.os }}` and the fourth from the `package` job's `name: package`, so the job name
  IS the required check name -- renaming a job, or changing the matrix, orphans the protection rule
  and blocks every open PR until the rule is renamed to match. Change both together.
- **The branch must be up to date with `main` before it can merge.** A branch that has fallen
  behind is rebased onto `main` and force-pushed; the checks then re-run against the rebased tip.
- **Linear history is required**, so a merge commit is refused. Squash merge is the convention here.
- **Every conversation on the PR must be resolved** before merge.

**Branch naming convention:**

| Change type | Prefix | Example |
|---|---|---|
| Bug fix | `fix/` | `fix/acrs-bearer-token-leak` |
| New feature | `feat/` | `feat/enable-myrole-parallel` |
| Tests / QA | `test/` | `test/fix-completer-mocks` |
| Documentation | `docs/` | `docs/claude-md-rules` |
| Chore | `chore/` | `chore/update-readme` |
| Refactor | `refactor/` | `refactor/simplify-error-handling` |
| Build / CI pipeline | `ci/` | `ci/publish-on-merge` |

The prefix is not cosmetic: `GitVersion.yml` reads it. A `feat/` (or `feature/`) branch builds a
Minor increment and a `fix/` (or `hotfix/`) branch a Patch increment on the branch itself (from a
stable base; see **How the version is computed**); every other prefix in the table matches no
branch configuration and falls back to the defaults. No branch publishes anything -- only `main`
and a version tag do. See **CHANGELOG and Version**.

---

## Project Overview

`Omnicit.PIM` is a PowerShell 7.4+ module, Core-only (`CompatiblePSEditions = @('Core')`), for
Privileged Identity Management SELF-activation: the signed-in user lists, activates and deactivates
their own eligible assignments in three pillars:

- **Directory roles** -- Microsoft Entra ID roles, through Microsoft Graph.
- **Azure resource roles** -- Azure RBAC roles, through Azure Resource Manager, which the module
  calls with its own transport after an AzAuth sign-in (AzAuth 2.11.0 needs PowerShell 7.4, which is
  why the module does; see **Dependencies**).
- **PIM for Groups** -- Entra ID group membership and ownership, through Microsoft Graph.

The command prefix is `OPIM` (`Get-OPIMDirectoryRole`, `Enable-OPIMAzureRole`, ...). Short aliases
are declared on the functions themselves: `pim` and `unpim` for `Enable-OPIMMyRole` and
`Disable-OPIMMyRole`, and the `*-PIM*` family (`Get-PIMRole`, `Enable-PIMADRole`, `Connect-PIM`,
...).

The module began as JAz.PIM by Justin Grote (@justinwgrote) and is overhauled and maintained by
Omnicit. It is MIT licensed and **published on the public PowerShell Gallery**: stable releases are
cut by tag, `CHANGELOG.md` holds which ones exist, and every merge to `main` publishes a preview --
see **Publishing**.

**The canonical working tree is the clone whose `origin` is `github.com/Omnicit/Omnicit.PIM`**,
wherever it sits on disk. The local path differs from machine to machine, so identify it with
`git remote get-url origin`, never by its directory, and do not treat a change made in any other
copy as made.

---

## Module Layout

```
source/
  Omnicit.PIM.psd1            # Manifest -- source of truth for exports, aliases, RequiredModules
  Omnicit.PIM.psm1            # Dev-mode loader ONLY (Classes -> Private -> Public). ModuleBuilder
                              #   replaces it at build time; see Common Pitfalls.
  suffix.ps1                  # Appended to the built psm1: the Update-TypeData -AppendPath call
                              #   for the Types.ps1xml file, mirrored in the dev-mode psm1
  Classes/                    # Six IArgumentCompleter classes (tab completion), loaded FIRST
  Private/                    # Internal helpers, one function per file
  Public/                     # Exported cmdlets, one per file, filename == function name
  Formats/                    # Omnicit.PIM.Format.ps1xml (FormatsToProcess) and
                              #   Omnicit.PIM.Types.ps1xml (loaded by suffix.ps1), plus a README.md
  en-US/                      # about_Omnicit.PIM.help.txt
tests/
  QA/                         # The QA gate, six files (below), run by ./build.ps1 -Tasks test
  Unit/Classes/               # ArgumentCompleters.Tests.ps1 -- all six completer classes
  Unit/Formats/               # Omnicit.PIM.Types.Tests.ps1 -- the type data's ScriptProperties
  Unit/Private/, Unit/Public/ # One *.Tests.ps1 per source file
  Unit/TestHelpers/           # OPIMTransportTripwire.ps1 (the transport tripwire every unit
                              #   test file installs) and its known-answer suite -- see
                              #   Testing Conventions -- OPIMTestToken.ps1
                              #   (New-OPIMTestAccessToken: token-shaped fixtures built at
                              #   runtime, NOT-A-REAL-TOKEN) and its suite,
                              #   OPIMTestToken.Tests.ps1, OPIMScrubFixture.ps1
                              #   (New-ScrubFixture: the failed-request fixture, a request
                              #   with an Authorization header, NOT-A-REAL-TOKEN) and its
                              #   suite, OPIMScrubFixture.Tests.ps1, and ArmResponse/ (ARM
                              #   api-version 2020-10-01 answers and error bodies, redacted)
  Workflow/                   # ReleaseTag.Tests.ps1 -- the tag decision and its YAML wiring
docs/live-verification/       # README.md: the redaction and credential rules, the placeholder
                              #   register dochygiene reads, and the checklist template
build.yaml, build.ps1         # Sampler/ModuleBuilder config and bootstrap entry point
RequiredModules.psd1          # Build-time dependency resolver -- see Dependencies
GitVersion.yml                # Version computation -- see CHANGELOG and Version
.github/workflows/build-and-test.yml  # Build + Test on Linux, Windows, macOS, then package and
                              #   publish. The ONLY path that publishes -- see Publishing.
.github/scripts/PublishArtefact.ps1   # -Record / -Verify: proves the published bytes are the
                              #   tested bytes. Single owner of both halves; do not split it.
.github/scripts/ReleaseTag.ps1        # The tag step's decision: a tag or release only on the
                              #   commit whose build THIS job published. Tested, with the
                              #   workflow wiring, by tests/Workflow/ReleaseTag.Tests.ps1.
```

**The load order is Classes -> Private -> Public, and it is intentional.** The dev-mode psm1
dot-sources the three folders in that order (`source/Omnicit.PIM.psm1:19-32`), and ModuleBuilder
merges them into the built psm1 in the same order and then appends `suffix.ps1`. The completer
classes come first; the public cmdlets name them in their `[ArgumentCompleter()]` attributes.

**The build-and-test job's `if:` condition is wired to the merge gate -- do not read it as a
billing guard alone, and do not reason about it from GitHub's general rule for skipped jobs.** The
job is declared
`if: ${{ !github.event.repository.private || github.event_name == 'workflow_dispatch' }}`, because
standard runners are free and unmetered only on a PUBLIC repository. `ubuntu-latest`,
`windows-latest` and `macos-latest` are three of the four REQUIRED checks on `main`, and that
condition decides whether those three checks ever come into existence. The fourth, `package`, needs
`build-and-test`, so it does not run without them either.

**The mechanism is the MATRIX, not the skip.** GitHub documents the opposite of what happens here:
a job skipped by a condition reports Success and does NOT block a pull request ("Troubleshooting
required status checks"). That rule does not rescue this workflow, because `build-and-test` is a
matrix job and a job-level `if:` is evaluated BEFORE the matrix expands. The three legs are
therefore never created, so nothing ever reports the three check names -- and a required check that
never reports stays pending forever instead of passing (GitHub community discussion #9141). Make
this repository private and every pull request blocks permanently, including the pull request that
would fix it. Turning the repository private is therefore a change to this condition, or to the
protection rule, made in the SAME change and never afterwards.

**Rewriting this workflow as three separate jobs without a matrix INVERTS the failure, into the
worse one.** Without a matrix there is nothing to expand: the job-level `if:` would then skip three
jobs that do exist, each would report Success under the documented rule, and three of the four
required checks would go GREEN having run not one test. The matrix is what makes a skip fail loudly
here, so keep it -- or, if the jobs are ever split, make the required checks something a skipped
job cannot satisfy.

**Do not maintain a function roster in this file.** Read it from the tree instead:

```powershell
Get-ChildItem source/Public  -Filter '*.ps1' | Select-Object -ExpandProperty BaseName | Sort-Object
Get-ChildItem source/Private -Filter '*.ps1' | Select-Object -ExpandProperty BaseName | Sort-Object
Get-ChildItem source/Classes -Filter '*.ps1' | Select-Object -ExpandProperty BaseName | Sort-Object
```

`README.md` documents the cmdlets for their users. The authoritative export lists are
`FunctionsToExport` and `AliasesToExport` in `source/Omnicit.PIM.psd1`.

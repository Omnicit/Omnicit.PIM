# Publishing, CHANGELOG and version

Moved verbatim out of `CLAUDE.md`, which keeps the hard rules and a table of these files.
A section named in bold, such as **Error Handling**, is a `##` section of `CLAUDE.md` or of a
file in `docs/development/`; the table in `CLAUDE.md` says which file holds it. A file:line
reference was measured when the text was written and can drift; re-measure before relying on it.

## Publishing

**Every merge to `main` publishes a new preview to the public PowerShell Gallery, and that is
PERMANENT.** The Gallery can unlist a version but cannot delete one. There is no staging step and
no deployment approval between merge and publish: merging the pull request is the decision to
publish it.

- **Publishing lives in `.github/workflows/build-and-test.yml`, in its `publish` job.** That job
  is the only thing in this repository that can publish. It runs only for a push to `main` or to
  a `v` tag in `Omnicit/Omnicit.PIM`, after `package`; a pull request or a fork cannot reach it.
  `./build.ps1 -Tasks publish` is deliberately undefined (it fails with "Missing task 'publish'")
  and must stay that way, so there is no local publishing path at all. Do NOT restore Sampler's
  `Publish_Release_To_GitHub` / `publish_module_to_gallery` tasks in `build.yaml`; the measured
  reasons are in that file's comment.
- **What is published is what was tested.** The `ubuntu-latest` leg records the commit, the
  computed and the manifest version, and a SHA-256 per file of the built module
  (`PublishArtefact.ps1 -Record`). `package` and `publish` each download that artefact and verify
  all of it from scratch (`-Verify`) before using it. `package` then rehearses the publish into a
  temporary local repository and installs and imports the result in a clean process; it never
  publishes.
- **A merge that changes only documentation publishes a new preview too.** The workflow has no
  path filter and must not be given one -- a preview per merge is the price of the merge-to-main
  trigger, not a defect to be filtered away.
- **`paths-ignore` must never be added to the `pull_request` trigger**, for the reason the matrix
  exists: a run that never happens never reports the four required checks, and a required check
  that never reports stays Pending forever.
- **The publish job tags every publish, and the tag is load-bearing.** Its last step creates the
  `v<version>` tag and a GitHub release whose notes are the built manifest's `ReleaseNotes` (marked
  as a prerelease for a preview). `GitVersion.yml` runs `mode: ContinuousDelivery`, where the
  preview counter advances on a TAG and not per commit: measured in Omnicit.EntraRBAC with
  GitVersion 5.12.0, two merges with no tag between them compute the SAME version. If a publish
  succeeds but the tag step fails, the next merge computes the same version and the publish step
  skips it, as it is on the Gallery. The tag step then tags nothing: it creates a tag or a release
  only on a commit whose build THIS job published (`.github/scripts/ReleaseTag.ps1`), so with the
  release missing it goes RED, naming the version and the hand repair, and until the tag exists
  every merge to `main` publishes nothing. A re-run of the failed job goes red the same way, since
  it too finds the version on the Gallery. The repair is by hand: tag the commit of the run whose
  publish job logged `Publishing Omnicit.PIM <version>` and, after the upload,
  `Publish-PSResource returned without error` (the first line is written BEFORE the upload, so a
  run whose upload failed logs it too), and create its release --
  `git tag v<version> <commit>`, `git push origin v<version>`, then
  `gh release create v<version> --verify-tag --title v<version> --notes-file <notes>` -- add
  `--prerelease` for a preview only, never for a stable `v<X.Y.Z>`, as `ReleaseTag.ps1` builds the
  flag -- with that commit's `[Unreleased]` section as the notes (a preview tag is outside the
  `Stable Version` ruleset; a stable tag can be created or moved only by that ruleset's bypass
  list).
- **Never create a version tag by hand outside that repair or a deliberate release.** The rule
  under **CHANGELOG and Version** has teeth here: a stray tag changes what gets PUBLISHED.
- **No approval stands between a merge or a `v` tag and the Gallery**, by decision, as in
  Omnicit.EntraRBAC. The `PIM` environment has no required reviewers: it scopes the
  `GALLERYAPITOKEN` secret to the `publish` job and admits only branch `main` and the stable
  `v<X.Y.Z>` tag patterns, none of which admits a hyphen. The gate for a preview is the pull request
  and its four required checks; the gate for a full release is the tag, which only the
  `Stable Version` tag ruleset's bypass list -- the repository admin role -- can create, move or
  delete. Both closures are repository SETTINGS on purpose: a tag push runs the workflow file at
  the tagged commit, so a check in the workflow is removed by the same commit that abuses it. Never
  widen an environment tag pattern past what the ruleset covers, and never to `v*`. The accepted
  residual: whoever can merge a pull request can publish a preview.
- **The workflow must never create, move or delete a stable tag.** The ruleset refuses
  `GITHUB_TOKEN` all three, so a stable run that tried would fail in its last step, AFTER the
  publish. On a `v` tag run the release step attaches the release to the tag already there; the
  only tag the workflow ever writes is a hyphenated preview tag, which the ruleset does not cover.
- **The publish job refuses a version its ref does not call for**, in the step "Refuse a version
  the triggering ref does not call for", straight after the artefact is verified and before
  anything is published or the secret is handed out: on a `v` tag the built version must equal the
  tag exactly and the tagged commit must be on `main`; on `main` the build must carry a prerelease
  label; any other ref is refused. It guards against MISTAKES, not an adversary -- the gate stays in
  the settings, since a changed workflow writes the step away. **A refused or misplaced stable tag
  stays where it is**, and nothing removes it for you: someone on the bypass list deletes it with
  `git push origin :refs/tags/v<X.Y.Z>` and, for a misplaced one, pushes it again on the `main`
  commit it was meant for.
- **A failed Gallery confirmation is not proof of a failed publish.** The job asks the Gallery for
  the exact version for up to 10 minutes and goes red if it cannot see it; check the Gallery before
  re-running, and never assume the version is free. A re-run is safe -- it publishes nothing twice:
  the publish step skips a version that is already on the Gallery, and the tag step skips a release
  that already exists and refuses, red, to tag anything when the release is missing, since that job
  did not publish. So a re-run cannot finish the tagging of a version this job published: repair it
  by hand, as the tag bullet above describes.

**To cut a full release:**

1. Push `v<X.Y.Z>` on the `main` tip, once that commit's four checks are green. Only the
   `Stable Version` ruleset's bypass list -- the repository admin role -- can create that tag, and
   the push IS the release decision: nothing asks for an approval after it. The tag run builds,
   tests and packages again, and the refusal step then requires the built version to equal the tag
   and the commit to be on `main`. A tag outside the `PIM` environment's patterns is refused
   by the environment, visibly, and publishes nothing; the repair is a new pattern the ruleset also
   covers, never `v*`. A `v1.0.0` or higher tag also fails the release version cap until that cap
   is raised -- see **CHANGELOG and Version**.
2. Make the close-out the FIRST merge after the tag, exactly as the **close-out after a stable
   release** rule under **CHANGELOG and Version** describes. The invariant to check it against is
   `git show v<X.Y.Z>:CHANGELOG.md` -- the dated section must say what that tag actually shipped.

---

## CHANGELOG and Version

`CHANGELOG.md`'s `[Unreleased]` section **is** the next release's published `ReleaseNotes`, not a
per-PR log. The build (Sampler's `Create_changelog_release_output` task) rewrites its heading to
`## [<version>] - <date>` in `output/CHANGELOG.md` and copies the section verbatim into the built
manifest's `PrivateData.PSData.ReleaseNotes`, which the publish job also uses as the GitHub release
body.

- **Write `[Unreleased]` in release-note voice** -- product-level and user-visible: what this
  version is, and what changed for someone consuming the module. Budget **4,000 characters**,
  gated in `tests/QA/module.tests.ps1` (`:157-217`) on the section's `RawData`, which includes the
  `## [Unreleased]` heading and therefore reads slightly SHORT of what is actually published -- do
  not spend the difference. Sampler cuts the note at 10,000 characters; that is a backstop, not
  headroom.
- **The floor is on the BODY and is 50 characters -- about one sentence** (`:89`). The section
  after its heading line, trimmed, must reach it, in the source and in the built manifest alike. It
  is there to catch a MECHANICAL failure, an emptied or hand-converted section that publishes
  `ReleaseNotes` of length 0 while the build reports success, and it does not judge the text:
  whether a note says enough is decided in review. Never pad the section to get past it -- every
  merge publishes the padding to the Gallery for good.
- **Close-out after a stable release.** The close-out is the FIRST merge after a `v<X.Y.Z>` tag. It
  adds `## [X.Y.Z] - <date>` directly above the previous dated heading, moves the released notes
  under it, and leaves `[Unreleased]` holding exactly this sentence and nothing else, with `X.Y.Z`
  the version just released (template at `:97`):

  ```text
  No changes to the module since X.Y.Z. A preview published from this point differs from X.Y.Z only in documentation, tests or the build.
  ```

  It has to come first because every merge publishes `[Unreleased]` as a preview's `ReleaseNotes`:
  a merge landing between the tag and the close-out publishes a preview whose notes describe the
  previous release's changes as new. **The first change under `source/` after a close-out REPLACES
  the sentence** with a note of its own; it never adds the note after it.
  Wrapping the sentence across lines is fine. `tests/QA/module.tests.ps1` holds both halves: while
  the sentence stands it must be exactly that sentence for the latest dated section in
  `CHANGELOG.md` (`:339-371`), and it must not survive a diff that touches `source/`
  (`:373-395`).
- **Per-PR engineering detail belongs in the PR body and the commit message**, not in
  `CHANGELOG.md`. The published note is read by module consumers, not by reviewers.
- **When `[Unreleased]` approaches the budget, close the detail out.** Add a NEW dated
  `## [<version>] - <date>` heading directly above the previous dated one, move the accumulated
  detail under it, and rewrite `[Unreleased]` as a summary of the release as a whole.
- **Never convert, rename or delete the `## [Unreleased]` heading itself.** The build does that at
  release time against its own OUTPUT copy; the source file is never modified by a build. A
  hand-converted section leaves the source `[Unreleased]` empty, and the next build then publishes
  `ReleaseNotes` of length 0 while reporting success.
- **A PR that changes nothing under `source/` is not required to touch `CHANGELOG.md`.** The
  changed-file gate (`:126-147`) fires only on a path matching `^source/`, in the diff against
  `origin/main` plus anything staged or unstaged.
- **The two gates that read the BUILT artefact need a build.** They are "Built manifest
  ReleaseNotes is populated and not truncated" (`:219-337`) and the "Release version cap"
  (`:404-443`). `build.yaml`'s `test` workflow does not include `build`, so both measure whatever
  is already in `output/module/`. The published-notes gate also compares that artefact against the
  CURRENT `CHANGELOG.md` -- heading naming the built version, body byte-identical to the source
  section -- so a build older than your changelog edit turns it red. That is the right direction
  of failure, not a bug: it is exactly the state in which the source-side gates are green and the
  published note is wrong. The version cap reads only the artefact's own version. Either way: build
  before test, exactly as **Build and Test Commands** already requires. Both gates resolve the
  module under test with `Get-Module -ListAvailable | Select-Object -First 1` (`:70-71`), so they
  measure whichever copy ranks first on `PSModulePath` -- under `./build.ps1 -Tasks test` that is
  the built module, but a globally installed copy would be measured instead.

**The computed module version is held in the `0.x` line, at or above `0.5.1`.** The "Release
version cap" in `tests/QA/module.tests.ps1` holds the built version at `>= 0.5.1` and `< 1.0.0`
(`:427`, `:434`), independently of `GitVersion.yml`. A move to `1.0.0` is a release decision, not
something a commit message may make: raise the bound in the same change that calls `1.0.0`, and
never raise it just to make a build pass. A build that falls back to the source manifest's
placeholder `1.0.0` (no GitVersion, see **Build and Test Commands**) fails the cap too, by design.

**How the version is computed.** `GitVersion.yml` uses the GitVersion 5 schema with
`mode: ContinuousDelivery`. The base is the newest reachable version tag. Every publish from `main`
tags its preview (see **Publishing**), so the base is normally the newest PREVIEW tag, not the
newest stable one: measured on 2026-10-08, `git describe --tags --abbrev=0 origin/main` gives
`v0.6.0-preview0004`, on `2c1e5ae`, while `v0.5.1`, on `5e06243`, is still the newest stable tag.
`next-version: 0.0.1` sits below every tag and never wins. A tag sitting on HEAD is returned
verbatim. From the base comes **at most ONE increment**, never one per commit: the branch's
default -- Patch on `main`, Minor on a branch matching `^feat(ure)?s?[\/-]`, Patch on one matching
`^(hot)?fix(es)?[\/-]`, and the fallback defaults on every other branch -- unless a bump message in
the commits since that tag names a higher level. `main` carries the `preview` label.

On a preview base the Patch default does not move the version numbers, only the preview number:
measured on 2026-10-08 with GitVersion 5.12.0, the `fix/` branch `fix/tenant-map-keys-and-paths`
on the base `v0.6.0-preview0004` computes `0.6.0-fix.1` (`NuGetVersionV2` `0.6.0-fix0001`, which
the build stamps as `ModuleVersion` `0.6.0` with `Prerelease` `fix0001`), not `0.6.1`, and on `main`
the three merges after `v0.6.0-preview0001` built `0.6.0-preview0002`, `0003` and `0004`, one
preview number each. A bump message does move it: the minor bump token in the body of `38cface`
took the base `v0.5.2-preview0002` to `0.6.0-preview0001`. From the stable base `v0.5.1`, measured
on 2026-10-05, `feat/x` built `0.6.0-x0001`, a `fix/` branch `0.5.2-fix...` and a `chore/` branch
`0.5.2-chore...`. GitVersion 5.12 also needs a resolvable `main` ref to compute anything on a
branch that matches no configuration, so a clone without one cannot build such a branch. Create the
local branch without checking it out, after a `git fetch origin` when `origin/main` is missing too:
`git branch --track main origin/main`.

**Do not create a version tag, or a `release/x.y.z` branch, outside a deliberate release.** Any
newer tag becomes the base, and one sitting on HEAD ships verbatim whatever its value. GitVersion's
default `release` branch configuration, which `GitVersion.yml` does not override, takes the version
from a `release/x.y.z` branch name. `release/` is not one of the prefixes in the branch-naming
table above.

**Two different shapes move the version from a message, and both must be kept out of commit
messages, PR titles and PR bodies.** `GitVersion.yml` (`:18-21`) recognises the semver bump token --
a plus sign, the word semver, a colon and a level (`+semver: major`, `+semver: minor`,
`+semver: patch` and their synonyms) -- and, for a major, a conventional-commit subject with an
exclamation mark before the colon (`fix!: ...`, `feat(x)!: ...`).

1. **Never quote a bump token** -- name it in words ("the semver major token"). A message that
   merely quotes the major token builds `1.0.0`, and one that quotes the minor token moves the
   version silently.
2. **Never write a conventional-commit breaking subject** -- a type, an optional scope, then an
   exclamation mark before the colon. Every such subject matches the second half of
   `major-version-bump-message` and builds `1.0.0`. That half is LIVE.

GitVersion reads every reachable commit message, and a squash merge copies the PR title and body
into `main`, so a squash title in the breaking form is enough on its own. File content is never
read and may quote either shape freely.

**Since every merge to `main` publishes, this is not a rule about a number in a build log.** What
one of those shapes does splits by level, and only one level is caught:

- **Major.** The version cap fails the build at `1.0.0`, so the merge turns `main` RED, `package`
  and `publish` never run, and nothing is published. The repair then happens on `main` under a
  broken required check instead of in an open PR, which is bad enough on its own.
- **Minor.** Nothing caps it. `main` carries `tag: preview`, so the merge publishes, for example,
  the next minor's preview in place of the next patch's -- a real version, on the public Gallery,
  that cannot be deleted, and a version line that was never chosen. There is no gate behind this
  one: the rule about what you type IS the control.

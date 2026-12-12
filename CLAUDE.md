# Working on this skill

This is the platform-neutral half of a pair. `android-app-development`
(<https://github.com/pdrakeweb/android-app-development-skill>) depends on it and points at its
references by name (`app-development:lifecycle.md`). **Renaming or renumbering a reference file or a
`## N` section breaks those pointers**, so it is a major release (Release levels, below): say so in the
release notes, and check the Android repo's validator afterwards (`tools/validate-repo.sh` there). Add a
section without renumbering by giving it a letter (`5c` after `5b`).

Keep this skill free of Android (or any one platform's) specifics. A lesson that came from an Android
project but is true generally belongs here, worded neutrally. A command, a tool name or a number that
only means something on one platform belongs in that platform's skill. `docs/SPLIT-PLAN.md` records
where the line was first drawn.

## Tag a new version for every merge

**Every time a PR or branch is merged into `main`, or the skill's abilities change significantly in any
other way, release a new version.** Do it in the same sitting: the merge isn't finished until its tag is
pushed. **Why:** people install tagged releases, so an untagged change never reaches them, and two
different copies can carry the same version number.

1. **Update `main`** and find the last version: `git fetch origin --tags`, then
   `git tag --list 'v*' --sort=-v:refname`.
2. **Pick the level, then the version** (Release levels, below). If `main` already declares a version
   higher than the last tag, use that.
3. **Set it in both places** if it isn't there yet: `version:` in
   `skills/app-development/SKILL.md` and `"version"` in `.claude-plugin/plugin.json` (and
   `metadata.version` in `.claude-plugin/marketplace.json` when the marketplace itself changes). Commit to
   `main` as `Release vX.Y.Z`. Leave the version alone in feature branches: two branches that both
   change it conflict.
4. **Validate:** `bash tools/validate-repo.sh`. Don't tag if it fails.
5. **Push `main`, then tag that commit with both tag names:** `git push origin main`, then
   `git tag vX.Y.Z` and `git tag app-development--vX.Y.Z`, then `git push origin vX.Y.Z
   app-development--vX.Y.Z`. The second form is what Claude Code's plugin-dependency resolution looks
   for, so `android-app-development` can say `"version": ">=0.1.0"` and have it checked.
6. **Check that it was published:** `gh run list --workflow release.yml --limit 1`, then
   `gh release view vX.Y.Z`. The workflow refuses a tag that disagrees with `SKILL.md`.
7. **Lead the release notes with the level and why:** `gh release edit vX.Y.Z --notes` with a first
   line like `Minor: new §5c in design-phase.md (pictures, flow openings, halos)`, then one bullet per
   change, then the install text the workflow wrote.

- **One version per merge.** When the owner asks for several PRs to be merged together, they share one
  version, tagged after the last.
- **Never move or reuse a pushed tag.** Fix the problem and release the next version.
- **When the owner asks for a merge, that includes its tag.** It doesn't include merging anything else.
- **A tag doesn't update the copy on claude.ai.** Tell the owner that the new zip, attached to the
  GitHub release, still has to be uploaded there (README, "Installing").

## Release levels

The level comes from everything merged since the last tag, judged as one change. The first row that
matches wins. **Why:** a version should say what changed for the person installing it. When every merge
was a minor, 0.x numbers only counted merges.

| Level | Version | When (any one is enough) |
|---|---|---|
| **Major** | `X.0.0` | Something that depends on the skill breaks or must change: a reference file, script or `## N` section renamed, renumbered or removed (the Android skill points at them by name); a script's parameters or output, or a file, ref or tag name that a project's tooling reads (`ready/*` refs, queue files, the board), changed incompatibly; the required phases or gates reordered or changed in meaning, so that a project partway through would now be wrong. Or the owner calls it. |
| **Minor** | `X.Y.0` | The skill does something new, or its advice changes what an agent does on a project: a new reference file, a new numbered or lettered section, a new script or function, a new or changed rule, gate or default. 300 or more changed lines under `skills/`. Ten point releases since the last minor. Or the owner calls it. |
| **Point** | `X.Y.Z` | Everything else: typos; wording, examples and evidence that don't change what an agent does; the README; the validator, build and CI. |

- **Several merges released together** share one version, at the highest level among them.
- **The patch number counts point releases** since the last minor, so a patch of 10 makes the next
  release a minor.
- **1.0.0:** the next major-level change releases as `1.0.0`, or sooner if the owner calls it. From
  there the levels apply as written.
- **Dependents:** after a major here, the Android skill raises its `app-development` floor in its own
  release, and checks every `app-development:` pointer.
- **The owner's word wins,** but a point never covers a major-level change: that would ship a break
  under a number that promises none.

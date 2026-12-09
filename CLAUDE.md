# Working on this skill

This is the platform-neutral half of a pair. `android-app-development`
(<https://github.com/pdrakeweb/android-app-development-skill>) depends on it and points at its
references by name (`app-development:lifecycle.md`). **Renaming or renumbering a reference file or a
`## N` section breaks those pointers**, so say so in the release notes and bump the minor version, and
check the Android repo's validator afterwards (`tools/validate-repo.sh` there).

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
2. **Pick the next version.** If `main` already declares one higher than the last tag, use that.
   Otherwise:
   - **minor** (0.1.0 to 0.2.0) when the skill can do something new, its advice changes, or a
     reference file or section is renamed or renumbered;
   - **patch** (0.1.0 to 0.1.1) for everything else: fixes, wording, repo tooling.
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

- **One version per merge.** When the owner asks for several PRs to be merged together, they share one
  version, tagged after the last.
- **Never move or reuse a pushed tag.** Fix the problem and release the next version.
- **When the owner asks for a merge, that includes its tag.** It doesn't include merging anything else.
- **A tag doesn't update the copy on claude.ai.** Tell the owner that the new zip, attached to the
  GitHub release, still has to be uploaded there (README, "Installing").

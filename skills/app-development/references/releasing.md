# Building and Publishing a Release

Phase 6 (`lifecycle.md`) decides *who gets the build* and proves the artifact is sound. This file is
how the artifact gets **built and published reproducibly** — the half that intake Q10's "a GitHub
releases beta" answer needs and that store-upload automation does not cover.

Read §1 at **scaffold time**, not at release time. A version scheme is cheap to set up in the first
commit and expensive to retrofit across every module once there are tags in the history. §4 is the
same: both traps are committed on day one and surface weeks later.

**Contents:** [1 · Version single-sourcing](#1--version-single-sourcing) ·
[2 · Tag-triggered release builds](#2--tag-triggered-release-builds) ·
[3 · Signing in CI](#3--signing-in-ci) ·
[4 · Repo hygiene that only breaks on CI](#4--repo-hygiene-that-only-breaks-on-ci)

Distribution identity — developer verification, limited distribution accounts, which channel Q10's
answer implies — is decided in `lifecycle.md` Phase 6 and detailed by the platform skill. It
is not repeated here. The platform skill's overlay of this file holds the build-system, packaging and
signing specifics.

---

## 1 · Version single-sourcing

**The failure this prevents.** `git tag v0.2.0` on a tree whose build files still say `0.1.0`
produces a GitHub Release labelled **v0.2.0** containing a build artifact that reports **0.1.0**.
Nothing errors. Nothing warns. It surfaces weeks later as a bug report nobody can reproduce, because
the reporter's "version" and the artifact's version are two different facts and neither party knows
it.

Two properties of most platforms make this worse than a cosmetic mismatch: an app carries both an
internal build number, which the system uses to decide whether an upgrade may install over what is
there (and to refuse a downgrade), and a display version, which is the only one people see. (The
platform skill's overlay quotes the platform's own wording.)

So the number that decides whether an upgrade installs is the one **nobody reads**, and the number
in every bug report is the one the system **ignores**. Any drift between them is invisible from both
sides.

### The rules

- **The app version is declared in exactly one place** — a single catalog or configuration entry. Not
  in each module's build file, not in a constant, not in a string resource.
- **The build number is derived from the display version, never typed by hand.** A hand-typed pair
  eventually disagrees, and per the above the disagreement is undetectable by inspection.
  Derive it (`major*10000 + minor*100 + patch` is the usual shape) so the two cannot separate.
- **The build number may never decrease, so neither may the semver.** A version rollback is not a
  rollback — it is an app that will not install over itself and gives no reason.
- **Every companion module reads the same value.** A phone app and its watch app ship as a matched
  pair; two versions in one release is undiagnosable, and it compounds the same-key rule in
  `lifecycle.md` Phase 6 — mismatched *and* differently signed fails twice with one symptom.
- **A release build whose git tag disagrees with the declared version fails.** Not warns. A warning
  in a CI log is a warning nobody reads; the whole point is that this class of error is silent.
- **With parallel sessions, one coordinator owns the version.** Workers never touch it; the
  coordinator bumps it by script, once per integrated batch that reaches the app, however many features
  are in it. Another script picks point, minor or major from the change. The bump stays local until the
  release build has passed its tests; then `main` and that one tag are pushed together
  (`parallel-development.md` §4).

### Two valid approaches — pick deliberately

| | Declared entry + tag check | Derived from `git describe` |
|---|---|---|
| Source of truth | The declared entry | The tag |
| Can drift? | Yes — the tag check is what catches it | No, structurally |
| Builds from a source tarball with no `.git`? | Yes | **No** — needs a fallback value |
| Bump is | An edit, reviewable in the diff | A tag, invisible in the diff |
| Fits | Anything distributed as source, or built where git may be absent | A repo where every build comes from a checkout |

Neither is the right answer everywhere. A declared entry keeps a tarball buildable and puts the
version bump in code review, at the cost of needing the tag check to stay honest. `git describe`
cannot drift by construction, but a build in a container that copied the tree without `.git`
silently produces `0.0.0-unknown` unless you wrote the fallback. **Whichever you choose, write down
which one it is** in `CLAUDE.md` — a later session that guesses wrong will add the mechanism you did
not pick, and then there are two.

---

## 2 · Tag-triggered release builds

The mechanism, and the traps. This is not a CI tutorial — GitHub's own docs are, and they are
current in a way this file will not stay.

**Trigger on a tag push, not on every push to main.** Every push to main is not a release, and a
workflow that builds one teaches everyone to ignore it:

```yaml
on:
  push:
    tags: ['v*']
```

(<https://raw.githubusercontent.com/github/docs/main/content/actions/reference/workflows-and-actions/events-that-trigger-workflows.md>:
*"You can use the `tags` or `tags-ignore` filter to configure your workflow to only run when
specific tags are pushed."*)

### The four traps, in the order people hit them

- **`git push` does not push tags.** This is the single most common "why didn't the release run".
  The tag exists locally, `git log` shows it, GitHub does not have it. `git push --follow-tags`, or
  `git push origin v0.2.0` explicitly.
- **More than three tags at once produces no events at all.** GitHub documents it plainly:
  *"Events will not be created for tags when more than three tags are pushed at once."* Pushing a
  backlog of tags after working offline runs nothing, and there is no error anywhere.
- **The workflow that runs is the one on the commit you tagged**, not the one on `main`. `GITHUB_SHA`
  is the tip commit pushed to the ref. So tagging an older commit runs *that commit's* workflow —
  and if you just added the workflow file and then tagged the release commit from before it, nothing
  runs. Add the workflow, commit it, *then* tag at or after that commit.
- **Build the release configuration.** A workflow that runs the debug build because that is what was
  in the scratch script produces an artifact that may not install on the target device and is
  debuggable in the field (`lifecycle.md` Phase 6).

**Gate the workflow on the platform skill's artifact check, and let it fail the build:** run it as
a workflow step on the release artifact, with the release flag.

It exits non-zero when the artifact is wrong: the wrong architectures, the wrong target API level, a
missing signature, or a still-debuggable build. **A verification step that warns and continues is
not a gate** — it publishes the bad artifact and writes a note about it, which is the silent-failure
pattern this skill exists to prevent. Do not wrap it in `|| true`.

---

## 3 · Signing in CI

**The signing file goes in as an encoded secret and is decoded at build time.** It is never
committed, never echoed, and never left in an uploaded artifact. Create one secret for the encoded
file and one each for its store password, key alias and key password.

The decode step writes the file outside the workspace, or into a path the upload step does not glob.

Three things worth stating because each has a quiet failure mode:

- **48 KB is the secret size limit.** One signing file is comfortably inside it; an encoded
  *bundle* of several may not be.
- **Log redaction covers workflow logs, not artifacts.** GitHub redacts recognized secrets from
  logs, and advises *"avoid using structured data as the values of secrets"* to keep that working —
  it says nothing about a signing file you accidentally copied into the build outputs and then
  uploaded. The decode path above is the fix, not the redaction.
- **Never put the credentials in the build file.** Read them from environment variables, so the same
  build file works locally and in CI with no branch.

**The same-key rule for companion modules is in `lifecycle.md` Phase 6** — both modules must use the
same key or they install fine, run fine, and cannot talk to each other. **In CI the failure mode is
worse:** locally there is one signing file and it is hard to get this wrong, but two workflows can
reference two different secret names and each will sign successfully, forever, without either
failing. If phone and watch are built by separate workflows, they read the *same* secrets — and the
certificate fingerprint that the platform skill's artifact check prints is how you confirm it rather
than assume it.

---

## 4 · Repo hygiene that only breaks on CI

Both of these are committed on the first day and are invisible until the build runs somewhere other
than the machine that wrote it — which, for most projects, is the moment this file gets used.

- **An ignore pattern like `*/build/` matches exactly one directory level.** In a multi-module
  project that leaves every nested module's output untracked-but-exposed, which makes `git status`
  useless and eventually commits build output. Use `**/build/`.
- **A script committed with CRLF line endings fails on Linux CI** with a bad-interpreter error that
  names the shell, not the line endings. A Windows checkout without `core.autocrlf` handling will do
  this to you. Pin it:

```gitattributes
* text=auto eol=lf
*.sh text eol=lf
*.bat text eol=crlf
```

  Add `.gitattributes` in the first commit. Adding it later does not fix already-committed files —
  they need `git add --renormalize .` after.
- **A script committed from Windows has no executable bit**, and Linux CI fails with
  *"Permission denied"*: `git update-index --chmod=+x <script>`.

This is the class of bug that makes a build "work on my machine" in the most literal sense: it works
everywhere the file was never re-checked-out, and fails the first time anything else touches it.

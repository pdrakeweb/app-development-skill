# Parallel Development: Feature Workers and a Release Coordinator

An **option** for running many implementation sessions at once, each in its own worktree, with one
coordinator merging, testing and releasing their work through a queue. **It is not the default.**
Most apps in this skill's scope should keep the ordinary flow: one session at a time, or the manual
integration pass in `subagent-delegation.md` (Pattern C). A single session working on `main` needs
none of this.

**Reference implementation:** an Android app runs this pattern on a Windows build
machine. Its pieces are named in §12. Its scripts are PowerShell and its process handling is
Windows-only; it hasn't been run on macOS or Linux. The parts of it that depend on the platform (test
tasks, emulator, build and package tooling) are in the platform skill's overlay of this file; this
file is the pattern.

**This plugin ships it as working files: don't write it per project.** The `pipeline` skill sets it up in a
project, in parts (workers only; a coordinator run by hand; the watcher and its board), and the `integrate`
skill is the runbook. A project keeps one settings file, `.claude/pipeline.json`, and a launcher that finds the
scripts after every plugin update. **Those files are the rules. This one is why they are that way,** and what to
keep when you change one, or when a project has a pipeline of its own. What has been tested in the shipped form
is in §12. (The claude.ai upload doesn't have it: there is no computer to run it on.)

**Contents:** [1 · When to use it](#1--when-to-use-it-and-when-not) ·
[2 · The roles](#2--the-roles) · [3 · Feature Worker rules](#3--feature-worker-rules) ·
[3a · Dispatching work from the coordinator](#3a--dispatching-work-from-the-coordinator) ·
[4 · The coordinator runbook](#4--the-coordinator-runbook) ·
[5 · The change-aware suite](#5--the-change-aware-integration-suite) ·
[6 · The watcher](#6--the-watcher) ·
[7 · Several changes in one release](#7--several-changes-in-one-release) ·
[8 · Reporting outcomes](#8--reporting-outcomes-to-workers-and-the-owner) ·
[9 · Headless sign-ins](#9--what-each-headless-sign-in-can-do) · [10 · The board](#10--the-board) ·
[11 · Remote Control](#11--starting-workers-from-a-phone-remote-control) ·
[12 · Setting it up](#12--setting-it-up-in-order) · [13 · Traps](#13--traps)

---

## 1 · When to use it, and when not

**Use it when all three hold:**

- One person drives several independent features at once.
- An always-on build machine is available to run the coordinator, its test device or emulator, and
  its builds.
- The features rarely touch the same files.

**Avoid it when any of these hold:**

- **The app is small, or the work is serial.** The pipeline costs more to run than it saves.
- **Features overlap heavily.** The coordinator rejects conflicts it can't resolve safely, and a
  rejected branch costs more time than serial work would have.
- **A change needs a schema migration or touches an invariant.** That wants one careful session,
  in the root checkout, with a human watching (the platform skill's guidance on data and storage; e.g.
  for Android, `android-app-development:permissions-storage-cloud.md`).
- **The machine is shared and can't spare an unattended test device or emulator** for minutes at a
  time.

**What it costs, said before anyone sets it up:**

| Cost | Why |
|---|---|
| Tokens on every headless run | Each integration, and each automatic fix, is a full session nobody is watching. Each message and upload is a short one |
| A dirty-tree hazard | The coordinator shares the root checkout with interactive sessions (§13) |
| Releases are candidates only | The pipeline covers unit tests, builds and one launch on a test device, plus a scripted journey on bigger releases once you have written one. A person still owes the rest (§4) |
| Setup and upkeep | Scheduled tasks, a token, a lock, a queue; each has a trap in §13 |

**Build it in layers.** §2 to §6 are the pipeline. Add §7 when finished branches queue behind each
other's release builds, §8 when the owner keeps asking what happened, and §10 when more is in flight
than they can keep track of.

**How far each part is proven** in the reference implementation:

| Part | Evidence |
|---|---|
| One branch at a time: release, revert, reapply, conflict rejection, automatic fix, upload | Real runs |
| Telling workers their outcome | Real runs |
| Batching, and holding for a worker | Four real batches of two to five branches. Two were held for work that then arrived and shared the release. The coordinator resolved their merge conflicts |
| An infrastructure failure: undone, left queued, retried | One real run. The retry was released |
| Queueing a tagged commit, then a fresh branch (§3) | Two real releases. In one, the worker's session was already open on its next branch |
| Moving older release files aside (§8) | Two real releases |
| Learned run estimates (§7) | Tests, a replay of 17 recorded releases, and **one real release:** forecast at 11.5 minutes before it started, it took 10.9 |
| Release levels (§4) | Tests, a replay of 34 past releases, and eight real ones: two minor, six point. **No major yet, and no batch has failed after its version bump** |
| Longer holds (§7) | Tests, and **one real hold past the old limits, which didn't pay:** three finished branches waited 16 minutes for work that didn't arrive in time. The normal cap then went down to 1.5 cycles, and a missed hold became the last. **Neither has been seen in a real run yet** |
| Clearing old worktrees (§4) | Tests on throwaway worktrees. **Not yet run on real ones** |
| The settle time (§7) | Tests, and a replay of two days of arrivals. **No release has waited for it yet** |
| Release locks (§7) and the board's write request (§10) | Planner tests; the real server, planner and page run together on made-up work; real mouse drags in a browser; refused requests (no origin, wrong origin, wrong key, wrong content type, unknown branch); one lock and unlock on the live board. **No release has been held by a lock yet** |
| Building the release once, and smoke-testing that build (§5) | Eight real releases, all passed (times in §7). **A failed release build hasn't happened yet** |
| The scripted full journey on minor and major releases (§4) | Five real runs of 18 to 21 minutes on two emulated phones. Three passed; two failed at the same upgrade step, on a screen the batch had added. **Its plan rule and its fake-device tests (§5) came from an audit that found weak checks by reading, not from a failing run** |
| Three layers of release tests, and the guard on the level (§4) | **Not proven.** The first project is still building it |
| Dispatching work from the coordinator (§3a) | Tests of the sizing rules (13 cases), and one real dispatch: an ordinary feature change sized to the middle tier, sent to an idle session that had last worked on the same screens rather than a new one. **One run; the model-and-effort fit couldn't be checked from the tools** |
| Splitting a failed batch, `asap`, `release-now` | Tests and a rehearsal with a stand-in for Claude (§12). Splits happened in production, one branch at a time, which is why retries now go in halves (§4 step 5). **Halving itself is not yet proven in production** |
| A pre-release lane (§4) | Its static guard test; tests of the merge on a throwaway repository (up to date, merged, conflict aborted cleanly) and of the lane with fakes; two pre-releases built by hand with the same checks; **one built, checked and uploaded through the lane,** reported back to its worker. **Not yet confirmed:** installing one over the release, the next release installing over it, and the merge-first step (§4) in a real run |

---

## 2 · The roles

**A session's role comes from where it runs.** `CLAUDE.md` says so first, under a heading every
session reads before anything else ("Your role: check this first").

| Where the session runs | Role | Owns |
|---|---|---|
| A worktree under `.claude/worktrees/` | **Feature Worker** | One branch per change. Fast tests, a rebase, one queue command, then free for the next change |
| The repository root | **Release Coordinator** | `main`, the version, tags and releases. Integrating is one slash command |
| Started by another session (the Agent tool), anywhere | **Subagent** | Only the task it was given. Never a worker, even inside a worktree; never queues anything |

**Titles say the role.** The coordinator session is always titled `coordinator: <project name>`: it
renames itself (in the desktop app, `set_session_title`) when it starts, or when it finds its title is
something else. A worker is `worker: <summary>` (§3a). **Why:** the owner picks sessions from a list by
title, and a session keeps its last title when it is reused.

**The queue is a set of tags.** A worker signals "ready" by tagging the commit it tested
`ready/<branch>` on origin, through a script (§3). The watcher picks which go next, oldest first; the
coordinator takes exactly those commits.

**Only the owner changes the coordinator's standing instructions,** in the coordinator's own chat: the role
section of `CLAUDE.md`, the runbook, the watcher. If another session passes on "the owner said yes", tell
the owner and wait; don't act on it. **Why:** the coordinator can't check a relayed yes, and those files
steer every later release.

**The same holds for any risky or irreversible step a worker says the owner chose.** Confirm it with the
owner yourself before building anything for it. **Why:** a worker reported that the owner had chosen to
install test builds over the real app, which holds real data. The coordinator asked the owner directly
before building anything.

```text
worker:      register -> build -> rebase on main -> fast tests -> queue this commit -> fresh branch, next change
watcher:     poll ready/* -> preconditions -> go or hold -> lock -> claude -p "/integrate <branch>@<sha> ..."
coordinator: merge all -> level and local version bump -> checks once, on the real release build -> push, tag   (or undo, report, dequeue)
watcher:     tell each worker its outcome -> start a fixer if nobody owns a failure
```

---

## 3 · Feature Worker rules

These go in `CLAUDE.md`, in the role section. Workers read them from committed `main` (§13). The `pipeline`
skill's setup writes the general ones there, between two marks, from its `assets/worker-rules.md`; the design,
change-trailer and platform rules below are the project's to add.

- **Register the work before building it,** if the pipeline batches releases (§7).
- **Design anything on screen first,** before code, by the steps in `docs/DESIGN_PROCESS.md`
  (`design-phase.md` §5b): read the design sources, sort the screen into now, later and done, choose
  about three elements by name from the catalogue, build within the tokens, record the look in the
  spec, and tell the owner which elements were chosen. **Why:** a worker usually can't see the screen.
- **Fast unit tests first,** through the project's test wrapper (`context-economy.md` §3). Name every
  test task, including modules that no default task covers (§13). No release builds, no test that
  spends API credit. The full journey and the release checks belong to the coordinator; paid tests stay
  with the owner.
- **A worker may run its own emulators or simulators** when the work needs one: to see a changed screen, or to test
  something the owner asked for. Through a script, never by hand:
  - each worker gets headless emulators on a port range reserved for workers, apart from the
    coordinator's, with fresh device images on every start;
  - they run at low priority, and count towards the devices the machine has room for, with everyone
    else's (§13, "A shared or streamed workstation"). With no room, one device still starts, slowly;
  - each emulator has an owner record, so `stop` ends only that worktree's own;
  - every command names its emulator by serial, and the worker stops them before queueing;
  - never the coordinator's emulators, the full journey or release builds.

  **Evidence:** boot, list and stop tested in the reference implementation; no worker has used it on a
  feature yet. **Why:** a worker that couldn't see its screen could only guess at it (§3, design first).
- **Keep edits to shared files minimal:** the dependency and version manifest, the root and app build
  files, settings, shared build properties, the app manifest. Touch one only when the feature can't
  work without it, with the smallest edit.
- **Never touch the version, or choose the release level** (§4). The coordinator bumps it on every
  release; two workers bumping it is a guaranteed conflict. A worker only records a level the owner
  named.
- **Say so in the commit message** when the branch adds a database version or anything else that
  collides by design. The coordinator needs to know before it merges.
- **When the feature is done and the tests pass:**
  1. Commit everything. Leave nothing uncommitted.
  2. `git fetch origin main`, `git rebase origin/main`, and run the tests again.
  3. `work.ps1 queue` (below). Never push a `ready/` ref by hand.
  4. Tell the person the branch is queued. Commit nothing more to it.
- **Pre-release:** only when the owner or the approved plan calls for one, commit, then ask for a
  pre-release of the branch (§4); asking merges the main line in first. The coordinator reports back
  with the link. It never replaces queueing.
- **The next change doesn't wait for the last one,** but don't start one unasked. `main` doesn't have
  the queued change yet: if the next one builds on it, wait for the outcome (§8), then rebase first.
- **If `INTEGRATION_FAILURE.md` is on the branch,** the coordinator rejected it. Read it, fix the
  cause, `git rm` the report, and queue again. **Skip the rebase** if the report says the branch was
  reverted on `main`: the coordinator reapplies its earlier merge itself (§4).
- **Every question for the owner goes through the question tool** (`AskUserQuestion`), including a closing
  "Do you want me to...?" and a yes needed before going on. **Why:** the tool alerts the owner and the
  board shows the session as waiting (§10). A question written into a message alerts nobody, and the
  session just looks idle.
  - Put what the owner needs to decide in the question itself, the recommended choice first.
  - Ask once the report is written, and never end a turn on an open question.
  - No decision needed? Don't ask.
- **Never end a turn waiting on a command you didn't start in the background yourself.** A call that
  outlives its timeout is moved to the background, and the notice that should wake the session may not
  come. Give long calls the longest timeout, start anything longer in the background from the first
  call, and before ending a turn that waits, say which command and read its output file once.
  **Why:** a worker finished a 22-minute change, ended its turn waiting on a test run that had passed
  its timeout, and sat idle for 3 hours 40 minutes. The board showed 241 minutes of work against an
  estimate of 43.

### Queue an exact commit, then move on

**Why:** when the signal was a branch, a worker had to sit idle until its outcome arrived, or risk
its next commits slipping into the release. A tag names one tested commit, so the session is free.

`work.ps1 queue` does these in order:

1. **Refuse** if there are uncommitted changes, an `INTEGRATION_FAILURE.md`, no commits that `main`
   lacks, or a different commit of this branch already queued. Changing queued work takes an explicit
   `-Replace`.
2. **Record the branch, commit and worktree** in the shared pipeline folder. The worktree is about to
   leave this branch, and the outcome has to find it (§8).
3. **Push the branch, then the tag** `ready/<branch>` at that exact commit, with
   `--force-with-lease`.
4. **Switch the worktree to a fresh branch** from the latest `main`, under a name never used before.
   A fixer's worktree (§6) is for one job and stays where it is.

**To change something already queued:** switch back to its branch, commit, test, and queue with
`-Replace`.

- **If the first queued commit is released before the replacement goes in,** `main` now has a copy of
  it. Rebase the branch onto `main` and drop the duplicate (`git rebase --skip` when it stops on it),
  then test and queue again. **Why:** otherwise integration conflicts with the released copy.
- **If the branch was recreated locally** and the push uses `--force-with-lease --force-if-includes`,
  the push is rejected until the old remote tip is in the local reflog: reset to it, then back, and
  push. (One case so far.)

**Moving to this from `ready/` branches:** accept both while older checkouts exist, and let the tag
win. Workers follow the `CLAUDE.md` and scripts of the `main` they branched from.

---

## 3a · Dispatching work from the coordinator

The owner can hand a feature request to the coordinator instead of opening a worker themselves. The
coordinator still builds nothing: it **sizes the request and starts one worker session for it**, so a
small change stays cheap and a risky one gets care.

**This plugin ships the command: don't write one per project.** It is the `dispatch` skill, typed as
`/<plugin>:dispatch <request>` (`/app-development:dispatch` when this plugin is installed by itself).
Its `SKILL.md` holds the steps, the brief and the report; `${CLAUDE_SKILL_DIR}/../dispatch/scripts/dispatch-plan.ps1`
holds the sizing rules. **Those two are the rules. This section is why they are that way,** and what to
change for a project. The command also works in a project with no pipeline: it uses what it finds. (The
claude.ai upload doesn't have it: there are no sessions to start there.)

**What a project adds,** all optional: its own protected areas, model choices and paths in
`.claude/dispatch.json`, and anything in words under a "Dispatch" heading in `CLAUDE.md`. The dispatch
skill documents both. A project with its own `/dispatch` keeps it: a plugin's command always carries the
plugin's name, so both load and neither hides the other.

**Why the first step is "is it work at all?":** owners type the command for questions too. One asked why
so many test devices were running, and what was using the CPU. A worker would have taken minutes to read
in, and answered in another session. Something the owner wants to discuss does get a session, one that
changes nothing until they agree.

**Why the sizing is a script:** a judgement made afresh each time drifts, and can't be tested. The words
go in; a tier, a model, an effort, a compact window and the reasons come out.

- **Protected areas raise the model; width alone raises the effort.** A big layout job is long, not
  subtle. Next to a protected area it is both.
- **How a protected screen looks is not what it protects,** but the worker is still working next to it: the
  middle tier, never the light one. "The button should read Done" is light; "the unlock button should read
  Open" is not.
- **Well-scoped, mechanical changes go to the cheapest model.** The owner saw simple fixes going to the
  middle model "because the app has invariants" and asked for the cheaper one. The brief is the safety
  net: it names the files and the exact words, and a light worker that finds more than that stops.
- **The compact window goes with the model and effort.** A compaction loses the worker's place, but every
  call pays for the whole context (a week-old session was measured at 250k tokens a call). So only long or
  looping deep work gets more than the project's default: 150 or more calls of read, revise and rerun, as
  on an AI's instructions and their simulations.
  - **The default is the project's setting,** `modelSettings.<model>.autoCompactWindow`; the reference
    implementation checks in 400k. **It is keyed by the model ID:** when a tier moves to a newer model, add
    the new ID there too, or workers on it lose the setting.
  - **A bigger one reaches the session through a saved environment** that sets
    `CLAUDE_CODE_AUTO_COMPACT_WINDOW`, one per size, named in `.claude/dispatch.json`. **Not verified yet:**
    that its variable wins over the project's per-model window.
  - **A gitignored local settings file at the repository root reaches worktree sessions too,** so it can't
    keep a setting to the coordinator alone. Try any setting in a throwaway session before relying on it.
- **Never fall back to a cheaper model quietly.** A session starts only its own model family or a cheaper
  one, at its own effort or lower, so a coordinator on the middle model can't start a top-tier worker. It
  asks. A quiet downgrade on the riskiest work is the one outcome the sizing exists to prevent.

**Why reuse has so many conditions:** it saves the first reading, and only when the request is about the
same files. It costs the session's whole context again on every call. A week-old session began each change
at 140 to 170 thousand tokens, against 82 thousand for a new one. It averaged 250 thousand a call and was
compacted twice in five hours, losing its place each time. The percentages in the command are starting
points from that one case.

**Why a council answers a worker's questions first:** the owner is often elsewhere when dispatched work
runs, and a council answers in minutes (`user-calibration.md` §11). It informs a decision but never makes
the owner's, and asking is always welcome, with the question tool (§3).

**What the pipeline adds** when its state folder is there:

- **The ETA is computed, not guessed:** the time to queue plus the median of the last 20 release runs. The
  time to queue is the median of the last 40 queued branches (§7); once 5 dispatches of the same tier have
  actual times, joined to the log by branch, those alone. The release is the next point version after the
  newest tag. The worker's own estimate, when it registers, replaces this one on the board (§10).
- **A row in the dispatch log,** `dispatches.csv`. It is what lets the estimate learn each tier's real times.
- **Calibrate from actuals.** When a dispatched branch is queued or released, compare its real minutes with
  what its tier implied. If light work keeps running long, or deep work finishes fast, change the rules and
  their test, not the habit.

---

## 4 · The coordinator runbook

**It ships as the `integrate` skill,** which reads what differs between projects from their settings.

A runbook that processes **exactly one batch**, often a batch
of one, and stops. The watcher names the batch: `/integrate <branch>@<sha> ...`. Run by hand with no
arguments, it takes the oldest queued branch. It usually runs headless with nobody watching, so it is
written to be followed literally.

**Before anything else, stop and change nothing if any of these fail:**

- The working directory is the repository root, on `main`.
- No tracked file is modified (`git status --porcelain --untracked-files=no` prints nothing).
- No input file waits that would make a test spend API credit.
- The integration lock is held by the watcher, or free.
- `main` fast-forwards to `origin/main`. Never force-push `main`.

**Push nothing to `main` until the suite has passed on the whole batch.** That is what lets a failed
batch be undone without a trace. (A branch that fails alone is the exception: step 6.)

**For each branch, in order:**

1. **Check its tag** still points at the SHA the watcher named. If not, the worker changed its mind:
   skip it. Merge that SHA, not the branch tip, which may have moved.
2. **Reapply an earlier revert first.** If this pipeline reverted the branch before, revert that
   revert. Otherwise git treats the old merge as done, and only the new commits come back.
3. **Merge** with `--no-ff` and a fixed subject (`Integrate <branch> (ready <sha>)`), so later runs
   can find it with `--grep`.
   - **Resolve a conflict** only when both sides' intent is clear and both can be kept: adjacent
     edits, imports, list entries, docs, and the version (keep `main`'s).
   - **Reject instead** when it touches an invariant, a database schema or migration, signing, or
     more than a handful of files, or when resolving means rewriting either side's logic.
   - **A rejected branch goes back alone,** with a report; the rest of the batch goes on. If it
     conflicts with another branch of the batch, the report names that branch.

**Then, once for the batch:**

4. **Plan, bump, then test what you will ship:**
   - **Ask the suite for its plan only** (§5): does the batch reach the app? If not (docs, tooling, the
     pipeline itself), run its checks with no bump, no tag and no release build.
   - **If it does, choose the level with a script** (below) and **bump the version once**, however many
     branches there are, also with a script: the version, and any build number derived from it
     (`releasing.md` §1). Commit by explicit path. **Don't push that commit yet.**
   - **Run the suite over the whole range.** It builds the real release and tests that build. On a minor
     or major release, the device tests follow ("Release tests come in three layers", below). The exit
     code decides the path.
5. **Several branches failed together:** don't guess which is at fault. `git reset --keep` to the
   commit before the batch, which drops the bump too. Leave every ref queued, and give each the outcome
   `split`. **The watcher retries them in halves, not one at a time:**
   - It records, for each split branch, the largest group it may now go in: half the failed batch,
     rounded up. The planner sends that many of the split branches together.
   - A half that passes ships as one release. A half that fails is split and halved again, down to one
     branch, where a failure is that branch's own (step 6).
   - Branches that weren't in the failed batch stay out of the retry.
   - **Why:** retried one at a time, each branch that passed cut its own release. Twice a failed batch
     of six became five single-branch releases. Halving finds the fault in about as few runs and ships
     the good branches together.
   - **The cost:** when the fault is in the shared test itself and every group fails, halving adds a
     couple of failed runs before it reaches single branches.
6. **One branch failed alone:**
   - Drop the unpushed version bump first, if there is one: `git reset --keep HEAD~1`.
   - `git revert -m 1` the merge, and revert any reapply from step 2. `main` returns to exactly its
     content before the run; check with `git diff --stat <pre-merge> HEAD`. Push the merge and its
     revert together.
   - Write `INTEGRATION_FAILURE.md` onto the feature branch: the failed step, whether it was
     reverted on main, the failing tests with their assertions and stack tops, the log tail, and how
     to queue again. Commit it from a temporary detached worktree, never the worker's own.
   - Dequeue it, as in step 8.
7. **The machine failed** (the test device or emulator didn't boot, a toolchain or the signing key is
   missing, the disk or network gave out): that isn't the branch's fault. Drop only this run's own
   commits with `git reset --keep`, leave the tags queued for a retry, and write no failure report.
8. **On success:**
   - **Tag the bump commit and push it with `main`,** in one push. With no release, push `main` alone.
   - **Only then dequeue,** through a script. Delete each tag only if it still holds the
     commit you handled, so work queued again meanwhile isn't lost:
     `git push --force-with-lease=refs/tags/ready/<branch>:<sha> origin :refs/tags/ready/<branch>`
   - **Remove merged worktrees through a helper script** that never forces, and first checks no live
     session is open there (§8 says how). **Why:** one release removed the folder an open desktop
     session was working in.
     - **If that session has moved to a fresh branch,** delete only the merged branch.
     - **With no session there,** the worktree goes only if it is clean and has no commits `main` lacks.
   - **Copy the artifacts the suite built** to the release folder. Don't build them again (§5).
9. **Append one history line per branch on every path,** including the stops:
   `<UTC time> | <branch> | <outcome> | <detail>`, with a fixed set of outcome words. The watcher
   reads it, and each worker is told its own outcome.

### Archiving worker sessions

- **Archive only sessions whose branch is pushed or released.** Archiving may remove the session's
  worktree, now or later, and with it anything never pushed. **Don't count on it to clear the
  worktree either:** five sessions checked an hour after archiving all still had theirs, clean, so the
  clearing below is still needed.
- **When archiving by hand, keep:** sessions that hold one of the owner's open decisions or unfinished
  leftovers, and the ones released today, in case the owner has feedback on them.

### Clearing old worktrees

**A finished session leaves its worktree behind,** with its build output: about a gigabyte each in the
reference implementation. Step 8 removes only what that release merged.

**"Its branch is merged" is not enough.** A worker that has just queued is already on a fresh branch made
from `main`, so its HEAD is in `main` too.

**Remove a worktree only when all of these hold.** Otherwise skip it and say why.

- Sessions are recorded in it, every one is archived, none is open, and no Claude process is working in it.
- The newest of them was last active at least 24 hours ago. An archived session can be restored.
- Its HEAD is in `main`, and `git status` shows no change and no untracked file.
- The only ignored files are ones that come back by themselves: build output, tool caches, and what
  `.worktreeinclude` copied in, **while it's still the same as the original**. Anything else could be the only copy of something.

**Run it by hand from the coordinator's desktop session, as a dry run first.** **Why:** only the desktop app
knows which sessions are archived. The coordinator saves its session list, archived ones included, to a file
for the script. A headless watcher can't ask the app, so this check stays out of it.

- Put the rule in the coordinator's role section in `CLAUDE.md`: when idle, or when asked.
- Never force a removal. Delete the branch with `git branch -d`, which refuses a branch that isn't in `main`.
- Hold the integration lock while removing, and log one line per worktree removed.
- Leave worktrees that belong to something else alone, such as the Remote Control server's.

### The level comes from the change, not the worker

**Why:** the level decides how much is tested, so it can't be a matter of opinion. A script reads the
diff of the whole batch, and prints the level and its reasons for the report.

| Level | Version | When any one of these is true |
|---|---|---|
| **Major** | `X.0.0` | Installs on the old and new versions can no longer work together: the version constant of a sync, pairing, file or encryption format changed. Or the owner says so |
| **Minor** | `X.Y.0` | A new database schema version. A new version of the bundled content. Non-test code in sync or encryption changed. The app declares a new permission or entry point. Two or more new screens. A large change. Any change that calls for the super-suite (below). Ten point releases since the last minor. Or the owner says so |
| **Point** | `X.Y.Z` | Everything else |

- **The owner's word wins, except that nothing lowers a major.** The worker records it, next to the
  urgency: `work.ps1 level -Level minor` (§7).
  - **"Point" lowers only a minor that came from size, new screens or count, and only if the
    super-suite isn't called for.** **Why:** a point release skips the device tests, and a change to a schema, bundled
    content, sync, encryption or permissions can lose data or break pairing.
  - **In a batch, one branch marked minor or major raises the whole release.** "Point" lowers it only if
    every branch is marked.
- **The patch number is the count of point releases,** because a minor resets it to 0. Nothing else has
  to keep count.
- **Set the size limits by replaying your own releases.** The reference implementation uses 1,200 changed
  lines or 40 files. Over 34 past releases, leaving out the rule of ten, that gave 7 minors, 27 points and
  no majors.
- **Keep some of those releases as the script's tests.** Past tags never move, so the answers can't
  either. Call the script the way the runbook does, with a batch of two as well as one (§13).
- **A batch is judged as one change.** Holding work for longer (§7) makes bigger batches, and so more
  minors.

### Release tests come in three layers

| Layer | What | When |
|---|---|---|
| **Core test** | Short and broad: install over the previous release with data in place, then one pass through each main function | Every minor and major release |
| **Feature suites** | One area in depth: sync, backup, the purchase flow | A minor release whose changes might affect that area |
| **Super-suite** | Every test there is, the full journey included. Paid runs stay out unless the owner approves them | A major release, the owner asks, or the change calls for it: supported OS versions, build tools, shrinking, permissions and entry points, database schema, encryption or signing |

**A point release runs the unit tests and the smoke test only.** **Why:** most releases are small, and
device tests are the slow part.

- **One list maps paths to suites** (§5), and the level script reads the same one. An entry may say "no
  suite". **On a minor release, an unmapped path runs the core test and every feature suite,** not the
  super-suite. The report names it whatever the level, so it gets an entry.
- **Guard: a change that calls for the super-suite can't be released as a point.** Test that the level
  and the tests agree, with one case for each entry that calls for it. **A change that calls for a
  feature suite can still be a point:** the suite then doesn't run, and the report says so.
- **The report says which suites ran and why,** and when the super-suite last passed.
- **Stop when nothing progresses, not when a clock runs out.** Watch for a new step, log line or
  screen, and give up when none has come for a while. **Why:** a total time limit fails a slow run that
  was still working. How each wait inside the test does the same: `testing-and-bugs.md` §3a.
- **A failure while the machine was starved means run again, not revert.** Record the CPU load and which
  processes had it with each run, so that can be told afterwards. It is exit code 2.
- **A check that always passes on its second try is a defect to look into,** in the app or the test.
  Report every retry; a pass that needed one isn't a clean pass.

For every device test:

- **Run it after the suite passes, on the same release build,** from one fixed path. A release build has
  no debug-only launch parameters (`testing-and-bugs.md` §3a), so the script has to press the real controls.
- **Use the suite's exit codes:** 0 passed, 1 the app failed, 2 infrastructure. **Return 1 only when the
  app is at fault.** A test that calls its own timeout an app failure gets a good feature reverted.
- **Test the harness without devices, and run those tests in the suite** (§5). Every check in it needs
  a guard that fails when it couldn't see what it is about (`testing-and-bugs.md` §3a). **Why:** a
  change to the harness gets no other run before the release it is meant to check.
- **Until a layer exists, release anyway,** and have the report's first line say it is owed by hand.

**The report says what a person still owes.** Before a point release goes to anyone's phone, someone
runs the multi-device journey, if the app has one, and installs the release over the previous one with
data in place. On a minor or major release the core test covers the upgrade, and the sync suite or the
super-suite the journey; whatever didn't run is still owed. **Installing on the real
phones is the last check, not a step before it** (`lifecycle.md` Phase 6).

### A pre-release lane

A pre-release is a private test build of one exact commit of a feature branch, so the owner can try a
feature on their own devices before it is integrated. It has a queue and a lane of its own, apart from
the release queue.

- **Only on request.** A Feature Worker asks for one only when the owner or the approved plan calls for
  it, with one command that records the exact commit (for example a `prerelease/<branch>` tag) and who to
  tell. Nothing else starts one, and the coordinator never builds one unasked. It never replaces
  queueing: the branch is queued as usual when done.
- **Never public.** No release tag, no hosted release, no store upload, no queue tag. It never goes where
  releases go and never takes a release's file name, so nothing that installs or updates from releases
  can pick it up. An in-app updater refuses it twice: by its file name, and by the version inside the
  package.
- **Installs over the real app.** Same application id and signing key; version name
  `<latest release>.N`, keeping the latest release's version code, so the next real release installs
  over it. N counts per base release and is never reused.
- **Always on the latest release.** Asking merges the main line into the branch first, testing again
  when the merge changed anything and stopping on a conflict for the worker to resolve, so a feature is
  never tried on an old release. If a release lands after the ask, the build merges that release into
  its own build checkout only, never into the branch and never pushed, and the report names the release
  merged in ("with v1.4.2 merged in"). A conflict there refuses the build and sends the worker to merge
  the main line and ask again. **Why:** the owner wants a feature always tried on top of the latest
  release, not refused or tested against an old one.
- **Refuse rather than harm data:** refuse if its stored-data schema is newer than the latest
  release's. Otherwise the real app couldn't read the data again afterwards.
- **Releases first.** The lane runs only when no release is queued and the integration lock is free, one
  build at a time, in its own detached checkout. It runs the unit tests, builds, checks the artifact
  (id, version name and code, signer), uploads it to a separate pre-release folder (§8), records it, and
  reports to the asking worker, or notifies the owner when no worker is open.
- **Board.** The pipeline board (§10) shows a separate "Pre-releases" section: asked, building, then
  built (with its link), refused or failed, each with version, branch and time.
- **Guard it with a test.** A static test fails if the lane's code could tag a release, push, publish,
  run the store bundle task, or use the release folder or file name.
- **By hand** when the automation can't: the same checks in the same order, then upload and record it the
  same way.
- **Restart the watcher** after changing the lane: it keeps running the version it started with (§12).

---

## 5 · The change-aware integration suite

**Run only the checks the merge's changed files can affect.** **Why:** a suite that runs everything
on a README edit holds up the queue for nothing. In the reference implementation a docs-only merge
takes under a minute, and a release about ten.

- Map paths to checks with an ordered rule list; the first match wins. App assets the app reads
  (prompts written in Markdown, for instance) come before the docs rule.
- **A path no rule knows runs everything.** Fail closed.
- **Docs and tooling merges cut no release.** Docs run nothing; tooling runs its own tests, if any.
- **Give every tooling folder a rule of its own.** "Everything" is the right default for an unknown
  app path and the wrong one for tooling. A tooling folder that no rule names counts as reaching the
  app, so a tooling-only change cuts a release. In the reference implementation, replaying a past
  tooling-only commit through the plan gave "everything, release" before its folder had a rule, and
  "unit tests only, no release" after.
- **A change to the end-to-end harness runs the harness's own tests in the suite,** not only on the
  worker's machine. Its rule covers the harness's folder and anything the harness imports (a shared
  fixture, say), and runs the harness's no-device unit tests, plus any app test that reads from it
  (one that checks the harness's button labels, for instance). **Why:** the device tests run only on
  minor and major releases (§4). A mistake in the harness otherwise first shows there, where it
  either blocks the release or sends a good feature back.
- **A change to the release scripts themselves is run for real before it's queued, smoke test included.**
  **Why:** its merge looks like tooling only, so no check runs, and the next release is its first run. One such
  merge stopped every release until it was found: a script with a `[switch]$Full` parameter assigned a list to `$full`,
  which PowerShell takes for the same variable. Parsing doesn't find that. **Have a check look for variables
  that collide with a parameter** (the shipped `check-scripts`), in every script and what it dot-sources.
- **Builds may go through one queue for the whole computer.** Waiting there isn't building: keep it out of
  build times and estimates, and out of any limit that calls a build stuck. The queue's own trouble is exit
  code 2, never a failed test.
- Write down what ran and why (`PLAN.txt`), and whether the change reaches the app (`RELEASE.txt`).
  The runbook reads the second to decide whether to release.
- **Give it a plan-only mode.** The watcher asks the same rules whether a queued branch needs a
  release (§7), and the coordinator asks before it bumps the version (§4), so they can't disagree.
- **Three exit codes:** 0 passed, 1 the change failed, 2 infrastructure (retry it). One failure code
  makes the coordinator revert good features for a flaky test device.
- **A check for a running app treats empty output as "not running",** and reports that as a failure.
  **Why:** the process lookup prints nothing when the app isn't there. A smoke test called a string
  method on that nothing and crashed, so the suite ended without its failure report and the coordinator
  had to find the cause in the logs.

**The central checks are the ones workers must not run:**

| Check | Why it is central |
|---|---|
| Debug **and** release-variant unit tests, every module named | Release-variant tests fail where debug passes (§13) |
| The signed release build itself, shrunk and optimised. A debug build if there is no release | Shrinking and optimisation break what the debug build hides |
| A headless smoke test **of that build** on a test device or simulator: install, launch, empty crash buffer, process alive | One device, owned by the coordinator, on its own port (the platform skill's toolchain notes) |
| Content or asset validators the app ships | They change rarely and run fast |

- **Build the release once, and test the files you ship.** **Why:** the first version built a shrunk
  variant only to check the shrinker, launched the debug build, then built the real release after the
  version bump. That shrank the app twice, and nobody had launched what shipped. The second build was about
  3 of a release's 11 minutes.
  - It needs the version in place first, which is why the bump is a local commit made before the suite (§4).
  - **Check the signing key first, as its own step, with exit code 2.** A missing key is the machine's
    fault. Inside the build step it would look like a failed change, and get a good feature reverted.
  - **Uninstall whatever an earlier run left on the pipeline's own test device** before installing. Debug
    and release builds are usually signed differently, and one won't install over the other.
  - **A release build that fails is now a failed change** (exit 1), and goes back to its worker.
- **Refuse to run while any input would spend API credit.** Check it in the suite itself, not only
  in the runbook.
- Plant a failure in the suite once and watch it revert a branch before trusting it
  (`testing-and-bugs.md` §6).

---

## 6 · The watcher

A script started at login that polls for `ready/*` tags, decides what goes next, and runs the
coordinator headless: `claude -p "/integrate <branch>@<sha> ..."`. **It ships:**
`${CLAUDE_SKILL_DIR}/../pipeline/scripts/watch-releases.ps1`, run by the project's launcher
(`.claude/pipeline.ps1 watch`). That one names the runbook by its file, not as a command, so it works whatever
the plugin is called.

- **Fetch the tags into a namespace of your own:**
  `git fetch --prune --no-tags origin '+refs/tags/ready/*:refs/<app>/ready/*'`. Dequeued ones then
  disappear, and none lands among the version tags. Pass `--match 'v*'` to `git describe` too.
- **One watcher per machine** (a named mutex), **one integration at a time** (a lock file held with
  an exclusive OS lock, so it frees itself if the process dies).
- **Check the coordinator's preconditions itself** before starting Claude. A run that would stop at
  its first step still costs a session's tokens.
- **Back off when a run changes nothing.** Plan again at once only if a branch left the queue or a
  batch was split; otherwise wait a poll.
- **Cap attempts per ref and SHA** (two is enough). After that, log "blocked" once and **leave that
  branch out** until its worker queues a new commit. **Why:** the first version always took the
  oldest branch, so a stuck one blocked everything behind it until a person looked.
  - **A split doesn't count.** When a batch of several fails, clear each branch's attempts in the same
    step that records its retry group (§4 step 5). A good branch that fails in groups of six, three and
    two still has none left over when it runs alone.
  - **A run that dies without writing its outcome does count** (a spend limit, say). Once, six good
    branches were blocked that way; the coordinator clears their counts by hand.
- **Run the integration in the background** and keep polling while it runs. Read the queue with
  `git ls-remote` then, so nothing touches refs the integration is using. **Why:** when the watcher
  blocked on a 17-minute run, five branches that finished during it were all recorded as arriving in
  the second it ended, so their measured times came out too long.
- **Every headless `claude -p` the watcher starts runs in a job of its own, with a timeout.** A timeout
  counts as a failure.
- **Start a fixer when nobody owns a failure.** If a branch was reverted or rejected and no live
  session is in the worktree that queued it, start a detached, windowless headless Feature Worker
  there, at most twice per branch. Its prompt: read the report, fix, test and requeue; if it can't
  fix it with confidence, write "Fixer notes" in the report and stop. **Why:** workers get archived
  once they have queued, and a rejected branch then waits for nobody. If a live session is in that
  worktree, message it instead (§8): two agents in one worktree collide.
- **Stop it only while no integration holds the lock.** The stop script takes the lock first, waiting
  for a running integration to finish, so it can't cut a merge short. **If it gives up waiting and
  leaves the watcher running, it leaves the scheduled task alone too** (§13).
- Log every decision to one file, and each run's output to its own.

---

## 7 · Several changes in one release

**Why:** every release costs a full cycle of tests and builds. Branches finished minutes apart each
pay for their own, and the later ones wait through the earlier ones' cycles. So the watcher learns
what is coming, holds briefly when that pays, and releases together. The first real batch put five
branches through in one 15-minute run; one at a time, each would have cost about ten.

### Workers register what's coming

A script the worker runs once it knows what the work involves, before it starts building:

```text
work.ps1 start -Minutes 20 -Summary "Sort saved routes by distance" -Urgency normal
work.ps1 update -Minutes 10      # 10 more minutes from now
work.ps1 urgency -Urgency asap   # also works after queueing
work.ps1 level -Level minor      # only when the owner names a level (§4)
work.ps1 cancel
work.ps1 queue                   # done: queue this commit (§3)
work.ps1 release-now             # release everything queued, without waiting
```

- It writes one JSON file **per branch**, not per worktree, in the shared, git-ignored pipeline
  folder, found from any worktree through `git rev-parse --git-common-dir`. **Why:** a worktree now
  has one change queued and the next in progress.
- **Estimates are wall-clock minutes at Claude's speed, tests included.** **Why:** left alone, Claude
  estimates like an engineering manager, in days. Even when told, the median of 19 pieces of work took
  40% of its estimate. Three guards:
  - The script refuses anything over 240 minutes.
  - It prints recent estimated and actual minutes every time.
  - The watcher multiplies estimates by the median actual/estimated ratio of the last 10, from 3
    samples on, kept within 0.5 to 3. Replayed over those 19, that cut the average miss from 12.8
    minutes to 4.7. A floor of 0.2 did no better than 0.5.
- **A branch renamed after `start` leaves its registration behind,** shown as in progress for good.
  Register after naming the branch.
- **The coordinator clears leaked registrations without asking.** A `working` entry nobody is working on
  makes the watcher hold batches. It is leaked when it is far past its estimate (three times over, and at
  least an hour) and one of these holds: its session says nothing is in flight, the session is archived
  or gone, the branch no longer exists, or the work shipped under another branch name. Then
  `work.ps1 cancel -Branch <branch>`, and say in one line what was cleared. If the session is still on
  it, leave it, and ask the worker to update its estimate.
- **An overrun is wall-clock time, so it includes stalls and the owner's thinking time.** Before reading
  one as slow work, check when the session last made a tool call (§3, the rule on waiting).
- **Urgency comes from the owner's words, never the worker's opinion.** Put example phrases in
  `CLAUDE.md`: "I need this now" or "hotfix" is `asap`; "no rush" or "whenever" is `can-wait`;
  anything else is `normal`. **Why:** only the owner knows who is waiting for it.

**Who counts as coming:** only a worker whose session is open and working. The session registry (§8) has
`status` and `statusUpdatedAt`.

- **Waiting for the owner only when the session says so:** its own status is waiting, meaning a question
  or a permission prompt. Never infer it from idleness. It has no meaningful finish time. **Why:** the
  board marked any session idle for over 3 minutes as waiting for the owner, and sent the owner to a
  worker that was only waiting on its own background test run.
- **Idle with a command still running under it is working.** A session that ends its turn while its
  tests run in the background reads idle. Look for a shell among the session process's direct
  children, and leave out the ones that are always there (on Windows, the console host and the
  `cmd.exe` hosts of its MCP servers).
- **Idle with nothing running is its own state,** "idle, not working on it": not coming, and not
  counted against the owner, so the owner isn't sent to a session with nothing to ask.
- Work whose worktree is now on another branch is set aside. Don't hold the queue for it.
- A late one is expected after another quarter of its elapsed time, and given up on at twice its
  corrected estimate.

### When to wait is arithmetic, not a model call

A pure function with its own tests, run on every poll. **Why:** a model call every minute would cost
tokens to give a less repeatable answer, and this one explains itself in a log line.

**It ships with this skill:** `${CLAUDE_SKILL_DIR}/scripts/release-plan.ps1` has the decision, the
estimates and the forecast (§10) as functions, for PowerShell 7. The shipped watcher loads it. A pipeline of
your own copies it into the project and does the same.

With **C** the minutes a release with one branch takes, holding the queue **r** minutes for the next
arrivals:

- **costs** r for each queued branch;
- **saves** one whole release, counted as **2C**, plus C − r for each arrival that would otherwise sit
  through the cycle already running (nothing extra once r passes C). **Why 2C, not C:** a release also costs
  a coordinator session's tokens. The 2 is a choice, `$SaveFactor` in the script: 1 counts only the time.

**Hold only if the saving is larger.** Weigh each branch's minutes by urgency: asap 3, normal 1,
can-wait 0.25. With C = 10, one arrival, and everything normal:

| Queued | Hold if the arrival is due in |
|---|---|
| 1 | under 15 (the cap: the arithmetic alone allows 20) |
| 2 | under 10 |
| 3 | under 7½ |

- **Every branch has a cap on its total wait:** 1.5 cycles, or 12 if it can wait. **Why 1.5:** when a hold's
  work doesn't arrive, another hold for different work can follow, and the cap is all that ends the chain.
  - At normal urgency the cap also limits a single hold. For `can-wait` the arithmetic does, at under 8 cycles.
  - **History:** raising the caps from 2 and 6 cycles to 4 and 12 barely mattered (a cap had ended a hold once
    in 33 decisions). Then a chain of two holds kept three finished branches 16 minutes, so normal went to 1.5.
  - **A cap doesn't fix a wrong estimate.** Replayed with that day's numbers, the new cap would have ended that
    chain only a minute sooner: the cycle was 10.8 minutes then, so the cap was 16. The next rule does.
- **A missed hold is the last one for that queue.** When a hold runs out and its work still hasn't queued, hold
  no more for registered work until a release starts. The settle time still applies. **Why:** an estimate that
  was wrong once is likely wrong again. That 16-minute chain would have ended after its first hold, 8 minutes in.
  - The decision function takes a flag (`$NoHold`). The watcher keeps the state: what the hold waited for, and
    its deadline.
  - **If a hold switches to other work, keep the first deadline.** Otherwise a run of switches is a chain.
  - **Clear it when a release starts or the queue empties.** A docs or tooling branch that goes on its own isn't
    a release.
- **Nothing is held for work nobody registered, so have workers register early.** That was the reason to
  go in 18 of those 33 decisions, more than any other. Some of the 18 were one worker queueing change after
  change, with nothing to share; no rule helps there.
- **`asap` goes at once,** with nothing that isn't also `asap`, so no ordinary branch can fail it.
- **Changes that don't reach the app never wait.** They have no release to share.
- **A running integration is never interrupted,** even for `asap`.

### Let the queue settle before starting

**Estimates miss the quick follow-up.** A worker that has just queued often queues a small fix minutes later,
long before its estimate says. A branch that arrives during a run can't join it, so it costs a whole second
release. The only place to catch it is before the run starts.

**With nothing registered worth holding for, wait until the newest queued branch has been queued a few
minutes.** In the script that is `$Settle`, 0 (off) by default. The reference implementation uses 6.

- **Each arrival restarts the count,** and the caps still bound the total. If everything queued can wait, it is
  twice as long.
- **These skip it:** `asap`, "release now", branches being retried after a split, and changes that don't reach the app.
- **Every release pays for it, so count first.** From the watcher's log, how many runs had a branch arrive, and
  how many minutes in? In one day of the reference implementation it was 5 of 16 runs: four at 3 to 6 minutes,
  and one at 11, which no short wait would catch.
- **Then replay the logged arrivals with several lengths,** and take the shortest that gets most of the gain:

| Settle time | Releases for the same 49 branches | Average time from queued to released |
|---|---|---|
| None | 39 | 13.4 minutes |
| 4 minutes | 33 | 16.4 |
| **6** | **29** | **18.6** |
| 8 | 29 | 20.6 |
| 10 | 26 | 23.5 |

That replay covers two days and leaves out holds for registered work, so the real saving will be smaller. At 6
minutes each release saved costs about 25 minutes of waiting, spread over all the branches. That is slightly
more than the 2C the hold rule allows, so it is worth it only if tokens matter more to you than speed.

### The owner can lock a change into a release

On the board (§10), the owner puts an in-progress or queued change into a particular release. **That
release then waits for it, with no deadline:** no cap, and a missed hold doesn't end it. A change locked
into a later release stays out of the earlier ones. **Why:** the hold arithmetic weighs minutes. It can't
know that two changes belong together, or that the owner wants one in the next build.

- **A lock is a place in line, not a version:** 0 is the next release to start, 1 the one after. **Why:**
  version numbers move. If an `asap` change takes the number first, the locked change is still in the
  release it was put in, one number later.
- **These still go ahead of a held release:** `asap` work, a retry after a failed batch, "release now", and
  changes that don't reach the app. An `asap` change locked into a later release waits its turn.
- **A release in testing is closed.** Refuse the move and say so on the board.
- **A lock ends** when its change is released or sent back, when it is no longer queued or registered, or
  when the owner unlocks it.
- **Locked work counts as coming even when its session is late, idle or waiting for the owner.** Give it a
  guess for its remaining time (30 minutes in the reference implementation), and call the end of the hold
  probable.
- In the script: pass the locks as `$Pins` to the decision and the forecast. Run `Resolve-Pins` on every
  poll, and `Step-Pins` when a release starts. A hold for a lock comes back with `Pinned` set: don't give it
  the deadline that a missed hold is judged by.

### Measure the pipeline before tuning it

**Read its own run-time log first:** minutes per step, minutes per release, and branches per release. Count
the watcher's reasons for going or holding too. **Why:** the log shows which change would pay. In the
reference implementation:

| Measured over 34 releases | Result | So |
|---|---|---|
| Median release | 10.8 minutes: tests 2.5, builds 3.0, smoke test 1.2, a second release build 3.2, the rest merging and reporting | Remove the second build (§5) |
| Median by branches | One: 10.6. Two: 10.9. Three: 12.6. The only five: 15.4 | Sharing a release saves most of a cycle, and a whole headless session's tokens |
| Releases with one branch | 27 of 34 | Read why the watcher didn't hold. Mostly, no other work was registered |

The tests themselves cost no tokens. The coordinator's session does.

**Then measure the change, with only the runs that used it.** After the second build was removed:

| Median minutes | Before (34 releases) | After (8 releases) |
|---|---|---|
| Tests and validators | 2.5 | 3.5 |
| Signing-key check | none | 0.4 |
| Builds | 3.0 | 3.0 |
| Smoke test | 1.2 | 1.4 |
| Second release build | 3.2 | none |
| **Whole release** | **10.8** | **9.3** |

- **Less than half of the 3.2 minutes showed up in the total.** The new key check took some of it, and the
  tests ran slower, for a reason nobody has found yet. Eight releases are still a small sample.
- **Tell the runs apart by their steps, not by date or version.** **Why:** the first summary took the last
  12 releases, 8 of them from before the change, and concluded that nothing had got faster.

### Run times are learned, and corrected during the run

**Record every run** in a CSV that survives restarts: when it finished, its full minutes (merge, tests,
builds, upload, notices), its kind (release, merge or failed), how many branches, and when each step
ended, in minutes from the start.

- **Read step times from the log files' last-write times,** one log per step. The suite needs no
  changes, and past runs can be filled in from their old logs.
- **Only releases count.** **Why:** docs-only and early-failing runs took under 3 minutes against 8 to
  17 for a release, and would pull C down until holding never paid.
- **Give a run that something unusual disturbed its own kind,** so it stops counting. Don't delete it.
- **After you change the suite's steps, expect estimates to be off for several releases,** until new runs
  outnumber the old ones.

**Before a run:** expected minutes = one branch + extra × (branches − 1).

- **Extra** is the median, over recent batches, of (the batch − a typical single run) ÷ (branches − 1),
  kept within 0.3 to 3.
- **One branch** is the 60th percentile of the last 10 releases, after taking the extra off each. This
  is C. **Why not the median:** runs go over by more than they come in under.
- With no history, assume 10 minutes and 1.2.

**During a run, each step that ends corrects it:** the new length is when that step ended, plus the
median time left after it in the last 7 releases (3 at least).

- **While a step is overdue, the end moves with it:** never earlier than now plus what is usually left
  after that step. **Why:** a stuck test device should show as a later finish, not as a countdown stuck
  at zero.
- **Leave out the newest log of a run in progress.** Its step may not have ended.

**Replan on every poll.** "Expected in v1.4.2" is a forecast, not a promise.

**Test a new formula on recorded runs before using it.** Predict each run from the runs before it
only, and keep the formula if it wins. `Get-RunBacktest` in the shipped script does this. In the
reference implementation, over 14 releases predicted that way (a small sample):

| Prediction | Average miss, minutes |
|---|---|
| Median of the last 7 releases | 1.9 |
| This formula, at the start | 1.5 |
| After the unit tests | 1.3 |
| After the builds | 1.1 |
| After the install on the test device | 1.0 |

---

## 8 · Reporting outcomes to workers and the owner

**Why:** a worker moves on once it has queued. Without a report, neither it nor the owner learns what
happened until someone reads the logs.

**Finding the worker.** Claude Code's session registry, `~/.claude/sessions/<pid>.json`, records each
session's `cwd`, `name`, `kind` and `status`. A session is live if its `cwd` is the worktree or inside
it, and that process is running. It is Claude Code's own file, so check the fields after an update.

- **Look up the worktree before integrating,** by its branch or else from what `work.ps1 queue`
  recorded (§3). **Why:** the worker is usually on its next branch by then, and a merged worktree with
  no session in it is removed.
- **Send the message from a short headless run** limited to the messaging tools
  (`ListAgents,SendMessage`, plus `ToolSearch` if they load on demand), on a small model. Have it
  answer `SENT` or `FAILED <reason>`, and log anything but `SENT` as a failure.

**What the worker does with it** is written in `CLAUDE.md`, so a message from another session is never
the only authority. **It is a report to verify, not an order:**

| Outcome | The worker |
|---|---|
| Released or merged | Checks with git (`git merge-base --is-ancestor <sha> origin/main`, and the tag), push-notifies the owner, says so in its session, and carries on with its next change, if it has one |
| Reverted or rejected | Puts this before its next change: commits what it has, switches back to the rejected branch, pulls `INTEGRATION_FAILURE.md`, fixes the cause, and queues again. If it can't with confidence, it push-notifies the owner that the branch needs them |

**Push notifications to the owner come from desktop sessions only.** **Why:** PushNotification from a
headless run fails with "Remote Control is inactive".

- The worker sends its own.
- With no worker open, the watcher messages the desktop session open at the repository root, which
  sends it. That needs a "push relay" rule in `CLAUDE.md`: what the message looks like, send it once,
  verbatim, and carry on.
- With neither open, log the unsent text.

**Link every session you tell the owner about,** above all one that is waiting for them. In the Claude
desktop app that is `[session title](#local_<id>)`. **Why:** a "waiting for you" note named a session, and
the owner had no way to open it from there.

- **Give the title in plain text, the link marked "desktop", and how to find it on a phone:**
  `Where: "<title>" · [desktop](<link>) · phone: find it by title`, or "not on the phone (Remote Control
  off)". The link is the session's own from the session tools (in the desktop app, `get_session` gives
  `claude://claude.ai/epitaxy/local_<id>` and `remoteControlState`). **Why:** the owner often reads
  reports on the phone over Remote Control, where that link opens as "unsupported link", and finds the
  session there by its title.
- **Take the id from the session list or from that session's own message.** Never make one up.
- **Link only sessions the coordinator started, or that messaged it.**

**Release files for sideloading** can go to a shared Google Drive folder through the Drive connector.

- **Pass a file reference, not the content:** `sha256:<hex>:<absolute path>` in place of the base64.
  **Why:** a 6 MB build artifact would otherwise have to pass through the model.
- **Check the artifact's declared version first** (the platform skill says how), and the uploaded size
  after. A mislabelled build can't be diagnosed later (`releasing.md` §1).
- The watcher does this, not the coordinator, because of sign-ins (§9). Retry a failed upload hourly,
  **except one over the upload tool's size limit** (one connector's is about 7.5 MB): log it once and
  tell the owner. No retry can succeed.
- **If the watcher uploads through the storage API instead, ask for the narrowest scope** (for Google
  Drive, `drive.file`: only the files the app itself created or opened), and say what the scope allows
  before asking the owner to sign in. Keep the connector as the fallback when the API isn't connected.
  **Why:** the owner refused a full-Drive scope for an unattended script: "a runaway script could destroy
  my google drive contents".
- **Keep only the latest release and its files at the top of the folder.** Everything older, with its
  notes and reports, goes in an "Older releases" subfolder. **Why:** whoever installs from a phone
  should see one build, the right one. Do this whenever Drive is how builds reach the phones.
  - The same run moves them, and only after the upload is confirmed.
  - It moves files that carry a lower version number in their name, and nothing else. **Never a
    folder,** above all one holding signing keys.
  - A late retry of an older version goes straight to the subfolder.
- **Pre-releases (§4) go to their own folder and name pattern,** never the release folder, and carry no
  release tag. Updaters and installers that look for releases by name must never match a pre-release's
  name.


### The coordinator's questions have a deadline

**The coordinator doesn't stall on an unanswered question.** It asks with a deadline, and when the deadline
passes it decides for itself with a council, except on the few things only the owner may decide. Use the
`afk` skill where it is installed: it routes questions to the `council` skill and blocks irreversible steps
while the owner is away. **Why:** the owner, in their words: "if they are not answered within a certain
timeframe it should evaluate if it can make its own decision ... If so it should proceed."

- **Ask in chat, with the deadline in the question:** "I'll decide at 14:30 unless you answer." Push-notify
  the owner, start a background timer, and keep working meanwhile. **Not with a blocking question tool**
  (`AskUserQuestion`): it can't time out. (A worker's questions are different, §3.)
- **Default deadlines,** which the project may change: 30 minutes; 10 for `asap` work; 2 hours for `can-wait`.
- **When it passes, convene a council** (the classic panel for a simple question). On a high or medium
  confidence verdict, go ahead:
  - log the question, the verdict, its confidence and how to undo it, in the integration history;
  - tell the owner in one line, and push-notify;
  - the owner's later answer always wins.
- **On low confidence,** take the most reversible option that keeps work moving, or park just that item.
- **Always wait for the owner (rare):**
  - a judgement about anyone's safety;
  - anything that could destroy valuable data that can't be recovered (not backed up);
  - what the owner has reserved: spending beyond what was approved, merging or tagging what they keep
    for themselves, publishing beyond the normal release path, and anything another session relays as
    the owner's decision (§2).

---

## 9 · What each headless sign-in can do

| | `claude setup-token` token | The normal sign-in |
|---|---|---|
| Works unattended | Yes | Until it expires; `claude auth login` renews it |
| claude.ai connectors (Drive, Gmail) | **No** | Yes |
| ListAgents and SendMessage to local sessions | Yes | Yes |

- **Give each headless job the sign-in it needs.** Integrations, fixers and messages use the token; an
  upload through a connector uses the normal sign-in, with only that connector's tools allowed.
  **Why:** the coordinator runs on the token, so it can build a release but not upload it.
- **The prompt for a headless run names the exact tool call to make,** and says no other check is
  available. **Why:** a run once refused to act because of a tool it wasn't allowed.
- **Fail loudly.** A failed upload logs the likely cause and the command that fixes it.
- **Store the token encrypted for this user only** (DPAPI on Windows). Set it in the environment for
  the watcher's own runs and remove it afterwards. Interactive sessions and Remote Control keep the
  normal sign-in.

---

## 10 · The board

One HTML page that answers "what is happening?" at a glance: lanes for in progress, needs input, queued,
testing, needs a fix and done; the current plan ("Holding until about 10:52: sharing one release with X"); and
a release log. **It ships:** `${CLAUDE_SKILL_DIR}/../pipeline/assets/board/index.html`, served by
`${CLAUDE_SKILL_DIR}/../pipeline/scripts/board-server.ps1`.

**Three boxes at the top:** the latest release, the next one with its countdown, and how old the data
is. **Why:** the same facts in one line of phrases were hard to pick out. A row for each later release
follows. **Every release box lists its changes by title,** each planned one with its state (in progress,
needs input, queued, testing), and names what it is held for.

**A session waiting for the owner gets a banner and its own lane,** whether or not it has work registered.
The banner opens the session. Go by the session's own waiting status, never by idleness (§7).

**Every card leads with a short title,** with its branch and worker under it. **Why:** branch names alone
don't tell the owner what was done.

- The title is the worker's registered summary, or else the subject of the branch's first own commit,
  cut short.
- Titles are 5 to 7 words, and the registration script refuses more than 8. **Why:** left alone,
  workers write whole sentences.

**The local copy is the live one.** On every poll the watcher writes `board-data.js`
(`window.__BOARD__ = ...`) beside a git-ignored copy of the page.

- **The page loads that script again every 15 seconds** and redraws in place, keeping scroll position
  and opened details. Use a script tag: browsers block `fetch()` of local files.
- **Build the data into the page as well.** **Why:** Claude's browser pane shows a local file as a
  frozen copy that can't load a second one, so the owner saw an empty board.
- **Serve it over HTTP too, for that pane.** An ordinary browser refreshes the file by itself.
  - **Loopback only, under a random key in the path,** which keeps out other accounts and web pages.
    Serve the board's own files and nothing else, and take one write request (below).
  - **Bind to `127.0.0.1`, and check what is really listening.** .NET's `HttpListener` given a
    `localhost` prefix listens on every interface. A `TcpListener` on the loopback address doesn't.
  - **Don't let a connection that sends nothing block the rest.** Browsers open spare ones.
  - **A copy that can't refresh says so,** shows clock times instead of countdowns, and links to the
    live address.
- **Write to a temporary file and move it,** so the page never reads half of it. Escape `<` in the
  JSON, so no text in it can end the script.
- **Include a "checked" time,** so the page can warn when the watcher has stopped. Otherwise a dead
  watcher looks like a quiet one.
- **Mark registered work whose session has gone silent** (not yet built in the reference
  implementation). No tool call for 15 minutes and nothing queued is "stalled", shown apart from
  "working", and the watcher tells the owner once. **Why:** the stall in §3 was found hours later, by
  reading the transcript.
- **Refresh it every 30 seconds during a run** (§6). **Why:** a watcher that waits for the run leaves
  the board frozen for the whole integration.

**The owner must be able to find it without asking an agent.** **Why:** the live address, with its random
key, was written down only in scripts and state files, and the one shortcut opened a frozen copy. The
owner kept losing it.

- **A shortcut in the repository root,** to the served address, not the file. The watcher checks it at
  every start and rewrites it if the key or port changed, and does the same for a desktop one.
  Git-ignore it: it holds the key.
- **A short README section:** what to open, what to do if it doesn't work, and the command that starts
  the watcher. Never the key.
- **The address in the watcher's own log** at every start. That log is git-ignored too.
- **Judge by the page, not the shortcut.** The shortcut stays behind when the watcher stops. If the
  page doesn't load, the watcher isn't running.

**A redo replaces its rejected branch on the board.** A fix often comes back under a new name (`-2`).
Record which branch it replaces, and clear the original's "needs a fix" card when the redo lands.
**Why:** otherwise the card stays after the work has shipped. (A known gap in the reference
implementation: not fixed yet.)

**It forecasts releases:** "Next release: v1.4.2, about 11:41, with 2 changes", and on every card the
version it is expected in, beside its state ("held to share a release", "waiting for this run",
"up next").

- **Countdowns and progress bars run in the page,** from start and end times in the data. Each refresh
  corrects them, so they can jump; that is fine.
- **Give the next release a bar before its tests start, too.** Fill it from when its first work began,
  or from the last release if that is later, to its expected time. (Live in the reference
  implementation, but not yet seen there with real work waiting.)
- **Replay the same wait decision forward** (§7), with the registered finish times and the learned run
  times. **Why:** a separate estimate would sooner or later disagree with what the watcher does.
- Keep it a pure function with tests.
- Work that is waiting on the owner gets no forecast, unless it is locked into a release (§7).

**The owner locks a change into a release here** (§7) in any of three ways: drag it to a release box, click
the release it is expected in, or choose one from a list on its card. Offer one release beyond those
planned, so a change can be moved out of all of them.

- **Always offer a way that needs no dragging.** Dragging doesn't work from a keyboard, and is awkward on a
  phone.
- **Don't redraw during a drag,** or while a list on a card is open. The refresh would replace the card in
  hand.
- **Don't move the drop targets when a drag starts.** The first version did, and the drop missed. **Only a
  real mouse drag found it;** simulated events passed. If the targets are scrolled out of view, bring them
  into view and leave everything else where it is.
- **Make links inside a card undraggable,** so a drag takes the card.
- **Say what happened on the page:** locked, unlocked, or refused and why. If the request got no answer, say
  that the watcher may not be running.

**That lock is the only thing the page can ask for.** Everything else on it is read-only.

- **The server accepts it only at the secret address and from the page's own origin,** as JSON, at most 1,000
  bytes. **Why the origin too:** any web page open on the machine can send requests to a loopback port.
- **The server only writes it down,** one file per request. The watcher checks it before anything changes:
  the branch is queued or registered and not in testing, and the release is on the board and still open.
- **The watcher looks for requests every second,** between polls and during a run, so a drop shows within
  seconds.

**Make names into links, the branch and the worker separately.** A branch opens its worktree in VS Code
(`vscode://file/<path>?windowId=_blank`), or its GitHub page if it has no worktree. A worker opens its
session in the desktop app (`claude://claude.ai/epitaxy/local_<id>`, from `hostSessionId` in the session
registry); keep the id with the branch, so the link outlives the session. A commit hash opens the commit on
GitHub.

**A claude.ai artifact can show the same page elsewhere,** reading from a page database. **Its limit:
the database asks for approval on every write, and nothing unattended may answer that.** Not a
headless run, not auto mode, and not a relay through another session: all three were refused, as
undermining oversight. So a session the owner is using updates the artifact when they ask. Don't look
for a way around the approval; use the local copy for live data.

**The owner's phone gets a states-only summary, from a secret gist.** A home-screen widget can't reach
the loopback board, and can't hold a key or token to read anything private. So the watcher itself, with
no Claude run, sends counts, versions and times to a secret GitHub gist with the owner's `gh` sign-in,
and the widget reads the gist. `${CLAUDE_SKILL_DIR}/scripts/phone-status.ps1` has it: dot-source it, and
call `Publish-PhoneStatus` with the board data after every board update. (Not yet in the reference
implementation.)

- **Nothing in it says what the work is:** no titles, branches, sessions or details. Anyone with the
  link can read a secret gist. Encrypting it doesn't help, because the widget would need the key, and a
  widget can't hold one. If the link leaks, delete the id file below: the next send makes a new gist.
- **What it carries:** the lane counts (in progress, late, waiting for the owner, queued, testing, needs
  a fix), the latest release and when, releases this week, the next release with its start, end and
  number of changes, whether the queue is held or blocked, and the heartbeat time.
- **One gist for every repository, one file each** (`<repo>.json`). The id lives outside the
  repository, in `~/.coordinator-status/gist-id` (or `$env:COORDINATOR_STATUS_GIST`), so a second
  project's watcher writes into the same gist and the widget finds it with no change. The first send
  creates the gist and passes its id to `-Notify`, for the owner to give to the widget.
- **Send on change, plus a heartbeat every 15 minutes.** A forecast that only drifts is no change.
  **Why:** a gist keeps every revision, so sending on every poll would write over a thousand a day; the
  heartbeat lets the widget tell a quiet watcher from a dead one.
- **Never let it hold up a poll:** `gh` runs in a thread job, and a failure is logged and retried after
  5 minutes. Without `gh` the phone status is off, and the log says so once.
- **The widget reads `https://api.github.com/gists/<id>`,** every file at once. Unauthenticated, that
  allows 60 reads an hour, so poll no more than every 15 minutes.

---

## 11 · Starting workers from a phone: Remote Control

```text
claude remote-control --spawn worktree --no-create-session-in-dir --permission-mode auto --capacity 6
```

- `--spawn worktree` gives every session started from the phone or claude.ai its own worktree, so it
  is a Feature Worker.
- **`--no-create-session-in-dir` is required.** Without it a session starts in the repository root,
  and that is a second Release Coordinator beside the watcher.
- **Capacity caps concurrent workers.** Each runs its own build tooling, and its daemons; size it to
  the machine's memory, not its cores.
- Wrap it in a launcher that restarts it after a network drop, with a back-off.
- **Check it from outside as well.** A launcher can't report its own death (§13). Have something that is
  already running, such as the watcher, check on every poll that the server is alive, log when it goes,
  and tell the owner. (Not yet built in the reference implementation.)
- **Stop it with Ctrl+C, never a kill** (§13).
- **It ships:** `${CLAUDE_SKILL_DIR}/../pipeline/scripts/start-remote-server.ps1` and
  `${CLAUDE_SKILL_DIR}/../pipeline/scripts/stop-services.ps1`, on with `watcher.remoteControl`.

---

## 12 · Setting it up, in order

**With the shipped pipeline:** use the `pipeline` skill. It looks at the project, shows the four files it would
write, and leaves releases, uploads, pre-releases and starting at sign-in off until the project turns them on.
Then do steps 8 to 10 below; it has a command for each.

**How far the shipped copy is proven.** It was generalised from the reference implementation, whose evidence is in
§1. **That evidence isn't the copy's own.** This is:

| Part | In the shipped form |
|---|---|
| Setup and uninstall; the launcher finding the scripts, and again after an update | Rehearsed on throwaway repositories (`tools/test-pipeline.ps1`) |
| Register, queue, plan; one branch, a batch, a failed batch in halves; a failed branch sent back, fixed and released with its first attempt; a conflict; the machine's own fault; a missing trailer; a minor release | The same rehearsal, with the real watcher, scripts and git, and **a stand-in for Claude that follows the runbook mechanically** |
| Two projects at once, the board, release locks, a settings change taken up by a running watcher, stopping one of the two | The same rehearsal; a card dragged with a real mouse in a browser |
| The pre-release lane, the fixer's start, telling an open session | The same rehearsal, with stand-ins for the build and Claude |
| Starting at sign-in | The task was registered, started, stopped, started again at once and removed, with one watcher each time. **It has not been through a real sign-in** |
| Device tests in three layers (§4): chosen from the changed files, every feature suite for a path with no rule; a run starved by the computer tried again without counting, and nobody sent back; a worker's run making way | The same rehearsal and tests, with **scripts in place of devices**. The reference implementation has run its own version of this on real ones |
| Levels, the suite's plan, trailers, version bump, Drive's tidy rules and upload check | Tests (`tools/test-pipeline-parts.ps1`). **No real Google account has been used with this copy** |
| **A real Claude following the `integrate` skill** | **Not yet.** The first batch in a project is that test: watch it, on something small |
| The watcher's sign-in token and the Remote Control server against the real service | **Not yet in this form** |
| macOS and Linux | **Not tested.** `worker` and `integrate` should run on PowerShell 7 there; the watcher is for Windows |

**With a pipeline of your own:**

1. **Write the role section in `CLAUDE.md`** (§2, §3).
2. **Write the runbook** as a project slash command (§4), and the suite (§5) with its rule list.
3. **`.gitignore`** the worktrees folder and a pipeline output folder outside `.claude/`, such as
   `.pipeline/` (logs, state, the lock, release copies, temporary report worktrees).
4. **`.worktreeinclude`** the git-ignored files a worker needs to build: local machine settings and
   local secrets. Never personal data or build outputs.
5. **Commit all of it to `main` and push.** Workers read `CLAUDE.md` from committed `main`.
6. Write the queue and dequeue scripts (§3, §4), the version bump, the worktree-removal helper and the
   watcher (§6).
7. **Rehearse it without Claude** (below). Then run the watcher once by hand (`-Once`) with one real
   branch queued.
8. Store the `setup-token` token encrypted (§9).
9. Register the watcher and the Remote Control launcher as login tasks. Write the stop script
   first (§6, §13).
10. Queue a docs-only branch and a branch with a planted failing test. Confirm the first merges with
    no release and the second is reverted with a report.
11. Add batching (§7), outcome reports (§8) and the board (§10) when they earn their place. Rehearse
    each before it goes live.

### Rehearse the pipeline without Claude

Run the watcher's `-Once` in a throwaway repository with its own bare origin, fake session files, and
a stand-in `claude` script that does real git merges (this repository's `tools/test-pipeline.ps1` is one to copy). It covers holding, batching, a split, urgency
and docs in under a minute, for no tokens.

- **Why:** it caught the watcher logging the wrong reason for a decision.
- **Seed the run-time file with realistic releases.** The stand-in's runs take no time, so C falls to
  nearly zero and holding switches itself off.
- **Rehearse the empty queue too.** **Why:** every rehearsal had something queued, so a bug that failed
  each idle poll went live.
- **It proves the plumbing, not the judgement.** Conflict resolution and failure reports still need
  real runs.

### Change the pipeline while it's live

The watcher runs from the same checkout it integrates in, so an edit there can stop the queue (§13).
**An edit to the watcher's own script does nothing until it restarts:** it keeps running the version it
started with.

1. **Prepare and rehearse on copies,** outside the checkout.
2. **Stop the watcher only while it is idle:** take the integration lock first (§6).
3. **Require a clean checkout, level with `origin/main`.**
4. **Three-way merge the edits into what is there now** (`git merge-file`), and stop on a conflict.
   **Why:** a release may have changed those files since the copies were taken, and copying over them
   would undo it.
5. Parse every script and run the tests.
6. Commit by explicit path, and push.
7. **Restart the watcher in a `finally`,** so a failed step can't leave it stopped. Read its log once it
   has had time for a full poll (about 80 seconds, with a 60-second poll).
   - **Wait until the old process has exited** before starting the new one. **Why:** started too soon,
     the new one died at once, twice, with "No process is on the other end of the pipe" from git. A
     second start worked.
   - **Stopping its scheduled task can leave the old process running** (§13), for seconds or for good. Look for the process, not
     the task. **Why:** a start straight after the stop left no watcher at all, and only a second one did.
   - **Then confirm that one new process runs.** A start that says nothing proves nothing.
   - Restart only between runs: the integration lock free, nothing building.

**A merge can change the watcher too.** It reads its script only when it starts, so after a release that changed
it, restart it the same way, between runs. Until then the fix is merged and not running.

**The shipped copy** starts itself again when its settings or the plugin change, only between runs, so steps 2
and 7 and the restart after a merge are for a pipeline of your own.

**In the reference implementation:** `CLAUDE.md` ("Your role: check this first"), `.claude/commands/integrate.md`,
`.claude/watch-releases.ps1`, `.claude/start-remote-server.ps1`, `.claude/stop-services.ps1`,
`.claude/install-autostart.ps1`, `.claude/board/index.html`, `.worktreeinclude`, `.gitignore`, and in
`.claude/scripts/`: `integration-suite.ps1`, `bump-version.ps1`, `remove-worktree.ps1`, `work.ps1`,
`dequeue.ps1`, `release-plan.ps1`, `test-release-plan.ps1`, `release-level.ps1`,
`test-release-level.ps1` and `reap-worktrees.ps1`. The level table is in `docs/RELEASES.md`.

---

## 13 · Traps

Every one of these happened while building the reference implementation.

### Tests

- **A default test command can skip modules that no default task covers.** Name every module in the
  worker rules and in the suite.
- **A release-variant test run can fail where the debug run passes.** Run both centrally.
- **A test that spends API credit is gated on input files.** The suite and the watcher must refuse
  to run while such a file exists.

### The trunk

- **`git merge --ff-only origin/main` succeeds when the local trunk is ahead.** So a merge that a crashed run left there counts
  as "already merged", and the next push takes it out untested, with any commit of the owner's own. Refuse to start unless
  `git rev-list --count origin/main..main` is 0, after the fetch too. After a push that fails for any reason, take the commits and the tag off again, with a script: prose for a rare
  failure is never rehearsed.
- **A coordinator that crashes or hangs needs cleaning up after:** abort its merge, take off what it never pushed, and only that. Know
  its commits by their messages and the time it started. Give it a time limit.
- **A branch sent back twice has two layers of reverts.** The second failure also reverts the reapply (`Revert "Reapply "...`). Undo every
  revert that still holds, newest first, or the third attempt ships half the feature.
- **A run by hand holds no lock** between its commands. The watcher looks for its log folder too, once it has the lock, and so does a
  second run by hand. It's over when it says so in that folder, not when the folder is quiet: tests can wait an hour without a word.

### Worktrees and roles

- **`git worktree remove` deletes ignored files without a word,** a worker's `.env` too. Look with `git status --ignored` first, and keep
  the worktree if anything can't be made again. A copied `.env` counts as made again only while it's the same as the original.
- **`.worktreeinclude` applies only to worktrees Claude Code creates,** not to a plain
  `git worktree add`. A script that makes one (the fixer) copies those files itself.
- **Workers read `CLAUDE.md` from committed `main`.** Commit the pipeline before spawning any.
- **Remote Control without `--no-create-session-in-dir`** puts a session in the root: a second
  coordinator.
- **A fixer's new worktree can start from a stale local branch.** The failure report is pushed to
  origin, but `git worktree add <path> <branch>` checks out the local branch. One fixer found no
  report there and never started.
  - Fetch the branch, then `git merge --ff-only refs/remotes/origin/<branch>` in the worktree, whether
    it is new or already existed.
  - If it can't fast-forward, log that and leave the branch for the owner. Never reset it: it may hold
    work that was never pushed.
  - If the fetch fails, log that and stop. Otherwise the log blames a missing report.

### The shared root checkout

- **Never `git reset --hard`, `git clean` or `git checkout -- .`** in the coordinator. Someone may be
  editing tracked files in the root. Use `git reset --keep`, which refuses rather than destroys.
- **Commit by explicit path** (`git commit -- <files>`), never `-a`. A release commit once swept in
  someone's uncommitted edits.
- **The coordinator commits its own edits to `main` at once.** A dirty `main` deadlocks the pipeline:
  the watcher refuses to start an integration on it (§4, the preconditions), but takes the integration
  lock while it tries. The coordinator, seeing the lock held, waited for a run that could never start.
  **A held lock means "wants to run", not "is running":** check the run's log or the board before
  waiting on it.

### Headless runs

- **Headless `claude -p` is refused writes under `.claude/`**, first through Write and Edit, then
  through Bash too. One release's records had to be finished by hand because of it. Keep logs, state,
  the lock and release copies in a git-ignored folder outside it.
- **A PowerShell one-item array unwraps** into its single element. A one-ref queue became a
  hashtable, attempts never counted, and a refusal turned into a run every 20 seconds. Wrap every
  collection in `@()`.
- **An empty PowerShell result can arrive as one blank item.** Passed to a function it becomes `$null`,
  and piping `$null` runs the loop once, even inside `@()`. Every poll of an empty queue failed on it.
  Filter first: `$refs | Where-Object { $_ } | ForEach-Object { ... }`.
- **A command that prints nothing returns `$null`, and a method call on that ends the script.** Quote it
  first: `"$(<command>)".Trim()`. It crashed the smoke test (§5).
- **`.Count` and `.Length` exist on every PowerShell object.** A hashtable without a `Length` key still
  answers `$h.Length` with 1. Don't use either name for an optional key.
- **A command that prints one line returns a string,** so `(git ...)[0]` is its first character. Use
  `@(git ...)[0]`.
- **`$x = if (...) { @(...) } else { @() }` assigns `$null`** when the branch yields an empty array.
  `[array]::Reverse($x)` then threw on every poll, and the board stopped updating. Wrap the whole `if`:
  `[object[]]$x = @(if (...) { ... })`.
- **`pwsh -File script.ps1 -Branches "a,b"` passes one item, `a,b`,** even to a `[string[]]` parameter. In
  a test, the level the owner had set counted for one branch and was ignored for two. Split it in the
  script: `$Branches = @($Branches -split ',')`.
- **`[Math]::Min(3, 0.4)` is 0.** A whole-number first argument can pick the integer version, which
  rounds the other. Write `3.0`. It turned a replay of the estimates (§7) into a wrong result.

### Windows services

- **Windows Terminal ignores `-WindowStyle Hidden`** and opens a visible window. Launch login tasks
  through `conhost.exe --headless pwsh ...`.
- **`Stop-ScheduledTask` then ends only the console host,** and takes the script's console with it. The
  script may run on unseen, or die the next time it touches the console. A stop script once left a
  busy watcher running on purpose, then tidied up its task, and the watcher died at the end of that
  run. Stop the script first, and end the task only once its process is gone.

### Remote Control

- **Never kill `claude remote-control`.** It stays registered with Anthropic, and every new server
  for that folder fails with exit 69 ("already served") until its environment is deleted
  (`DELETE /v1/environments/bridge/<id>`).
- **Stop it with Ctrl+C.** On Windows, deliver it by attaching to its console from a helper process
  (`AttachConsole`, `GenerateConsoleCtrlEvent`); a second Ctrl+C if the first only asks to confirm.
- **The server can die with nothing in its log.** Once, the launcher went too, so no exit was logged and
  nothing restarted it. The scheduled task said "Ready", which means it is not running. Sessions the
  owner started from the phone sat offline, and a restart didn't bring them back: start those again. The
  cause isn't known.
- **Find a stale environment by elimination.** Desktop-app sessions report their own; the stale one
  is what remains. Never guess: deleting the wrong one cuts off live sessions.

### A shared or streamed workstation

- **Priorities, lowest first: builds, then test devices, then people's apps.** A build may use every
  core, but gives way. **Why:** a device test waits on a clock and a build doesn't. With a
  full build at the same priority, a game, and two projects' devices on the same few cores, a release
  test was starved and failed. Read the priority back from the
  processes that do the work: a build daemon may not have the one you asked for.
- **Size the test devices' cores from need and supply, each time one starts.** Need: the devices this job
  runs plus those already running, any project's, times what each really uses. Supply: the machine's
  logical CPUs, less the lowest-numbered ones, which always stay with people's apps.
- **Need more than supply?** Never squeeze more in quietly, and never move or stop another project's
  device to make room.
  - **A job of one device always starts.** It shares the devices' cores, and says it will be slow and why.
  - **A job of two is refused by default,** with the alternative: one after the other. An explicit switch,
    for a test that needs both at once, starts them anyway and borrows only the missing cores from
    people's share, still at low priority. Once the first has started, the second isn't refused.
  - **Three or more:** start fewer, and run the rest in turn.
- **Two devices at once only when the test is about two devices talking to each other.** Two OS versions
  can be tested one after the other.
- **More hardware comes last.** First measure who uses the CPU: leftover devices and equal priorities
  look like too few cores. If people also use the machine, a separate build machine beats more cores.
- Run the watcher at low priority; Claude, the build tooling and the test device inherit it. **That puts builds
  level with the device, so start a build that runs beside one a class lower** (`Idle` on Windows).
- Keep the CI test device headless and on its own port. Shut it down after each run. The platform skill's emulator scripts do this; pass
  `-OwnerPid` from a script outside Claude Code.
- **Set the builds' low priority once for the whole machine,** not per project. **It is only a floor:** on Windows it
  is the devices' own class, so the two tie, and a build beside a device needs the lower one. A build alone is as fast. **Why:** the
  project doing the building is often another one, and a test device kept to a few cores can't move away from it. The
  platform skill has the setting.
- Delay login tasks a minute, so the desktop and streaming settle first.
- **Experiments must not compete with the pipeline.** While CPU tests ran on the pipeline test
  device's cores, one release's device took almost 6 minutes to get going instead of about 1, and the
  next run's never booted in time. Run side experiments one at a time, at the lowest priority, and
  shut them down whenever the pipeline's device is running.
- **Workers' own test devices (§3) can starve it too.** With two of them running, a release's smoke test
  found system apps not responding and the app never launched. The retry passed. That is one case, and the
  CPU wasn't measured. Stop a finished worker's devices before a retry, and treat a starved device as
  infrastructure (exit 2), not a failed change.
- **So can another project.** Two projects that follow the same machine's rules keep their devices to the same cores, and
  neither knows of the other. Before a report says nothing else was running, look at the whole machine: its other projects'
  builds and devices, at the time of the failure, not the pipeline's own. One coordinator's report said the machine was
  otherwise idle, while another project's devices and then its full build ran through both failures.

---
name: integrate
description: The Release Coordinator's runbook, for a project set up with the pipeline skill. Integrates one batch of queued commits (ready/* tags) into the trunk, tests them together, then releases them as one version or sends back the one that failed. The release watcher runs it headless; run it by hand from the main checkout when the person says "integrate", "integrate the queue" or "merge what's queued". Do NOT use in a project without .claude/pipeline.json, in a worktree, or to merge an ordinary pull request.
argument-hint: "[<branch>@<sha> ...]"
---

# The Release Coordinator's runbook

You are the **Release Coordinator**. Process **exactly one batch** of queued branches, then stop. The watcher chooses the
batch and when to start it, and calls you again if more are waiting. You usually run headless with nobody watching, so
follow these steps literally, fail loudly, and never improvise around a guard.

**The batch:** what you were given with this runbook: $ARGUMENTS

Each item is `<branch>@<full sha>`, in the order to merge. Take these branches and no others, even if more are queued. With
no batch given, someone ran this by hand: the batch is the oldest queued branch alone (step 1).

Run every command from the main checkout with the Bash tool. `PIPE` below is
`pwsh -NoProfile -File .claude/pipeline.ps1`. `REMOTE` and `TRUNK` are what step 0 prints. Keep these values as you go: `TS`,
`LOGS`, `BATCH_BASE`, `MERGED` (the branches merged in this run), and for each branch `BRANCH`, `READY_SHA`, `PRE_MERGE`,
`REAPPLIED` (a list), `MERGE_SHA`.

**Push nothing to the trunk until the checks have passed on the whole batch** (step 5 for a batch of one is the only
exception). That's what lets a failed batch be undone without a trace.

**Never `git reset --hard`, `git checkout -- .` or `git clean`.** The main checkout is shared: someone may start editing
tracked files while you run. Roll back with `git reset --keep`, which refuses rather than destroy their edits. If it
refuses, stop with outcome `infra` and name the files in the detail.

**Never write under `.claude/`.** Claude Code refuses those writes in a headless run, even through Bash. Everything you write
goes under `.pipeline/`, which git ignores. **Commit only by explicit path** (`git commit -- <files>`), never `-a`: someone
else's uncommitted edits may be in this checkout.

Append **one line per branch in the batch** to `.pipeline/logs/integration-history.md`:
`<UTC time> | <branch> | <outcome> | <detail>`, the time as `YYYY-MM-DD HH:MM:SSZ`. Outcomes: `released vX.Y.Z`,
`merged (no release)`, `reverted`, `rejected (conflict)`, `split`, `infra`, `skipped`, `empty`. Use these words exactly: the
watcher reads each branch's outcome to tell its worker, start a fixer, or retry. If the run stops before it has a batch,
write one line with `-` as the branch. Make these lines the last thing you do, on every path, including the stops. Then, on every
path too, `touch "$LOGS/ENDED"`: a run by hand is known by its log folder, and the watcher waits for one that hasn't ended.

## 0. Preconditions. Stop (outcome `skipped`) if any fails, and change nothing

```bash
PIPE="pwsh -NoProfile -File .claude/pipeline.ps1"
TS=$(date -u +%Y%m%dT%H%M%SZ); LOGS=.pipeline/logs/integrate-$TS; mkdir -p "$LOGS"
$PIPE preflight -Logs "$LOGS"      # must print "ready: ..., trunk TRUNK on REMOTE"; otherwise it says why not
```

It checks that this is the main checkout, on the trunk, with no change to a tracked file, that none of the project's guards is
tripped (a file that would start a paid test, for one), that the trunk has nothing the remote lacks, and that no other integration
is running. A run by hand can't hold the lock the watcher holds, so its log folder stands for it: make it before preflight, as above,
and never write into another run's.

Then sync, and ask again, since only now is it known what the remote has:

1. `git fetch REMOTE --prune --no-tags "+refs/heads/TRUNK:refs/remotes/REMOTE/TRUNK" "+refs/heads/ready/*:refs/remotes/REMOTE/ready/*" "+refs/tags/ready/*:refs/app-pipeline/ready/*"`
2. `git fetch REMOTE --no-tags "refs/tags/v*:refs/tags/v*"`, so a version tagged elsewhere isn't used again. Never with `--prune`:
   that deletes tags. `would clobber existing tag` means that one tag differs here: name it in your report and go on.
3. `git merge --ff-only REMOTE/TRUNK`. If that fails, the two have diverged: stop and say so.
4. `$PIPE preflight -Logs "$LOGS"` once more. **A local trunk that is ahead doesn't fail step 3, so this is what catches it:** a commit of someone's
   own, or a merge that a crashed run never tested. Never push those, and never drop them: stop. Never force-push the trunk.

## 1. Set up the batch

`BATCH_BASE=$(git rev-parse HEAD)`. With a batch given, check each item:
`git ls-remote REMOTE "refs/tags/ready/<branch>" "refs/heads/ready/<branch>"`. If no line has the item's commit, the worker
changed its mind: drop the item with outcome `skipped` and go on with the rest. Then do steps 2 and 3 for each, in order.

**By hand, with no batch given,** take the oldest:
`git for-each-ref --sort=committerdate --format='%(refname) %(objectname)' refs/remotes/REMOTE/ready/ refs/app-pipeline/ready/ | grep -E '/ready/[A-Za-z0-9][A-Za-z0-9._/+-]* [0-9a-f]+$' | head -1`.
The pattern leaves out names with characters that a command line would act on. Never take one of those, by hand either.
Nothing printed: outcome `empty`, and stop. Otherwise the first field ends in `/ready/<BRANCH>` (which may hold slashes) and
the second is `READY_SHA`.

## 2. Reapply an earlier revert of this branch, if there is one

First, for every branch: `PRE_MERGE=$(git rev-parse HEAD)`, the point to go back to if this one is rejected.

A merge that was reverted stays "merged" as far as git is concerned. Merging the fixed branch again would bring only the new
commits, and the rest would stay reverted. Look for this pipeline's earlier reverts of it:

`$PIPE reverts "$BRANCH" | tr -d '\r'` prints the ones that still hold, newest first; usually none. For each hash `R`, **in that order**, run
`git revert --no-edit $R` and add the new commit to `REAPPLIED`. If that revert conflicts, `git revert --abort` and treat it as a
conflict you can't resolve (step 3). A line that isn't a hash means the script failed: `git reset --keep "$BATCH_BASE"`, outcome `infra`,
and stop.

## 3. Merge

```bash
git merge --no-ff "$READY_SHA" -m "Integrate $BRANCH (ready ${READY_SHA:0:7})"
MERGE_SHA=$(git rev-parse HEAD)
```

Merge `READY_SHA`, the commit the worker tagged, never the branch tip, which may have moved since.

**Already in the trunk** ("Already up to date"): nothing to test or release. Dequeue it (step 5c), remove its worktree as in
step 6.2, outcome `merged (no release)` with detail "already in the trunk", and go on to the next.

**Conflicts.** Resolve them only when the intent of both sides is clear and both can be kept: adjacent edits, imports, list
entries both sides added, documents, and the version (keep the trunk's). Then `git add` the files and `git commit --no-edit`.

**Do not resolve, reject instead,** when a conflict touches a path the project protects (`protected` in
`.claude/pipeline.json`), a rule its `CLAUDE.md` calls an invariant, stored data and its migrations, signing or security, or
the pipeline's own settings; when more than five files conflict; or when you would have to rewrite logic from either side. To
reject:

1. Note the conflicted files (`git diff --name-only --diff-filter=U`), then `git merge --abort` and
   `git reset --keep "$PRE_MERGE"`. That only drops this branch's unpushed reapply commits. The branches merged before it stay.
2. Write the failure report (step 5b) with failed step `merge`, those files, and `Reverted: no`. If it conflicts with another
   branch of this batch rather than with what was there before, name that branch: the worker must rebase once it's in.
3. Dequeue it (step 5c). Outcome `rejected (conflict)`. Go on to the next.

**The lines a commit must have.** Once the merge is committed: `$PIPE trailers -From "$PRE_MERGE" -Ready "$READY_SHA"`. It
prints nothing when the change needs none. `ok`: go on. `owed`: go on, and say in your final report that a fuller check is
owed for this branch before a minor or major release. `missing` (exit 1): reject as above, with failed step `trailers` and the
line it printed. Never do that check yourself.

When every branch has been tried: if `MERGED` is empty, stop. Otherwise go to step 4.

## 4. Run the checks, once for the whole batch

**First the plan.** It's instant, and says whether this batch is a release:
`$PIPE suite -LogDir "$LOGS/suite" -Base "$BATCH_BASE" -PlanOnly`. `$LOGS/suite/PLAN.txt` has the checks and why, and
`$LOGS/suite/RELEASE.txt` says `yes` or `no`. `no` means the change doesn't reach the app, or the project hasn't turned
releases on.

- **`no`:** `$PIPE suite -LogDir "$LOGS/suite" -Base "$BATCH_BASE"; echo "exit=$?"`. No version, no level.
- **`yes`:** decide the level and write the version before testing, so what's tested is what ships:

  ```bash
  BRANCHES="<every branch in MERGED, comma-separated>"
  $PIPE level -Base "$BATCH_BASE" -Branches "$BRANCHES"       # first line: LEVEL; then the reasons. Keep both for the report
  read NAME CODE FILE < <($PIPE bump -Level "$LEVEL" | tr -d '\r')
  [ "$FILE" = "-" ] || git commit -m "Release v$NAME: $BRANCHES" -m "<the attribution line the project asks for>" -- "$FILE"
  $PIPE suite -LogDir "$LOGS/suite" -Base "$BATCH_BASE" -Release -Level "$LEVEL"; echo "exit=$?"
  ```

  `FILE` is `-` when the project keeps its version only in its tags: then there's nothing to commit. The commit is **local
  and unpushed**; every failure path below drops it.

It runs only the checks the change can affect, then the device tests this release needs. `$LOGS/suite/TESTS.txt` says which, why,
and what is not tested. The script chooses: never add one or leave one out. Run it in the background if your tool would time out, and wait for it to finish. Never pass `-Full` yourself.

- **exit 0:** step 6.
- **exit 1, and `MERGED` has one branch:** that change failed. If you committed a version, first drop it with
  `git reset --keep "$MERGE_SHA"`. Then step 5.
- **exit 1, and `MERGED` has several:** don't guess which one is at fault. Nothing has been pushed, so undo the batch with
  `git reset --keep "$BATCH_BASE"` and leave every ready tag in place. Give each branch in `MERGED` the outcome `split`, with
  the failed step and test as the detail. Stop. The watcher sends them again in halves, down to one, so the branches that pass
  still share a release.
- **exit 2, the machine's fault** (a device didn't start or got too little of the computer, a signing key is missing, a guard
  tripped): not the features' fault, so nothing is reverted and nobody is sent a report. Don't run it again yourself: the watcher
  does, and first waits for a calmer computer when that was the trouble.
  `git reset --keep "$BATCH_BASE"`, leave the ready tags so they're retried, outcome `infra` for each with
  `$LOGS/suite/FAILED.txt` as the detail. Stop.

## 5. When one branch fails: keep the trunk green

Step a is only for a batch of one whose checks failed. Steps b and c are also for a rejection in step 3.

**a. Revert.** `git revert -m 1 "$MERGE_SHA" --no-edit`. Then, newest first, revert each commit in `REAPPLIED`, so the trunk
returns to exactly what it was at `PRE_MERGE`: `git diff --stat "$PRE_MERGE" HEAD` must print nothing. Then
`$PIPE push -Base "$BATCH_BASE"; echo "exit=$?"`. On exit 1 or 2 nothing reached the remote: do what step 6.1 says for it, and skip b
and c. The branch is tried again.

**b. Write `INTEGRATION_FAILURE.md` on the feature branch,** never in the worker's own worktree: they may be using it. Use a
temporary detached one instead. Git allows that for a commit another worktree has checked out.

```bash
REPORT_WT=".pipeline/report-$TS-${READY_SHA:0:7}"
git worktree add --detach "$REPORT_WT" "$READY_SHA"
```

Write `$REPORT_WT/INTEGRATION_FAILURE.md`:

```markdown
# Integration failed

- **Branch:** <BRANCH>, ready commit <READY_SHA>
- **When:** <UTC time>
- **Failed step:** <the step in $LOGS/suite/FAILED.txt, or "merge" or "trailers">
- **Reverted:** yes, merge <MERGE_SHA> reverted by <sha> (or "no" for a rejected merge)
- **Full logs:** <absolute path of $LOGS> (on the build machine)

## What failed
<Your diagnosis, 2 to 5 bullets: which test or check, which file and line, the likely cause.>

## Failures and stack traces
<For each: its name, the message, the top of the trace, in fenced blocks.>

## Log tail
<The last 150 lines of the failing step's log, in a fenced block.>

## To queue again
Fix the cause on this branch, run the tests, `git rm INTEGRATION_FAILURE.md`, commit, and `work queue` (CLAUDE.md).
<If reverted: "Don't merge or rebase the trunk: the coordinator reapplies your earlier merge itself.">
```

Then commit and push it onto the branch, and remove the temporary worktree:

```bash
git -C "$REPORT_WT" add INTEGRATION_FAILURE.md
git -C "$REPORT_WT" commit -m "Integration failed: see INTEGRATION_FAILURE.md" -m "<the attribution line the project asks for>"
git -C "$REPORT_WT" push REMOTE "HEAD:refs/heads/$BRANCH"
git worktree remove "$REPORT_WT"
```

If the push is refused because the branch has moved on since, fetch it, `git -C "$REPORT_WT" rebase "REMOTE/$BRANCH"`, and
push again.

**c. Dequeue,** but only the commit you handled, in case the worker queued a newer one meanwhile:
`$PIPE dequeue "$BRANCH" "$READY_SHA"` (the full sha). If it says it left a different commit alone, that's new work for a
later run. Outcome `reverted` and stop, or `rejected (conflict)` and back to step 3.

## 6. On success: one release for the batch

1. **Push, then dequeue.** For a release, tag the tested commit and push it with the tag:

   ```bash
   git tag -a "v$NAME" -m "v$NAME ($LEVEL): integrates $BRANCHES. Passed: <the checks in PLAN.txt>, <the 'passed:' line of TESTS.txt>."
   $PIPE push -Base "$BATCH_BASE" -Tag "v$NAME"; echo "exit=$?"
   ```

   Otherwise the same command without `-Tag`, and no tag. **Never run `git push` for the trunk yourself:** the script also takes the
   commits and the tag off again when a push fails, for whatever reason, so the next run can't send them out untested.

   - **exit 0:** they're on the remote. Go on.
   - **exit 1:** they aren't, and the trunk and the tag are as they were. If the trunk moved, what you tested isn't what would ship.
     Leave the ready tags, outcome `infra` for each with the script's line as the detail, and stop: the next run starts from the new one.
   - **exit 2:** the same, but the trunk still has the commits, because undoing them wasn't safe. Say so in your report, with the line.
   - Never force, and never try the push again.

   Once pushed, dequeue each branch in `MERGED` (step 5c). For a release, then
   `$PIPE tests -Passed -LogDir "$LOGS/suite"`: it records a super-suite that passed, and does nothing for anything less.
2. **Remove each merged worktree and branch:** `$PIPE remove-worktree "$BRANCH"`. It leaves both alone while a live Claude
   session is open there, since removing a session's folder from under it breaks that session. It also leaves a worktree with a file
   git ignores that nobody can make again, such as a `.env` the worker changed, and it never forces. Put the line
   it prints in that branch's detail. Never remove a worktree any other way.
   - **Not a release? Stop here.** Outcome `merged (no release)`, with the checks (or "docs only") first in the detail.
3. **Keep the files:** `$PIPE artifacts "$NAME"` copies what the checks built. Never build them again: a second build isn't
   the one that was tested. Don't upload them either: the watcher does, when the project has uploads on.
4. Outcome `released v$NAME` for each branch in `MERGED`, with the level and the `passed:` line of `TESTS.txt` in the detail.
   Report the version, its level and the reasons, the branches, the files' paths, and:
   - **the device tests:** the `passed:`, `why:`, `NOT TESTED:` and `NO RULE` lines of `TESTS.txt`, as they are. **Say "super-suite" or "full
     journey" only when `passed:` says the super-suite.** Ask for a rule for each path the last one names.
   - **when all of it last passed:** what `$PIPE tests -Last` prints. Leave both out when there's no `TESTS.txt`.
   - **anything still owed** before people get it: what no check here covers, and each `owed` line from step 3.

   Stop.

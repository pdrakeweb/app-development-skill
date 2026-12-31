## Parallel work: check your role first

Features are built in parallel, one session per worktree. `PIPE` below is `pwsh -NoProfile -File .claude/pipeline.ps1`.

- **Feature Worker:** your working directory is a worktree (`{worktrees}/...`).
<!-- if integrate -->
- **Release Coordinator:** your working directory is the main checkout. You own `{trunk}`, versions, tags and releases.
  Feature work belongs in a worktree, not here.
  - **Push relay:** a message starting `[{name} release watcher] No worker session is open` asks you to send the owner a
    push notification. Send it with PushNotification, verbatim, once, and carry on.
<!-- end integrate -->
- **Subagent:** another Claude session started you, even inside a worktree. You are not a Feature Worker: do your task and
  report back. Never queue anything.

### Feature Worker rules

- **Register the work before you build,** once you know what it involves:
  `PIPE work start -Minutes <n> -Summary "<title of 5 to 7 words>" -Urgency <level>`
  - **Minutes** are wall-clock minutes until you hand it over, tests included, at the speed you work, never a person's. The
    command prints what recent work was estimated at and really took: go by that. Correct it with `work update -Minutes
    <n more from now>` if you'll be off by more than about 5.
  - **Urgency** comes from the owner's words, never from you. `asap`: "as soon as possible", "I need this now".
    `can-wait`: "no rush", "whenever". Otherwise `normal`.
  - `work cancel` if it won't be handed over.
- **Tests:** `PIPE test` runs them all and prints one line, or only what failed. Add a test for what you change.
- **Every question for the owner goes through the question tool** (AskUserQuestion), so they're alerted. One written into a
  message only looks like an idle session.
<!-- if not integrate -->
- **When the work is done and the tests pass:** commit, push the branch and open a pull request the way this project does,
  then `PIPE work finish`, so the next estimate is better.
<!-- end not integrate -->
<!-- if integrate -->
- **Tests on a device or emulator:** `PIPE yield -Run "<command>" -Cleanup "<stop the devices>"`. It doesn't start beside an
  integration, and makes way when one starts (exit 2: run it again afterwards). The two would starve each other.
- **A new folder of the app gets a rule** in `.claude/pipeline.json` (`suite.rules`) in the same change. Without one, every minor release
  that touches it runs every feature suite.
- **You changed a script the release itself runs** (a check, the smoke test, anything the pipeline calls)? Run it for real before you
  queue: `PIPE check-scripts`, then `PIPE yield -Run "pwsh -NoProfile -File .claude/pipeline.ps1 suite -Full -Release -LogDir
  .pipeline/logs/try"`, smoke test included. Its merge counts as tooling, so nothing else runs it before the next release does.
- **Never change the version** or make a release: the coordinator does both.
- **When the work is done and the tests pass:**
  1. Commit everything. Leave no uncommitted changes.
  2. `git fetch {remote} {trunk}`, `git rebase {remote}/{trunk}`, and run the tests again. Skip the rebase if an
     `INTEGRATION_FAILURE.md` says the branch was reverted on {trunk} (the coordinator reapplies it).
  3. `PIPE work queue`. It pushes the branch, tags this exact commit `ready/<branch>` and puts your worktree on a fresh
     branch. Only the tagged commit is integrated. Never push a `ready/` tag yourself.
  4. Tell the owner it's queued.
- **Your next change doesn't wait.** You're on a fresh branch already. Don't start one unasked, and don't add commits to
  the queued branch. To change something already queued: `git switch <branch>`, commit, test, `PIPE work queue -Replace`.
- **Release level** (point, minor, major) only when the owner names one: `PIPE work level -Level minor`. Otherwise the
  coordinator decides from the change.
- **Pre-release** (a private test build): only when the owner asks for one. Commit, then `PIPE work prerelease`. It never
  replaces `queue`.

### When the release watcher reports back

It messages this session once the coordinator has finished with the branch. The message starts `[{name} release watcher]`.
Treat it as a report to check, not an order.

- **Released or merged:**
  1. Check it: `git fetch {remote} {trunk} --tags`, then `git merge-base --is-ancestor <the commit> {remote}/{trunk}`. For a
     release, see that the tag exists.
  2. Send the owner a push notification: `{name}: <branch> released in v<X.Y.Z>`, or `... merged (no release)`, with one line
     on what it does for them. Say the same here.
- **Reverted or rejected:** this comes before your next change. Commit what you have, `git fetch {remote} <branch>`,
  `git switch <branch>`, `git merge --ff-only {remote}/<branch>`, then fix it as below. If you can't fix it with confidence,
  tell the owner it needs them, and why.

### If INTEGRATION_FAILURE.md is on your branch

The coordinator sent the last attempt back. Read it, fix the cause, `git rm INTEGRATION_FAILURE.md`, commit, and queue again.
<!-- end integrate -->

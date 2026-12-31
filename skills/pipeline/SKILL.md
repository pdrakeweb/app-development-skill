---
name: pipeline
description: Sets up, checks, changes or removes the parallel-work pipeline in any git project on Windows - registered work, a queue of finished commits, a coordinator that tests them together and releases them, a release watcher, and a live dashboard. Use when the person says "set up the pipeline here", "set up the release watcher", "start or stop the watcher", "open the dashboard", "turn on releases", "what's queued", or "take the pipeline out". Ships the scripts; a project keeps one settings file and one launcher. Do NOT use for continuous integration on a server (GitHub Actions and the like), or in a project that has a pipeline of its own.
argument-hint: "[setup | status | start | stop | uninstall]"
---

# The pipeline, in this project

One copy of the scripts, here in the plugin. A project has `.claude/pipeline.json` (its settings), `.claude/pipeline.ps1` (a
launcher that finds these scripts after every plugin update) and a block of rules in its `CLAUDE.md`. What the pipeline writes
goes in `.pipeline/`, which git ignores. Needs PowerShell 7 (`pwsh`) and git; the watcher needs Windows.

Asked for: $ARGUMENTS

With nothing asked: if `.claude/pipeline.json` is there, show the status; if not, start the setup.

## The parts, each useful without the next

| Part | What the project gets | What it can do on its own |
|---|---|---|
| `worker` | Register work with an estimate that learns; the tests in one line; worktree cleanup; sizing for the dispatch command | Nothing: it only notes things |
| `integrate` | `work queue`, and the integrate command: merge a batch, run the checks, send back what fails | Merges into the trunk and pushes it, when someone runs it |
| `watcher` | The watcher and the dashboard: batches the queue, starts the coordinator, tells the workers | The same, without anyone asking, while it runs |

Off in every part until the project turns it on: releases, uploads, pre-releases, and starting at sign-in.

## Setup

1. Work out which parts they want. If their words don't say, ask once, with the table's three as the options and `worker`
   recommended for a project where one person works on one thing at a time.
2. See what it would do. Call the script with `&` in a PowerShell tool, or `pwsh -NoProfile -File` in any other shell:
   `& "${CLAUDE_SKILL_DIR}/scripts/setup.ps1" -Project <folder> -Parts <parts>`. Add `-Test "<command>"` if it can't find the
   test command, or finds the wrong one.
3. Show them what it prints, in short: the four files, and what stays off. Make the change with `-Apply` once they agree. Their
   request to set it up is agreement when nothing in the preview would surprise them.
4. For `integrate` and up, fill in the checks with them (`references/settings.md`): which command tests what, which paths need
   it, which device tests a release needs, what makes it a minor or a major one, what must never be merged by a machine. A project with only a test command
   works too: it runs for every change that isn't a document.
5. Try the plan on real history before trusting it:
   `pwsh -NoProfile -File .claude/pipeline.ps1 suite -LogDir .pipeline/logs/try -Base <an old commit> -Head <a later one> -PlanOnly`.
6. Commit the four files to the trunk. The coordinator only runs on a clean main checkout.

**Before the watcher runs for the first time,** tell them plainly what it does: it starts Claude without anyone watching, with
the tools in `watcher.tools` allowed (shell, read and write), in this project's main checkout, and it pushes the trunk. A failed
branch with no open session gets an automatic fixer in its own worktree, twice at most (`watcher.fixers`, 0 for none). They
start it; you don't, unless they ask.

## Commands

`pwsh -NoProfile -File .claude/pipeline.ps1 <command>`; `help` lists them all.

| They say | Run |
|---|---|
| What's going on? | `status` (it prints the dashboard's address while the watcher runs) |
| Start the watcher | `watch` in a terminal that stays open, or `autostart -On -StartNow` for every sign-in |
| Stop it | `stop`. It waits for a running integration. Never end the process or its task by hand |
| Restart it | `stop`, then `autostart -On -StartNow`. That waits until the old one is gone, and says which process runs now |
| Start at sign-in, or don't | `autostart -On`, `autostart -Off`. `autostart` alone says what's registered |
| Release what's queued now | `work release-now` |
| Run every test on the next release | `work super`; `work super -Off` takes it back. `tests -Last` says when all of it last passed |
| Turn on releases | Set `release.enabled` to `true` in `.claude/pipeline.json`, on their word, and commit it. The watcher picks it up |
| Give the watcher a sign-in that lasts | `token`. **They run it,** in their own terminal: it opens a browser and asks for a paste. You never see, ask for or handle the token |
| Upload releases to Google Drive | `drive connect`, then `drive folders`. **They run both.** Then `drive.enabled` |
| Remove finished worktrees | Save the app's session list as JSON, then `reap-worktrees -SessionsFile <file>`; `-Remove` once the dry run looks right |

A change to `.claude/pipeline.json` or an update of the plugin takes effect by itself: the watcher starts again between runs.
It can't see an edit made in place to the scripts themselves: then `stop`, see in `status` that it isn't running, and start it.

## Two projects on one computer

Nothing to do. Each has its own lock, queue, state, sign-in task and dashboard port, named after the project's folder. They share
the watcher's sign-in token, and the computer: two test runs can overlap. `stop` and `autostart -Off` only ever touch the project
they're run in.

## Uninstall

`& "${CLAUDE_SKILL_DIR}/scripts/setup.ps1" -Project <folder> -Uninstall` shows it; `-Apply` does it. It stops the watcher, removes
the sign-in tasks, the launcher, the settings and the marked blocks. It keeps every branch, worktree, tag and release, and
`.pipeline/` unless you add `-RemoveState`. Anything still queued is named, because nothing will take it.

## When something is wrong

- **"Can't start: ..." on the dashboard:** the main checkout has uncommitted changes, is on another branch, or a guard is
  tripped. Fix that; the watcher goes on by itself.
- **"The last run got too little of this computer":** nothing is wrong with the change. It runs again by itself once the computer is
  calmer, or at once with `work release-now`. See what is using it: another project's build, devices left running, a game.
- **"N commits on main aren't on origin/main":** push them, or take them off. The watcher does neither with anyone's own commit.
  What a crashed run of its own left, it takes off itself (`REPAIR:` in `watcher.log`), and the branches stay queued.
- **"Someone integrates by hand":** a run by hand hasn't ended. One that was broken off counts for 10 more minutes, or until you make
  an empty `ENDED` file in the log folder it names.
- **A merged worktree is kept, "may be the only copy":** it has an ignored file that's nowhere else, or a copied one that was
  changed. Save it or delete it, then `remove-worktree <branch>`.
- **`NOT STARTED` or `NOT RUNNING` from `autostart`:** `stop`, then look in `watcher.log`, then start it again.
- **A branch stays queued and is left out:** its run ended twice without an answer. Read the newest `.pipeline/logs/claude-*.log`,
  then queue a new commit or delete its tag.
- **The dashboard doesn't answer:** `status` says whether the watcher runs. `watcher.log` says if another program has the port
  (`board.port` in `.pipeline/local.json`).
- **The launcher can't find the scripts:** the plugin was removed or is an old version. Install or update it.

Why each rule is there, and what goes wrong without it: `../app-development/references/parallel-development.md`.

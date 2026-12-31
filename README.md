# app-development — a Claude Code plugin

The platform-neutral process for building an app with Claude Code: a calibrated intake interview, a
spec, a plan you approve before any code is written, a design phase, **parallel Feature Workers feeding
one Release Coordinator**, an adversarial audit, agent-executable test scenarios, and a release.

It is the process spine that [`android-app-development`](https://github.com/pdrakeweb/android-app-development-skill)
builds on, split out so that other platforms can reuse it. It contains no toolchain, device or store
detail; a **platform skill** supplies those (`references/platform-skills.md`).

It is deliberately **opinionated**. Everything here is distilled from sessions that produced a working
build, a merged fix, or a documented finding. Where a rule seems oddly specific, it's because something
broke that way once.

## What's in it

| File | Covers |
|---|---|
| `SKILL.md` | Entry point: the phase table, the reference index, the house rules that hold on every platform |
| `references/user-calibration.md` | Establishing the person's experience level, then tuning vocabulary, explanation depth and how much to decide for them; building a persona; ELI5 explanations; council-backed recommendations; explain, propose, act |
| `references/intake-interview.md` | How to run the interview, the record that shows every question was asked, inferred or skipped, the calibration question, the platform-neutral questions, generated follow-ups, an optional persona interview |
| `references/design-phase.md` | Design tokens, mockups and the converge-on-one loop, contrast as a unit test, the three-seat council design review |
| `references/product-ux.md` | What a first pass gets wrong: wording, guided flows, navigation, hierarchy, waiting and failure, settings, two devices, visible privacy, and treating each remark as a class; with a 20-line self-review |
| `references/engagement.md` | Engagement from the research: effective rather than maximal use, what backfires, ground rules, a catalogue of gentle rewards with timings, features that aren't rewards, and how to choose and build them |
| `references/device-sync.md` | Sync without a server for a group's own devices: one encrypted append-only log per device, a group key, adding a device in person with a post-quantum hybrid, one authenticated session, layered transports, large items, testing, traps, and how far each part was proven |
| `references/ai-features.md` | Apps that generate content: who pays, the voice, the output contract, variety, what leaves the device, testing without spending much |
| `references/lifecycle.md` | The phases (0 through 7, with a 1b), each with an artifact and an exit gate, and a path for building a library |
| `references/testing-and-bugs.md` | The adversarial audit prompt, scoped parallel fix agents, test-plan discipline, bug-report triage, verifying the artifact rather than the exit code |
| `references/subagent-delegation.md` | Surface selection, research delegation, scoped fix agents, an invariant-anchored review brief, parallel-session integration |
| `references/parallel-development.md` | Parallel worktree sessions feeding one release coordinator through a `ready/*` queue: change-aware checks, a watcher, several changes per release, time estimates learned from past runs, outcome reports, a live board, Remote Control from a phone, and the traps. An option, not the default |
| `references/context-economy.md` | Cutting token use without losing information: `CLAUDE.md` as an index, deny rules for build output, filtering output, retrofitting an existing repository |
| `references/releasing.md` | Version single-sourcing, tag-triggered release builds, repo hygiene that only breaks on CI |
| `references/platform-skills.md` | What a platform skill supplies, how the two skills find each other, and what to do when there is none |
| `scripts/interview-check.sh` | Checks the interview record: every question asked, inferred or skipped with a reason, and the ones only the person can answer confirmed by them |
| `scripts/release-plan.ps1` | PowerShell 7 functions for a release queue: run-time estimates, go or hold, which release each branch lands in |
| `scripts/phone-status.ps1` | PowerShell 7 functions that send a states-only summary of the board to a secret gist, for a home-screen widget |

### The dispatch command

```
/app-development:dispatch <what you want, in your own words>
```

Hands a piece of work to its own Claude Code session, with the model and effort sized to the request, and
reports where it went. A question is answered on the spot instead. Something you want to talk over gets a
session that talks first. It needs no setup and no release pipeline; it uses what the project has.

- **The name in front is the plugin's.** Installed through another plugin that bundles these skills, it
  carries that plugin's name. A project's own `/dispatch` keeps working beside it.
- **Starting sessions needs the Claude desktop app.** Elsewhere it writes the brief for you to start.
- **The sizing script** (`skills/dispatch/scripts/dispatch-plan.ps1`) runs on Windows PowerShell 5.1 and on
  `pwsh`. On a Mac or Linux without PowerShell, Claude sizes by a table instead.
- **It isn't in the claude.ai zip,** which holds the `app-development` skill only.

### The pipeline

```
/app-development:pipeline setup
```

Several sessions finish work at once; one coordinator tests it together, releases it and sends back what fails. The
scripts run from the plugin. A project keeps a settings file, a launcher, and a block of rules in its `CLAUDE.md`.

- **In parts:** `worker` (register work, tests in one line), `integrate` (a queue, and a coordinator you run), `watcher`
  (runs the coordinator for you, with a live dashboard on `127.0.0.1`).
- **Setup shows what it will change first.** Releases, uploads, pre-releases and starting at sign-in stay off until the
  project turns them on. `/app-development:pipeline uninstall` takes it out again.
- **Needs** git and PowerShell 7; the watcher needs Windows and a signed-in Claude Code.
- **What has been tested, and what hasn't:** `parallel-development.md` §12.

## The process it runs

```
0 Interview  →  1 Spec  →  1b Design  →  2 Plan  →  3 Implement  →  4 Test scenarios
                                                          ↑              ↓
                                                          └── 5 Audit & fix ──→  6 Beta  →  7 Handoff
```

Phase 2's gate is the important one: **the plan is approved before any implementation code is
written.** Reordering a plan is cheap; reordering a codebase is not.

## Installing

**As a Claude Code plugin (recommended):**

```
/plugin marketplace add pdrakeweb/app-development-skill
/plugin install app-development@pdrakeweb-app
```

If you install `android-app-development` from its marketplace, Claude Code installs this plugin as its
dependency once `pdrakeweb-app` is a known marketplace (`/plugin marketplace add
pdrakeweb/app-development-skill`).

**As a Claude Desktop / claude.ai skill:** download `app-development.zip` from the
[latest release](../../releases/latest), then go to **Settings → Capabilities → Skills → Upload a
skill**. Upload `android-app-development.zip` the same way if you build Android apps: uploaded skills
have no dependency mechanism, so both are needed.

**From source:**

```bash
./build.sh                       # macOS / Linux / Git Bash
```

```powershell
.\build.ps1                      # Windows
.\deploy.ps1 -RestartClaude      # installs into Claude Desktop and restarts it
```

### Optional companion: the `council` skill

For decisions that are **expensive to reverse**, at novice and beginner levels, this skill researches
the choice and brings back a recommendation rather than a menu. The
[`council`](https://github.com/pdrakeweb/council-skill) skill backs that up with sub-agents that debate
in clean parallel contexts and return a verdict with a confidence level. It is optional: without it the
same research happens inline.

```
/plugin marketplace add pdrakeweb/council-skill
/plugin install council@pdrakeweb-council
```

## Validating the repo

```bash
bash tools/validate-repo.sh
```

Checks `SKILL.md` frontmatter against Anthropic's naming and description rules, version drift between
`SKILL.md` and `plugin.json`, JSON validity of the manifests, that the release-queue, dispatch and
pipeline scripts pass their tests, and docs integrity: every referenced file exists, every `§N` cross-reference resolves, code
fences balance, and every script the docs promise ships. CI runs the same script.

## Where this came from

`android-app-development` held both this process and the Android specifics until 2026-12-09.
`docs/SPLIT-PLAN.md` records what went where and why.

## Licence

Apache 2.0 — see [LICENSE](LICENSE).

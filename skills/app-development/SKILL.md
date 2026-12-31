---
name: app-development
version: 0.20.0
description: Guides running an app project end to end on any platform — a calibrated intake interview, a spec, a plan approved before any code, a design phase, UX and wording rules with a self-review, parallel Feature Workers feeding one Release Coordinator, an adversarial audit, an agent-executable test suite, and a release. A platform skill such as android-app-development supplies the toolchain, device and store specifics and builds on this one. Use when starting a new app, resuming or reviewing one, acting on feedback about screens, wording or navigation, calibrating how much to explain to the person, running several features at once with a coordinator that integrates, lands and releases them, delegating to subagents, auditing before release, or keeping context cost down. Do NOT use for a one-off coding question, or for platform API details; those belong to the platform skill and its documentation.
license: Apache-2.0
compatibility: A process skill; it needs no toolchain of its own. The interview check needs bash and awk (Git Bash on Windows). The bundled release-queue functions are PowerShell 7 (pwsh).
---

# App Development (Claude Code)

This skill encodes the workflow that has actually shipped working apps — not generic advice. It is
opinionated: every pattern here comes from a session that produced a working build, a merged fix, or
a documented finding.

It is the **platform-neutral process spine**: who you are talking to, what to ask, what to write down,
what must be approved before code, how to run several workers at once, how to audit and test, and how
to release. It deliberately contains no toolchain, device, store or API detail. That lives in a
**platform skill** that builds on this one (`references/platform-skills.md` says what a platform skill
supplies). The first is `android-app-development`. When a platform skill disagrees with something here
about its own platform, it wins; when it is silent, this skill's rule stands.

### The reference apps

The examples throughout are drawn from real shipped projects, generalized and renamed. Three recur:

| Name | What it is | Why it's cited |
|---|---|---|
| **`vitals-watch`** | Phone + watch health-alert app. All data on device, no account, no telemetry. | Safety-critical invariants, permissions on a watch, release-vs-debug builds, silent-failure discipline |
| **`field-assistant`** | Offline-capable tablet assistant routing between an on-device model and a cloud API. | The audit/fix loop at scale, LLM hardening, a named safety rule enforced by tests, multi-session integration |
| **`panel-remote`** | Phone/tablet remote control for networked equipment over a LAN. | Emulator networking limits, ARM-target verification, the rig model, resilience/fault-injection testing |

Where a lesson came from somewhere else, it's described rather than named.

## Start here: someone asked for an app

**When the request is "build me an app" — or anything that amounts to starting a new app — do not
scaffold, do not choose dependencies, and do not write code. Run the intake interview first**
(`references/intake-interview.md`), then follow the phases in `references/lifecycle.md`. If a platform
skill applies, load it too; it adds its own questions and fills in what each phase means on that platform.

**Building a library** whose repository already holds its design? Skip the interview: `lifecycle.md` has
a library path.

The interview opens by settling who you are talking to (inferred when you already know, asked on its own
when you don't), then works through broad-to-narrow questions in batches of 2–4 — fewer at novice levels
— plus closing questions asked every time and follow-ups generated from the answers. Every question in it
traces back to something that was built wrong, audited as a defect when it was actually a deliberate
decision, or discovered halfway through implementation when it should have been decided in the first ten
minutes.

**Every question leaves a row in the interview record: asked, inferred (from what) or skipped (why).** Infer
what you reliably know instead of asking it, but what the app is *not*, the worst it could do, what it must
never do and what is already decided need the person's own yes. A script checks the record before the spec is
written, because questions get lost most easily when the request arrives in pieces over a chat.

The phases, each with an artifact and an exit gate:

| Phase | Artifact | Gate |
|---|---|---|
| 0 · Interview | audience level (Q0) + the interview record, one row per question | answers played back and confirmed, `interview-check.sh` exits 0 |
| 1 · Spec | `docs/APP_SPEC.md` (+ `DECISIONS.md`, intent documents, ADRs, `CLAUDE.md`) | user has read and confirmed it, `interview-check.sh --docs` exits 0 |
| 1b · Design | `docs/DESIGN_SPEC.md`, `docs/DESIGN_TOKENS.md`, mockups, a named design of record, a UI elements catalogue | user has seen and confirmed the design |
| 2 · Plan | `docs/IMPLEMENTATION_PLAN.md` | **user approves before any code** |
| 3 · Implement | working code + updated docs | the platform's install-and-launch check exits 0, and a scenario covers the new path |
| 4 · Test scenarios | `tests/README.md` (the shared harness, written first) + scenario files an agent can run | every scenario run, **zero FAILs**, every BLOCKED naming its rig gap |
| 5 · Audit & fix | `audit/AUDIT_REPORT.md`, every finding marked Fixed / Accepted | no unresolved Critical/High, or each accepted in writing with a reason |
| 6 · Beta release | a signed (or otherwise distributable) build, published | essential scenarios run on real hardware — or BLOCKED, recorded as such |
| 7 · Handoff | `CLAUDE.md`, the run and debug docs, revisions log | a zero-context subagent builds and tests it with nothing left to guess |

Phases 3–5 loop; `lifecycle.md` states the exit condition and when to stop looping and escalate. For one
person driving several independent features on an always-on build machine, Phase 3 can run as parallel
worktree sessions feeding one release coordinator (`references/parallel-development.md`); most apps
should not. Phases 0–2 (including 1b) happen once; re-opening one later is a deliberate act that gets
written down, not a drift.

## When to use which reference

| Situation | Reference |
|---|---|
| **Any conversation with a human at all** — how much to explain, which words to use, how much to decide for them | `references/user-calibration.md` |
| Someone asked for a new app, or a rough idea needs turning into a spec | `references/intake-interview.md` |
| Writing the design specification, mocking up screens, choosing a palette, generating a theme, naming the UI elements, designing a screen change before coding it, or reviewing how the built app looks | `references/design-phase.md` |
| Building or changing any screen; wording, navigation, onboarding, settings, progress or sync messages; acting on the owner's feedback ("it feels clinical", "check the others"); **checking a screen before calling it done** | `references/product-ux.md` |
| Bringing people back or marking progress: rewards, celebrations, streaks, reminders, looking forward and back, and what the research says backfires | `references/engagement.md` |
| Several devices must share data with no server of their own: per-device encrypted logs, adding a device in person, an authenticated session, local, radio, file and shared-folder transports, large items | `references/device-sync.md` |
| The app generates content with a model: who pays, the prompt's voice, the output contract, variety, testing without spending much | `references/ai-features.md` |
| Running the end-to-end process; what artifact each phase produces and what "done" means; building a library | `references/lifecycle.md` |
| Auditing an app before release, fixing audit findings, processing a real-hardware bug report, writing a test plan, or deciding whether to believe a tool that reported success | `references/testing-and-bugs.md` |
| Setting up versioning, a tag-triggered release build, or CI that only breaks on the server | `references/releasing.md` |
| Delegating a large review or a research question to a subagent, or fanning out fixes across multiple files safely | `references/subagent-delegation.md` |
| Parallel sessions, several features at once, a release coordinator, an integration queue, or starting sessions with Remote Control from a phone — an option, not the default | `references/parallel-development.md` |
| Handing one piece of work to its own session, sized to the request, in any project | the plugin's `dispatch` skill; why it works that way: `references/parallel-development.md` §3a |
| Setting up, running or removing the release pipeline in a project (queue, coordinator, watcher, dashboard) | the plugin's `pipeline` skill; the runbook is its `integrate` skill; why: `references/parallel-development.md` |
| Writing or trimming `CLAUDE.md`, sessions that read too much before starting, build output flooding context, or cutting token use in an existing repository | `references/context-economy.md` |
| Writing a new platform skill, or finding out what this skill expects from one | `references/platform-skills.md` |

## House rules worth stating explicitly

House rules that apply to every project, on every platform:

- **Every question to the person goes through the built-in question tool. Always, in every phase.** That means `AskUserQuestion` in Claude Code, the decision card (`request_decision`) in a project thread, or whatever tappable question tool the session has. This covers the interview, confirmations, phase approvals, follow-ups and one-off clarifications. Never list questions in a message or leave one at the end of a reply. Give each question concrete options and a recommended default. When the answer must be typed (a device model, a domain, a list), still ask with the tool and include an option that says to type it. If the tool takes one question at a time, make one call per question, in batches of 2–4. Only when the session has no question tool at all, ask in plain text and say why. **One exception:** a release coordinator's question with a deadline, which a blocking tool can't time out (`parallel-development.md` §8).
- **A safety- or correctness-critical invariant, once established, gets checked by name in every subsequent audit prompt.** (Example from `field-assistant`: "emergency content renders verbatim, never through the LLM" appears in nearly every audit and fix-agent prompt for that app, worded identically each time.) If your app has an analogous non-negotiable rule, name it explicitly and repeat it verbatim across prompts rather than trusting it to be inferred.
- **A button, action, or field that does nothing with no explanation is treated as the worst failure mode**, worse than an error message. Every "why didn't this work" bug report in the corpus traces back to a silent no-op somewhere. Default to failing loudly.
- **A fix the app names is a control the app has.** An error that says "sign in again" or "set this device up again" with nothing to press is the same dead control, one level up, and reviews miss it because nothing is wrong, only absent. Before calling a milestone done, list what was designed and not built (`testing-and-bugs.md` §1).
- **A remark about one screen is about every screen like it.** Search for the pattern, fix every instance, and report what was left and why. Most repeat requests in the corpus were for something fixed in one place and left on its siblings (`product-ux.md` §1).
- **Fail closed, and never weaken a guard to make something compile.** Every guard in the corpus exists because the alternative failed *open* and silently. When a value can't be computed, say so — never return the safe-looking one.
- **A value computed from nothing is never displayed as a finding.** Empty states say they're empty. An empty first install is the cheapest possible test of this, and it has caught fabricated numbers twice.
- **Every implementation pass ends with a real build and a real test**, not "should work now." "After running all the fixes launch the build and perform a full functionality test of every feature" is a recurring, explicit instruction — say it every time rather than assuming it's implied. The platform skill's install-and-launch script makes the check deterministic instead of a claim.
- **When a fix needs a judgement rather than a correction, stop and ask.** Several numbers in these codebases look like implementation details and are actually domain judgements; guessing produces a plausible-looking app that is wrong in a way nobody notices for months.
- **An exit code is a claim; an artifact is evidence.** Tools report success while doing nothing — a package manager that returns 0 after installing nothing, a build piped through `tail` that reports tail's status, a nested comment that deletes every build task below it. After any step meant to *produce* something, assert on the thing: the package directory, the build output, the registered task, the `failures=` count (`testing-and-bugs.md` §6). And **a guard you have never seen fail is not yet a guard** — plant a violation, confirm a non-zero exit naming the file and line, then remove it.
- **Every silent failure that gets fixed gets a regression test.** A silent failure that regresses is invisible again.
- **Context is a budget every session and subagent pays again.** `CLAUDE.md` is an index with at most two mandatory documents, never a read-everything list; build output reaches the model as failures and a summary, with the full log one grep away; build intermediates are denied to the file tools. Set all three up when `CLAUDE.md` is first written, and never economise on the invariants, the safety document, or verification (`context-economy.md`).
- **Match the register to the person, and establish it before anything else.** Settle the audience level first, from what you reliably know or by asking (`user-calibration.md`), then tune every question, explanation and error message to the answer. At novice levels *ask fewer questions and decide more*, stating plainly what you picked — asking someone to choose a navigation library when they cannot evaluate the options is abdication, not consultation. Re-calibrate on what they actually send, not on how they described themselves: agreement carrying no content after a message that introduced two or more new terms is the signal to re-state and check, not to move on.
- **Build a working model of the person, then research harder the less they can check you.** The level from Q0 is scaffolding; keep refining it from what they say, skip, and repeat, and never show them the label. At novice levels explain ELI5 — no assumed background, which is not talking down — and for anything expensive to reverse, convene the **`council`** skill if installed rather than picking unilaterally, reporting decision / reason / honest cost / confidence / what would flip it. The inversion is deliberate: an expert can overrule a lazy recommendation, a novice will live with it for the life of the app.
- **Explain, propose, act — never hand someone a download page.** Anything a package manager can install, install: say what it buys them, name the tool, warn that a permission prompt is coming, then run it and verify. The only genuinely human steps left are approving prompts, elevation, a reboot, physical hardware, and anything spending their money or identity. The explanation compresses with the audience level; the warning that a prompt is coming never drops, and neither does stating what a destructive action costs (`user-calibration.md` §12).
- **A finding cites the page it came from.** An audit finding with a link to an official doc survives disagreement; one without gets argued about, or silently reverted by the next well-meaning agent.

## Deterministic checks

Prose instructions get skipped on turn forty. This skill ships three scripts; a platform skill ships the
rest (install-and-launch, toolchain preflight, artifact inspection):

| Script | Answers |
|---|---|
| `bash ${CLAUDE_SKILL_DIR}/scripts/interview-check.sh <record>` | Was every interview question asked, inferred from something, or skipped for a reason, and did the person confirm the ones only they can answer? With `--docs <project folder>`, are the Phase 1 documents there? (`intake-interview.md`) |
| `pwsh -NoProfile -File ${CLAUDE_SKILL_DIR}/scripts/release-plan.ps1` | PowerShell 7 functions for a release queue: how long will this run take, go or hold, and which release will each branch be in? (`parallel-development.md` §7) |
| `pwsh -NoProfile -File ${CLAUDE_SKILL_DIR}/scripts/phone-status.ps1` | PowerShell 7 functions for the owner's phone: what does the board look like in counts and versions only, and is it time to send that to the status gist? (`parallel-development.md` §10) |

## Working with a platform skill

If the project targets a platform that has a skill (`android-app-development` today), load it as well:
it supplies the questions this skill's interview leaves open, the pins and toolchain, the device and
test mechanics, the permission and distribution rules, and its own `references/` overlays of the same
names as this skill's (`lifecycle.md`, `testing-and-bugs.md`, …). Read this skill's file first, then the
platform's overlay. If no platform skill exists, follow this one alone and write down, in the spec, the
choices a platform skill would have made (`references/platform-skills.md` lists them).

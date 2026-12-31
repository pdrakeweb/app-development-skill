# Auditing, Testing, and Fixing Bugs

This is the highest-value part of the corpus. The pattern — exhaustive categorized audit, then N parallel subagents each scoped to a disjoint file list — is what let a single review pass turn into dozens of correct, non-conflicting fixes in one sitting.

This file is platform-neutral. Where a section needs platform detail (test harness commands, scenario formats, tool names, a platform's own defect classes), it says **the platform skill supplies** it; the platform skill's own `testing-and-bugs.md` carries the same section numbers, so `§N` here and there are the same topic.

**Contents**

1. [The adversarial audit prompt](#1-the-adversarial-audit-prompt) — defect classes, output format, severity
   - [1b. Borrowed vocabulary](#1b-borrowed-vocabulary-published-control-ids) — published control IDs
2. [Fixing findings](#2-fixing-findings--the-scoped-parallel-subagent-pattern) — scoped parallel subagents
   - [2b. The review artifact](#2b-the-review-artifact-itself--conventions-that-paid-off)
3. [Structured test plans](#3-structured-test-plans) — scenario discipline
   - [3a. Scripted journeys](#3a-scripted-journeys-launch-parameters-in-one-log-line-out)
   - [3b. Screenshot testing](#3b-screenshot-testing-catching-what-a-log-line-cannot)
   - [3c. One real-thing test beside every fake](#3c-keep-one-test-against-the-real-thing-beside-every-fake)
   - [3d. What the host can prove, and what needs a device](#3d-what-the-host-can-prove-and-what-needs-a-device)
   - [3e. Tests for wording and consistency](#3e-tests-for-wording-and-consistency)
   - [3f. A slow test is a finding](#3f-a-slow-test-is-a-finding)
4. [Real-hardware bug reports](#4-real-hardware-bug-reports)
5. [UI / adaptive-layout review](#5-uiadaptive-layout-review-screenshot-driven)
6. [Verify the artifact, not the exit code](#6-verify-the-artifact-not-the-exit-code) — tools that report success while doing nothing
7. [What's deliberately not in here](#whats-deliberately-not-in-here)

## 1. The adversarial audit prompt

Don't ask for "a code review." Ask for an adversarial audit against a named list of defect classes, with a mandated output format, and an explicit instruction not to skip files that look clean. The categories that recurred across every audit in the corpus (the platform skill adds its own spellings and its own extra classes):

- **Crash / panic paths** — unchecked nulls, unsafe casts without type checks, out-of-range access, unhandled exceptions in background tasks, fire-and-forget work swallowing crashes, state observers firing after their owner's lifecycle ended, concurrent modification.
- **Hang risks (unresponsive UI)** — blocking I/O or database queries on the UI thread, synchronous persistence writes, long computation without yielding.
- **Memory leaks** — long-lived objects (singletons, view models) holding a context or screen, unregistered listeners and receivers, handlers or callbacks holding a screen, unreleased bitmaps, background scopes outliving their owner.
- **Lifecycle violations** — UI transactions after state was saved, view models holding view references, streams collected outside a lifecycle scope.
- **Architecture anti-patterns** — business logic in the UI layer, God classes (>500 lines), missing loading/error/success states, hardcoded user-facing strings.
- **Security** — secrets logged or hardcoded, cleartext traffic, exported entry points without permission checks, embedded web content running script on untrusted URLs, injectable queries (full-text-search match expressions are a common blind spot).
- **Broken functionality** — dead feature flags, race conditions on shared mutable state, infinite retry loops, silently-dropped network errors, missing null checks on backend fields that are sometimes omitted.
- **Dead controls, especially permission-shaped ones** — a control that is hidden, disabled without explanation, or visibly live but does nothing. Denial is the most common way one appears: the control looks fine and the permission behind it is gone. Check every enhancing permission against the platform skill's degradation contract, and check that an inline retry branches on permanent denial rather than calling the request API into a prompt that will never appear. A permission classified essential purely for coding convenience is itself a finding, as is any request that fires at app startup instead of from the feature that needs it.
- **Platform API misuse** — deprecated APIs, missing runtime permission requests (declaring a dangerous permission in the manifest or equivalent is not enough), missing notification channels or their equivalents, wrong use of the platform's entry-point and launch flags.
- **Build/dependency issues** — version conflicts, missing shrinker keep rules for reflection/serialization, debug code leaking into release, wrong minimum-OS-version assumptions.
- **Platform-currency breakage** — the behaviours of the current target OS release (listed in the platform skill's currency reference), which produce defects that look like ordinary bugs: a back handler that is never called (so an unsaved-work guard is silently gone), content drawing under the system bars because insets aren't handled, a portrait-locked layout handed a landscape tablet window. A guard that fails open and silently is this corpus's defining failure mode: grade it **High**.
- **A named fix with nothing behind it** — for every fix, action or next step the app or library names to the person ("sign in again", "set this device up again", "scan this code"): where is the code that performs it, and where is the control? Reviews and simulations do not flag this, because nothing is wrong; something is absent. A library's error type offered a fix for two milestones before any code could perform it. List what was designed and not built, on purpose.
- **Actions that cancel themselves** — work started in a screen's own task scope is cancelled when that screen leaves. Ask of every button: can this action make its own screen or form go away, or replace the object the screen is keyed on? If so it belongs to the activity-level or view-model-level scope. Found twice in one app, both times only when the real button was pressed; tests that drove the app through debug commands passed.
- **Secret fields and restores** — every secret-entry field: can a password manager generate, save and fill it? What happens when the app is restored onto a new device? (The platform skill's permissions-and-storage reference.)

Mandate a structured output — either a written report (`audit/AUDIT_REPORT.md`, with Critical/High/Medium/Low counts and one entry per finding: severity, file:line, category, description, reproduction, fix) or, for a more surgical per-tree audit, inline findings in a strict repeating block format:

```
---
SEVERITY: Critical|High|Medium|Low
TITLE: short title
FILE: relative/path/to/file:lineNumber
CATEGORY: Crash|Hang|Memory leak|Lifecycle|Architecture|Security|Broken functionality|API misuse|Build
DESCRIPTION: precise explanation and how it manifests/is exploited
REPRODUCTION: how to trigger
FIX: specific fix with code snippet
---
```
...followed by a final `FILES REVIEWED:` list. Explicitly forbid the agent from summarizing code back to you — findings only, in the exact format, or the output balloons and becomes hard to fan out into fix-agents.

**If the app has a named safety/correctness invariant** (see SKILL.md), restate it in the audit prompt verbatim and make it a first-class thing every audit checks — e.g. "is the snippet text rendered EXACTLY, not through any transform that could alter it? Flag any markdown/transform applied to emergency text as Critical."

**Severity calibration that held up across projects:** Critical = crash, security/key leak, or a safety-invariant bypass. High = hang (an unresponsive-app report), broken core feature, swallowed errors, resource leak causing failure. Medium = memory leak, anti-pattern. Low = style, dead code, hardcoded strings.

**Cite the source for every finding.** A finding carrying a link to the official page it came from survives a disagreement; one without it gets argued about, or silently reverted by the next well-meaning agent six weeks later. Add a `REFERENCE:` line to the block format above. This costs one URL per finding and is the cheapest credibility this process has.

## 1b. Borrowed vocabulary: published control IDs

The house rule is that a named invariant gets repeated **verbatim** across prompts so it can't drift. That pattern already exists, industry-wide, with stable identifiers — use them instead of inventing free-form finding names that vary between sessions.

- **A published security framework with stable control IDs and a checklist that maps each control to test cases**, for security findings. The platform skill names the framework for its platform and which version of it is current — including whether older documents cite verification levels that the current version dropped.
- **The platform's published app-quality guidelines**, for everything else, where each requirement has a unique ID intended for team communication. Failing them can be a documented cause of store submission rejection — so these are release-gating, not stylistic.

Why bother: a control ID means the same thing in every session, to every subagent, forever. "the storage thing we flagged" does not. For an app holding health, financial, or identifying data (intake Q7), run the audit **with the framework's checklist open** and cite control IDs in the report.

## 2. Fixing findings — the scoped-parallel-subagent pattern

Once you have a finding list, don't fix everything in one linear pass. Partition findings by file/module and dispatch one subagent per partition, each with:

1. **A hard file-scope boundary, stated twice** — once as "Only edit these files" and once as "Do NOT touch [other modules/files], another agent owns them." Repetition isn't redundant here; it's the thing that keeps two agents from racing on the same file.
2. **The exact finding, by ID, file, and line number**, with a specific description of the fix — not "fix the memory leak in X," but the precise restructuring (see example below). The audit report already has this; copy it forward rather than re-deriving it.
3. **"Read the file fully before editing," "apply fixes precisely and minimally, preserving behavior/comments/style."** This keeps a fix-agent from opportunistically refactoring things nobody asked it to touch.
4. **The safety invariant restated**, if the module touches it at all — e.g. "don't weaken any emergency path."
5. **"Report which findings you fixed and any cross-file impact — do not edit outside your file list."** Cross-file impact gets surfaced to you, the coordinating session, rather than acted on unilaterally by a subagent that only has partial context.

The platform skill's `testing-and-bugs.md` §2 carries a worked example of the level of specificity that makes this work, condensed from an actual fix-agent dispatch (a lock released on only some of its paths).

That level of detail — the exact function, the exact bug mechanism, the exact fix shape, and an explicit list of paths to verify — is what lets a subagent get concurrency-critical code right on the first pass without back-and-forth.

After all fix-agents finish: grep for references to anything any agent deleted, confirm no dangling references, and do a final integration build.

## 2b. The review artifact itself — conventions that paid off

The audit/review document is long-lived, not a throwaway. Two conventions from the corpus make it
worth keeping:

- **Mark each finding's status in place as it's resolved** — `✅ Fixed`, `⚠️ Partially fixed`
  (with what remains), or left plain when open. A review where every finding still reads as open
  is one nobody can act on six weeks later, and re-auditing to find out is the expensive path.
- **Include a "what's already done well, so it isn't 'fixed' away later" section.** This is the
  part of a review document most often skipped, and the one that stops the same false positive
  being re-filed every audit. Deliberate decisions that
  look like defects — a baked-in credential in a personal build, a hand-rolled parser that exists
  because the library version was wrong, manual entry kept on purpose because it trains a model —
  get "corrected" by the next well-meaning agent unless the review says explicitly that they are
  intended. Every recurring false-positive finding in this corpus traces back to a missing entry
  in this section.

## 3. Structured test plans

**First, check whether the platform skill has a machine-parseable scenario format** for feature-behaviour scenarios — one that is CI-reportable and runnable by an agent — and use it by default. The platform skill also lists what that format cannot express (permission grant/deny states, fault injection against an external peer, real-network rig work, target-architecture and artifact-shape checks, toolchain and build-config guards, soak tests); those stay as numbered Markdown scenarios. **A deny-everything scenario is required for any app declaring a runtime permission**, covering all three not-granted states — never-asked, denied-once, permanently-denied — because the gap between the first and the third is where an inline retry becomes a dead control.

Both formats feed the same gate: every scenario ends PASS, FAIL, or BLOCKED.

For a device-testing pass that needs to be reproducible by someone else (or by a future subagent),
write it as numbered, independently-runnable files. **The scenario block is defined once, in
`lifecycle.md` Phase 4 — use it verbatim.** It carries a `BLOCKED if` line that this phase's exit
gate and the rig doctrine both depend on; a scenario written without one cannot record the state the
gate asks for.

Practical notes pulled from a working test plan:
- Export the tool paths once at the top of the harness so every step is copy-pasteable without re-deriving paths.
- Distinguish "FAIL" from "BLOCKED" (e.g. a step needing hardware that isn't present) — don't let environment gaps masquerade as app defects.
- A no-crash check is its own explicit test, not an assumption. **Run the platform skill's install-and-launch check rather than re-deriving the sequence by hand** — it exits non-zero on each distinct failure, and `lifecycle.md` Phase 3 describes what it does. Two things worth knowing before hand-rolling any substitute: the crash log may be system-wide, so an unscoped read fails good builds on someone else's crash, and it must be cleared *before* launch or a previous run's crash reads as this one's.
- **Deriving tap coordinates from a UI dump is the most fragile part of this harness.** Before writing one, look for a platform tool or device-control server that resolves a control by its label; the platform skill ranks the options.
- For emulator work broadly, the recurring instruction is to standardize on one emulator profile across projects rather than reconfiguring per-app, and to make *launch the build on it and perform a full functionality test of every feature and function* the closing step of every implementation pass.

## 3a. Scripted journeys: launch parameters in, one log line out

For a library's sample app, or a feature that is mostly network and state, give the debug build
two things: every setting readable from launch parameters, and one content-free result line in the log
(`RESULT Answer by=remote tookMs=412`: ids, types and timings, never user content). A script
then launches the app per scenario, waits for the line and asserts on it. No layout, no
flakiness.

- A scenario sets its own starting state. One journey's leftover download changed another's result.
- To tap, find the control by its text in a UI dump, not by coordinates.
- **Press the real control at least once per flow.** A journey that drives setup through launch
  parameters never runs the button's code path. Two bugs (above, "actions that cancel themselves")
  lived behind buttons the journey did not press.
- **A control moved or renamed breaks every journey step that taps it,** and with it every later release
  that runs the journey. Update the script in the same change. Ask of every UI change: does a journey
  step tap what I moved or renamed?
- **A page added at the start of a flow breaks every journey that walked the old flow.** Update the
  script in the same change, and have it **tap past the new page only if it is there**: an upgrade check
  sets up its data on the previous release, which doesn't have the page. Wait until either the new
  page's button or the flow's own first page is up, tap the button only if it is the new page, and fail
  after a timeout with a message naming both. Unit-test the script for both cases and for the failure
  message. In the reference implementation, missing this cost two rejected integrations.
- **A UI dump sees only the top window.** With a system sheet over the app, every check on the
  app's text fails although the app is right; the keyboard's suggestion strip and autofill
  dropdowns are never in it. Take a screenshot before concluding, and dismiss a sheet before
  asserting.
- **Do not find "the content" by subtracting known labels** from the screen text. Adding one
  button failed six checks against correct data. Mark content with something the app controls.
- **Assert what stays true.** An app that syncs on foreground made "not synced yet" false two
  seconds after launch. Use a longer wait for network storage than for local, and a longer one
  for the first step after an install than between warm steps.
- **Wait for progress, not for a time.** A fixed limit measures the machine as much as the app: beside another project's
  build, one two-device journey took up to seven times as long, two checks failed, and a good feature was reverted.
  - A wait's seconds count only while nothing on the screen changes and the device has CPU to work with.
  - **Measure that on the computer too.** A device that gets no turn on the host sees its processors as its own and slow:
    its own pressure figure said 24% while the computer was 97% busy.
  - Every limit needs this, not only the waits for a page: booting, one device command, reading the screen while an app
    opens. In the reference implementation each of those ended a run on its own.
  - One upper limit ends any wait, or a page that never settles is waited on for ever. Test that case: the first version of
    this rule in the reference implementation got it wrong.
  - The run ends when nothing has happened for some minutes. Its overall limit is only a backstop.
  - Report the waits that outlasted their usual limit. A busy machine does that, and so does an app that got slow.
- **Read a screen once what it should show is there,** never after a fixed sleep. That journey pressed the recent-apps key,
  slept, and read the app's own page, still in front. It reported private content in the recent-apps list, which was never
  there.
- **A second try starts from wherever the first one stopped.** If the first switched a lock on and then failed, the second
  opens a locked app. Each check first puts back what it changes, or its second try can only fail.
- **Look at a switch before tapping it, and again after.** A slow device loses taps. And a second try that taps blindly
  switches back off what the first one switched on.
- **What the system's "not responding" box covers isn't gone.** Wait until the box is away before reading the page. A PIN
  prompt with half the PIN in it was taken for closed. And don't press Home on that box: Android then closes the app.
- **A check that proved nothing fails.** Give every check a guard that says so when it couldn't see
  what it is about. One audit of a two-device journey found, by reading alone:
  - A check compared against a hard-coded progress label ("1 of 25"), so it stopped proving anything
    once the count changed.
  - "Refused in words" passed on any page with more than four labels, so a button that did nothing
    passed too.
  - An upgrade comparison skipped any label missing afterwards, so a page that came back empty counted
    as "nothing lost".
  - Files were searched for words they never carried, and the docs listed a check the script never
    performed.
- **Before asserting that something is absent on the other device, wait for proof that it would have
  arrived.** Write a marker after it on the first device and wait for the marker on the second. A
  "hidden on the other device" check that runs before the data could arrive passes whatever the app does.
- **Test the checks themselves on scripted fake devices.** A fake that plays back screens is enough:
  each strengthened check should pass on the right behaviour and fail on the escape it used to allow.
  Run these with the unit tests on every change to the harness (`parallel-development.md` §5): the
  journey itself runs too rarely to be the first place a harness mistake shows.
- **Stop when the script leaves the screen it was working on.** Before each tap, see that it's still the screen the step is
  about. **Why:** a script that taps on elsewhere changes settings nobody asked for, and fails far from the cause.
- **After an update, a value that is gone is a failure.** Compare label by label. The one exception: a label the new version
  renamed, when the same number stands under the new name. List those renames, so that nobody has to guess.
- **A page that finished loading and says something else is the app's failure, on a busy computer too.** Only what never
  finished loading may be put down to the computer.
- **Start from a saved, set-up state,** and build it from nothing once a month. Setting two devices up through the app's own
  screens can take longer than the test. **Why monthly:** a saved state never tests the first run, and grows older than any
  real user's.
- **The script prints its own totals and exits non-zero on any failure.** Report those numbers;
  a count given from memory was wrong by two. Commit the output beside the scenario.
- **Rewrite a journey script rather than patch it with layers of `sed`**, and read `git diff`
  before committing any scripted edit: one range delete removed a neighbouring line.

The platform skill supplies the command-level mechanics: how to launch with parameters, pin a
device, simulate offline, simulate a restored database, and the traps in each.

## 3b. Screenshot testing: catching what a log line cannot

The house rule that *a value computed from nothing is never displayed as a finding* is a **visual** invariant, and a command-driven harness can only check it indirectly by grepping a UI dump for a string. Golden-image screenshot tests check it directly, and catch the regression the moment it appears.

**For a headless agent session with no display, prefer a host-side renderer that gives a pixel diff without a device** — no flakiness and no device contention. The platform skill names the tools and the record/verify commands, and the on-device alternative for when you need true system chrome.

Highest-value screens to pin, in order: **every empty/first-run state** (the rule above), the alert/status ladder if colour carries meaning (`DESIGN_TOKENS.md`), and each error state. These are precisely the screens that are hard to reach by hand and easy to break silently.

## 3c. Keep one test against the real thing beside every fake

Three fakes passed in one project where the real thing did not: a fake model file (the real one
verified, then failed to load, because the runtime reads the format from the file extension); a
hand-written streaming server that never streamed (Node's `req.on("close")` fires when the request
body ends; use `res.on("close")`); and a real reasoning model that stayed silent for up to two
minutes, a shape no fake had.

- Every integration point gets an opt-in test against the real service, skipped unless configured.
- One token does not prove streaming. Require several chunks.
- `curl` a fake before blaming the code under test.
- Secrets for those tests live in a git-ignored `.env`, loaded into the test process only, with a
  committed `.env.example`. Make *whether* a value is set a task input, never the value, so it
  cannot reach the build cache. Print names and counts, never values. The platform skill carries
  the build-script snippet that loads it.
- A Drive backend passed 13 tests against a hand-written fake; the first real run then needed
  three fixes, all in the app's use of Google sign-in. Until one run against the real service,
  report "tested against a fake only" in those words.

## 3d. What the host can prove, and what needs a device

A host-side simulation of the platform is sometimes the real engine (a database library, say) and
sometimes only a stand-in. Write a one-test probe of the thing you depend on before any code that
depends on it. The platform skill says which of its host-side test runtimes are the real thing for
what, and which behaviours only an emulator or phone can exercise (secure key storage, storage
semantics, vendor services, sign-in, autofill, anything a person sees).

- A fallback for a missing file-system feature caught the wrong exception type and was found by
  review, not by a host-side test. Only the real device exercised that storage.
- **Untested, say so:** where a feature depends on a bundled or OS-supplied component that varies by
  OS version (a crypto provider, say), run it on the lowest supported version before claiming it.

## 3e. Tests for wording and consistency

Many of the rules in `product-ux.md` can be ordinary host-side tests. Write one the first time a rule is broken,
because the same class comes back.

| Rule | Test |
|---|---|
| No internal words on screen | Search the visible strings, prompts and document templates for every never-say word |
| Every intro has a title; card bullets stay short | Check the content data, not the rendered screen |
| Every answer can be edited later | Compare the list of questions with the list the edit page covers |
| A message or pop-up that was removed stays removed | Assert that its text is gone |
| No pop-up messages outside an allow-list (`product-ux.md` §6) | Search the source for the platform's pop-up calls (the platform skill names them), and fail on any not listed |
| One next step, and no state without an exit | Walk every state through the pure function (`product-ux.md` §12) |
| "Random" is fair | Simulate many runs and check the spread |
| Hidden content is never rendered | Assert that the real text is absent from the view, not only invisible |

- **Move decisions out of the screen into pure functions:** the next step, when to lock, when to sync, what a drag
  selects. The part only a device can prove then stays small.
- **Plant a violation once** and watch the test fail (§6).

## 3f. A slow test is a finding

Before tagging a slow test to run less often, find out why it is slow. Read the per-test times in the reports,
then look for these two first:

- **A fixture built once a test.** Most frameworks make a new instance of the class for each test, so a field
  that draws thousands of samples is drawn again for every test in the class. Build it once for the class.
- **A computed property that looks like a field.** A getter that searches a list is paid on every read, and a
  sort or a filter reads it for every element.

Narrow when a test runs (a tag, a path filter) only if it is still slow after that, and keep it in every full
release run.

**Why:** one class took 120 of a module's 170 seconds. Both causes were in it. Fixing them took it to 10
seconds with no assertion changed, and one of the two was in shipped code, so the app got faster too.

## 4. Real-hardware bug reports

The best bug report in the corpus (paraphrased structure, from a real device test) has five parts, in this order:

1. **Context** — what build/version, what hardware, and which docs the assistant should read *before* diagnosing (this front-loads the assistant checking its own work against the spec rather than guessing).
2. **What I observed, in order** — numbered, factual, no diagnosis mixed in yet.
3. **Issues to fix, most severe first** — each one names *which observation(s)* it explains, states *why* it's severe (tying back to a stated design principle — e.g. "a button that does nothing with no explanation is the failure mode this whole project is built to avoid"), and gives a concrete fix direction without over-specifying the implementation.
4. **Diagnostics the reporter can run if useful** — "the device is connected... tell me exactly what to run" hands the assistant a live debugging channel instead of a one-shot report.
5. **A separate section for anything that needs explicit sign-off before touching** — a pre-existing, unrelated defect gets flagged, with the fix direction proposed, but the report explicitly says *"propose it and wait for my answer rather than applying it."* This is worth keeping as a hard boundary: bundling an unrelated, judgment-call fix into a bug-fix pass is exactly how scope creeps.

The corresponding fix instruction, once given, is typically just: *"Implement your recommendations, publish a beta, push all code, ensure that debug commands such as the one given are documented in the appropriate docs folder before pushing everything up."* — implement, release, and document the diagnostic commands used, all in one pass.

**Feedback also arrives as a burst:** ten to thirty short remarks from someone using the app. Handle it in this order:

1. Number every remark. One sentence can hold three.
2. Answer the questions first. "What does this mean?" wants an explanation, not a change.
3. Widen each remark to its class (`product-ux.md` §1).
4. For a judgement call, offer options and recommend one.
5. Record what was decided in `docs/DECISIONS.md`, with the person's own words: one table per round, what they
   asked beside what was decided. Treat it as the contract. A decision changes only when the owner says so.
6. Report against the numbers: changed, left and why, and what they should try on their device.

## 5. UI/adaptive-layout review (screenshot-driven)

For visual/UX findings specifically, tie every finding to a named screenshot file and a named API/pattern — not "the layout looks cramped" but "phone portrait `07_remote_portrait.png`: landscape-shaped layout crammed into portrait... should the screen lock landscape or use an adaptive stacked layout? (name the platform's window-size-class API)." Assign a severity (P0 critical / P1 high / P2 medium / P3 polish) per finding, same discipline as the code audit. Cover, at minimum: adaptive layout across orientations, edge-to-edge/insets handling, tablet space usage, design-system component fidelity vs. hand-rolled equivalents, dynamic color, back-gesture behavior, keyboard insets on any text-entry screen, and pop-up messages: any the screen's own state could show instead, any that can't be dismissed, and any that covers stationary navigation (`product-ux.md` §6).

Some of those stop being stylistic when the target OS release forces them, and should be graded **P0/P1, not polish**: forced edge-to-edge (unhandled insets are content hidden under the system bars, not a margin complaint) and orientation restrictions being ignored on large screens (a portrait-locked layout *will* be handed a landscape tablet window; screenshot the tablet rig specifically, because the phone rig cannot show this). The platform skill's currency reference says which apply and from which target version.

A published, scored UI-audit skill, where the platform has one, can run this exact review with every deduction cited to an official page — worth installing for a UI-heavy app rather than reproducing by hand. The platform skill names it.

## 6. Verify the artifact, not the exit code

**An exit code is a claim. An artifact is evidence.** Several tools in a typical toolchain report
success while doing nothing, and an agent that trusts the claim reports progress it did not make —
worse than failing, because a failure at least stops. After any step that is supposed to *produce*
something — an installed package, a build artifact, a generated schema, a registered task, a passing test —
assert on the thing itself.

Every entry below was hit inside one week on a single project. The platform skill adds the rows
that are specific to its toolchain (SDK command-line tools, build-script quirks, test-framework
return types, native-code size), with the check that catches each.

| What lied | Observable symptom | The check that catches it |
|---|---|---|
| **A package/SDK CLI's exit code, in both directions** | Some report non-zero on success; worse, one printed *"package not found"* and **exited 0**, having installed nothing | Check the filesystem for the package directory after every install, never the exit code |
| **A build piped through `tail`** | `build-tool … 2>&1 \| tail -120` returns *tail's* status, so a FAILED build reads as exit 0 — and the compiler errors have already scrolled past the window | Redirect to a file, check `$?` on the build itself, then read the file. In bash, `set -o pipefail` or `${PIPESTATUS[0]}` also work |
| **A module whose source dir is not picked up** | Compiles **empty** and the build passes. With nothing depending on it yet, there is no error anywhere | An artifact check, not a build check: assert that a generated file (an exported schema, say) exists, or that the expected classes are in the output |
| **Counting test cases in a test report** | Counts **declared** tests, not passing ones. A failing case has a failure child and is otherwise identical, so a naive grep prints a clean list of PASS lines for a run that failed | Read the failure and error counts the report carries, or parse for failure/error children |
| **A green build with the build cache on** | A clean build succeeded in 2 seconds: every test task was restored from cache and none ran | Force a rerun for any run that counts as proof, then read the counts in the report |
| **A dependency with native code** | A library module quietly added tens of MB per architecture to every app using it | List the artifact's largest entries after adding one; run the platform skill's artifact check on the release build |

### A guard that has never been observed failing is not yet a guard

Two of the cases in the corpus were bugs **inside verification tasks that appeared to be working**.
A comment in a build script silently truncated it and deleted a hygiene check; a build-cache
serialization bug let a broken check pass for days. In both cases the tooling reported green and
nobody had ever seen it report red.

So before trusting any check you write — a build-tool verification task, a lint rule, a CI step, a
script in `scripts/`:

1. **Plant a violation** the check is supposed to catch.
2. **Confirm it exits non-zero**, and that the message names the file and line.
3. **Remove the violation.**
4. **Confirm it passes.**

**For tests, make it a loop:** commit, plant one violation with `sed`, run, confirm the *named*
test fails, `git checkout -- .`. Seconds each; twenty of them found tests that could not fail.
The usual cause is **an assertion inside code whose exceptions the system under test swallows**
(a callback or hook it wraps in a catch-all). Record a value there and assert outside.

**Green on the first run is a warning, not a result.** Over four milestones of one library, 35
bugs were planted this way after suites passed first time (a 10,000-run simulation among them).
One survived and showed a missing test. If the `sed` change did not apply, say so; do not count
it. A simulator still has blind spots its author cannot see: ask a reviewer for them
(`subagent-delegation.md`, Pattern B2).

A check only ever seen passing is indistinguishable from a check that cannot fail, and the second
kind is worse than none: it is a green light nobody is watching. This is the same discipline the
audit process applies to findings — reproduce it before you believe it — turned on your own tooling.

## What's deliberately not in here

**Out of scope:** techniques for defeating another vendor's licensing, DRM, or pairing checks. That is IP circumvention aimed at someone else's software, not a way to build your own app, and nothing here should be read as a template for it. The harness structure above is entirely independent of any of that.

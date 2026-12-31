# The Project Lifecycle

The ordered process every successful app in this corpus actually followed. Each phase has an
**artifact**, an **exit gate**, and a rule about what must not start early. Deviations from this
order are where things went sideways — most often, code written before a spec existed, and test
scenarios written after the bugs had already been found by hand.

This file is platform-neutral. Wherever a phase needs something that only exists on one platform
(compatibility fields, build and install scripts, scenario formats, store rules), it says **the
platform skill supplies** it. The platform skill's own `lifecycle.md` is organised by phase, so read
its "Phase N on this platform" entry beside the phase you are in (for Android that is the
`lifecycle.md` of `android-app-development`).

```
0 Interview  →  1 Spec  →  1b Design  →  2 Plan  →  3 Implement  →  4 Test scenarios
                                                          ↑              ↓ ↑
                                                          └── 5 Audit & fix ┘ ──→  6 Beta  →  7 Handoff
                                                                (findings become scenarios)
```

Phases 3–5 loop. **Leave the loop for Phase 6 when all three hold:** the plan's "what is NOT built"
section is empty or every remaining item is deferred in writing; a full Phase 4 run has zero FAILs;
and Phase 5's gate is met. Re-enter at Phase 3 for a code fix and at Phase 4 for a new scenario —
including every design-review P0/P1, which becomes a scenario rather than a note. **If a third
consecutive audit turns up new Critical findings in the same subsystem, stop looping and raise it:**
three rounds in one place means the defect is in the design, and another fix pass will not reach it.

Phases 0–2 (including 1b) happen once, and re-opening them later is a deliberate act that gets
written down, not a drift.

### When the thing being built is a library

The interview, design phase and the install-and-launch check assume an app. A library whose
repository already holds its design keeps the order and changes the gates:

| Phase | For a library |
|---|---|
| 0, 1 | The repository's design documents are the spec. **Ask for the package namespace before the first source file** (it becomes every package name), and before changing the public API's shape |
| 2 | The roadmap, one milestone at a time, each with a "proven by" |
| 3 | Prove an empty multi-module build first. Guard the platform-independent core against platform and network imports, and show the guard failing |
| 4 | Fakes the library ships; opt-in tests against real services; a sample app for the install-and-launch check and scripted journeys (`testing-and-bugs.md` §3) |
| 5 | A read-only review anchored on the invariants (`subagent-delegation.md`, Pattern B2) |
| 6 | Publish to a local package repository and build a separate example project against the published artifacts. Check what each adds to an app's size |
| 7 | A usage skill, tested by giving it to an agent with no other context and a different app to build; fix every reported guess and repeat |

The platform skill supplies the specifics: which registry the namespace lives in, the empty-build
proof, the import guard, the sample-app check and the local publish step.

**Stacked milestone pull requests need a policy for late fixes:** either they go on the base
branch and merge up, or each pull request says the tip carries fixes for earlier milestones. To
merge the stack, retarget each to main first, in order.

---

## Phase 0 · Interview

**Artifact:** the audience level (Q0) plus the interview record: one row per question, saying whether it was
asked, inferred or skipped, and why (`intake-interview.md`, The interview record).
**Reference:** `intake-interview.md`, and `user-calibration.md` for Q0.
**Do not start:** any scaffold, any dependency choice, any repo.

**Settle Q0 first:** infer it when their profile or earlier messages already say it, otherwise ask it on
its own. It sets how every later question is worded, how much you explain, and how much you decide rather
than ask. At novice levels ask *fewer* questions and decide more, saying plainly what you picked — the
questions that always need their judgement are Q1 (what it's for), Q7 (data sensitivity), Q9 (the
invariant), Q10 (who gets it) and the two closing questions.

**Exit gate:** the answers played back as a summary — in their register, not yours — and explicitly
confirmed, and `bash ${CLAUDE_SKILL_DIR}/scripts/interview-check.sh <record>` exits 0. Approving the spec
later doesn't stand in for either. A project already past this phase doesn't go back for the record; settle
any of Q1, Q9 and the closing questions that were never asked, and write them into the spec.

---

## Phase 1 · `docs/APP_SPEC.md`

The spec is written *for the agent that will build it*, not as a document to admire. Structure that
worked, in this order:

1. **What this is, and what it is not.** Lead with the "not". One paragraph.
2. **Compatibility targets** — a table, with a hard split between *supported* and *actually tested*.
   The platform skill supplies the fields (minimum and target OS versions, toolchain and build-tool
   versions) and says where each is declared, in one place, so nothing can drift. Name the real
   target hardware and the shipping architecture. **Take the values from the platform skill's
   currency reference and record the date you verified them**, rather than from memory — and if the
   distribution answer (Q10) is a store with deadlines, note that a target-version requirement is a
   *policy* constraint with a date attached, not a preference.
3. **The constraints that override everything** — numbered, two or three at most. These are the ones
   that make a later feature request a spec violation rather than a debate.
4. **The named safety/correctness invariant** (interview Q9), phrased so it can be pasted verbatim
   into an audit prompt.
5. **Screens, or surfaces** — one section each: what it shows, what it reads, what rules it must
   honour. Include what each shows **with no data yet**. Start the section with the **wording rules**: a
   title on every screen, short statements instead of paragraphs, and a say / never-say table
   (`product-ux.md` §2).
6. **Background work** — what runs when the UI isn't up, what schedules it, what it must never do.
7. **Data and permissions** — what's stored, where, and backup eligibility, plus a **permission
   table** with one row per restricted capability and these columns: the permission, **Essential or
   Enhancing**, *why it is classified that way*, what the app does when it is denied, and which feature
   the request fires from. The reasoning column is the one that stops the
   classification being re-litigated at the first denial bug (the platform skill's permissions
   reference).
8. **What this app must never do** — the verbatim list from the interview.
9. **Needs a decision, not a guess** — every open question, unresolved, attributed to the user.
10. **Answered, so nobody re-opens it** — decisions already made, with their reasons.

Companion artifacts. `docs/INTERVIEW.md` (the record), `docs/DECISIONS.md`, the intent documents and
`CLAUDE.md` are always written; the others when the interview called for them:

- **`docs/DECISIONS.md`** — one line per decision, in the order made, never rewritten (a changed
  decision gets a new line that replaces the old one). Each line says **where the decision came
  from**, because "the user decided" and "I picked a default" age very differently:

  | Source | Means | Example |
  |---|---|---|
  | **User (words)** | The user wrote it. Quote them exactly | *"Version 14 or newer."* |
  | **User (picked)** | The user chose one of the options offered | Picked "Follow system theme" |
  | **Assumed** | The user skipped the question; you took the suggested default and told them | Oldest supported OS version set to a stated default because the question went unanswered |
  | **Proposed** | Your recommendation, waiting for the user to confirm. Not in force yet | A clinical threshold that needs review |

  Add "what would change this" to each line. An *Assumed* line is the first thing to re-check when
  the user comes back; a *Proposed* line must never be built as if it were decided.
- **Intent documents** (for example `docs/intent/`), written before the first line of code, one short page each.
  The spec says what to build. These say why it works the way it does, so a question the spec doesn't answer gets
  the answer the owner would give:
  - **Purpose:** who it is for, and what it must never become.
  - **Experience:** how it should feel, and the words it uses.
  - **Journeys:** first run, a normal day, a failure, an upgrade, and what the person sees at each. A plant-care
    app's page might say a first-time user sees a watering schedule within a minute.
  - **Privacy and trust:** what is private, what is shared, and what the app promises.
  - **Data and upgrades:** what is kept, what survives an update, and how a lost phone is recovered.
  - **Content or the AI's voice,** when the app ships or generates content.
  - **Decisions:** `DECISIONS.md`, in the owner's own words.

  Draft them from the interview, show them to the owner, and let them correct the draft. Every worker and subagent
  reads them before changing behaviour, and the `CLAUDE.md` "read these first" table points at them. A change in
  behaviour updates them in the same change. **Why:** the owner's corrections were rarely about architecture. They
  were about intent the code couldn't know.
- **`docs/PERSONAS.md`**, when the interview included personas (`intake-interview.md`, Optional ·
  Personas).
- **`docs/adr/ADR-NNNN-*.md`** for any decision that's expensive to reverse — module boundaries,
  an on-device-vs-cloud split, a wire format, a safety rule. An ADR is cheaper than re-deriving the
  reasoning in six weeks.
- **The audience level, recorded in `CLAUDE.md`** with the reason it was set and any later
  adjustment. A cold session that re-derives the register gets it wrong, and swinging between a
  plain-language session and a jargon-dense one is worse than either consistently
  (`user-calibration.md` §6).
- **`CLAUDE.md`** — write it now, not at the end. It is the orientation handout for every future
  session and subagent: what this is, a *"read these first"* table pointing at the other docs, the
  constraints, the module map with allowed dependency edges, the house rules, and where to ask
  rather than guess. Keeping it current is part of every later phase.

`docs/DESIGN_TOKENS.md` and any mockups are **Phase 1b's** artifacts, not this phase's — the spec
says what the app is, design decides what it looks like.

**Exit gate:** the user has confirmed the spec in a reply after it was presented to them — particularly §8 and
§9 — and `bash ${CLAUDE_SKILL_DIR}/scripts/interview-check.sh docs/INTERVIEW.md --docs .` exits 0. That run
also fails when the spec, `DECISIONS.md`, the intent documents, an ADR or `CLAUDE.md` is missing. One left out
on purpose gets a `D <name>` row in the record, Skipped, with the reason (`D adr`, "nothing here is expensive
to reverse"). **Why:** the project that lost four interview questions also started coding with no decision log
and no intent documents, and nothing had failed.

---

## Phase 1b · Design

**Artifact:** `docs/DESIGN_SPEC.md`, `docs/DESIGN_TOKENS.md`, mockups and a named design of record, and
`docs/DESIGN_PROCESS.md` (the UI elements catalogue and the steps each screen change follows).
**Reference:** `design-phase.md`.
**Do not start:** the plan — build order depends on what is being built.

Design flows out of the spec and feeds the plan. Doing it after the plan means re-planning; doing it
after implementation means the design review finds structural problems a mockup would have caught
for free.

- **The design specification first** (`design-phase.md` §1a): feel, words, layout, pace, failure and
  look, each rule traced to something the owner said.
- **Tokens before mockups.** And expect to need **semantic tokens of your own alongside the design
  system's standard roles** — in the corpus a single generic "variant surface" role was carrying
  control keys, cards and a progress track, which want opposite things under a high-contrast
  palette (`design-phase.md` §2).
- **Generate three to five genuinely different directions**, not one proposal or twelve variations.
  Show each in its worst realistic state — no data, longest label, error — because that is where
  designs fail and where a mockup is cheapest to change. Claude Design (`/design`) is the tool.
- **Converge, then name the design of record**, stating which artifact wins when the mockup and the
  spec disagree.
- **Generate the theme from a seed colour**, and structure it as swappable from the first commit
  even when shipping one palette — retrofitting a second palette means touching every screen.
- **Assert contrast in a unit test** rather than reviewing it (`design-phase.md` §5). It is
  arithmetic; it runs on the host with no device; it catches palettes and states nobody screenshotted.
- **Name the UI elements** in a catalogue: decide each element of a suggested set, then invent the ones
  only this app has, each with its need, states and place in code (`design-phase.md` §5a). The design
  of record shows them; the plan builds them first.

**Skipping this phase** is reasonable for a single-screen utility with stock system components and
no semantic colour — but propose it and get a yes, don't announce it. This phase's gate is a user
confirmation, so an agent that deletes the phase unilaterally has deleted the one gate standing
between it and deciding how the app looks.

**Exit gate:** a design of record the user has confirmed in a reply after seeing it,
`docs/DESIGN_TOKENS.md` written from it, and the elements catalogue. A skip passes the gate only with the same explicit yes.

---

## Phase 2 · `docs/IMPLEMENTATION_PLAN.md`

The spec says what; the plan says in what order, and what "done" means for each step.

- **The module graph, stated once**, with the allowed dependency edges written as edges. Decide the
  platform-independent domain module here — no platform imports — because retrofitting purity onto
  a domain module that has accumulated platform imports is far more painful than starting clean,
  and every audit in this corpus flags such an import as Critical. The platform skill says what
  counts as a platform import.
- **The first slice builds the UI elements catalogue** (`design-phase.md` §5a), each element in
  every state it lists, before any feature screen.
- **Ordered steps**, each with: what it produces, how you'll know it worked (a command whose output
  you can read), and whether it needs a device.
- **"What is built" / "What is NOT built, in the order it matters"** — kept accurate as work
  proceeds. This is what makes a cold session productive in ten minutes instead of an hour.
- **"Rules that are not negotiable while you work"** — a short list, repeated from the spec. In the
  corpus these read like: *never weaken a guard to make something compile*; *don't delete a test to
  make the suite pass*; *these three predicates must agree — change all three or none*.
- **Where a judgement is required rather than a correction, stop and ask.** Say so in the plan, so
  the instruction survives into whichever session hits it.

**Exit gate:** the user approves the plan before any implementation code is written. This is the
gate that earns its keep — it is much cheaper to reorder a plan than a codebase.

---

## Phase 3 · Implement

A normal build-review-fix loop, with three rules that come straight from what worked:

- **Every pass ends with a real build and a real run on a device or emulator** — not "should work
  now". State it explicitly each time rather than assuming it's implied. **The platform skill
  supplies the install-and-launch check** — a script that installs the built artifact, launches it,
  confirms the process is alive and in front, and reads the crash log scoped to that process,
  exiting non-zero on each distinct failure. That turns "I tested it" from a claim into an exit
  code. Run it on a clean first install by default: an empty first install is the cheapest test of
  the no-value-from-nothing rule.
- **Run the platform skill's preflight check once at the start of a cold session.** A toolchain
  version mismatch produces configuration-time errors that never name the real cause, and a scaffold
  from an older toolchain generation may not build at all under the current one.
- **Do not believe a build because it exited 0.** A platform SDK CLI can return non-zero on success
  and 0 after installing nothing; a build piped through `tail` reports tail's status, not the
  build's; a module whose source directory is not picked up compiles empty and passes. Assert on
  the artifact (`testing-and-bugs.md` §6), which also carries the rule for the verification tasks
  you write yourself.
- **A first compile of a never-compiled module is its own step**, and its output is worth reading
  carefully: work errors in the order reported, smallest edit first, re-running after each rather
  than batching. Distinguish a **typo** from a **design error** — the corpus's best worked example
  is a module where three compiler errors in one function were all one design error, and fixing
  them mechanically would have left a signal permanently dead.
- **Pin every version in one place**, so a compiler and its code-generating plugins cannot drift
  apart. The platform skill says where that place is.

- **A pass that touches a screen starts with its design** (`design-phase.md` §5b): elements chosen by name
  from the catalogue, the look recorded in the spec, before any code.
- **A pass that touches a screen ends with the self-review** (`product-ux.md` §13), on that screen and its
  siblings. The owner shouldn't be the one who finds the card you missed.
- **Read the intent documents before changing how something behaves** (Phase 1). A change that contradicts one is
  a question for the owner, not a decision for you.
- **Put a build in the owner's hands early.** Do it as soon as one path works from start to finish, and again
  after each batch of changes they asked for. Say what changed in their words and what to try. Their remarks come
  back as a burst, handled as in `testing-and-bugs.md` §4. A self-review finds what you can see; their use finds
  the rest. An early build can be a debug or internal one. What ships is still Phase 6's release build. The
  platform skill says how the build reaches their device and how a newer one installs over it.
- **Stop when told, and say when it compiles.** "Stop testing and commit" means commit what exists and report what
  was not tested. "Tell me as soon as it compiles" means send a message the moment the build passes, before the
  tests run, so the owner can start looking. Batch wording-only changes into one build, and don't rebuild for each.
- **Merge on the owner's terms.** Ask how they want work merged and pushed, write it in `CLAUDE.md`, and follow it.
  One pattern that worked: commit as you go, one change per branch, merge to the main branch only once tested, then
  push. A private remote is fine.

Keep `CLAUDE.md`, the plan's built/not-built sections, and any schema contract current as you go.
A doc updated at the end of the session is a doc written from memory.

**Exit gate:** the install-and-launch check passes for the built artifact, and at least one Phase 4
scenario covering the new feature's primary path has run with a recorded PASS. If no such scenario
exists yet, the pass is not finished — write it. "I clicked around and it seemed fine" is the thing
Phase 4 exists to replace, and it is not a gate.

---

## Phase 4 · Test scenarios

Written so an **agent** can execute them against a device or emulator, not as prose a human has to
interpret. This is the artifact that turns "I clicked around and it seemed fine" into an objective
pass/fail, and it's what makes a regression detectable months later.

### Pick the format first

The platform skill supplies the scenario formats: its default, machine-parseable format for
feature-behaviour scenarios, the fallback format for what the default cannot express (and the list
of what those are, which is worth checking before assuming a scenario fits), and a third format —
launch parameters in, one result line out — that suits a library's sample app and network-heavy
features (`testing-and-bugs.md` §3a).

Every format feeds the same gate. Whichever you use, the harness conventions below still apply —
they are about *rigs and evidence*, not about file format.

### `tests/README.md` — the shared harness

Every test file depends on it, so it comes first:

- **The rigs.** Name each one (emulator + simulated peer / real device + simulated peer / real
  device + real hardware), what each can prove, and — importantly — **what each cannot**. A test
  needing a rig you don't have is **BLOCKED, not FAIL**; never let an environment gap masquerade as
  a defect, and never substitute a weaker rig's pass for a stronger rig's requirement.
- **Architecture tags**, if the app ships for more than one CPU architecture (`any` / one tag per
  shipping architecture / `device`). An emulator pass on one architecture is not evidence for a test
  tagged for another.
- **Shared variables** exported once — the tool path, the package or bundle identifier, the entry
  point, the built artifact — so every step below is copy-pasteable without re-deriving paths.
- **Common commands**: build, install (**asserting on the success message** — a failed install can
  report only on stderr, so an unasserted pipeline makes a rejected install look identical to a good
  one), reset to first-run state, launch, force-stop, screenshot, foreground check, UI dump, input
  injection, crash check. The platform skill supplies the commands.
- **A tap-by-label helper** that derives coordinates from a UI dump, so layout changes don't stale
  every test.
- **The traps that have produced confidently wrong results**, spelled out. Two universal ones:
  *confirm which app is actually in front before believing a screenshot*, and *never conclude
  anything from an absence of events* — a system dialog silently swallows injected taps and logs
  nothing, so "no response" can mean "the tap never arrived."

### `tests/NN-<area>.md` — one file per feature area

Numbered so they can be run in order for a full pass, or individually. Each scenario:

```
### N.M <short title>
- SETUP: the rig, and the exact state required before starting
- STEPS: numbered, with the commands to run
- EXPECTED: what should happen, concretely
- VERIFY: the objective check — a log line, a UI-dump string, a named screenshot
- PASS/FAIL: PASS if <condition>. FAIL if <condition>. BLOCKED if <rig gap>.
```

Coverage worth having in every project, from the corpus's suite:

| Area | What it pins |
|---|---|
| Build, install, launch | Clean build, unit tests green, install asserts success, first launch has no crash, expected permissions and no unexpected prompt |
| Toolchain guards | Regressions in build config that silently break things (plugin conflicts, build-tool version pairings) |
| Artifact shape | The build artifact carries every shipping architecture; its signature scheme; release-build size and the like |
| Each feature surface | One file per screen or subsystem |
| Lifecycle | Rotation, background/resume, back stack, cold start, process death |
| Failure and resilience | Every way the app's dependencies can fail — refused, hung, starved, vanished — and what the user sees for each |
| Permission denial | A **deny-everything** run: revoke every permission, cold-start, and drive the main flow. Each enhancing denial leaves the workflow completing with a visible reason and a working inline retry; each essential denial explains itself and offers a way forward. Also run the *permanently* denied state, where the system prompt no longer appears |
| Empty and first-run state | The no-data screens say so rather than rendering a number computed from nothing. Worth a **screenshot test** (`testing-and-bugs.md` §3b) — this invariant is visual, and a golden image checks it directly |
| Soak | Repeat the flap/recover cycle N times; compare fd/thread/memory before and after |
| Platform behaviour at the current target OS release | The behaviours the platform skill's currency reference lists as changing under a new target version, each as a scenario |

**Fault injection is worth building** when the app depends on something external. A scriptable way
to make the peer fail on demand (refuse, hang, starve, disappear) is what turns resilience from an
untested claim into a test file. Assert against the app's own named constants (retry budgets,
timeouts, backoff) so an expectation and the code can't drift apart silently.

**Exit gate:** every scenario has been executed and carries a recorded result; **zero results are
FAIL**; every BLOCKED names the specific rig gap and the rig that would clear it; and no BLOCKED
covers a capability the spec calls essential. A FAIL does not pass this gate by being written down —
fix it, or move it to the Phase 5 findings list with a written acceptance and a reason.

---

## Phase 5 · Adversarial audit, then scoped parallel fixes

Full detail in `testing-and-bugs.md`; the shape is:

1. **Adversarial audit** against the named defect classes, with a mandated output format, and the
   safety invariant restated verbatim. Not "review this code." **Cite an official page per
   finding**, and where the app holds sensitive data, use the platform's published security-control
   identifiers as the finding vocabulary so a name means the same thing in every session
   (`testing-and-bugs.md` §1b). The platform skill lists which identifiers, and which published
   third-party skills cover release quality, performance and the entry-point surface.
2. **Partition the findings by file**, dispatch one scoped fix-agent per partition, each with a hard
   allowlist and an explicit "another agent owns X" (see `subagent-delegation.md`).
3. **Design review, if the app has a UI** — screenshot every reachable screen and state, then run
   the three-seat council over the set (`design-phase.md` §6). A code audit and a design review find
   disjoint defect sets, so this is not covered by step 1. Weight findings by how many seats reached
   them independently, and convert every P0/P1 into a Phase 4 scenario (`design-phase.md` §7).
4. **Integration build**, then **re-run the Phase 4 suite** — not a spot check.
5. **Add a regression test for every fix that corrected a *silent* failure.** A silent failure that
   regresses is invisible again; this is the highest-value test category in the corpus and the one
   most often skipped.

**Exit gate:** zero unresolved Critical/High findings, or each one explicitly accepted in writing
with a reason.

---

## Phase 6 · Beta release

- **Decide the distribution identity before building.** Intake Q10's answer also determines which
  distribution rules apply: direct install onto your own device, a limited distribution channel for
  "a handful of named people", or a public store whose target-version policy deadlines bind. The
  platform skill says what each of those means on its platform. Write down which one this is, so a
  later session neither panics into registering an account it doesn't need nor ships into a channel
  it hasn't qualified for.
- **Ship the release build, never the debug one** — especially to a wearable or other small device,
  where a debug build can be many times the size of the minified one and fail to install on real
  hardware. Do not let a plausible wrong theory (architecture, ABI) eat an afternoon: check the
  artifact directly. The platform skill supplies a one-command artifact check — architectures,
  target version, signature scheme, size and file count, and whether the build is still debuggable.
- **Verify the signature**, and that it uses the scheme current OS versions require. If there's a
  companion (watch, second app), **both must use the same key**, or they install fine, run fine,
  and can't talk to each other with nothing on screen to say why. Compare the certificate
  fingerprint of the two.
- **Platform-specific release requirements** — shrinking and obfuscation keep rules (a stripped
  serializer is a classic silent failure, so re-run the round-trip test after any keep-rule change),
  mandatory architectures, form-factor rules and target-version floors — come from the platform
  skill's release section, not from here.
- **Building and publishing the artifact is `releasing.md`.** Version single-sourcing (a tag that
  disagrees with the built artifact is silent and unreproducible), tag-triggered CI builds, signing
  with a credential in CI, and the two repo-hygiene traps that only fail once the build leaves your
  machine. Read its §1 at scaffold time, not here — retrofitting a version scheme across modules
  after there are tags in the history is the expensive path. This is the path for a **GitHub
  releases beta** (intake Q10), which store automation does not cover.
- **Automate the upload if this goes to a store more than once.** The platform skill names the
  tooling and which version of it matches the toolchain pins; do not put a release path on an
  unproven tool.
- **Publish, then document the diagnostics.** The recurring closing instruction in the corpus is:
  *implement the recommendations, publish a beta, push all the code, and make sure the debug
  commands are documented in the docs folder before pushing everything up.* The commands used to
  diagnose something belong in `docs/DEBUGGING.md` the same day they were useful.
- **Real-hardware testing starts here, and it is not optional.** Expect the bug reports that come
  back to be sharper than anything the emulator surfaced. `testing-and-bugs.md` §4 has the report
  structure worth asking for.

**Exit gate:** the build is installed on the real target device, launched, and every scenario the
spec calls essential has been run on it with a recorded result. If no real target device exists,
Phase 6 is **BLOCKED** — recorded as such in the handoff, with the release explicitly marked as never
having run on hardware. That is a state, not a pass; the same rig doctrine as Phase 4.

---

## Phase 7 · Handoff and reproducibility

Written so a *different* session on a *different* machine could pick this up cold:

- **`CLAUDE.md`** current: read-these-first table, constraints, module map, house rules.
- **`docs/EMULATOR.md`** (or equivalent): compatibility targets, the full toolchain install, the
  verified emulator/device matrix, and the build/install/launch sequence. The platform skill's
  toolchain reference is the generic version to adapt.
- **`docs/DEBUGGING.md`**: diagnosing the real device — permissions, silent failures, install
  errors, and what each answer means.
- **A revisions log** (`HANDOFF.md` in the corpus): what changed, what it found, and what remains
  open. The sections that earn their keep are *"open questions — these need the user's decision, not
  yours"* and *"do not regress these"*.
- **Schema/migration contract**, if there's a database: export the schema and commit it, forbid the
  destructive migration fallback, and write down the rules that were learned the hard way.

**Exit gate:** dispatch a subagent with **no conversation context** and only the repo path,
instructed to build the app, install it, and run the test suite using nothing but what is written in
the repo, and to report every point where it had to guess. The gate is met when that list is empty.
The session that wrote the docs cannot judge this by reading them — it cannot un-know the project —
so use the zero-context pattern the skill already ships (`subagent-delegation.md` Pattern A).

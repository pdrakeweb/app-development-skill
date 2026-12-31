# The Intake Interview

**When someone says "build me an app" (or points this skill at a rough idea), do not write
code, and do not start a scaffold. Run this interview first.** The output is an answered question
set that becomes `docs/APP_SPEC.md` — see `lifecycle.md` Phase 1.

Every question below exists because its absence cost something in a previous project: a feature
built and thrown away, an audit finding that was actually a deliberate decision nobody had written
down, a permission that was never requested at runtime, a watch build that would not install.

**The platform skill adds questions.** The ten core questions keep fixed numbers so that `Q7` or
`Q9` means the same thing everywhere. Q3, Q4 and Q8 are *slots* for the platform skill's questions
(form factors, how old a device, device capabilities), and the platform skill's overlay of this file
also adds to Q2, Q5, Q7 and Q10 and to the dynamic follow-ups. Ask them at that point in the
sequence, in the same batches (e.g. for Android, `android-app-development:intake-interview.md`).

## How to run it

- **Start the interview record with the first message**, and fill it in as answers arrive (The
  interview record, below). The spec can't start until the record passes its check.
- **Settle Q0 first.** Everything else is worded based on its answer (`user-calibration.md`). Infer it
  when you reliably can; otherwise ask it alone.
- **Infer what you already know, and say so.** The request itself, the person's earlier messages, their
  profile or saved memory and the project's instructions often hold the answer. Take it, tell them in one
  line what you took and from where (*"Taking you as a professional developer, from your profile"*), and
  spend the questions on what you don't know. A name, a writing style or "most people want" is a guess.
- **Ask in batches of 2–4, not one at a time.** Use the question tool with concrete options plus a
  recommended default, so the answer can be a click rather than an essay. A ten-question
  interrogation delivered one message at a time is how an intake gets abandoned halfway.
- **Never use a term from the glossary without translating it** (`user-calibration.md` §7) unless
  Q0 said the person already speaks the platform. Every question below is written at roughly
  Intermediate; re-word up or down from there rather than reading it out verbatim.
- **Broad to narrow.** The first four questions decide which of the later ones are even relevant.
  Never ask a question whose answer is already implied by an earlier one.
- **Always offer a default and say what you'd pick.** "You choose" must be a legitimate answer to
  every question here. Record it as *your* decision in the spec, not as though the user made it.
- **Capture the *why*, not just the answer.** "Phone + watch" is worth a line; "phone + watch,
  because the watch is the only thing on the user's body when it matters and the phone is the only
  thing with a screen big enough to edit on" is what stops a later session from proposing a
  watch-only build.
- **Stop when what's left is implementation detail, not judgement.** The bar: could a competent
  agent pick this wrong and have the app still look fine? If yes, it's a question. If no, decide it
  yourself and move on.
- **Ask the judgement questions before the technical ones.** Q1 and Q9 go in the first batch. An
  interesting technical question is easy to ask first, and then the purpose is never asked at all.
- **Never guess an answer the user should own.** Anything unresolved goes into the spec's
  *"Needs a decision, not a guess"* section, verbatim as an open question. From the corpus:
  *"Several numbers in here look like implementation details and are actually clinical judgements.
  Guessing at one produces a plausible-looking app that is wrong in a way nobody notices for
  months."*

---

## The interview record

**One row for every question, whether or not you asked it.** In one project about fifteen good questions
were asked before the spec, and four that this file requires were not: what the app is not (Q1), its worst
possible harm (Q9), what was already decided, and the playback. The spec was approved anyway, and nobody
noticed until the person asked. A skipped question has to leave a mark.

Keep the record in a file from the start: the session's scratch folder or the project's memory folder
until there is a repository, then `docs/INTERVIEW.md`. The person doesn't need to read it.

```markdown
| Row | State | Answer | Basis |
|---|---|---|---|
| Q0 | Inferred | Professional developer, new to this platform | their profile |
| Q1 | Asked | A plant-care log. Not a shop, not a social network | card, 3 May |
| Q9 | Inferred | Never says a plant was watered when it wasn't | from the request; confirmed: card, 3 May |
| Q10 | Open | | card sent, no answer yet |
| Triggers | Listed | sync; any UI | |
| F sync: who wins a conflict | Asked | The newest entry | card, 3 May |
| F any UI: empty first screen | Skipped | | settled in the design phase |
| C1 | Asked | No account, no adverts | card, 3 May |
| Playback | Open | | |
```

**The rows:** `Q0` to `Q10`, `C1` and `C2` (the two closing questions), `Triggers` (every row of the
follow-up tables that fired, here and in the platform skill, with `;` between them, or `none`), at least one `F <trigger>: ...`
row for each, and `Playback`.

| State | Means | The row must hold |
|---|---|---|
| **Asked** | The person answered it, or said "you choose" | The answer, and where they gave it |
| **Inferred** | You took the answer from something you reliably know, or classified it yourself from their other answers (Q8) | The answer, and what it came from |
| **Skipped** | It doesn't apply, or it is yours to decide | Why, and what you picked |
| **Open** | Not settled. A question sent and not answered is still open, and so is one answered in part. Send it once more with the next batch | What is left |

**Every row needs a state, not a question.** Three or four batches is a full interview for most apps. A
follow-up row that fires holds several questions: ask the ones where a wrong guess is expensive or wouldn't
show in a demo, decide the rest yourself, and record those as Skipped with that reason. They come back in
the playback, where one tap accepts them all.

**Four rows belong to the person: Q1, Q9, C1 and C2.** You may draft an answer, but it counts only after
they have said yes to that answer: put the draft on its own question as the recommended option, then add
`confirmed:` and where, at the start of the basis or after a `;`. If they decline to answer, write
`declined:` and their words the same way. A draft inside a
long spec that they approve as a whole is not a yes to it.

**The gate.** Before writing the spec, run:

```
bash ${CLAUDE_SKILL_DIR}/scripts/interview-check.sh <record>
```

It fails, naming each row, when one is missing, open or has no basis, when a judgement row has no yes, when
a trigger has no follow-up, or when the playback is neither confirmed nor declined. Fix the row by settling the question,
never by editing the state to get past the check. Without a shell, go through the rows by hand and say in
the playback which are inferred and which are skipped.

---

## When the request arrives in pieces

In a chat, or a project with several threads, the person sends requirements over hours and answers
questions on cards. There is no sitting to "run the interview" in, so the questions that aren't about the
latest message are the ones that get lost.

- **Fill the record from the first message at once,** then send the open rows in batches of 2-4 cards,
  Q1 and Q9 among the first. Don't wait for a message that happens to touch them.
- **After every new requirement, go back over the record.** Fill the rows it answers, and check the
  follow-up tables again: "also let other apps send files to it" fires rows the first message didn't.
- **Make judgement questions answerable with a tap.** For Q1, offer the things this app could be mistaken
  for; for Q9, two or three real harms; for C1, the draft list. All come from what they told you. If the
  card takes one pick, ask which matters most and put the rest in the playback.
- **A card must stand alone.** It may be all the person sees, so it holds the list or the draft itself, not
  "see above".
- **One agent owns the record.** When a coordinator and a worker both talk to the person, each answer goes
  to the owner, and only the owner sends interview questions.
- **"That's enough questions, write the spec"** ends the questions, not the playback. Decide what's left
  yourself, then send one last batch: the draft "never do" list, what's already decided, and the playback,
  each a single tap. It isn't a yes to drafts they haven't seen. If they still say no, mark each
  such row Skipped, `Playback` too, with `declined:` and their words, and list them under *"Needs a decision,
  not a guess"* in the spec.
- **Research and sketches can go on while rows are open.** Asking for approval of the spec can't.
- **A requirement that arrives after the playback** reopens the rows it changes. Play back those rows only.
  After the spec is approved it is also a change to the spec, with its own line in `docs/DECISIONS.md`.

---

## Question 0 · Who am I talking to?

**Settle this before Q1.** If their profile, saved memory or earlier messages already say it, infer it
and say so in one line; a wrong reading costs them one sentence. Otherwise ask it on its own. It decides
how every question below gets worded, how much you explain, how much you decide rather than ask, and how
much of the toolchain setup you hand over. Full detail — the five levels, the calibration table, the
plain-language glossary — is in `user-calibration.md`.

> Before we start — how much software or <platform> experience do you have? I'll match how much I
> explain to your answer and pick sensible defaults for anything you'd rather not decide. No wrong
> answer, and you can tell me to speed up or slow down at any point.

**Novice** (never written code) · **Beginner** (some scripts or tutorials) · **Intermediate**
(can program, new to the platform) · **Advanced** (professional developer, other platforms) ·
**Professional app developer**.

Frame it as tuning, never as a test, and **default to Intermediate** if they don't answer —
over-explaining costs one sentence to correct, while under-explaining loses someone silently.

Then apply it to everything that follows:

- **At Novice/Beginner, ask fewer questions, not more.** Q1, Q7, Q9, Q10 and the two closing questions
  are the ones that genuinely need their judgement; decide the rest yourself, say plainly what you picked
  and why, and record each as Skipped with that reason.
  Asking a novice to choose a navigation library is not consultation, it's abdication.
- **At Intermediate/Advanced, keep general programming vocabulary and explain the platform-specific
  terms anyway.** A strong engineer new to a platform knows what a build system is and does not know
  what its simulated-device or release-tooling terms mean — and will not ask, because asking feels
  like admitting ignorance in their own field. This profile is the easiest to misread in both
  directions at once — over-explaining the programming and under-explaining the platform
  (`user-calibration.md` §4).
- **Re-calibrate on evidence.** Self-assessment is unreliable both ways. What they send outweighs what they
  said about themselves — treat contentless agreement after a dense message as a comprehension
  failure until proven otherwise, and check it with one concrete question (`user-calibration.md` §5).
- **Record the level in `CLAUDE.md`** at Phase 1, with the reason, so the next session doesn't reset
  to a different register (`user-calibration.md` §6).
- **Keep building the persona after Q0 — a label is not a persona.** The level is scaffolding for
  the first two minutes; after that you are modelling one specific person: which words they've
  earned, how much detail they want, whether they answer choices or bounce them back, what they
  bring up unprompted. Build it by noticing, not by interrogating — mirror their words back, offer
  a depth choice once, and state your read back in one plain sentence so a wrong guess costs one
  exchange instead of a project. Never show them the level label (`user-calibration.md` §9).
- **At Novice/Beginner, every explanation is ELI5** — no assumed background, which is not the same
  as talking down. Familiar comparison, what it means for them, what you're doing about it, stop.
  The analogy has to actually hold; a wrong one produces confident wrong expectations that surface
  three weeks later (`user-calibration.md` §10).
- **Don't just pick for them — research it, then recommend.** The less able someone is to evaluate a
  choice, the more rigour it deserves, because nobody downstream will catch a bad one. For anything
  expensive to reverse, convene the **`council`** skill if it's installed and report the verdict as
  decision / reason / honest cost / confidence / the one thing that would flip it. Without it, do
  the same inline with web search. A council informs a decision; it never launders one — if the
  call is genuinely theirs, bring the verdict *and still ask* (`user-calibration.md` §11).

## The ten core questions

Settle every one of these every time: asked, inferred or skipped, each with its row in the record. Q3, Q4
and Q8 are asked from the platform skill's overlay.

### 1 · What is this app for, and what is it deliberately *not*?

Two or three sentences. **Push hard on the second half**, it's the load-bearing one. The best spec
in the corpus opens with *"It is not a fitness tracker. Every fitness device is built to tell you to
do more. This one exists to tell you when to stop."* That single sentence gives every later
"should we add..." a stated reason to be measured against, which is the whole job of the question.

Follow-up if the "not" comes back empty: *"What's the closest existing app to this, and what does
it get wrong?"* — that usually produces the same answer sideways.

### 2 · What feel should it have?

| Option | What it implies downstream |
|---|---|
| **Native app** | The platform's standard design system, system navigation, plays by platform conventions |
| **Kiosk / single-purpose surface** | One screen that stays up; fixed orientation, keep-screen-on, big touch targets, no chrome |
| **Background operator** | Mostly invisible: long-running background work, notifications, sensor loops. UI is the config surface, not the product |
| **Tool / utility** | Dense, information-first, fast in and out; discoverability matters less than efficiency |
| **Remote control** | Latency and control fidelity are the product; the UI is a means to an input |
| **Conversational / AI surface** | Chat or query-first; the interesting design is routing and failure modes, not screens |

More than one can apply (the corpus has an app that is a background operator on the watch and a
tool on the phone) — ask which is primary on each device or surface.

### 3 · Platform fit — ask the platform skill's form-factor questions here

Which device classes the app targets, which is primary, and for each whether it is a full app, a
companion, or a glanceable surface. The platform skill's overlay words these questions. Settle them
before the first scaffold — discovering a missing target halfway is one of the failure modes the
platform skill's bootstrapping reference calls out by name.

### 4 · Platform fit — ask the platform skill's "how old a device" question here

Which versions of the platform the app must work on, and which specific device(s) will actually be tested
on. For each device, also: **who runs the tests on it, can it stay connected to the build machine, and
from when?** "I'll test on my phone" can mean by hand once the app is finished, and a plan that assumed a
connected phone from day one then has to be rewritten. Ask it in the person's words — never in the
platform's build-setting names, which are outputs of this question, not inputs to it. The platform
skill's overlay words the question, its options and what each answer decides. "You choose" is a
legitimate answer: pick the platform skill's default, say you picked it, and record it as your decision.

### 5 · What visual style?

Native platform design system · sleek/modern · soft/calm · technical/instrument · high-contrast
glanceable · minimal monochrome · matches an existing product.

Then two follow-ups that decide how much design work happens before code:
- **Should the colour/type/metric choices be pinned in a `DESIGN_TOKENS.md` up front?** Say yes for
  anything where colour carries meaning rather than decoration — the corpus has an app whose alert
  palette is a safety mechanism, with an explicit rule that *form must reinforce colour* so the
  information survives colourblindness and a glance.
- **Do you want screens mocked up before implementation?** Usually yes for anything past two
  screens. This answer opens **Phase 1b** (`design-phase.md`): three to five genuinely different
  directions as artboards, feedback, converge, then a named design of record — and state which
  artifact wins when the mockup and the spec disagree. At novice levels this is the phase where the
  user contributes most usefully, since people who cannot review an architecture can review a
  picture.
- **Will it be used somewhere you can't control the lighting** — outdoors, in bright sun, in the
  dark? That forces more than one palette, and the theme has to be structured as swappable from the
  first commit (`design-phase.md` §4).

### 6 · Does it use AI, or any cloud service?

None · a cloud LLM API · an on-device model · both, with routing · non-AI cloud (Drive/backup,
auth, a backend, a device on the LAN).

If any cloud or model is involved, ask immediately:
- **Who pays, and what's the ceiling?** (An API key belongs to someone.)
- **What must never be sent to a model or a server?** This is often where the app's real safety rule
  lives — the corpus's clearest example is an app where emergency content is rendered verbatim and
  never passes through an LLM at all.
- **What happens offline, rate-limited, or when the key is missing?** A degraded path decided now is
  a feature; decided later it's an outage.

### 7 · What data does it hold, and how sensitive is it?

None · preferences only · personal but unremarkable · health/financial/identifying · third-party
credentials or device identifiers.

Anything past "preferences only" pulls in these, and they're quick:
- **On-device only, or does it sync?** ("All data stays on device" is a constraint worth writing in
  those words if it's true — it makes an analytics SDK a spec violation rather than a judgement
  call.)
- **Backup/export/restore — needed?** If yes, the backup row of the follow-ups applies. Build the local
  export/import fixture first, cloud sync on top of it (the platform skill's storage and cloud reference
  covers the how).

The platform skill's overlay adds its automatic-backup question here.

### 8 · Platform fit — ask the platform skill's device-capability questions here

Which sensors, location, camera and microphone, radios, notifications, background execution and
file access the app needs, classified as essential or enhancing, with the reasoning recorded in the
spec. The platform skill's overlay words the question and what each classification decides.

### 9 · What is the one thing this app must never get wrong?

Ask it as: *"What's the worst thing this app could plausibly do to whoever uses it?"* Then turn the
answer into a single named invariant, phrased so a subagent could check it.

Real examples from the corpus, all of which became load-bearing test assertions:
- *Emergency content renders verbatim — never paraphrased, summarised, or passed through an LLM.*
- *Every alert arm may escalate; no arm may de-escalate.*
- *An alert the user learns to dismiss destroys the channel that has to carry the real CRITICAL —
  prefer a missed CAUTION to a spurious HIGH.*

If the app genuinely has none, say so explicitly in the spec rather than leaving the section blank —
"no safety-critical invariant" is itself a decision. If it has one, it gets restated **verbatim** in
every audit prompt and every fix-agent dispatch from then on (SKILL.md house rules).

### 10 · Who gets the app, and how?

Only you, installed directly · a handful of named people · a public beta page · an app store ·
undecided.

This single answer decides:
- **whether live credentials may be baked into the build.** Personal, non-distributed builds may do
  this deliberately — but a public releases page *is* a distribution channel, informally or not.
  See the boundary in the platform skill's storage and cloud reference.

The platform skill's overlay adds what else this answer decides on its platform: which distribution
identity is needed, signing, and whether release-mode builds are on the critical path from day one.

---

## Dynamic follow-ups — generate these from the answers

After the core ten, generate the next round yourself. The trigger table below is the starting set,
not the limit; add any question where a wrong guess would be invisible in a demo. The platform
skill's overlay adds its own trigger rows (watch, background operator, kiosk, native code, runtime
permissions).

| An answer of… | asks next |
|---|---|
| **AI/LLM** | Routing rules between models? What's never sent? Streaming or batch? What does a refusal, a timeout, and a truncated response each look like on screen? Cost ceiling? |
| **The app generates content** | Who pays: a key in the app, or the person's own AI app? What voice, and is there a hand-made example to match? What may it never write? (`ai-features.md` §1) |
| **On-device model** | How big is the download, and over what network? Where is it cached, and is integrity verified? What does the app do while it downloads, and if it fails halfway? |
| **Sensitive data** | Encryption at rest? Passphrase — user-supplied or derived? What's the recovery story if it's forgotten? Who else physically handles the device? Is a demo/fixture dataset needed for testing — and is fabricating data about a real person acceptable here? (In the corpus, it was not.) |
| **It holds the person's own files or media** | Which kinds must work? What happens with a format the device can't open, or a damaged file: refuse it, keep it and say so, or play what it can? How do files get in (picked, sent from another app, watched folder) and out? What happens to the original after an import? |
| **Backup or restore wanted** | Where does it go, by name, and does that service limit file size or total space? How big can the data get? After a restore on a new device, does it carry on with the old backup or start a new one, and is the old device still in use? What is needed to open a backup, and what if that is lost? |
| **It locks, or hides content** | What may go on while it is locked (long jobs, playback, notifications), and what may those show? Are screenshots, the app switcher and casting allowed? Is there a second way in, and what happens after repeated wrong tries? |
| **A promise about the network** ("offline", "nothing leaves the device") | Which parts may connect, to what, and for what? Does the promise cover code inside libraries that the app never calls? Ask before choosing libraries: a strict yes rules some out |
| **Sync / multi-device** | Which side owns the data? What happens when they disagree? Does a newer client have to talk to an older one — and if so, does the wire format depend on any type that can be renamed? |
| **Two people share it** | What does each see of the other's, and who decides? Who acts at each step, and what does the other see meanwhile? How quickly must one device follow the other? (`product-ux.md` §8) |
| **A long questionnaire or setup** | Which questions are needed before first use, and which can wait? In what order? Is there a fast path for repetitive parts? Propose the order and the presets, and let them correct those (`product-ux.md` §3) |
| **LAN / discovery / accessory** | Real device required for testing — confirmed? What's the manual-address fallback for emulator work? What does "the thing went away" look like, and how long before the app gives up? |
| **Named safety invariant exists** | What's the automated test that proves it? What's the observable symptom if it's ever violated? Does any module get to opt out? |
| **Distributed beyond you** | Crash reporting — wanted, or forbidden? Privacy policy needed? |
| **It will be updated after the first install** (almost always, "only me" included) | How does a new version reach each person, and does everyone have the account that route needs? Does another app of theirs already do this? Is there a key or account without which updates stop, and where is its second copy? |
| **Any UI at all** | What does the person call the main things in it? Those words go on the screens (`product-ux.md` §2). What does every screen show with *no data yet*? (Empty states earn their place here — the corpus's rule is that a value computed from nothing must never render as a finding, and an empty first install is the cheapest possible test of it.) |
| **Any failure path at all** | When something doesn't work, what does the user see? A button that does nothing with no explanation is treated as the worst failure mode in this corpus, worse than an error message. |

Two questions to settle at the end of *every* interview regardless of answers. Each is its own question:
not a line in the spec's approval, and not a list you drafted that they never saw apart from the spec.

1. **"What should this app never do?"** (`C1`) — collected as a list, it goes into the spec verbatim. The
   corpus example: *"No cloud sync, no account, no analytics, no crash reporter. No streaks, badges,
   congratulation or encouragement to do more."* Every one of those has since prevented a
   well-intentioned wrong feature.
2. **"What's already decided that I shouldn't re-open, and does another app of yours already do part of
   this the way you like?"** (`C2`) — carried into the spec as an *"Answered, so nobody re-opens it"*
   section. Without it, every new session re-litigates the same three architecture choices. The second half
   saves research: in one project a backup and update route was designed, approved and then replaced the
   same day, because the person's other app already had a better one and nobody had asked.

---

## Optional · Personas — only when the user asks

Run this when the user asks for personas, or says the app is for "people like…" and wants the
design checked against them. Don't add it unasked: it is six more questions.

A persona is a short, made-up description of one kind of person the app is for — enough to settle
"would this person understand this screen?" without asking the user every time. Most useful when
the app is for more than one kind of person, or for people unlike the developer.

**Ask, don't invent.** Personas made up from nothing describe the developer's guesses. Ask these
in batches of two to four, with options and a suggested default, like the core questions:

1. **Who do you have in mind?** Real people are the best starting point — the user, their family,
   their customers — described by role, never by name. ("Me", "my partner", "my parents", "people
   at my gym".)
2. **How should they differ?** Offer the dimensions that matter for this app and let the user pick:
   age, situation (job, health, family), experience with what the app does, comfort with
   technology, money, which devices they own, and where and when they would use it.
3. **Should one of them match you closely?** If the user is also a real user, say yes — it gives a
   persona whose answers can be checked by asking.
4. **Whose needs win when they conflict?** Name one primary persona. Then ask who sets the floor —
   the person the app must still work for (oldest phone, least time, least comfortable with
   technology).
5. **Who is it not for?** One or two anti-personas stop features drifting toward people the app
   was never meant to serve.
6. **For each, what are they trying to get done, and what would make them give up?** One sentence
   each. The "give up" answer is usually the more useful one.

**Then draft and play back.** Write three to five personas: a plain, common first name; one line on
who they are; their situation; their devices; their goal in one sentence; what they need from the
app; what would make them quit. Add a one-table summary so they can be compared at a glance.
Show it, ask what is wrong, and adjust. Users correct personas readily — names that feel too
specific, details that feel too personal — so expect one round.

**Rules.**

- **Personas are composites, not records of real people.** No real names, and no real health,
  money or family details, even when the user supplied them as the starting point. A persona can
  be *like* the user's spouse without being her.
- **Record them in `docs/PERSONAS.md`**, with the primary persona marked and a short "design
  consequences" table: which decisions each persona drove.
- **Use them afterwards.** In design reviews ("would the floor persona find this?"), in tie-breaks,
  and as the basis for synthetic test data — one fixture dataset per persona, never real data.

---

## Closing the interview

Play the answers back as a compact summary — one line per question — and get an explicit
confirmation before writing `docs/APP_SPEC.md`. **Mark what you inferred and what you decided for them,**
and put those lines first: they are the ones that can be wrong. Corrections at this point are free; the
same correction after Phase 3 is a rewrite.

**Approving the spec doesn't replace the playback.** The spec is long, and an assumption in the middle of it
reads like a fact. The playback is short enough to disagree with.

Record the yes on the `Playback` row (state `Confirmed`, and where they said it), then run the check (The
interview record, above). It must exit 0.

Then hand off to `lifecycle.md` Phase 1.

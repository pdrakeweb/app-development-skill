# The Design Phase

Design sits between the spec and the plan: **Phase 1b**. The spec says what the app is; design
decides what it looks like and how it is themed; the plan then orders the build. Doing it after the
plan means re-planning, and doing it after implementation means the design review finds structural
problems that a mockup would have caught for free.

It is numbered `1b` rather than renumbered into the sequence so that every existing "Phase 4"
reference in this skill stays correct.

The platform skill's overlay of this file adds its design system's colour roles, theme-generation and
review tooling, and the commands for turning findings into device tests (e.g. for Android,
`android-app-development:design-phase.md`).

**Contents**

- [1 · When this phase applies](#1--when-this-phase-applies)
- [1a · The design specification](#1a--the-design-specification) — feel, words, layout, pace, failure, look
- [2 · Design tokens first](#2--design-tokens-first) — and why the design system's stock roles alone are not enough
- [3 · Mockups and the feedback loop](#3--mockups-and-the-feedback-loop) — generating options, converging on one
- [4 · Generating the theme](#4--generating-the-theme) — seed colour to scheme
- [5 · Contrast is a test, not an opinion](#5--contrast-is-a-test-not-an-opinion)
- [5a · The UI elements catalogue](#5a--the-ui-elements-catalogue) — a suggested set, the app's own elements, built first
- [5b · Designing each screen change](#5b--designing-each-screen-change) — the steps every feature follows before code
- [5c · Pictures, flow openings and halos](#5c--pictures-flow-openings-and-halos) — drawn from the tokens, placed so text still reads
- [6 · The design review](#6--the-design-review) — the council-over-screenshots method
- [7 · Turning findings into tests](#7--turning-findings-into-tests)
- [8 · Tooling](#8--tooling)

---

## 1 · When this phase applies

Run it when **any** of these is true (intake Q2, Q3, Q5):

- the app has more than two screens;
- colour carries meaning rather than decoration — an alert ladder, a state indicator, anything where
  the palette is a safety mechanism;
- it ships to more than one form factor, or to a screen the user cannot control the lighting of;
- the user asked for a particular look, or said "make it not ugly".

**Skip it** for a single-screen utility with the platform's stock design system and no semantic
colour. Say you are skipping it and why, rather than silently omitting it — a later "why does this
look like a default template" is a design decision nobody recorded.

At novice levels this phase is where the user contributes most usefully: **people who cannot review
an architecture can absolutely review a picture.** Weight the interaction accordingly
(`user-calibration.md` §9).

**The phase produces four things, in this order,** and all of them are used for the rest of the
project, not only at the start:

1. `docs/DESIGN_SPEC.md`, the design specification (§1a);
2. `docs/DESIGN_TOKENS.md` (§2), the mockups and a named design of record (§3);
3. the theme and its contrast test (§4, §5);
4. `docs/DESIGN_PROCESS.md`: the UI elements catalogue (§5a) and the steps each screen change
   follows (§5b).

---

## 1a · The design specification

`docs/DESIGN_SPEC.md` comes first, after the spec and before tokens or mockups. It says how the app
should feel and behave on screen, in rules a later session can apply without asking. **Trace every
rule to something the owner said**, quoted with the date. A rule with no source is a guess, and it gets
argued with later.

| Section | What it holds |
|---|---|
| **Feel** | Three or four words, each with a line on what it means here and what it rules out ("calm: one thing asks for attention at a time") |
| **Words** | A say / never-say table for this app's terms, and the house wording rules: a title on every section, no paragraph without a title (`product-ux.md` §2) |
| **Layout** | What leads a screen, what folds, how long lists are cut, where sensitive content goes (never front and center) |
| **Pace** | How much a screen asks at once, and when the app waits for the person |
| **Failure** | How an error, an empty state and a slow step look and what each offers next (`product-ux.md` §6) |
| **Look** | The direction in words, before any mockup: density, light or dark, plain or decorated |

The mockups (§3) are judged against it, and every later screen change starts from it (§5b).

---

## 2 · Design tokens first

`docs/DESIGN_TOKENS.md` comes before any mockup. It is the vocabulary the mockups and the code both
speak, and writing it first stops the mockup from encoding decisions nobody made.

It holds: the palette with every colour named by **role**, light and dark, the type roles, the
corner radii, the spacing scale, the minimum touch target, the treatment of a card and of each button
kind, and a *"rules that are not decoration"* section stating what form does when colour
carries meaning — so the meaning survives a glance, colourblindness, and bright sun.

### The design system's stock colour roles are not enough on their own

This is the highest-value lesson in the corpus's design work, and it is not obvious in advance.

In `panel-remote`, a single stock role of the design system ended up carrying the control keys,
the settings cards, and a progress track at the same time. Those want **opposite things** in a
high-contrast palette: a key should be a dark slab with light content, while a card must stay light
so its dark text reads. One role cannot be both, and the attempt produced either washed-out keys or
invisible card text depending on which way it was pushed.

The fix is a **semantic token set of your own, alongside the design system's scheme** — a small
immutable set of named colours (key fill, key content, pressed fill, pressed content, border)
supplied to the UI through the platform's theming mechanism. The platform skill's overlay shows the
concrete form.

Two things this buys, beyond fixing the collision:

- **Each palette can state its own control contrast, and that becomes checkable** (§5). A stock role
  shared by three purposes cannot be asserted about meaningfully.
- **The name says the job.** `keyFill` cannot drift into meaning something else the way the shared
  role did.

**Rule:** when one stock role is being asked to serve two purposes that would diverge under any
palette you might add later, split it out as a named semantic token now.

---

## 3 · Mockups and the feedback loop

The loop that works: **generate several distinct options → get reactions → converge on one → name it
the design of record.** Not one polished proposal, and not twelve.

### Generate options, not a proposal

Produce **three to five genuinely different directions**, not variations on one. Static HTML pages
work: one per direction, each with a screenshot, shown side by side so they are compared at a glance. Each should be
defensible and take a different position on the thing the app is actually about — density vs
calm, chrome vs content, dark vs light, literal vs abstract. A single proposal gets rubber-stamped;
five near-identical ones exhaust the reviewer.

Show each option:

- on the **primary surface** and one **secondary** one, so layout is being judged, not just palette;
- in the **worst realistic state** — no data yet, the longest label, an error — because that is
  where designs fail and where a mockup is cheapest to change;
- at the **real target size**, on each device class that ships (intake Q3).

### Mock up pictures from the same drawing the app will use

When the app draws its own pictures (§5c), the mock-up must show what the phone will draw, not an
approximation.

- **Port the drawing one to one into SVG,** in one shared script that every mock-up page loads, with
  the real palette tokens. A change to the drawing then changes every mock-up.
- **Render each page to PNG at twice the size** with a headless browser (Chrome and Edge both have
  `--headless --screenshot`), and keep the HTML and the PNG together in the mock-ups folder.
- **Look at your own renders before the owner does, and iterate.** In the reference implementation
  this caught four faults before anyone else saw them: a header picture so large it ran over the cards,
  a white silhouette that became a shapeless blob, a picture under a button's words, and glows that
  washed out the next avatar.
- **Show placements as options, with a recommendation,** and build only what the owner picks. If the
  session can't attach files, give the saved paths.

### Get reactions the useful way

Do not ask "which do you like?" Ask questions whose answers are actionable:

- *"Which of these would you be happy looking at for an hour?"*
- *"Point at anything that looks like it does something it doesn't."*
- *"Which one is wrong, and what makes it wrong?"* — rejection is more informative than approval.
- At novice levels, offer the ELI5 frame: *"these are the same app wearing different clothes;
  nothing here is decided yet."* (`user-calibration.md` §10)

**Record what the rejection was about, not just which one lost.** "Too busy" is a token decision —
spacing and type scale — that will otherwise be re-litigated at implementation.

### Converge and name the design of record

The owner picks one or blends several. State what it borrowed from the others, keep the result as the
**design of record** page, then write the decision down. **State explicitly which artifact wins when
the mockup and the spec text disagree.** A split that works: the spec wins on behaviour, the design of
record wins on look. Unresolved, that ambiguity resurfaces as "the app doesn't match the design" once
there is code to compare against. Record it in the spec, and open an ADR if the choice constrains the
architecture (a kiosk layout, a locked orientation, a custom control surface).

Then update `DESIGN_TOKENS.md` from the winner. Once it is recorded there and the screens are built, the
other mockups are history; the token file and the design of record are not.

### The design of record is an acceptance test

**Until a screen is built, its approved mockup says what "done" looks like.** Put a screenshot beside the
mockup, screen by screen, before calling it finished. **Why:** a build can use the chosen palette and still get
the hierarchy wrong: small titles and dense text where the mockup had large headings and white space.

- **Compare hierarchy first,** then spacing, then colour. A build often gets the palette right and the sizes wrong.
- **Study supplied inspiration for layout and flow,** not only colour.
- **List the screens the mockups don't cover,** and say which approved one each follows.
- `product-ux.md` has the rules between a token and a screen, and the self-review to run.

---

## 4 · Generating the theme

Do not hand-pick hex values. Generate the scheme from a **seed colour**, then adjust. Prefer a
programmatic route in an agent workflow, because it is reproducible and diffable; the platform
skill's overlay names the tools.

### Plan for more than one palette

`panel-remote` ships three — a default dark, a **high-contrast** variant for bright sunlight, and a
**night** variant that preserves dark adaptation — selected by an enum passed to the theme, which
supplies both the semantic tokens (§2) and the design-system scheme for the chosen palette.

**Structure the theme as swappable from the first commit even if you ship one palette.** In the
corpus this arrived as a design-review finding — *"single fixed dark theme has no sunlight-legible
variant"* — and retrofitting it meant touching every screen. A `palette` parameter that only ever
takes one value costs nothing now and is the whole migration later.

Dynamic colour (where the platform derives the palette from the user's wallpaper — e.g. Android's
Material You) is a separate decision: it hands the palette to the user's wallpaper,
which is delightful for a consumer app and disqualifying for anything where colour carries meaning.
Decide it here, explicitly.

---

## 5 · Contrast is a test, not an opinion

**The highest-leverage thing in this phase.** Contrast is arithmetic, so assert it in a unit test
rather than arguing about it in a review.

Compute the WCAG relative-luminance ratio for **every foreground/background pairing the app
actually draws**, per palette, and fail the build below threshold:

| | Body text | Large text | Icons, controls, focus rings |
|---|---|---|---|
| **AA** | 4.5:1 | 3:1 | 3:1 |
| **AAA** | 7:1 | 4.5:1 | *no AAA tier exists — 3:1 stays the bar* |

Text thresholds are WCAG 2.2 SC 1.4.3
(<https://www.w3.org/WAI/WCAG22/Understanding/contrast-minimum>) and 1.4.6
(<https://www.w3.org/WAI/WCAG22/Understanding/contrast-enhanced>); "large" means 18pt, or 14pt bold.
**Icons and controls are a different criterion with no enhanced tier** — SC 1.4.11 Non-text Contrast
(<https://www.w3.org/WAI/WCAG22/Understanding/non-text-contrast>) asks 3:1 of every UI component and
meaningful graphic against what sits next to it, regardless of size. Folding icons into the
large-text column invents an AAA icon rule that does not exist and hides the 3:1 obligation on
controls that are neither large nor text. The platform skill's overlay notes how its own
accessibility guidance states the text pair.

Hold a high-contrast palette to **AAA**, not AA. The corpus's reasoning is worth keeping: in an
office the only cost of raising contrast is raising contrast; on a device used in bright sun or in
the dark, the cost of getting it wrong is someone unable to read the screen when it matters.

Two things this test catches that a screenshot review does not: a palette variant nobody
screenshotted, and a token pairing that only occurs in a state nobody reached. It runs as a plain
unit test with no device.

Be honest about what it proves: it is arithmetic on colour values, not a measurement of a screen in
a room. It is a floor, not a substitute for looking at the thing on real hardware in real light.

At the least, test body and secondary text on the background and on a card, and the text on the accent
colour. **The test wins over the token table:** when they disagree, change the token, never the test.

---

## 5a · The UI elements catalogue

**Name every reusable element before any feature screen is built, and build those elements first.**
The catalogue is a section of `docs/DESIGN_PROCESS.md`, made alongside the mockups (§3): the
directions try the elements out, and the design of record shows every needed one in all its states.
Each entry has:

| Field | Example |
|---|---|
| **Name** | Timeline rail |
| **The need it serves** | Show things in time order, with what is next standing out |
| **States** | Empty, one item, many, the current item, a past item |
| **Decision** | Needed, later, or not for this app |
| **Where it lives in code** | One shared components file, so a search for it lands in one place |

Fill it in two passes: the suggested set below, then the elements only this app has.

### Pass 1 · Go through the suggested set

**Decide every element in every group:** needed (design it now), later, or not for this app. Write
the decision down, even "not for this app", so the next session doesn't re-ask. **Why:** a catalogue
drawn only from the first mockups holds what those screens happened to need. The second feature then
invents its own toggle row, and the third invents another.

| Group | Suggested elements |
|---|---|
| **Structure** | Page scaffold with title and back; flow opening page (§5c); hero or next-up card; standard card; locked card (content not open yet); section header with a hairline and at most one action; divider; bottom bar or navigation; sheet; dialog |
| **Type and labels** | Display title (with an accent word, if the look has one); card title; eyebrow or kicker (a small label above a title); body; caption; bullets; banner or notice |
| **Navigation** | Row with a chevron; list of rows; menu; tabs or segmented control; a title that opens a jump-to list |
| **Input and choice** | Buttons: primary, secondary, small, text link. Icon action and compact icon action. Option card (icon, title, one line). Single-choice and multi-choice rows. Toggle row. Checkbox row. Answer tiles. Chips in a frame, with select all. Text field, single and multi-line, with a greyed example. Type-ahead. Slider or scale (least to most). Date and time pickers. Rating row |
| **Status and progress** | Progress bar with time remaining; segmented progress; stepper or status ladder; spinner that says what is happening; done mark; badge or count; empty state; error state with retry; offline, or waiting on someone else |
| **Time and sequence** | Timeline rail with nodes (next, later, done, locked); a strip of periods (weeks, months, a year); calendar; countdown |
| **Grouping and density** | Fold row with a count (now, later, done); a section that folds to one row with a check; key and value rows; pill or tag; avatar or ownership mark (mine, shared, theirs), with a halo over pictures (§5c) |
| **Content** | Message bubble (something to send, or something said); quote or reflection block; thumbnail grid; media viewer; hidden or blurred content with an unlock; image placeholder; an illustration drawn from the tokens, and its small placements beside or behind a header and in a hero card's corner (§5c) |
| **Feedback** | An inline status line, a check on the button, an error next to its control; a pop-up message only where unavoidable, dismissible and clear of the navigation (`product-ux.md` §6); a confirmation that states the cost; a what's-new card; a permission-refused row with retry |

### Pass 2 · Invent the elements only this app has

Read the intake answers and the spec, and ask:

- **What are the app's core objects?** A workout, a trip, a recipe, a delivery. Each gets a card or
  row designed for it, not a generic list row.
- **What are its key moments?** First run, a reveal, finishing something, sharing. Each gets an
  element that marks it.
- **What does the person send, receive, reveal or track?** Each gets its own element: a bubble, an
  envelope, a meter.
- **What is the one signature element that makes the app recognisable?** Design it on purpose,
  rather than letting a default stand in for it.

Name each invented element and give it the same fields as the rest: need, states, decision, place in
code.

### Then build them

- **Every needed element, suggested or invented, appears in the design of record in all its states,**
  and is built as the plan's first slice, before any feature screen. Screens are then assembled from
  them.
- **"Later" elements stay listed,** so a feature that needs one picks it up instead of inventing a
  rival.
- **Grow it on purpose.** A screen may make a new element only when nothing in the catalogue fits. It
  moves into the shared file and gets an entry once a second screen uses it.

**Why:** a screen built from named elements matches its neighbours without anyone comparing them. In
the reference implementation the catalogue was written after the fact. Choosing elements for a screen
meant searching a components file, where a catalogue made at the start would have made it a lookup.

---

## 5b · Designing each screen change

**Every feature that changes what is on screen designs it first, before code.** Write these steps
into `docs/DESIGN_PROCESS.md` beside the catalogue, and point to them from `CLAUDE.md` as a worker rule
("Design anything on screen first", `parallel-development.md` §3).

1. **Read the sources, in order:** the design spec, the tokens, the design of record, the past
   decisions for this area, then the screen's own entry in the spec and its neighbours'.
2. **Take stock of the screen.** Sort its content into:
   - **Now:** open, and first.
   - **Later:** folded, with a count.
   - **Done or past:** folded, with a count, still reachable.
   - **Nothing left:** a check mark; the section may fold away.

   Long lists never show whole by default. Sensitive content is never front and center.
3. **Choose about three elements by name from the catalogue,** and say why each fits. Prefer ones the
   neighbouring screens use: matching them is the point. A new element only when nothing fits (§5a).
4. **Build only from the tokens:** theme colours and type roles, nothing hard-coded. The contrast
   test wins. One primary button per screen.
5. **Record the look in the screen's spec entry,** naming the elements. Unit-test the pure logic behind
   the layout (what counts as now, later and done; the labels; the counts) as functions beside the
   screen's code.
6. **Tell the owner which elements you chose and what to look at** once it is released, when the
   session can't see the screen itself (a Feature Worker without its own emulator,
   `parallel-development.md` §3).

**Why:** in the reference implementation, a list of messages for the person to send shipped correct
but unstyled. The owner called it "just a bunch of lines of text collapsed together". Redone with these
steps (a timeline rail, a small label above each item saying when, each message in a bubble, later and
done items folded with counts), it was right in one pass.

---

## 5c · Pictures, flow openings and halos

Owners ask for graphics: "an attractive splash page for the flows", "the logo somewhere", "smaller
versions beside the headers". These rules come from doing that in the reference implementation.
Each picture is an element in the catalogue (§5a), and its placement is mocked up from the same drawing
before it is built (§3).

### Draw illustrations in code, from the palette tokens

- **Draw with the platform's vector canvas, coloured by role tokens** (accent, second accent, surface,
  line, track, background), not as bitmaps. One drawing then suits every palette, light and dark.
- **Build them from a small kit of shapes:** a soft radial glow, a dashed orbit, drifting dots, a
  glowing orb holding the app's mark, paper cards with bars for text, sparkles.
- **One picture per meaning, reused wherever that meaning appears:** pairing two devices, answering
  questions, planning, recovering a lost device.
- **They are decoration.** Hide them from screen readers; the page title says what the page is.
- **The logo appears inside the app only.** Never on a discreet launcher icon, in notifications or in
  the recent-apps view.

### Flow opening pages

A named element: the logo (mark and name) centred at the top, a picture about 230 dp or points tall,
the flow's name as an eyebrow, a large display title, at most three short points each beside an icon,
one primary button, and Back to leave the flow.

- **Only when the flow starts from its beginning.** A flow resumed, reopened or already under way
  opens where it was. **Never end a flow on one.** An opening page starts a flow and never stands
  between the person and the app afterwards, which keeps it consistent with "no dead ends" and
  "saving returns straight home".
- **A flow that already has an intro page gets the picture on that page,** not an extra page. The page
  right after the app's own welcome gets none.
- **Nothing happens until the button.** A pairing code's expiry starts after "Show the code"; the
  camera permission is asked after "Scan the code"; an expensive step starts after "Start".
- **Put "does it show" in small pure functions** beside the screen's code, with a unit test for each
  condition: a fresh start shows it; resumed, under way, opened on a sub-section or already attempted
  doesn't. Keep each flow's words in one place.
- **A new page at the start of a flow breaks the scripted journeys that walked it** (`testing-and-bugs.md` §3a).
  Update them in the same change.

### Small pictures on ordinary pages

Three placements worked. In each, **a picture under text is faint, and the contrast test still wins**
(§5).

| Placement | How |
|---|---|
| **Behind a page's title** | Small, top right, at about half strength, fading out to the left and toward the bottom. It stops above the first card. **Why:** the first try, large and at full strength, ran into the cards and crowded the avatars |
| **In the corner of a coloured hero card** | A see-through white version: each colour role maps to white at its own strength (accent about 40%, second accent 80%, surfaces 15%, lines 40%), so the shapes survive. Fade its inner side so it never sits under the card's words or button. It follows the card's current step. **Why:** a flat white silhouette became a shapeless blob, and unfaded it lowered the button's contrast |
| **Beside a card title on a secondary page** | Small (about 100 by 70), in full colour |

### Halos behind avatars and icons over pictures

Give avatars, initials and icons that sit over a picture a soft radial halo in the page's own background
colour, so they don't get lost in it. **Use one halo behind the whole group,** not one per circle:
separate glows washed out the neighbouring circle where they overlapped.

---

## 6 · The design review

Once screens exist, review them. This is the **post-build** half of the phase and it belongs
alongside the Phase 5 audit — a code audit and a design review find disjoint defect sets.

The method that produced the corpus's best design output is a **council over screenshots**.

### Capture first

Screenshot **every reachable screen** on each target form factor, through the real app, and record
them as a numbered inventory with the device, resolution, density, orientation and OS version stated
per device. The platform skill names the script that gets the app up and the screen-capture command.

Cover the states, not just the screens: empty, loading, connected, error, mid-edit with the keyboard
up, and each orientation.

> **Name the debug-build artifacts explicitly, inline.** A debug overlay, an fps counter, a test
> pattern, a simulator transport tag — all of these look like design defects to a reviewer who
> doesn't know they aren't shipped. The corpus's inventory calls them out at the top *and* wherever a
> finding depends on telling them apart. Without that note the review generates confident findings
> about UI that does not exist.

Record what you could **not** capture and why. A gap named is a gap; a gap unnamed reads as coverage.

### Three seats, then cross-examination, then a judge

If the **`council`** skill is installed, this is exactly its shape (`user-calibration.md` §11).
Seats that worked:

| Seat | Owns |
|---|---|
| **Visual Design** | Hierarchy, spacing, type, colour, consistency, brand coherence |
| **UX / Usability** | Task completion, discoverability, error recovery, visibility of system status |
| **Platform** | Fidelity to the platform's design system and conventions: adaptive layout, system insets, touch targets, system gestures, text input (the platform skill's overlay lists these for its platform) |

Run it in three rounds:

1. **Independent** — each seat reviews the full set without seeing the others.
2. **Cross-examination** — each seat receives the others' findings and **must name and either rebut
   or concede at least one specific claim.** This step is not ceremony. In the corpus it caught a
   critic's claim of three inconsistent button styles, which on re-checking the source was one
   button captured in a ripple/pressed frame. Screenshots of transient states — ripples,
   focus rings, IME animations — are misread as design defects, and cross-examination is what
   catches that before it reaches the verdict.
3. **Judge** — sees the full transcript but **not** the screenshots, and synthesises one prioritised
   list. Withholding the images is deliberate: the judge rules on the strength of the argument, not
   on a fresh impression.

### Corroboration is the severity signal

**Weight a finding by how many seats reached it independently, by different methods.** A defect
found by visual inspection *and* usability heuristics *and* platform diagnosis is the strongest
signal this format produces; a single-seat observation is a suggestion.

Grade P0 (release-blocking) / P1 / P2 / P3 (polish), and give every finding: the screenshot
filenames it rests on, a concrete fix naming the actual API, an effort estimate, and **which seats
raised it**.

### Two sections that earn their keep

- **Ruling on any severity disagreement.** When two seats grade the same thing differently, rule
  explicitly and say why. The corpus's example: a disabled primary button filed P3 (low contrast) by
  Visual and P1 (primary action fails silently) by UX — ruled **P1**, with the contrast observation
  folded in as a symptom of the same missing-validation gap rather than a separate finding.
- **"Needs a product decision, not a design fix."** Some findings' size depends on an unanswered
  product question. In the corpus, two P0 layout defects were either a multi-week adaptive rebuild
  or a one-line orientation lock depending on whether phone was genuinely a shipping form factor —
  which nothing in the app or its docs settled. **Flag it and refuse to estimate until it is
  answered**, rather than guessing and estimating the guess.

Also worth a line: **anything deliberately not a defect.** The corpus notes that the absence of a
bottom navigation bar was architecturally correct for a three-route app and was raised only for
completeness. Without that note the next reviewer files it again.

---

## 7 · Turning findings into tests

A design finding that is only prose regresses invisibly. Convert each P0/P1 into a numbered scenario
in `tests/` in the normal Phase 4 format — SETUP / STEPS / EXPECTED / VERIFY / PASS/FAIL
(`lifecycle.md` Phase 4).

Design findings are more testable than they look:

| Finding | Becomes |
|---|---|
| Controls overlap in compact-height landscape | Force the window size, dump the UI, assert no two control bounds intersect |
| Touch targets below the minimum | Assert every interactive node's bounds are ≥ the stated size on both axes |
| Panel wastes space on a tablet | Assert the panel's measured size differs between compact and expanded windows |
| A dropped connection can read as live | Assert the state treatment is present and persistent after the failure is injected |
| Contrast | The unit test in §5 — no device needed |

You do not need a second emulated device to test a compact-height window: reshape the current one's
window size and density, and reset both afterwards in the scenario's cleanup step. That technique is
what makes adaptive-layout findings cheap to regression-test; the platform skill's overlay gives the
commands.

---

## 8 · Tooling

| Tool | Use it for | Notes |
|---|---|---|
| **Claude Design** (`/design`) | Generating and iterating mockups as artboards on one canvas | Best fit for §3. Publishes a canvas the user can pan/zoom, and where saving is enabled, edit directly — which turns "give feedback" into "move the thing". Screen flows and multiple options side by side are exactly its shape |
| **`council`** | The three-seat design review in §6 | Optional; without it, run the three seats as sequential passes yourself and keep the cross-examination step |

The platform skill's overlay lists the theme-generation, adaptive-layout and audit tools for its
platform.

**Claude Design is the right tool for mockups and the wrong tool for the theme.** It produces HTML
artboards, not the platform's own theme objects — so use it to decide *what the app should look
like*, then generate the actual theme from a seed colour (§4) and hand-write the semantic tokens
(§2). Treating an artboard's CSS as a source of truth for the platform's theming is how a design
ends up approximated rather than implemented.

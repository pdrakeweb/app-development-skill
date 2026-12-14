# Engagement: Gentle Rewards and Features That Bring People Back

For deciding how an app brings people back and marks their progress: what the research supports, what
backfires, a catalogue of small rewards, and engagement features that aren't rewards at all. Read it before
proposing anything meant to raise use, and before adding a notification, a streak, a badge or a celebration.

**Where it comes from:** a deep-research pass over psychology, digital-health and relationship research
(citations below), then two pieces of work on one private app that people use together: a "gentle rewards"
layer, and eight features chosen from the research. All of it shipped; the owner reviewed every screen.
The timings are starting points. Rules marked **Default** are taste: start there, and let the project's owner
change them in `docs/DECISIONS.md`.

**Contents:** [1 · Aim for effective use, not maximal](#1--aim-for-effective-use-not-maximal) ·
[2 · What backfires](#2--what-backfires) · [3 · Ground rules](#3--ground-rules) ·
[4 · Gentle rewards](#4--gentle-rewards) · [5 · Engagement that isn't a reward](#5--engagement-that-isnt-a-reward) ·
[6 · How to choose and build them](#6--how-to-choose-and-build-them)

---

## 1 · Aim for effective use, not maximal

- **Effective engagement is enough use to reach the app's outcome** (Yardley et al. 2016; Perski et al. 2017).
  Define success as the outcome, the thing done in real life, never opens, minutes or daily users. An app
  need not measure use at all.
- **What has large measured effects is rarely an app trick:**
  - **If-then plans made in advance** ("when X, I'll do Y": Gollwitzer & Sheeran 2006, d = .65).
  - **Peaks and endings:** people remember the best moment and the end; duration barely matters (peak-end
    meta-analysis, Alaybek et al. 2022, r = .58).
  - **Anticipation and savoring:** looking forward is itself a pleasure (Kumar, Killingsworth & Gilovich
    2014); savoring interventions show g ≈ .5.
  - **Someone who expects you:** supportive accountability (Mohr et al. 2011). Guided digital health
    programmes finish about 12 points more often than unguided ones (Musiat et al. 2022).
- **Shared novelty brings people closer** when an app is used together (self-expansion: Aron; Reissman et al.
  1993; Coulter & Malouff 2013).
- **Looking back helps when the memory is vivid** (Bazzini et al. 2007). **Gratitude and enthusiastic responses
  help only when expressed** to the other person (Algoe et al. 2010; Gable et al. 2004), not when the app
  records them silently.
- **Informational praise raises motivation; expected, contingent rewards lower it** (Deci, Koestner & Ryan
  1999: +0.33 against −0.28 to −0.40). So a reward is small, unexpected and about progress, never a payment
  for doing the thing.
- **In a sensitive app, privacy is an engagement feature:** concern cuts what people disclose, and a sense of
  control drives use (Dang et al. 2021).

---

## 2 · What backfires

| Pattern | Why not |
|---|---|
| Points, badges, leaderboards | They raise quantity, not motivation (Mekler et al. 2017; Hanus & Fox 2015; Sailer & Homner 2020) |
| Streaks | A broken streak cuts later use (Silverman & Barasch 2023). Even a large vendor's own reported gains are small, +0.4% to +3.3% |
| Showing one person another's pace | It reads as "not committed" |
| Nagging | A named dark pattern (Gray et al. 2018) |
| Variable, slot-machine rewards | The popular model behind them is untested |
| More notifications | They cost attention even when ignored (Stothart et al. 2015); people switch them off at 2 to 5 a week |
| Artificial progress (a head start, "almost there") | Endowed progress and goal-gradient rest on single old studies. The Zeigarnik memory effect doesn't replicate (2025 meta-analysis) |

**One thing from that list does hold:** people tend to resume an interrupted task (the Ovsiankina effect).
Reopen a flow where the person left it.

---

## 3 · Ground rules

**Default:** these worked as the starting rules. Write the ones the owner keeps into `docs/DECISIONS.md`.

1. **Measure nothing about use:** no analytics, counters or A/B tests.
2. **Anything that reaches another person is something a person chose to say,** never a score, a pace or a
   comparison.
3. **Count what's done, never what's left** of anything hidden or sealed.
4. **No new notification without the owner's explicit yes.** An added one is generic, follows the person's
   reminder style and quiet hours, and shows no content on the lock screen.
5. **A missed step passes quietly:** no elapsed time, no "still", no "yet", no naming who is behind. Name the
   thing ("Step 2 review"), and put whose turn it is in a corner tag ("Up to <name>").
6. **Praise comes from position, never from the answer:** "Halfway." after section 2 of 4, "Last section."
   before the end. A "no" gets what a "yes" gets.

---

## 4 · Gentle rewards

All of these play only on the device that did the step, use theme tokens only (`design-phase.md` §2), and
show the end state when the system's "remove animations" setting is on.

- **Progress fills ease to their new length** (about 450 ms). A completed segment gets one light sweep
  (about 700 ms), never on first draw.
- **A check that flips to done springs in** from about 55% scale. Checks already done don't move.
- **Rating stars light left to right** about 90 ms apart, with a small zoom.
- **A chosen answer swells about 5%** on a spring, with the system's light haptic.
- **A section turn gets a settling check and one word,** by position: "Nicely done.", "Halfway.",
  "Last section."
- **Small four-point sparkles** in the accent colours: about 9 for a section turn, about 14 for an
  acceptance, more with a warm glow from the bottom for a shared milestone (about 2.4 s). Start them about
  250 ms after the tap, so they play on the next screen. Never confetti, never sounds.
- **Feedback goes on the screen the person lands on.** After a save, a closing card where they land (a check
  and "Saved. Nicely done.") fades in, holds about 2 s and fades out: not a snackbar, not a dialog. Test it for
  every kind of flow. **Why:** the owner reported "no sparkle at all" after a save. The celebration had
  played on the screen that closed.
- **An edit glows instead of celebrating.** After items are updated, the changed ones glow in the list they
  live in: an accent wash, edge and halo rising, holding and fading, about 2.6 s, once. A folded parent group
  glows instead. Pass the changed keys through short-lived shared state with a freshness window (about 4 s),
  so a later visit doesn't replay it.
- **Opening something sealed** gets a small reveal (a lid lifting in a warm glow, a few sparkles rising,
  about 1.9 s), only the first time and only on the device that opened it.
- **First setup only:** a section's first save gets a treat. Later updates stay plain.
- **Make the amount a build flag, 0 to 5** (default 3). Each level keeps what's below it:

  | Level | Adds |
  |---|---|
  | 0 | Nothing moves. Saves say "Saved." |
  | 1 | Motion |
  | 2 | Words |
  | 3 | Sparkles |
  | 4, 5 | More and longer sparkles, and a bigger treat more often |

  **Why:** the owner tunes the intensity without a code change, and tests check the gating in one place.

---

## 5 · Engagement that isn't a reward

These came from the research (§1) and shipped in the same app.

- **Something to look forward to:** before a planned event, a card with one anticipation line a day, in a
  fixed rotation.
- **Looking back:** about four weeks after an event, once, a card with its name, date, the person's rating and
  favourite moments. Another person's moments appear only if they chose to share them. It can be dismissed,
  and it expires after a week.
- **Plan it:** a time on the agreed date (chips plus "Other…"), one generic reminder an hour before, and
  "Add to my calendar" as an icon on the date. The calendar entry gets a neutral title, the date and the time
  only. In an app that keeps data on the device, that is a deliberate, recorded exception.
- **Calmer notifications:** two or more due at once become one ("A few things are waiting"), each marked as
  told, so none comes back later. Ask for notification permission at the moment it plainly helps (after a
  date is agreed), not during setup.
- **Peaks, endings and novelty in AI-written content** (`ai-features.md` §5): sometimes, about one in three
  and never twice in a row, include a first for the person, a clear high point and an ending that closes,
  without labelling them on the page. The last item of a finite series is always written as a finale.
- **A finale:** when a series ends, a look-back page (a rail of every item, ratings and moments), and, in an
  app people share, one closing line each for the others, shown only once everyone has written.

---

## 6 · How to choose and build them

1. **Research before ideas.** A deep-research pass (parallel researchers, one writer, citations) gives a ranked
   proposal: evidence × fit ÷ effort, effort as S, M or L, each idea checked against the app's invariants and
   flagged where it adds data or a notification, plus a list of what not to do.
2. **The owner picks** from the list in one multi-select question.
3. **Mock up every pick before building** (`design-phase.md` §3): one HTML page in the design of record's
   style, a phone per feature, a dashed outline around what's new, and the elements named under each phone.
   Render each phone to a PNG (a headless browser, with a query parameter that shows one phone) and send the
   images. In the evidence, the owner approved with two edits: one feature dropped, one button moved into an
   icon.
4. **Build in series,** one release each.

Lessons from building them in parallel and releasing them:

- **Branches that add rows to the same table collide.** Several features each adding a row next to the same
  anchor in a decisions log conflicted, or silently did nothing (a scripted replace without a check). Use
  distinct anchors and check every scripted edit, or add the rows in one branch after the others merge. Put
  new UI in new files rather than at the end of a shared one.
- **A change to what the AI is told needs a test run and the owner's yes** when it spends their usage. Ask
  once, with the cost and the options (a smoke run, a smoke run and the regression set, or hold)
  (`ai-features.md` §7).
- **A new synced record type must be safe for older versions:** check that their decoder keeps a record it
  can't read rather than failing, and write new optional fields only when they are set, so old records encode
  byte for byte as before.
- **A moved or renamed control breaks the scripted journey,** and every later release with it. Update the
  journey in the same change (`testing-and-bugs.md` §3a).

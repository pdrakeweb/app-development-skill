# AI Features: Apps That Generate Content

For an app whose users read something a model wrote: a recipe, a workout plan, a summary, instructions. It covers what
the person sees and how the output is kept good. Keys, hosts, streaming and on-device models belong to the
platform skill; which model to call belongs to the vendor's current documentation.

**Where it comes from:** one owner's feedback on a shipped app that generates long, structured documents. The
numbers are starting points, not requirements.

**Contents:** [1 · Decide first](#1--decide-first) · [2 · Before and during a run](#2--before-and-during-a-run) ·
[3 · The writing](#3--the-writing) · [4 · The output contract](#4--the-output-contract) ·
[5 · Variety](#5--variety) · [6 · What leaves the device](#6--what-leaves-the-device) ·
[7 · Testing without spending much](#7--testing-without-spending-much)

---

## 1 · Decide first

Ask these with interview question 6 (`intake-interview.md`):

- **Who pays, and how?** Two paths can sit side by side, and each person picks one:
  - **An API key in the app:** smooth, and costs the key's owner money.
  - **The person's own AI app:** the app shares a prompt and a context file, and takes the reply back. No key, more
    steps.
- **Does the vendor's policy allow this use?** Read it before building, for every path you offer.
- **What must never be generated,** and what must never pass through a model at all? Those are invariants
  (`SKILL.md`).
- **Is there a hand-made version today?** Keep one. It is the standard for §7.

---

## 2 · Before and during a run

- **Show the plan before spending.** One card lists what will shape the result, with one Change button. A change
  there applies to this run only.
- **Offer quality, not expense,** with cost and time as information (`product-ux.md` §7).
- **Show time against an estimate,** and extend it honestly (`product-ux.md` §6). Runs last minutes.
- **Let the person leave.** The run carries on, and they are told when it is done. The platform skill says how.
- **A dropped connection still costs money.** Count it towards the spending cap.
- **A failure is loud and whole.** Never save or show half a result as if it were finished.

---

## 3 · The writing

- **Define a voice, then show it.** Name a human register, and put one short before-and-after pair in the prompt.
  **Why:** adjectives alone ("warm, natural") didn't stop it sounding like an AI.
- **Keep two registers apart.** A recipe's introduction is flowing prose in short paragraphs. Its method is
  steps, one action each. A rule written for one spoils the other.
- **Instructions are explicit:** who does what, with what, and where. No ids, no unexplained shorthand, full links.
- **Use the app's vocabulary in the prompt, the context file, the validator messages and file names.** A rename that
  misses the prompt brings the old word back in the output (`product-ux.md` §1).
- **Names and titles are short.** Give a limit, and check it.

---

## 4 · The output contract

- **One file or block, in a stated format, and nothing else.**
- **Validate everything before it is stored or shown.** Safety rules run first, every time.
- **Keep writing checks apart from safety checks.** Tone, length and variety may send a new result back. They must
  not stop a saved one from opening.
- **One corrective turn,** naming exactly what failed. Then stop and say so.
- **Let the layout guarantee what the model may skip.** If something must be a list, make it a list in the data and
  let the page draw the bullets. **Why:** one model tier formatted lists properly and others didn't.
- **Old results keep opening** after the format changes.

---

## 5 · Variety

Repeated runs drift towards the same result.

- **Record a short shape for each result:** a handful of fixed choices. A workout plan might record intensity,
  duration, equipment and focus.
- **Require a difference, and check it.** For example, a new result differs from each of the last two in at
  least half of the tracked traits.
- **Choose topics in code,** weighted towards those not used yet, and not all in advance. Simulate many runs to check
  the spread.
- **Examples given as inspiration are not content.** Sample them at random, strip their sources, and tell the model
  to choose, not to blend them all.

---

## 6 · What leaves the device

- **Send what the task needs, and no more.** Names, places and raw answers stay behind unless the result can't be
  made without them.
- **Anything the model looks up on the web uses generic words only.**
- **Tell the person what is sent,** in one line, before the first run.
- **For the person's own AI app, suggest a temporary or incognito chat,** and say why.
- **Something a person chose to keep private stays out of the context too,** not only off the screen.

---

## 7 · Testing without spending much

Go down the list only as far as the question needs:

1. **A dry run:** build the exact request and count its tokens. Use it for every change to what the model reads.
2. **Saved replies,** through a fake or a local proxy, for the whole path in the app.
3. **One real run on the cheapest tier,** capped, for a question only the model can answer.

**Time the loop before you use it.** Write down what each step takes, in the project's testing document: one
test class, the whole suite, a dry run, the cheapest real check, one whole result on each tier. A worker
estimates from that table, and picks the cheapest step that answers the question.

- **Iterate on the tier that writes fastest,** which may not be the cheapest. Run the others once, at the end,
  on the wording that won.
- **Generate only the part in question.** A tool that sends the exact request and asks for the whole plan, but
  only the named sections written out, turns a round of minutes into one of seconds. A section written alone
  can read a little differently, so finish with one whole result.
- **A required check and a look at the writing are different things.** Say which one you're running. Queue on
  the required check; read the writing when the owner asked to, or the change is to how it reads.
- **Each round the owner reads is a whole loop.** When their reply changes the scope, update the estimate by
  one loop.

**Why:** two wording changes took 184 and 129 minutes against estimates of 75 and 60. 43 percent of that was
waiting for whole documents to be written, about 22 of them at 11 to 25 minutes each, in pairs that waited on
the slower tier. The required check took 4 minutes. Writing only the section in question took 77 seconds for
the shortest and 5.5 minutes for the longest pair.

- **Never spend the owner's credit unasked,** and never use the top tier for a test.
- **Keep the real key off test devices.** A proxy on the development machine holds it and forwards the request, so
  the app talks to the proxy and no key is ever typed into a device. The same proxy can count requests and replay
  saved replies.
- **A saved reply proves the plumbing, not the writing.** Say which one was tested (`testing-and-bugs.md`, section
  3c).
- **Compare a real result with the hand-made one,** side by side. Each improvement can quietly lose something the
  original had.
- **Read the output.** Validators don't notice dull.
- **Keep every paid result,** and show the owner the ones they asked to read.

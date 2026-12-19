# Product UX: What a First Pass Gets Wrong

What people expect a finished app to feel like: its words, flows, navigation, status and consistency.
Read it before building the first screen, and run the self-review (§13) before saying any screen is done.

**Where it comes from:** two days of one owner's feedback on one shipped app, about 430 messages, grouped
into rules. The owner never complained about the architecture. They corrected wording, flow, hierarchy and
state, and above all things fixed on one screen and left on its siblings (§1).

**How far to trust it:** one owner and one app. Most rules are ordinary good practice. Those marked
**Default** are taste: start there, say so, and let this project's owner change them. Their decision goes in
`docs/DECISIONS.md` and wins over this file.

**Contents:** [1 · Every remark is a class](#1--every-remark-is-a-class) · [2 · Words](#2--words) ·
[3 · Guided flows](#3--guided-flows) · [4 · Navigation and page structure](#4--navigation-and-page-structure) ·
[4a · Links that open the app](#4a--links-that-open-the-app) ·
[4b · Opening something that isn't ready yet](#4b--opening-something-that-isnt-ready-yet) ·
[5 · Components and hierarchy](#5--components-and-hierarchy) ·
[6 · Waiting, failure and status](#6--waiting-failure-and-status) · [7 · Settings](#7--settings) ·
[8 · Two people, two devices](#8--two-people-two-devices) · [9 · Privacy people can see](#9--privacy-people-can-see) ·
[10 · Upgrades and recovery](#10--upgrades-and-recovery) · [11 · Documents and exports](#11--documents-and-exports) ·
[12 · State and the next step](#12--state-and-the-next-step) · [13 · Self-review](#13--self-review-before-you-say-its-done)

The platform skill's overlay of this file adds its components, permissions and lifecycle events.

---

## 1 · Every remark is a class

**The most valuable section.** Almost no repeat request was about something built wrong. It was about
something fixed in one place and left in another.

- **Search for every instance before fixing one.** "This card has a text link" means all cards. Don't wait to
  be told "check the others".
- **Report in a table:** what changed, what stayed, and why. If a rule is applied only where it was reported,
  say so and list the places still to do.
- **Judgement still applies.** If the wider change would alter behaviour the owner didn't mention, list those
  places and ask.

**Check the same rule across every pair:**

| One side | The other |
|---|---|
| Screen | PDF, print, notification, widget |
| Onboarding | Settings |
| First setup | Later update of the same data |
| Preview or card | Full page |
| One person's device | The other's |
| What the screen says | What the AI prompt and its output say |

**Three changes are always sweeps:**

- **A rename** covers visible text, accessibility labels, notifications, prompts, generated file names,
  documents, docs, tests, and any script that finds controls by their text.
  - Keep code identifiers, and keep old saved data readable.
  - Never blanket-replace button verbs. Renaming a page from "Edit recipe" to "Update recipe" must not turn its
    "Save changes" button into a second "Update recipe".
- **A removal** covers presets, scale labels, intros, summaries, prompts, validators, tests and docs that
  mention the thing removed.
- **A restyle** covers every screen. List them all and mark each one. Check first that design work from other
  branches or sessions has landed.

**Then:**

- **Siblings get the same abilities.** If one area can be edited, so can the next. If the data has a category,
  some screen edits it, and a test fails when one is missing.
- **A symptom with several parts is several defects.** List each, fix each, and say which were root causes.
- **Find the cause; don't tune a number.** Changing a one-minute retry to two is not a fix.
- **Run the whole flow again after a logic change,** not only the unit. A duplicate that was fixed can return
  through another path.

---

## 2 · Words

The largest single source of feedback. Words are behaviour: specify and test them (`testing-and-bugs.md`,
section 3e).

- **Every screen, section and step opens with a title.** Text that starts with no heading is a bug.
- **Short definitive statements, then bullets. Never a paragraph.** The owner had to repeat this at least six
  times, so put it in the spec before the first screen.
- **Don't explain the obvious.** Delete "Enter your email" under a field labelled Email. The test: would a
  first-time user be lost without this line?
- **One fact, one place.** A banner, a card and a subtitle that all say the same thing are a defect. Decide which
  one owns the fact, and delete the rest.
- **One term per concept, in the user's words.** Keep a say / never-say table in the docs. Internal words
  (engine, schema, merge, sync relay) never reach a screen.
- **Say what the person gets, not what the system does.** "Getting your reading list ready", not "Rebuilding the
  library index".
- **Name the state, not the mechanism.** A group of alert switches reads "Every alert", "Some alerts" or "No
  alerts", not "All on"; a partial state can say "2 of 3 on".
- **Name the person and the action.** "Waiting for Priya to approve this expense", not "Approval pending".
- **Don't build assumptions into nouns.** "Lunch-break workout" is wrong for someone who trains at 6 p.m.
- **Titles carry context.** Use the item's own name once it has one, and "Draft 2" until then. Never an internal
  id.
- **Buttons start with a verb,** and related actions share one pattern: "Export as PDF", "Export as CSV",
  "Export now". Saving says "Save changes", whatever the page is called.
- **Round the numbers.** "About 5 minutes", not "4 min 47 s". No raw counters.
- **Calm and never shaming.** A missed day is not an error, and declining is as welcome as accepting.

---

## 3 · Guided flows

Onboarding, questionnaires and setup wizards.

- **One question per page,** two only when they belong together, under a large heading. **Default.**
- **A single choice moves on by itself;** tapping the answer already chosen keeps it and moves on. Several
  choices, free text and pickers wait for Next. **Default.**
  - **Say so before the first question.** Moving to a new page when a control changes fails WCAG 3.2.2 unless
    the person was told beforehand
    (<https://www.w3.org/WAI/WCAG22/Understanding/on-input.html>).
  - Don't move on while a follow-up the answer opened is still unanswered. Scroll it into view.
- **Save on every answer, and offer "Finish later" on every long flow.** Every optional step has Skip.
- **Back returns to the last decision,** with that answer highlighted. After a shortcut that answered a whole
  section, it returns to the shortcut, not to every item in it.
- **Always show where the person is:** progress split into sections, and a way to jump between them.
- **Give repetitive sections a fast path.** Three choices work well: all of them, a starter set, or choose each
  one. A notification setup might offer "Turn everything on", "Start with the essentials" and "Choose each
  one". You write the preset as a proposal, and the owner approves what it contains.
- **Protect custom work.** Once someone has customised a section, a stray tap on a preset must not replace it.
  Resetting is its own action, confirmed once.
- **Fill in defaults from what is known, and never overwrite an answer.** If a mapping is your guess, tell the
  owner.
- **Scales run the same way everywhere,** low to high. Don't ask two questions that are nearly the same.
- **Order by effort and sensitivity:** common and easy first, sensitive or tedious last. A health form asks name
  and height before medication. Propose the order, then let the owner correct it.
- **A pick-N question counts** ("3 of 5"), and one tap too many explains itself instead of doing nothing.
- **A cloud of chips or words is framed, and sized.** Aim for 30 to 50. Offer "type your own".
  - **"Select all" doesn't look like one more option.** Put it on the edge of the frame, as a tab with a checkbox.
  - **No word repeats across questions,** and no question has only two words.
  - **Pick one pattern per question,** a cloud or checkboxes, and never switch between them.
- **Merge pages that ask the same thing twice.** Two views of one item ("I like it", "I'd try it") go on one page as
  two labelled groups. When a question repeats for each section, its title is the question ("How adventurous?"), not
  the section name, which is already shown above it.
- **A long list filled from nothing needs its own short wizard,** and a way to redo one category later.
- **Finishing goes straight home** with a brief message. No "You're done" page unless it has a job.
- **Every answer can be changed later from one place.** A test checks that no question is missing from it.

---

## 4 · Navigation and page structure

- **Home answers three things, in order:** what needs you, what is under way, and reference material. Until setup
  is finished, guidance comes first.
- **Rarely used things leave the front page** for Settings or a menu.
- **Tapping a card opens it.** No "Open" link beside its title.
- **A link to a category lands in that category,** not on the general page.
- **Previews show what matters first,** favourites for example, in a stable order.
  - **A preview that scrolls does so in place,** is sized to exactly N rows, and shows a scroll track only when
    there is more. The track is how people know it scrolls.
- **Long lists become tabs or groups.** An "add" field sits inside the group it adds to.
- **Summaries show counts; the list is one tap away.**
- **Edit in place.** Tap the date to change the date. Don't reopen a wizard for one value.
- **Hide what doesn't apply.** A picker goes once the choice is agreed; a sync icon shows only when someone must
  act; a "finding your location…" block goes once there is a location.
- **Siblings have the same entry points** (§1). If a page counts something, there is a way to add one.
- **The top bar says where you are:** the item, then the part of it.

---

## 4a · Links that open the app

**Evidence:** one feature, a link sent in a message that opens the app on one item, built, released and
checked end to end (the site live, the platform's verification service confirming it). One app so far.

**Use an https link that the platform verifies, not a custom scheme.** Messaging apps only make `http` and
`https` links tappable; `myapp://…` arrives as plain text. A verified https link opens the app with no
chooser. The platform checks a file on the domain (Android: `/.well-known/assetlinks.json`; iOS:
`apple-app-site-association`); the platform skill has the details.

- **Publish the verification file before the release that claims the domain.** The phone checks when the
  app is installed or updated. A link that isn't verified, or is opened on a computer, opens the web page.
- **That web page is a fallback,** not a site: one "Open in the app" button that keeps the item's id, no
  content, and a `noindex` tag. Read the id from the path with a script that accepts only the expected id
  pattern.
- **Links carry only opaque random ids:** never names, dates or content. A link is shown in previews and
  kept in other people's message history.
- **Parse strictly, in one pure function with unit tests:** https only, the exact host (compared without
  case), the exact path or prefix, and an id matching its pattern. Anything else isn't the link.
- **Behind an app lock, keep the target and go there only after unlock,** so nothing renders under the
  lock.
- **The item may not be on this device yet:** open it the moment it arrives, by §4b.
- **One test ties the three places that must agree:** the app's link filter (host and path), the app's URL
  constant, and the verification file's signing fingerprint.

### A free host for the verification file

A Firebase project on the free Spark plan serves `<project-id>.web.app` (and `.firebaseapp.com`) with
TLS and no billing account. That is usually enough; a bought domain can point at it later.

- **Choose the name with the owner.** It is in every link and every message preview. Project ids are
  permanent and global, so common names come back with a suffix (`name-1a2b3`); "Add another site" takes
  a custom site id from the same namespace. A discreet app may want a neutral name.
- **Setting up the project:** turn off Google Analytics, Gemini in Firebase and the developer-program
  opt-in unless the owner wants them. **Accepting the Firebase terms is the owner's decision:** ask before
  ticking it. The default Hosting site is created on demand, by Hosting's "Get started" or the first
  deploy.
- **`firebase.json`:** set `public`, and **replace the default ignore list:** its `**/.*` silently drops
  `.well-known`. Serve the verification file as `application/json`, and rewrite `**` to the fallback page
  (a rewrite applies only when no file matches, so the verification file still serves).
- **Deploy:** the owner signs in to the CLI in a terminal they can see (`npx -y firebase-tools@latest
  login`); agents never type passwords or codes. Answer its data-sharing and AI prompts as the owner
  says. The sign-in is stored for the user, so later sessions share it. Then
  `firebase deploy --only hosting --project <id>`, and ignore the `.firebase/` cache it leaves in git.
- **Check before the release:** `curl -I https://<host>/.well-known/<file>` returns 200 with the right
  content type, and the platform's verification service lists the app (the platform skill has the
  query).

---

## 4b · Opening something that isn't ready yet

**Evidence:** one app, a link to an item that sync hadn't brought to the device yet. The rest of this
section generalises that case; the cases marked below weren't in it.

**It applies to every entry point that names a target:** a link, a notification tap, a widget, a
shortcut, "view it" after a save or a send, a link from another app. **And to every way a target can be
not ready:** not synced yet, still on a server, downloading, being generated or processed, its data still
loading.

- **Ready: open it at once.**
- **Not ready: open the screen it belongs to,** say the state as a count or a state ("1 coming",
  "Loading…"), and open the target the moment it is ready.
- **Never comes:** the screen is as it always is. Nothing broken, no spinner left behind.
- **Leaving the screen stops the wait.** Never jump somewhere later, after the person has moved on. A
  newer request replaces an older wait.
- **Gone or not yours** (deleted, someone else's, no permission): say so plainly, and stop waiting. Never
  wait forever for something that can't come. *(Not in the evidence.)*
- **The wait can't be met** (offline, not signed in, a needed setup not done): say what's missing instead
  of "Looking…". *(Not in the evidence.)*
- **Show the wait only while something is really happening,** a request or a sync in flight. Otherwise no
  line at all. *(Not in the evidence.)*
- **Behind an app lock, route only after unlock** (§4a).

**Test it as a pure decision function,** separate from the UI: given the target's state (ready, not yet,
gone, not yours, can't be met), it returns what to do (open, wait, say why and stop). Unit-test every
state. The screen only carries the answer out.

---

## 5 · Components and hierarchy

`design-phase.md` covers tokens, mockups and contrast. These are the rules between a token and a screen.

- **Importance decides the button.** One filled primary action per screen; outlined for secondary; small and
  quiet for the rest.
- **Actions are buttons, not text links. Default.** Links are for backing out: Cancel, Not now, Finish later.
- **The same action looks the same everywhere.** It may be smaller on a collapsed card than on an open one.
- **A minor action is a small icon,** not a wide button. Give it an accessible label.
- **Notes and hints never look tappable.** Quiet text, not the link colour.
- **What must not be forgotten sits next to the primary action,** not further up the page.
- **Cards in a row share one height** in every state. Icons line up with the title. Switches have space around
  them.
- **The page's own name is its largest text.** The kind of page is a small label above it.
- **Shared and private use one icon pair, everywhere,** and a screen reader says which.
- **One palette per screen.** Mixing two reads as a mistake.
- **A screen is never a wall.** Fold what is complete, count instead of listing, leave white space.
- **"It feels clinical" means all buttons and text.** Offer about ten concrete ideas and let the owner pick:
  status cards, a timeline, small charts, tiles instead of checkboxes, icons, more varied spacing.
- **Hidden content is never rendered.** Draw placeholder shapes. Blurred real text can still be read by a screen
  reader, copied or captured.
- **Show status and comparison as small graphics, not rows of text.**
  - **Compare values with bars behind the labels,** scaled to the largest, with the number at the end. A budget
    screen shows each category that way, not as two columns of figures.
  - **Show stages as a named timeline.** "Placed, Packed, Shipped, Delivered": finished stages checked, and only
    the current one labelled.
  - **Show progress through parts as dots or segments:** filled when done, a dash when skipped, hollow when still
    to do.
  - **Open a summary with a stat strip:** two or three large numbers with small labels.
  - **Colour is never the only signal.** A timeline that runs from red to green also carries a label or an icon.
  - **Every graphic has a text equivalent** for a screen reader: "Groceries, 40% of spending".
  - **An empty graphic says it is empty.** Never draw a flat line from no data.
  - **One graphic per idea.** Skip decoration. A graphic that needs a legend is probably two graphics.

---

## 6 · Waiting, failure and status

- **No silent waits.** Work in progress shows movement and time. Waiting on a person says who, and for what.
- **Every wait ends.** Give each attempt and the whole operation a limit, then say what the person can do.
  About 20 seconds an attempt and 2 minutes in all is a reasonable start for a network search.
- **Progress follows the clock against an estimate.** When a run passes it, extend the estimate, let the bar step
  back, and show the new time. Never sit at 99%.
- **Background work stays quiet.** Only something the person started shows a spinner.
- **A banner means someone must act.** It carries the button that does it. "Last synced" is not a banner.
- **No pop-up messages by default** (snackbars, toasts and the like: a message that floats over the screen and
  goes away by itself). They cover what is under them, often the navigation, until they time out. **Why:** the
  owner of one app: "Generally they are a bad UI pattern and should be avoided."
  - **Success needs no message** when the screen's own state shows the result: a check on the button, a count, a
    status line.
  - **An error is words on the page,** next to the control that failed, until the next try or until the person
    leaves the page.
  - **When one is truly needed, or the owner asks for one,** it can be dismissed (a tap, a swipe or an action)
    and never covers stationary navigation: a bottom bar, a navigation rail, the floating action button. Place
    it above them; never let it sit over them for its timeout. The platform skill says how.
  - **Once you have removed a pop-up, pin it with a guard test** so it can't come back (`testing-and-bugs.md` §3e).
  - **In one app** about 45 pop-up calls came out. Successes became state: a check on the button, "Copied" for 2
    seconds, counts. Errors went under the control that failed, or one line per page above the bottom button and
    the navigation bar, built once as a shared component. A guard test fails if the pop-up API comes back, and a
    closing card that had sat over the navigation bar moved above it.
- **A failure says what happened and what to do next.** Never show a raw exception.
- **No control does nothing.** A disabled one says why.
- **A checkmark means done and verified.** Write down what turns it off again, and whether it expires.
- **"It's stuck" is often a hidden blocker.** If progress depends on someone's answer, say so at the top of that
  person's screen.
- **A destructive action states its cost and asks once.** Easily undone actions don't ask at all.
- **Estimates are labelled as estimates** until they have been measured.

---

## 7 · Settings

- **Each section reports its own status** in one line. A finished one folds away with a checkmark; an unfinished
  one stays open and says what is left. **Default.**
- **An option shows its own settings, and only when chosen.** Setup steps appear after the tap.
- **Each setting has one home,** in the area it affects. A default shipping address is not a security setting.
- **Offer quality, not expense.** Name the options for the result ("Quick", "Standard", "Thorough"), each with
  what it costs and how long it takes. Round costs up. If a spending cap is less than one run, say so.
- **Defaults are deliberate.** Release builds default to the safe value, and turning it off says what that
  exposes.
- **State a constraint where it bites.** If one of two switches must stay on, the screen enforces it and says so.
- **Say which settings are shared and which stay on this device.**
- **A removed option is gone everywhere** (§1): onboarding, settings, docs and prompts.
- **Onboarding and Settings use the same words** for the same thing.

---

## 8 · Two people, two devices

For any app where two people's devices must agree. A first pass almost always under-builds this. For the sync
mechanism itself, with no server, see `device-sync.md`.

- **Both devices show the same truth.** One timestamp feeds every "last synced" and every checkmark.
- **"Synced" means the other device has it.** Your own upload finishing is not enough to say "synced just now".
- **An action the other person must see is sent at once.** Routine changes can wait a minute and go together.
- **One order for every sync:** the fast local way, then the remote one, then a warning once both have failed
  within the limit (§6).
- **Write the schedule down:** how often in the foreground, in the background, and when the app isn't running.
- **Every blocker names who acts.** That person sees the action; the other sees "Waiting for Priya to…".
- **When one person starts something shared, the other can join** from the top of their home screen.
- **Roles are separate and visible.** Whoever creates a shared trip need not be the one who books it. Show both
  on the card.
- **Offer a path that doesn't depend on one vendor's cloud,** such as a shared folder or an encrypted file sent by
  message. Recognise an incoming file without an "import" step, and send the sender a receipt.
- **Group the options as Local and Remote.** Each option has a checkmark once it is set up, and the whole block folds
  away with a check while one of them works. The remote one can be turned off completely.
- **If you run a relay, protect the owner's bill by design.** Stay on a free tier with no billing account, meter reads
  and writes per day inside the app, pull only what is new, and never list the whole log. If two other paths already
  cover the need, drop the relay.
- **Answer "is this safe?" in one line,** beside the option.
- **Pairing is checked on both devices,** for example both screens show the same short number and each person
  taps Match. Offer a way that needs no camera.
- **Test with two devices.** One device cannot show any of this.

---

## 9 · Privacy people can see

For apps that hold sensitive data. Number the invariants and check each by name in every audit (`SKILL.md`).

- **Say who sees what once, at the start, in plain words.** Be exact: "Your housemates see this only if you
  share it". Then don't repeat it.
- **Sharing is opt-in, and mutual where two people are involved.** A "times we're both free" view shows only the
  overlap and never reveals who blocked a slot.
- **Reveal late.** Don't generate or list what someone shouldn't see yet. A quiz app doesn't load the answer key
  before the student submits.
- **Notifications, file names and print jobs stay neutral.** They appear on lock screens and shared printers.
- **Ask for the least data, at the moment it is needed,** and keep only what is used: the age band, not the
  birth date.
- **Be honest about limits,** on screen and in the docs. Say what is only a promise, and what can't be recovered.
- **Keep secrets out of everything.** Keys live in the platform's secure store. A key two people share travels
  sealed. Files that hold secrets are git-ignored, and nothing secret is logged.
- **Each invariant has a named test.** "The note text is never in the view tree while the app is locked."

---

## 10 · Upgrades and recovery

- **A new version installs over any older one and loses nothing.** Test it with realistic data in place.
- **Stored data only gains fields,** with defaults that keep the old behaviour. Content that is dropped stops being
  asked; old answers are ignored, not deleted.
- **After an update, ask only the new questions, once.** A change of wording or order asks nothing.
- **"What's new" appears once per release,** in user terms. A fresh install skips it.
- **Recovery is explained before it is needed,** in short statements: what comes back, what happens if one device is
  lost, or both, or the key.
- **Restoring adds what is missing and never removes.** Starting something new over a restored file leaves the
  old file alone.
- **Automatic cloud backup is a decision, not a default.** Say what it carries, whether it is on, and what the
  person needs to restore. For sensitive data, leave it off until they choose it, and seal what it carries.
- **Archive rather than delete.** Finished things stay, greyed, and can be reopened.
- **Erasing one device leaves the other person's copy alone,** and says so.

---

## 11 · Documents and exports

- **A generated document is designed, not dumped.** If a hand-made one exists, copy its layout.
- **Reading order is part of the spec,** and the same on screen and on paper.
- **Put the conclusion on the cover,** in one line.
- **"All pages" means all the pages this person may read.** Check the output against the list of parts.
- **Say who a page is for** ("Staff copy", "Customer copy") in the same corner of every page, not in its title.
- **Keep preparation apart from instructions.** A recipe lists shopping and prep first and the method after: one
  is read before, the other during.
- **Hand-offs and secrets appear where they are needed,** not on a planning page or an order list that someone else
  reads earlier.
- **Open a finished file in the system viewer.** Don't start with the print dialog.
- **Printing has three modes:** all pages (the default), the page you are on, or off.
- **Assume the printer is shared.** A private document, such as a medical summary, starts with a neutral cover.
- **Copy and Share are the person's own export.** Share through the system share sheet, and say that it leaves the
  app. Mark copied text as sensitive where the platform allows it.
- **A reminder follows the privacy rules too.** Neutral wording, nothing sent without an explicit share, and a plain
  reason when there are none ("Set a date to get reminders").
- **Show a real sample, before and after, before a style change goes everywhere.**

---

## 12 · State and the next step

- **Compute the next step in one pure function,** from stored state, and test it. Screens show its answer and never
  work out their own.
- **Every state has an exit.** A second order that is created but appears nowhere, because Home is still
  waiting on the last step of the first, is a dead end.
- **Contradictory messages are a state bug.** "All tasks done" beside "2 tasks remaining" is not fixed by
  rewording.
- **Stages have names,** and every checkmark on a timeline has a label.
- **Optional means optional.** A missing date blocks nothing.
- **Write down what happens when a value is missing or two people disagree:** whose counts, then which default.
- **"Random" is specified.** State the constraints and the weights, then simulate many runs and look at the spread.
- **Questions and other content are data,** built by a script and checked by a validator: every intro has a title,
  no reference is stale, no real name ships.

---

## 13 · Self-review before you say it's done

**The owner is the designer, not the tester.** Duplicates, stale words and missed siblings are yours to find. Run
this on every screen the change touches and on its siblings (§1). Skip lines that don't apply; every other "no"
is a defect.

**Words**
1. Does every screen, section and step have a title, and no paragraphs?
2. Is nothing obvious explained, and no fact stated twice on one screen?
3. Does every label come from the say / never-say table?

**Structure and looks**
4. Does each screen match the approved mockup, side by side, in light and dark?
5. Is there one clear primary action, and does the same action look the same everywhere?
6. Does nothing look tappable that isn't?
7. Does it hold with the longest label, large text, a narrow screen, no data and an error?
8. Does each preview show what matters first, and each link land where it says?

**Flow**
9. Does Back return to the last decision? Is every answer saved at once?
10. Can everything entered during setup be changed later?
11. Does every state have an exit, with no two messages that disagree?

**Status**
12. Does every wait show time, end, and then say what to do?
13. Does every banner need someone to act, and say who?
14. Does every control respond, every completion show feedback on the screen it lands on (`engagement.md` §4), and
    every failure name a next step?
15. Is there no pop-up message where the screen could show the result itself, and can any that remains be
    dismissed, clear of the navigation (§6)?

**Trust**
16. Was each privacy invariant checked by name, including notifications, file names and printouts?
17. Does an upgrade over the last release keep everything and ask only what is new?
18. With two devices: does the other one follow, and do both say the same?

**Completeness**
19. Did every rename, removal and restyle cover screens, prompts, documents, docs and tests?
20. Are the spec, the decisions and the tests updated in the same change?
21. Does the report say what was **not** checked, and what the owner should try on a real device?

**Never claim a check you couldn't make.** "Passed on an emulator; please try it on your phone" is a complete
answer. "Works on the phone" is not, unless it ran on one.

**Then let the owner use it.** Put a build on their device early and after each batch of changes
(`lifecycle.md`, Phase 3). The self-review finds what you can see. Their use finds the rest.

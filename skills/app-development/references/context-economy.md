# Context economy: spending fewer tokens on the same work

How to set a project up so that sessions and subagents read what the task needs and nothing else.
Three levers account for nearly all of the avoidable cost in an app project: what loads on every
session (§1), with how the big documents are read (§1a, §1b), what the file tools can wander into
(§2), and what build and test tools print (§3). §4 covers
subagents, §5 retrofits an existing repository, §6 says how to check that it worked.

Everything here keeps the full information one step away. Nothing is deleted; it is moved out of
the default path. A saving that makes an agent guess is not a saving (§7).

The method is platform-neutral. The concrete deny globs, the output filters and the commands that
go with them belong to the platform skill (for Android, `android-app-development:context-economy.md`).

## 1. `CLAUDE.md` is an index, not a library

`CLAUDE.md` loads into every session and every subagent, and a "read first" list in it is followed
literally. Measured on a real app repository: a numbered read-first list of ten documents came to
about 120 KB, roughly 30K tokens, paid at the start of every session and again by every subagent
before any work began. Tiering it cut the mandatory reading to two documents, about 15 KB.

The shape that works:

- **Under about 100 lines.** What the project is, how to build and run it, the named invariants
  verbatim, the working rules, and the index below. Detail lives in `docs/`.
- **At most two documents are mandatory**, and they are the short ones: principles (with the
  never-do list) and the engineering practices (definition of done, tests, guards). Everything else
  is opened when the task touches it.
- **An index by task, with section numbers**, not a list of files:

  ```markdown
  ## Read first (tiered)

  Always, every session and subagent: `docs/VISION.md` and `docs/ENGINEERING.md`.

  Open on demand, and read the named section rather than the file. Not having opened a doc is
  never a licence to guess: if the task touches its subject, open it.

  | When the task touches | Open |
  |---|---|
  | Behaviour, screens, permissions, open questions | `docs/APP_SPEC.md` (§9 open, §10 settled) |
  | Anything on screen | `docs/DESIGN_PROCESS.md`, before code |
  | Limits, gates, clinical defaults | `docs/SAFETY.md` §3-7 |
  | Who decided what, re-opening a question | `docs/DECISIONS.md` (grep the D-number) |
  | Modules, data model, storage | `docs/ARCHITECTURE.md` §3-5 |
  ```

- **Invariants stay verbatim in `CLAUDE.md`.** They are the one thing every prompt needs, and the
  house rule is to paste them into every audit and fix prompt. Never replace them with a pointer.
- **A safety document is mandatory for the work it governs.** Say so in the index ("anything under
  I-1 opens `SAFETY.md`"), so on-demand never becomes optional for the rule that matters most.
- **Docs are written to be read in part.** Each opens with a two or three line summary, uses
  numbered headings, keeps sections self-contained, and is split once it passes about 400 lines.
  A doc that can only be understood whole will be read whole.
- **Check the section numbers.** An index that cites `§3, §4, §7` when the subject also lives in §5
  and §6 sends an agent past the part it needed. List the headings (`grep '^## '`) before writing
  the row, and again when a doc is restructured.

- **Keep one role's material out of everyone's file.** With parallel workers (`parallel-development.md`),
  the coordinator's runbook, watcher notes and release steps belong in its own command file, which
  only the coordinator opens. Every worker otherwise carries them on every turn. (Not yet measured.)

Write the index when `CLAUDE.md` is first written (Phase 1), and re-check it at handoff (Phase 7).

## 1a. Read big documents by section

A design spec past about 50 KB costs more than the work it informs when read whole, and agents read
it whole before every behaviour change. In the reference implementation three design documents came to
330 KB, about 85K tokens, paid again by every worker.

**Give the project a small doc reader** with three modes:

- **Outline:** the file's headings with their line numbers.
- **Section:** one section, by heading text, capped at 150 lines.
- **Find:** a regular expression across a folder, each hit with its file, heading and line number,
  capped at 40 hits.

The rule for `CLAUDE.md`: **never read a big document whole.** Outline, then the section, then a
`Read` with an offset and limit if more is needed. For code: search first, read line ranges, and give
a wide "where is X" search to a read-only subagent so only its answer comes back.

## 1b. Condense a living document, and archive the rest

**Once a design document or decisions log passes about 60 KB, condense it** into a live copy that
states the current rules and decisions, and move the full text to an archive.

- **Keep every heading and number.** Other documents link to section numbers.
- **State what is true now.** One line per owner decision. Drop what was asked, the reasoning and the
  history.
- **Move the original of each condensed section, word for word, into `docs/archive/<name>.md`,** with a
  README saying what it is. End each condensed section with a pointer: "Detail, only if the above isn't
  enough: `docs/archive/<name>.md` §N".
- **Make it lossless by construction.** A script assembles the archive from the source's line ranges,
  so nothing is retyped. Only the summaries are written, by subagents in parallel, one slice each.
- **The rules, in `CLAUDE.md`:** read the archive only when the live section doesn't answer, one
  section at a time; the live copy wins on a conflict; new decisions go in the live copy only.

In the reference implementation this took an architecture document from 113 KB to 89 KB and a decisions
log from 84 KB to 58 KB. The subagents were cautious and kept 55 to 65% of each slice. **Give them a
target in the brief:** "15 to 25% of the original, but every decision the owner made survives as one
line".


## 2. Keep the file tools out of build output

Build directories hold thousands of generated and intermediate files. Search tools mostly skip
them already because they are in `.gitignore`; deny rules close the remaining path, an explicit
read or listing. Put them in the project's `.claude/settings.json` and commit it, as
`permissions.deny` entries of the form `Read(**/<folder>/**)`, one per generated or intermediate
folder. The platform skill lists the concrete globs for its build system.

- **Do not deny the whole build directory.** The folders holding reports (lint, test and problem
  reports), test results, outputs (screenshot diffs, the artifact path) and generated sources are what
  a session needs when something fails. A deny rule cannot be overridden by an allow rule, so a
  blanket deny removes them for good.
- **Check for real source under these names first.** A package or module named like a denied folder
  would be hidden: list the tracked files under each denied path
  (`git ls-files | grep -E '(^|/)<folder>/'`), which should print nothing.
- **Settings load from the directory the session was started in.** A session started in a parent
  folder holding several repositories reads the parent's `.claude/settings.json`, not each
  repository's. If that is how the machine is used, put the same file in the parent.
- These rules cover the file tools. A shell `cat` of the same path is not stopped by them, which is
  one more reason for §3.

## 3. Filter build output where it is produced

A raw build run is the largest single item most sessions put into context, and every later turn
pays to re-read it. A filter that keeps the failure and drops the task headers turns tens of
kilobytes into a few lines; the platform skill gives measured examples.

Truncation is not a substitute. Past about 30 KB the harness keeps only the *head* of the output
and saves the rest to a file, and a build failure is at the *end*. An agent then sees the first
few hundred task headers, no error, and re-runs the build or reads the saved file whole.

There are two kinds of tool, and they do the same job at different points: a **hook** that rewrites
the output after the command ran, before the model sees it, and a **wrapper** that runs the command
and prints only what matters. The platform skill ships them. Whichever is used, on a failure it must
keep: every failed task's output, compiler errors with file and line, failed tests with the
assertion and first frames, and the build tool's own "what went wrong" block. It prints a summary on
success. It leaves short output alone, and leaves everything alone when it does not recognise what it
was given. It gives a way to see one run unfiltered, and prints the path of the full log.

### A test wrapper reads the test reports, not the console

Give the unit tests a wrapper of their own. It runs them quietly, writes the full log to a file, reads
the test framework's report files, and prints:

- **On success, one line:** `PASS 1022 tests (3 skipped) in 30s`.
- **Name the slowest class when it dominates:** `PASS 411 tests in 170s; slowest DrawTest 120s`. The reports
  already hold each class's time. **Why:** one class was 70 percent of a module's run, and a worker changing
  wording ran it 29 times without knowing (`testing-and-bugs.md` §3f).
- **On failure, only the failures:** each failing test as `Class.method`, its message and up to four
  stack frames from the app's own code, at most 15 tests, plus any compile errors.
- **Exit codes:** 0 passed, 1 tests failed, 2 the build failed. Options to pick a module, filter tests
  by name, and force a rerun.

**Why:** the counts come from the reports, so they are exact, and a green run is one line. In the
reference implementation a green run otherwise printed about 3 KB of task lines every time, and a
failure printed stack traces without limit. Measured: about 750 tokens saved per green run, and 2,000
to 5,000 per failing one.

### A quiet wrapper for everything else

One more script runs any other noisy command (another language's tests, a linter, a generator): the
full output to a log file, a one-line verdict on success, only the error lines on failure. In
PowerShell, **pass the command through `$args`, not a `param` block**, or the wrapper takes the
command's own flags (`python -I`, say) as its own parameters.

### A build that looks busy but has hung

**A finished build can look as if it is still running.** The case reproduced: a wrapper script sends
the build to a log file while its own output is a pipe, and the run has to start the build tool's
background daemon. The daemon gets hold of the wrapper's pipe and outlives the run, so whatever reads that
pipe waits for a daemon that doesn't exit. A run that reuses a daemon finishes normally, so it happens only
sometimes and looks like a slow build. **Why:** a test run piped into `tail` had finished, but its task
showed as running for over 20 minutes, until the owner asked. The same fault held the release watcher for
about 29 minutes that evening. Seen with a PowerShell wrapper around Gradle on Windows; a plain pipe from
another shell, and a Node wrapper, didn't hang in the same tests. The platform skill has the detail and
the fix.

- **The signs:** no verdict at about twice the usual time. The shell is alive but its build process is
  gone, and the build's own log says it finished. The daemon started a second or so after the task.
- **How to avoid it:**
  1. **Run builds and tests alone:** not piped into `tail`, `head` or `grep`, and not chained after edits.
     To trim, write to a file, then read the file in a separate step. A cheap precaution, and a pipe
     hides the build's exit code anyway.
  2. **Use the wrappers above,** so nobody needs a pipe. A wrapper that keeps the full log in a file must
     not let the processes it starts inherit its own output handles (the platform skill says how).
  3. **Give unattended callers a time limit** (a watcher, a coordinator): output to a file, wait for that
     process only, never for its descendants, and on timeout stop it and return a code of its own (124).
  4. **One run at a time per checkout.** Settle a silent one before starting another.
  5. **Stop only the daemons you started.** The build tool's own stop command can stop every session's.
  6. **Check your background tasks before telling anyone "nothing is running."** An agent said it while
     its hung task was still listed.
- **Asking for a build watcher** (a suggestion, not yet built or tested in the reference implementation):
  - **The agent already has most of one:** run the build as its own background task, which reports when
    it exits, and add a check with a time limit, since a hung task never exits.
  - **A line the owner can paste:** "Run the build in the background on its own. Tell me when it passes
    or fails. If there's no verdict after twice its usual time, check whether the build process is still
    alive and its log still growing, tell me which, and stop it only if you started it."
  - **A project with a coordinator** puts it in its watcher (`parallel-development.md` §6): a time limit
    per step, the log's last write time as the sign of life, and one notice when a step goes over, not
    one every poll.

Rules that go in the generated `CLAUDE.md` (the platform skill's bootstrapping reference holds the
block):

- Run tests through the test wrapper. Never run the raw test task and read its output.
- Run builds and tests on their own, never piped into `tail`, `head` or `grep`: a pipe hides the exit code,
  and through a wrapper it can hang on the build tool's daemon (above).

- Fix from the printed failure. For more, grep the saved log with a narrow pattern, or read it
  with an offset and limit. Do not re-run a build to "see more".
- Never dump a log whole. Use a tag, pid or severity filter with a line cap.
- Scope the build: one module or one test before a full `check`.
- A filter is a guard, and **a guard you have never seen fail is not yet a guard.** After changing
  either script, plant a compile error and confirm the error line survives. Check for the
  compiler's own file-and-line error line: the build tool repeats the file location in its failure
  report, so a filter that drops every error line still appears to "name the file".

## 4. Subagents pay the whole bill again

A subagent starts with `CLAUDE.md` and whatever the prompt tells it to read. "Read the docs, then"
in a delegation prompt spends the §1 saving once per subagent.

- The prompt carries the task, the invariants verbatim, and exact paths with section numbers.
- Ask for the conclusion and a pointer, not the trail: "report under 200 words, write detail to
  `audit/<name>.md`".
- Fan out for independent work, not for reading. Five subagents that each read the spec cost five
  specs. `subagent-delegation.md` has the prompt shapes.

## 5. Retrofitting an existing repository

In this order; each step is independently useful and takes minutes.

1. **Measure.** `wc -c` the files `CLAUDE.md` tells every session to read. Divide by four for a
   rough token count. That is the fixed cost per session and per subagent.
2. **Tier the read-first list** (§1). Keep the invariants where they are.
3. **Add the deny rules** (§2), after the `git ls-files` check.
4. **Filter build output** (§3): install the platform skill's filter, or copy its wrapper in and
   add the tool-output block to `CLAUDE.md`. Add the test wrapper and the quiet wrapper.
   Then add the doc reader (§1a), and condense any living document past about 60 KB (§1b).
5. **Fix the handoff docs.** A handoff file with its own "read these seven documents in order"
   list undoes step 2 for the session that reads it. Point it at the index instead.
6. **Check** (§6), then commit `CLAUDE.md` and `.claude/` together so the next clone has both.

## 6. Checking that it worked

- **Deny rules:** list a denied folder with the file tools and a readable one beside it. The first
  should come back empty or refused, the second should not.
- **Output filter:** run a long build command. The output should end with the filter's marker line,
  or the wrapper's prefix should lead it, and be a few dozen lines.
- **A failure still reads as a failure:** plant a compile error, build, and confirm the file, line
  and message are all in what came back. Remove it.
- **Test wrapper:** make one test fail on purpose. The wrapper should print that test's name and
  message, and exit 1. Break the build and it should exit 2. Fix both, and it should print one PASS
  line with the right count.
- **Archive:** check that each archived section is the source's text, word for word (diff the line
  ranges), and that every heading of the original is still in the live copy.
- **Read-first:** start a fresh session, ask it what it read before answering, and compare with
  the index.

## 7. What not to save on

- **Invariants, the safety document for safety work, and decisions already made.** Skipping these
  costs a wrong build, which costs more than every saving here combined.
- **Verification.** The platform skill's install check, a planted violation, a scenario run. Shorter
  output from a check is the goal; skipping the check is not.
- **Failure detail.** If a filter hides the line that names the cause, widen the filter. The full
  log path is always printed so that this is a grep, not a rebuild.

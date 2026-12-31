---
name: dispatch
description: Hands a piece of work on a project to its own Claude Code session, with the model and effort sized to the request, then reports where it went. Answers a question on the spot instead, and gives something the person wants to talk through a session that talks first. Works in any project, with or without a release pipeline. Use only when the person types /dispatch or this skill's full name, or says to dispatch something or hand it to a worker session. Do NOT use for an ordinary request to do work here.
argument-hint: "<what you want, in your own words>"
license: Apache-2.0
compatibility: Starting sessions needs the Claude desktop app's session tools. The sizing script needs PowerShell (Windows PowerShell 5.1, or pwsh on any system); without it, size by the table in step 2.
---

# Dispatch

The person asked for:

<request>
$ARGUMENTS
</request>

Nothing above? Ask what they want dispatched, and stop.

You size it, start or reuse **one** session for it, and report. You don't build it here: this session stays free for
the next request, a small change stays cheap, and a risky one gets care. Several independent pieces of work in one
request get one session each; parts of one change stay together.

**The project's own rules win.** If its `CLAUDE.md` has a "Dispatch" section, or says how work is branched, tested or
handed in, follow that over anything here. If the project has its own dispatch command (`.claude/commands/dispatch.md`
or `.claude/skills/dispatch/`), use that one instead, and say so.

## 1 · Is it work at all?

Decide this first, before any script or session.

- **A question or a quick look** ("why are there so many processes running?", "which version has the fix?"): answer it
  here, now. Read what you need, change nothing, start nothing, log nothing. **Why:** a session takes minutes to start
  and read in, and the answer then arrives somewhere else. If the answer turns up something to fix, say so and offer to
  dispatch it.
- **They want to talk it over** ("I want to discuss...", "let's think about...", "help me decide"): it gets a session,
  **and that session talks first**. Carry on with step 2, with `-Discuss`, and write the discussion brief in step 5.
- **Both a question and work:** answer the question here, and dispatch the work.
- **Work:** carry on. An investigation too long for a quick look is work too.

## 2 · Size it

Run the script. Pass the person's words, not your summary. When they hold quotes, `$` or backticks, write them to a
file in the scratch or temporary folder, never in the project, and pass `-RequestFile <path>` in place of `-Request`.

```
pwsh -NoProfile -File "${CLAUDE_SKILL_DIR}/scripts/dispatch-plan.ps1" -Request "<their words>" -Project "<folder>" -Own <your model id> -OwnEffort <your effort> [-Discuss] -Json
```

- **No `pwsh`?** On Windows: `powershell -NoProfile -ExecutionPolicy Bypass -File ...`, the same arguments.
- **Only a PowerShell tool, or it refuses a nested PowerShell?** Call the script directly: `& "<path>" -Request ...`.
- **No PowerShell at all** (a Mac or Linux without it): size by the table, look for what step 3 needs yourself, give no
  time or release number, and add "sized by hand" to the report. Don't install PowerShell for this.
- **`-Project`** is the folder of the project the request is about. It's named only in words ("in the notes app")? Look for
  it in this folder, then beside it. If this folder holds several projects, run the script on it once: `Repos` in the answer
  lists the ones the request names, and one name there is clear enough. Then run it again on that project. Leave out `-OwnEffort` if you don't know yours.
- **It fails?** Say what it said. A broken `.claude/dispatch.json` is for the person to know about, not to work around.

| Tier | When | Model | Effort |
|---|---|---|---|
| light | wording, looks, names; nothing protected | cheapest | low; medium if long |
| standard | an ordinary feature; or the looks of something protected | middle | medium; high if wide or long |
| deep | touches something protected: privacy, security, sync, stored data, money, safety, an AI's instructions, signing or the build | strongest | high; xhigh if three areas, or wide |

You may overrule it when the request clearly isn't what the keywords suggest, and say so in one line. **Never go below
standard for anything protected**, by this table or by the project's own invariants.

**`Capped` is true: stop, and ask before starting anything.** A session can start only its own model family or a
cheaper one, at its own effort or lower. One question, with the question tool: "This needs `<Needs>` because `<reasons>`,
and I can start `<Model>` at `<Effort>` at most. How do you want to run it?"

1. **I'll switch this session.** Wait, then run the script again with the new model and effort.
2. **Run it as it is.** Go ahead, and say in the brief that the person chose it.
3. **I'll start it myself.** Write the finished brief to a file they can open, give the path, and stop.

No answer? Hold it and say it's waiting on them. **Never fall back on your own.** **Why:** a quiet downgrade on the
riskiest work is the one outcome the sizing exists to prevent.

## 3 · Use what the project has

The script's `Project` says what is there. **Leave out whatever needs something that isn't**, in the work and in the
report: no apology, no "n/a".

| Found | Then |
|---|---|
| `Repos` has names: the folder holds several projects | Pick the one the request names, or the one this conversation has been about. One name is a clear answer. None, or several? Ask. Never guess: the work would land in the wrong project. Then run the script again with `-Project` on it, so that its own rules count |
| `Git` false, `Repos` empty | Not a repository: the new session shares the folder, so only one may change it at a time |
| `Git` and `Commits` true | The session gets its own worktree |
| `Work` (the command that registers work) | Its `list` shows who is on what (step 4) |
| `WorkerRules` | `CLAUDE.md` has Feature Worker rules: the brief points at them |
| `State` (a pipeline's records) | A time, a release number and the dispatch log (step 6) |

**Usage:** if a tool reports the plan's limits (`get_usage`), check it. At 85% or more of either window, still start,
as work that can wait, and say why. At the limit, don't start: say when it resets.

## 4 · Reuse a session, or start one

Look at the sessions (`list_sessions`) and, where there is one, the project's list of registered work.

**Reuse an idle session only when all of these hold.** When in doubt, start a new one: a brief costs less than a
session that loses its place.

- **It's free:** its last turn ended, nothing is registered or queued for it, and it isn't archived, a Remote Control
  bridge session, or one the person is typing in. **A busy session never takes a new request, even in the same area.**
- **It's in this project.** One whose folder is a parent of several projects counts only if you started it for this one.
- **Its checkout is clean,** with nothing ahead of the base branch. Finished work that isn't merged yet stays alone.
- **It continues its last change:** the same files, or the person answering what it showed them. That is what reuse
  saves: the first reading, minutes and tens of thousands of tokens.
- **It has room:** its context is under about 40% of its window, or 25% for work that will loop many times. Every call
  pays for the whole context again. If you can't see how full it is, start a new one.
- **Its model and effort are at or above the plan's.** Don't raise a session yourself. If you didn't start it and can't
  tell, say in the report that you assumed.

**Someone is already on the same screen or files?** Say so in the report, and in the new brief: which branch, keep to
your own part, bring in the base branch before handing in.

**Start one** with `start_session`: `initiation` `user_asked`, `context` `fresh`, the plan's `model` and `effort`,
`title` `worker: <what it is, in 5 to 7 words, not counting "worker:">`, a short `name`, and `use_worktree` true where step 3 allows it.

- **The project isn't this session's folder:** pass it as `cwd`. If the app refuses that folder, start in this session's
  folder with `use_worktree` false, and have the brief name the project's folder and tell the session to make its own
  worktree there before changing anything.
- **`Preset`** (a saved environment that sets the plan's `CompactWindow`): pass it as `preset`, and don't pass `cwd`
  with it. If it isn't in `list_start_targets`, start without it and say so. No `Preset`: nothing to do or say.
- **The app refuses because this turn began with another session's message or an event:** propose the session instead
  (`own_initiative`), same title and brief, and say it's waiting for their click.
- **There is no `start_session`** (a terminal, a cloud session): write the finished brief to a file, give its path with
  the model and effort, and stop. Don't do the work here instead.

## 5 · The brief

The session has seen nothing of this conversation, so the brief stands on its own. In this order:

1. "Rename this session to `worker: <summary>` before anything else" (`set_session_title`). **Why:** the person finds
   work by its title, and a reused session still carries its last task's.
2. **The request in the person's words,** then what you take it to mean, in two sentences at most.
3. **Where to look first:** the files, the part of the spec, and why it is the way it is. Find these yourself.
4. **What done looks like,** with the invariants it must keep, by name. The project names none?
   Say in a sentence what must not break. Light work names the files and the exact words,
   and says: "If it takes more than this, stop and say so."
5. **How work is done here,** by pointer, not copy: "Follow the Feature Worker rules in `CLAUDE.md`", or just "Follow
   `CLAUDE.md`". **Why:** a copy goes stale when the rules change. With neither, write: "Work on your own branch, test
   what you changed, commit, and report the branch. Don't merge, push, tag or release."
6. **Questions:** "Every question goes through `AskUserQuestion`: one written into a message alerts nobody." If the
   `council` skill is installed, add: "Try the council first, and act on a high or medium confidence verdict, saying in
   one line what it decided. Ask when its confidence is low, or it's a matter of taste or the person's own decision."
7. **Urgency,** only if the person gave it.

A reused session's brief adds: "A fresh request, separate from your last change."

**A discussion's brief** has 1 to 3 and 6, and in place of 4 and 5 (7 too, if they gave one): "They want to talk this through. Read what you need,
then open with where things stand, the real options and what you'd recommend, and ask your first question. **Change
nothing until they agree:** no edits, no commits, nothing registered or started. Once they agree, say what you'll do and
follow `CLAUDE.md` from there." With no `CLAUDE.md`, end with 5's last sentence instead. **Why:** someone who asked to talk and gets a finished branch has lost the decision.

## 6 · Log it and report it

**Log only if `State` was found:** add a row to `dispatches.csv` there, creating it with this header:
`"time","request","session","branch","tier","model","effort","expected"`. Time in UTC ISO, the session's current branch,
and the plan's `EtaMinutes`. That is what lets the estimates learn. Don't make a state folder in a project without one.

Report in this shape, leaving out any line you have nothing real for:

```
**Dispatched:** <the request, in their words>
- **Where:** "<title>", new | reused (<why>) · [desktop](<link>)
- **Runs on:** <model>, <effort> effort: <tier>, because <reason>
- **ETA:** about <EtaMinutes> minutes, release <NextRelease> (<one clause, only if something moves it>)
- **Urgency:** can-wait | asap (<why>)
- **Watch:** <the project's board>
```

- **Where:** `<link>` is the session's own from `list_sessions` or `get_session`. It opens only on the computer, so it
  says "desktop"; the title in plain text is how they find it on a phone.
- **ETA** only from the script, never a guess. **Urgency** only when it isn't normal.
- Nothing was started because a question is open: **"Not dispatched yet:"** the request, then **"Waiting on:"** the question
  in one line. No other lines.
- A discussion starts with **"Dispatched to talk it over:"** and has no ETA.

Then stop. Don't wait for the session or do its work.

## What a project can supply

Nothing is required. Two places, both optional:

- **`CLAUDE.md`, under a "Dispatch" heading:** anything in words. Where to look first, what a session must never touch,
  how work is handed in, the board's address, when to ask.
- **`.claude/dispatch.json`:** what the script reads. Every key is optional; an unknown key or a broken pattern is an
  error, so a typo can't silently switch off a protected area.

```json
{
  "areas": { "walking into walls": "boundary|collision", "money": null },
  "loops": ["walking into walls"],
  "models": { "standard": "<model id>" },
  "presets": { "500000": "My app 500k", "750000": "My app 750k", "1000000": "My app 1M" },
  "state": ".pipeline/state",
  "base": "main"
}
```

| Key | What |
|---|---|
| `areas` | More protected areas: a name and a pattern (regular expression, any case). `null` turns a built-in one off; its name is in the script |
| `loops` | Areas whose work is read back and rerun many times, so its session needs a bigger window |
| `models` | The full model ID for `light`, `standard` or `deep` |
| `presets` | Saved environments that set the auto-compact window, by size |
| `state` | Where the pipeline keeps `estimates.csv`, `run-times.csv` and `dispatches.csv`, if not `.pipeline/state` |
| `base` | The branch that work starts from, if not the repository's default |

The reasons and measurements behind the sizing and reuse rules are in the `app-development` skill:
`${CLAUDE_SKILL_DIR}/../app-development/references/parallel-development.md` §3a. Read it only to change them.

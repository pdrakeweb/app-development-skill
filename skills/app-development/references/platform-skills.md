# Platform Skills: What This Skill Expects From One

`app-development` is the process; it knows nothing about any one toolchain. A **platform skill**
(`android-app-development` is the first) is everything that is true only on its platform. This file
says what a platform skill supplies, how the two skills find each other, and what to do when there is
no platform skill at all.

**Contents:** [1 · The split](#1--the-split) · [2 · What a platform skill supplies](#2--what-a-platform-skill-supplies) ·
[3 · How the two skills refer to each other](#3--how-the-two-skills-refer-to-each-other) ·
[4 · When no platform skill exists](#4--when-no-platform-skill-exists) ·
[5 · Writing a new platform skill](#5--writing-a-new-platform-skill)

---

## 1 · The split

| This skill (`app-development`) | A platform skill |
|---|---|
| Who you are talking to, and how much to decide for them | The platform's vocabulary, in plain words, at each level |
| The phases, artifacts and gates | What each phase means on the platform: the compatibility table, the module rules, the run check |
| The audit method and the scenario discipline | The test formats and the device mechanics that execute them |
| Parallel Feature Workers and one Release Coordinator | What the coordinator additionally owns (an emulator or simulator, the build tool, the signed artifact) |
| Version single-sourcing and tag-triggered releases | Signing, the store, the distribution rules and their deadlines |
| Context economy as a method | The filters and deny rules for that toolchain's output |

A fact belongs in the platform skill when it names a tool, a version, a command, a store or an
operating system's behaviour. It belongs here when it would survive a change of platform.

## 2 · What a platform skill supplies

Everything the general text points at with "the platform skill supplies…":

| Need | Where this skill asks for it |
|---|---|
| **Currency**: dated version pins, deadlines and a way to re-verify them | `lifecycle.md` Phase 1 (compatibility targets) |
| **Extra interview questions**: form factors, how old a device must be supported, device capabilities, how it is distributed | `intake-interview.md` |
| **Plain-language glossary** and **toolchain setup by audience level** | `user-calibration.md` |
| **Scaffold and architecture defaults**, including how to start from a spec or extract a sub-project | `lifecycle.md` Phases 2 and 3 |
| **A preflight**: does this machine match the pins | Phase 3, at the start of a cold session |
| **An install-and-launch check** with an exit code: it installed, started, reached the foreground and survived | Phase 3 exit gate |
| **A test format** an agent can execute, and the rig that runs it | Phase 4 |
| **Artifact inspection**: signature, target, architecture, not debuggable | Phase 6 |
| **Signing, store and distribution rules** | `releasing.md` |
| **Permission, storage and sync doctrine** for the platform's model | spec data-and-permissions section |
| **Design-system specifics**: the token vocabulary, theme generation, contrast tooling | `design-phase.md` |
| **UX specifics**: navigation components, brief messages, work that outlives the screen, permission timing, lock and privacy events | `product-ux.md` |
| **Output filters**: a way to cut the toolchain's output to failures and a summary | `context-economy.md` |
| **What the coordinator owns on a build machine**: the device or emulator, the build lock, the release build | `parallel-development.md` |

A platform skill does not need to supply all of these on day one. Say in its `SKILL.md` which are
missing, so a session knows to fall back on §4.

## 3 · How the two skills refer to each other

- **A platform skill declares a hard dependency** on `app-development`, and starts its `SKILL.md` by
  telling the session to load this skill first. Claude Code resolves a plugin dependency at install
  time (`dependencies` in `plugin.json`, an allowlist entry for a dependency from another marketplace,
  and a tag on this skill's repo named `app-development--vX.Y.Z`). Uploaded skills (claude.ai, Claude
  Desktop) have no such mechanism: upload both.
- **A platform skill cannot read this skill's files by path.** Plugin variables such as
  `${CLAUDE_SKILL_DIR}` resolve only inside their own plugin. It loads this skill by name, and then reads
  `references/*.md` from the base directory that loading reports.
- **Pointers across the boundary** are written `` `app-development:lifecycle.md` `` or
  `` `app-development:lifecycle.md` §3 `` and mean this skill's `references/lifecycle.md`. This skill
  never points into a platform skill except as a labelled example.
- **Overlay files share names.** A platform skill's `references/lifecycle.md` opens with "Overlay for
  `app-development:lifecycle.md`. Read that first" and holds only what is platform-specific, organised
  the same way, so a reader can go from this skill's Phase 3 to the platform's Phase 3 without searching.
- **Reference-file names and `## N` numbers in this skill are an interface.** Renaming or renumbering
  one is a minor version at least, and the platform skills' validators should be run against the new
  release.
- **Hooks stay with the plugin that owns them.** A platform skill's hooks may cite this skill's rules in
  their messages but cannot call its scripts by path.

## 4 · When no platform skill exists

For a platform that has no skill yet (iOS, a web app, a CLI, a service), follow this skill alone, and in
`docs/APP_SPEC.md` record the choices a platform skill would have made, so they are made once and
deliberately instead of by whichever session got there first:

- the supported versions and how they are pinned, and the date they were verified;
- the command that installs and launches a build, and what it asserts;
- the format and rig for Phase 4 scenarios, and what the rig cannot prove;
- how a build becomes distributable, and who holds the signing material;
- the permission and storage rules the platform imposes.

Then offer to turn those answers into a platform skill (§5). They are most of the way to one.

## 5 · Writing a new platform skill

1. Start from the table in §2 and write down which rows you can fill from real projects. A row filled
   from a guess is worse than a row marked missing.
2. Name the skill `<platform>-app-development`; give it its own repo and marketplace; declare the
   dependency (§3).
3. Keep the overlay files to what is platform-specific. If a paragraph would be true on another
   platform, send it here as a change to the general skill instead.
4. Ship at least an install-and-launch check with an exit code. It is the difference between "I tested
   it" as a claim and as evidence.
5. Run both skills' validators together: the platform skill's validator should check its pointers into
   this skill against the release it pins.

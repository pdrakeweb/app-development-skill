# Splitting `android-app-development` into a general skill and an Android skill

Status: executing. Written 2026-12-09. Owner: pdrakeweb.

## Why

`android-app-development` grew into two things in one package: **a way of running an app project**
(interview, spec, approved plan, parallel workers feeding one coordinator, audit, test scenarios,
release, handoff, calibrating to the person) and **Android specifics** (AGP/Gradle pins, adb, emulators,
Play, permissions, Wear OS). The first half is platform-neutral and is wanted for iOS, web, CLI and
service projects as well. Splitting it lets every platform skill reuse one process spine, and keeps the
Android skill about Android.

## Shape after the split

| | `app-development` (new) | `android-app-development` (existing) |
|---|---|---|
| Repo | `pdrakeweb/app-development-skill` | `pdrakeweb/android-app-development-skill` |
| Marketplace | `pdrakeweb-app` | `pdrakeweb-android` |
| Owns | the phases and gates, calibration, intake method, design method, audit and test method, subagent patterns, **parallel Feature Workers + one Release Coordinator**, context economy, release discipline, the platform-skill contract | toolchain pins and currency, Gradle/AGP, adb and emulators, Android permissions and storage, Play and signing, Android test formats, the hooks, the Android scripts |
| Requires | nothing | `app-development` (plugin dependency, and stated at the top of its SKILL.md) |

The Android skill keeps its name, so existing installs and triggers keep working.

## How the Android skill refers to the general one

- **Runtime:** a skill cannot read another plugin's files by path (`${CLAUDE_SKILL_DIR}` and
  `${CLAUDE_PLUGIN_ROOT}` resolve only inside their own plugin). So `android-app-development`'s SKILL.md
  tells Claude to **invoke the `app-development` skill first**; invoking it loads its SKILL.md and gives
  its base directory, from which its `references/*.md` are read.
- **Install:** `plugin.json` declares `dependencies: [{ "name": "app-development", "marketplace":
  "pdrakeweb-app", "version": ">=0.1.0" }]`, the Android marketplace lists `pdrakeweb-app` in
  `allowCrossMarketplaceDependenciesOn`, and the general repo is tagged `v0.1.0` **and**
  `app-development--v0.1.0` (the second form is what dependency resolution looks for).
- **claude.ai / Desktop uploads** have no dependency mechanism: upload both zips.
- **Notation in prose:** a pointer into the general skill is written `` `app-development:lifecycle.md` ``
  or `` `app-development:lifecycle.md` §3 `` and means that skill's `references/lifecycle.md`. The Android
  repo's validator checks these against the pinned general release.

## Where each piece goes

Rule for every file below: **each paragraph and table row ends up in exactly one place.** The general
version is the original reworded to be platform-neutral (say "app", "device", "build artifact", "the
platform skill"); anything Android-specific, including Android-only examples and commands, stays in the
Android overlay in its original words. Nothing is summarised away.

| Original (Android repo) | General skill | Android skill keeps |
|---|---|---|
| `SKILL.md` | the phase table, platform-neutral house rules, when-to-use table, platform-skill contract | pins, Android house rules, Android scripts, a required-companion block |
| `references/lifecycle.md` | `lifecycle.md`: phases 0 to 7, artifacts, gates, loop-exit rule, DECISIONS source table | `lifecycle.md` overlay: what each phase means on Android (compat table, module purity, verify-install, journeys, APK beta), the library path |
| `references/intake-interview.md` | `intake-interview.md`: how to run it, Q0, the platform-neutral questions, follow-ups, personas, closing | `intake-interview.md` overlay: form factors, how old a phone, device capabilities, who gets the APK, Android follow-ups |
| `references/user-calibration.md` | `user-calibration.md`: levels, table, axes, recalibration, persona, ELI5, council, explain-propose-act | `user-calibration.md` overlay: Android glossary, toolchain setup by level, Android examples |
| `references/design-phase.md` | `design-phase.md`: tokens, mockups, converge, contrast as a test, the council design review | overlay: Material roles, theme generation, Compose/JVM tooling |
| `references/testing-and-bugs.md` | `testing-and-bugs.md`: adversarial audit, scoped fixes, review artifacts, scenario discipline, bug-report triage, verify the artifact not the exit code, an unseen guard is not a guard | overlay: adb plans, journeys, screenshot tests, JVM vs device, MASVS, adaptive layout |
| `references/subagent-delegation.md` | whole file | nothing (pointer in SKILL.md) |
| `references/parallel-development.md` | whole pattern: workers, coordinator, queue, watcher, batching, estimates, reports, board, traps | overlay: what an Android coordinator additionally owns (emulator, Gradle, APK) |
| `references/context-economy.md` | the method: index-style CLAUDE.md, deny rules, filter output, subagent cost, retrofit | overlay: Gradle filter hook, qrun, concrete deny globs |
| `references/releasing.md` | version single-sourcing, tag-triggered release, CI hygiene | overlay: signing, APK/AAB, Play |
| `scripts/release-plan.ps1`, `tools/test-release-plan.ps1` | moved | |
| everything else under `references/` and `scripts/`, `hooks/` | | stays (platform-currency, target-sdk-gotchas, ecosystem, bootstrapping, windows-toolchain-and-emulators, permissions-storage-cloud; preflight, verify-*, emulator scripts, qrun, gradle-quiet, guardrails) |

`qrun.js` stays with Android: it is built around Gradle and JUnit output, and is tested together with
`gradle-quiet.js`. The general `context-economy.md` describes the method and points to the platform skill
for the implementation.

## Releasing the change

1. The four Android PRs that were open when this started (#14 round 2, #15 emulators, #16 tag-every-merge,
   #17 round 3) were merged and released as `android-app-development` v0.12.0 before the split landed. The
   general skill was seeded from that content (identical to `main` at `7b5dce0`).
2. General repo: first push, `v0.1.0` and `app-development--v0.1.0`; the release workflow publishes the zip.
3. Android repo: the split on top of v0.12.0, one PR, released as v0.13.0. Its CI fetches this repo at
   `v0.1.0` and checks every `app-development:` pointer against it.
4. Install: both plugins in Claude Code; both zips for claude.ai (a person uploads those).

## Afterwards

Reference-file names and `## N` numbers here are an interface that `android-app-development` points
into. Changing them is a minor version and a check of that repo's validator.

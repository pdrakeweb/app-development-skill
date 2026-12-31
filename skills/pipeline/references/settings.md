# .claude/pipeline.json

Every setting, with what it is when left out. A name that isn't here stops the scripts with a message, so a typo can't quietly
turn something off. `.pipeline/local.json` has the same shape, stays on one computer and wins: use it for the board's port and for
ids you don't want in the repository. No secret goes in either file.

| Setting | Default | What it is |
|---|---|---|
| `name` | the folder's name | What people see: messages, the dashboard, the sign-in tasks |
| `parts` | `["worker"]` | `worker`, `integrate`, `watcher` |
| `trunk`, `remote` | `main`, `origin` | The branch everything lands on, and where the queue lives |
| `test` | none | The whole test suite, one PowerShell command line |
| `kit` | none | A platform skill whose `pipeline/` folder has ready scripts. `{kit}` in any command is that folder |
| `worktrees.dir`, `.copy`, `.ignored` | `.claude/worktrees`, none, none | Where worktrees are; files a build needs that git ignores, copied into the ones the pipeline makes; patterns of ignored files that can be made again. A worktree with any other ignored file is kept, and so is one whose copied file differs from the main checkout's |
| `guards` | none | `{ "path", "why" }`: while a file is in that folder, nothing runs. For a folder that would start a paid test |
| `protected` | none | Path patterns whose conflicts the coordinator never resolves |
| `trailers` | none | `{ "paths", "trailer", "why", "pass", "owed" }`: a change there needs that line in a commit message |
| `version.file`, `.pattern`, `.code` | none | Where the version is, a pattern with `{version}` found exactly once, and one with `{code}` for a build number. No file: the version is the highest `vX.Y.Z` tag. With only others (`v2.1`), nothing is released until one is there |
| `suite.checks`, `suite.rules` | the tests, for anything but documents | See below |
| `levels` | see below | What makes a release minor or major |
| `release.enabled`, `.artifacts` | off, none | Off: branches are merged, nothing is tagged. Artifacts: `{ "from", "as": "app-{version}.zip", "upload" }` |
| `prerelease.enabled`, `.build`, `.artifact`, `.as`, `.refuse`, `.check` | off | A private build of one commit. `as` must end in `-prerelease.<ext>` and hold `{version}` |
| `watcher.busyAt`, `.roomGb` | 85, 0 | After a run that got too little of the computer, the next waits until under this percent of the processors is in use and this much memory is free. Give `roomGb` what the device tests need |
| `watcher.poll`, `.attempts`, `.fixers` | 60 s, 2, 2 | How often it looks; runs of one commit before it's left out; automatic fixes of one branch |
| `watcher.runMinutes` | 360 | The coordinator is stopped after this long, and what it had merged but not pushed is undone. More than your longest release, a super-suite included |
| `watcher.saveFactor`, `.settle` | 2, 0 | How much a saved release is worth against waiting; minutes to wait for a follow-up |
| `watcher.tools` | `Bash,Edit,Read,Write,Glob,Grep` | What the headless coordinator may use |
| `watcher.tick` | none | A script to run every poll and every half minute of a run |
| `watcher.remoteControl`, `.capacity` | off, 6 | Take sessions started from a phone, and how many at once |
| `board.port`, `.desktop` | 8791 (setup picks a free one), off | The dashboard's port, and a shortcut on the desktop |
| `drive.enabled`, `.builds`, `.older`, `.scope` | off, none, none, `file` | Uploads to Google Drive. `file` reaches only what this client made; `full` reaches the whole Drive |

## The checks

```json
"suite": {
  "checks": [
    { "name": "tests",   "run": "npm test" },
    { "name": "build",   "run": "npm run build", "on": "release", "priority": "idle" },
    { "name": "signing", "run": "npm run verify-key", "on": "release", "infra": "any" },
    { "name": "device",  "run": "pwsh -NoProfile -File tools/device.ps1", "infra": [2], "minutes": 30 },
    { "name": "core",    "run": "npm run e2e core",   "layer": "core",    "infra": [2, 124], "minutes": 30 },
    { "name": "sync",    "run": "npm run e2e sync",   "layer": "feature", "infra": [2, 124], "minutes": 30 },
    { "name": "backup",  "run": "npm run e2e backup", "layer": "feature", "infra": [2, 124], "minutes": 30 },
    { "name": "old-os",  "run": "npm run e2e old-os", "layer": "super",   "infra": [2, 124], "minutes": 60 }
  ],
  "rules": [
    { "match": "^test/",                "checks": ["tests"], "app": false, "why": "tests only" },
    { "match": "^src/prompts/.*\\.md$", "checks": ["tests", "build"], "suites": [], "app": true, "why": "Markdown the app reads" },
    { "match": "^src/watch/",           "checks": ["tests", "build", "signing", "device"], "suites": [], "app": true, "why": "the watch app", "byHand": "the watch app (npm run e2e watch)" },
    { "match": "^src/sync/",            "checks": ["tests", "build", "signing", "device"], "suites": ["sync", "backup"], "app": true, "why": "sync" },
    { "match": "^src/state/",           "checks": ["tests", "build", "signing", "device"], "suites": "all", "app": true, "why": "shared by every screen" },
    { "match": "^(migrations|src/crypto)/|^package(-lock)?\\.json$", "checks": ["tests", "build", "signing", "device"], "suites": "super", "app": true, "why": "stored data, keys or build tools" },
    { "match": "^src/screens/",         "checks": ["tests", "build", "signing", "device"], "suites": [], "app": true, "why": "one screen" }
  ]
}
```

- **Checks** run in this order, and the ones with a `layer` last. Join commands with `&&`: only the last exit code counts.
- **`infra`** lists the exit codes that mean the machine failed. A machine failure never sends a feature back, so a device check
  must tell the two apart. Without it every failure is the change's. 124 is a check that ran past its `minutes`: list it for a
  device test, whose own clock says nothing about the app.
- **Scripts the release runs** need a rule with a check, or the default takes a change under `.claude/` for one that needs none:
  `{ "match": "^(\\.claude|tools)/.*\\.ps1$", "checks": ["scripts"], "app": false }`, and the check `{ "name": "scripts", "run": "pwsh
  -NoProfile -File .claude/pipeline.ps1 check-scripts" }`. It finds what doesn't parse and what overwrites its own parameter. It
  doesn't replace a real run by whoever changed the script.
- **`"priority": "idle"` for every check that only builds.** The watcher runs below people's apps, but level with test devices, which
  another project or a worker may have running: a build has to give way to those too. Not for a check that starts a device. A build
  tool that hands its work to a background process of its own may need more: see the platform skill.
- **Builds that go through a queue the whole computer shares:** a check's `minutes` include its wait there, so allow for both.
  Have the check end with a code of its own when the queue fails, and list that code and 124 in `infra`.
- **A device that got too little of the computer:** the check writes why to the file `PIPELINE_BUSY` names, then ends with an infra
  code. That run doesn't use up one of the branch's attempts (three times at most), and the watcher waits for a calmer computer,
  6 hours at most. `work release-now` doesn't wait. A crash of the app is the change's fault however busy it was.
- **Rules:** the first match wins. `app` says whether the change reaches the people who use it, so a release is worth making. A path
  no rule knows runs every check without a `layer` and counts as the app: a new folder is never skipped by accident. Markdown files, `docs/`, `.claude/` and
  `.github/` need no rule; a document the app itself reads does.

## The device tests: which release runs which

A check with a `layer` runs only on releases, after everything else has passed. Without one, a project has no device tests here,
and nothing below applies.

| `layer` | What it is | Point | Minor | Super-suite |
|---|---|---|---|---|
| `core` | Short and broad: the update over the last release, then each main function once | no | yes | yes |
| `feature` | One area in depth | no | when a changed file's rule names it, or no rule knows the file | yes |
| `super` | Too slow or too rare for the rest | no | no | yes |

- **The super-suite is every check there is.** It runs on a major release, when a rule says `"suites": "super"`, and
  when the owner asks: `work super`. That holds for each release, whatever its level, until one has passed.
- **A rule's `suites`:** names; `"all"`, for what the whole app shares; `"super"`; or `[]`, for the core test alone. Once there is a
  feature suite, every rule for the app must say, or the scripts stop: one that forgot would skip suites without a word.
- **A path no rule knows runs the core test and every feature suite on a minor,** not the super-suite. The report names it on every
  release. A new area gets its rule in the change that adds it. Start with a rule for each main folder.
- **A change that calls for the super-suite is never a point,** and the owner's "point" doesn't lower it: `level` reads the same
  rules. One that calls for a feature suite can be a point, and the report then says that suite didn't run. When an area must never
  ship without its suite, add it to `levels.minor` too.
- **`byHand`** names a test for that path which no release runs. The report then says it wasn't tested.
- **One command for all of them?** Give the feature suites `"in": "core"` and no `run`. The core check's command reads
  `PIPELINE_SUITES` and runs those too, so the devices are set up once. It must fail, or end with an infra code, if it skipped one.
- **`TESTS.txt`** in the run's log folder has what ran, why, and `NOT TESTED`. `tests -Base <tag> -Head <next tag> -Level minor` says it
  for a past release, and `tests -Last` when all of it last passed.
- **A worker's own device test** goes through `yield -Run "<command>" -Cleanup "<stop the devices>"`: it doesn't start beside an
  integration, and stops when one starts.

Which paths need what, and why there are three layers: `../../app-development/references/parallel-development.md` §4.

## The levels

```json
"levels": {
  "major": [ { "match": "^src/sync/protocol\\.ts$", "lines": "^[-+].*VERSION", "why": "old and new versions can't sync" } ],
  "minor": [ { "match": "^migrations/", "added": true, "why": "a new data format" } ],
  "screens": "^src/screens/.*\\.tsx$",
  "lines": 1200, "files": 40, "cadence": 10
}
```

A rule fits when a changed file matches `match`; with `lines`, only when one of its changed lines does; with `added`, only for new
files; with `count`, only from that many. `screens`, `lines`, `files` and `cadence` (point releases in a row) make a minor by size
alone, and are the only ones an owner's "point" can lower. 0 turns one off. Try them on past releases:
`level -Base <tag> -Head <next tag> -NoCadence`.

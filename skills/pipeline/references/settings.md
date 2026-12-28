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
| `worktrees.dir`, `.copy`, `.ignored` | `.claude/worktrees`, none, none | Where worktrees are; files a build needs that git ignores, copied into the ones the pipeline makes; patterns of ignored files that can be made again, so cleanup may remove them |
| `guards` | none | `{ "path", "why" }`: while a file is in that folder, nothing runs. For a folder that would start a paid test |
| `protected` | none | Path patterns whose conflicts the coordinator never resolves |
| `trailers` | none | `{ "paths", "trailer", "why", "pass", "owed" }`: a change there needs that line in a commit message |
| `version.file`, `.pattern`, `.code` | none | Where the version is, a pattern with `{version}` found exactly once, and one with `{code}` for a build number. No file: the version is the latest `v*` tag |
| `suite.checks`, `suite.rules` | the tests, for anything but documents | See below |
| `levels` | see below | What makes a release minor or major |
| `release.enabled`, `.artifacts` | off, none | Off: branches are merged, nothing is tagged. Artifacts: `{ "from", "as": "app-{version}.zip", "upload" }` |
| `prerelease.enabled`, `.build`, `.artifact`, `.as`, `.refuse`, `.check` | off | A private build of one commit. `as` must end in `-prerelease.<ext>` and hold `{version}` |
| `watcher.poll`, `.attempts`, `.fixers` | 60 s, 2, 2 | How often it looks; runs of one commit before it's left out; automatic fixes of one branch |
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
    { "name": "build",   "run": "npm run build", "on": "release" },
    { "name": "signing", "run": "npm run verify-key", "on": "release", "infra": "any" },
    { "name": "device",  "run": "pwsh -NoProfile -File tools/device.ps1", "infra": [2], "minutes": 30 },
    { "name": "journey", "run": "npm run journey", "levels": ["minor", "major"], "infra": [2], "minutes": 90 }
  ],
  "rules": [
    { "match": "^src/prompts/.*\\.md$", "checks": ["tests", "build"], "app": true, "why": "Markdown the app reads" },
    { "match": "^test/",                "checks": ["tests"],          "app": false, "why": "tests only" },
    { "match": "^src/",                 "checks": ["tests", "build", "signing", "device", "journey"], "app": true }
  ]
}
```

- **Checks** run in this order, and the ones with `levels` last. Join commands with `&&`: only the last exit code counts.
- **`infra`** lists the exit codes that mean the machine failed. A machine failure never sends a feature back, so a device check
  must tell the two apart. Without it every failure is the change's.
- **`levels`** is the place for long suites. Give each its own check, so what failed has a name.
- **Rules:** the first match wins. `app` says whether the change reaches the people who use it, so a release is worth making. A path
  no rule knows runs everything and counts as the app: a new folder is never skipped by accident. Markdown files, `docs/`, `.claude/` and
  `.github/` need no rule; a document the app itself reads does.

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

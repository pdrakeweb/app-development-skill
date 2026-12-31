#!/usr/bin/env bash
# validate-repo.sh - the checks this repo's own house rules imply.
#
# Repo-level validation, NOT part of the shipped skill: build.ps1 packages only
# skills/<name>/, so nothing here reaches a user's install.
#
# It encodes the checks that were being run by hand, because a check that lives
# in someone's memory is exactly the kind of claim this skill tells you not to
# trust. Runs locally with no arguments; CI calls the same script.

set -uo pipefail
# A failed cd would validate the wrong tree and could report a false pass.
cd "$(dirname "$0")/.." || { echo "cannot cd to repo root" >&2; exit 1; }

SKILL_DIR="skills/app-development"
FAIL=0

ok()   { printf '\033[32mok\033[0m    %s\n' "$*"; }
bad()  { printf '\033[31mFAIL\033[0m  %s\n' "$*"; FAIL=1; }
head_() { printf '\n\033[1m%s\033[0m\n' "$*"; }

need() { command -v "$1" >/dev/null 2>&1 || { bad "$1 is required but not installed"; return 1; }; }

# ---- PowerShell scripts ------------------------------------------------------
# Windows PowerShell 5.1 reads a BOM-less .ps1 as the ANSI codepage, not UTF-8.
# An em dash there decodes to a right curly quote, and PowerShell "treats smart
# quotation marks ... as normal quotation marks for strings" -- so the string
# ends early and the file stops parsing, with errors that point at the wrong
# lines and never name the encoding. Keep .ps1 pure ASCII; it is immune to how
# the file is read, where a BOM is invisible state an editor can drop.
head_ "PowerShell scripts"
for f in ./*.ps1 skills/*/scripts/*.ps1 skills/*/assets/*.ps1 tools/*.ps1 tools/pipeline/*.ps1; do
  [ -e "$f" ] || continue
  if LC_ALL=C grep -nP '[^\x00-\x7F]' "$f" >/dev/null 2>&1; then
    bad "non-ASCII in $f (breaks under Windows PowerShell 5.1):"
    LC_ALL=C grep -nP '[^\x00-\x7F]' "$f" | head -5 | sed 's/^/        /'
  else
    ok "ASCII-only: $f"
  fi
done

# ---- release plan ------------------------------------------------------------
head_ "Release plan"
# The release queue's arithmetic: pure functions, so they run wherever PowerShell 7 is.
if command -v pwsh >/dev/null 2>&1; then
  if out="$(pwsh -NoProfile -File tools/test-release-plan.ps1)"; then
    ok "release plan ($(printf '%s\n' "$out" | grep -c '^ok') checks)"
  else
    bad "release plan:"; printf '%s\n' "$out" | grep -v '^ok' | sed 's/^/        /'
  fi
else
  printf '      pwsh not installed - skipping the release plan test\n'
fi

# ---- interview check ---------------------------------------------------------
head_ "Interview check"
# Passes a settled record, and fails on each way a question can get lost.
bash -n "$SKILL_DIR/scripts/interview-check.sh" || bad "syntax: interview-check.sh"
if out="$(bash tools/test-interview-check.sh)"; then
  ok "interview check ($(printf '%s\n' "$out" | grep -c '^ok') checks)"
else
  bad "interview check:"; printf '%s\n' "$out" | grep -v '^ok' | sed 's/^/        /'
fi

# ---- phone status ------------------------------------------------------------
head_ "Phone status"
# Its pure half: the summary, what counts as a change, when to send. No gh, no network.
if command -v pwsh >/dev/null 2>&1; then
  if out="$(pwsh -NoProfile -File tools/test-phone-status.ps1)"; then
    ok "phone status ($(printf '%s\n' "$out" | grep -c '^ok') checks)"
  else
    bad "phone status:"; printf '%s\n' "$out" | grep -v '^ok' | sed 's/^/        /'
  fi
else
  printf '      pwsh not installed - skipping the phone status test\n'
fi

# ---- dispatch plan -----------------------------------------------------------
head_ "Dispatch plan"
# Unlike the two above, this one also runs on Windows PowerShell 5.1, so test it there where there is one.
ran=0
for ps in "pwsh" "powershell -ExecutionPolicy Bypass"; do
  command -v "${ps%% *}" >/dev/null 2>&1 || continue
  ran=1
  # shellcheck disable=SC2086
  if out="$($ps -NoProfile -File tools/test-dispatch-plan.ps1)"; then
    ok "dispatch plan, ${ps%% *} ($(printf '%s\n' "$out" | grep -c '^ok') checks)"
  else
    bad "dispatch plan, ${ps%% *}:"; printf '%s\n' "$out" | grep -v '^ok' | sed 's/^/        /'
  fi
done
[ "$ran" -eq 1 ] || printf '      no PowerShell installed - skipping the dispatch plan test\n'

# ---- pipeline ----------------------------------------------------------------
head_ "Pipeline"
# Its rules, one at a time. The rehearsal of the whole thing (tools/test-pipeline.ps1, Windows, about ten minutes) is run by
# hand before a release that touches skills/pipeline or skills/integrate.
if command -v pwsh >/dev/null 2>&1; then
  if out="$(pwsh -NoProfile -File tools/test-pipeline-parts.ps1 2>&1)"; then
    ok "pipeline ($(printf '%s\n' "$out" | grep -c '^ok') checks)"
  else
    bad "pipeline:"; printf '%s\n' "$out" | grep -v '^ok' | sed 's/^/        /'
  fi
else
  printf '      pwsh not installed - skipping the pipeline test\n'
fi

# ---- JSON --------------------------------------------------------------------
head_ "JSON"
if need python3; then
  for f in .claude-plugin/*.json; do
    [ -e "$f" ] || continue
    python3 -c "import json,sys; json.load(open(sys.argv[1], encoding='utf-8'))" "$f" && ok "valid: $f" || bad "invalid: $f"
  done
fi

# ---- skill metadata ----------------------------------------------------------
head_ "Skill metadata"
python3 - "$SKILL_DIR" <<'PY'
import json, pathlib, re, sys
skill = pathlib.Path(sys.argv[1])
fail = []
raw = (skill / "SKILL.md").read_text(encoding="utf-8")
m = re.match(r"\A---\r?\n(.*?)\r?\n---", raw, re.S)
if not m:
    fail.append("SKILL.md has no YAML frontmatter")
else:
    fm = m.group(1)
    name = re.search(r'(?m)^name:\s*"?([^"\r\n]+?)"?\s*$', fm)
    ver = re.search(r'(?m)^version:\s*"?(\d+\.\d+\.\d+)"?\s*$', fm)
    if not name: fail.append("no name: in frontmatter")
    if not ver:  fail.append("no semver version: in frontmatter")

    if name:
        n = name.group(1).strip()
        if len(n) > 64: fail.append(f"name longer than 64 chars: {len(n)}")
        if not re.fullmatch(r"[a-z0-9-]+", n): fail.append(f"name not lowercase/digits/hyphens: {n}")
        if re.search(r"(?i)\b(claude|anthropic)\b", n): fail.append(f"name uses a reserved word: {n}")
        if n != skill.name: fail.append(f"frontmatter name {n!r} != directory {skill.name!r}")

    # Replicates build.ps1's description walker, so CI fails before the build does.
    desc, in_desc = "", False
    for line in fm.split("\n"):
        d = re.match(r"^description:\s*(.*)$", line)
        if d: in_desc = True; desc += d.group(1); continue
        if in_desc:
            if re.match(r"^\s+\S", line): desc += " " + line.strip()
            else: break
    desc = desc.replace(">", "").strip()
    if not desc: fail.append("description is empty")
    if len(desc) > 1024: fail.append(f"description over 1024 chars: {len(desc)}")

    # Version drift between the two places a version is declared.
    pj = pathlib.Path(".claude-plugin/plugin.json")
    if ver and pj.exists():
        pv = json.loads(pj.read_text(encoding="utf-8")).get("version")
        if pv != ver.group(1):
            fail.append(f"version drift: SKILL.md {ver.group(1)} != plugin.json {pv}")

for f in fail: print(f"FAILED {f}")
sys.exit(1 if fail else 0)
PY
[ $? -eq 0 ] && ok "frontmatter, naming and version stamps agree" || bad "skill metadata"

# ---- the plugin's other skills -----------------------------------------------
# Small skills beside the main one (dispatch). No version of their own: they ship with the plugin's.
head_ "Other skills"
python3 - "$SKILL_DIR" <<'PY'
import pathlib, re, sys
main = pathlib.Path(sys.argv[1])
fail, seen = [], 0
for skill in sorted(p for p in main.parent.iterdir() if p.is_dir() and p != main):
    seen += 1
    f = skill / "SKILL.md"
    raw = f.read_text(encoding="utf-8") if f.exists() else ""
    m = re.match(r"\A---\r?\n(.*?)\r?\n---", raw, re.S)
    if not m: fail.append(f"{f}: missing, or no YAML frontmatter"); continue
    name = re.search(r'(?m)^name:\s*"?([^"\r\n]+?)"?\s*$', m.group(1))
    desc = re.search(r"(?m)^description:\s*(\S.*)$", m.group(1))
    if not name or name.group(1) != skill.name: fail.append(f"{f}: name does not match the directory")
    if not desc: fail.append(f"{f}: no one-line description")
    elif len(desc.group(1)) > 1024: fail.append(f"{f}: description over 1024 chars: {len(desc.group(1))}")
    if raw.count("\n```") % 2: fail.append(f"{f}: unbalanced code fences")
    # Everything it points at through its own directory must ship, the main skill's references included.
    for path in set(re.findall(r"\$\{CLAUDE_SKILL_DIR\}/([\w./-]+\.(?:md|ps1|sh|js))", raw)):
        if not (skill / path).exists(): fail.append(f"{f}: points at {path}, which does not exist")
    for n in re.findall(r"parallel-development\.md`?\s*§(\w+)", raw):
        if not re.search(rf"(?m)^## {n}[.\s·]", (main / "references/parallel-development.md").read_text(encoding="utf-8")):
            fail.append(f"{f}: parallel-development.md §{n} does not exist")
for x in fail: print(f"FAILED {x}")
print(f"checked {seen} more skill(s)")
sys.exit(1 if fail else 0)
PY
[ $? -eq 0 ] && ok "names, descriptions and pointers resolve" || bad "other skills"

# ---- docs integrity ----------------------------------------------------------
head_ "Docs"
python3 - "$SKILL_DIR" <<'PY'
import pathlib, re, sys
skill = pathlib.Path(sys.argv[1])
docs = list(skill.rglob("*.md")) + [pathlib.Path("README.md")]
fail = []
read = lambda f: f.read_text(encoding="utf-8")

# A pointer into ANOTHER skill is written `<skill>:<file>.md` and is not
# checked here: this skill is the base, and does not depend on any platform skill.
FOREIGN = r"(?<![a-z0-9-]:)"

# Every referenced reference file must exist - a dead pointer is worse than no
# pointer, because the agent follows it and finds nothing.
refs = set()
for f in docs:
    refs |= set(re.findall(r"`?references/([a-z0-9-]+\.md)`?", read(f)))
for r in sorted(refs):
    if not (skill / "references" / r).exists():
        fail.append(f"referenced but missing: references/{r}")

# Every "<file>.md §N" must point at a section that exists.
sections = {}
for f in (skill / "references").glob("*.md"):
    # Heading styles differ across files by age: "## 1. Title" in the original
    # references, "## 1 · Title" in newer ones. Both are section 1.
    sections[f.name] = set(re.findall(r"^## (\d+)(?=[.\s·])", read(f), re.M))
for f in docs:
    text = read(f)
    for name, have in sections.items():
        for n in re.findall(FOREIGN + re.escape(name) + r"`?\s*§(\d+)", text):
            if n not in have:
                fail.append(f"{f}: {name} §{n} does not exist (has {sorted(have, key=int) or 'none'})")

# Every bare "<file>.md" pointer in the references must name a file that exists.
known = {p.name for p in (skill / "references").glob("*.md")}
for f in (skill / "references").glob("*.md"):
    for name in re.findall(FOREIGN + r"`([a-z0-9-]+\.md)`", read(f)):
        if name not in known and name not in ("SKILL.md", "CLAUDE.md", "README.md"):
            fail.append(f"{f}: points at `{name}`, which is not in this skill's references/")

# Unbalanced fences silently swallow the rest of a file when rendered.
for f in docs:
    if read(f).count("\n```") % 2 != 0:
        fail.append(f"{f}: unbalanced code fences")

# A bare "scripts/x" resolves against the session's working directory - the
# user's project, which very often has its own scripts/ - not against the
# skill. Bundled scripts must be referenced through ${CLAUDE_SKILL_DIR}.
for f in [d for d in docs if d != pathlib.Path("README.md")]:
    for line_no, line in enumerate(read(f).split("\n"), 1):
        for m in re.finditer(r"(?<!CLAUDE_SKILL_DIR\}/)scripts/[a-z0-9-]+\.(?:sh|ps1|js)", line):
            if "${CLAUDE_SKILL_DIR}/" + m.group(0) in line:
                continue
            # A script of another skill in this plugin, reached from this one's directory.
            sibling = re.search(r"\$\{CLAUDE_SKILL_DIR\}/(\.\./[a-z0-9-]+/" + re.escape(m.group(0)) + ")", line)
            if sibling and (skill / sibling.group(1)).exists():
                continue
            fail.append(f"{f}:{line_no}: bare {m.group(0)} - prefix with ${{CLAUDE_SKILL_DIR}}/")

# Every script the docs promise must actually ship.
for f in docs:
    for s in set(re.findall(r"\$\{CLAUDE_SKILL_DIR\}/scripts/([a-z0-9-]+\.(?:sh|ps1|js))", read(f))):
        if not (skill / "scripts" / s).exists():
            fail.append(f"{f}: promises scripts/{s}, which does not exist")

for x in fail: print(f"FAILED {x}")
print(f"checked {len(docs)} docs, {len(refs)} reference links, "
      f"{sum(len(v) for v in sections.values())} sections")
sys.exit(1 if fail else 0)
PY
[ $? -eq 0 ] && ok "cross-references, fences and script promises all resolve" || bad "docs integrity"

printf '\n'
if [ "$FAIL" -eq 0 ]; then printf '\033[32mPASS\033[0m  repo validation clean.\n'
else printf '\033[31mFAIL\033[0m  repo validation failed.\n'; fi
exit "$FAIL"

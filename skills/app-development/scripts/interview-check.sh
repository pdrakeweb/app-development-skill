#!/usr/bin/env bash
# interview-check.sh - was every interview question settled, or did one get lost?
#
#   interview-check.sh <record.md>                    before the spec is written (Phase 0)
#   interview-check.sh <record.md> --docs <project>   before the spec is approved (Phase 1)
#
# The record is a markdown table: | Row | State | Answer | Basis |
# (references/intake-interview.md, "The interview record"). Lines that are not
# table rows are ignored, so the file may hold notes as well.
#
# Exit 0: every row is settled. 1: something is not, and each is named with its
# line. 2: the script was called wrongly or the record cannot be read.

set -uo pipefail

record="${1:-}"
project=""
if [ "$#" -eq 3 ] && [ "$2" = "--docs" ]; then project="$3"
elif [ "$#" -ne 1 ]; then
  echo "usage: interview-check.sh <record.md> [--docs <project folder>]" >&2; exit 2
fi
[ -f "$record" ] && [ -r "$record" ] || { echo "cannot read the record: $record" >&2; exit 2; }
[ -z "$project" ] || [ -d "$project" ] || { echo "no such folder: $project" >&2; exit 2; }

# Which Phase 1 documents are missing. A "D <name>" row in the record excuses one.
missing=""
if [ -n "$project" ]; then
  [ -s "$project/docs/APP_SPEC.md" ]  || missing="$missing spec"
  [ -s "$project/docs/DECISIONS.md" ] || missing="$missing decisions"
  [ -s "$project/CLAUDE.md" ]         || missing="$missing claude"
  compgen -G "$project/docs/intent/*.md" >/dev/null || missing="$missing intent"
  compgen -G "$project/docs/adr/*.md" >/dev/null    || missing="$missing adr"
fi

awk -v missing="$missing" '
function trim(s) { gsub(/^[ \t\r]+|[ \t\r]+$/, "", s); return s }
# A placeholder is not an answer.
function blank(s) { return s ~ /^[-.?_ ]*$/ || tolower(s) ~ /^(tbd|todo|n\/a|none yet|unknown)$/ }
# "confirmed: card" at the start or after a semicolon. Not inside other words: "not confirmed: ..." is a no.
function says(basis, word) { return tolower(basis) ~ ("(^|;)[ \t]*" word ":[ \t]*[^ \t]") }
function fail(where, why) { printf "FAIL  %s: %s\n", where, why; bad++ }

BEGIN {
  FS = "|"
  n = split("Q0 Q1 Q2 Q3 Q4 Q5 Q6 Q7 Q8 Q9 Q10 C1 C2 Triggers Playback", need, " ")
  for (i = 1; i <= n; i++) required[tolower(need[i])] = 1
  # Only the person can settle these, so an inferred answer needs their yes.
  theirs["q1"] = theirs["q9"] = theirs["c1"] = theirs["c2"] = 1
}

/^[ \t]*\|/ {
  row = trim($2); key = tolower(row); gsub(/\*|`/, "", key)
  if (key == "row" || key ~ /^[-: ]+$/) next
  isrow = (key in required) || key ~ /^f / || key ~ /^d /
  if (!isrow) next
  at = row " (line " NR ")"
  if (NF != 6) { fail(at, "needs exactly four columns: Row, State, Answer, Basis"); seen[key] = 1; next }
  state = tolower($3); gsub(/\*|`/, "", state); state = trim(state)
  answer = trim($4); basis = trim($5)
  if (key in seen) { fail(at, "appears twice"); next }
  seen[key] = 1

  if (key == "playback") {
    if (state == "skipped") {
      if (!says(basis, "declined")) fail(at, "only the person can skip this: play the answers back, or add \"declined:\" and their words")
    } else if (state != "confirmed") fail(at, "the answers have not been played back and confirmed")
    else if (blank(basis))    fail(at, "say where they confirmed it")
    next
  }
  if (key == "triggers") {
    if (state != "listed") fail(at, state == "open" ? "still open" : "state must be Listed or Open, not \"" trim($3) "\"")
    if (blank(answer)) fail(at, "list the follow-up rows that fired, or write none")
    triggers = tolower(answer); next
  }
  if (key ~ /^f /) follow[++follows] = substr(key, 3)

  if (state == "open") fail(at, "still open")
  else if (state == "asked") {
    if (blank(answer)) fail(at, "asked, but no answer is recorded")
    if (blank(basis))  fail(at, "say where they answered")
  } else if (state == "inferred") {
    if (blank(answer)) fail(at, "inferred, but no answer is recorded")
    if (blank(basis))  fail(at, "say what it was inferred from")
    if ((key in theirs) && !says(basis, "confirmed"))
      fail(at, "only the person can settle this: ask, then add \"; confirmed:\" and where")
  } else if (state == "skipped") {
    if (blank(basis)) fail(at, "skipped without a reason")
    if ((key in theirs) && !says(basis, "declined"))
      fail(at, "only the person can skip this: ask, or add \"declined:\" and their words")
    if (key ~ /^d / && !blank(basis)) excused[substr(key, 3)] = 1
  } else fail(at, "state must be Asked, Inferred, Skipped or Open, not \"" trim($3) "\"")
}

END {
  for (i = 1; i <= n; i++)
    if (!(tolower(need[i]) in seen)) fail(need[i], "no row. Asked, inferred or skipped?")
  if (triggers != "" && triggers != "none") {
    t = split(triggers, fired, ";")   # not a comma: "It locks, or hides content" is one row
    for (i = 1; i <= t; i++) {
      name = trim(fired[i]); if (name == "") continue
      hit = 0
      # "sync" is answered by "F sync" or "F sync: who wins", not by "F synchrotron".
      for (j = 1; j <= follows; j++)
        if (follow[j] == name || index(follow[j], name ":") == 1) hit = 1
      if (!hit) fail("Triggers", "\"" name "\" fired, but no \"F " name ": ...\" row answers it")
    }
  }
  m = split(missing, gone, " ")
  for (i = 1; i <= m; i++)
    if (!(gone[i] in excused)) fail("Phase 1 document", gone[i] " is missing, and no \"D " gone[i] "\" row says why")
  if (bad) { printf "%d not settled. Do not go on.\n", bad; exit 1 }
  print "ok    every interview question is settled"
}
' "$record"

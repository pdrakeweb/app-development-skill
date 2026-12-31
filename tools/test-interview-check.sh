#!/usr/bin/env bash
# test-interview-check.sh - the interview check passes a settled record, and
# fails on each way a question can get lost. A guard nobody has seen fail is
# not a guard.

set -uo pipefail
cd "$(dirname "$0")/.." || exit 1
CHECK="skills/app-development/scripts/interview-check.sh"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
FAILS=0

good() {
  cat <<'EOF'
# Interview record
Notes outside the table are ignored.

| Row | State | Answer | Basis |
|---|---|---|---|
| Q0 | Inferred | Professional developer | their profile |
| Q1 | Asked | A plant log. Not a shop | card, 3 May |
| Q2 | Inferred | Native app | the request |
| Q3 | Inferred | Phone only | the request |
| Q4 | Asked | Own phone, tested by hand | card |
| Q5 | Skipped | | settled in the design phase |
| Q6 | Inferred | None | the request says offline |
| Q7 | Asked | Preferences only | card |
| Q8 | Inferred | Notifications, enhancing | from Q1 |
| Q9 | Inferred | Never claims a watering that did not happen | the request; confirmed: card, 3 May |
| Q10 | Asked | Only me | card |
| Triggers | Listed | sync; any UI | |
| F sync: who wins | Asked | Newest | card |
| F any UI: empty screen | Skipped | | settled in the design phase |
| C1 | Asked | No adverts | card |
| C2 | Skipped | | declined: "nothing yet" |
| Playback | Confirmed | | card, 4 May |
EOF
}

# expect <name> <exit code> <text the output must hold> [args...]; the record is on stdin
expect() {
  local name="$1" want="$2" text="$3"; shift 3
  cat > "$TMP/record.md"
  local out code
  out="$(bash "$CHECK" "$TMP/record.md" "$@" 2>&1)"; code=$?
  if [ "$code" -eq "$want" ] && printf '%s' "$out" | grep -qF -- "$text"; then echo "ok    $name"
  else echo "FAIL  $name (exit $code, wanted $want and \"$text\")"; printf '%s\n' "$out" | sed 's/^/        /'; FAILS=$((FAILS+1)); fi
}
swap() { good | sed "s#^| $1 |.*#$2#"; }

good | expect "a settled record passes" 0 "every interview question is settled"
good | sed 's/$/\r/' | expect "Windows line endings pass" 0 "every interview question is settled"
good | grep -v '^| Q9 ' | expect "a question with no row" 1 "Q9: no row"
good | grep -v '^| C2 ' | expect "a closing question with no row" 1 "C2: no row"
good | grep -v '^| Playback' | expect "no playback row" 1 "Playback: no row"
swap Playback '| Playback | Open | | |' | expect "playback not confirmed" 1 "not been played back"
swap Q10 '| Q10 | Open | | card sent |' | expect "an unanswered card" 1 "still open"
swap Q7 '| Q7 | Asked | TBD | card |' | expect "a placeholder answer" 1 "no answer is recorded"
swap Q6 '| Q6 | Inferred | None | |' | expect "inferred from nothing" 1 "what it was inferred from"
swap Q5 '| Q5 | Skipped | | |' | expect "skipped without a reason" 1 "skipped without a reason"
swap Q1 '| Q1 | Inferred | A plant log | the request |' | expect "Q1 inferred, no yes" 1 "only the person can settle this"
swap C1 '| C1 | Inferred | No adverts | my draft; confirmed: |' | expect "an empty confirmed:" 1 "only the person can settle this"
swap C2 '| C2 | Skipped | | nothing came up |' | expect "C2 skipped by the agent" 1 "only the person can skip this"
good | grep -v '^| F sync' | expect "a trigger with no follow-up" 1 '"sync" fired'
swap Triggers '| Triggers | Listed | | |' | expect "triggers left empty" 1 "list the follow-up rows"
swap Triggers '| Triggers | Open | sync; any UI | |' | expect "triggers still open" 1 "Triggers (line 17): still open"
swap Triggers '| Triggers | Listed | sync; any UI; It locks, or hides content | |' | sed 's/^| C1 .*/| F It locks, or hides content: screenshots | Asked | Allowed | card |\n&/' |
  expect "a follow-up row with a comma in its name" 0 "settled"
swap Triggers '| Triggers | Listed | sync, any UI | |' | expect "triggers with a comma between them" 1 '"sync, any ui" fired'
swap Playback '| Playback | Skipped | | declined: "just build it" |' | expect "a playback they declined" 0 "settled"
swap Playback '| Playback | Skipped | | they were busy |' | expect "a playback the agent skipped" 1 "only the person can skip this"
swap Q9 '| Q9 | Inferred | Never lies | not confirmed: card sent |' | expect "not confirmed is not confirmed" 1 "only the person can settle this"
swap C2 '| C2 | Skipped | | they never declined: no answer |' | expect "nor is not declined" 1 "only the person can skip this"
swap Q9 '| Q9 | Inferred | Never lies | confirmed: card |' | expect "confirmed at the start" 0 "settled"
swap Q2 '| Q2 | **Asked** | Native | card |' | expect "a state in bold" 0 "settled"
swap Q2 '| Q2 | Done | Native | card |' | expect "an unknown state" 1 "state must be"
swap Q2 '| Q2 | Asked | Native | or web | card |' | expect "a stray column" 1 "exactly four columns"
{ good; echo '| Q2 | Asked | Kiosk | card |'; } | expect "a row twice" 1 "appears twice"

P="$TMP/project"; mkdir -p "$P/docs/intent" "$P/docs/adr"
echo x | tee "$P/docs/APP_SPEC.md" "$P/docs/DECISIONS.md" "$P/CLAUDE.md" "$P/docs/intent/purpose.md" >/dev/null
good | expect "no ADR and no reason" 1 "adr is missing" --docs "$P"
{ good; echo '| D adr | Skipped | | nothing here is expensive to reverse |'; } | expect "an excused ADR" 0 "settled" --docs "$P"
rm "$P/docs/DECISIONS.md" "$P/docs/intent/purpose.md"
good | expect "no intent documents" 1 "intent is missing" --docs "$P"
good | expect "no decision log" 1 "decisions is missing" --docs "$P"
good | expect "a project folder that is not there" 2 "no such folder" --docs "$TMP/nowhere"
out="$(bash "$CHECK" "$TMP/none.md" 2>&1)"; [ $? -eq 2 ] && echo "ok    no record" || { echo "FAIL  no record: $out"; FAILS=$((FAILS+1)); }

[ "$FAILS" -eq 0 ] || { echo "$FAILS failed"; exit 1; }

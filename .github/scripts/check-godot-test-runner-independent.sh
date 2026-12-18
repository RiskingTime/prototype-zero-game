#!/usr/bin/env bash
# Independent acceptance checks for run-godot-test.sh and the "Run Godot tests" workflow step
# (Claude, reviewer). Run from the repository root: bash .github/scripts/check-godot-test-runner-independent.sh
# A stand-in "godot" is placed first on PATH in a private temp directory. Nothing under godot/ is
# read or written, and no file matches godot/tests/*_test.gd.
set -euo pipefail
root=$(pwd)
runner="$root/.github/scripts/run-godot-test.sh"
workflow="$root/.github/workflows/godot-windows.yml"
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
mkdir -p "$temp/bin"
cat > "$temp/bin/godot" <<'STUB'
#!/usr/bin/env bash
# Behaviour comes from SCENARIO; the test name is the last argument (res://tests/<name>).
case "$SCENARIO" in
  good) echo "$MARKER: ok" ;;
  good_twice) echo "$MARKER"; echo "$MARKER: again" ;;
  good_stderr) echo "$MARKER" >&2 ;;
  good_crlf) printf '%s\r\n' "$MARKER" ;;
  extended) echo "${MARKER}X" ;;
  # The prefix is as long as the marker, so the character after its length is a space.
  not_line_start) echo "$(printf '%*s' "${#MARKER}" '' | tr ' ' '-') $MARKER" ;;
  lowercase) echo "$MARKER" | tr 'A-Z' 'a-z' ;;
  marker_then_script_error) echo "$MARKER"; echo 'SCRIPT ERROR: late' >&2 ;;
  marker_then_parse_error) echo "$MARKER"; echo 'SCRIPT ERROR: Parse Error: late' >&2 ;;
  marker_then_failed) echo "$MARKER"; echo 'Something FAILED: late' >&2 ;;
  marker_crash) echo "$MARKER"; exit 139 ;;
  marker_exit2) echo "$MARKER"; exit 2 ;;
  esc_quit) echo 'Quitting from Escape'; exit 0 ;;
  hang) echo "$MARKER"; sleep 30 ;;
  road_ok) echo "CAUSEWAY STABILITY PASSED: 10 checks - encounter.tscn, seeds 1-5 each: {}" ;;
  causeway_ok) echo "CAUSEWAY STABILITY PASSED: 10 checks - causeway.tscn, seeds 1-5 each: {}" ;;
  # Per-test behaviour for the aggregate workflow check.
  suite)
    case "${@: -1}" in
      res://tests/smoke_test.gd) echo 'SMOKE TEST PASSED' ;;
      res://tests/duel_test.gd) echo 'DUEL TEST FAILED: injected' >&2; exit 1 ;;
      res://tests/narrative_test.gd) sleep 30 ;;
      res://tests/causeway_test.gd) exit 0 ;;
      res://tests/encounter_hud_test.gd) echo 'ENCOUNTER HUD TEST PASSED' ;;
      res://tests/starting_scores_test.gd) sleep 30 ;;
      *) echo 'unexpected'; exit 3 ;;
    esac ;;
  *) exit 99 ;;
esac
exit 0
STUB
chmod +x "$temp/bin/godot"

failures=0
run() {  # run <scenario> <test name> <marker> -> prints status
  local status=0
  PATH="$temp/bin:$PATH" SCENARIO="$1" MARKER="$3" GODOT_TEST_TIMEOUT=2 \
    bash "$runner" "$2" > "$temp/log" 2>&1 || status=$?
  echo "$status"
}
expect() {  # expect <label> <want: 0|nonzero|124> <scenario> <test> <marker>
  local got
  got=$(run "$3" "$4" "$5")
  local ok=0
  case "$2" in
    0) [[ $got == 0 ]] && ok=1 ;;
    124) [[ $got == 124 ]] && grep -Fxq "TIMEOUT: $4" "$temp/log" && ok=1 ;;
    nonzero) [[ $got != 0 ]] && ok=1 ;;
  esac
  if [[ $ok == 1 ]]; then echo "OK   $1 (status $got)"; else echo "FAIL $1: wanted $2, got $got"; sed 's/^/     | /' "$temp/log"; failures=$((failures+1)); fi
}

M='CAUSEWAY TEST PASSED'
T=causeway_test.gd
expect 'C01 valid marker accepted' 0 good "$T" "$M"
expect 'C02 repeated marker accepted' 0 good_twice "$T" "$M"
expect 'C03 marker on stderr accepted' 0 good_stderr "$T" "$M"
expect 'C04 CRLF line ending accepted' 0 good_crlf "$T" "$M"
expect 'C05 marker with extra suffix rejected' nonzero extended "$T" "$M"
expect 'C06 marker not at line start rejected' nonzero not_line_start "$T" "$M"
expect 'C07 lowercase marker rejected' nonzero lowercase "$T" "$M"
expect 'C08 SCRIPT ERROR after marker rejected' nonzero marker_then_script_error "$T" "$M"
expect 'C09 Parse Error after marker rejected' nonzero marker_then_parse_error "$T" "$M"
expect 'C10 FAILED after marker rejected' nonzero marker_then_failed "$T" "$M"
expect 'C11 crash exit 139 after marker rejected' nonzero marker_crash "$T" "$M"
expect 'C12 exit 2 after marker rejected' nonzero marker_exit2 "$T" "$M"
expect 'C13 Escape-style exit 0 without marker rejected' nonzero esc_quit "$T" "$M"
expect 'C14 hang after marker reported as TIMEOUT' 124 hang "$T" "$M"
expect 'C15 other test marker rejected' nonzero good "$T" 'ENCOUNTER ACCEPTANCE PASSED'
expect 'C16 road stability accepts encounter.tscn' 0 road_ok road_stability_acceptance_test.gd ''
expect 'C17 road stability rejects causeway.tscn' nonzero causeway_ok road_stability_acceptance_test.gd ''
expect 'C18 causeway stability accepts causeway.tscn' 0 causeway_ok causeway_stability_acceptance_test.gd ''
expect 'C19 causeway stability rejects encounter.tscn' nonzero road_ok causeway_stability_acceptance_test.gd ''
expect 'C20 unregistered test rejected' nonzero good zz_unregistered_test.gd 'ZZ PASSED'
expect 'C21 camera intermediate AC marker rejected' nonzero good camera_acceptance_test.gd 'CAMERA AC1 PASSED'
expect 'C22 camera final marker accepted' 0 good camera_acceptance_test.gd 'CAMERA ACCEPTANCE PASSED'
status=0; PATH="$temp/bin:$PATH" SCENARIO=good bash "$runner" > /dev/null 2>&1 || status=$?
if [[ $status != 0 ]]; then echo "OK   C23 missing argument rejected (status $status)"; else echo 'FAIL C23 missing argument accepted'; failures=$((failures+1)); fi

# C24: every current test file is registered and its source prints the registered marker.
before=$failures
for test in "$root"/godot/tests/*_test.gd; do
  name=${test##*/}
  marker=$(sed -n "s/^  $name) marker='\\([^']*\\)' ;;\$/\\1/p" "$runner")
  if [[ -z $marker ]]; then echo "FAIL C24 $name has no registered marker"; failures=$((failures+1)); continue; fi
  prefix=${marker%% PASSED}
  if ! grep -rqF -- "$prefix" "$test" "$root"/godot/tests/*suite*.gd 2>/dev/null; then
    echo "FAIL C24 $name: marker '$marker' not found in its source"; failures=$((failures+1))
  fi
done
[[ $failures == "$before" ]] && echo 'OK   C24 every godot/tests/*_test.gd is registered with a marker found in its source'

# C25: the workflow's own "Run Godot tests" step, run unchanged on a mixed four-test suite.
python3 - "$workflow" "$temp/step.sh" <<'PY'
import sys, yaml
wf = yaml.safe_load(open(sys.argv[1]))
for job in wf["jobs"].values():
    for step in job["steps"]:
        if step.get("name") == "Run Godot tests":
            open(sys.argv[2], "w").write(step["run"])
            sys.exit(0)
sys.exit("Run Godot tests step not found")
PY
mkdir -p "$temp/suite/godot/tests" "$temp/suite/.github/scripts"
cp "$runner" "$temp/suite/.github/scripts/"
for n in smoke_test.gd duel_test.gd narrative_test.gd causeway_test.gd; do : > "$temp/suite/godot/tests/$n"; done
status=0
(cd "$temp/suite" && PATH="$temp/bin:$PATH" SCENARIO=suite GODOT_TEST_TIMEOUT=2 \
  GITHUB_STEP_SUMMARY="$temp/summary.md" bash -e "$temp/step.sh") > "$temp/suite.log" 2>&1 || status=$?
want=('| causeway_test.gd | FAILED | 1 |' '| duel_test.gd | FAILED | 1 |' '| narrative_test.gd | TIMEOUT | 124 |' '| smoke_test.gd | PASS | 0 |')
ok=1
[[ $status != 0 ]] || ok=0
for row in "${want[@]}"; do grep -Fxq "$row" "$temp/summary.md" || ok=0; done
[[ $(grep -c '^| .*_test.gd |' "$temp/summary.md") == 4 ]] || ok=0
if [[ $ok == 1 ]]; then echo "OK   C25 workflow step: all four rows reported, aggregate status $status"; else
  echo "FAIL C25 workflow step (status $status)"; cat "$temp/summary.md" 2>/dev/null; sed 's/^/     | /' "$temp/suite.log"; failures=$((failures+1)); fi

# C26: a suite whose only problem is a timeout must still fail the job.
mkdir -p "$temp/suite2/godot/tests" "$temp/suite2/.github/scripts"
cp "$runner" "$temp/suite2/.github/scripts/"
for n in encounter_hud_test.gd starting_scores_test.gd; do : > "$temp/suite2/godot/tests/$n"; done
status=0
(cd "$temp/suite2" && PATH="$temp/bin:$PATH" SCENARIO=suite GODOT_TEST_TIMEOUT=2 \
  GITHUB_STEP_SUMMARY="$temp/summary2.md" bash -e "$temp/step.sh") > "$temp/suite2.log" 2>&1 || status=$?
if [[ $status != 0 ]] && grep -Fxq '| starting_scores_test.gd | TIMEOUT | 124 |' "$temp/summary2.md" \
    && grep -Fxq '| encounter_hud_test.gd | PASS | 0 |' "$temp/summary2.md"; then
  echo "OK   C26 workflow step: a timeout alone fails the job (status $status)"
else echo "FAIL C26 workflow step with pass + timeout returned $status"; cat "$temp/summary2.md" 2>/dev/null; failures=$((failures+1)); fi

if [[ $failures != 0 ]]; then echo "INDEPENDENT RUNNER ACCEPTANCE FAILED: $failures check(s)"; exit 1; fi
echo 'INDEPENDENT RUNNER ACCEPTANCE PASSED: 26 checks'

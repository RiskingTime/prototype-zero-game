#!/usr/bin/env bash
# Writer controls. The stub exists only for this subprocess, outside the Godot suite.
set -euo pipefail
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT
cat > "$temp/godot" <<'STUB'
#!/usr/bin/env bash
case "$SCENARIO" in
  silent) exit 0 ;;
  wrong) echo 'OTHER TEST PASSED'; exit 0 ;;
esac
echo 'CAUSEWAY TEST PASSED'
case "$SCENARIO" in
  success) exit 0 ;;
  script) echo 'SCRIPT ERROR: injected' >&2 ;;
  parse) echo 'Parse Error: injected' >&2 ;;
  failed) echo 'Assertion FAILED' ;;
  timeout) sleep 10 ;;
  nonzero) exit 1 ;;
  *) exit 99 ;;
esac
STUB
chmod +x "$temp/godot"
check() {
  local scenario=$1 expected=$2 status=0
  PATH="$temp:$PATH" SCENARIO="$scenario" GODOT_TEST_TIMEOUT=1 \
    bash .github/scripts/run-godot-test.sh causeway_test.gd > "$temp/log" 2>&1 || status=$?
  if [[ $status != "$expected" ]]; then
    cat "$temp/log"
    echo "Runner self-check $scenario expected $expected, got $status"
    exit 1
  fi
  if [[ $expected == 124 ]]; then grep -Fxq 'TIMEOUT: causeway_test.gd' "$temp/log"; fi
  echo "Runner self-check OK: $scenario"
}
check success 0
for scenario in silent wrong script parse failed nonzero; do check "$scenario" 1; done
check timeout 124

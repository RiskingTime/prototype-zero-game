#!/usr/bin/env bash
# Private placeholder verification. No artifact upload or approved-media verdict.
set -euo pipefail
repo="$PWD"
tools="$repo/tools/art_isolation"
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
export GODOT_TEST_TIMEOUT=600
export PYTHONDONTWRITEBYTECODE=1
export XDG_CACHE_HOME="$root/cache" XDG_CONFIG_HOME="$root/config"
godot --version | grep -E '^4\.7\.2\.'
PINNED_SOURCE="$repo" python3 "$tools/test_isolation.py"
for mode in campaign developer centre; do
  python3 "$tools/prepare.py" "$repo" "$root/$mode-tests" --profile "$mode" --tests
  python3 "$tools/prepare.py" "$repo" "$root/$mode" --profile "$mode"
done
runner="$repo/.github/scripts/run-godot-test.sh"
(
  cd "$root/campaign-tests"
  for t in character_creation_acceptance character_sheet dialogue_layout profile_inventory_acceptance roll_dialog camp_landmarks_acceptance choice_routes_writer battle_rules_golden_trace combat_feedback encounter_backdrop encounter_units movement_presentation_acceptance questing_day_acceptance trading_acceptance atmosphere_acceptance cinematic_assets_acceptance dialogue_writer empty_campaign_start opening_identity remembered_choices_acceptance starting_scores questing_day_writer oak_journey_writer ford_targeting_acceptance ford_preview_acceptance ford_day_writer ford_direct_writer ford_preview_writer ford_presentation_writer ford_camera_writer ford_contract_writer ford_enc001_writer ford_extraction_writer ford_deployment_writer survival_ford_writer ford_illustrated_writer ford_illustrated_acceptance; do
    bash "$runner" "${t}_test.gd"
  done
  for t in clock skip scr01; do
    godot --headless --path godot --script "$tools/${t}_test.gd" 2>&1 | tee "$root/$t.log"
    ! grep -E 'SCRIPT ERROR|^ERROR:|FAILED' "$root/$t.log" || exit 1
  done
  grep '^PLACEHOLDER TIMING PASSED: 24' "$root/clock.log"
  grep '^C2 SKIP PROBE PASSED 136$' "$root/skip.log"
  grep "^SCR01 NAVIGATION PASSED" "$root/scr01.log"
)
(
  cd "$root/developer-tests"
  bash "$runner" ford_preview_acceptance_test.gd
  bash "$runner" ford_illustrated_writer_test.gd
)
cd "$root"
for probe in centre_test centre_outcome centre_story; do
  godot --headless --path "$root/centre-tests/godot" --script "$tools/$probe.gd" 2>&1 | tee "$probe.log"
  if grep -E 'SCRIPT ERROR|^FAIL|Parse Error' "$probe.log"; then exit 1; fi
done
grep -E '^CENTRE A PASSED ' centre_test.log
grep -E '^CENTRE OUTCOME PASSED ' centre_outcome.log
grep -E '^CENTRE STORY PASSED ' centre_story.log
for mode in campaign developer centre; do
  mkdir "$mode-win"
  godot --headless --path "$root/$mode/godot" --export-release "Windows Desktop" "$root/$mode-win/PrototypeZero.exe"
  test -s "$mode-win/PrototypeZero.exe"
  test "$(ls -A "$mode-win")" = "$(printf 'PrototypeZero.exe\nPrototypeZero.pck')"
  python3 "$tools/verify.py" "$mode-win/PrototypeZero.pck" --profile "$mode"
  godot --headless --main-pack "$root/$mode-win/PrototypeZero.pck" --quit-after 90 2>&1 | tee "$mode.log"
  ! grep -E 'SCRIPT ERROR|^ERROR:|FAILED' "$mode.log" || exit 1
  sha256sum "$mode-win"/*
done
python3 "$tools/windows_candidate.py" campaign-win private-check
mkdir web
godot --headless --path "$root/campaign/godot" --export-pack Web "$root/web/index.pck"
test "$(ls -A web)" = index.pck
python3 "$tools/verify.py" web/index.pck --profile campaign
sha256sum web/index.pck
echo 'Focused placeholder checks only. Full approved-media CI and all uploads remain on hold.' >> "$GITHUB_STEP_SUMMARY"

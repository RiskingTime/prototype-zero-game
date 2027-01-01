#!/usr/bin/env bash
# One process and one private log per test. Escape may quit Godot with status 0.
set -euo pipefail
name=${1:?Expected a Godot test filename}
shift
if [[ "$name" == ford_day_writer_test.gd && "$#" == 0 ]]; then
  failed=0
  for spec in "0 trial" "15 none" "15 trial" "18 none" "18 trial" "26 none" "26 trial" "16 none" "25 none"; do
    read -r seed mode <<< "$spec"
    echo "=== Ford day seed $seed $mode ==="
    bash "$0" "$name" "$seed" "$mode" || { rc=$?; if [[ $rc == 124 ]]; then failed=124; elif [[ $failed != 124 ]]; then failed=1; fi; }
  done
  exit "$failed"
fi
case "$name" in
  atmosphere_acceptance_test.gd) marker='atmosphere_acceptance_test PASSED' ;;
  battle_rules_golden_trace_test.gd) marker='BATTLE RULES GOLDEN TRACE PASSED' ;;
  battlefield_rules_acceptance_test.gd) marker='battlefield_rules_acceptance_test PASSED' ;;
  bridge_gift_acceptance_test.gd) marker='BRIDGE GIFT ACCEPTANCE PASSED' ;;
  bridge_writer_test.gd) marker='BRIDGE WRITER PASSED' ;;
  ford_camera_writer_test.gd) marker='FORD CAMERA WRITER PASSED' ;;
  ford_day_writer_test.gd) marker='FORD DAY WRITER PASSED' ;;
  ford_direct_acceptance_test.gd) marker='FORD DIRECT ACCEPTANCE PASSED' ;;
  ford_direct_writer_test.gd) marker='FORD DIRECT WRITER PASSED' ;;
  ford_illustrated_acceptance_test.gd) marker='FORD ILLUSTRATED ACCEPTANCE PASSED' ;;
  ford_illustrated_writer_test.gd) marker='FORD ILLUSTRATED WRITER PASSED' ;;
  ford_targeting_acceptance_test.gd) marker='FORD TARGETING ACCEPTANCE PASSED' ;;
  ford_preview_acceptance_test.gd) marker='FORD PREVIEW ACCEPTANCE PASSED' ;;
  ford_preview_writer_test.gd) marker='FORD PREVIEW WRITER PASSED' ;;
  ford_deployment_writer_test.gd) marker='FORD DEPLOYMENT WRITER PASSED' ;;
  ford_extraction_writer_test.gd) marker='FORD EXTRACTION WRITER PASSED' ;;
  ford_presentation_writer_test.gd) marker='FORD PRESENTATION WRITER PASSED' ;;
  oak_journey_writer_test.gd) marker='OAK JOURNEY WRITER PASSED' ;;
  ford_contract_writer_test.gd) marker='FORD CONTRACT WRITER PASSED' ;;
  oak_stream_writer_test.gd) marker='OAK STREAM WRITER PASSED' ;;
  ford_enc001_writer_test.gd) marker='FORD ENC001 WRITER PASSED' ;;
  survival_ford_writer_test.gd) marker='SURVIVAL FORD WRITER PASSED' ;;
  questing_day_acceptance_test.gd) marker='QUESTING DAY ACCEPTANCE PASSED' ;;
  questing_day_writer_test.gd) marker='QUESTING DAY WRITER PASSED' ;;
  camera_acceptance_test.gd) marker='CAMERA ACCEPTANCE PASSED' ;;
  camp_landmarks_acceptance_test.gd) marker='camp_landmarks_acceptance_test PASSED' ;;
  causeway_stability_acceptance_test.gd) marker='CAUSEWAY STABILITY PASSED' ;;
  causeway_test.gd) marker='CAUSEWAY TEST PASSED' ;;
  character_creation_acceptance_test.gd) marker='CHARACTER CREATION ACCEPTANCE PASSED' ;;
  character_sheet_test.gd) marker='CHARACTER SHEET PASSED' ;;
  choice_memory_writer_test.gd) marker='Choice memory writer test PASSED' ;;
  choice_routes_writer_test.gd) marker='Choice routes writer test PASSED' ;;
  cinematic_assets_acceptance_test.gd) marker='CINEMATIC ASSETS PASSED' ;;
  cinematic_player_test.gd) marker='CINEMATIC PLAYER PASSED' ;;
  cinematics_test.gd) marker='cinematics_test PASSED' ;;
  combat_feedback_test.gd) marker='COMBAT FEEDBACK PASSED' ;;
  dialogue_acceptance_test.gd) marker='dialogue_acceptance_test PASSED' ;;
  dialogue_layout_test.gd) marker='dialogue_layout_test PASSED' ;;
  dialogue_reveal_writer_test.gd) marker='dialogue_reveal_writer_test PASSED' ;;
  dialogue_roll_reveal_test.gd) marker='dialogue_roll_reveal_test PASSED' ;;
  dialogue_writer_test.gd) marker='dialogue_writer_test PASSED' ;;
  duel_test.gd) marker='DUEL TEST PASSED' ;;
  empty_start_acceptance_test.gd) marker='EMPTY START ACCEPTANCE PASSED' ;;
  empty_campaign_start_test.gd) marker='EMPTY CAMPAIGN START PASSED' ;;
  encounter_acceptance_test.gd) marker='ENCOUNTER ACCEPTANCE PASSED' ;;
  encounter_backdrop_test.gd) marker='ENCOUNTER BACKDROP TEST PASSED' ;;
  encounter_hud_test.gd) marker='ENCOUNTER HUD TEST PASSED' ;;
  encounter_rules_test.gd) marker='ENCOUNTER RULES TEST PASSED' ;;
  encounter_units_test.gd) marker='ENCOUNTER UNITS TEST PASSED' ;;
  identity_continuity_writer_test.gd) marker='IDENTITY CONTINUITY PASSED' ;;
  campaign_roster_acceptance_test.gd) marker='CAMPAIGN ROSTER ACCEPTANCE PASSED' ;;
  camp_party_writer_test.gd) marker='CAMP PARTY WRITER PASSED' ;;
  packing_writer_test.gd) marker='PACKING WRITER PASSED' ;;
  payment_writer_test.gd) marker='PAYMENT WRITER PASSED' ;;
  inventory_capacity_acceptance_test.gd) marker='INVENTORY CAPACITY ACCEPTANCE PASSED' ;;
  settings_mg01_acceptance_test.gd) marker='SETTINGS MG01 ACCEPTANCE PASSED' ;;
  settings_decisions_acceptance_test.gd) marker='SETTINGS DECISIONS ACCEPTANCE PASSED' ;;
  identity_continuity_acceptance_test.gd) marker='IDENTITY CONTINUITY ACCEPTANCE PASSED' ;;
  legacy_party_acceptance_test.gd) marker='LEGACY PARTY ACCEPTANCE PASSED' ;;
  legacy_party_writer_test.gd) marker='LEGACY PARTY WRITER PASSED' ;;
  initiative_cursor_acceptance_test.gd) marker='INITIATIVE CURSOR PASSED' ;;
  movement_parity_acceptance_test.gd) marker='MOVEMENT PARITY PASSED' ;;
  movement_phase_b_checkpoint_acceptance_test.gd) marker='PHASE B CHECKPOINT PASSED' ;;
  movement_phase_b_interface_acceptance_test.gd) marker='PHASE B INTERFACE PASSED' ;;
  movement_presentation_acceptance_test.gd) marker='MOVEMENT PRESENTATION PASSED' ;;
  movement_writer_test.gd) marker='MOVEMENT WRITER PASSED' ;;
  narrative_test.gd) marker='NARRATIVE TEST PASSED' ;;
  opening_identity_test.gd) marker='Opening and identity PASSED' ;;
  portrait_expansion_acceptance_test.gd) marker='portrait_expansion_acceptance_test PASSED' ;;
  profile_inventory_acceptance_test.gd) marker='profile_inventory_acceptance_test PASSED' ;;
  remembered_choices_acceptance_test.gd) marker='remembered_choices_acceptance_test PASSED' ;;
  road_stability_acceptance_test.gd) marker='CAUSEWAY STABILITY PASSED' ;;
  roll_dialog_test.gd) marker='ROLL DIALOG TEST PASSED' ;;
  smoke_test.gd) marker='SMOKE TEST PASSED' ;;
  starting_scores_test.gd) marker='STARTING SCORES TEST PASSED' ;;
  trade_writer_test.gd) marker='TRADE PASSED' ;;
  trading_acceptance_test.gd) marker='trading_acceptance_test PASSED' ;;
  washout_debit_test.gd) marker='WASHOUT DEBIT PASSED' ;;
  *) echo "No success marker registered for $name" >&2; exit 1 ;;
esac

# Run the original trading, identity and empty-start controls against their original opening
# balances. All other scripts and exports use the Alpha physical tills.
unset PZ_MERCHANT_PROFILE
case "$name" in
  trading_acceptance_test.gd|trade_writer_test.gd|empty_campaign_start_test.gd|empty_start_acceptance_test.gd|identity_continuity_acceptance_test.gd|identity_continuity_writer_test.gd)
    export PZ_MERCHANT_PROFILE=legacy_gold_v1 ;;
esac
test_args=()
if (( $# > 0 )); then test_args=(-- "$@"); fi
limit=120
case "$name" in
  movement_parity_acceptance_test.gd|movement_writer_test.gd|road_stability_acceptance_test.gd|causeway_stability_acceptance_test.gd) limit=300 ;;
esac
log=$(mktemp)
trap 'rm -f "$log"' EXIT
if timeout -k 5 "${GODOT_TEST_TIMEOUT:-$limit}" godot --headless --path godot --script "res://tests/$name" "${test_args[@]}" 2>&1 | tee "$log"; then
  :
else
  status=$?
  if [[ $status == 124 ]]; then echo "TIMEOUT: $name" >&2; exit 124; fi
  echo "Test process or log capture failed ($status): $name" >&2
  exit "$status"
fi

# Markers are literal prefixes with a word boundary. Ignore other tests' output.
awk -v marker="$marker" -v name="$name" '
  /SCRIPT ERROR|Parse Error|FAILED/ { bad = 1 }
  index($0, marker) == 1 && substr($0, length(marker)+1, 1) ~ /^([:[:space:]]|$)/ {
    if (name == "road_stability_acceptance_test.gd" && !index($0, " - encounter.tscn,")) next
    if (name == "causeway_stability_acceptance_test.gd" && !index($0, " - causeway.tscn,")) next
    found = 1
  }
  END {
    if (!found) print "Missing success marker for " name ": " marker
    if (bad) print "Godot reported an error for " name
    if (bad || !found) exit 1
  }
' "$log"

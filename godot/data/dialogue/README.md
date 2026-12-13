# Conversations (Stage 21A)

Each conversation is a dialogue-2 JSON file written by `tools/dialogue/export_dialogue_v2.py`
from its Google Sheet. Commit the exported JSON exactly as the exporter wrote it; do not edit it
by hand. Only conversations James has approved are production content.

| File | What it is |
|---|---|
| `MG01.json` | *A Bowl by the Fire*, Draft 2.5. Tovan names Bracken on arrival. The narrator calls Alden “the older man” during the bell exchange so the line works even if the player skipped introductions. |
| `catalogue.json` | The explicit list of conversations, portraits and backgrounds the game may use |

## How the game uses them

- `scenes/dialogue.tscn` plays any conversation. A host calls `configure(doc, facts, roll_d20)`
  before adding it to the tree; the story route instead calls `Dialogue.request(scene, routes)`
  and opens the scene, which then loads the conversation through the catalogue and uses the
  session's story facts. Each check's d20 is keyed to the session seed, the scene and the check
  node, so closing and reopening a conversation never changes or repeats a roll.
- Lines written on a check node itself play once, on either outcome: after the check result and
  before the outcome node's lines. Reopening the conversation never replays them.
- `scripts/dialogue/dialogue_validator.gd` applies the exporter's rules again before anything is
  shown. Rules that only exist in the workbook (duplicate rows, column headings, the Music tab)
  stay in the exporter.
- `GameState.story` is the session's Stage 18 FactStore. The catalogue declares two kinds of
  campaign fact for every conversation: `dialogue.<scene>.completed` (set when it exits) and
  `check.<scene>.<node>` (`unresolved`, `success` or `failure`, set when a check is rolled). New
  Game starts a fresh store. Nothing else from a conversation outlives its screen; reopening one
  rebuilds which follow-ups are open from the check facts.
- Portraits are looked up by the cast's portrait key. `selected_player` is the portrait chosen in
  the creator. `id` names the on-screen node (`Portrait_<id>`); `facing` is the way the painting
  faces, and companions facing right are mirrored to face the player. `stage_order` fixes the
  order on stage. A missing portrait shows the neutral placeholder and a missing background
  leaves plain charcoal; a conversation that fails to load or validate shows its diagnostic and
  a Return to Camp button that records nothing.

## Adding a conversation

1. Export the approved sheet with `python export_dialogue_v2.py <sheet>.xlsx` in a clean folder.
2. Copy `<scene>.json` here unchanged and add it to `scenes` in `catalogue.json`.
3. Add any new portrait under `assets/dialogue/portraits/` and background under
   `assets/dialogue/backgrounds/`, and register them in `catalogue.json`.
4. Open it from the route that should play it with `Dialogue.request()`.

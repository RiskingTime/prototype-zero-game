# Conversations and remembered choices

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
- `GameState.story` is the session's FactStore. The catalogue declares campaign facts for
  conversation completion, selected choices and check results. New Game resets them.
  Settings, Camp and missions preserve them. There is no disk save.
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

## Writing a later conversation that remembers an earlier choice

Use stable scene and node IDs. Keep them after publication even when dialogue wording changes.
For example, give a later player response the value `MG01.bell` in the optional **Requires Choice**
column on the **Tree** tab. Leave another route to an exit available even when the question
was never asked. Do not introduce the bell to a speaker who has no way to know about it.

| Tree field | Meaning |
|---|---|
| Player choice ID | A line spoken or acted by You. The node ID identifies the choice across scenes. |
| Remember | Optional. Yes or blank records a choice. No keeps it local. Checkboxes also work. Use only on player choices. |
| Requires | A node visited within the current conversation, such as `heard`. |
| Requires Choice | One earlier scene and player-choice node, such as `MG01.bell`. If both requirements are present, both must pass. |
| Answered | A menu's existing hide or mark rule. Mark can offer a topic again without recording an extra selection. |

The exporter writes `remember` and `requiresChoice` only for filled cells. Existing workbooks
need no migration. It checks the syntax and verifies an exit without optional unlocks from
every reachable state. The game checks that the referenced boolean belongs to the shared
story before opening a conversation. A missing source, typo or local-only reference gives
a recovery notice. Register the source conversation in the catalogue. The consumer never
declares another scene's choices for it.

### MG01 and the bell

| Event | Persistent evidence |
|---|---|
| Select a topic | `choice.MG01.name`, `choice.MG01.rescue` or `choice.MG01.place` becomes true. |
| Open the Wisdom check and back out | No roll, no selection and no outcome. |
| Roll | `choice.MG01.memory` and `check.MG01.memory` change together. The latter goes from unresolved to success or failure. |
| Succeed without asking | The memory stays private. `choice.MG01.bell` remains false. |
| Ask Alden about the bell | `choice.MG01.bell` becomes true. The question establishes disclosure, without establishing the bell's source. |
| Fail and ask Tovan about Bracken | `choice.MG01.hound` becomes true only on selection. |
| Choose rest | `choice.MG01.rest` becomes true. `dialogue.MG01.completed` is still written only at the actual exit. |

For a gameplay query use `GameState.story.read(Catalogue.choice_key("MG01", "bell"))`.
A choice records the player's action. It does not prove every reply finished playing.
On screen recreation the transcript and local menu history are rebuilt as before. Check
outcomes restore their follow-ups and prevent rerolls. Choice facts remain available independently.

Before submitting content, export the workbook and inspect the generated tree. Test the later
scene on both sides of each condition, including early rest. For a synthetic test, combine the
two `Catalogue.manifest_for` dictionaries in one FactStore. See `choice_memory_writer_test.gd`
and `choice_routes_writer_test.gd` for the cross-scene and live route examples.

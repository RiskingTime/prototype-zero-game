# Combat presentation — acceptance and human playtest checklist

Proposed requirements for approved future stages, not a claim of implementation or successful tests. See [technical specification](../../COMBAT_PRESENTATION.md) and [AGENTS.md](../../AGENTS.md). Tests are applicable to the approved scope; mark unimplemented checks not run, not passed. Record exact head and platform.

| ID / phases | Test | Expected outcome / evidence |
|---|---|---|
| BA-T01 / A–H | Run equivalent seeded action streams in normal, accelerated and instant modes, detailed and compact roll settings. | Identical gameplay rolls, AP, HP, status, cells, log, initiative, inventory and outcome; independent cosmetic RNG. No duplicate results. |
| BA-T02 / A | Player and AI legal movement including diagonal, obstructed and denied routes; zero AP; rapid repeated input. | Validated path in order, no teleport/shortcut, per-segment facing, exact final cell, no AP change from presentation; no overlapping actions or premature turn progression. Denied action produces no movement. |
| BA-T03 / A–H | Restart, leave scene, skip, missing clip/effect/audio, interrupted or timed-out sequence. | Exactly-once completion/cancellation; no stalls, orphan callbacks, VFX, lingering loops, duplicate input or visual state drift. Mandatory confirmations remain. |
| BA-T04 / B–H | Single-Artist Principle: side-by-side approved cinematic, dialogue, camp/town and tactical references at intended display size; inspect frames/eight facings and equipment. | Same artist impression, consistent character identity/ancestry/skin/hair/materials/palette, foot/hand anchors, silhouettes, pixel treatment and zoom readability. Both art approvers recorded. |
| BA-T05 / C | Melee windup/strike/defense/miss/hit/critical/recoil/defeat; detailed and compact roll presentation. | Contact and reactions match resolved result; no early reveal; HP and labels update at correct point; defeated unit visible as intended; recover/continue. |
| BA-T06 / B–H | Reusable-Engine Principle: demonstrate second compatible character/weapon, distinct spell configuration and second map using same system. | New assets/configuration only where compatible; document justified engine changes or limitations. Build for immediate gameplay requirement, design for reuse, demonstrate reuse, expand as necessary. |
| BA-T07 / D/E | Release, travel, impact, miss, heal, Slow expiry and Force Push; visual-only frost/fire/area fixtures as approved. | Correct source/target anchors, actual recorded victims/cells/displacement, readable effects; persistent effects expire; no visual collision/rules mutation or unauthorized spell. |
| BA-T08 / F | Footsteps by surface, attack/release/contact, effects, variations, spatial audio, mix, speech, normal/fast/instant and volume/mute. | Synchronized correct cues, balanced buses, no clipping/masking/double playback; cleanup on restart and exit; source/license/cost evidence. |
| BA-T09 / G | Living-World Principle: idle environment/characters, personality-specific barks and companion exchanges, low HP, opponent/environment trigger, repeated event, absent/dead speaker, unknown fact, story priority, subtitles/voice/mute. | Subtle motion, appropriate character-specific reactions, consistent voice/identity and relationship/knowledge gates; no spoilers, repeated chatter, competing voice, gameplay changes or blocked turns. Second encounter reuse. |
| BA-T10 / H | Mossgate Road and Causeway, representative roster, mouse/camera/zoom and controller where applicable, normal/accelerated/instant/reduced effects, Windows and Web from same SHA. | Readability, stable pacing, successful export and human checks; record FPS/frame time, settings, device/OS/browser/renderer and package size against baseline. Provisional 60 FPS target on agreed hardware. |

## Stability and gameplay gate

Before Phase A, independently review and complete the separate Causeway stability stage. Reproduce or characterize intermittent failures, preserve assertions and record repeatable passes on Mossgate Road and Causeway and full CI. For both maps, confirm readable combat, responsive movement and attacks, clear initiative and turn order, consistent outcomes, enjoyable normal/accelerated/instant playback when implemented and return to Camp. Report gameplay separately from visual quality.

## Future story acceptance — Wolves at the Ford

- Verify initial classless state and optional Camp visits, delayed departure with Mara and Tovan, and preserved opportunity. MG09 finish and Skip must each enter the same stream dialogue once; Bracken stops at the bank; Tovan grants one dagger. Test exact narration, question, ten reply labels in approved order, no separate class screen or preview, and one assignment of class and approved starting scores while preserving appearance, unresolved identity, decisions and inventory.

- Verify four individually player-controlled combatants and three AI wolves, subject to survival and individually rerolled initiative (1d10 + raw CON + gear, stable roster-order ties). Test each class with only the dagger as the player weapon. No scrolls on either side. Reject casting in both the interface and rules, including magical healing. Possession of the appropriate spell scroll is necessary alongside preparation and eligibility; class alone grants no spells. Preserve spell-enabled regression fixtures and existing consumption/preparation capacity. Preserve unrelated inventory.

- Verify victory advances toward the oak, with no early tally or duplicate reward. Keep Road and Causeway regression checks.

- Test all seven approved ford decisions from the technical specification. Before implementation resolve the Grey Wolf 24-vs-25-point discrepancy; check the approved final ordinary creature scores and the 28-point large wolf, HP, 3 AP, deployment, paths, sight, cover, companion control, flight and victory. Confirm shield proficiency before applying its bonus.

- Test skipping or accepting the gift, failed and valid potion use, trade and gear restrictions, protagonist incapacitation, total defeat, all three exits, fresh retry rolls and deterministic replay. Check no double grants, loot or immediate level gain.

- Test victory recovery, Camp rest, all-class discovery and transfer, sale and loss of the reusable Arcane Dart scroll. Report first-attempt wins, round counts, sample size, class and potion use. Balance targets are observational.

## Evidence record (copy per test run)

- Programme phase / official stage / test ID:
- Approved scope, seed and scenario:
- Branch, full head SHA, parent, PR, CI and exact artifact:
- Platform, OS/browser, device, renderer, input method, playback mode and settings:
- Expected / actual / pass, fail or not run:
- Screenshots/recording, measured FPS/frame time/build size where applicable:
- Cross-state reference IDs and both art approvals (if relevant):
- Reuse demonstration, provenance and actual costs (if relevant):
- Independent reviewer verdict, continuity findings, defects/deferred exceptions and next action:

Reviewer authors automated acceptance tests from approved scope; writer commits them unmodified. Headless tests use `_test.gd`, explicit timeout and exit status per AGENTS.md. Record actual CI and human tests separately. No release or merge implied by a pass.

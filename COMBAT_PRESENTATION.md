# Prototype Zero — Combat presentation technical specification

**Status:** Approved programme direction, 15 December 2026; proposed implementation contract. No runtime work, final asset, generation budget, new gameplay rule, merge or release is authorized by this specification. Follow [AGENTS.md](AGENTS.md) and [DEVELOPMENT.md](DEVELOPMENT.md). Google Drive planning counterpart: Prototype Zero / Prototype Zero - Battlefield Animation & Combat Presentation Development Plan.

## Return to the Oak — approved route, future implementation

Return to the Oak — approved design, 15 December 2026. Preserve the existing opening, initial character creation, rescue cinematic and A Bowl by the Fire (MG01). The protagonist remains classless during initial creation and Camp exploration. Camp visits and merchant conversations are optional. The player can choose to return to the forest with Mara and Tovan; waiting preserves the opportunity. On departure, play Smoke Beyond the Stream (MG09). Completion or Skip enters the same stream dialogue exactly once. Bracken stops at the bank. Tovan gives the player a dagger, their only weapon for this encounter regardless of selected class.

In the existing dialogue screen, narrate in italics “You take the dagger. Its weight feels familiar.” Tovan asks “What were you, before all this?” Offer only these ten reply labels in order — Knight, Archer, Cleric, Wizard, Paladin, Ranger, Bard, Scout, Mage, Sorcerer. No separate state, descriptions, attribute previews or preselected answer. Commit the chosen class and its starting scores once on selection. Preserve appearance, unresolved identity, earlier choices and inventory.

Wolves at the Ford is the next new battlefield test, before the fallen oak. The player controls the protagonist, Mara, Tovan and Bracken on their individual turns. AI controls three wolves. Each living participant rolls 1d10 + raw CON + gear each round, highest first with stable roster ties. Casting requires possession of the appropriate spell scroll in addition to applicable preparation and eligibility requirements. Class selection alone grants no spell availability. Nobody here has scrolls, so neither side may cast, including magical healing. Do not change scroll consumption or preparation capacity through this design amendment. After victory, continue toward the fallen oak; the brass tally is discovered only later.

This is a future runtime milestone. Stage 26 supplies offline CG-0 authoring infrastructure, the approved class catalogue, initiative and INT/WIS casting reconciliation, and documentation only for this future route. No runtime route, wolves, class-selection state, companion-control changes, scroll ownership implementation, animations or assets are included. Keep existing spell fixtures, Mossgate Road and Causeway coverage, the Causeway stability investigation and the approved presentation dependencies. No new stage number or implementation authorization follows from this decision.

The approved Stage 26 rules use raw Constitution for initiative. Roll once per living actor each round. Gear affects future rolls only. Re-establish seeded expectations after the class and casting corrections. The ford has no casting opportunities. Keep existing spell-enabled fixtures for Wizard INT, Cleric WIS and spell presentation coverage.

### Ford playtest decisions

Wolves at the Ford • Approved 15 December 2026, subject to playtesting. These are future story rules. Stage 26 records the design and keeps existing runtime encounters unchanged. Aim for 3–5 rounds and 80–90% first-attempt wins among new players. Measure results by class and potion availability before tuning.

1. Pack • Scores below use STR / DEX / CON / INT / WIS. All actors have 3 AP. The listed encounter HP values are fixed playtest values, not a general NPC/creature HP formula. Movement triplets are cumulative allowances for 1 / 2 / 3 AP. Two grey wolves each have 6/7/3/2/6, 16 HP and a 1 AP bite for 1d6. One large grey wolf has 8/7/5/2/6, 20 HP and a 1 AP bite for 1d8. All move 4/6/8. The proposed ordinary creature budget is 25 points. The supplied Grey Wolf vector totals 24, not 25; retain the owner-supplied values as design pending owner resolution before implementation. The approved large wolf totals 28, a stronger variant for this test. Do not silently alter scores.

AI favours isolated targets, then injured targets when access is equal. Approach from different directions and avoid needless travel through threatened areas. Severely injured wolves may flee, as may the final remaining wolf. Victory requires every wolf defeated or fled. No special attacks, poison or bleeding. Flight thresholds and exit handling need testing.

2. Companions • Mara, Archer, 3/9/4/6/3, 18 HP, longbow, leather armour and Fortify Position. Tovan, ogre Ranger, 7/7/4/3/4, 18 HP, longsword, leather armour and shield (+1 AC subject to proficiency). No special ability. Check Ranger shield eligibility before implementation. Bracken, Hound, 5/8/4/2/6, 18 HP, moves 4/6/8 and bites for 1 AP and 1d6. Allow movement, attack, Disengage and end turn. No armour, inventory or special ability. Hound is a creature profile outside the ten class replies. Companions total 54 HP; pack totals 52 HP. Protagonist HP and general NPC health formula remain to be decided in the dedicated rules stage.

3. Map • 15 × 15 isometric woodland at overcast dawn with rain approaching. Use the existing adjustable camera. A diagonal stream has a broad shallow ford and alternate routes. Forest floor and trail cost 1, mud and shallows cost 2. Impassable low rocks and fallen logs give cover. Mature trees block passage and sight. Deep water blocks passage. No fog of war, reinforcements or deployment screen.

Fixed starts for testing • Protagonist D12, Mara C13, Tovan E11, Bracken F10, grey wolves J7 and L9, large wolf K5. Verify legal cells, reachability, initial wolf visibility and time to reposition before contact across initiative orders.

4. Defeat and recovery • At 0 HP, an ally is incapacitated and leaves initiative until restored. The party can continue without the protagonist. No permanent deaths. After victory, restore incapacitated allies to 1 HP. Others retain remaining HP. Spent items stay spent. Rest at Camp restores full HP.

Full party incapacitation offers Retry Battle, Return to Camp or Main Menu. Retry restores the checkpoint immediately before combat, including class, scores, health, inventory, equipment, roster, story choices, dagger and deployment. Skip replaying MG09 and class dialogue. Refresh normal rolls, allow fixed seeds for tests and prevent duplicate grants, advancement or rewards.

5. First scroll • After victory at the ford, Bracken uncovers a leather case beneath the fallen oak. Preserve the bell and brass tally clues. Any class can discover the reusable Scroll of Arcane Dart. Record ownership explicitly; inventory and preparation mechanics are future implementation details. Require possession, eligibility and preparation for casting. No consumption on cast. Transfer, sale or loss removes access from the former holder. Permit trading once any introductory story requirement is met. Healing Light through Alden is a possible later introduction, not an approved runtime change.

6. Starting resources • The protagonist begins with simple clothing, zero gold and no weapons, armour, potions or scrolls. Leave browsing, conversations and normal trading available. At the potions tent Iven may give one free healing potion once, with no debt or mandatory visit. Only the active living actor can drink it for 1 AP, restoring up to 6 HP capped at maximum. Invalid use spends nothing. Tovan gives the dagger at the stream. It is the protagonist’s only weapon at the ford, regardless of class. Companion equipment stays personal throughout the introductory expedition. Prevent trade or transfer from bypassing this restriction without silently deleting purchases.

7. Results • Record the encounter outcome, participants and relevant events for future progression. Show concise results, then continue toward the oak. No wolf gold, equipment drops, compulsory harvesting or immediate level gain. Defer levelling. The scroll is a discovery at the oak, never a combat drop.

### Future dialogue and narrative cues (from the approved documentation patch; review during implementation)

Optional scene at Iven’s tent

Iven — “You’re the one they dragged out of the woods, aren’t you?”

Player — “Apparently.”

Iven — “Well, you look better than you did yesterday. Here. Take this with you.”

Player — “I haven’t any money.”

Iven — “Then try not to die before you can pay me.”

[Receive Healing Potion] • One gift, no debt.

At the fallen oak, after the ford

Bracken begins scratching at the damp earth beneath one of the exposed roots.

Tovan — “What’s he got there?”

Mara kneels and brushes aside the leaves. Beneath them lies a narrow leather case, darkened by the rain.

Mara — “This wasn’t here when we found you. Or perhaps we were too busy keeping you alive to notice.”

Inside is a tightly rolled piece of parchment. You recognize the writing. You have no idea how.

[Examine the scroll] • Scroll of Arcane Dart.

## 1. Foundational principles

1. **Single-Artist Principle.** All game states must look as though the same artist made them. Mossgate Style B and approved cross-state references govern cinematics, dialogue, creation, camp, towns, inventory, battlefield sprites, animation, environments and effects. Different compositions/resolutions are acceptable; character identity, visible pixel treatment, silhouette, anatomy, materials, lighting and colour logic remain coherent. A technical pass does not waive visual approval. Final art requires both designated art approvers under AGENTS.md.
2. **Reusable-Engine Principle.** Build for an immediate gameplay requirement, design for reuse, demonstrate reuse, and expand as necessary. Separate generic presentation capabilities from content definitions. A second compatible character, action or encounter must demonstrate reuse before a major shared system is accepted. Avoid both one-off encounter code and speculative frameworks.
3. **Living-World Principle.** Characters retain personality, relationships, beliefs, memories and environmental awareness across states. Ambient motion, idle gestures, reaction animations, contextual remarks, short companion exchanges and localized sound make the world feel alive between turns. Preserve tactical readability and narrative continuity. Do not let cosmetic events change gameplay or reveal unknown facts.

## 2. Verified baseline and scope

Documentation patch base on integration branch `godot-alpha-0.1` at `6b0e76b4311da63b93182fb7a225d119d506beaa`. Recheck the approved base before implementing. Godot 4.7.2, orthographic 3D board, nearest-filtered billboard `Sprite3D` art. `godot/scripts/encounter_rules.gd` provides `movement_path()`, `move()`, `use_action()`, `last_action` and `last_resolution`; `encounter.gd` coordinates player/AI actions, UI, detailed roll dialog and continuation; `encounter_units.gd` supplies facing, anchored sprite appearance and refresh; `combat_feedback.gd` displays compact results. Movement currently commits the destination cell immediately. Existing spell IDs: `arcane_dart`, `arcane_bolt`, `force_push`, `slow`, `healing_light`. Ray of Frost, Fire Bolt and Fireball are design examples or visual-only fixtures until separately approved rules exist. Fireball requires area targeting and multi-target resolution; do not add those rules in a presentation stage.

## 3. Architecture and data contract

Rules remain authoritative. The presentation director consumes immutable snapshots from successful rule actions; it must never call a rules RNG, reroll, spend AP, choose targets, calculate damage or mutate gameplay. Existing combat log and detailed roll dialog remain auditable. Use separate cosmetic RNG or deterministic event-derived cosmetic seeds. Proposed component boundaries (names and exact files to be settled in each approved stage):

- Combat Presentation Director: event queue, timing, completion, cancellation and continuation.
- Character Animation Controller: facing, clips, body/equipment profile, visual anchors and state transitions.
- Movement Controller: actual path playback; visual transform distinct from authoritative grid cell.
- Projectile Controller and Visual Effects Manager: reusable scenes and data-driven effects.
- Audio Manager: event-bound cues, variation, spatial playback and buses.
- Contextual Dialogue Director: nonblocking authored barks, short exchanges, gestures and subtitles; canonical narrative data reused.
- Animation, effect, audio and bark registries: stable IDs, schema version, validation, fallback and provenance linkage.

### 3.1 Action snapshot (proposed schema v1)

Use a per-battle session ID and monotonically increasing unique event serial; copy records before exposing them to presentation. Preserve existing `last_resolution` consumers. The following is an interface sketch, not an implemented serialization format:

| Field | Meaning |
|---|---|
| `schema_version`, `battle_session`, `serial` | Version and deduplication/cancellation identity |
| `actor_id`, `action_id`, `kind`, `team` | Existing actor/action identity; movement, melee, projectile, cast, heal, push, etc. |
| `origin_cell`, `destination_cell`, `path` | Exact committed path, ordered start through destination; empty when inapplicable |
| `targets[]`, `affected_cells[]` | Rules-resolved IDs and cells, never visual collision results |
| `results[]` | Target ID; hit/critical/defended/critical defense/effect; HP before/after, damage/heal/status, defeat, actual displacement path where applicable |
| `ap_before`, `ap_after`, `roll_record`, `battle_outcome` | Authoritative action accounting and reveal information |
| `presentation_profile_id` | Registry lookup, with safe fallback; no mechanics |

Fields may be optional according to kind, but required identity and outcome fields must be validated. Reuse existing resolution record rather than duplicating calculations. For movement, capture the exact path selected and validated before changing the logical cell; never reconstruct a path after mutation. Record AI and forced displacement through the same contract. A failed or denied action publishes no successful action event. Area records are future-compatible, not permission to implement area gameplay.

### 3.2 Sequence and synchronization

`validate/resolve once -> snapshot -> enqueue -> face/windup -> release/travel -> contact/outcome reveal -> recover -> complete -> continue turn`. Movement uses segment playback instead of contact. Detailed roll dialog and compact feedback use the same result; no premature result reveal or double feedback. Hold displayed visual positions/HP as necessary until the appropriate presentation marker while rules state stays authoritative. Input guard prevents another committed action or AI step while a blocking presentation is pending; keep appropriate camera and accessibility controls available. Zero-AP auto-end and encounter result transition occur after the required presentation/confirmation. Ensure every serial completes or cancels exactly once. Use bounded timeouts and fallback clips so absent assets, invalid references or failed VFX cannot stall turns. Restart/exit invalidate the session and cancel pending callbacks, tweens, timers, VFX, sound loops and queued chatter; reconcile visuals to authoritative state. Instant playback skips cosmetic waits, not mandatory player confirmations. Normal/accelerated/instant must produce identical seeded results.

## 4. Character presentation

Initial standard: transparent 128 x 128 source frames, eight established facings, approved 09C.2 Standard Feminine Human Master Template; ancestry scale and foot anchors follow existing approved profiles. Fixed NPC and modular fitting families are distinct; prove equipment fit across animated frames before expanding. Do not use rejected 09C references. Match cross-state identity, including approved ancestry, skin, hair, clothing and equipment. Preserve nearest-filtering, pick geometry, shadows and readable silhouettes at gameplay size.

Use `AnimatedSprite3D`/`SpriteFrames` or equivalent, `Tween` for segment transforms, and `AnimationPlayer` or explicit signals for timing. Prototype idle (4–6), walk/run (6–8), swing (6–8), thrust (4–6), bow draw/release and casting (6–8), defense (4–6), recoil (3–4), defeat (6–8) frames; counts and fps are experimental. Idle/walk loop; other states are one-shot unless justified. Defeated remains terminal unless rules permit recovery. Clip profiles: `clip_id`, body/gear compatibility, directions, frames, fps, loop, foot/hand/weapon anchors, contact/release/impact markers, reference asset IDs, fallback and approved version. Use static approved facing fallback and cosmetic visual offsets. Play footstep cues at contact. Melee: windup, strike/whoosh, impact/deflect/miss, recoil/defeat and recovery. Preserve logical reach and movement rules.

## 5. Effect catalogue and examples

Use small reusable textures/sprite sequences, Godot 3D meshes and shaders, `GPUParticles3D` or `CPUParticles3D` as appropriate for measured Windows/Web compatibility; transient lights and particles are cosmetic only. Families: beam, travelling projectile, area burst, aura, shield, force wave, persistent terrain/status overlay, impact burst. A beam connects source/target anchors; projectile uses visual trajectory and trail; area burst uses actual recorded affected cells when such rules exist; overlays expire from authoritative status state. No physics collision or effect radius decides gameplay.

Each versioned definition includes `effect_id`, action/clip profile, cast/release/travel/contact/recovery timing, source/target anchors, reusable family and component IDs, palette, scale, trajectory, speed, duration, particle/light budget, hit/miss/defense variants, cue IDs, status lifetime, fallback, provenance/reference IDs and approval state. Validate IDs, paths and finite durations. Author a second distinct configuration without modifying the core engine as reuse proof.

| Definition | Presentation | Rules status |
|---|---|---|
| Arcane Dart / Arcane Bolt | Shared travelling energy projectile, different size/intensity/trail | Existing |
| Force Push | Directional wave/dust; actual displacement path | Existing |
| Slow | Restrained persistent status overlay | Existing |
| Healing Light | Soft rising aura, actual restored HP | Existing |
| Ray of Frost | Textured pale beam, crystalline particles, mist, frost impact | Future/visual fixture only |
| Fire Bolt | Flaming orb, ember trail, small fire impact | Future/visual fixture only |
| Fireball | Projectile plus expanding natural flame/smoke/ember burst, brief warm light and recorded simultaneous target reactions | Future; separate area rules approval |

Ground effects in Avereth's style, avoiding cartoon bursts, gratuitous neon, excessive flashes or obscured grid/units. Visual acceptance compares approved cinematic/dialogue/camp art and runtime view at zoom. Support reduced effects and avoid dependence on colour alone.

## 6. Sound and living battlefield

Use shared cue IDs bound to animation markers: foot contacts by terrain, weapon whoosh/release, material impact/deflect, hit/exertion, magical charge/travel/impact and ambience. Candidate original SFX and consistent character voices may be produced with ElevenLabs only within approved budgets. Preserve exact prompt, model/settings, voice ID, license, source and derived assets, actual credits/cash and decision; link to Art Asset Register. Normalize/mix clips; bounded pitch variation and alternatives; `AudioStreamPlayer3D` for localized sounds as appropriate. Separate Music/Ambience/SFX/Voice buses, volume controls, voice ducking, no duplicate music or lingering loops. Temporary permitted cues may be used early. Check normal/fast/instant, hit/miss and scene transitions.

Reusable environment layers: wind, foliage, fire, smoke, insects, dust and water, subtle idle poses and natural gestures. Keep the environment active between turns without implying unrecorded hazards or blocking grid, picking or UI. Limit emitter count and respect reduced motion/effects.

### 6.1 Contextual character behaviour and battlefield dialogue

Use authored, validated lines and exchanges, not runtime generative dialogue. Reuse Character and Story Continuity Register, approved narrative facts and voices. A dialogue definition includes `line_id`, speaker/listener, trigger event, required alive/presence/location/status/relationship/known-fact conditions, priority, cooldown, non-repeat window, once-per-battle/ever flag (only persist where approved), subtitle, gesture/facing and voice cue. A short exchange may chain compatible lines with a bounded duration and interruption policy. Trigger examples: encounter start, enemy approach, hit/miss/critical, ally injury/healing, environmental observation, magic, victory/defeat, warning, taunt or encouragement. Select personality-specific remarks with independent cosmetic RNG. Story > tactical warning > companion exchange > ambient chatter; prevent overlap and repetition, no spoilers, no blocked turns, subtitles/mute/frequency controls. Only use facts already known by relevant speaker/player; do not invent a parallel canon or modify game facts/relationships through cosmetic speech. Idle behaviour is nonblocking. Cancel on exit/restart/defeat as appropriate. Start with Tovan and an approved companion; prove a second encounter can use the same system. Future camp/town reuse is design intent, not current implementation.

## 7. Programme phases and dependency gates

Phase IDs are planning labels, not official stage numbers. Each phase may contain multiple bounded approved stages. The Drive Project Pipeline is the milestone register; no schedule or credits committed.

| Phase | Depends on | Deliverable and acceptance gate |
|---|---|---|
| 0 Planning | Existing slice, art, governance | Reconciled plan, spec, procedures, registers, test matrix; exact-head docs review |
| Causeway stability (separate stage) | 0, Stage 26 reviewed and merged | Reproduce or characterize intermittent failure, correct root cause, repeatable passes on both existing maps, full regression suite and CI; no suppressed assertions |
| A Foundation | 0, verified Causeway stability | Director, snapshot, static-sprite path tween, player/AI continuation; seeded parity and no stalls |
| B Character animation | A, approved refs | One direction then approved eight-direction idle/walk study; cross-state art approval, second compatible character proof |
| Tactical restoration and loadout/consumables (separate stages) | A | Restore approved weighted movement, cover/LOS, opportunity attacks and Disengage; separately enforce outside-combat equip/prepare and valid 1-AP healing potion. Each requires separate authorization and review. |
| C Physical combat | A, B, verified tactical restoration; loadout/consumables before dependent item/healing effects | Swing/defense/miss/recoil/defeat, roll synchronization; second compatible weapon/unit |
| D Ranged | A, B, C | Shared projectile/release/contact; two distinct definitions without core rewrite |
| E Magic | D, A/C outcome contract | Reusable effect families using existing spells first; correct recorded status/targets and fallback; visual-only future fixtures |
| F Audio | A/C/D/E representative markers | Shared source/cue library, spatial mix, settings, cost/license evidence and sync |
| G Living environments/characters | A/B, F, narrative data | Idle environmental activity, gestures, barks/exchanges; personality, fact/relationship gating, repetition controls, second encounter |
| H Integration | A–G accepted or explicit exceptions | Both encounters, representative roster, accessibility/speed, Windows and Web, exact-head review, measured performance and art approval |

After the separately approved Causeway stability stage, Phase A first presentation implementation proposal: smooth movement with existing sprites only. No new artwork, magic, rules, final audio or dialogue. Require explicit writer/reviewer, stage number, base and scope approval. Initially prove seven reusable animation families with the existing combatants: idle, movement, melee attack, ranged attack, spellcasting, receiving damage and defeat. Experiment BA-01 begins with one walking direction from approved 09C.2; separate budget and final approval required. Track hypothesis, reference IDs, exact source prompts/settings, budget/actual spend, asset hashes, candidates, runtime evidence, decision and next test. Register planned vs generated vs approved assets distinctly.

## 8. Acceptance and evidence

Use [combat presentation visual and playtest checklist](godot/tests/combat_presentation_visual_checklist.md). Independent reviewer drafts acceptance tests under AGENTS.md; writer commits tests unmodified in approved code stages. Headless scripts use `_test.gd`, explicit timeout, pass/fail and exit code; keep existing tests green. Test same seeded decisions under all playback modes, legal/denied paths, player/AI, roll modes, kill, forced displacement, status expiry, cancel/restart/exit, missing assets and no duplicate events. No production fixture may alter rules without separate approval. Measure performance/build size on Windows and single-threaded Web from same head, including representative load, zoom, input/controller where applicable, and reported device/renderer/settings. Provisional target 60 FPS on agreed reference hardware; establish baseline before hard gate. Capture cross-state comparison and both required art approvals; record visual/audio/social playtests and continuity findings. Gameplay success for both existing battlefields: understandable combat, responsive movement and attacks, clear initiative and turn order, auditable outcomes, enjoyable normal/accelerated/instant playback and a natural return to Camp. Assess gameplay independently of art. No CI-only claim of visual, audio, hardware or release acceptance.

## 9. Governance and ownership

AGENTS.md is canonical and unchanged. One approved stage, writer and independent reviewer; review exact full SHA, re-review after any push, merge/promotion/release only with explicit authorization. Source and implemented interfaces live in GitHub; originals, plans, registers, experiment and playtest evidence in project Drive. Linked sources by title: Project Pipeline; Art Direction and Visual Style; Art Asset Register; Content Production Procedure Manual; Character and Story Continuity Register; Game States and Transitions; Narrative Sequence Architecture; Playtest & Feedback Log. Do not publish private asset links or personal information in public repository. Update milestone after each accepted stage with scope/dependency, base/head/parent, PR/CI, actual checks, caveats, budgets, evidence, continuity findings, approvals and deferred work. Frozen browser files remain untouched.

## Stage 29 Phase A | Shared movement playback

Road and Causeway share the scene-owned MovementPresenter. The only movement
debit is EncounterRules.move. It finds the same shortest path used for the
preview before changing the actor's cell, uses the existing AP tariff and
publishes a snapshot after payment. A rejected action leaves the last accepted
snapshot and both serials untouched. Poll movement_serial before and after a
command. Never infer movement from a stale record or an attack serial.

Each read of last_move returns a deep copy. Its value fields are battle_session,
serial, map_id, seed, round, actor_id, team, origin_cell, destination_cell,
path (including origin), ap_before, cost, ap_after, move_spent_before,
move_spent_after and termination_reason (completed). Restart increments the
battle session and clears movement_serial and last_move. A session and serial
identify one command. The attack resolution and dice path are independent.

Playback interpolates the existing anchored directional figures and their labels
for 160 ms per segment at Normal. The MovementSpeed button cycles Normal, 2×
and Instant. Changes apply immediately and are not persisted. Headless defaults
to Instant to retain legacy synchronous tests. Tests can explicitly select
normal or fast, set movement_presenter.manual_clock before starting and advance
step(seconds). Interactive games default to Normal. Instant resolves travel
only. Dice confirmation remains mandatory wherever detailed rolls are enabled.

While moving, reject actions and End turn, stop enemy scheduling and defer
character inspection until settlement. Escape completes travel. Manual zoom or
pan suspends tracking until F or the next turn. The painted Road tracks only
within zoom margins. Causeway clamps tracking to the map. Existing exact-tile
picking and drag controls remain available.

One scene continuation owns the post-move turn transition. The presenter
clears its active command before emitting finish or cancel. Restart and tree
exit cancel without advancing the old turn. Missing visuals and watchdog expiry
settle against committed state. No tween, presentation RNG or delayed damage
is involved. Cancellation never refunds AP or creates gameplay interruptions.

Future walk clips, equipment anchors and footstep or surface markers can
consume set_motion(actor_id, direction, phase) and the route. Keep the existing
feet anchor and eight direction names. Future idle, attack, projectile and
effect channels must not alter movement costs, attack serials or dice results.
Phase A requires no new art or sound.

Camera override belongs to the current session, round and initiative slot.
Refreshing the same turn retains it. Recenter requests wait through an active
drag. A new turn, even for the same actor, restores follow without changing
zoom or consuming a held drag as a board action. The presenter test clock
uses the same step function as engine playback and exposes no game control.

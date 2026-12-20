# Prototype Zero

Prototype Zero is a party-based, turn-based tactical fantasy RPG. **Godot Alpha 0.1** is the playable vertical slice in development. The long-term targets are Windows and Steam Deck through Steam.

## Game state framework

See the [approved game state framework](./GAME_STATES.md) for the five states, 15 subcategories and diagrams of state transitions, the Questing Day and shared systems. The playtest notes below describe a dated build.

## Play the Godot build

Open [godot/project.godot](./godot/project.godot) with Godot 4.7.2 stable and run the project (F5). For packaged playtests, use the Windows or itch.io Web artifact from the [same build run](https://github.com/RiskingTime/prototype-zero-game/actions/workflows/godot-windows.yml). Extract the entire Windows ZIP before launching `PrototypeZero.exe`. The Web ZIP is for upload to itch.io.

The root [index.html](./index.html) opens the frozen v0.13 rules prototype. The itch.io build runs Godot.

## What you can play

Gameplay baseline on 12 December 2026 • [playtested main commit](https://github.com/RiskingTime/prototype-zero-game/commit/9a8d26a891933765427f84fce97ae15a3a5d6ebe)

1. Choose **New Game**. Complete Identity and form, Face and hair, Marks and adornment, and Class. Finish to enter **Camp**.
2. Open the **Character Sheet** from Camp. Switch between Character Profile and Character Inventory to inspect attributes and manage equipment.
3. In **Town Square**, choose **Trouble at Mossgate** (Mossgate Road) or **Mossgate Causeway**. Review the briefing and select **Start mission**.
4. On the **Battlefield**, preview movement and take turns against enemy AI. Both battlefields support zoom. Only Mossgate Causeway supports panning. An **Encounter** is the fight on that board. Select a hero to inspect their Character Sheet and return to the fight.
5. After victory or defeat, choose **Return to Camp**.

The protagonist you create remains in Camp. Encounters use a fixed Knight, Archer, Wizard and Cleric. Equipping the protagonist does not change those heroes. Progress lasts for the session.

## Current limits and story design

- Potions, Equipment, Weapons and Merchant open placeholder panels. Load Game and Options are disabled. Settings currently opens character creation.
- The battlefield displays the outcome. A separate rewards screen, character progression and persistent saves remain future work.
- Dialogue and cinematics are design work. After mission selection a cinematic may replace, precede or follow dialogue. Camp can host either or both as companion stories unfold. Direct entry into combat remains possible.

## Development

- [Godot scenes](./godot/scenes), [GDScript](./godot/scripts) and [tests](./godot/tests) contain the active game.
- [AGENTS.md](./AGENTS.md) and [DEVELOPMENT.md](./DEVELOPMENT.md) describe the workflow. Stage branches target `godot-alpha-0.1`. Playtested changes reach `main` through approved promotions.
- [Migration notes](./GODOT_MIGRATION.md) cover the transition from browser rules to Godot.
- [Browser build notes](./CURRENT_VERSION.md), [changelog](./CHANGELOG.md), [history](./history/) and [releases](./releases/) preserve the earlier prototype.

## Collaboration

The project is public because the goal is to learn, experiment, and build something interesting rather than protect proprietary technology. Playtesting, design discussion, lore/story ideas, code review, and future contributions are welcome as the project matures.

## License

Code in this repository is available under the [MIT License](./LICENSE).

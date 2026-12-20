# Prototype Zero

Prototype Zero is a party-based, turn-based tactical fantasy RPG. **Godot Alpha 0.1** is the playable vertical slice in development. The long-term targets are Windows and Steam Deck through Steam.

## Game state framework

See the [approved game state framework](./GAME_STATES.md) for the five states, 15 subcategories and diagrams of state transitions, the Questing Day and shared systems. The playtest notes below describe a dated build.

## Play the Godot build

Open [godot/project.godot](./godot/project.godot) with Godot 4.7.2 stable and run the project (F5). For packaged playtests, use the Windows or itch.io Web artifact from the [same build run](https://github.com/RiskingTime/prototype-zero-game/actions/workflows/godot-windows.yml). Extract the entire Windows ZIP before launching `PrototypeZero.exe`. The Web ZIP is for upload to itch.io.

The root [index.html](./index.html) opens the frozen v0.13 rules prototype. The itch.io build runs Godot.

## Quest routes and build scope

Check the commit in the build before testing. The [12 December build](https://github.com/RiskingTime/prototype-zero-game/commit/9a8d26a891933765427f84fce97ae15a3a5d6ebe) is historical. Older packaged instructions may describe retired tests. See the [Deprecated Content Register](https://chatgpt.com/library?file_id=libfile_e8b8379215dc81918723664fa8f0130d&account_id=8c5c0d0c-3c16-4e7a-bbd1-0b0ed012e1dd).

1. Choose **New Game**, complete character creation and proceed through the films and opening conversation to **Camp**.
2. Open the **Character Sheet** from Camp. Switch between Character Profile and Character Inventory to inspect attributes and manage equipment.
3. **Return to the Oak** starts with the hunters at the **Campfire**. The quest includes **Wolves at the Ford** before reaching the oak.
4. **The Bridge Toll** is a separate quest reached via the northbound path.
5. Check the playtest brief for the exact build. Record any unavailable steps. The routes above describe approved design.

The fixed-party encounters from earlier builds are isolated regression tests. They do not define character equipment, quest objectives or the destination after combat.

## Historical build limits and story design

- Potions, Equipment, Weapons and Merchant open placeholder panels. Load Game and Options are disabled. Settings currently opens character creation.
- The battlefield displays the outcome. A separate rewards screen, character progression and persistent saves remain future work.
- In approved design, cinematics and dialogue can precede or follow each other. Camp can host both. Direct combat entry is possible when authored.

## Development

- [Godot scenes](./godot/scenes), [GDScript](./godot/scripts) and [tests](./godot/tests) contain the active game.
- [AGENTS.md](./AGENTS.md) and [DEVELOPMENT.md](./DEVELOPMENT.md) describe the workflow. Stage branches target `godot-alpha-0.1`. Playtested changes reach `main` through approved promotions.
- [Migration notes](./GODOT_MIGRATION.md) cover the transition from browser rules to Godot.
- [Browser build notes](./CURRENT_VERSION.md), [changelog](./CHANGELOG.md), [history](./history/) and [releases](./releases/) preserve the earlier prototype.

## Collaboration

The project is public because the goal is to learn, experiment, and build something interesting rather than protect proprietary technology. Playtesting, design discussion, lore/story ideas, code review, and future contributions are welcome as the project matures.

## License

Code in this repository is available under the [MIT License](./LICENSE).

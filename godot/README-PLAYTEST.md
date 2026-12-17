# Prototype Zero — Godot playtest

## Future battlefield animation stages

Once the ford route ships, test the ten dialogue choices and the scroll-free encounter using the linked checklist.

When a build includes an approved combat presentation stage, use the applicable checks in [Combat presentation — acceptance and human playtest checklist](tests/combat_presentation_visual_checklist.md). These are future acceptance requirements, not features claimed in this build. Report the exact build SHA and pass/fail/not run for each applicable check.

## This build: character creation, the first evening at camp and the first mission

1. Extract the Windows build ZIP and keep `PrototypeZero.exe`, `PrototypeZero.pck` and `BUILD.txt` together.
2. Open `PrototypeZero.exe`. The Road of Lanterns title screen opens. Select **New Game** with the mouse, or use the arrow keys or controller d-pad and press Enter or the controller's A button. **Load Game** and **Options** are not available yet; **Settings** opens character creation straight away, without a film and without starting a new game. The build appears at the bottom right, for example `Build 1a2b3c4`.
3. **New Game** plays the opening film, *Between Two Silences* (3 minutes), with sound. **Pause** and **Skip** sit in the bar under the picture. Space, P or the controller's Start button pauses and resumes; Esc or the controller's B button skips. You can also click the buttons, or move between them with the arrow keys or d-pad and press Enter or A. The film then opens character creation.
4. **Who are you?** Your character was found in the forest and remembers nothing, so there is no name or class to choose yet. Choose a gender, an ancestry (Human, Elf, Dwarf, Ogre, Goblin or Gnome) and one of ten hairstyles. Beards are part of the male hairstyles. The portrait changes straight away. Try hairstyle 10, then change ancestry and confirm slot 10 stays selected with the matching new portrait. All 120 portraits are available for playtesting. Final artwork selection is pending. Esc or the controller's B button returns to the title screen and keeps your choices.
5. Press **Begin**. The second film, *Where They Found You* (1 minute 44 seconds), plays with the same controls. If a film is missing or cannot play, a short notice appears and the game continues on its own.
6. **A Bowl by the Fire.** Your character, with the portrait you chose, joins Mara, Brother Alden and Tovan at the camp fire. Lines appear one letter at a time; **Text** at the top changes the pace (Slow, Normal, Fast or Instant). Space or **Show full line** completes the current line, and **Finish exchange** shows the rest at once. Then choose what to ask, with the mouse, the arrow keys and Enter, or the d-pad and A. The history on the right shows the newest line at the top. Scroll down to reread; new lines then arrive above without moving what you are reading, and **Newest ↑** returns to the top. *Try to recall the last thing you heard* is a Wisdom check: the difficulty is shown before you roll, **Back** returns to the questions without rolling, and **Roll** rolls a d20 once (there is no reroll). A numbered die tumbles for about a second and lands on your roll; Enter, Space, the controller's A button or a click on the die lands it at once. The result then shows the roll, bonus, total against the difficulty, and what it means. Press **Continue** to go on; Esc and the controller's B button do not close it. The result decides which follow-up question appears. The die is working art. *I need a moment* ends the conversation and opens Camp. The conversation plays once per game: **Settings → Begin** afterwards goes from the film straight to Camp. Listen for *Ash Beneath the Bowl* during dialogue. The opening and character creator use *The Roots Hold Their Breath*. The films play their own scores, and other playable scenes use *Last Watch at Mossgate*. Opening a panel or moving between scenes that share a cue should keep the music going.
7. **Camp.** Move between the five plaques, noticeboard and character controls with the arrows or D-pad. Press Enter or A, or click a plaque or the landmark it points to. Campfire starts focused. After the first conversation it lets you sit by the fire without replaying it. Blacksmith, Supplies and Potions open conversations. Choose Trade to see your bag on the left and the trader’s stock on the right. Blacksmith also previews Weapons and Equipment. Click the lower-left portrait to see your profile, or select Inventory. Your character starts as Unknown with ancestry, gender and “No class yet”. Open **The Bent Wren** or its noticeboard for **Town Square**. Choose **Trouble at Mossgate** or **Mossgate Causeway**, then **Start mission**. Before leaving, Back to Camp, Esc or B returns focus to the original control.
8. Close the window to exit. Selecting **New Game** again starts a new character and plays the opening film again.

The mission uses the four prebuilt combat heroes.

### Character Profile and Inventory

Open either page at Camp or select a hero on the battlefield. The created character has an illustrated portrait but no combat statistics or full-body sprite yet. Battle heroes use their own sprites. Hover or focus a stat to check its calculation. Choose an empty spell slot to browse spells, or select a prepared spell to remove it.

On Inventory, turn the preview with the two arrows. Appearance preferences last until New Game. Equipment layers are pending, so the base art may stay the same. Try filtering by Weapons and selecting the Cleric’s Holy Staff. Compare the attack, range and AC before equipping. Check that both the shield and mace return to the party, then switch to Profile. Back, Esc or controller B returns to the same battle without spending a turn.

### Compact cinematic playback checks (Stage 27)

Run on matching Windows and itch.io engineering builds from the same commit (verify `BUILD.txt`). Compare the original cinematics to compact playback on the same display and audio device. Record pass/fail/not run; do not treat headless clock or checksum checks as visual/audio sign-off.

1. Let each film play naturally once. Verify the picture stays 16:9, captions are readable without covering controls, speech aligns to captions and shot transitions, and fades and final audio are smooth. Confirm opening → creator and rescue → MG01 each occur exactly once.
2. Start again. Pause mid-line for 30 seconds, resume, and verify image, caption and audio resume together without jumping or repeating narration. Try Pause/Resume and Skip by mouse, Space/P, Esc, and on a physical controller Start/B and focused A. Hold/release the initiating control; it must not instantly skip the next scene.
3. Skip both films on a separate New Game. Confirm portrait/identity survives and MG01 plays only once. Leave MG01 for Camp, visit Settings then Begin, and verify the film returns to Camp without replaying MG01. Check scene music never overlaps the film soundtrack.
4. On Windows and cold-cache Web, record launch-to-playable and film-open-to-first-advancing-frame times; use comparable hardware, settings and cache policy. Record memory before playback, while advancing, and after leaving. Report visible stalls, missed cues, audio dropout, clipping, scaling or control problems (include resolution, device/browser and SHA).
5. Host-owned ambience looping and MG09 smoke are developer fixtures only, not new playable routes in Stage 27. Where a developer fixture is available, hold for at least one full cycle plus 30 seconds; listen for a seam and verify effect motion continues, host input remains usable and leaving stops sound. Record unavailable fixture/device checks as pending.

### Stage 27 observations for James

Record each film, build SHA, platform, device, timestamp and pass, fail or untested. Keep these observations separate from automated test results.

- Compare the last spoken word with caption disappearance and the next shot. Note whether the reported 0.3–0.5 s linger affects readability or narration sync.
- Time both cold and repeat opens to first moving frame and audible narration. Record stalls and memory before opening, at peak, after exit and after replay, with the measurement tool and units.
- Switch audio output mid-line and back. Record any silence, jump, repetition or premature exit and whether captions, narration and controls recover. Try an interruption longer than four seconds.
- In a browser, background the tab during playback for over four seconds, then restore it. Repeat while paused. Check playback position, audio, captions, pause state, controls and a single onward transition. Record any unexpected skip or duplicate audio.

## 4-vs-4 encounter

This engineering build contains the first 4-vs-4 battle: Knight, Archer, Wizard and Cleric against a Sword Brute, Light Melee, Bowman and Enemy Mage. The units use candidate character art that is not yet approved. The panels keep the combat names, so the Ogre is the Sword Brute, the Rampart Sentry is the Light Melee and the Ash Examiner is the Enemy Mage. HTML v0.13 is the rules reference.

1. Extract the Windows build ZIP and keep `PrototypeZero.exe`, `PrototypeZero.pck` and `BUILD.txt` together.
2. Start Trouble at Mossgate from Town Square and check that the build and seed appear under the turn order at the top, for example `Seed 123456 · Build 1a2b3c4`.
3. Units act in initiative order, shown at the top. On a hero's turn its reachable tiles are coloured by AP cost: green 1 AP, amber 2 AP, red 3 AP. Click a coloured tile to move.
4. Choose an action with the buttons at the bottom or keys 1–4. Legal targets are outlined. Hover over a target to see the hit chance, roll mode, AP cost and dice, then click the unit to act.
5. The Wizard has Arcane Dart, Arcane Bolt, Force Push and Slow. The Cleric's Healing Light targets the Cleric or an ally, once per round.
6. A hero's turn ends at 0 AP or with **End turn**. Enemies then act on their own.
7. After victory or defeat, select **Return to Camp** to see your character and choose another mission in Town Square. **Restart (same seed)** replays the same battle; **New battle** picks a new seed. Esc quits.

When reporting an issue, include a screenshot showing the seed and build line. An official release requires a successful Windows playtest.

## Battlefield views

Mossgate Road uses the painted backdrop by default. Two development views are available in the same build:

- **Registration guide** (`--backdrop=guide`): shows how the board lines up with painted scenery. The build line ends with `· Guide backdrop`.
- **Tiled board** (`--backdrop=tiles`): the original tiles, without the painting. The build line ends with `· Tiled board`.

To open one:

1. Open the extracted folder.
2. Right-click an empty area and choose **Open in Terminal**. On Windows 10, hold Shift, right-click and choose **Open PowerShell window here**.
3. Run `.\PrototypeZero.exe --backdrop=guide` (or `--backdrop=tiles`). Start Trouble at Mossgate from Town Square to see the selected view.
4. Include the build line in screenshots.

To launch a view by double-clicking instead, create a shortcut to `PrototypeZero.exe` and add ` --backdrop=guide` or ` --backdrop=tiles` to the end of the shortcut's **Target**.


### Trading check (Stage 25)

1. In a fresh game visit Blacksmith. Choose Trade. Select Greatsword on the right. The party is 40 gold short. Add Warhammer and Round Shield from the left. The exchange now costs 37 gold. Use − to remove a line and check the total.
2. Cancel with Esc or B. Verify that the conversation resumes and the selection is gone. Repeat the mixed trade and confirm once. Check 3 gold on the left and 127 on the right. Reopen the conversation and inspect Weapons for the Warhammer.
3. Visit Supplies and Potions. Check independent stock, category filters, prices and refusals. Return to Camp and inspect Inventory. Try a new game to reset the economy.

See [Trading rules](TRADING.md) for the provisional balance and review cases.

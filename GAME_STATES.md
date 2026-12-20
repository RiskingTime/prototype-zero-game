# Prototype Zero game state framework

**Approved 18 December 2026 · Clarified 20 December 2026**

Prototype Zero has **five primary game states and 15 subcategories**. To identify the active state, ask what the player controls right now. A screen is an interface within a state. A single Godot scene can host several states in succession.

## Five primary states

| ID | Primary state | Approved subcategories | Player activity |
| --- | --- | --- | --- |
| GS-01 | Cinematic | Story Sequence · Atmospheric Sequence | Watch or skip when offered. Either exit advances once to the same destination. |
| GS-02 | Character | Character Creation · Character Profile · Inventory and Equipment · Character Progression | Create the protagonist, inspect a character, manage permitted gear or make progression choices. |
| GS-03 | Location | Location Overview · Destination Selection · Rest and Sleep | Use the animated location portrait to explore, prepare, select a route or settle for the night. |
| GS-04 | Dialogue | Conversation · Trading · Persuasion and Checks | Speak, negotiate, trade or make a check. Closing a trade returns to the same speaker. |
| GS-05 | Battlefield | Tactical Combat · Combat Rolls · Battle Results | Inspect terrain, spend action points, resolve rolls and determine the encounter outcome. |

## How the game states connect

Camp, Mossgate Village Square and Ruined Shrine are distinct GS-03 Locations. Each has its own animated location portrait, an interactive illustration where the player selects people, objects, landmarks and paths to discover information, use services, prepare the party or choose a destination. Closing a service or conversation returns focus to the same portrait.

![Location connects to every other state. Character inspection can return to the same battlefield turn.](docs/game-states/states.png)

The arrows show possible transitions. There is no universal quest hub. Player input, the calling screen and authored conditions determine the next step. Unlisted pairs are unspecified. They grant no new permission and establish no blanket ban. Character inspection restores its caller. Other activities can also restore context, such as Trading returning to the speaker within Dialogue. The design defines no exclusive class of return states.

| From | To | Trigger | Conditions | Returns to caller? |
| --- | --- | --- | --- | --- |
| Cinematic | Character | Finish or skip | Opening creation step only in the documented route | No |
| Cinematic | Location, Dialogue or Battlefield | Finish or skip | Follow the authored exit once | No automatic return |
| Character | Cinematic | Confirm creation | Continue to the introductory film | No |
| Character | Location or Battlefield | Close inspection | Restore the caller. Preserve turn and selection in combat | Yes |
| Location | Character | Inspect party | Equipment changes during preparation | Yes |
| Location | Dialogue | Choose a speaker or service | Conversation may branch | If scripted |
| Location | Location | Visit a connected place | Local movement can be free | No automatic return |
| Location | Cinematic or Battlefield | Start an event or journey | Follow its entry conditions | No automatic return |
| Dialogue | Location, Cinematic or Battlefield | Close or resolve a conversation | Use the authored outcome | If scripted |
| Battlefield | Character | Inspect a unit | Inspection only | Yes, same turn |
| Battlefield | Dialogue, Cinematic or Location | Resolve the encounter | Apply the outcome once | No automatic return |

**Opening example.** New Game (application control) → Between Two Silences (GS-01) → Character Creation (GS-02) → Where They Found You (GS-01) → A Bowl by the Fire (MG01, GS-04) → Camp (GS-03).

At Camp, selecting Tovan changes the active state from Location to Dialogue. Closing the conversation returns control to the Camp portrait. The scenery can stay the same throughout.

## The Questing Day

![Preparation, commitment, peaceful and combat routes, resolution, rest and the next morning.](docs/game-states/day.png)

A **campaign** is a series of Questing Days linked by a common goal. Several campaigns can be active at once. In the example campaign *Rescue the Prince*, finding the trail can complete one quest and unlock a later quest to secure the prince’s release.

1. **Prepare.** From Location, visit Character or Dialogue as needed. Exploring locally or declining departure leaves the day available.
2. **Commit.** Confirm one quest or equivalent day-long activity. A Questing Day may revisit or skip states. Travel alone can occupy the day.
3. **Pursue the objective.** Negotiation may avoid a fight. A quest may also include several battles. Record encounter outcomes separately from quest completion.
4. **Resolve the attempt.** Success, failure and withdrawal after commitment all use the day. A terminal outcome bypasses ordinary rest. Capture follows its authored consequences.
5. **Rest.** When able, choose reachable shelter, account for food and lodging, apply recovery once and wake there the next morning.

## How shared systems connect the states

![Shared systems use campaign data across all five states. Player decisions update the campaign and affect later choices.](docs/game-states/systems.png)

The four groups below organize the shared systems for explanation. Each system carries rules or consequences across activities.

| Group | Shared systems |
| --- | --- |
| World and atmosphere | Time and calendar, weather, music and ambient audio |
| Party | Health and recovery, morale, relationships, experience and progression |
| Resources | Food and nutrition, inventory and equipment, carrying capacity, trading and currency |
| Story | Quests and objectives, journal and knowledge, narrative triggers |

For example, accepting Tovan’s dagger in Dialogue changes who carries it. The player can equip it in Character and use it on the Battlefield. Injuries sustained there can affect recovery at the next Location.

## Boundaries and open questions

**Approved distinctions.** Destination Selection belongs to GS-03 Location. Choosing a route or accepting a patrol agreement can lead to a preview. The explicit decision to leave or start a day-long activity commits the day. The next state depends on the route. In the Ford example, departure leads to MG09 (Cinematic), the stream conversation (Dialogue) and Wolves at the Ford (Battlefield).

**Two forms of rest.** Rest and Sleep is the GS-03 subcategory for settling the night. Rest and Recover replaces the day’s expedition and still requires ordinary overnight settlement. Its appearance under the historical Game Menu entry does not create a new state.

**Screens and systems.** Trading is an interaction within Dialogue. Closing trade restores the same speaker. Inventory and Equipment is an interface within Character. Shared systems preserve stock, balances, carriers and equipment after those screens close. Battle Results belongs to Battlefield. Results and loot screens do not add a sixth state.

**Unspecified routes.** Only Location to Location is explicitly listed as a direct same-state transition. Switching tabs, continuing a conversation or playing another shot need not change the primary state. Separate successive Cinematic, Character, Dialogue or Battlefield instances have no general transition rule. Dialogue to Character and back is also unspecified. Item transfers between characters are blocked during Dialogue and combat. That restriction alone does not decide whether inspection can open during Dialogue.

**Proposed and open.** Character Progression is an approved GS-02 subcategory. Its milestone trigger, callers and return behaviour remain proposed. Choosing a class at the stream is a GS-04 reply. The Journal is an approved system. Placement under Character remains open.

## Godot mapping at integration commit cf1b936

| Scene or script | Activity or responsibility |
| --- | --- |
| opening_screen | Application menu outside the five states |
| cinematic, dialogue | GS-01 Cinematic and GS-04 Dialogue respectively |
| character_creation | GS-02 Character / Character Creation |
| camp | GS-03 Location, GS-04 Dialogue or GS-02 Character, depending on input |
| town_square | Legacy GS-03 mission view embedded in Camp |
| battlefield, duel | GS-05 board and combat demonstrations |
| encounter, causeway | GS-05 regression battles |
| game_state.gd | Shared session data across scenes. No GS identifier. |

[GameState](./godot/scripts/game_state.gd) holds inventory, roster, market, packing, gifts, the Questing Day, story facts and a dice seed. A scene can host different activities. The GS labels do not require a one-scene-per-state implementation.

The legacy [Town Square view](./godot/scripts/camp.gd) is distinct from Mossgate Village Square. Retire legacy mission selections when replacements work. Keep regression battles available for tests.

## Reading the documentation

Opening menus, settings, loading, pause and quit are application controls. SCR-01 is the historical Opening screen. SCR-08 Dialogue corresponds to GS-04. SCR-01 through SCR-12 are historical screen entries, not state IDs. Use GS-02 **Character** wherever older documents say “Character Management”.

Use this framework when classifying gameplay. Dated screen numbers, scene names and build walkthroughs describe implementation history. Check the relevant commit and tests separately for playable behaviour.

The governing Google Drive documents are [Game States and Transitions](https://docs.google.com/document/d/1-tfOpc9Wx4sFub3N1CRuvXz0mDb1wnZD1Ba0AmDSJjw/edit), [Game Design v0.3](https://docs.google.com/document/d/1gqu1ChgAa7wUlIbt1jRycBCIQ8jm4goUWb5KZzCNJ6s/edit) and [Narrative Sequence Architecture](https://docs.google.com/document/d/11ZgU0pTWVBYO0uac-BaTK1la79eSCu-L9mvGvYElX9U/edit).

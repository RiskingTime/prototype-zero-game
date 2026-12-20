# Development Workflow

For campaign design and state transitions, see the [game state framework and three diagrams](./GAME_STATES.md). Use the five GS identifiers when describing player activities.

## Shared workflow (read first)

James Dunne alone approves all development and artwork, including final art. Consult Jeremy on creative direction and invite him to playtest. His feedback is advisory. Work can proceed without his reply or sign-off. Playtest and release emails are notifications, not requests for approval. Independent technical review still applies.

Before changing anything, read [`AGENTS.md`](./AGENTS.md). It is the canonical workflow for people and coding agents: roles, approval gates, branch naming, review of the exact commit, report and handoff format, and test conventions. Claude Code loads it through [`CLAUDE.md`](./CLAUDE.md). If this file and `AGENTS.md` disagree, `AGENTS.md` wins.

## Current phase

Prototype Zero is in the Godot phase. Active development happens in `godot/` on the `godot-alpha-0.1` integration branch; see [`GODOT_MIGRATION.md`](./GODOT_MIGRATION.md).

Browser v0.13 (`index.html`, `history/`, `releases/`) is frozen as the rules reference and is no longer developed. The browser release process, browser-stage exit criteria and Godot transition notes below are kept as the record of the browser phase.

## Compact cinematic playback (Stage 27)

Stage 27 introduces the reusable compact timeline player for the existing opening and rescue films. See [cinematic tooling, pinned masters and measurement procedure](tools/cinematics/README.md) and the [playtest checklist](godot/README-PLAYTEST.md#compact-cinematic-playback-checks-stage-27). Preserve the original OGV masters in Git, verify source checksums and exclude OGVs from exported PCKs. Treat isolated media savings, matched build sizes, startup and memory measurements as separate evidence. The existing route and portrait/MG01 persistence are unchanged; loop and MG09 support do not add story progression. Do not claim target-platform visual/audio sign-off before manual evidence is recorded.

### Consolidated playtest and promotion to main

James approved this revised sequence on 17 December 2026. It supersedes the earlier instruction to start Stage 28 immediately after integration. Codex writes and performs authorized merges. Claude independently reviews. Record James’s explicit approval for each merge under AGENTS.md. A playtest build does not authorize a release, public upload or tag.

1. Finish [PR #45](https://github.com/RiskingTime/prototype-zero-game/pull/45) against `godot-alpha-0.1`. Claude supplies independent coverage for both films and dependent transitions. Codex verifies hashes, integrates the tests unchanged and fixes defects. Keep all assertions covered. Require full Godot and CG-0 CI, both export audits and Claude’s approval of the exact final SHA. Re-review any push.
2. After James authorizes #45, merge into integration and verify post-merge CI. PRs #42–44 are already included. Do not replay them. Record the candidate SHA and tree and hold further feature changes.
3. Give James Windows and itch.io-ready ZIPs built from that same integration SHA, with checksums and build identification. Verify index.html at the web ZIP root. Follow the linked playtest checklist on Windows and browser, including cold load, memory, audio and caption timing, controls, pause, skip and natural completion. Check opening → creation → rescue → MG01 → Camp, portrait and choices, profile, inventory, trade, Constitution initiative, both maps and return to Camp. Record failures and untested devices explicitly. Resolve blockers and repeat affected checks on any replacement build.
4. After James accepts the playtest, open one promotion PR from `godot-alpha-0.1` to `main`. Review the entire delta, including earlier integrated stages. Confirm frozen browser files are unchanged, CI passes and the proposed result matches the tested tree. Obtain Claude’s review and James’s explicit promotion authorization. If the candidate or base moves, reassess the diff and renew review. Retest any changed tree.
5. Merge the authorized promotion, verify the resulting tree against the tested candidate and record green CI on `main` before starting Stage 28. Stop on discrepancies. Stage 28 covers Causeway stability and repeatable passes on both maps. Stage 29 covers Phase A movement with existing sprites only after Stage 28 review, authorized integration merge and green post-merge CI. Both implementations were approved on 15 December 2026 and remain sequential.

### Cinematic storage

For new films, archive production masters in Google Drive and verify SHA-256 checksums against the retrieved originals. Record the archive reference, hashes, build recipe and tool versions. Commit compact runtime packs, manifests and reproducible tooling. Keep new production videos out of Git. The two existing OGVs remain pinned for comparison until a separately reviewed migration replaces those checks. No history rewrite or deletion. Report download savings separately from repository storage.

## Battlefield animation and combat presentation programme

The next new story battlefield is Wolves at the Ford. See [Return to the Oak](COMBAT_PRESENTATION.md#return-to-the-oak--approved-route-future-implementation) for approved future scope. Stage 26 retains the existing runtime routes; Wolves at the Ford and scroll ownership are future runtime requirements only. CG-0 remains offline authoring infrastructure; see [character generation](CHARACTER_GENERATION.md). The [CG-0 acceptance contract](tools/character_generation/CONTRACT.md) records the agreed writer/reviewer interface.

The approved programme direction is documented in the Drive **Prototype Zero - Battlefield Animation & Combat Presentation Development Plan** and the version-controlled [combat presentation technical specification](COMBAT_PRESENTATION.md). The Single-Artist, Reusable-Engine and Living-World principles govern every relevant phase. Build for an immediate gameplay requirement, design for reuse, demonstrate reuse, and expand as necessary.

Stage 26 is merged. Follow the consolidated playtest and main promotion sequence above before Stage 28 and Stage 29. Preserve the approved tactical restoration and outside-combat loadout/1-AP potion dependencies. Dedicated NPC/creature rules, reference-permission resolution, first character pilot and expanded content follow the battlefield-first roadmap. No future implementation is authorized by this ordering alone.

Use the [combat presentation acceptance and playtest checklist](godot/tests/combat_presentation_visual_checklist.md) for applicable approved stages. Programme phases 0 and A–H are planning labels, not authorized implementation stages. `AGENTS.md` remains canonical for scope, writer/reviewer assignment, exact-head review, final art approval, merge and release.

## itch.io browser build for every Godot release

Ship Windows and Web from the same release commit. Download the **PrototypeZero-ItchIO** artifact from that commit’s Actions run. The downloaded ZIP is ready to upload as-is. Archive it alongside the Windows ZIP and include its link in the release handoff to James.

On the private itch.io project, James sets the project kind to **HTML**, uploads the new Web ZIP, enables **This file will be played in the browser**, and saves. Open the player page with tester access, launch the game, and choose New Game. Give Jeremy the private player link once that version is live.

## Godot playtest build email (engineering tests)

When a new Godot Windows build passes export in CI and is ready to test, email James and Jeremy. This email announces an **engineering test build**. It can be sent before official release approval. It is not the release-completion email described below, which is sent only for an official release that James has approved.

**From:** `james@markdalemanagement.com`. **To:** `james@markdalemanagement.com` and `JeremyRMulder@gmail.com`. Whoever confirms the build is ready (normally the stage writer) sends it. If that agent can't send email, it puts the finished email text in its report for James.

**Subject:** `[Engineering test] Prototype Zero Godot <version> — Windows build <7-character commit SHA>`

**Before sending, check that:**

- the GitHub Actions run succeeded, including the Windows export step;
- the run's commit is the commit named in the email;
- the download link belongs to that run, and the artifact hasn't expired (artifacts expire 30 days after the run).

**Body, in this order:**

1. **Label.** First line: "Engineering test build, not an official release."
2. **Download.** Put this near the top so it stands out. The default download is the exact artifact link for that run, `https://github.com/RiskingTime/prototype-zero-game/actions/runs/<run-id>/artifacts/<artifact-id>`, which is shown on the run page and in the upload step's log. Say that downloading needs a free GitHub account and sign-in (the repository is public, so no other access is needed), and give the expiry date. Then give the Actions run page, `https://github.com/RiskingTime/prototype-zero-game/actions/runs/<run-id>`, as the fallback (download from its Artifacts section).
3. **Build.** Version as written in `BUILD.txt` (for example, `Godot Alpha 0.1`), the full commit SHA, the branch and the PR link.
4. **What changed** since the last tested build, in a few bullets.
5. **Extract and launch.**
   1. First time only: create a free GitHub account at `https://github.com/signup`, then sign in to GitHub in the same browser.
   2. Download the ZIP from the link in this email.
   3. Right-click it and choose Extract All, into a new folder. Don't run the game from inside the ZIP.
   4. Keep `PrototypeZero.exe` and `PrototypeZero.pck` together in that folder.
   5. Open `BUILD.txt` and check that its commit matches the SHA in this email.
   6. Double-click `PrototypeZero.exe`. If Windows SmartScreen or any other security warning appears, stop and don't bypass it. Reply with the exact warning text (a screenshot helps), and before going any further, confirm that the ZIP came from the Actions run named in this email and that the commit in `BUILD.txt` matches that run's commit.
6. **Playtest.** The numbered checklist for this build, each step with its expected result. For Godot Alpha 0.1, use this sequence. Choose New Game. Watch or skip *Between Two Silences* and confirm the creator opens. Choose an ancestry, gender and hairstyle, then select Begin. Watch or skip *Where They Found You* and confirm *A Bowl by the Fire* (MG01) opens. Ask a question, try the Wisdom check and verify the result unlocks a follow-up. Choose *I need a moment* and confirm Camp opens. In Town Square, select Trouble at Mossgate and start the mission. Confirm Mossgate Road opens, use the mouse wheel to verify zoom, then press Esc on the battlefield with no panel open and confirm the game exits.
7. **Feedback.** Ask each tester to reply to all with pass or fail for each checklist step, the commit from `BUILD.txt`, their Windows version, the exact text of any warning or error (screenshots help), and anything that was confusing.

**No attachment:** don't attach the build. Gmail blocks ZIP files that contain an `.exe`, whatever their size, so the exact artifact link is the way to get the build.

## Source of truth

GitHub is the canonical code and version-history location.

Google Drive continues to hold planning documents, playtest records, and convenient packaged builds for collaborators.

## Release process

For each meaningful browser release:

1. Finish the intended changes and test the build.
2. Update the current source in `index.html`.
3. Preserve a source snapshot under `history/vX.Y/`.
4. Preserve the packaged ZIP under `releases/`.
5. Update `CHANGELOG.md` and the version-specific README.
6. Commit the release to GitHub.
7. Place the packaged playable build and version notes in the project's Google Drive Game Versions folder.
8. Verify that the GitHub release contents and Google Drive release package match the intended version.
9. Send the release-completion email described below from `james@markdalemanagement.com` to `james@markdalemanagement.com` and `JeremyRMulder@gmail.com`.
10. Record new playtest observations in the Playtest & Feedback Log.

A release is not complete until the GitHub version, Drive package, release notes, and release-completion email have all been completed and verified.

## Release-completion email

Every released game version should generate a concise release-completion email in the same style as the release summary provided in chat.

**Sender:** `james@markdalemanagement.com`

**Recipients:**
- `james@markdalemanagement.com`
- `JeremyRMulder@gmail.com`

**Subject format:**

`Prototype Zero vX.Y — <Release Title> is complete`

**Body format:**
- Open with a one-line statement that the release is complete.
- Summarize the material gameplay, UI, AI, systems, or technical changes in clear bullets or short sections.
- Include the primary playtest targets and any important known prototype limitations when they are relevant to the release.
- Include direct links to the Google Drive playable HTML, release notes, and packaged ZIP, plus the relevant GitHub source/release location when available.
- Keep the email readable enough that a collaborator can understand what changed without opening the attachments first.

**Attachments:**
- the current playable HTML build
- the version-specific release notes / README
- the packaged playable ZIP

Send the notification only after the GitHub and Google Drive release artifacts have been verified. The email notification is part of the release definition of done for all future Prototype Zero game versions.

## Browser-stage exit criteria

Move to Godot when:

- a new player can complete a full battle without live explanation
- move → inspect → attack → resolve is stable and understandable
- core combat rules are no longer changing every build
- major UI bugs and misleading interactions are resolved
- combat outcomes are auditable from the interface and combat log
- basic rules-driven or randomized map generation has been tested
- browser source is modular enough to port without carrying forward a tangled single-file architecture

## Next architecture direction

As the prototype grows, the code should separate into logical responsibilities such as game state, combat resolution, movement/pathfinding, initiative/turn state, enemy AI, UI/rendering, and tests.

## Godot vertical slice

Godot 4.7.2 is the active engine. Browser v0.13 remains the frozen rules reference.

Godot Alpha 0.1 includes two playable missions. The vertical slice targets representative art, animation, sound, mouse and controller input, and a 1280×800 presentation for Steam Deck.

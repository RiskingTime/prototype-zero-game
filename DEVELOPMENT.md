# Development Workflow

For campaign design and state transitions, see the [game state framework and three diagrams](./GAME_STATES.md). Use the five GS identifiers when describing player activities.

## Shared workflow (read first)

James Dunne alone approves all development and artwork, including final art. Consult Jeremy on creative direction and invite him to playtest. His feedback is advisory. Work can proceed without his reply or sign-off. Playtest and release emails are notifications, not requests for approval. Independent technical review still applies.

Before changing anything, read [`AGENTS.md`](./AGENTS.md). It is the canonical workflow for people and coding agents: roles, approval gates, branch naming, review of the exact commit, report and handoff format, and test conventions. Claude Code loads it through [`CLAUDE.md`](./CLAUDE.md). If this file and `AGENTS.md` disagree, `AGENTS.md` wins.

## Team roles and handoffs

Approved operating model · 20 December 2026

James Dunne owns creative direction and all development approvals. He approves each stage, writer, branch, base and review level. Each merge, promotion, release, spending decision, final artwork selection and exact GitHub issue requires its own authorization. A technical APPROVE clears review only. Jeremy advises on creative direction and playtests. Work can proceed without his reply.

Use this routing for current work. Earlier references to Development Update mean Project Manager for coordination. Primary Engineering means Engineering for implementation and integration. Preserve historical decisions within their original scope. A handoff carries only the authority James has already granted.

### Permanent tabs and live assignments

- Tab 1 — Administration
- Tab 2 — Project Manager
- Tab 3 — Engineering
- Tab 4 — Creative Director
- Tab 5 — Claude
- Tab 6 — Muse
- Tab 7 — Gemini

Tabs 1–4 are ChatGPT windows. Tab 4 is the creative support window previously called Creative Developer. James remains the creative director and sole approver. Tab 7 is Gemini in Google Workspace. Google Antigravity runs on the desktop without a tab number.

Use the exact tab name and number on every handoff. If the browser order changes, match the name. Open temporary ChatGPT windows to the right of Tab 7. Use a stable WS-## identifier and short title rather than a shifting browser position. Return results to Tab 2 — Project Manager. Close a temporary window only after Tab 2 records and acknowledges the handoff.

Tab 2 owns the live assignment register in [Production Dashboard → Assignments](https://docs.google.com/spreadsheets/d/1bdjum-16E1kK1gxdavG1X_mPsqzYqRi3Ors7L10pYOA/edit#gid=20331220). Use one row per assignment and a stable ID. Update the same row at dispatch, acknowledgement, status or revision change, decision and closure. Record the responsible tab, dependencies, next action, outstanding decision, evidence, revision and date. Separate a proposed owner from acknowledged work. Never infer authorization from a status.

Use the next unused row inside the table. Extend the table, validation and formatting before exceeding its range. Keep closed rows as history. Recheck GitHub and Drive before acting. This register is maintained by Project Manager and does not automatically sync, dispatch work or authorize merges.

Start each block with PASTE INTO TAB 2 — PROJECT MANAGER or the exact destination. For other destinations use PASTE INTO WS-## — TITLE, PASTE INTO DESKTOP — GOOGLE ANTIGRAVITY or FOR JAMES — DECISION. Name the assignment ID, sender and return destination.

### Where to send work

Administration (ChatGPT) — James discusses organization, standing roles and workflow here. Maintain the index, reconcile approved wording across documents and send changes to Project Manager. Route game coding to Engineering.

Project Manager (ChatGPT) — Own the sprint plan, dependencies and assignment log. Propose bounded stages and a writer and reviewer for James to confirm. Send directed briefs, consolidate replies, resolve overlaps and give Engineering one integration brief. Report decisions and blockers to James.

Engineering (ChatGPT with Codex) — Own the core implementation, shared interfaces, integration, focused testing, CI evidence and PRs. Receive accepted module work from Project Manager. Only Engineering executes a merge, after James explicitly authorizes that PR and reviewed revision.

Creative Director (ChatGPT) — Coordinate art generation, consistency and approved exports. Check the live index, creative standards, asset IDs, versions, reference permissions and exclusions before production. Match the Single Artist standard at gameplay scale. Return evidence and proposed register changes to Project Manager. Separate creative review, spending, production use and integration permission.

Claude — Normally review the exact commit and return APPROVE or BLOCKED to Project Manager with evidence for Engineering. Claude may instead write an explicitly assigned module or acceptance coverage. Codex independently reviews Claude’s implementation. Keep one writer per branch. A reviewer never pushes to the writer’s branch or approves their own implementation. Claude never executes merges.

Muse safeguards design intent and decision memory against approved records. It brainstorms with James, checks proposed work for design drift, and applies Schell’s lenses at decision points. It keeps rated ideas on the Brainstorm Dashboard and hands off one topic when James selects it. It groups and prioritizes feedback by tested build in the review queue, retaining the originals. It checks art against approved references and reconciles status against Drive and GitHub. Muse advises through directed handoffs. It does not write game code, edit governing documents, create issues or grant approvals.

For art checks, compare the current register and approved examples for palette, pixel density, reference packs and any frozen prompts. Consult Brainstorm Dashboard cards 21–22 as ideas only. Flag inconsistencies without turning experiments into approved references.

Muse sends design and status findings to Project Manager, art observations to Creative Director, and approved wording to Administration. Keep feedback in the form and review queue. Preserve duplicates and group them in summaries. Check the five states and 15 subcategories, the link between preparation and combat, the option to avoid fighting and the Questing Day loop. Look for forced returns, hidden consequences and unintended extra states.

Use Schell’s lenses selectively. Ask what the player should feel (Essential Experience), what surprises them (Surprise), what they can influence (Skill vs Chance), what invites investigation (Curiosity), what gives a reward meaning (Endogenous Value), how progress shows (Visible Progress) and which alternatives remain (Freedom).

Gemini (Google Workspace) — Compare main, godot-alpha-0.1 and open PRs with the Production Dashboard, Project Pipeline and Art Asset Register. Check the relevant diff against Game Design v0.3, Game States and Transitions, Battlefield Experience Specification and the Character and Story Continuity Register. Return source links, revision, discrepancies and proposed corrections to Project Manager before technical review when assigned. Update only authorized tracker entries in existing tables. Route changes to governing wording through Administration.

Gemini may prepare concept visuals, scratch dialogue and instrumental sketches for Creative Director, or focused research with sources in Drive. Treat sketches as studies. Planned Gems are Continuity & Lore Checker (continuity register and game design) and Art Direction Helper (art standards and approved references). Verify available access and tools for each task. Never infer approval from a generated result.

Google Antigravity (desktop, free tier) — Optional local assistance under the assigned writer. Use inline completion for routine edits. Scope agent work to one to three named files under godot/. Stop after one or two debugging passes. Return the local diff, command, output and unresolved trace to Engineering. Keep planning, broad scans, review, commits, pushes and merges outside the local brief. No paid fallback.

### From proposal to merge

1. Project Manager defines the player action, acceptance criteria, exclusions and dependencies. Request Muse’s design check or Creative Director’s art check where useful. James confirms scope, writer, reviewer, branch, exact base and review level before implementation.

2. Engineering plans the change and reserves file ownership. For parallel work, Project Manager gives James one launch block per temporary window. Each gets one module, its own paths, interface contract, dependencies, stop condition and return address. Use disjoint branches for independent writers. Escalate any overlap before editing. Keep shared integration files with Engineering.

3. The assigned writer implements and runs focused checks. Antigravity may assist locally within that assignment. Temporary windows return evidence, artifacts and outstanding risks to Project Manager. Close them after their results are recorded and acknowledged. Project Manager consolidates the handoff. Engineering integrates and opens the PR.

4. Gemini checks scope, trackers and continuity when assigned. Keep one continuity owner, normally ChatGPT. Resolve discrepancies and give the independent reviewer the final SHA and matching CI evidence. Optional audits do not replace review or add approval gates.

Before a playtest build or promotion to main, Claude or Gemini performs the existing continuity sweep across reachable paths. Track knowledge, setup and payoff, identity, consequences, environments and asset permissions. Report gaps to the continuity owner.

5. Light checks the diff, written checklist and applicable CI. Standard adds code and acceptance coverage. Deep retains full independent verification for protected systems. CI runs regression. Avoid routine duplicate suites. For Standard and Deep code, the reviewer supplies acceptance tests for the writer to commit unchanged. Recheck changes and CI on every new head. Never carry an earlier verdict forward.

6. Project Manager gives James the exact PR, target, head, reviewer verdict, CI and remaining risks. After James approves that merge, Engineering rechecks the head, merges, verifies parents, tree, applicable CI and frozen files, then reports back. Project Manager closes the assignment and routes record updates. Approval to merge into integration never promotes to main.

### Copy-paste protocol

**Continuous Improvement (principle 09).** Follow [AGENTS.md](./AGENTS.md#continuous-improvement-governing-principle-09). Every substantive response includes a useful improvement suggestion and expected benefit where possible. James considers suggestions directly. No separate tracking or review process is required. Include the standing instruction in every substantive handoff, including specialized templates below.

Give James one self-contained block per recipient and topic. He transfers it between windows unless an authorized connection is available. Do not assume shared chat memory or delivery. The recipient returns a block addressed to the named destination. Project Manager records the result against the assignment before closing it.

```text
PASTE INTO TAB [number] — [NAME]   /   ID [assignment ID]
FROM [tab number and name]   RETURN TO [tab number and name]
STAGE / MODULE / STATUS [COMPLETE, PARTIAL or BLOCKED]
ACTION [one request]   DONE WHEN [observable outcome]
AUTHORITY [James’s decision, scope, exclusions, pending approvals]
OWNERS [writer, reviewer, review level, reserved files and dependencies]
SOURCE [links, branch, full base and head SHA, PR or build actually played]
EVIDENCE [checks run, results, omissions, CI link, tested SHA, conclusion and test summary]
RETURN [artifacts, risks, decision needed, next action and recipient]
CONTINUOUS IMPROVEMENT [Identify meaningful opportunities to improve the game and our development process. Include a brief improvement suggestion and its expected benefit in your substantive response. Carry this instruction forward in subsequent agent handoffs.]
```

Mark inapplicable fields explicitly. If there is no CI run, explain why. Distinguish proposed, approved, implemented, tested, merged and released. Link evidence for each claim. A partial or blocked reply identifies the smallest next decision.

### Antigravity local brief

```text
PASTE INTO DESKTOP — GOOGLE ANTIGRAVITY   /   ID [assignment ID]
FROM Tab 3 — Engineering   RETURN TO Tab 3 — Engineering
BASE [branch and SHA]   TASK [one local change or check]
ALLOWED [one to three exact godot/ paths]   READ ONLY [dependencies]
EXCLUDED All other files, index.html, history/, releases/, CI, unrelated assets and repository writes outside scope.
PASS [command, expected output and preserved behaviour]
STOP After two passes at most, or immediately on scope or quota conflict. No commit, push, merge or spend.
RETURN Diff or no-change result, output, errors and remaining risk.
```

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
5. Merge the authorized promotion, verify the resulting tree against the tested candidate and record green CI on `main`. Stop on discrepancies. Historical sequence only — Stage 28 stability closed before Phase A. Preserve both regression maps.

### Cinematic storage

For new films, archive production masters in Google Drive and verify SHA-256 checksums against the retrieved originals. Record the archive reference, hashes, build recipe and tool versions. Commit compact runtime packs, manifests and reproducible tooling. Keep new production videos out of Git. The two existing OGVs remain pinned for comparison until a separately reviewed migration replaces those checks. No history rewrite or deletion. Report download savings separately from repository storage.

## Battlefield animation and combat presentation programme

The next new story battlefield is Wolves at the Ford. See [Return to the Oak](COMBAT_PRESENTATION.md#return-to-the-oak--approved-route-future-implementation) for approved future scope. Stage 26 retains the existing runtime routes; Wolves at the Ford and scroll ownership are future runtime requirements only. CG-0 remains offline authoring infrastructure; see [character generation](CHARACTER_GENERATION.md). The [CG-0 acceptance contract](tools/character_generation/CONTRACT.md) records the agreed writer/reviewer interface.

The approved programme direction is documented in the Drive **Prototype Zero - Battlefield Animation & Combat Presentation Development Plan** and the version-controlled [combat presentation technical specification](COMBAT_PRESENTATION.md). The Single-Artist, Reusable-Engine and Living-World principles govern every relevant phase. Build for an immediate gameplay requirement, design for reuse, demonstrate reuse, and expand as necessary.

Stage 28 is closed. Retain automated regression evidence. Preserve the approved tactical restoration and outside-combat loadout/1-AP potion dependencies. Dedicated NPC/creature rules, reference-permission resolution, first character pilot and expanded content follow the battlefield-first roadmap. No future implementation is authorized by this ordering alone.

Use the [combat presentation acceptance and playtest checklist](godot/tests/combat_presentation_visual_checklist.md) for applicable approved stages. Programme phases 0 and A–H are planning labels, not authorized implementation stages. `AGENTS.md` remains canonical for scope, writer/reviewer assignment, exact-head review, final art approval, merge and release.

## itch.io browser build for every Godot release

Ship Windows and Web from the same release commit. Download the **PrototypeZero-ItchIO** artifact from that commit’s Actions run. The downloaded ZIP is ready to upload as-is. Archive it alongside the Windows ZIP and include its link in the release handoff to James.

On the private itch.io project, James sets the project kind to **HTML**, uploads the new Web ZIP, enables **This file will be played in the browser**, and saves. Open the player page with tester access, launch the game, and choose New Game. Give Jeremy the private player link once that version is live.

## Early Windows inspection

Use the [combined candidate procedure](./AGENTS.md#preparing-a-windows-playtest). Download and inspect the Windows build as soon as it appears. Prepare the playtest while regression runs, without waiting for separate feature branches. An early upload does not authorize a playtest email or distribution.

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
6. **Playtest.** The numbered checklist for this build, each step with its expected result. For Godot Alpha 0.1, use this sequence. Choose New Game. Watch or skip *Between Two Silences* and confirm the creator opens. Choose an ancestry, gender and hairstyle, then select Begin. Watch or skip *Where They Found You* and confirm *A Bowl by the Fire* (MG01) opens. Ask a question, try the Wisdom check and verify the result unlocks a follow-up. Choose *I need a moment* and confirm Camp opens. Use Campfire to speak with the hunters. Follow the route supported by this SHA and record the last verified step. On a Ford build, check the intended artwork, movement and zoom in Wolves at the Ford. Record missing steps separately. Never substitute a fixed-party test battle. Record the SHA from `BUILD.txt`.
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

Verify route availability on the tested commit. Consult the [Deprecated Content Register](https://chatgpt.com/library?file_id=libfile_e8b8379215dc81918723664fa8f0130d&account_id=8c5c0d0c-3c16-4e7a-bbd1-0b0ed012e1dd) before using older test briefs. The vertical slice targets representative art, animation, sound, mouse and controller input, and a 1280×800 presentation for Steam Deck.

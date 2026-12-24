# AGENTS.md — Prototype Zero shared workflow

This is the canonical workflow for every coding agent on this repository (Claude, Codex and any auditor). `CLAUDE.md` only imports this file. If another tool's project notes conflict with this file, this file wins until James approves a change to it.

## Project facts

- **Owner and approver:** James.
- **Source of truth:** this repository. Check the repo at a specific commit before drawing conclusions; don't rely on memory or chat history for code state.
- **Game design:** Read [GAME_STATES.md](./GAME_STATES.md) for the approved states, subcategories, Questing Day and shared systems. Use GS-01 Cinematic, GS-02 Character, GS-03 Location, GS-04 Dialogue and GS-05 Battlefield. Verify implementation separately against the relevant commit.
- **Integration branch:** `godot-alpha-0.1`. Stage branches open PRs into it.
- **`main`** contains the playtested Godot game and frozen browser reference. Promotions from `godot-alpha-0.1` require James’s explicit merge approval.
- **Frozen rules reference:** browser v0.13 — `index.html`, `history/`, `releases/`. Never modify these files. Read them to check rules.
- **Engine:** Godot 4.7.2 stable, GDScript. The project lives in `godot/`.
- **Exports:** Windows and Linux builds must come from the same commit. CI exports Windows and a single-threaded Web build for itch.io. Linux export is a later stage.
- **Current phase:** Godot Alpha 0.1 vertical slice. New Game leads through the opening film, character creation, the second film and the MG01 campfire conversation to Camp. Quest entry follows the authored route. Each implementation stage needs James’s approval.
- **Retired content (20 December 2026):** Check the [Deprecated Content Register](https://chatgpt.com/library?file_id=libfile_e8b8379215dc81918723664fa8f0130d&account_id=8c5c0d0c-3c16-4e7a-bbd1-0b0ed012e1dd). Use Campfire for Return to the Oak (including Wolves at the Ford) and the northbound path for The Bridge Toll. Exclude old mission lists and fixed-party battles from development requirements, examples, art briefs and playtest acceptance. Preserve history and regression coverage. Retire normal access to the selector once both replacements work. Verify availability by commit.

## Roles

Read [Team roles and handoffs](./DEVELOPMENT.md#team-roles-and-handoffs) for the approved routing, parallel work rules and paste templates.

- James alone approves stages and each merge. Project Manager coordinates assignments and consolidates returns. Administration manages documentation and standing roles. Creative Director handles art and consistency.
- Engineering (ChatGPT with Codex) normally writes and always executes separately authorized merges. Claude normally gives the independent technical verdict. When James assigns Claude to implement, Codex reviews independently. Nobody reviews their own implementation.
- Muse advises on design, memory, playtesting, art and status through handoffs. Gemini audits specifications, continuity and trackers and may prepare research and concept studies. Antigravity is a local free-tier aid under the assigned writer, limited to 1–3 named Godot files and at most two debugging passes. These tools do not authorize changes.
- One writer per branch. The reviewer never pushes to the writer's branch.
- Optional auditors are advisory only: they don't push, merge or create issues.
- The default mode is **read-only**. An agent changes the repository only inside a stage James has approved.

## Approval gates

James's explicit approval is required for:

1. Each stage, before implementation starts.
2. Each merge, including promotions from `godot-alpha-0.1` into `main`.
3. Each official release (tag, GitHub release, Drive archive, release-completion email).
4. Each GitHub issue, with its exact title and text approved before it is created.
5. Final artwork, including candidate assets selected for production.

James alone holds approval authority for artwork and development (19 December 2026). Consult Jeremy on creative direction and invite him to playtest. His feedback is advisory. Work can proceed without his reply or sign-off. Existing asset permissions keep their recorded scope. Independent technical review and the separate approvals above remain in force.

Muse, Forms, Sheets and other automations never create GitHub issues.

## Stage lifecycle

1. **Propose** one bounded stage: scope, out of scope, risks, tests and acceptance criteria. One proposal at a time.
2. **Approve:** James approves the stage, assigns the writer, and confirms the branch name and its base commit.
3. **Implement** on the stage branch, starting from the approved base commit. Change only the files in scope.
4. **Open a PR** into `godot-alpha-0.1` and post a report (format below).
5. **Review:** the reviewer reviews the exact commit named in the report and returns a verdict with that full SHA.
6. **Merge** through Engineering only after James approves that PR and exact reviewed revision. Claude’s technical verdict cannot authorize a merge.

Stage branches are named `godot-stage-<N>-<topic>`, for example `godot-stage-0-workflow`. Keep the `godot-` prefix: CI only runs on `main` and `godot-*` branches.

## Review rules

- Review the exact full commit SHA, not the branch name.
- Don't rewrite history (force-push, rebase) on a branch under review.
- The reviewer checks the change against the approved scope and acceptance criteria at the stage's review level, and states which checks were run and which weren't.
- CI runs the tests. Include the run link, tested headSha, conclusion and "Run Godot tests" summary table in every report. The independent reviewer relies on CI for Light and Standard stages.
- Any new push voids the review. The writer reports the new SHA. Review the delta from the last reviewed SHA and CI on the new SHA. Repeat the full review only if the delta touches Deep files.
- Trial merge only when the base moved and both sides changed the same file among `game_state.gd`, `party_inventory.gd`, `character_options.gd`, `encounter_rules.gd`, `encounter_units.gd`, `catalogue.json`, `equipment.json`, `README-PLAYTEST.md` or a workflow.
- The merging agent verifies every merge and reports the merge SHA and parents, tree equality with the reviewed tree or `git merge-tree` result, passing post-merge CI and unchanged frozen v0.13 files. Claude independently verifies merges only for Deep stages.
- For flaky tests, use the workflow's `repeat_battlefields` option instead of repeated local runs.
- Docs-only stages are reviewed against a written checklist.
- Standard and Deep code stages: the reviewer drafts acceptance tests from the approved acceptance criteria and hands them to the writer. The writer commits them unmodified, and the reviewer confirms that at review.

### Review levels

James sets the review level when approving the stage. The default is Standard.

- **Light** covers content data, UI layout and copy, approved art hookups, docs-only and test-only stages. The independent reviewer checks the diff and applicable CI.
- **Standard** covers gameplay features that leave core state and rules unchanged. Review acceptance tests, code and CI.
- **Deep** requires full independent verification. It applies to `game_state.gd`, `party_inventory.gd`, the fact store, saves, `encounter_rules.gd`, `character_options.gd`, trading, the narrative runner and validators, the character-generation compiler, CI workflows, the test runner and anything near the frozen v0.13 files.

## Continuity review

Each stage that changes story, dialogue, characters or art has one continuity owner, ChatGPT unless James names another agent. The owner checks continuity during proposals, implementation, content exports and reviews. Other agents report only findings they notice. Claude or Gemini runs a full sweep before a playtest build or a promotion to main. Trace every reachable path for player and speaker knowledge. Check setups and payoffs, observable consequences, identity, environment and assets against established canon.

Consult the Character and Story Continuity Register, Art Asset Register and Content Production Procedure Manual. The continuity owner updates **Threads and issues** with new findings and records resolutions with supporting evidence. Read-only reviewers report proposed updates to the continuity owner. Verify runtime persistence with a named commit and test. Identify design intent separately.

Include **Continuity findings** in every report. Give source IDs, affected paths, issue type, evidence and proposed resolutions, or state that there are no new findings. Writers correct minor inconsistencies within scope and list them. Refer consequential narrative, character, artwork and gameplay decisions to James. A stage that changes no narrative content states 'No narrative content changed.'

## Continuous Improvement (governing principle 09)

Improve both the game and our ability to develop it. Learn from successful and unsuccessful work to improve quality, consistency, efficiency, reusability, reliability, creative expression and player experience.

In every substantive development response, proposal, review, investigation or completed assignment, include a brief **Continuous Improvement** section with a meaningful suggestion and its expected benefit when one is identified. If none is identified, say so briefly. James considers suggestions directly. Preserve established design principles and approval boundaries. No separate improvement register, formal review cycle, metrics, test plan or additional approval gate is required.

Include this standing instruction in every substantive assignment, copy-paste block and handoff to any participating agent (including ChatGPT, Codex, Claude, Gemini, Muse, Copilot and temporary workstreams):

> Continuous Improvement: Identify meaningful opportunities to improve the game and our development process. Include a brief improvement suggestion and its expected benefit in your substantive response. Carry this instruction forward in subsequent agent handoffs.

Suggestions are advisory and do not authorize changes to approved scope, generation, expenditure, implementation, design decisions, integration, merges or releases. See the [Documentation Index](https://chatgpt.com/library?file_id=libfile_34deb010dd5c8191a7fda3bc3692173e&account_id=8c5c0d0c-3c16-4e7a-bbd1-0b0ed012e1dd) for the owner’s simplified 24 December 2026 decision.

## Reports and handoffs

Every Prototype Zero response and update, whether to James or to the other agent (proposals, reports, reviews and status updates), is a self-contained handoff: someone with no earlier context must be able to act on it. Include:

- **Status:** COMPLETE, PARTIAL or BLOCKED.
- **James's approved work:** the stage and its approved scope, the writer and the reviewer, and which approvals are still pending (for example, merge or release).
- **Branch**, **full commit SHA** and its parent.
- **PR** and **CI** links, or "no CI run" with the reason.
- **Evidence:** checks actually run, with their results, vs. checks not run. Include the CI run link, the headSha it ran on, its conclusion and the 'Run Godot tests' summary table.
- **Caveats.**
- **Open questions** and decisions needed from James.
- **Action requested** of the receiving agent.
- Use the [live assignment register](https://docs.google.com/spreadsheets/d/1bdjum-16E1kK1gxdavG1X_mPsqzYqRi3Ors7L10pYOA/edit#gid=20331220) maintained by Tab 2 — Project Manager. Start every handoff with the destination tab number and name, stable workstream ID or desktop tool. End with a self-contained copy-paste block addressed to one recipient for one topic. Name the sender, return destination and requested action. Ask the recipient to reply with an addressed block. Route completed assignments through Project Manager.

## Tests and CI

Run Godot headless from the repository root:

```sh
godot --headless --path godot --editor --import
timeout 120 godot --headless --path godot --script res://tests/smoke_test.gd
```

- Rerun flaky tests with the workflow's repeat_battlefields option rather than repeated local runs.
- Test scripts live in `godot/tests/`. They extend `SceneTree`, print a `... PASSED` line and call `quit(0)` on success, and `printerr` a `... FAILED: <reason>` line and call `quit(1)` on failure.
- Name a new test script with the `_test.gd` suffix to include it in CI automatically.
- Always run tests with a timeout. On Godot 4.7.2 a script runtime error or a missing `quit()` leaves Godot running instead of exiting.
- Godot CI (`.github/workflows/godot-windows.yml`) runs on pushes to `main` or `godot-*` when a changed path matches `godot/**`, `tools/cinematics/**`, `.github/workflows/godot-windows.yml`, `.github/scripts/*godot-test*.sh` or the frozen browser paths (including case aliases). This includes documentation under either watched directory. Manual `workflow_dispatch` remains available. There is no `pull_request` trigger. Checks visible on a PR can come from a push to its head branch.
- After import and validation, CI exports Windows and immediately uploads an inspection artifact containing `PrototypeZero.exe`, `PrototypeZero.pck`, `README-PLAYTEST.md` and `BUILD.txt` (which records the commit SHA). The Web export, runner checks and every `godot/tests/*_test.gd` script still run before CI can pass. Every release includes an itch.io upload ZIP from the same commit, with index.html at its root. Give James the ZIP to upload and archive it alongside the Windows package. CI artifacts expire after 30 days.

## Preparing a Windows playtest

- Start with the combined candidate and its exact commit. Prepare the route, instructions and review handoff while CI runs. Other branches’ CI runs do not gate this preparation. Continue authorized implementation in parallel.
- As soon as the Windows artifact is available, verify its run and SHA, ZIP digest, contents and `BUILD.txt`. Keep the archive unchanged. Inspect the packaged game in Godot while regression continues. Label it **inspection only — regression pending**. If an older workflow still uploads last, continue tasks that do not need the ZIP.
- A failed or cancelled run cannot qualify a build for delivery. Report the failing step and withhold the artifact. If the candidate changes, use the new commit’s artifact and renew review. Before delivery, confirm successful candidate CI, package integrity, independent acceptance, continuity and applicable owner approvals. All merge, release and spending controls remain in force.

## Builds and releases

- **Engineering builds** are GitHub Actions artifacts. They are not releases.
- **Official releases** need James's approval and follow the release definition of done in `GODOT_MIGRATION.md`. Google Drive archives approved official releases only.
- **Playtest email:** when a Windows build passes export and is ready to test, email James and Jeremy as described in `DEVELOPMENT.md` ("Godot playtest build email"). It announces an engineering test, can be sent before official release approval, and is not a release-completion email.
- **Human Windows check** for a build under test: extract the whole ZIP and launch `PrototypeZero.exe`. Choose New Game. Watch or skip *Between Two Silences* and confirm the creator opens. Choose an ancestry, gender and hairstyle, then select Begin. Watch or skip *Where They Found You* and confirm *A Bowl by the Fire* (MG01) opens. Ask a question, try the Wisdom check and verify the result unlocks a follow-up. Choose *I need a moment* and confirm Camp opens. Use Campfire to speak with the hunters. Follow the route supported by this SHA and record the last verified step. On a Ford build, check the intended artwork, movement and zoom in Wolves at the Ford. Record missing steps separately. Never substitute a fixed-party test battle. Record the SHA from `BUILD.txt`.

## Hard rules

- Never modify the frozen browser v0.13 files: `index.html`, `history/`, `releases/`.
- Without James's explicit approval, never:
  - merge a PR, or push directly to `godot-alpha-0.1` or `main`;
  - create issues, tags, releases, Drive archives or release-completion emails;
  - change scope in the middle of a stage. Propose a new stage instead.

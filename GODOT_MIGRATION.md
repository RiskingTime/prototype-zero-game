# Prototype Zero — Godot transition (engineering foundation)

## Decision and current status

HTML v0.13 is frozen as the browser-based reference implementation, except for critical bug fixes. It remains intact on `main`.

We are building an **orthographic 3D battlefield with an isometric-style camera**, using Godot **4.7.2 stable** and **GDScript**. Initial target: **Windows x86-64**, 1280×800 viewport, mouse and keyboard. Placeholder materials and primitives avoid early art dependencies.

This branch contains an Alpha 0.1 engineering test and an automated pipeline; it does **not** port the v0.13 combat systems.

## Camera and art conventions

Decided by James on November 21, 2026. Full record: Drive, Prototype Zero / Art / "Prototype Zero camera and art pipeline decision (2026-11-21)".

- **Camera:** orthographic, 45° yaw, default pitch 30° (2:1 pixel isometric). True isometric (35.264°) and 45° will be player options, added in a later approved stage.
- **November 28 playtest build:** fixed 30° camera with placeholder shapes. This is a temporary scope choice; the build has no pitch options or rotation.
- **Grid and scale:** one cell is 1.0 world unit. At 30° and 1280×800, art is shown at 2×: a cell is 128×64 px and the orthographic size is about 8.84. The camera implementation stage confirms these values.
- **Highlights:** selection, path and cursor highlights are drawn over units and cover.
- **Art:** PixelLab output stays in Drive as candidate art until James approves it. Consult Jeremy on creative direction and invite him to playtest. His feedback is advisory. Work can proceed without his reply or sign-off.

## Milestones

1. Preserve the HTML v0.13 reference and agree on technical architecture.
2. Configure Godot project and GitHub Actions Windows build.
3. Validate the pipeline with a simple clickable 3D battlefield on Windows.
4. Port one complete four-hero encounter: action points, movement, cover, attacks, spells, Opportunity Attacks, Disengage, tactical AI, combat log, and encounter summary.
5. Integrate representative 3D assets, animation, sound, camera, and controller support for the vertical slice.

## Development vs. release builds

- **Development builds**: GitHub Actions creates a downloadable ZIP artifact when relevant project files change. These are for engineering and testing, **not** automatic public releases.
- **Official releases**: After automated checks **and** Windows human playtest approval, package a numbered build, commit source/changelog, archive build and notes to Google Drive, verify files, and send the completion email from james@markdalemanagement.com to james@markdalemanagement.com and JeremyRMulder@gmail.com.
- No automatic release email, Drive upload, or release promotion occurs from this test workflow. This prevents unverified builds being represented as completed releases.

## Where things live

- `godot/`: Godot project and game-ready assets.
- `godot/scenes/`: scenes.
- `godot/scripts/`: game scripts; separate rules from rendering as the project expands.
- `godot/tests/`: automated tests.
- `.github/workflows/godot-windows.yml`: headless validation, Windows export, and itch.io Web export.
- Google Drive: full official release archives and editable original art sources.
- GitHub: source of truth for version-controlled game-ready content.

## Release definition of done (after the pipeline test)

1. Accepted changes implemented, reviewed, and automated tests passed.
2. Windows and Web exported from the same release commit. Verify the Windows EXE and PCK, and the itch.io ZIP with index.html, index.js, index.wasm and index.pck at its root. Serve the web export over HTTP and verify the opening screen and New Game load in a browser. Archive both packages with the release notes and provide the web ZIP to James for upload.
3. A tester successfully launches the build on Windows.
4. Version and release notes accurately reflect tested build.
5. GitHub version and Google Drive archive verified.
6. Release-completion email sent with download and source links plus notes to the two established recipients.

## Godot Alpha 0.1 playtest acceptance checklist

- [ ] Workflow passes headless import and smoke test.
- [ ] Windows build ZIP contains EXE, PCK, README, and BUILD metadata.
- [ ] Windows tester downloads and extracts ZIP.
- [ ] Executable launches on Windows.
- [ ] Choose New Game.
- [ ] Watch or skip *Between Two Silences* and confirm the creator opens.
- [ ] Choose an ancestry, gender and hairstyle, then select Begin.
- [ ] Watch or skip *Where They Found You* and confirm *A Bowl by the Fire* (MG01) opens.
- [ ] Ask a question, try the Wisdom check and verify the result unlocks a follow-up.
- [ ] Choose *I need a moment* and confirm Camp opens.
- [ ] From Campfire, verify the supported steps of Return to the Oak. Record any unavailable steps and identify the build. Use Wolves at the Ford for the following checks when available.
- [ ] The mouse wheel zooms the battlefield.
- [ ] Verify the documented exit controls for this build and record the result.
- [ ] Tester reports any issues; only then promote the engineering prototype to an official alpha release.

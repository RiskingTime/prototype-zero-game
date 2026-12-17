# Compact cinematic playback · Stage 27

The two v1 runtime files are pinned in manifest.json. The original OGVs stay in source control for archival comparison. Both export presets exclude OGV files. Run python3 tools/cinematics/check.py from the repository root with optional PCK paths to check the source master and runtime pins, and list and verify each exported archive.

## Rebuild

Use Python 3.12, Pillow 13.0.0 and FFmpeg/ffprobe 7.1.6. The input archives are external production masters. Extract each into its own directory. Verify their SHA-256 values before use.

Owner Library paths, ZIP integrity and SHA-256 pins verified 17 December 2026. Retrieve the originals through the owner’s Library using the exact paths below or request the matching files from the owner. Keep downloads outside the checkout. Compare each SHA-256 with its pin and run `python3 -m zipfile -t "<archive>"` before extraction. Stop on any mismatch. Set `STUDY` to the extracted directory containing `opening.pzpack` and `ORIGINAL` to the directory containing `Found/`. The Stage 20 archive is for original OGV comparison.

* `/Mossgate-Cinematics.zip` — f57e7a427fcd398a5cd9e43733d019c92d868a4545be7fc10eabdc326314a25e
* `/Where-They-Found-You.zip` — 3a6d8aa5e63f19b0b7091001c084ca1ead801928a5ae104aa5349c8fe8d96936
* Where-They-Found-You.ogv — 4312a49326463a4bb1c19b0636d3d31615d7bbbfaf412ef00e1213a6341d2b2a
* Between-Two-Silences-B.ogv — 17c21d323148d971a156b02041aee2daba7f78732585e2f176b03f4b575735d9

### Original master archive

The two OGV masters remain byte-for-byte in Git under `godot/assets/cinematics/`. The existing owner-saved `/Prototype Zero/Stage20-Cinematics.zip` is a separate archival copy, not an engineering build or release. Verified 15 December 2026: 94,189,493 bytes, SHA-256 `bbbc948799b6a58890f3c39fec8ac103a28538526881e1adbced19b567b7f1ed`; ZIP integrity check passed. The archived OGV members are 56,868,509 and 37,312,466 bytes respectively and match both master hashes above. The manifest checker verifies these same size and hash pins against the Git checkout; the PCK checker rejects exported OGV entries. No separate Drive archive is claimed.

From the repository root, set STUDY and ORIGINAL to the two extracted folders and WORK to a fresh temporary directory.

```sh
python3 -m zipfile -e "$STUDY/opening.pzpack" "$WORK/opening"
python3 tools/cinematics/pack.py "$WORK/opening" "$WORK/opening.pzpack"
python3 tools/cinematics/found.py "$ORIGINAL/Found" godot/assets/cinematics/Where-They-Found-You.ogv "$WORK/found"
python3 tools/cinematics/pack.py "$WORK/found" "$WORK/found.pzpack"
cmp "$WORK/opening.pzpack" godot/assets/cinematics/opening.pzpack
cmp "$WORK/found.pzpack" godot/assets/cinematics/found.pzpack
```

Opening retains the study WebPs, captions, timing and mix byte for byte in a deterministic ZIP. Found uses eight clean PNGs, Sequence.json timings and the matching 24 English.srt captions. Its Vorbis packets are copied directly from the repository OGV. No video frames are used. Check visual parity and narrator synchronization on devices before sign-off.

## Playback

Keep the existing Cinematic.play call sites. The full scene owns the destination. Its advance signal is observational. To embed a host-owned background, set loop_while_waiting and pack_path before adding the instance. The host removes it on exit. Background audio defaults to silent. Only set ambience_only to true on a single shot with a verified seamless voiceless mix. Native Vorbis looping keeps the audio running across effect cycles. A smoke effect defaults to camp. Set its variant to MG09 for the ridge plume. The original MG09 study lacks that key, so add it to a working copy of the cues before packing the ridge. Neither study is routed into the story here.

## Measurement

For each revision use the same Godot 4.7.2 templates and presets. Keep raw PCK, full folder, ZIP and cold-cache browser transfer measurements separate. Record browser network transfer and time to first playable frame with the same device, cache policy and server settings. A file size alone cannot measure first load.

Run each film in a fresh process with the same audio driver, substituting found for opening on the second run.

```sh
timeout 15 godot --headless --main-pack "$PCK" --script "$PWD/tools/cinematics/measure.gd" -- opening
```

The probe measures scene instantiation through ready and first advancing clock, plus Godot static memory at that point and process peak to date. It excludes application launch and scene resource lookup. Headless memory excludes GPU texture residency.

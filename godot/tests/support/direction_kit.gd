extends RefCounted
# Engineering adapter only. No game scene loads experimental artwork.
# Kit sides are local to a clip. For this pilot 0 maps to right and 1
# to left; retain the original index for the animator to confirm.
static func install(scene, folder: String) -> bool:
    var bank = JSON.parse_string(FileAccess.get_file_as_string(folder.path_join("contacts.json")))
    if not bank is Dictionary:
        return false
    for id in ["K", "A"]:
        var gear: Dictionary = scene.frame_metadata(id).equipment_key
        if (id == "K" and (gear.mainHand != "longsword" or gear.offHand != "kiteShield")) \
                or (id == "A" and gear.mainHand != "longbow"):
            return false
        for gait in ["walk", "run"]:
            var stem: String = ("Knight" if id == "K" else "Archer") + gait.capitalize()
            var sheet := Image.load_from_file(folder.path_join(stem + ".png"))
            if sheet == null or sheet.get_size() != Vector2i(1280, 5120) or bank.get(stem, []).size() != 8:
                return false
            for d in 8:
                var name: String = scene.FACINGS[d]
                var frames := []
                for sample in bank[stem][d]:
                    var frame := {"contacts": {}, "contact_foot": "none", "left_foot_px": null,
                        "right_foot_px": null, "source_markers": sample.duplicate(true),
                        "head_y_px": null, "shoulder_y_px": null, "hip_y_px": null}
                    for pt in sample:
                        var point := Vector2(80 + pt[0], 123 + pt[1])
                        var foot := "right" if int(pt[2]) == 0 else "left"
                        frame.contacts[foot + "_" + pt[3]] = point
                        frame[foot + "_foot_px"] = point
                        frame.contact_foot = foot if frame.contact_foot == "none" else "both"
                    frames.append(frame)
                var strip := ImageTexture.create_from_image(sheet.get_region(Rect2i(0, 640*d, 1280, 640)))
                var stride := 60.0 if gait == "walk" else 96.0
                var units := 128.0 / sqrt(2.0) if d == 0 or d == 4 else (64.0 / sqrt(2.0) if d == 2 or d == 6 else sqrt(5120.0))
                if not scene.motion_clips.register_strip(id, name, gait, gear, strip, frames, stride / units, Vector2(80,123)):
                    return false
    return true

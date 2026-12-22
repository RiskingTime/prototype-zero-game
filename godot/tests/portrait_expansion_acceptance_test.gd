extends SceneTree

# Stage 21D acceptance (reviewer-authored, Claude, 13 Dec 2026): ten hairstyles for every ancestry
# and gender. Written from James's acceptance criteria against the creator's and the registry's
# public API at base 7a2ccef, independent of the proposed data. Codex commits it unchanged.
#
# 1. Registry: 6 ancestries x 2 genders x slots 1-10, each a distinct portrait file; slots 01-05
#    keep their base labels; labels are unique within a group.
# 2. Creator: every one of the 120 slots is enabled and focusable, shows its own thumbnail,
#    preview and label, and is stored in the record (ancestry, gender, hair, hair_slot only).
# 3. The slot is kept across ancestry and gender changes.
# 4. Slot 10 is reached and chosen by controller and by keyboard.
# 5. MG01 shows the chosen portrait, unflipped, for all 120 records.
# 6. Unregistered slots and a registered slot whose file is missing show the neutral placeholder.
# 7. Creator layout at three window sizes.
# 8. The real route: New Game, film skipped, creator by controller, Begin, film skipped, MG01, Camp.

const State = preload("res://scripts/game_state.gd")
const Options = preload("res://scripts/character_options.gd")
const Portraits = preload("res://scripts/portrait_registry.gd")
const Catalogue = preload("res://scripts/dialogue/dialogue_catalogue.gd")
const Facts = preload("res://scripts/narrative/fact_store.gd")
const TITLE := "res://scenes/opening_screen.tscn"
const CREATOR := "res://scenes/character_creation.tscn"
const FILM := "res://scenes/cinematic.tscn"
const DIALOGUE := "res://scenes/dialogue.tscn"
const CAMP := "res://scenes/camp.tscn"
const ANCESTRIES := ["Human", "Elf", "Dwarf", "Ogre", "Goblin", "Gnome"]
const GENDERS := ["Male", "Female"]
const RECORD_KEYS := ["ancestry", "gender", "hair", "hair_slot"]
const STATUSES := ["james_approved", "working"]
# Slots 01-05 as registered at base 7a2ccef. Their numbers and labels, which saved records carry,
# must not change.
const BASE_MALE := ["Tousled crop", "Buzz cut and beard", "Topknot", "Short curls", "Long hair and beard"]
const BASE_FEMALE := ["High bun", "Short crop", "Side braid", "Loose waves", "Short curls"]
const BASE_DWARF_MALE := ["Tousled hair and short beard", "Shaved head and beard", "Topknot and braided beard",
    "Curls and moustache", "Long hair and full beard"]
const CANVAS := Rect2(0, 0, 1280, 800)
const WINDOWS := [Vector2i(1280, 800), Vector2i(960, 600), Vector2i(1920, 1080)]

var errors := 0
var checks := 0
var mg: Dictionary


func _initialize() -> void:
    call_deferred("run")


func check(ok: bool, label: String) -> void:
    checks += 1
    if not ok:
        errors += 1
        printerr("portrait_expansion_acceptance_test FAILED: ", label)


func frames(n := 3) -> void:
    for i in n:
        await process_frame


func focus() -> Control:
    return root.gui_get_focus_owner()


func key(keycode: Key) -> void:
    for down in [true, false]:
        var event := InputEventKey.new()
        event.keycode = keycode
        event.physical_keycode = keycode
        event.pressed = down
        root.push_input(event)
    await frames(2)


func joy(button: JoyButton) -> void:
    for down in [true, false]:
        var event := InputEventJoypadButton.new()
        event.device = 0
        event.button_index = button
        event.pressed = down
        event.pressure = 1.0 if down else 0.0
        root.push_input(event)
    await frames(2)


func base_label(ancestry: String, gender: String, slot: int) -> String:
    if ancestry == "Human" and gender == "Male" and slot == 2:
        return "Close crop and short beard"
    if ancestry == "Dwarf" and gender == "Male":
        return BASE_DWARF_MALE[slot - 1]
    return (BASE_MALE if gender == "Male" else BASE_FEMALE)[slot - 1]


func scene_path() -> String:
    return current_scene.scene_file_path if current_scene else ""


func arrive(path: String) -> bool:
    var limit := Time.get_ticks_msec() + 8000
    while Time.get_ticks_msec() < limit:
        if scene_path() == path:
            await frames(4)
            return true
        await process_frame
    check(false, "Timed out reaching %s (at %s)" % [path, scene_path()])
    return false


func emit(id: String) -> void:
    var button := current_scene.find_child(id, true, false) as BaseButton if current_scene else null
    check(button != null and button.is_visible_in_tree() and not button.disabled, "Live " + id)
    if button:
        button.pressed.emit()
    await frames()


func open_creator() -> Node:
    var creator = load(CREATOR).instantiate()
    root.add_child(creator)
    await frames()
    return creator


func close(node: Node) -> void:
    if is_instance_valid(node):
        node.queue_free()
    await frames()


func slot_of(creator) -> int:
    return int(creator.draft().get("hair_slot", 0))


func choose(creator, ancestry: String, gender: String) -> void:
    creator.option_button("ancestry", ancestry).pressed.emit()
    creator.option_button("gender", gender).pressed.emit()
    await frames(1)


# --- 1. Registry ----------------------------------------------------------------------------

func registry() -> void:
    check(Options.ANCESTRIES == ANCESTRIES and Options.GENDERS == GENDERS and Portraits.SLOTS == 10,
        "Six ancestries, two genders, ten slots")
    var placeholder := Portraits.placeholder()
    check(placeholder != null, "The neutral placeholder loads")
    var files := {}
    var sums := {}
    var textures := {}
    for ancestry in ANCESTRIES:
        for gender in GENDERS:
            var group := Portraits.entries(ancestry, gender)
            var slots := []
            for item in group:
                slots.append(int(item.slot))
            check(slots == range(1, 11), "%s %s registers slots 1-10: %s" % [ancestry, gender, slots])
            var labels := {}
            for slot in range(1, 11):
                var where := "%s %s %02d" % [ancestry, gender, slot]
                var item := Portraits.entry(ancestry, gender, slot)
                var path := str(item.get("file", ""))
                var art := Portraits.texture(ancestry, gender, slot)
                var label := Portraits.label(ancestry, gender, slot)
                var bytes := FileAccess.get_file_as_bytes(path)
                var decoded := Image.new()
                var result := decoded.load_png_from_buffer(bytes) if not bytes.is_empty() and bytes[0] == 137 else decoded.load_webp_from_buffer(bytes)
                if result == OK: decoded.generate_mipmaps()
                check(path.begins_with("res://private/portraits/") and FileAccess.file_exists(path) and art != null and art != placeholder
                    and result == OK and art.get_image().get_data() == decoded.get_data(), "Own approved raw portrait file: " + where)
                check(not label.strip_edges().is_empty() and not labels.has(label), "Unique label in its group: " + where)
                labels[label] = true
                check(str(item.get("status", "")) in STATUSES, "Status is james_approved or working: " + where)
                if slot <= 5:
                    check(label == base_label(ancestry, gender, slot), "Base label kept: %s (%s)" % [where, label])
                files[path] = where
                var sum := FileAccess.get_md5(path)
                check(not sum.is_empty(), "Readable source file: " + where)
                sums[sum] = where
                if art:
                    textures[art.get_instance_id()] = where
    check(files.size() == 120 and sums.size() == 120 and textures.size() == 120,
        "120 distinct portraits (files %d, contents %d, textures %d)" % [files.size(), sums.size(), textures.size()])


# --- 2. Every slot in the creator, with its record --------------------------------------------

func every_slot() -> void:
    State.start_new_game()
    var creator = await open_creator()
    for ancestry in ANCESTRIES:
        for gender in GENDERS:
            await choose(creator, ancestry, gender)
            for slot in range(1, 11):
                var where := "%s %s %02d" % [ancestry, gender, slot]
                var art := Portraits.texture(ancestry, gender, slot)
                var label := Portraits.label(ancestry, gender, slot)
                var button: Button = creator.hair_button(slot)
                var thumb := button.find_child("Thumbnail", true, false) as TextureRect if button else null
                check(button != null and button.is_visible_in_tree() and not button.disabled
                    and button.focus_mode == Control.FOCUS_ALL, "Enabled and focusable: " + where)
                check(thumb != null and thumb.visible and thumb.texture == art and button.tooltip_text == label,
                    "Own thumbnail and name: " + where)
                button.pressed.emit()
                await frames(1)
                var pressed := []
                for other in range(1, 11):
                    if creator.hair_button(other).button_pressed:
                        pressed.append(other)
                check(slot_of(creator) == slot and creator.portrait().texture == art
                    and creator.hair_label().text == label and pressed == [slot] and not creator.begin_button().disabled,
                    "Preview, label and selection: " + where)
                var draft: Dictionary = State.draft.duplicate()
                # Stage 30B: each case confirms its identity in a fresh session (New Game), keeping the
                # creator's current selection as that session's draft.
                State.start_new_game()
                check(State.character.is_empty(), "Fresh session before confirming: " + where)
                State.draft = draft.duplicate()
                var record: Dictionary = State.finish_draft()
                var keys := record.keys()
                keys.sort()
                check(keys == RECORD_KEYS and record.get("ancestry") == ancestry and record.get("gender") == gender
                    and record.get("hair") == label and int(record.get("hair_slot", 0)) == slot
                    and Portraits.texture(str(record.ancestry),str(record.gender),int(record.hair_slot)) == art, "Stored identity only: %s %s" % [where, record])
                # Settings re-entry: a different draft never replaces the confirmed identity.
                var confirmed: Dictionary = State.character.duplicate(true)
                State.draft = {"ancestry": "Gnome" if ancestry != "Gnome" else "Elf",
                    "gender": "Female" if gender == "Male" else "Male", "hair_slot": 11 - slot}
                var again: Dictionary = State.finish_draft()
                check(confirmed == record and again == confirmed and State.character == confirmed
                    and Portraits.texture(str(State.character.ancestry),str(State.character.gender),int(State.character.hair_slot)) == art, "Settings keeps confirmed identity: " + where)
                State.draft = draft
    await close(creator)


# --- 3. The slot is kept across ancestry and gender changes ------------------------------------

func slot_kept() -> void:
    State.start_new_game()
    var creator = await open_creator()
    for slot in [7, 10]:
        await choose(creator, "Human", "Female")
        creator.hair_button(slot).pressed.emit()
        for gender in GENDERS:
            for ancestry in ANCESTRIES:
                await choose(creator, ancestry, gender)
                check(slot_of(creator) == slot
                    and creator.portrait().texture == Portraits.texture(ancestry, gender, slot)
                    and creator.hair_label().text == Portraits.label(ancestry, gender, slot),
                    "Slot %02d kept for %s %s" % [slot, ancestry, gender])
    await close(creator)


# --- 4. Slot 10 by controller and keyboard ------------------------------------------------------

func slot_ten_input() -> void:
    State.start_new_game()
    var creator = await open_creator()
    await choose(creator, "Elf", "Male")
    creator.hair_button(1).grab_focus()
    for i in 4:
        await joy(JOY_BUTTON_DPAD_RIGHT)
    check(focus() == creator.hair_button(5), "Controller right moves along the first row to slot 05")
    await joy(JOY_BUTTON_DPAD_DOWN)
    check(focus() == creator.hair_button(10), "Controller down from slot 05 reaches slot 10")
    if focus() == creator.hair_button(10):
        await joy(JOY_BUTTON_A)
    check(slot_of(creator) == 10 and creator.portrait().texture == Portraits.texture("Elf", "Male", 10),
        "Controller A chooses slot 10")
    await choose(creator, "Dwarf", "Female")
    creator.hair_button(1).pressed.emit()
    creator.hair_button(6).grab_focus()
    for i in 4:
        await key(KEY_RIGHT)
    check(focus() == creator.hair_button(10), "Right arrow moves along the second row to slot 10")
    if focus() == creator.hair_button(10):
        await key(KEY_ENTER)
    check(slot_of(creator) == 10 and creator.hair_label().text == Portraits.label("Dwarf", "Female", 10),
        "Enter chooses slot 10")
    await key(KEY_UP)
    check(focus() == creator.hair_button(5), "Up from slot 10 returns to slot 05")
    await close(creator)


# --- 5. MG01 shows the chosen portrait for every record ----------------------------------------

func mount_dialogue() -> Node:
    var screen = load(DIALOGUE).instantiate()
    screen.manual_clock = true
    screen.configure(mg.duplicate(true), Facts.new(Catalogue.manifest_for(mg)), func() -> int: return 10)
    root.add_child(screen)
    await frames(2)
    return screen


func dialogue_portraits() -> void:
    var right := 0
    for ancestry in ANCESTRIES:
        for gender in GENDERS:
            for slot in range(1, 11):
                State.character = {"ancestry": ancestry, "gender": gender,
                    "hair": Portraits.label(ancestry, gender, slot), "hair_slot": slot}
                var screen = await mount_dialogue()
                var picture := screen.find_child("Portrait_You", true, false) as TextureRect
                var alden := screen.find_child("Portrait_Alden", true, false) as TextureRect
                var ok: bool = picture != null and picture.is_visible_in_tree() and not picture.flip_h \
                    and picture.texture == Portraits.texture(ancestry, gender, slot) \
                    and picture.texture != Portraits.placeholder() and alden != null and alden.flip_h
                check(ok, "MG01 shows %s %s %02d unflipped" % [ancestry, gender, slot])
                if ok:
                    right += 1
                await close(screen)
    check(right == 120, "All 120 records appear in MG01 (%d)" % right)


# --- 6. Unregistered and missing art ------------------------------------------------------------

func fallbacks() -> void:
    var placeholder := Portraits.placeholder()
    check(Portraits.texture("Nowhere", "Female", 1) == placeholder and Portraits.texture("Human", "Female", 11) == placeholder
        and Portraits.texture("Human", "Female", 0) == placeholder and Portraits.texture("Human", "Nobody", 3) == placeholder,
        "Unregistered ancestry, gender or slot shows the neutral placeholder")
    check(Portraits.for_record({}) == placeholder and Portraits.for_record({"ancestry": "Human", "gender": "Female", "hair_slot": 11}) == placeholder,
        "Neutral Camp identity surface does not borrow artwork; invalid slot is neutral")
    State.character = {"ancestry": "Gnome", "gender": "Male", "hair": "", "hair_slot": 11}
    var screen = await mount_dialogue()
    var picture := screen.find_child("Portrait_You", true, false) as TextureRect
    check(picture != null and picture.texture == placeholder and not picture.flip_h, "MG01 shows the placeholder for an unregistered slot")
    await close(screen)
    # A registered slot whose file is missing: the placeholder, never another portrait, and still a valid choice.
    var item := Portraits.entry("Gnome", "Female", 8)
    var saved := str(item.get("file", ""))
    item["file"] = "res://assets/portraits/stage21d_missing_for_test.webp"
    check(Portraits.is_available("Gnome", "Female", 8) and Portraits.texture("Gnome", "Female", 8) == placeholder,
        "A registered slot whose file is missing shows the placeholder and stays available")
    State.start_new_game()
    var creator = await open_creator()
    await choose(creator, "Gnome", "Female")
    creator.hair_button(8).pressed.emit()
    var thumb := creator.hair_button(8).find_child("Thumbnail", true, false) as TextureRect
    check(slot_of(creator) == 8 and creator.portrait().texture == placeholder and thumb.texture == placeholder
        and not creator.begin_button().disabled, "The creator offers the slot with the placeholder")
    await close(creator)
    State.character = {"ancestry": "Gnome", "gender": "Female", "hair": Portraits.label("Gnome", "Female", 8), "hair_slot": 8}
    screen = await mount_dialogue()
    picture = screen.find_child("Portrait_You", true, false) as TextureRect
    check(picture != null and picture.texture == placeholder and not picture.flip_h, "MG01 shows the placeholder for missing art")
    await close(screen)
    item["file"] = saved
    check(Portraits.texture("Gnome", "Female", 8) != placeholder, "The registry is restored after the missing-art case")


# --- 7. Creator layout ---------------------------------------------------------------------------

func layout() -> void:
    for window in WINDOWS:
        root.size = window
        await frames()
        var where := "%dx%d" % [window.x, window.y]
        State.start_new_game()
        var creator = await open_creator()
        await choose(creator, "Ogre", "Female")
        var buttons := []
        for slot in range(1, 11):
            var i := slot - 1
            var expected := Rect2(Vector2(534, 348) + Vector2(i % 5, floori(i / 5.0)) * Vector2(136, 138), Vector2(124, 124))
            var box: Rect2 = creator.hair_button(slot).get_global_rect()
            check(box.position.distance_to(expected.position) <= 1.0 and box.size.distance_to(expected.size) <= 1.0,
                "Slot %02d keeps its place at %s: %s" % [slot, where, box])
        for control in creator.find_children("*", "BaseButton", true, false):
            if control.is_visible_in_tree():
                buttons.append(control)
        for a in buttons.size():
            var box: Rect2 = buttons[a].get_global_rect()
            check(CANVAS.grow(0.5).encloses(box), "On the canvas at %s: %s" % [where, buttons[a].name])
            for b in range(a + 1, buttons.size()):
                check(not box.intersects(buttons[b].get_global_rect()), "No overlap at %s: %s and %s" % [where, buttons[a].name, buttons[b].name])
        var label: Rect2 = creator.hair_label().get_global_rect()
        for slot in range(1, 11):
            check(not label.intersects(creator.hair_button(slot).get_global_rect()), "Hairstyle name clears slot %02d at %s" % [slot, where])
        await close(creator)
    root.size = WINDOWS[0]
    await frames()


# --- 8. The real route ----------------------------------------------------------------------------

func route() -> void:
    change_scene_to_file(TITLE)
    if not await arrive(TITLE):
        return
    await emit("NewGame")
    if not await arrive(FILM):
        return
    await emit("Skip")
    if not await arrive(CREATOR):
        return
    var creator = current_scene
    await choose(creator, "Goblin", "Female")
    creator.hair_button(1).grab_focus()
    for i in 4:
        await joy(JOY_BUTTON_DPAD_RIGHT)
    await joy(JOY_BUTTON_DPAD_DOWN)
    check(focus() == creator.hair_button(10), "Route: controller focus reaches slot 10")
    if focus() == creator.hair_button(10):
        await joy(JOY_BUTTON_A)
    var art := Portraits.texture("Goblin", "Female", 10)
    check(slot_of(creator) == 10 and creator.portrait().texture == art, "Route: slot 10 chosen by controller")
    await emit("Begin")
    if not await arrive(FILM):
        return
    var keys := State.character.keys()
    keys.sort()
    check(keys == RECORD_KEYS and int(State.character.get("hair_slot", 0)) == 10
        and State.character.get("hair") == Portraits.label("Goblin", "Female", 10),
        "Route: the record holds the identity only: %s" % State.character)
    await emit("Skip")
    if not await arrive(DIALOGUE):
        return
    var picture := current_scene.find_child("Portrait_You", true, false) as TextureRect
    check(picture != null and picture.texture == art and not picture.flip_h, "Route: MG01 shows the chosen slot 10 portrait, unflipped")
    await emit("FinishExchange")
    await create_timer(0.4).timeout
    await emit("Choice_rest")
    await emit("FinishExchange")
    if not await arrive(CAMP):
        return
    var shown := false
    for node in current_scene.find_children("*", "TextureRect", true, false):
        shown = shown or ((node as TextureRect).texture == art and (node as TextureRect).is_visible_in_tree())
    check(not shown, "Camp identity strip remains neutral as approved")
    check(current_scene.open_destination("Character Profile"), "Open approved shared profile")
    var profile = current_scene.sheet.find_child("Portrait",true,false) as TextureRect
    check(profile != null and profile.texture == art, "Shared GS02 profile shows selected portrait")


func run() -> void:
    mg = Catalogue.read_json("res://data/dialogue/MG01.json").data
    await registry()
    await every_slot()
    await slot_kept()
    await slot_ten_input()
    await dialogue_portraits()
    await fallbacks()
    await layout()
    await route()
    if errors:
        printerr("portrait_expansion_acceptance_test FAILED: %d of %d checks" % [errors, checks])
    else:
        print("portrait_expansion_acceptance_test PASSED: %d checks - 120 distinct portraits with base slots 01-05 kept, "
            % checks + "every slot enabled with preview, label and record, slot kept across changes, slot 10 by controller "
            + "and keyboard, all 120 unflipped in MG01, placeholder for unregistered and missing art, creator layout at "
            + "3 sizes, real route to Camp")
    quit(0 if errors == 0 else 1)

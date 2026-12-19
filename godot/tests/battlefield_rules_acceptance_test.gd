extends SceneTree

const Legacy = preload("res://scripts/legacy_battle_state.gd")

# Stage 26 battlefield rules acceptance (reviewer-authored, Claude, 16 Dec 2026). Written from
# James's amended Stage 26 scope against head 22f0919 (encounter_rules.gd, duel_rules.gd,
# party_inventory.gd, character_sheet.gd, encounter.gd and equipment.json as they stand there),
# before implementation. Codex commits it unchanged.
#
# Approved rules under test:
# - Initiative = 1d10 + raw CON score + equipment initiative bonuses, rerolled every round for
#   living combatants only; ties keep roster order; an equipment change never alters a roll
#   already made and applies from the next roll.
# - The four heroes use the approved ten-class table (character_options.gd STARTING_SCORES).
#   Wizard spellcasting uses INT and Cleric spellcasting (Healing Light) uses WIS; the Arcane
#   Staff attacks with INT and the Holy Staff with WIS. Enemy rows are unchanged.
# - The legacy duel uses the same initiative rule (Knight and Sword Brute: CON 7, no gear).
# - The character sheet, its equipment comparison and the battlefield heal preview explain the
#   new rules. Both battlefields (Mossgate encounter and Causeway) keep working.
# Where the scope fixes no wording, checks look for values and attribute names, not phrasing.
# Prints "battlefield_rules_acceptance_test PASSED: <n> checks" and quits 0, or prints each
# failure and quits 1.

const Rules = preload("res://scripts/encounter_rules.gd")
const Duel = preload("res://scripts/duel_rules.gd")
const Gear = preload("res://scripts/party_inventory.gd")
const Options = preload("res://scripts/character_options.gd")
const BattleMap = preload("res://scripts/battle_map.gd")
const State = preload("res://scripts/game_state.gd")
const MOSSGATE := "res://scenes/encounter.tscn"
const CAUSEWAY := "res://scenes/causeway.tscn"
const IDS := ["K", "A", "W", "C", "S", "L", "B", "M"]
const ATTRS := ["str", "dex", "con", "int", "wis"]
const HEROES := {"K": "Knight", "A": "Archer", "W": "Wizard", "C": "Cleric"}
# Enemy rows stay as they are at 22f0919 (STR, DEX, CON, INT, WIS).
const ENEMIES := {"S": [8, 4, 7, 4, 2], "L": [5, 7, 4, 6, 3], "B": [4, 7, 4, 5, 5], "M": [2, 4, 3, 8, 8]}
# Without equipment: initiative bonus (raw CON), primary attack bonus, AC, MR.
const DERIVED := {
    "K": [7, 6, 6, -4], "A": [4, 6, 2, -2], "W": [3, 7, -2, 4], "C": [6, 1, 3, 4],
    "S": [7, 5, 4, -3], "L": [4, 4, 1, -2], "B": [4, 4, 1, 0], "M": [3, 5, -2, 4],
}
const NAMES := {"K": "Knight", "A": "Archer", "W": "Wizard", "C": "Cleric", "S": "Sword Brute",
    "L": "Light Melee", "B": "Bowman", "M": "Enemy Mage"}

var errors := 0
var checks := 0


func _initialize() -> void:
    call_deferred("run")


func check(ok: bool, label: String) -> void:
    checks += 1
    if not ok:
        errors += 1
        printerr("battlefield_rules_acceptance_test FAILED: ", label)


func frames(n := 3) -> void:
    for i in n:
        await process_frame


func run() -> void:
    roster_scores()
    derived_numbers()
    spellcasting()
    healing_uses_wis()
    staffs()
    initiative_ties()
    initiative_order()
    initiative_die()
    reroll_living_only()
    equipment_not_retroactive()
    equipment_counts_when_rolled()
    both_layouts()
    legacy_duel()
    await scenes()
    await sheet_and_preview()
    if errors == 0:
        print("battlefield_rules_acceptance_test PASSED: %d checks" % checks)
    quit(0 if errors == 0 else 1)


func fresh(map: BattleMap = null, rolls: Array = [], inventory = null):
    var battle = Rules.new(Vector2i(10, 8), map)
    if not rolls.is_empty():
        battle.queue_rolls(rolls)
    battle.start(5, inventory)
    return battle


func ids(units: Array) -> Array:
    return units.map(func(u): return u.id)


func scores(who) -> Array:
    return ATTRS.map(func(a): return int(who.stats[a]))


func forced_left(battle) -> int:
    var queue = battle.get("_forced_rolls")
    return queue.size() if queue is Array else -1


# Rolls that give each id in `order` the d10 needed for `total` (roster order of living units).
func rolls_for_total(battle_like: Dictionary, total: int) -> Array:
    return IDS.filter(func(id): return battle_like.has(id)).map(func(id): return total - battle_like[id])


# --- Scores and derived numbers ---------------------------------------------------------------

func roster_scores() -> void:
    var battle = fresh()
    for id in HEROES:
        var table: Dictionary = Options.starting_scores(HEROES[id])
        var expected := ["STR", "DEX", "CON", "INT", "WIS"].map(func(a): return int(table[a]))
        check(scores(battle.unit(id)) == expected,
            "%s uses the approved class scores %s (%s)" % [HEROES[id], expected, scores(battle.unit(id))])
    check(scores(battle.unit("W")) == [2, 4, 3, 9, 7], "Wizard is STR 2 DEX 4 CON 3 INT 9 WIS 7")
    check(scores(battle.unit("C")) == [4, 3, 6, 3, 9], "Cleric is STR 4 DEX 3 CON 6 INT 3 WIS 9")
    for id in ENEMIES:
        check(scores(battle.unit(id)) == ENEMIES[id], "%s scores unchanged %s" % [NAMES[id], ENEMIES[id]])


func derived_numbers() -> void:
    var battle = fresh()
    for id in IDS:
        var who = battle.unit(id)
        var row: Array = DERIVED[id]
        var first: String = battle.actions_for(who)[0]
        check(battle.initiative_bonus(who) == int(who.stats["con"]) + who.gear_initiative,
            "%s initiative bonus is raw CON + equipment" % id)
        check(battle.initiative_bonus(who) == row[0], "%s initiative bonus %+d (%+d)" % [id, row[0], battle.initiative_bonus(who)])
        check(battle.attack_bonus(who, first) == row[1], "%s attack bonus %+d (%+d)" % [id, row[1], battle.attack_bonus(who, first)])
        check(battle.physical_defense(who) == row[2], "%s AC %+d (%+d)" % [id, row[2], battle.physical_defense(who)])
        check(battle.magic_defense(who) == row[3], "%s MR %+d (%+d)" % [id, row[3], battle.magic_defense(who)])


func spellcasting() -> void:
    for id in ["arcane_dart", "arcane_bolt", "force_push", "slow"]:
        check(str(Rules.SPELLS[id]["stat"]) == "int", "%s is cast with INT" % id)
    check(str(Rules.SPELLS["healing_light"]["stat"]) == "wis", "Healing Light is cast with WIS")
    var battle = fresh()
    var wizard = battle.unit("W")
    for id in ["arcane_dart", "arcane_bolt", "force_push", "slow"]:
        var expected: int = Rules.ability_mod(wizard.stats["int"]) + Rules.PROFICIENCY + wizard.gear_attack
        check(battle.attack_bonus(wizard, id) == expected and expected == 7, "Wizard %s attack bonus +7 from INT" % id)


func healing_uses_wis() -> void:
    var battle = fresh()
    var cleric = battle.unit("C")
    var knight = battle.unit("K")
    battle.active = cleric
    cleric.ap = 3
    knight.hp = 10
    battle.queue_rolls([3])
    var used: bool = battle.use_action("healing_light", knight)
    check(used, "Cleric can heal the Knight: " + str(battle.last_error))
    check(knight.hp == 17, "Healing Light restores d6 3 + WIS modifier 4 = 7 (Knight HP %d)" % knight.hp)
    var effect: Dictionary = battle.last_resolution.get("effect", {})
    check(effect.get("modifier") == 4 and str(effect.get("modifier_stat")) == "WIS",
        "Heal resolution reports the WIS modifier +4: " + str(effect))


func staffs() -> void:
    check(str(Gear.ITEMS.data["arcaneStaff"]["attackStat"]) == "int", "Arcane Staff attacks with INT")
    check(str(Gear.ITEMS.data["holyStaff"]["attackStat"]) == "wis", "Holy Staff attacks with WIS")
    var gear = Gear.new()
    gear.ensure("C", "Cleric")
    gear.bags["holyStaff"] = 1
    gear.equip("C", "Cleric", "holyStaff")
    gear.ensure("W", "Wizard")
    gear.prepared["W"] = []
    var battle = fresh(null, [], gear)
    var cleric = battle.unit("C")
    var staff: Dictionary = battle.action(cleric, "basic")
    check(staff.get("name") == "Holy Staff" and staff.get("stat") == "wis", "Cleric's Holy Staff uses WIS: " + str(staff))
    check(battle.attack_bonus(cleric, "basic") == 7, "Holy Staff attack bonus = WIS +4, proficiency +2, staff +1 (%+d)" % battle.attack_bonus(cleric, "basic"))
    var wizard = battle.unit("W")
    var arcane: Dictionary = battle.action(wizard, "basic")
    check(arcane.get("name") == "Arcane Staff" and arcane.get("stat") == "int", "Unprepared Wizard's Arcane Staff uses INT: " + str(arcane))
    check(battle.attack_bonus(wizard, "basic") == 7, "Arcane Staff attack bonus = INT +4, proficiency +2, staff +1 (%+d)" % battle.attack_bonus(wizard, "basic"))


# --- Initiative ----------------------------------------------------------------------------------

func initiative_ties() -> void:
    var con := {"K": 7, "A": 4, "W": 3, "C": 6, "S": 7, "L": 4, "B": 4, "M": 3}
    var battle = fresh(null, rolls_for_total(con, 13))
    check(forced_left(battle) == 0, "Round 1 rolls exactly one d10 per combatant")
    check(battle.round_number == 1 and ids(battle.order) == IDS, "All totals 13: ties keep roster order " + str(ids(battle.order)))
    for id in IDS:
        check(battle.unit(id).initiative == 13, "%s initiative 13 (%d)" % [id, battle.unit(id).initiative])
    var line := "Round 1 initiative: " + ", ".join(PackedStringArray(IDS.map(func(id): return NAMES[id] + " 13"))) + "."
    check(battle.log.has(line), "Round 1 log line: " + line)
    check(battle.active == battle.unit("K"), "Knight acts first on the tie")


func initiative_order() -> void:
    # d10s in roster order: K1 A10 W2 C9 S3 L8 B4 M5 -> K8 A14 W5 C15 S10 L12 B8 M8.
    var battle = fresh(null, [1, 10, 2, 9, 3, 8, 4, 5])
    var totals := {"K": 8, "A": 14, "W": 5, "C": 15, "S": 10, "L": 12, "B": 8, "M": 8}
    for id in IDS:
        check(battle.unit(id).initiative == totals[id], "%s initiative %d (%d)" % [id, totals[id], battle.unit(id).initiative])
    check(ids(battle.order) == ["C", "A", "L", "S", "K", "B", "M", "W"],
        "Highest first, K/B/M tie in roster order: " + str(ids(battle.order)))
    check(battle.log.has("Round 1 initiative: Cleric 15, Archer 14, Light Melee 12, Sword Brute 10, Knight 8, Bowman 8, Enemy Mage 8, Wizard 5."),
        "Round 1 log lists totals in turn order")


func initiative_die() -> void:
    var low := 99
    var high := -99
    var inside := true
    for battle_seed in range(1, 301):
        var battle = Rules.new(Vector2i(10, 8))
        battle.start(battle_seed)
        for who in battle.units:
            var die: int = who.initiative - battle.initiative_bonus(who)
            inside = inside and die >= 1 and die <= 10
            low = mini(low, die)
            high = maxi(high, die)
    check(inside and low == 1 and high == 10, "Unforced initiative dice are d10s (range %d..%d)" % [low, high])
    var clamped = fresh(null, [20, 1, 1, 1, 1, 1, 1, 1])
    check(clamped.unit("K").initiative == 17, "A forced 20 clamps to the d10 maximum (Knight %d)" % clamped.unit("K").initiative)
    var a = Rules.new(Vector2i(10, 8))
    var b = Rules.new(Vector2i(10, 8))
    a.start(42)
    b.start(42)
    check(a.log == b.log and ids(a.order) == ids(b.order), "Same seed, same initiative")


func reroll_living_only() -> void:
    var battle = fresh(null, [1, 10, 2, 9, 3, 8, 4, 5])
    battle.unit("L").hp = 0
    # Round 2, living in roster order K A W C S B M: d10 10 1 1 1 1 1 1 -> K17 A5 W4 C7 S8 B5 M4.
    battle.queue_rolls([10, 1, 1, 1, 1, 1, 1])
    var guard := 0
    while battle.round_number == 1 and guard < 20:
        battle.end_turn()
        guard += 1
    check(battle.round_number == 2, "Round 2 starts after every living combatant ends its turn")
    check(forced_left(battle) == 0, "Round 2 rolls exactly one d10 per living combatant (%d left)" % forced_left(battle))
    check(ids(battle.order) == ["K", "S", "C", "A", "B", "W", "M"],
        "Round 2 rerolled, defeated Light Melee excluded, ties in roster order: " + str(ids(battle.order)))
    var expected := {"K": 17, "A": 5, "W": 4, "C": 7, "S": 8, "B": 5, "M": 4}
    for id in expected:
        check(battle.unit(id).initiative == expected[id], "%s round 2 initiative %d (%d)" % [id, expected[id], battle.unit(id).initiative])
    check(battle.log.has("Round 2 initiative: Knight 17, Sword Brute 8, Cleric 7, Archer 5, Bowman 5, Wizard 4, Enemy Mage 4."),
        "Round 2 log line")


func equipment_not_retroactive() -> void:
    var gear = Gear.new()
    gear.ensure("K", "Knight")
    var battle = fresh(null, [1, 10, 2, 9, 3, 8, 4, 5], gear)
    var knight = battle.unit("K")
    var order_before: Array = ids(battle.order)
    check(knight.initiative == 8 and battle.initiative_bonus(knight) == 7, "Knight starts with initiative 8, bonus +7")
    gear.bags["swiftBoots"] = 1
    gear.equip("K", "Knight", "swiftBoots")
    gear.apply_to(knight)
    check(knight.gear_initiative == 1 and battle.initiative_bonus(knight) == 8, "Swift Boots add +1 to the initiative bonus at once")
    check(knight.initiative == 8 and ids(battle.order) == order_before, "The roll already made this round is unchanged")
    battle.queue_rolls([1, 1, 1, 1, 1, 1, 1, 1])
    var guard := 0
    while battle.round_number == 1 and guard < 20:
        battle.end_turn()
        guard += 1
    check(battle.round_number == 2 and knight.initiative == 9, "Next round's roll includes the boots: d10 1 + CON 7 + 1 = 9 (%d)" % knight.initiative)


func equipment_counts_when_rolled() -> void:
    var gear = Gear.new()
    gear.ensure("K", "Knight")
    gear.bags["swiftBoots"] = 1
    gear.equip("K", "Knight", "swiftBoots")
    var battle = fresh(null, [1, 10, 2, 9, 3, 8, 4, 5], gear)
    check(battle.unit("K").initiative == 9, "Boots worn at the start count in round 1: 1 + 7 + 1 = 9 (%d)" % battle.unit("K").initiative)


func both_layouts() -> void:
    var con := {"K": 7, "A": 4, "W": 3, "C": 6, "S": 7, "L": 4, "B": 4, "M": 3}
    for causeway in [false, true]:
        var map := BattleMap.new(Vector2i.ZERO, true) if causeway else BattleMap.new()
        var battle = Rules.new(map.size, map)
        battle.queue_rolls(rolls_for_total(con, 13))
        battle.start(7)
        var where := "Causeway" if causeway else "Mossgate"
        check(battle.units.size() == 8 and ids(battle.order) == IDS, where + ": eight combatants, roster-order ties")
        for id in IDS:
            check(battle.initiative_bonus(battle.unit(id)) == con[id] and map.contains(battle.unit(id).cell),
                "%s: %s initiative bonus %+d on the board" % [where, id, con[id]])


func legacy_duel() -> void:
    for duel_seed in [3, 11, 112, 2024, 77]:
        var duel = Duel.new(Vector2i(10, 8))
        check(duel.get("_rng") is RandomNumberGenerator, "Duel keeps its random number generator")
        duel._rng.seed = duel_seed
        duel.restart()
        var mirror := RandomNumberGenerator.new()
        mirror.seed = duel_seed
        var hero_total := mirror.randi_range(1, 10) + 7
        var enemy_total := mirror.randi_range(1, 10) + 7
        check(duel.hero.initiative_bonus == 7 and duel.enemy.initiative_bonus == 7,
            "Duel initiative bonuses are raw CON 7 (Knight %d, Brute %d)" % [duel.hero.initiative_bonus, duel.enemy.initiative_bonus])
        check(duel.log.back() == "Round 1 initiative: Knight %d, Sword Brute %d." % [hero_total, enemy_total],
            "Duel seed %d log: %s" % [duel_seed, duel.log.back()])
        check(duel.active == (duel.hero if hero_total >= enemy_total else duel.enemy),
            "Duel seed %d: higher total first, Knight first on a tie" % duel_seed)


# --- Scenes, sheet, comparison and preview ------------------------------------------------------

func new_board(scene: String):
    var board = load(scene).instantiate()
    board.auto_enemy = false
    root.add_child(board)
    await frames(5)
    return board


func drop(node) -> void:
    if is_instance_valid(node):
        node.queue_free()
    await frames(3)


func scenes() -> void:
    for scene in [MOSSGATE, CAUSEWAY]:
        State.start_new_game()
        var board = await new_board(scene)
        var battle = board.battle
        check(battle.units.size() == 8 and battle.round_number == 1, scene + " starts a battle")
        for id in IDS:
            var who = battle.unit(id)
            check(battle.initiative_bonus(who) == int(who.stats["con"]) + who.gear_initiative, scene + " initiative uses CON: " + id)
        check(scores(battle.unit("W")) == [2, 4, 3, 9, 7] and scores(battle.unit("C")) == [4, 3, 6, 3, 9],
            scene + " fields the reconciled Wizard and Cleric")
        await drop(board)


func nodes(where) -> Array:
    if where == null or not is_instance_valid(where):
        return []
    return where.find_children("*", "", true, false).filter(
        func(n): return is_instance_valid(n) and n is CanvasItem and n.is_visible_in_tree())


func label_texts(where) -> Array:
    return nodes(where).filter(func(n): return n is Label).map(func(l): return l.text.strip_edges())


func tooltips(where) -> Array:
    return nodes(where).filter(func(n): return n is Control and not str(n.tooltip_text).is_empty()).map(
        func(n): return str(n.tooltip_text))


func sheet_of(board):
    for n in nodes(board.sheet_panel):
        if n.has_method("comparison"):
            return n
    return null


# Labels on the same row, right of the label that reads `title`.
func row(where, title: String) -> String:
    var all := nodes(where).filter(func(n): return n is Label)
    for l in all:
        if l.text.strip_edges() != title:
            continue
        var rect: Rect2 = l.get_global_rect()
        var out := []
        for o in all:
            var r: Rect2 = o.get_global_rect()
            if o != l and absf(r.get_center().y - rect.get_center().y) < 8.0 and r.position.x > rect.position.x:
                out.append([r.position.x, o.text.strip_edges()])
        out.sort_custom(func(a, b): return a[0] < b[0])
        return " ".join(PackedStringArray(out.map(func(p): return p[1])))
    return ""


func tip_with(where, needle: String) -> String:
    for tip in tooltips(where):
        if tip.contains(needle):
            return tip
    return ""


func sheet_and_preview() -> void:
    State.start_new_game()
    Legacy.inventory.bags["swiftBoots"] = 1
    var board = await new_board(MOSSGATE)
    var battle = board.battle
    var knight = battle.unit("K")
    board.open_character(knight)
    await frames(4)
    var sheet = sheet_of(board)
    check(sheet != null, "Knight's sheet opens on the battlefield")
    if sheet != null:
        var page = sheet.get("page") if sheet.get("page") != null else sheet
        var bonus: int = battle.initiative_bonus(knight)
        check(("%+d" % bonus) in row(page, "Initiative bonus"), "Sheet initiative bonus %+d: %s" % [bonus, row(page, "Initiative bonus")])
        var tip := tip_with(page, "%d + (%+d) = %+d" % [int(knight.stats["con"]), knight.gear_initiative, bonus])
        check(not tip.is_empty() and (tip.contains("CON") or tip.contains("Constitution")) and not tip.contains("Intelligence"),
            "Initiative explanation is CON score + equipment = %+d: %s" % [bonus, tip])
        var con_row := row(page, "Constitution").to_lower()
        var int_row := row(page, "Intelligence").to_lower()
        var wis_row := row(page, "Wisdom").to_lower()
        check(con_row.contains("initiative"), "Constitution describes initiative: " + con_row)
        check(not int_row.contains("initiative") and int_row.contains("wizard") and not int_row.contains("cleric"),
            "Intelligence describes wizard spells, not initiative or cleric spells: " + int_row)
        check(wis_row.contains("cleric") and not wis_row.contains("wizard"), "Wisdom describes cleric spells: " + wis_row)
        var lines: Array = sheet.comparison("swiftBoots")
        var text := " | ".join(PackedStringArray(lines.map(func(l): return str(l))))
        check(text.contains("Initiative") and text.contains("%+d to %+d" % [bonus, bonus + 1]),
            "Swift Boots comparison shows Initiative %+d to %+d: %s" % [bonus, bonus + 1, text])
        check(knight.initiative == battle.unit("K").initiative and knight.gear_initiative == 0,
            "Comparing boots changes no live roll or gear")
        board.close_character()
        await frames(4)
    var cleric = battle.unit("C")
    board.open_character(cleric)
    await frames(4)
    sheet = sheet_of(board)
    if sheet != null:
        var page = sheet.get("page") if sheet.get("page") != null else sheet
        var heal := row(page, "Healing Light")
        check(heal.contains("+4 HP"), "Cleric sheet: Healing Light adds the WIS modifier +4: " + heal)
        var heal_tips := tooltips(page).filter(func(t): return t.contains("Healing Light"))
        check(heal_tips.any(func(t): return t.contains("WIS")), "Healing Light explanation names WIS: " + str(heal_tips))
        check(not heal_tips.any(func(t): return t.contains("INT mod")), "No Healing Light explanation names INT: " + str(heal_tips))
        board.close_character()
        await frames(4)
    else:
        check(false, "Cleric's sheet opens on the battlefield")
    battle.active = cleric
    cleric.ap = 3
    knight.hp = 10
    check(board.select_action("healing_light"), "Cleric selects Healing Light")
    var preview: String = board.preview_for(knight.cell)
    check(preview.contains("1d6 + 4"), "Battlefield heal preview uses WIS +4: " + preview)
    await drop(board)

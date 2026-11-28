extends RefCounted

# Stage 6: the choices offered by the character creator, kept as data so later stages
# (sprite layers, attribute rules, equipment) can extend them without touching the UI.

const ATTRIBUTE_NAMES := {
    "STR": "Strength",
    "DEX": "Dexterity",
    "CON": "Constitution",
    "INT": "Intelligence",
    "WIS": "Wisdom",
}
const ATTRIBUTE_ORDER := ["STR", "DEX", "CON", "INT", "WIS"]

const ANCESTRIES := ["Human", "Elf", "Dwarf", "Tiefling", "Ogre", "Goblin", "Halfling", "Dragonborn"]
const GENDERS := ["Male", "Female"]
const FRAMES := ["Slender", "Medium", "Broad"]
const BUILDS := ["Lean", "Average", "Athletic", "Stocky"]
const COMPLEXIONS := ["Fair", "Olive", "Brown", "Deep", "Ash grey", "Crimson", "Moss green"]
const HAIR_STYLES := ["Shaved", "Cropped", "Side braid", "Long and loose", "Topknot"]
const BEARDS := ["None", "Stubble", "Close squared", "Full braided"]
const MARKINGS := ["None", "Faded tattoo", "Bold tattoo", "War paint", "Piercings"]

# Swatch colours for the complexion buttons. Placeholder values until art direction sets them.
const COMPLEXION_SWATCHES := {
    "Fair": Color("#f0d2b6"),
    "Olive": Color("#c49a6c"),
    "Brown": Color("#8d5a3b"),
    "Deep": Color("#4f3022"),
    "Ash grey": Color("#8e8f93"),
    "Crimson": Color("#9e3b36"),
    "Moss green": Color("#6f7f4a"),
}

# Class identities from James's Stage 6 brief. Constitution is the fifth attribute and is not
# a class key attribute. Numerical starting scores are not assigned in this stage.
const CLASSES := ["Knight", "Archer", "Cleric", "Wizard", "Paladin",
    "Ranger", "Bard", "Scout", "Mage", "Sorcerer"]
const CLASS_ATTRIBUTES := {
    "Knight": ["STR"],
    "Archer": ["DEX"],
    "Cleric": ["WIS"],
    "Wizard": ["INT"],
    "Paladin": ["STR", "WIS"],
    "Ranger": ["STR", "DEX"],
    "Bard": ["DEX", "WIS"],
    "Scout": ["DEX", "INT"],
    "Mage": ["INT", "STR"],
    "Sorcerer": ["INT", "WIS"],
}

# Provisional starting scores for each class, delegated by James on Nov 28, 2026. Columns
# follow ATTRIBUTE_ORDER (STR, DEX, CON, INT, WIS); every row totals ATTRIBUTE_TOTAL. These are
# creator presets: ancestry does not adjust them, and the battle rules do not read them yet.
const ATTRIBUTE_TOTAL := 25
const STARTING_SCORES := {
    "Knight": [9, 4, 7, 3, 2],
    "Archer": [3, 9, 4, 6, 3],
    "Cleric": [4, 3, 6, 3, 9],
    "Wizard": [2, 4, 3, 9, 7],
    "Paladin": [7, 3, 6, 2, 7],
    "Ranger": [7, 7, 4, 3, 4],
    "Bard": [3, 7, 4, 4, 7],
    "Scout": [3, 7, 4, 7, 4],
    "Mage": [7, 3, 5, 7, 3],
    "Sorcerer": [2, 5, 4, 7, 7],
}

# Field order is also the order the summary lists them in.
const FIELDS := ["name", "ancestry", "gender", "frame", "build",
    "complexion", "hair", "beard", "marking", "class"]
const FIELD_LABELS := {
    "name": "Name", "ancestry": "Ancestry", "gender": "Gender", "frame": "Frame",
    "build": "Build", "complexion": "Complexion", "hair": "Hair", "beard": "Beard",
    "marking": "Markings", "class": "Class",
}
const CHOICES := {
    "ancestry": ANCESTRIES, "gender": GENDERS, "frame": FRAMES, "build": BUILDS,
    "complexion": COMPLEXIONS, "hair": HAIR_STYLES, "beard": BEARDS,
    "marking": MARKINGS, "class": CLASSES,
}
# A player must make these choices before Finish is enabled.
const REQUIRED := ["name", "ancestry", "gender", "class"]
const NAME_MAX_LENGTH := 24

const FIRST_NAMES := ["Oren", "Mira", "Bram", "Isolde", "Corin", "Tamsin", "Garrick", "Elowen",
    "Hadrin", "Sable", "Torvald", "Wren", "Ansel", "Ysolde", "Dain", "Liesl", "Marek", "Nessa",
    "Calder", "Ilse"]
const FAMILY_NAMES := ["Vale", "Thorne", "Holloway", "Fenn", "Ashby", "Rook", "Stone", "Marsh",
    "Cole", "Wynn", "Kettle", "Hale", "Brightwater", "Ironside", "Larkin", "Morrow"]


static func default_draft() -> Dictionary:
    return {
        "name": "",
        "ancestry": "",
        "gender": "",
        "frame": "Medium",
        "build": "Average",
        "complexion": "Olive",
        "hair": "Cropped",
        "beard": "None",
        "marking": "None",
        "class": "",
    }


static func key_attributes(class_id: String) -> Array:
    return CLASS_ATTRIBUTES.get(class_id, [])


static func key_attribute_text(class_id: String) -> String:
    var names := PackedStringArray()
    for code in key_attributes(class_id):
        names.append("%s (%s)" % [ATTRIBUTE_NAMES[code], code])
    return " and ".join(names)


# The class's five starting scores keyed by attribute code, or an empty dictionary.
static func starting_scores(class_id: String) -> Dictionary:
    var result := {}
    if not STARTING_SCORES.has(class_id):
        return result
    var row: Array = STARTING_SCORES[class_id]
    for i in ATTRIBUTE_ORDER.size():
        result[ATTRIBUTE_ORDER[i]] = row[i]
    return result


# Combat modifier: score minus 5, so 1 gives -4 and 10 gives +5.
static func modifier(score: int) -> int:
    return score - 5


static func modifier_text(score: int) -> String:
    return "%+d" % modifier(score)


static func scores_text(scores: Dictionary) -> String:
    var bits := PackedStringArray()
    for code in ATTRIBUTE_ORDER:
        if scores.has(code):
            bits.append("%s %d" % [code, scores[code]])
    return " · ".join(bits)


static func random_name(rng: RandomNumberGenerator, avoid := "") -> String:
    var result := avoid
    while result == avoid:
        result = "%s %s" % [FIRST_NAMES[rng.randi_range(0, FIRST_NAMES.size() - 1)],
            FAMILY_NAMES[rng.randi_range(0, FAMILY_NAMES.size() - 1)]]
    return result


static func missing_required(draft: Dictionary) -> Array:
    var missing := []
    for field in REQUIRED:
        if str(draft.get(field, "")).strip_edges().is_empty():
            missing.append(field)
    return missing


static func is_valid_choice(field: String, value: String) -> bool:
    return CHOICES.has(field) and value in CHOICES[field]

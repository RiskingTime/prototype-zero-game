extends RefCounted

# Stage 6: the choices offered by the character creator, kept as data so later stages
# (sprite layers, attribute rules, equipment) can extend them without touching the UI.
# Stage 19: the creator offers gender, ancestry and hairstyle only. The class identities and
# starting scores below stay for the later class unlock; the creator no longer uses them.

const ATTRIBUTE_NAMES := {
    "STR": "Strength",
    "DEX": "Dexterity",
    "CON": "Constitution",
    "INT": "Intelligence",
    "WIS": "Wisdom",
}
const ATTRIBUTE_ORDER := ["STR", "DEX", "CON", "INT", "WIS"]

const ANCESTRIES := ["Human", "Elf", "Dwarf", "Ogre", "Goblin", "Gnome"]
const GENDERS := ["Male", "Female"]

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
# follow ATTRIBUTE_ORDER (STR, DEX, CON, INT, WIS); every row totals ATTRIBUTE_TOTAL. Ancestry
# does not adjust them, and the battle rules do not read them yet. Since Stage 19 no character
# receives them until the class unlock exists.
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

# Stage 19: the creator's starting identity. Hairstyle slots come from the portrait registry.
static func default_draft() -> Dictionary:
    return {"ancestry": ANCESTRIES[0], "gender": GENDERS[0], "hair_slot": 1}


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

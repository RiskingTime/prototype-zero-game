extends "res://tests/dialogue_writer_test.gd"

# Writer regression checks. EX01 is a test-only conversation, never registered for play.
const Rules = preload("res://scripts/dialogue/conversation.gd")
const TOPICS := ["name", "rescue", "place", "memory", "bell", "hound", "rest"]


func followup() -> Dictionary:
    var doc := read(FIX + "solo.json")
    doc.lines["EX01_ask"] = {"speaker": "You", "presentation": "speech", "text": "May I ask again?"}
    doc.nodes["ask"] = {"choice": "EX01_ask", "requiresChoice": "MG01.bell", "next": "questions"}
    doc.nodes.questions.choices.push_front("ask")
    return doc


func verify_choices(facts: Facts, selected: Array) -> void:
    for key in TOPICS:
        check(facts.read("choice.MG01." + key) == selected.has(key), "%s in %s" % [key, selected])


func play_path(die: int, disclose: bool) -> void:
    var later := followup()
    var manifest := Catalogue.manifest_for(mg)
    manifest.merge(Catalogue.manifest_for(later))
    var facts := Facts.new(manifest)
    await mount(mg, facts, d20(die))
    await instant()
    var picked := []
    verify_choices(facts, picked)
    if die != 0:
        for topic in ["name", "rescue", "place"]:
            await press("Choice_" + topic)
            picked.append(topic)
            verify_choices(facts, picked)
        await press("Choice_memory")
        await press("Back")
        verify_choices(facts, picked)
        check(rolls == 0 and facts.read(MEMORY) == "unresolved", "Preview cancels")
        await press("Choice_memory")
        await press("Roll")
        picked.append("memory")
        verify_choices(facts, picked)
        check(facts.read(MEMORY) == ("success" if die >= 12 else "failure"), "Outcome at Roll")
        await settle()
        await press("Continue")
        var unlocked := "bell" if die >= 12 else "hound"
        check(live("Choice_" + unlocked), "Unlocked " + unlocked)
        verify_choices(facts, picked)
        if disclose:
            await press("Choice_" + unlocked)
            picked.append(unlocked)
    await press("Choice_rest")
    picked.append("rest")
    check(not facts.read(DONE) and facts.read("choice.MG01.rest"), "Selection before completion")
    await press("FinishExchange")
    await settle()
    check(facts.read(DONE) and rolls == int(die != 0), "Completion and roll count")
    await unmount()
    verify_choices(facts, picked)
    await mount(later, facts)
    await instant()
    check(live("Choice_ask") == picked.has("bell"), "Only disclosure opens the later topic")
    if picked.has("bell"):
        await press("Choice_ask")
        check(facts.read("choice.EX01.ask") and not live("Choice_ask"), "Different scene, own fact")
    await press("Choice_leave")
    await unmount()
    verify_choices(facts, picked)


func validation() -> void:
    var later := followup()
    check(Validator.validate(later).error.is_empty(), "Earlier choice with unconditional exit")
    for ref in ["EX01.leave", "MG01", "mg01.bell", "MG01.bell.more", 1, null]:
        var bad := later.duplicate(true)
        bad.nodes.ask.requiresChoice = ref
        check(not Validator.validate(bad).error.is_empty(), "Reject reference " + str(ref))
    var marked := mg.duplicate(true)
    marked.nodes.questions.answered = "mark"
    var repeated := Rules.new(marked, store(marked))
    repeated.enter(marked.entry)
    repeated.choose("name")
    repeated.choose("name")
    check(repeated.facts.read("choice.MG01.name") and "name" in repeated.options("questions"),
        "Marked answers remain available with one boolean fact")
    var trapped := later.duplicate(true)
    trapped.nodes.leave.requiresChoice = "MG01.name"
    check(not Validator.validate(trapped).error.is_empty(), "A conditional exit cannot strand players")
    var missing = Rules.new(later, store(later))
    check(missing.missing_fact() == "choice.MG01.bell", "Consumer cannot invent a source fact")
    var broken := Catalogue.manifest_for(mg)
    broken.erase("choice.MG01.memory")
    var facts := Facts.new(broken)
    var c := Rules.new(mg, facts)
    c.enter(mg.entry)
    check(c.resolve("memory", 12).has("error") and facts.read(MEMORY) == "unresolved",
        "Invalid choice write cannot commit half a roll")
    check(c.choose("bell").stop.has("error") and not facts.read("choice.MG01.bell"), "Locked choice")
    var local := mg.duplicate(true)
    local.nodes.name.remember = false
    var local_store := store(local)
    c = Rules.new(local, local_store)
    c.enter(local.entry)
    c.choose("name")
    check(c.visited.has("name") and not c.declared("choice.MG01.name"), "Local-only topic")


func run() -> void:
    mg = read(MG)
    validation()
    await play_path(0, false)
    for die in [11, 12]:
        await play_path(die, false)
        await play_path(die, true)
    print("Choice memory writer test ", "PASSED" if not errors else "FAILED", ": ", checks, " checks")
    quit(int(errors > 0))

extends RefCounted
## Phase 1 shared presentation contract. This module grants no transition,
## item permission, party recruitment, or game action. Existing callers own
## all effects; the matrix describes presentation and approved route context.

const Portraits = preload("res://scripts/portrait_registry.gd")

const GS01 := "GS-01"
const GS02 := "GS-02"
const GS03 := "GS-03"
const GS04 := "GS-04"
const GS05 := "GS-05"
const PHASE1 := [GS02, GS03, GS04]
const POLICY := {
    GS01: {"menu":"paused only", "header":"hidden", "party":"hidden", "profile":"hidden",
        "actions":"authored watch/skip", "return":"authored exit once", "routes":[GS02,GS03,GS04,GS05]},
    GS02: {"menu":"existing caller", "header":"caller context", "party":"permanent; separate carriers",
        "profile":"profile/inventory/journal subject to caller", "actions":"creation or permitted equipment; battle read-only",
        "return":"inspection caller, same selection/turn; dialogue inspection returns to same host", "routes":[GS01,GS03,GS04,GS05]},
    GS03: {"menu":"available", "header":"location/day/actual resources", "party":"permanent; separate preparation carriers",
        "profile":"preparation only as permitted", "actions":"existing location interactions/rest/depart",
        "return":"restore source focus", "routes":[GS01,GS02,GS03,GS04,GS05]},
    GS04: {"menu":"existing conversation", "header":"shared functional header",
        "party":"permanent party portraits separate from conversation cast",
        "profile":"GS-02 read-only inspection; host owns return",
        "actions":"authored replies/checks/trade; no transfers", "return":"same conversation after approved inspection or same speaker after trade; authored outcome",
        "routes":[GS01,GS02,GS03,GS05]},
    GS05: {"menu":"existing tactical policy", "header":"tactical actor/turn/AP",
        "party":"tactical selection distinct from permanent membership", "profile":"inspection only",
        "actions":"existing tactical actions", "return":"same turn after inspection; resolve once",
        "routes":[GS01,GS02,GS03,GS04]},
}

static func policy(state: String) -> Dictionary:
    # Detached read-only-by-copy description; unknown states grant nothing.
    return POLICY.get(state, {}).duplicate(true)

static func permanent_party(roster) -> Array[String]:
    # Current campaign has protagonist only. Expedition assignment, presence,
    # consent to inspect a pack, and dialogue casting never count as recruitment.
    # A future permanent-member mechanic must supply an explicit authoritative role.
    var ids: Array[String] = []
    for id in roster.IDS:
        if roster.member(id).get("role", "") == "protagonist":
            ids.append(id)
    return ids

static func camp_view(roster, packing, snapshot: Dictionary, location: String) -> Dictionary:
    # Preserve the current preparation HUD's aggregation and roster visibility;
    # this is not a permanent party total. Row 180 owns the visible redesign.
    var carriers: Array[String] = []
    var coins := [0,0,0]
    var food := 0
    var expedition: Array = snapshot.active.get("party", [])
    for id in roster.IDS:
        var person: Dictionary = roster.member(id)
        if not person.get("alive", false) or person.get("location", "") != "camp":
            continue
        if id != "created" and not person.get("recruited", false) and id not in expedition and not packing.permitted(id):
            continue
        carriers.append(id)
        var pack = roster.inventory_for(id)
        for j in 3:
            coins[j] += pack.purse.get(["gold","silver","copper"][j], 0)
        for item in pack.provisions:
            if item is Dictionary:
                food += item.get("count",0)
    var phase := str(snapshot.journey.phase)
    return {"state":GS03, "location":location, "day":snapshot.day, "phase":phase,
        "part":"Evening" if phase == "evening" else ("Morning" if phase == "morning" else "—"),
        "permanent_party":permanent_party(roster), "preparation_carriers":carriers,
        "expedition":expedition.duplicate(), "coins":coins, "food":food}

static func dialogue_resources(roster, snapshot: Dictionary, location: String) -> Dictionary:
    var coins := [0,0,0]
    var food := 0
    for id in permanent_party(roster):
        var pack = roster.inventory_for(id)
        if pack == null: continue
        for j in 3:
            coins[j] += pack.purse.get(["gold","silver","copper"][j],0)
        for batch in pack.provisions:
            if batch is Dictionary: food += int(batch.get("count",0))
    var phase := str(snapshot.journey.phase)
    return {"state":GS04,"location":location,"day":snapshot.day,"phase":phase,
        "part":"Evening" if phase=="evening" else ("Morning" if phase=="morning" else "—"),
        "coins":coins,"food":food}

static func camp_header(view: Dictionary) -> String:
    return "Day %s    ·    %s    ·    %s    ·    Weather —      |      %sg  %ss  %sc      |      Food  %s" % [
        view.day, view.location, view.part, view.coins[0], view.coins[1], view.coins[2], view.food]

static func character_view(roster, member: String, ford_inspection: bool) -> Dictionary:
    return {"state":GS02, "permanent_party":permanent_party(roster), "selected":member,
        "context":"battlefield_inspect" if ford_inspection else "existing_caller",
        "journal_enabled":not ford_inspection}

static func dialogue_view(roster, cast: Dictionary) -> Dictionary:
    return {"state":GS04, "permanent_party":permanent_party(roster),
        "conversation_participants":cast.keys(), "transfer_enabled":false}

static func focus_if_available(control) -> bool:
    if not is_instance_valid(control) or not control is Control or not control.is_visible_in_tree():
        return false
    if control.focus_mode == Control.FOCUS_NONE or (control is BaseButton and control.disabled):
        return false
    control.grab_focus()
    return true

# Shared Camp status rail. The actual Menu button's font is used by all
# labels including the currency decoration, which reads the Label theme.
# Each caller retains its own authoritative resource aggregation.
static func status_rail(parent: Node, id: String, names: Array, font: Font) -> Dictionary:
    var bar := Panel.new()
    bar.name=id
    bar.mouse_filter=Control.MOUSE_FILTER_STOP
    parent.add_child(bar)
    bar.size=Vector2(1280,42)
    bar.add_theme_stylebox_override("panel",chrome_box(Color("#10161dec"),EDGE,0))
    var bounds := [Rect2(22,0,74,42),Rect2(100,0,270,42),Rect2(374,0,167,42),Rect2(820,0,336,42)]
    var colours := [HEADING,INK,SECONDARY,INK]
    var result := {"panel":bar}
    for i in 4:
        var label := Label.new()
        label.name=names[i]
        bar.add_child(label)
        label.position=bounds[i].position
        label.size=bounds[i].size
        label.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
        label.mouse_filter=Control.MOUSE_FILTER_IGNORE
        label.add_theme_font_override("font",font)
        label.add_theme_font_size_override("font_size",14)
        label.add_theme_color_override("font_color",colours[i])
        label.text_overrun_behavior=TextServer.OVERRUN_TRIM_ELLIPSIS
        result[["day","location","time","resources"][i]]=label
    var resource: Label=result.resources
    resource.set_anchors_preset(Control.PRESET_TOP_RIGHT)
    resource.offset_left=-460
    resource.offset_right=-124
    resource.offset_top=0
    resource.offset_bottom=42
    resource.horizontal_alignment=HORIZONTAL_ALIGNMENT_RIGHT
    return result

static func status_rail_font(rail: Dictionary, font: Font) -> void:
    for key in ["day","location","time","resources"]:
        rail[key].add_theme_font_override("font",font)

static func update_status_rail(rail: Dictionary, view: Dictionary) -> void:
    rail.day.text="Day %s"%view.day
    rail.location.text=str(view.location)
    rail.time.text="·  "+view.part if view.part!="—" else ""
    preload("res://scripts/menu_art.gd").resource_currency(rail.resources,view.coins,view.food)

# Battle values come from the actual departure snapshot, not tactical
# participation or a temporary trial kit. Combat currently does not spend
# currency or provisions; campaign state is not consulted for fixture amounts.
static func ford_resources(battle) -> Dictionary:
    var entry: Dictionary=battle.entry
    var record: Dictionary=entry.get("actors",{}).get("created",{})
    var purse: Dictionary=record.get("purse",{})
    var food:=0
    for batch in record.get("provisions",[]):
        if batch is Dictionary: food+=int(batch.get("count",0))
    return {"day":entry.get("day","—"),"location":"Wolves at the Ford","part":"—",
        "coins":[purse.get("gold",0),purse.get("silver",0),purse.get("copper",0)],"food":food}

# The same native button/identity treatment is used by Camp and the three
# Character pages. Never use a mockup, speaker art or a guessed identity.
static func party_portrait(button: Button, id: String, record: Dictionary, current: bool) -> void:
    for child in button.get_children():
        if child.name == "PartyIdentity":
            button.remove_child(child)
            child.queue_free()
    portrait_only(button,id,record,Vector2(92,94),current,false)

# One shared native tile, no decorative labels or sprite crop.
static func portrait_only(button: Button,id: String,record: Dictionary,extent: Vector2,active: bool,selected: bool) -> void:
    button.text=""
    button.custom_minimum_size=extent
    button.size=extent
    button.focus_mode=Control.FOCUS_ALL
    button.mouse_default_cursor_shape=Control.CURSOR_POINTING_HAND
    button.icon=Portraits.strip_actor(id,record)
    button.expand_icon=true
    button.icon_alignment=HORIZONTAL_ALIGNMENT_CENTER
    button.vertical_icon_alignment=VERTICAL_ALIGNMENT_CENTER
    button.set_meta("actor_id",id)
    portrait_frame(button,active,selected)

static func roster_actor_lines(roster,id: String,hero: Dictionary) -> Array:
    var record: Dictionary=roster.member(id)
    var display:=str(record.get("name",hero.get("name","")))
    if display.strip_edges().is_empty(): display="Unknown" if id=="created" else id
    var hp:=int(record.get("hp",-1))
    var maximum:=int(record.get("effective_max_hp",record.get("max_hp",0)))
    return actor_lines(display,hp,maximum)

static func actor_lines(display: String,hp: int,maximum: int) -> Array:
    return [display,"%d / %d HP"%[hp,maximum] if hp>=0 and maximum>0 else "HP unavailable",""]

static func bind_actor_tip(tip: ContextTooltip,button: Button,content: Callable,font: Font) -> void:
    button.set_meta("actor_tip_font",font)
    var lines: Array=content.call()
    button.accessibility_name=str(lines[0])
    button.accessibility_description=" · ".join(PackedStringArray(lines.slice(0,2)))
    button.tooltip_text=""
    tip.bind_target(button,content,true)

static func ford_allies(battle) -> Array:
    var result: Array=[]
    for actor in battle.units:
        if actor.team=="hero" and battle.eligible.get(actor.id,false) and actor.alive():
            result.append(actor)
    return result

static func portrait_frame(button: Button, active: bool, selected: bool) -> void:
    var frame := StyleBoxFlat.new()
    frame.bg_color = SELECTED if selected else SHELL
    frame.border_color = GOLD if active else (Color("#a4d5b5") if selected else EDGE)
    frame.set_border_width_all(3 if active else 2)
    frame.set_corner_radius_all(4)
    frame.set_content_margin_all(5)
    button.add_theme_stylebox_override("normal",frame)
    var hover := frame.duplicate() as StyleBoxFlat
    hover.border_color = Color("#fff0aa")
    hover.set_border_width_all(3)
    button.add_theme_stylebox_override("hover",hover)
    button.add_theme_stylebox_override("pressed",hover)
    button.add_theme_stylebox_override("disabled",frame)
    var focus := hover.duplicate() as StyleBoxFlat
    focus.bg_color = Color.TRANSPARENT
    button.add_theme_stylebox_override("focus",focus)

# Shared visual tokens for the Camp/Character presentation. Art, party,
# permissions and derived values stay in their original authoritative systems.
const SHELL := Color("#121c26e6")
const PANEL := Color("#141d26e8")
const RAISED := Color("#1a2530dc")
const EDGE := Color("#3d505c")
const GOLD := Color("#c6ab74")
const HEADING := Color("#e3bf78")
const INK := Color("#eee8d7")
const SECONDARY := Color("#9dacb7")
const SELECTED := Color("#2e2719e8")
const DEEP := Color("#0f171fe8")

static func chrome_box(fill: Color, edge: Color = EDGE, radius: int = 5, width: int = 1) -> StyleBoxFlat:
    var box := StyleBoxFlat.new()
    box.bg_color = fill
    box.border_color = edge
    box.set_border_width_all(width)
    box.set_corner_radius_all(radius)
    return box

static func chrome_button(button: BaseButton, selected: bool = false) -> void:
    button.add_theme_font_size_override("font_size",14)
    button.add_theme_color_override("font_color",INK)
    button.add_theme_color_override("font_disabled_color",Color("#9dacb7"))
    for s in ["normal","hover","pressed","hover_pressed","disabled","focus"]:
        var fill := RAISED
        var edge := EDGE
        if selected or s in ["pressed","hover_pressed"]:
            fill = SELECTED
            edge = GOLD
        if s == "hover": edge = GOLD
        if s == "disabled": fill = DEEP
        if s == "focus":
            fill = Color.TRANSPARENT
            edge = GOLD
        var box := chrome_box(fill,edge,4,2 if s=="focus" else 1)
        box.content_margin_left = 5
        box.content_margin_right = 5
        button.add_theme_stylebox_override(s,box)

# A single non-intercepting target-anchored tooltip per visible chrome surface.
# Timing and placement are independent of game time. Known native explanations
# are retained as metadata for accessibility/tests, never as a second popup.
class ContextTooltip extends PanelContainer:
    # Choose a bounded, non-intercepting position. Rectangles are in the shared
    # logical surface coordinates, not physical pixel or filename assumptions.
    # Hard obstacles are real controls/hotspots; readable passive text is scored
    # so that a nearby empty area wins over obscuring information.
    # Preserve the original centre/soft-text ranking within the preferred
    # tooltip gap. A new obstacle can block the favoured vertical placement:
    # a safe adjacent side is then better than a remote, centre-ranked slot.
    # Untargeted notices keep their original ranking (default unrestricted).
    const CAMP_TOOLTIP_GAP := 22.0
    static func clear_placement(anchor: Rect2, extent: Vector2, surface: Vector2, hard: Array[Rect2], soft: Array[Rect2], pointer: Vector2, preferred_gap: float = INF) -> Vector2:
        var frame:=Rect2(Vector2(8,8),surface-Vector2(16,16))
        if extent.x>frame.size.x or extent.y>frame.size.y: return Vector2(-1,-1)
        var candidates: Array[Vector2]=[]
        for x in [anchor.position.x,anchor.get_center().x-extent.x*0.5,anchor.end.x-extent.x]:
            candidates.append(Vector2(x,anchor.position.y-extent.y-8))
            candidates.append(Vector2(x,anchor.end.y+8))
        for y in [anchor.position.y,anchor.get_center().y-extent.y*0.5,anchor.end.y-extent.y]:
            candidates.append(Vector2(anchor.end.x+8,y))
            candidates.append(Vector2(anchor.position.x-extent.x-8,y))
        # Search the remaining actual surface for free space (includes the footer
        # and panel gaps). Explicit far edges avoid a grid-only narrow-edge miss.
        var xs: Array[float]=[frame.position.x,frame.end.x-extent.x]
        var ys: Array[float]=[frame.position.y,frame.end.y-extent.y]
        for x in range(8,int(frame.end.x-extent.x)+1,32): xs.append(float(x))
        for y in range(8,int(frame.end.y-extent.y)+1,24): ys.append(float(y))
        for y in ys:
            for x in xs: candidates.append(Vector2(x,y))
        var best:=Vector2(-1,-1)
        var score:=INF
        var best_adjacent:=Vector2(-1,-1)
        var adjacent_score:=INF
        for point in candidates:
            var at:=point.clamp(frame.position,frame.end-extent)
            var rect:=Rect2(at,extent)
            if rect.intersects(anchor.grow(2)) or rect.grow(3).has_point(pointer): continue
            var blocked:=false
            for obstacle in hard:
                if rect.intersects(obstacle.grow(2)):
                    blocked=true
                    break
            if blocked: continue
            var cost:=rect.get_center().distance_to(anchor.get_center())
            for info in soft:
                if rect.intersects(info):
                    cost+=4.0*rect.intersection(info).get_area()
            if cost<score:
                score=cost
                best=at
            if preferred_gap!=INF and cost<adjacent_score and edge_gap(anchor,rect)<=preferred_gap:
                adjacent_score=cost
                best_adjacent=at
        return best_adjacent if best_adjacent.x>=0 else best

    # Character-sheet corrections: bounded local search in logical space. The
    # separate Camp tooltip/notice placement above does not use this policy.
    static func edge_gap(a: Rect2, b: Rect2) -> float:
        var dx:=maxf(0.0,maxf(a.position.x-b.end.x,b.position.x-a.end.x))
        var dy:=maxf(0.0,maxf(a.position.y-b.end.y,b.position.y-a.end.y))
        return Vector2(dx,dy).length()

    static func near_placement(anchor: Rect2, extent: Vector2, surface: Vector2, hard: Array[Rect2], soft: Array[Rect2], pointer: Vector2) -> Dictionary:
        var frame:=Rect2(Vector2(12,12),surface-Vector2(24,24))
        if extent.x>frame.size.x or extent.y>frame.size.y: return {}
        var lo:=Vector2(maxf(frame.position.x,anchor.position.x-extent.x-120),maxf(frame.position.y,anchor.position.y-extent.y-120))
        var hi:=Vector2(minf(frame.end.x-extent.x,anchor.end.x+120),minf(frame.end.y-extent.y,anchor.end.y+120))
        if hi.x<lo.x or hi.y<lo.y: return {}
        var xs: Array[float]=[lo.x,hi.x,anchor.position.x,anchor.end.x-extent.x,anchor.get_center().x-extent.x*0.5,anchor.position.x-extent.x-8,anchor.end.x+8]
        var ys: Array[float]=[lo.y,hi.y,anchor.position.y,anchor.end.y-extent.y,anchor.get_center().y-extent.y*0.5,anchor.position.y-extent.y-8,anchor.end.y+8]
        for x in range(ceili(lo.x),floori(hi.x)+1,6): xs.append(float(x))
        for y in range(ceili(lo.y),floori(hi.y)+1,6): ys.append(float(y))
        # Exact obstacle edges are necessary for narrow slots missed by a grid.
        var local_hard:Array[Rect2]=[]
        var region:=Rect2(lo,hi-lo+extent)
        for obstacle in hard:
            if not region.intersects(obstacle.grow(3)): continue
            local_hard.append(obstacle.grow(2))
            xs.append(obstacle.end.x+2)
            xs.append(obstacle.position.x-extent.x-2)
            ys.append(obstacle.end.y+2)
            ys.append(obstacle.position.y-extent.y-2)
        var unique_x:Dictionary={}
        var unique_y:Dictionary={}
        for x in xs: unique_x[clampf(x,lo.x,hi.x)]=true
        for y in ys: unique_y[clampf(y,lo.y,hi.y)]=true
        var best:Dictionary={}
        var best_score:=INF
        for y in unique_y:
            for x in unique_x:
                var rect:=Rect2(Vector2(x,y),extent)
                var gap:=edge_gap(anchor,rect)
                if gap>120.0 or gap<2.0 or rect.grow(3).has_point(pointer): continue
                # Keep ordinary positions close, with a small breathing space.
                var score:=gap+maxf(0,8-gap)*2.0+(1000.0 if gap>32 else 0.0)
                if score>=best_score: continue
                var blocked:=false
                for obstacle in local_hard:
                    if rect.intersects(obstacle):
                        blocked=true
                        break
                if blocked: continue
                var overlap:=0.0
                for info in soft:
                    if rect.intersects(info): overlap+=rect.intersection(info).get_area()
                score+=minf(overlap/120.0,18.0)
                # Do not trade a close clear position for a distant empty corner.
                if score<best_score:
                    best_score=score
                    best={"position":rect.position,"gap":gap,"score":score,"soft_overlap":overlap}
        return best

    const DELAY_MS := 250
    var target: Control
    var provider: Callable
    var armed_at := 0
    var title_line: Label
    var action_line: Label
    var reason_line: Label
    var from_mouse := false
    var rendered_lines: Array = []
    var last_geometry: Array = []
    var protected_controls: Array[Control] = []
    var restrict_near := false
    var placement_failure := ""
    var placement_gap := -1.0
    var placement_details: Dictionary = {}
    var failed_pointer:=Vector2(INF,INF)
    # Only the detached dialogue/trade inspection surface opts in. A normal
    # Camp or battlefield sheet still suppresses tooltips on application pause.
    var allow_inspection_pause := false

    func _ready() -> void:
        name = "ContextTooltip"
        z_index = 1000
        mouse_filter = Control.MOUSE_FILTER_IGNORE
        process_mode = Node.PROCESS_MODE_ALWAYS
        var box := StyleBoxFlat.new()
        box.bg_color = Color("#101821f7")
        box.border_color = GOLD
        box.set_border_width_all(1)
        box.set_corner_radius_all(5)
        box.set_content_margin_all(9)
        add_theme_stylebox_override("panel",box)
        var stack := VBoxContainer.new()
        stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
        stack.add_theme_constant_override("separation",2)
        add_child(stack)
        title_line = _line(stack,15,HEADING,true)
        action_line = _line(stack,12,INK,false)
        reason_line = _line(stack,11,SECONDARY,false)
        hide()

    func _line(parent: Control, points: int, color: Color, serif: bool) -> Label:
        var l := Label.new()
        l.custom_minimum_size.x = 220
        l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
        l.mouse_filter = Control.MOUSE_FILTER_IGNORE
        l.add_theme_font_size_override("font_size",points)
        l.add_theme_color_override("font_color",color)
        if serif:
            l.add_theme_font_override("font",preload("res://assets/fonts/LiberationSerif-Bold.ttf"))
        parent.add_child(l)
        return l

    func bind_target(control: Control, content: Callable, pointer_only: bool = false) -> void:
        # A persistent Back button can be transferred to a freshly built
        # sheet. Bind ownership, not a permanent boolean on the target.
        var owner_id := int(control.get_meta("context_tip_bound",0))
        if owner_id == get_instance_id(): return
        if owner_id != 0 and is_instance_id_valid(owner_id):
            var old_owner := instance_from_id(owner_id)
            if old_owner is ContextTooltip: old_owner.unbind_target(control)
        control.set_meta("context_tip_bound",get_instance_id())
        if not control.tooltip_text.is_empty():
            control.set_meta("context_explanation",control.tooltip_text)
            control.tooltip_text = ""
        control.mouse_entered.connect(arm.bind(control,content,true))
        if not pointer_only:
            control.focus_entered.connect(arm.bind(control,content,false))
        control.mouse_exited.connect(cancel_for.bind(control))
        if not pointer_only:
            control.focus_exited.connect(cancel_for.bind(control))
        control.tree_exiting.connect(cancel_for.bind(control))
        control.visibility_changed.connect(_visibility_changed_for.bind(control))

    func _visibility_changed_for(control: Control) -> void:
        if not control.is_visible_in_tree(): cancel_for(control)

    func unbind_target(control: Control) -> void:
        cancel_for(control)
        # Disconnect only callbacks belonging to this tooltip, not any
        # pre-existing control actions or unrelated signal connections.
        for event_name in ["mouse_entered","focus_entered","mouse_exited","focus_exited","tree_exiting","visibility_changed"]:
            for connection in control.get_signal_connection_list(event_name):
                var callback: Callable = connection.callable
                if callback.get_object_id()==get_instance_id():
                    control.disconnect(event_name,callback)
        if int(control.get_meta("context_tip_bound",0))==get_instance_id():
            control.remove_meta("context_tip_bound")

    func bind_native(control: Control, caption: String) -> void:
        if control.tooltip_text.is_empty(): return
        var content := control.tooltip_text
        var detail := "" if content==caption else content
        var reason := ""
        if content.begins_with(caption+" · "):
            detail=content.trim_prefix(caption+" · ")
            if " · " in detail:
                reason=detail.get_slice(" · ",1)
                detail=detail.get_slice(" · ",0)
        bind_target(control,func(): return [caption,detail,reason])

    func arm(control: Control, content: Callable, mouse: bool) -> void:
        if not is_instance_valid(control) or not control.is_visible_in_tree() or (get_tree().paused and not allow_inspection_pause):
            return
        if target == control and from_mouse == mouse: return
        cancel()
        target = control
        provider = content
        armed_at = Time.get_ticks_msec()
        from_mouse = mouse

    func cancel_for(control: Control) -> void:
        if target == control: cancel()

    func cancel() -> void:
        target = null
        provider = Callable()
        rendered_lines = []
        last_geometry = []
        placement_failure = ""
        placement_gap = -1.0
        placement_details = {}
        hide()

    func _input(event: InputEvent) -> void:
        if target != null and event.is_pressed() and (event is InputEventMouseButton or event.is_action_pressed("ui_cancel") or event.is_action_pressed("ui_accept") or event is InputEventKey and event.keycode==KEY_F2):
            cancel()

    func _process(_delta: float) -> void:
        if not is_instance_valid(target):
            if visible: cancel()
            return
        if (get_tree().paused and not allow_inspection_pause) or not target.is_visible_in_tree() or not get_parent().is_visible_in_tree():
            cancel()
            return
        if Time.get_ticks_msec() - armed_at < DELAY_MS: return
        if not provider.is_valid(): cancel(); return
        var lines: Array = provider.call()
        if lines.size()!=3: cancel(); return
        if rendered_lines!=lines:
            var common_font: Font=target.get_meta("actor_tip_font") if target.has_meta("actor_tip_font") else null
            for label in [title_line,action_line,reason_line]:
                if common_font!=null: label.add_theme_font_override("font",common_font)
                else: label.remove_theme_font_override("font")
            if common_font==null:
                title_line.add_theme_font_override("font",preload("res://assets/fonts/LiberationSerif-Bold.ttf"))
            rendered_lines = lines
            last_geometry = []
            for idx in 3:
                var label: Label = [title_line,action_line,reason_line][idx]
                label.text = str(lines[idx])
                label.visible = not label.text.is_empty()
            reset_size()
            size = get_combined_minimum_size()
        # Reposition for changed responsive size or moving actors. Never draw
        # over the active target, pointer, or designated essential controls.
        if _place_clear(): show()
        else: hide()

    func _surface_rect(c: Control, transform: Transform2D) -> Rect2:
        var rr:=c.get_global_rect()
        # Scroll clipping: hidden/offscreen controls are not visible obstacles.
        var parent:=c.get_parent()
        while parent is Control:
            if parent.clip_contents: rr=rr.intersection(parent.get_global_rect())
            parent=parent.get_parent()
        var a:=transform*rr.position
        return Rect2(a,transform*rr.end-a)

    func _obstacles(node: Node, transform: Transform2D, hard: Array[Rect2], soft: Array[Rect2]) -> void:
        if node==self: return
        if node is Control:
            if not node.is_visible_in_tree(): return
            if node!=target:
                var rect:=_surface_rect(node,transform)
                if rect.has_area():
                    if node is BaseButton or int(node.get_meta("context_tip_bound",0))==get_instance_id():
                        hard.append(rect)
                    elif restrict_near and (node is ProgressBar or node is TextureRect and node.name in ["Portrait","Icon","PartyPortrait"]):
                        hard.append(rect)
                    elif node is Label and not node.text.is_empty():
                        if not restrict_near:
                            soft.append(rect)
                        elif node.has_meta("tooltip_soft_static"):
                            soft.append(rect)
                        else:
                            # Non-explained text still carries actual state. Protect
                            # its occupied line band rather than empty label space.
                            var occupied:=rect
                            var height:=minf(rect.size.y,float(node.get_line_height()*node.get_visible_line_count()+maxi(0,node.get_visible_line_count()-1)*node.get_theme_constant("line_spacing")))
                            if node.vertical_alignment==VERTICAL_ALIGNMENT_CENTER: occupied.position.y+=(rect.size.y-height)*0.5
                            elif node.vertical_alignment==VERTICAL_ALIGNMENT_BOTTOM: occupied.position.y+=rect.size.y-height
                            occupied.size.y=height
                            # An unbound label may span a complete panel while
                            # its actual text occupies only a short line.
                            # Wrapped lines keep the conservative allocated width.
                            var lines:PackedStringArray=node.text.split("\n")
                            if node.get_line_count()<=lines.size():
                                var font:Font=node.get_theme_font("font")
                                var points:int=node.get_theme_font_size("font_size")
                                var width:=0.0
                                for line in lines:
                                    width=maxf(width,font.get_string_size(line,HORIZONTAL_ALIGNMENT_LEFT,-1,points).x)
                                width=minf(rect.size.x,width+2)
                                if node.horizontal_alignment==HORIZONTAL_ALIGNMENT_CENTER: occupied.position.x+=(rect.size.x-width)*0.5
                                elif node.horizontal_alignment==HORIZONTAL_ALIGNMENT_RIGHT: occupied.position.x+=rect.size.x-width
                                occupied.size.x=width
                            if occupied.has_area(): hard.append(occupied)
        for child in node.get_children(): _obstacles(child,transform,hard,soft)

    func _place_clear() -> bool:
        var surface:=get_parent() as Control
        var transform:=surface.get_global_transform().affine_inverse()
        var bounds:=_surface_rect(target,transform)
        var pointer:=surface.get_local_mouse_position()
        if not bounds.has_area(): return false
        var hard: Array[Rect2]=[]
        var soft: Array[Rect2]=[]
        _obstacles(surface,transform,hard,soft)
        for c in protected_controls:
            if is_instance_valid(c) and c.is_visible_in_tree():
                hard.append(_surface_rect(c,transform))
        if restrict_near: return _place_near(bounds,surface.size,hard,soft,pointer)
        var geometry: Array=[bounds,surface.size,size,hard,soft]
        # Avoid rescoring a fixed layout every frame. Moving actors, resize,
        # newly visible controls, or pointer entering the tip invalidate it.
        if not visible and geometry==last_geometry and not placement_failure.is_empty() and failed_pointer==pointer: return false
        if visible and geometry==last_geometry and not Rect2(position,size).grow(3).has_point(pointer):
            return true
        last_geometry=geometry
        var at:=clear_placement(bounds,size,surface.size,hard,soft,pointer,CAMP_TOOLTIP_GAP)
        if at.x<0: return false
        position=at
        return true

    func _measure_width(width: float, inline_layout:=false) -> Vector2:
        var stack:=title_line.get_parent() as VBoxContainer
        # Reflow at the exact trial width. Label minimum heights depend on the
        # actual assigned width; measure after changing the width, not before.
        # Two pixels less padding (seven, rather than nine) creates a safe
        # compact shell without shrinking any text or action hit rectangles.
        var box:=get_theme_stylebox("panel") as StyleBoxFlat
        box.set_content_margin_all(7)
        var height:=14.0
        var shown:=0
        for idx in 3:
            var label:Label=[title_line,action_line,reason_line][idx]
            # Wide, short fallback keeps all actual text; explicit line breaks
            # become separators only for this alternative layout.
            var content:=str(rendered_lines[idx])
            label.text=content.replace("\n"," · ") if width>=280 else content
            label.visible=not content.is_empty()
            if inline_layout:
                if idx==0: label.text=str(rendered_lines[0])+" · "+str(rendered_lines[1])
                elif idx==1: label.visible=false
            label.custom_minimum_size.x=width
            label.size.x=width
            if label.visible:
                shown+=1
                height+=maxf(label.get_minimum_size().y,float(label.get_line_count()*label.get_line_height()+maxi(0,label.get_line_count()-1)*label.get_theme_constant("line_spacing")))
        height+=float(maxi(0,shown-1)*stack.get_theme_constant("separation"))
        reset_size()
        size=Vector2(width+14,height)
        return Vector2(width+14,height)

    func _place_near(bounds: Rect2, surface: Vector2, hard: Array[Rect2], soft: Array[Rect2], pointer: Vector2) -> bool:
        var geometry: Array=[bounds,surface,hard,soft,rendered_lines]
        if not visible and geometry==last_geometry and not placement_failure.is_empty() and failed_pointer==pointer: return false
        if visible and geometry==last_geometry and not Rect2(position,size).grow(3).has_point(pointer) and placement_gap>=0:
            var actual:=Rect2(position,size)
            var safe:=Rect2(Vector2(12,12),surface-Vector2(24,24)).encloses(actual) and edge_gap(bounds,actual)<=120 and not actual.intersects(bounds.grow(2))
            for obstacle in hard:
                if actual.intersects(obstacle.grow(2)): safe=false;break
            if safe: return true
        last_geometry=geometry
        var best:Dictionary={}
        var best_width:=220.0
        var best_inline:=false
        var width_options: Array[float]=[220.0,178.0,142.0,132.0,124.0,116.0,106.0,282.0,342.0,402.0,502.0,582.0]
        var trials:Dictionary={}
        for width in width_options:
            var extent:=_measure_width(width)
            var result:=near_placement(bounds,extent,surface,hard,soft,pointer)
            trials[str(width)]={"extent":extent,"gap":result.get("gap",-1.0)}
            if not result.is_empty() and (best.is_empty() or result.score+absf(220-width)*0.035<best.score):
                best=result.duplicate()
                best.score+=absf(220-width)*0.035
                best_width=width
            if not best.is_empty() and best.gap>=8 and best.gap<=16 and best.soft_overlap==0: break
        # For two short lines, a single full-text row can fit a narrow vertical
        # gap between hard controls. No words are removed or font reduced.
        if (best.is_empty() or best.gap>32) and not str(rendered_lines[1]).is_empty() and str(rendered_lines[2]).is_empty() and not str(rendered_lines[0]).contains("\n") and not str(rendered_lines[1]).contains("\n"):
            for width in [178.0,220.0,282.0,342.0,402.0,502.0,582.0]:
                var extent:=_measure_width(width,true)
                var result:=near_placement(bounds,extent,surface,hard,soft,pointer)
                trials["inline-"+str(width)]={"extent":extent,"gap":result.get("gap",-1.0)}
                if not result.is_empty() and (best.is_empty() or result.score+absf(220-width)*0.035+4.0<best.score):
                    best=result.duplicate()
                    best.score+=absf(220-width)*0.035+4.0
                    best_width=width
                    best_inline=true
                if not best.is_empty() and best.gap>=8 and best.gap<=16 and best.soft_overlap==0:break
        if best.is_empty():
            placement_gap=-1.0
            failed_pointer=pointer
            placement_failure="No readable clear position within 120 logical pixels for "+str(target.name)
            placement_details={"target":str(target.name),"anchor":bounds,"sizes":width_options,"trials":trials}
            return false
        var extent:=_measure_width(best_width,best_inline)
        # Re-evaluate final measured extent, not a guessed width/height.
        var final:=near_placement(bounds,extent,surface,hard,soft,pointer)
        if final.is_empty():
            for width in width_options:
                extent=_measure_width(width)
                final=near_placement(bounds,extent,surface,hard,soft,pointer)
                if not final.is_empty():
                    best_width=width
                    best_inline=false
                    break
        if final.is_empty():
            failed_pointer=pointer
            placement_failure="Final measured extent does not fit within 120 logical pixels for "+str(target.name)
            placement_gap=-1.0
            return false
        position=final.position
        placement_gap=final.gap
        placement_failure=""
        placement_details=final
        placement_details["width"]=best_width
        placement_details["inline"]=best_inline
        placement_details["extent"]=extent
        placement_details["trials"]=trials
        placement_details["reason"]="No safe ordinary <=32px position in measured alternatives; nearest least-harm bounded fallback" if final.gap>32.0 else "ordinary near placement"
        return true

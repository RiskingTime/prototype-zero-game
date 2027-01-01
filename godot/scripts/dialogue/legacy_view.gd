extends "res://scripts/dialogue/dialogue.gd"
# Presentation-only adapter. The caller retains its authoritative cue, choices,
# dice, decisions and audio. No second conversation engine.
var _last_line := ""
var _serial := 0
var _plate_kind := ""
var _phase := 0.0

# Approved source plate; original pixels retained, only subtle local viewport distortion.
func set_context(kind: String) -> void:
    if kind == _plate_kind: return
    _plate_kind = kind
    _background.material = null
    for child in _background.get_children():
        _background.remove_child(child)
        child.queue_free()
    _background.texture = null
    if kind == "hearth":
        _background.texture = Ornate.private_plate("")
    elif kind == "camp":
        _background.texture = Ornate.private_plate("")
    elif kind == "stream":
        _background.texture = Ornate.private_plate("")
        var shader := Shader.new()
        shader.code = """
shader_type canvas_item;
uniform float phase = 0.0;
float region(vec2 p, vec2 lo, vec2 hi) {
    vec2 mask = smoothstep(lo,lo+vec2(20.0),p)*(1.0-smoothstep(hi-vec2(20.0),hi,p));
    return mask.x*mask.y;
}
void fragment() {
    vec2 p = UV*vec2(1280.0,800.0);
    float water = max(region(p,vec2(350.,255.),vec2(650.,380.)),region(p,vec2(240.,396.),vec2(840.,740.)));
    float mist = region(p,vec2(440.,20.),vec2(660.,250.));
    float leaves = region(p,vec2(220.,20.),vec2(430.,240.));
    vec2 d = vec2(water*sin(p.y*0.18-phase*2.1)*1.1+mist*sin(p.y*0.018+phase*0.45)*0.8+leaves*sin(p.y*0.04+phase*1.4)*0.9,water*sin(p.x*0.09-phase*1.6)*0.6);
    COLOR = texture(TEXTURE,UV+d/vec2(1280.,800.));
}
"""
        var mat := ShaderMaterial.new()
        mat.shader = shader
        _background.material = mat
    _place_background()

func _place_background() -> void:
    if _background == null or _background.texture == null or _stage == null: return
    if _plate_kind not in ["hearth","stream"]:
        super._place_background()
        return
    var area := _stage.size
    var art := _background.texture.get_size()
    if area.x <= 0.0 or area.y <= 0.0: return
    var factor := maxf(area.x/art.x, area.y/(art.y-190.0 if _plate_kind=="stream" else art.y))
    _background.size = art*factor
    _background.position = Vector2((area.x-_background.size.x)*0.5, -190.0*factor if _plate_kind=="stream" else 0.0)


func _ready() -> void:
    name="GS04Dialogue"
    add_child(speech)
    _build()
    _set_mode("menu")

func _process(delta: float) -> void:
    if _background != null and _background.material is ShaderMaterial:
        _phase += delta
        _background.material.set_shader_parameter("phase", _phase)
    if absf(Input.get_joy_axis(0,JOY_AXIS_RIGHT_Y))>0.36:
        _history.scroll_vertical+=roundi(delta*510.0*Input.get_joy_axis(0,JOY_AXIS_RIGHT_Y))

func _input(_event: InputEvent) -> void:
    pass

func _unhandled_input(_event: InputEvent) -> void:
    pass

func setup(speakers: Array) -> void:
    var row: HBoxContainer = _stage.get_node("Figures")
    var cast := {}
    _card_size = minf(FIGURE_WIDTH, floorf((1224.0-18.0*speakers.size())/maxi(1,speakers.size())))
    for speaker in speakers:
        var actor: String = "Alden" if speaker=="Brother Alden" else speaker
        var art: Texture2D
        if speaker=="You":
            var hero := GameState.character
            art=Portraits.texture(str(hero.get("ancestry","")),str(hero.get("gender","")),int(hero.get("hair_slot",0)))
        else:
            art=Portraits.actor(actor)
        if art==null: art=Portraits.placeholder()
        _add_figure(row,actor,speaker,art,speaker != "You" and Portraits.dialogue_flip(actor))
        _figure_of[speaker]=actor
        cast[speaker]={"nameplate":speaker}
        if speaker=="You":
            var gap:=Control.new()
            gap.size_flags_horizontal=SIZE_EXPAND_FILL
            row.add_child(gap)
    _doc={"cast":cast,"lines":{},"scene":"legacy"}
    _highlight("")

func present(speaker: String, line: String) -> void:
    var key:=speaker+"\n"+line
    if _last_line==key: return
    _last_line=key
    _serial+=1
    var id:=str(_serial)
    if not _doc.cast.has(speaker):
        _doc.cast[speaker]={"nameplate":speaker}
    _doc.lines[id]={"speaker":speaker,"text":line,"presentation":"narration" if speaker in ["Narrator","Narration"] else "speech"}
    _add_row({"line":id})
    _highlight(speaker)
    _to_latest()

func responses() -> VBoxContainer:
    return _menu

func style_choices(container: Node) -> void:
    for child in container.get_children():
        if child is Button:
            child.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
            _style_button(child,Color("#151e2d"),BRASS,Color("#eed5a7"),Color("#fff1cc"))

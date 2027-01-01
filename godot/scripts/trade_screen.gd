extends PanelContainer

signal finished

const State = preload("res://scripts/game_state.gd")
const Gear = preload("res://scripts/party_inventory.gd")
const Art = preload("res://scripts/menu_art.gd")
const Style = preload("res://scripts/menu_theme.gd")
const Ornate = preload("res://scripts/ornate.gd")
const PORTRAITS := {
    "Bera":preload("res://neutral.tres"),
    "Daro":preload("res://neutral.tres"),
}

var _navigation
var _page: VBoxContainer
var trader: String
var carrier := "created"
const Payment = preload("res://scripts/physical_payment.gd")
var _treasury: Label
var _packing
var _token := ""
var _owner_menu: MenuButton
var _portrait_box: HBoxContainer
var _weight: Label
var buy := {}
var sell := {}
var lists := {}
var filters := {}
var balances := {}
var lines: VBoxContainer
var totals: Label
var status: Label
var confirm: Button
var _gift_id := ""
var clear: Button
var back: Button


static func portrait(parent: Control, id: String) -> void:
    var texture: Texture2D = Art.Portraits.for_record(State.character) if id == "" else (Art.Portraits.actor(id) if id in ["Bera","Daro"] else null)
    if texture:
        var view := Art.picture(parent, texture, Vector2(68, 68))
        view.flip_h = id != ""
    else:
        var badge := Style.label(parent, "?" if id == "" else id.left(1), 32, Ornate.GOLD)
        badge.custom_minimum_size = Vector2(68, 68)
        badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _button(parent: Control, caption: String, action: Callable) -> Button:
    var button := Button.new()
    button.text = caption
    button.pressed.connect(action)
    parent.add_child(button)
    return button


func _column(parent: Control, weight: float) -> VBoxContainer:
    var frame := PanelContainer.new()
    var panel:=StyleBoxFlat.new()
    panel.bg_color=Color("#16212a")
    panel.border_color=Ornate.BRONZE
    panel.set_border_width_all(1)
    panel.set_content_margin_all(12)
    frame.add_theme_stylebox_override("panel",panel)
    frame.size_flags_horizontal = SIZE_EXPAND_FILL
    frame.size_flags_stretch_ratio = weight
    parent.add_child(frame)
    var column := VBoxContainer.new()
    column.add_theme_constant_override("separation", 10)
    frame.add_child(column)
    return column


func _list(parent: Control) -> VBoxContainer:
    var scroll := ScrollContainer.new()
    scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
    scroll.size_flags_vertical = SIZE_EXPAND_FILL
    scroll.follow_focus = true
    parent.add_child(scroll)
    var box := VBoxContainer.new()
    box.size_flags_horizontal = SIZE_EXPAND_FILL
    scroll.add_child(box)
    return box


func _bags() -> Dictionary:
    if _packing != State.packing or not _packing.present(carrier):
        return {}
    return State.roster.inventory_for(carrier).bags


func select_carrier(id: String) -> bool:
    if _packing != State.packing or not _packing.select_owner(id):
        return false
    carrier = id
    _gift_id = ""
    buy.clear()
    sell.clear()
    _token = ""
    _empty(_portrait_box)
    if id == "created":
        portrait(_portrait_box, "")
    _refresh()
    _owner_menu.grab_focus()
    return true


func mount_navigation(menu, location: String) -> void:
    if is_instance_valid(_navigation): return
    _navigation=preload("res://scripts/dialogue_navigation.gd").new()
    add_child(_navigation)
    _navigation.setup(menu,location)
    _navigation.mount_context_exit(back)
    var top=Control.new()
    top.custom_minimum_size.y=_navigation.TOP
    _page.add_child(top)
    _page.move_child(top,0)
    var bottom=Control.new()
    bottom.custom_minimum_size.y=_navigation.BOTTOM
    _page.add_child(bottom)
    # Reparenting a focused Control clears its viewport focus. Restore focus
    # only after the existing exit has reached the shared navigation layer.
    back.grab_focus()

func configure(id: String, owner := "created") -> void:
    _packing = State.packing
    carrier = owner
    _packing.select_owner(owner)
    trader = id
    set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
    var chrome:=StyleBoxFlat.new()
    chrome.bg_color=Color("#101923")
    chrome.border_color=Ornate.BRONZE
    chrome.set_border_width_all(1)
    chrome.set_content_margin_all(16)
    add_theme_stylebox_override("panel",chrome)
    var page := VBoxContainer.new()
    _page=page
    add_child(page)
    var header := HBoxContainer.new()
    page.add_child(header)
    Ornate.label(header, "Merchant Trading · "+trader, Ornate.DISPLAY_FONT, 36, Ornate.GOLD).size_flags_horizontal = SIZE_EXPAND_FILL
    _weight = Style.label(header, "", 15, Ornate.GOLD)
    _owner_menu = MenuButton.new()
    _owner_menu.focus_mode = Control.FOCUS_ALL
    _owner_menu.name = "TradeOwner"
    _owner_menu.clip_text = true
    _owner_menu.custom_minimum_size.x = 150
    _owner_menu.flat = false
    var owners := PackedStringArray()
    for member_id in _packing.CARRIERS:
        if _packing.present(member_id):
            owners.append(member_id)
            _owner_menu.get_popup().add_item(_packing.display_name(member_id))
    _owner_menu.get_popup().index_pressed.connect(func(i: int): select_carrier(owners[i]))
    header.add_child(_owner_menu)
    Style.label(header, State.build_label_text() + "    ", 13, Style.MUTED)
    back = _button(header, "Back to dialogue", leave)
    var menu_space:=Control.new()
    menu_space.custom_minimum_size.x=95
    header.add_child(menu_space)
    _treasury = Style.label(page, "", 14, Style.MUTED)
    var row := HBoxContainer.new()
    row.size_flags_vertical = SIZE_EXPAND_FILL
    page.add_child(row)
    _inventory(row, false)
    var middle := _column(row, 0.78)
    Ornate.label(middle, "Exchange", Ornate.DISPLAY_FONT, 28, Ornate.GOLD)
    lines = _list(middle)
    middle.add_child(HSeparator.new())
    totals = Style.label(middle, "", 17, Ornate.GOLD)
    status = Style.label(middle, "", 15)
    status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
    status.custom_minimum_size.y = 48
    confirm = _button(middle, "Confirm trade", _commit)
    clear = _button(middle, "Clear selection", _reset)
    _inventory(row, true)
    Style.label(page, "Select an item to add one. Use − to remove one. Equipped items stay with the party.", 14, Style.MUTED)
    _refresh()
    back.grab_focus()


func _inventory(row: Control, buying: bool) -> void:
    var column := _column(row, 1)
    var header := HBoxContainer.new()
    column.add_child(header)
    if not buying:
        _portrait_box = HBoxContainer.new()
        header.add_child(_portrait_box)
        if carrier == "created":
            portrait(_portrait_box, "")
    var info := VBoxContainer.new()
    info.size_flags_horizontal = SIZE_EXPAND_FILL
    header.add_child(info)
    Ornate.label(info, trader if buying else "Your inventory", Ornate.DISPLAY_FONT, 26, Ornate.CREAM)
    balances[buying] = Style.label(info, "", 17, Ornate.GOLD)
    if buying:
        portrait(header, trader)
    var bar := HBoxContainer.new()
    column.add_child(bar)
    var filter := OptionButton.new()
    filter.size_flags_horizontal = SIZE_EXPAND_FILL
    for category in ["All", "Weapons", "Armor", "Accessories", "Consumables"]:
        filter.add_item(category)
    bar.add_child(filter)
    filters[buying] = filter
    filter.item_selected.connect(func(_index): _populate(buying))
    Style.label(bar, "Price each" if buying else "Offer each", 14, Style.MUTED)
    lists[buying] = _list(column)


func _empty(box: Container) -> void:
    for child in box.get_children():
        box.remove_child(child)
        child.queue_free()


func _populate(buying: bool) -> void:
    var box: VBoxContainer = lists[buying]
    _empty(box)
    var person: Dictionary = State.market.traders[trader]
    var source: Dictionary = person.stock if buying else _bags()
    var filter: OptionButton = filters[buying]
    var ids := source.keys()
    ids.sort()
    for item in ids:
        if source[item] < 1 or not Gear.ITEMS.data.has(item):
            continue
        var data: Dictionary = Gear.ITEMS.data[item]
        if filter.selected > 0 and data.category != filter.text.to_lower():
            continue
        var price: int = _packing.unit_price_cp(trader,item,buying) if State.market.price(trader,item,buying) else 0
        if buying and not price:
            continue
        var row := HBoxContainer.new()
        box.add_child(row)
        var button := _button(row, "%s ×%d" % [data.name, source[item]], _adjust.bind(buying, item, 1))
        button.name = ("Buy_" if buying else "Sell_") + item
        button.alignment = HORIZONTAL_ALIGNMENT_LEFT
        button.size_flags_horizontal = SIZE_EXPAND_FILL
        button.clip_text = true
        button.tooltip_text = data.name
        if item != "moonAmulet":
            Art.item_button(button, item)
        button.disabled = price == 0 or not _packing.permitted(carrier)
        var amount := Style.label(row, _price(price) if price else "No offer", 15, Ornate.GOLD if price else Style.MUTED)
        amount.custom_minimum_size.x = 82
        amount.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
    if not box.get_child_count():
        Style.label(box, "No items in this category.", 15, Style.MUTED)


func _refresh() -> void:
    _owner_menu.text = _packing.display_name(carrier) + "  ▾"
    _weight.text = _packing.load_text(carrier)
    var treasury_counts := Payment.counts(_packing.treasury())
    Art.currency_label(_treasury, "G gold  ·  S silver  ·  C copper        Present carriers: %s    ·    Only the selected purse pays." % Payment.describe(treasury_counts), ["%d G"%treasury_counts[0], "%d S"%treasury_counts[1], "%d C"%treasury_counts[2]] if Payment.valid(treasury_counts) else [], 20)
    for side in [false,true]:
        var wallet: Dictionary = State.market.traders[trader] if side else _packing.coins(carrier)
        var counts := Payment.counts(wallet)
        var caption := Payment.describe(counts)
        var tokens: Array = ["%d G"%counts[0], "%d S"%counts[1], "%d C"%counts[2]] if Payment.valid(counts) else []
        if Payment.valid(counts) and wallet.silver == 0 and wallet.copper == 0:
            caption = "%d gold" % wallet.gold
            tokens = [caption]
        Art.currency_label(balances[side], caption, tokens, 20)
    _populate(false)
    _populate(true)
    _summary()


func _adjust(buying: bool, item: String, delta: int) -> void:
    var cart := buy if buying else sell
    var opposite := sell if buying else buy
    var source: Dictionary = State.market.traders[trader].stock if buying else _bags()
    var count: int = cart.get(item, 0) + delta
    if opposite.has(item):
        status.text = "Remove this item from the other side first."
        return
    if count > source.get(item, 0):
        status.text = "All available copies selected."
        return
    if count <= 0:
        cart.erase(item)
    else:
        cart[item] = count
    _summary()
    if delta < 0:
        var button := lists[buying].find_child(("Buy_" if buying else "Sell_") + item, true, false) as Button
        if button and not button.disabled:
            button.grab_focus()
        else:
            back.grab_focus()


func _summary() -> void:
    _empty(lines)
    for buying in [false, true]:
        var cart := buy if buying else sell
        Style.label(lines, "You buy" if buying else "You sell", 17, Ornate.GOLD)
        if cart.is_empty():
            Style.label(lines, "Nothing selected", 14, Style.MUTED)
        for item in cart:
            var row := HBoxContainer.new()
            lines.add_child(row)
            var label := Style.label(row, "%s ×%d · %s" % [Gear.ITEMS.data[item].name,
                cart[item], _price(cart[item] * _packing.unit_price_cp(trader,item,buying))], 15)
            label.size_flags_horizontal = SIZE_EXPAND_FILL
            label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
            _button(row, "−", _adjust.bind(buying, item, -1)).accessibility_name = "Remove one " + Gear.ITEMS.data[item].name
    var buying_dagger := buy.has("dagger")
    var amount: int = buy.get("dagger",0) + sell.get("dagger",0)
    var source: Dictionary = State.market.traders[trader].stock if buying_dagger else _bags()
    var tag: String = State.gift.unit_id(trader if buying_dagger else carrier,buying_dagger)
    if amount == 0:
        _gift_id = ""
    elif tag != "" and amount < source.get("dagger",0):
        var label := "Use ordinary daggers" if _gift_id != "" else "Include Tovan’s dagger"
        _button(lines,label,_toggle_gift.bind(tag)).name = "ToggleGift"
    if tag != "" and amount > 0 and (_gift_id != "" or amount == source.get("dagger",0)):
        Style.label(lines,"Includes Tovan’s dagger",15,Ornate.GOLD)
    var quote: Dictionary = _packing.quote(trader, carrier, buy, sell, _gift_id)
    _token = quote.token
    totals.text = "Purchases   %s\nSales   %s\n%s   %s" % [_price(quote.cost_cp), _price(quote.credit_cp),
        "You receive" if quote.net_cp < 0 else "You pay", _price(absi(quote.net_cp))]
    status.text = quote.error
    status.modulate=Color("#d3a18f")
    confirm.text="Confirm trade (refused)" if quote.error!="" else "Confirm trade"
    if quote.error.contains("Exact change"):
        status.text += "\nRefused · Neither purse nor inventory changes."
    if quote.error == "":
        status.modulate=Color("#b1d6a9")
        var payer: String = trader if quote.payer == "merchant" else _packing.display_name(carrier)
        status.text = "Even exchange" if quote.payer == "none" else "%s pays %s" % [payer,Payment.describe(quote.pay)]
        status.text += "\nChange   %s\nYour purse after   %s" % [Payment.describe(quote.change),Payment.describe(quote.carrier_after)]
        status.text += "\nMerchant purse after   %s" % Payment.describe(quote.merchant_after)
        status.text += "\nLoad after trade   %.3f kg" % (quote.load_g / 1000.0)
    confirm.disabled = quote.error != ""
    clear.disabled = buy.is_empty() and sell.is_empty()


func _toggle_gift(tag: String) -> void:
    _gift_id = tag if _gift_id == "" else ""
    _summary()
    var button := lines.find_child("ToggleGift",true,false)
    if button != null:
        button.grab_focus()

func _price(cp: int) -> String:
    return "%d gold" % (cp / 10000) if cp % 10000 == 0 else "%d copper" % cp


func _exit_tree() -> void:
    if _packing != null and not _token.is_empty():
        _packing.cancel_quote(_token)


func _reset() -> void:
    buy.clear()
    sell.clear()
    _summary()
    back.grab_focus()


func _commit() -> void:
    if _token.is_empty() or _packing != State.packing:
        return
    var error: String = _packing.exchange(trader, carrier, buy, sell, _token)
    _token = ""
    if error.is_empty():
        buy.clear()
        sell.clear()
    _refresh()
    if error.is_empty():
        status.modulate=Color("#b1d6a9")
        status.text = "Trade complete. Holdings updated."
    else:
        # Do not leave an unseen replacement offer ready to confirm.
        _packing.cancel_quote(_token)
        _token = ""
        confirm.disabled = true
        status.modulate=Color("#d3a18f")
        status.text = error + " Adjust the cart to review."
    back.grab_focus()


func leave() -> void:
    _packing.invalidate()
    _token = ""
    buy.clear()
    sell.clear()
    finished.emit()

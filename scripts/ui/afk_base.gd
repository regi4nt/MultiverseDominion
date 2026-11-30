extends Control
## Facilities screen, the AFK base (New Match > Offline > Facilities): support facilities that keep producing while the game is closed.
## Rules and numbers live in AfkSystem. Each card shows level, production per hour, the stock waiting (with a bar) and the buttons
## Collect and Upgrade (paid with Aether Coins). COLLECT ALL empties every stock at once.
## Every facility needs ONE employed unit card (the Worker button opens the picker): without it the facility does not work, and the
## rarity of the card multiplies the output. An employed unit card cannot be played (decks / lineups) until it is dismissed.

const MATCH_SETUP_SCENE := "res://scenes/match_setup/match_setup.tscn"
const REFRESH_SECONDS := 1.0

var _wallet_labels: Dictionary = {}
var _info_label: Label
var _toast_label: Label
var _cards: Dictionary = {}  # facility id -> {level, rate, worker, stock, bar, collect, upgrade}
var _picker: UiDialog = null
var _collect_all: Button
var _clock := 0.0


func _ready() -> void:
	theme = UiTheme.get_theme()
	add_child(UiTheme.make_background())
	var margin := UiTheme.make_margin(16)
	add_child(margin)
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	margin.add_child(root)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	root.add_child(head)
	head.add_child(UiTheme.make_label("FACILITIES", 36, UiTheme.COL_GOLD))
	var wallet := HFlowContainer.new()
	wallet.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	wallet.alignment = FlowContainer.ALIGNMENT_END
	wallet.add_theme_constant_override("h_separation", 14)
	head.add_child(wallet)
	for spec in [["coins", Color("d4af37")], ["fragments", Color("a98be0")], ["tickets", Color("ff9f5a")], ["crystals", Color("7fd8ff")], ["chips", Color("59cd90")]]:
		var l := UiTheme.make_label("", 22, spec[1])
		wallet.add_child(l)
		_wallet_labels[spec[0]] = l
	var back := UiTheme.make_button("Back", 48)
	back.custom_minimum_size.x = 140
	back.pressed.connect(func(): get_tree().change_scene_to_file(MATCH_SETUP_SCENE))
	head.add_child(back)

	_info_label = UiTheme.make_label("", 18, UiTheme.COL_MUTED)
	_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	root.add_child(_info_label)

	var scroll := UiTheme.make_scroll()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	var grid := GridContainer.new()
	grid.columns = 4
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	scroll.add_child(grid)
	for f in AfkSystem.facilities():
		grid.add_child(_make_card(f))

	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 12)
	root.add_child(bottom)
	_toast_label = UiTheme.make_label("", 20, UiTheme.COL_GOLD)
	_toast_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_toast_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bottom.add_child(_toast_label)
	_collect_all = UiTheme.make_primary("COLLECT ALL", 56)
	_collect_all.custom_minimum_size.x = 280
	_collect_all.pressed.connect(_on_collect_all)
	bottom.add_child(_collect_all)

	AfkSystem.accrue()
	_refresh()
	SaveManager.app_paused.connect(func(): SaveManager.save_game())


func _process(delta: float) -> void:
	_clock += delta
	if _clock >= REFRESH_SECONDS:
		_clock = 0.0
		AfkSystem.accrue()
		_refresh()


func _make_card(f: Dictionary) -> Control:
	var id := String(f["id"])
	var accent := Color(String(f["color"]))
	var card := PanelContainer.new()
	card.name = "Facility_" + id
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.add_theme_stylebox_override("panel", UiTheme.make_box(Color(accent.darkened(0.82), 0.96), accent.darkened(0.45), 2, 16, 6))
	var pad := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 12)
	card.add_child(pad)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	pad.add_child(v)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	v.add_child(top)
	var icon := ModeIcon.new(String(f["icon"]), accent)
	icon.custom_minimum_size = Vector2(64, 64)
	top.add_child(icon)
	var names := VBoxContainer.new()
	names.add_theme_constant_override("separation", 0)
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(names)
	var title := UiTheme.make_label(String(f["name"]), 20, accent.lightened(0.3))
	title.clip_text = true
	names.add_child(title)
	var level_l := UiTheme.make_label("", 17, UiTheme.COL_TEXT)
	names.add_child(level_l)

	var desc := UiTheme.make_label(String(f["desc"]), 15, UiTheme.COL_MUTED)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(desc)
	var rate_l := UiTheme.make_label("", 16, accent.lightened(0.2))
	rate_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(rate_l)
	var worker := UiTheme.make_button("", 48)  # the employed unit card (tap = pick / change / dismiss)
	worker.name = "Worker"
	worker.clip_text = true
	worker.add_theme_font_size_override("font_size", 15)
	worker.pressed.connect(_open_picker.bind(id))
	v.add_child(worker)

	var bar: ProgressBar = null
	var stock_l: Label = null
	var collect: Button = null
	if String(f["res"]) != "":
		bar = ProgressBar.new()
		bar.custom_minimum_size = Vector2(0, 18)
		bar.show_percentage = false
		bar.add_theme_stylebox_override("fill", UiTheme.make_box(accent, accent, 0, 6, 0))
		bar.add_theme_stylebox_override("background", UiTheme.make_box(Color(0.05, 0.07, 0.14), accent.darkened(0.6), 1, 6, 0))
		v.add_child(bar)
		stock_l = UiTheme.make_label("", 15, UiTheme.COL_TEXT)
		v.add_child(stock_l)
		collect = UiTheme.make_button("Collect", 48)
		collect.pressed.connect(_on_collect.bind(id))
		v.add_child(collect)
	else:
		var sp := Control.new()
		sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
		v.add_child(sp)
	var upgrade := UiTheme.make_primary("Upgrade", 48)
	upgrade.add_theme_font_size_override("font_size", 18)
	upgrade.pressed.connect(_on_upgrade.bind(id))
	v.add_child(upgrade)
	_cards[id] = {"level": level_l, "rate": rate_l, "worker": worker, "stock": stock_l, "bar": bar, "collect": collect, "upgrade": upgrade}
	return card


func _refresh() -> void:
	for key in _wallet_labels:
		(_wallet_labels[key] as Label).text = "%s %d" % [String(key).capitalize(), SaveManager.currency(key) if key != "coins" else SaveManager.coins()]
	_info_label.text = "Employ one unit card in each facility so it can work (a rarer card gives more: Common x1, Rare x1.25, Epic x1.6, Legendary x2). An employed card cannot be played until you dismiss it. Facilities keep working while the game is closed; each stock holds %s hours of production (raise it with the Storehouse), so come back and collect." % _hours_text(AfkSystem.hold_hours())
	var any_ready := false
	for f in AfkSystem.facilities():
		var id := String(f["id"])
		var c: Dictionary = _cards[id]
		var lv := AfkSystem.level(id)
		(c["level"] as Label).text = "Not built" if lv == 0 else "Level %d / %d" % [lv, AfkSystem.MAX_LEVEL]
		var res := String(f["res"])
		_refresh_worker(id, c["worker"] as Button, lv)
		if res == "":
			(c["rate"] as Label).text = "Holds %s h of production" % _hours_text(AfkSystem.hold_hours()) if AfkSystem.has_worker(id) or lv == 0 else "Holds %s h  -  needs a worker for the bonus" % _hours_text(AfkSystem.hold_hours())
		else:
			var rate := AfkSystem.rate_per_hour(id)
			var rate_text := "+%s %s / hour" % [_num(rate), AfkSystem.resource_label(res)]
			if lv == 0:
				rate_text = "Not producing"
			elif not AfkSystem.has_worker(id):
				rate_text = "Idle  -  needs a worker (would make +%s / hour)" % _num(float(f["rate"]) * float(lv))
			(c["rate"] as Label).text = rate_text
			var cap := AfkSystem.cap_of(id)
			var bar: ProgressBar = c["bar"]
			bar.max_value = maxf(cap, 1.0)
			bar.value = AfkSystem.stock_of(id)
			var n := AfkSystem.ready_of(id)
			(c["stock"] as Label).text = ("Waiting: %d / %d   (full: %s)" % [n, int(floor(cap)), AfkSystem.full_in_text(id)]) if lv > 0 and AfkSystem.has_worker(id) else ("Waiting: %d" % n if n > 0 else ("Assign a worker to start producing" if lv > 0 else "Build it to start producing"))
			(c["collect"] as Button).disabled = n <= 0
			if n > 0:
				any_ready = true
		var cost := AfkSystem.upgrade_cost(id)
		var up: Button = c["upgrade"]
		if cost < 0:
			up.text = "MAX LEVEL"
			up.disabled = true
		else:
			up.text = ("Build  -  %d G" if lv == 0 else "Upgrade  -  %d G") % cost
			up.disabled = SaveManager.coins() < cost
	_collect_all.disabled = not any_ready


## Text and rarity border of the Worker button of one facility.
func _refresh_worker(id: String, b: Button, lv: int) -> void:
	var cid := AfkSystem.worker_of(id)
	if lv <= 0:
		b.text = "Worker: build the facility first"
		b.disabled = true
		return
	b.disabled = false
	if cid == "":
		b.text = "Worker: none  -  tap to assign a unit"
		b.remove_theme_stylebox_override("normal")
		b.remove_theme_stylebox_override("hover")
		b.remove_theme_stylebox_override("pressed")
		return
	var u := CardDatabase.get_unit(cid)
	var rar := String(u.get("rarity", "common"))
	b.text = "Worker: %s  [%s x%s]" % [String(u.get("name", cid)), rar.capitalize(), _num(AfkSystem.rarity_mult(rar))]
	UiTheme.apply_rarity(b, rar)


## Picker: the unit cards you own and that are free, best rarity first. A unit already in your deck is marked; employing it takes it
## out of the deck (a custom deck then goes back to the default types until the unit is dismissed).
func _open_picker(id: String) -> void:
	if _picker != null and is_instance_valid(_picker):
		_picker.queue_free()
	var f := AfkSystem.get_facility(id)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 10)
	var head := UiTheme.make_label("Worker for %s" % String(f["name"]), 28, UiTheme.COL_GOLD)
	head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_child(head)
	var hint := UiTheme.make_label("The facility only works while a unit card is employed here. The unit cannot be played meanwhile. Output: Common x1, Rare x1.25, Epic x1.6, Legendary x2.", 16, UiTheme.COL_MUTED)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size.x = 480
	body.add_child(hint)
	var in_deck := {}
	for did in SaveManager.get_deck(SaveManager.battle_deck_continent()).effective_unit_ids():
		in_deck[String(did)] = true
	var ids := AfkSystem.hirable_ids()
	var scroll := UiTheme.make_scroll()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(0, 340)
	body.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	scroll.add_child(list)
	if ids.is_empty():
		list.add_child(UiTheme.make_label("No free unit card. Get more in the Shop, or dismiss a worker elsewhere.", 18, UiTheme.COL_MUTED))
	var dlg := UiDialog.new()
	dlg.name = "WorkerPicker"
	dlg.title = "Worker"
	dlg.tone = "warn"
	dlg.ok_button_text = "Close"
	dlg.show_cancel = false
	dlg.body_node = body
	for cid in ids:
		var u := CardDatabase.get_unit(String(cid))
		var rar := String(u.get("rarity", "common"))
		var b := UiTheme.make_button("%s  [%s %s]  x%s%s" % [String(u.get("name", cid)), rar.capitalize(), String(u.get("chess", "")).capitalize(), _num(AfkSystem.rarity_mult(rar)), "   (in your deck)" if in_deck.has(String(cid)) else ""], 52)
		b.clip_text = true
		b.add_theme_font_size_override("font_size", 17)
		UiTheme.apply_rarity(b, rar)
		b.pressed.connect(func():
			var ok := AfkSystem.hire(id, String(cid))
			_toast("%s now works in %s" % [String(u.get("name", cid)), String(f["name"])] if ok else "Could not employ that unit")
			dlg.dismiss()
			_refresh())
		list.add_child(b)
	if AfkSystem.has_worker(id):
		dlg.add_button("Dismiss worker", false, "dismiss")
		dlg.custom_action.connect(func(_a):
			AfkSystem.accrue()
			var n := AfkSystem.ready_of(id)
			var res := String(f["res"])
			AfkSystem.dismiss(id)  # pays what was waiting, then the unit is free to play again
			_toast("%s stopped%s" % [String(f["name"]), ("  -  collected %d %s" % [n, AfkSystem.resource_label(res)]) if n > 0 and res != "" else ""])
			dlg.queue_free()
			_refresh())
	dlg.canceled.connect(func(): dlg.queue_free())
	dlg.confirmed.connect(func(): dlg.queue_free())
	_picker = dlg
	add_child(dlg)
	dlg.popup_centered(Vector2i(640, 0))


func _on_collect(id: String) -> void:
	var n := AfkSystem.collect(id)
	if n > 0:
		Sfx.click()
		_toast("Collected %d %s" % [n, AfkSystem.resource_label(String(AfkSystem.get_facility(id)["res"]))])
	_refresh()


func _on_collect_all() -> void:
	var got := AfkSystem.collect_all()
	if got.is_empty():
		_toast("Nothing to collect yet")
	else:
		var parts: Array[String] = []
		for res in got:
			parts.append("%d %s" % [int(got[res]), AfkSystem.resource_label(String(res))])
		_toast("Collected: " + ", ".join(parts))
	_refresh()


func _on_upgrade(id: String) -> void:
	var was := AfkSystem.level(id)
	if AfkSystem.upgrade(id):
		_toast("%s %s to level %d" % [String(AfkSystem.get_facility(id)["name"]), "built" if was == 0 else "upgraded", was + 1])
	else:
		_toast("Not enough Aether Coins")
	_refresh()


func _toast(text: String) -> void:
	_toast_label.text = text


static func _num(x: float) -> String:
	return str(int(x)) if absf(x - round(x)) < 0.001 else "%.2f" % x


static func _hours_text(h: float) -> String:
	return str(int(h)) if absf(h - round(h)) < 0.001 else "%.1f" % h

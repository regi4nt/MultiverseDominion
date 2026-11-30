extends Control
## Events screen with three tabs: Mission (Daily / Weekly / Monthly / Season sections in ONE list, each resets on its own, see EventHub),
## Achievement (permanent goals) and Chests (the 4 reward-chest slots, see ChestsPanel). Finished entries show a Claim button that pays the reward (see EventHub).

const TABS := [["mission", "Mission"], ["achievement", "Achievement"], ["chest", "Chests"]]
const PERIOD_TITLES := {"daily": "Daily", "weekly": "Weekly", "monthly": "Monthly", "season": "Season"}

var _tab := "mission"
var _tab_buttons: Dictionary = {}
var _lists: Dictionary = {}  # tab id -> VBoxContainer (mission / achievement)
var _chest_panel: ChestsPanel
var _wallet_labels: Dictionary = {}
var _section_heads: Dictionary = {}  # period -> header Label of its section in the Mission tab (title, claimed count, countdown)
var _tick := 0.0
var _dialog_host: Node
var _collapsed: Dictionary = {}  # achievement group id -> true when folded (a group that is fully claimed starts folded)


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
	head.add_child(UiTheme.make_label("EVENTS", 36, UiTheme.COL_GOLD))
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
	back.pressed.connect(func(): get_tree().change_scene_to_file("res://scenes/main_menu/main_menu.tscn"))
	head.add_child(back)

	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	root.add_child(tabs)
	var group := ButtonGroup.new()
	for spec in TABS:
		var b := UiTheme.make_toggle(spec[1], group, 52)
		b.custom_minimum_size.x = 200
		b.button_pressed = (spec[0] == _tab)
		b.pressed.connect(_show_tab.bind(spec[0]))
		tabs.add_child(b)
		_tab_buttons[spec[0]] = b

	for spec in TABS:
		if spec[0] == "chest":
			continue
		var scroll := UiTheme.make_scroll()
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		root.add_child(scroll)
		var list := VBoxContainer.new()
		list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		list.add_theme_constant_override("separation", 8)
		scroll.add_child(list)
		_lists[spec[0]] = list
		scroll.set_meta("tab", spec[0])
	_chest_panel = ChestsPanel.new()
	_chest_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(_chest_panel)
	_show_tab("mission")


func _process(delta: float) -> void:
	_tick += delta
	if _tick >= 1.0:
		_tick = 0.0
		_update_header()
		if _tab == "mission" and _period_keys() != String(_lists["mission"].get_meta("day", "")):
			_rebuild()  # a period (day / week / month / season) turned while the screen was open


func _show_tab(which: String) -> void:
	_tab = which
	for id in _lists:
		(_lists[id].get_parent() as Control).visible = (id == which)
	_chest_panel.visible = which == "chest"
	for id in _tab_buttons:
		(_tab_buttons[id] as Button).set_pressed_no_signal(id == which)
	_rebuild()


func _update_header() -> void:
	for k in _wallet_labels:
		(_wallet_labels[k] as Label).text = "%d %s" % [SaveManager.currency(String(k)), k]
	for p in _section_heads:
		if is_instance_valid(_section_heads[p]):
			(_section_heads[p] as Label).text = _section_text(String(p))
	for spec in TABS:
		var id := String(spec[0])
		var n := ChestSystem.ready_count() if id == "chest" else (EventHub.claimable_count_in("ach") if id == "achievement" else _missions_claimable())
		(_tab_buttons[id] as Button).text = "%s%s" % [String(spec[1]), "  (%d)" % n if n > 0 else ""]


func _rebuild() -> void:
	_update_header()
	if _tab == "chest":
		_chest_panel.refresh()
		return
	var list: VBoxContainer = _lists[_tab]
	for c in list.get_children():
		c.queue_free()
		list.remove_child(c)
	if _tab == "achievement":
		_build_groups(list)
		return
	list.set_meta("day", _period_keys())
	_section_heads.clear()
	for period in EventHub.PERIODS:  # Daily, Weekly, Monthly, Season: one list, one section each
		var head := UiTheme.make_label(_section_text(period), 24, UiTheme.COL_GOLD)
		head.add_theme_constant_override("line_spacing", 4)
		list.add_child(head)
		_section_heads[period] = head
		for d in _ordered(EventHub.missions(period), period):
			list.add_child(_make_row(d, period))


## The keys of all periods in one string: it changes as soon as any period turns (the list is rebuilt then).
func _period_keys() -> String:
	var keys := []
	for p in EventHub.PERIODS:
		keys.append(EventHub.period_key(p))
	return "|".join(keys)


func _missions_claimable() -> int:
	var n := 0
	for p in EventHub.PERIODS:
		n += EventHub.claimable_count_in(p)
	return n


## "Daily    2 / 5 claimed    resets in 05:12:09" (the Season says "ends in").
func _section_text(period: String) -> String:
	var defs := EventHub.missions(period)
	var claimed := 0
	for d in defs:
		if EventHub.is_claimed(String(d["id"]), period):
			claimed += 1
	return "%s    %d / %d claimed    %s %s" % [String(PERIOD_TITLES[period]), claimed, defs.size(), "ends in" if period == "season" else "resets in", EventHub.reset_text(period)]


## Claimable first, then in progress, claimed last (the order inside a group keeps the tier order).
func _ordered(defs: Array, period: Variant) -> Array:
	var ordered: Array = []
	for pass_n in range(3):
		for d in defs:
			var st := 0 if EventHub.can_claim(d, period) else (2 if EventHub.is_claimed(String(d["id"]), period) else 1)
			if st == pass_n:
				ordered.append(d)
	return ordered


## Achievement tab: one folding group per category (header with claimed / total and the number to claim).
func _build_groups(list: VBoxContainer) -> void:
	for cat in EventHub.ACHIEVEMENT_CATEGORIES:
		var cid := String(cat[0])
		var defs := EventHub.achievements_in(cid)
		if defs.is_empty():
			continue
		var claimed := 0
		var ready := 0
		for d in defs:
			if EventHub.is_claimed(String(d["id"]), false):
				claimed += 1
			elif EventHub.can_claim(d, false):
				ready += 1
		if not _collapsed.has(cid):
			_collapsed[cid] = claimed == defs.size()  # decided once: a finished group starts folded, and stays as the player left it
		var group := VBoxContainer.new()
		group.add_theme_constant_override("separation", 8)
		group.set_meta("category", cid)
		var body := VBoxContainer.new()
		body.add_theme_constant_override("separation", 10)
		body.visible = not bool(_collapsed[cid])
		var head := UiTheme.make_button("", 52)
		head.alignment = HORIZONTAL_ALIGNMENT_LEFT
		head.add_theme_color_override("font_color", UiTheme.COL_GOLD if ready > 0 else UiTheme.COL_TEXT)
		_set_group_head(head, String(cat[1]), claimed, defs.size(), ready, body.visible)
		head.pressed.connect(_on_group_toggle.bind(cid, head, body, String(cat[1]), claimed, defs.size(), ready))
		group.add_child(head)
		for d in _ordered(defs, false):
			body.add_child(_make_row(d, false))
		group.add_child(body)
		list.add_child(group)


func _set_group_head(head: Button, title: String, claimed: int, total: int, ready: int, open: bool) -> void:
	head.text = "%s  %s    %d / %d claimed%s" % ["v" if open else ">", title, claimed, total, "    (%d to claim)" % ready if ready > 0 else ""]


func _on_group_toggle(cid: String, head: Button, body: VBoxContainer, title: String, claimed: int, total: int, ready: int) -> void:
	_collapsed[cid] = body.visible  # visible now -> folded after the click
	body.visible = not body.visible
	_set_group_head(head, title, claimed, total, ready, body.visible)


func _make_row(d: Dictionary, period: Variant) -> Control:
	var is_ach := EventHub.norm_period(period) == "ach"
	var claimed := EventHub.is_claimed(String(d["id"]), period)
	var can := EventHub.can_claim(d, period)
	var panel := PanelContainer.new()
	var border := UiTheme.COL_GOLD if can else (Color("2e3350") if claimed else Color("3b3a55"))
	panel.add_theme_stylebox_override("panel", UiTheme.make_box(Color(UiTheme.COL_PANEL, 0.94 if not claimed else 0.6), border, 3 if can else 2, 14, 4))
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	panel.add_child(h)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 3)
	h.add_child(v)
	v.add_child(UiTheme.make_label(String(d["name"]), 24, UiTheme.COL_GOLD if not claimed else UiTheme.COL_MUTED))
	var desc := UiTheme.make_label(String(d["desc"]), 17, UiTheme.COL_MUTED)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(desc)
	var title_name := String(d.get("title", "")) if is_ach else ""
	var worn := title_name != "" and TitleSystem.equipped_id() == String(d["id"])
	if title_name != "":  # achievement title + its buff
		var tl := UiTheme.make_label("Title: %s  -  %s%s" % [title_name, TitleSystem.buff_text(d.get("buff", {})), "   (worn)" if worn else ""], 17, Color("9ad7ff") if claimed else Color("6f86a3"))
		tl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(tl)
	var cur := EventHub.progress(d, period)
	var target := int(d["target"])
	var bar := ProgressBar.new()
	bar.max_value = target
	bar.value = cur
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 14)
	bar.add_theme_stylebox_override("background", UiTheme.make_box(Color("111629"), Color("2e3350"), 1, 7))
	bar.add_theme_stylebox_override("fill", UiTheme.make_box(Color("59cd90"), Color("59cd90"), 0, 7))
	v.add_child(bar)
	v.add_child(UiTheme.make_label("%d / %d" % [cur, target], 16, UiTheme.COL_MUTED))
	var right := VBoxContainer.new()
	right.custom_minimum_size = Vector2(230, 0)
	right.alignment = BoxContainer.ALIGNMENT_CENTER
	right.add_theme_constant_override("separation", 6)
	h.add_child(right)
	var rl := UiTheme.make_label(", ".join(ChestSystem.reward_lines(d["reward"])).replace("+", ""), 16, Color("ffe08a"))
	rl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	right.add_child(rl)
	var btn: Button = UiTheme.make_primary("Claim", 52) if can else UiTheme.make_button("Claimed" if claimed else "In progress", 52)
	btn.disabled = not can
	if can:
		btn.pressed.connect(_on_claim.bind(String(d["id"]), period))
	elif claimed and title_name != "":  # a claimed achievement: wear / take off its title
		btn.text = "Unequip" if worn else "Equip title"
		btn.disabled = false
		btn.pressed.connect(_on_equip.bind(String(d["id"])))
	right.add_child(btn)
	return panel


func _on_claim(id: String, period: Variant) -> void:
	var res := EventHub.claim(id, period)
	if not res["ok"]:
		Sfx.play("error")
		return
	Sfx.play("coin")
	var dlg := UiDialog.new()
	dlg.title = "Reward claimed"
	var lines: Array = ChestSystem.reward_lines(res["rewards"])
	if String(res.get("title", "")) != "":
		var td := TitleSystem.def_of(id)
		lines.append("")
		lines.append("New title: %s" % String(res["title"]))
		lines.append(TitleSystem.buff_text(td.get("buff", {})))
		if TitleSystem.equipped_id() == id:
			lines.append("(now worn)")
	dlg.dialog_text = "\n".join(lines)
	dlg.show_cancel = false
	dlg.ok_button_text = "OK"
	dlg.confirmed.connect(dlg.queue_free)
	dlg.canceled.connect(dlg.queue_free)
	add_child(dlg)
	dlg.popup_centered(Vector2i(420, 0))
	_rebuild()


## Wears the title of a claimed achievement, or takes it off when it is already worn.
func _on_equip(id: String) -> void:
	if TitleSystem.equipped_id() == id:
		TitleSystem.unequip()
	elif not TitleSystem.equip(id):
		Sfx.play("error")
		return
	Sfx.play("coin")
	_rebuild()

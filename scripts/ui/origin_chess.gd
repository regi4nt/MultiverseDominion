extends Control
## Origin Chess (New Match > Offline > Origin Chess, right of Battle Chess): the real game of chess against the computer.
## Board in the middle (same place as the Battle Board), panel on the right. The panel has two views: SETUP (difficulty and colour) and GAME (status, captured
## pieces, move list, Undo / New Game / Resign; the Menu button top-right leaves). The rules are in OriginChess, the opponent in OriginChessAI (it
## thinks on a Thread, so the screen never freezes). No wager and no rewards: it is a plain game, like a board at home.

const MATCH_SETUP_SCENE := "res://scenes/match_setup/match_setup.tscn"
const SIDE_MIN_W := 320.0  # width of the side columns: the board sits between two equal ones, like on the Battle Board
const MIN_THINK_MS := 450  # the computer never answers instantly: a move needs to be seen
const DIFFICULTIES := [["easy", "EASY"], ["normal", "NORMAL"], ["hard", "HARD"]]
const SIDES := [["white", "WHITE"], ["black", "BLACK"], ["random", "RANDOM"]]

## Row of small captured pieces (drawn with Art, no fonts needed).
class CapturedStrip extends Control:
	var pieces: Array = []  # piece types (1..6)
	var white_pieces: bool = true  # colour of the pieces shown

	func _init() -> void:
		custom_minimum_size = Vector2(0, 30)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var step := 26.0
		var x := 15.0
		for t in pieces:
			OriginChessBoard.draw_token(self, Vector2(x, size.y * 0.5), 13.0, OriginChess.KIND_NAMES[int(t)], white_pieces)
			x += step

## One round piece token (avatar of a player card, the side to move).
class TokenView extends Control:
	var kind: String = "king"
	var white: bool = true

	func _init(p_size: float = 64.0) -> void:
		custom_minimum_size = Vector2(p_size, p_size)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		OriginChessBoard.draw_token(self, size * 0.5, minf(size.x, size.y) * 0.42, kind, white)

const PIECE_VALUE := [0, 1, 3, 3, 5, 9, 0]  # pawn 1, knight 3, bishop 3, rook 5, queen 9 (for the material line)

var game: OriginChess = null
var level: String = "normal"
var side_choice: String = "white"
var player: int = OriginChess.WHITE
var _state: String = "setup"  # "setup" | "play" | "over"
var _log: Array = []  # one entry per ply: {"san": String, "cap": int, "by_player": bool}
var _ai := OriginChessAI.new()
var _thread: Thread = null
var _thinking: bool = false
var _think_start: int = 0
var _selected: int = -1

var _board: OriginChessBoard
var _panel_holder: PanelContainer
var _left_holder: PanelContainer
var _left_body: VBoxContainer  # players column (left of the board)
var _panel_body: VBoxContainer
var _status: Label
var _moves_label: Label
var _moves_scroll: ScrollContainer
var _top_strip: CapturedStrip  # pieces the opponent lost... see _refresh_captured
var _bottom_strip: CapturedStrip
var _top_name: Label
var _top_sub: Label
var _bottom_sub: Label
var _top_avatar: TokenView
var _bottom_avatar: TokenView
var _turn_avatar: TokenView
var _info_label: Label
var _bottom_name: Label
var _undo_btn: Button
var _resign_btn: Button
var _new_btn: Button
var _dialog: UiDialog = null


func _ready() -> void:
	theme = UiTheme.get_theme()
	add_child(UiTheme.make_background(CardDatabase.active_continent))  # the continent's own sky, like the Battle Board
	var margin := UiTheme.make_margin(12)
	add_child(margin)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	margin.add_child(row)

	# Same three columns as the Battle Board: side column | board in the middle | side column. The two side columns are equally
	# wide, so the board sits exactly where it does on the Battle Board. The left one holds the two players (opponent on top, you at the bottom); the panel with the controls is the right one.
	_left_holder = PanelContainer.new()
	_left_holder.name = "SideLeft"
	_left_holder.custom_minimum_size = Vector2(SIDE_MIN_W, 0)
	_left_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_left_holder.add_theme_stylebox_override("panel", UiTheme.make_box(Color(UiTheme.COL_PANEL, 0.96), UiTheme.COL_GOLD_DIM, 2, 16, 6))
	row.add_child(_left_holder)
	var lpad := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		lpad.add_theme_constant_override("margin_" + side, 14)
	_left_holder.add_child(lpad)
	_left_body = VBoxContainer.new()
	_left_body.add_theme_constant_override("separation", 8)
	lpad.add_child(_left_body)

	var arc := AspectRatioContainer.new()
	arc.name = "BoardBox"
	arc.ratio = 1.0
	arc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	arc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	arc.size_flags_stretch_ratio = 2.6  # 16:9 -> the board gets its full height; extra width goes to the side columns
	row.add_child(arc)
	_board = OriginChessBoard.new()
	_board.name = "Board"
	_board.square_pressed.connect(_on_square)
	arc.add_child(_board)

	_panel_holder = PanelContainer.new()
	_panel_holder.name = "Panel"
	_panel_holder.custom_minimum_size = Vector2(SIDE_MIN_W, 0)
	_panel_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_panel_holder.add_theme_stylebox_override("panel", UiTheme.make_box(Color(UiTheme.COL_PANEL, 0.96), UiTheme.COL_GOLD_DIM, 2, 16, 6))
	# Right column: the Menu button in the top-right corner (same spot and look as the Battle Board's), the panel under it.
	var right := VBoxContainer.new()
	right.name = "SideRight"
	right.custom_minimum_size = Vector2(SIDE_MIN_W, 0)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 6)
	row.add_child(right)
	var head := HBoxContainer.new()
	right.add_child(head)
	var head_gap := Control.new()
	head_gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(head_gap)
	var menu := UiTheme.make_button("Menu", 44)
	menu.name = "Menu"
	menu.pressed.connect(on_back_requested)
	head.add_child(menu)
	_panel_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right.add_child(_panel_holder)
	var pad := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		pad.add_theme_constant_override("margin_" + side, 14)
	_panel_holder.add_child(pad)
	_panel_body = VBoxContainer.new()
	_panel_body.add_theme_constant_override("separation", 8)
	pad.add_child(_panel_body)

	game = OriginChess.new()
	game.track_keys = true
	game.reset()
	_board.game = game
	_show_setup()


func _exit_tree() -> void:
	_stop_thread()


func on_back_requested() -> void:
	if _dialog != null and is_instance_valid(_dialog) and _dialog.visible:
		return
	if _state == "play" and not _log.is_empty():
		_confirm("Leave Origin Chess?", "The game in progress will be lost.", "Leave", "Stay", "danger", _leave)
	else:
		_leave()


func _leave() -> void:
	_stop_thread()
	get_tree().change_scene_to_file(MATCH_SETUP_SCENE)


# ============================================================ panel views

func _clear_panel() -> void:
	for ch in _panel_body.get_children():
		_panel_body.remove_child(ch)
		ch.queue_free()
	for ch in _left_body.get_children():
		_left_body.remove_child(ch)
		ch.queue_free()
	_status = null
	_moves_label = null
	_moves_scroll = null
	_top_strip = null
	_bottom_strip = null
	_top_name = null
	_bottom_name = null
	_top_sub = null
	_bottom_sub = null
	_top_avatar = null
	_bottom_avatar = null
	_turn_avatar = null
	_info_label = null
	_undo_btn = null
	_resign_btn = null
	_new_btn = null


func _title_block() -> void:
	_panel_body.add_child(UiTheme.make_label("ORIGIN CHESS", 32, UiTheme.COL_GOLD))
	var sub := UiTheme.make_label("The real game, 8 x 8, against the computer", 16, UiTheme.COL_MUTED)
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_panel_body.add_child(sub)
	_panel_body.add_child(UiTheme.make_divider())


func _show_setup() -> void:
	_stop_thread()
	_state = "setup"
	_log.clear()
	_selected = -1
	game.reset()
	_board.flipped = false
	_board.set_view(-1, PackedInt32Array())
	_board.set_last(-1, -1)
	_board.locked = true
	_board.queue_redraw()
	_clear_panel()
	_title_block()

	_panel_body.add_child(UiTheme.make_label("Difficulty", 20, UiTheme.COL_TEXT))
	var diff_row := HBoxContainer.new()
	diff_row.add_theme_constant_override("separation", 8)
	_panel_body.add_child(diff_row)
	var dgroup := ButtonGroup.new()
	for d in DIFFICULTIES:
		var b := UiTheme.make_toggle(String(d[1]), dgroup, 52)
		b.name = "Diff_" + String(d[0])
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.button_pressed = (level == String(d[0]))
		var id: String = d[0]
		b.pressed.connect(func(): level = id)
		diff_row.add_child(b)
	var note := UiTheme.make_label("Easy looks one move ahead and slips now and then. Normal plans a couple of moves. Hard thinks several moves deep.", 15, UiTheme.COL_MUTED)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_panel_body.add_child(note)

	_panel_body.add_child(UiTheme.make_label("Play as", 20, UiTheme.COL_TEXT))
	var side_row := HBoxContainer.new()
	side_row.add_theme_constant_override("separation", 8)
	_panel_body.add_child(side_row)
	var sgroup := ButtonGroup.new()
	for s in SIDES:
		var b := UiTheme.make_toggle(String(s[1]), sgroup, 52)
		b.name = "Side_" + String(s[0])
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.button_pressed = (side_choice == String(s[0]))
		var id: String = s[0]
		b.pressed.connect(func(): side_choice = id)
		side_row.add_child(b)
	var rules := UiTheme.make_label("Full rules: castling, en passant, promotion, check, checkmate, stalemate, 50-move rule, threefold repetition.", 15, UiTheme.COL_MUTED)
	rules.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_panel_body.add_child(rules)
	_left_setup_card()

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_panel_body.add_child(spacer)
	var start := UiTheme.make_primary("START GAME", 64)
	start.name = "Start"
	start.pressed.connect(_start_game)
	_panel_body.add_child(start)


## A player card: avatar token, name, one line of detail and the strip of pieces that player has captured.
func _player_card(kind: String, white: bool) -> Dictionary:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", UiTheme.make_box(Color(UiTheme.COL_PANEL_LIGHT, 0.9), UiTheme.COL_GOLD_DIM, 2, 14, 4))
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	panel.add_child(v)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 10)
	v.add_child(h)
	var av := TokenView.new(64.0)
	av.kind = kind
	av.white = white
	h.add_child(av)
	var texts := VBoxContainer.new()
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	texts.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	texts.add_theme_constant_override("separation", 0)
	h.add_child(texts)
	var nm := UiTheme.make_label("", 22, UiTheme.COL_TEXT)
	nm.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	texts.add_child(nm)
	var sub := UiTheme.make_label("", 16, UiTheme.COL_MUTED)
	texts.add_child(sub)
	v.add_child(UiTheme.make_label("Captured", 14, UiTheme.COL_MUTED))
	var strip := CapturedStrip.new()
	v.add_child(strip)
	return {"box": panel, "name": nm, "sub": sub, "avatar": av, "strip": strip}


## Setup view, left column: a big king token and the short rules, so the side of the board is not empty.
func _left_setup_card() -> void:
	var head := UiTheme.make_label("HOW TO PLAY", 22, UiTheme.COL_GOLD)
	_left_body.add_child(head)
	_left_body.add_child(UiTheme.make_divider())
	var emblem := PieceIcon.new("king", UiTheme.COL_GOLD)
	emblem.custom_minimum_size = Vector2(0, 150)
	emblem.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_left_body.add_child(emblem)
	var how := UiTheme.make_label("Tap a piece, then a blue mark to move. A red mark takes a piece. White moves first.", 17, UiTheme.COL_TEXT)
	how.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_left_body.add_child(how)
	var more := UiTheme.make_label("Pure chess: no coins, no cards. Undo is always available.", 15, UiTheme.COL_MUTED)
	more.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_left_body.add_child(more)


func _show_game_panel() -> void:
	_clear_panel()
	_title_block()
	# players column (left of the board): the computer's card on top, the turn / material in the middle, your card at the bottom
	var top := _player_card("king", false)
	_top_name = top["name"]
	_top_sub = top["sub"]
	_top_avatar = top["avatar"]
	_top_strip = top["strip"]
	_left_body.add_child(top["box"])
	var gap1 := Control.new()
	gap1.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_left_body.add_child(gap1)
	var mid := PanelContainer.new()
	mid.add_theme_stylebox_override("panel", UiTheme.make_box(Color(UiTheme.COL_BG_DEEP, 0.55), Color("2a3158"), 2, 14))
	_left_body.add_child(mid)
	var mid_box := VBoxContainer.new()
	mid_box.add_theme_constant_override("separation", 4)
	mid.add_child(mid_box)
	mid_box.add_child(UiTheme.make_label("TURN", 16, UiTheme.COL_MUTED))
	_turn_avatar = TokenView.new(72.0)
	_turn_avatar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	mid_box.add_child(_turn_avatar)
	_info_label = UiTheme.make_label("", 18, UiTheme.COL_TEXT)
	_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mid_box.add_child(_info_label)
	var gap2 := Control.new()
	gap2.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_left_body.add_child(gap2)
	var bot := _player_card("pawn", true)
	_bottom_name = bot["name"]
	_bottom_sub = bot["sub"]
	_bottom_avatar = bot["avatar"]
	_bottom_strip = bot["strip"]
	_left_body.add_child(bot["box"])

	_status = UiTheme.make_label("", 24, UiTheme.COL_GOLD)
	_status.name = "Status"
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size = Vector2(0, 64)
	_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_panel_body.add_child(_status)

	var moves_box := PanelContainer.new()  # the move list sits in a dark inset
	moves_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	moves_box.add_theme_stylebox_override("panel", UiTheme.make_box(Color(UiTheme.COL_BG_DEEP, 0.6), Color("2a3158"), 2, 12))
	_panel_body.add_child(moves_box)
	_moves_scroll = UiTheme.make_scroll()
	_moves_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_moves_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	moves_box.add_child(_moves_scroll)
	_moves_label = UiTheme.make_label("", 18, UiTheme.COL_TEXT)
	_moves_label.name = "Moves"
	_moves_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_moves_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_moves_scroll.add_child(_moves_label)

	var r1 := HBoxContainer.new()
	r1.add_theme_constant_override("separation", 8)
	_panel_body.add_child(r1)
	_undo_btn = UiTheme.make_button("Undo", 52)
	_undo_btn.name = "Undo"
	_undo_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_undo_btn.pressed.connect(_on_undo)
	r1.add_child(_undo_btn)
	_resign_btn = UiTheme.make_button("Resign", 52)
	_resign_btn.name = "Resign"
	_resign_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_resign_btn.pressed.connect(_on_resign)
	r1.add_child(_resign_btn)
	var r2 := HBoxContainer.new()
	r2.add_theme_constant_override("separation", 8)
	_panel_body.add_child(r2)
	_new_btn = UiTheme.make_button("New Game", 52)
	_new_btn.name = "NewGame"
	_new_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_new_btn.pressed.connect(_on_new_game)
	r2.add_child(_new_btn)


# ============================================================ game flow

func _start_game() -> void:
	game.reset()
	_log.clear()
	_selected = -1
	match side_choice:
		"white":
			player = OriginChess.WHITE
		"black":
			player = OriginChess.BLACK
		_:
			player = OriginChess.WHITE if randi() % 2 == 0 else OriginChess.BLACK
	_board.flipped = (player == OriginChess.BLACK)
	_board.set_view(-1, PackedInt32Array())
	_board.set_last(-1, -1)
	_state = "play"
	_show_game_panel()
	_refresh()
	if game.turn != player:
		_ai_turn()


func _on_square(sq: int) -> void:
	if _state != "play" or _thinking or game.turn != player:
		return
	if _selected != -1:
		var options: Array = []
		for m in game.legal_moves_from(_selected):
			if OriginChess.move_to(m) == sq:
				options.append(m)
		if not options.is_empty():
			if options.size() > 1:  # a pawn reaching the last row: 4 promotions
				_ask_promotion(options)
			else:
				_play(int(options[0]), true)
			return
	var p := game.board[sq]
	if p != 0 and OriginChess.color_of(p) == player and sq != _selected:
		_selected = sq
		var dests := PackedInt32Array()
		for m in game.legal_moves_from(sq):
			dests.append(OriginChess.move_to(m))
		_board.set_view(sq, dests)
		Sfx.play("step")
	else:
		_selected = -1
		_board.set_view(-1, PackedInt32Array())


func _ask_promotion(options: Array) -> void:
	var dlg := UiDialog.new()
	dlg.name = "PromotionDialog"
	dlg.title = "Promote your pawn"
	dlg.dialog_text = "Choose the new piece."
	dlg.tone = "warn"
	dlg.ok_button_text = "Queen"
	dlg.cancel_button_text = "Cancel"
	dlg.add_button("Rook", false, "rook")
	dlg.add_button("Bishop", false, "bishop")
	dlg.add_button("Knight", false, "knight")
	dlg.confirmed.connect(func(): _promote(options, OriginChess.QUEEN); dlg.queue_free())
	dlg.custom_action.connect(func(action: StringName):
		var kind := OriginChess.KIND_NAMES.find(String(action))
		_promote(options, kind)
		dlg.queue_free())
	dlg.canceled.connect(func(): dlg.queue_free())
	_dialog = dlg
	add_child(dlg)
	dlg.popup_centered(Vector2i(720, 0))


func _promote(options: Array, piece: int) -> void:
	for m in options:
		if OriginChess.move_promo(int(m)) == piece:
			_play(int(m), true)
			return


func _play(m: int, by_player: bool) -> void:
	var to := OriginChess.move_to(m)
	var from := OriginChess.move_from(m)
	var cap := absi(game.board[to])
	if cap == 0 and absi(game.board[from]) == OriginChess.PAWN and (from & 7) != (to & 7):
		cap = OriginChess.PAWN  # en passant
	var san := game.san(m)
	game.play(m)
	_log.append({"san": san, "cap": cap, "by_player": by_player})
	_selected = -1
	_board.set_view(-1, PackedInt32Array())
	_board.set_last(from, to)
	Sfx.play("hit" if cap != 0 else "step")
	var o := game.outcome()
	if bool(o["over"]):
		_finish(o)
		return
	_refresh()
	if game.turn != player:
		_ai_turn()


func _finish(o: Dictionary) -> void:
	_state = "over"
	_board.locked = true
	var winner := int(o["winner"])
	var reason := String(o["reason"])
	var text: String
	if winner == 0:
		text = "Draw  -  %s" % reason
	elif winner == player:
		text = "You win  -  %s" % reason
	else:
		text = "You lose  -  %s" % reason
	_refresh(text)
	Sfx.play("victory" if winner == player else ("defeat" if winner != 0 else "coin"))
	_show_result_dialog(text)


func _show_result_dialog(text: String) -> void:
	_confirm("Game over", text, "New Game", "Close", "warn", _show_setup)


# ------------------------------------------------------------ computer

func _ai_turn() -> void:
	_thinking = true
	_board.locked = true
	_think_start = Time.get_ticks_msec()
	_refresh()
	if OS.has_feature("web"):  # no threads on the web export: think on the main thread after the next frame
		_think_web.call_deferred()
		return
	_thread = Thread.new()
	_thread.start(_ai_job.bind(game.copy(), level))


func _ai_job(copy: OriginChess, lvl: String) -> int:
	return _ai.think(copy, lvl)


func _think_web() -> void:
	var m := _ai.think(game.copy(), level)
	_thinking = false
	_board.locked = false
	if _state == "play" and m != 0:
		_play(m, false)


func _process(_delta: float) -> void:
	if _thread == null or not _thinking:
		return
	if _thread.is_alive() or Time.get_ticks_msec() - _think_start < MIN_THINK_MS:
		return
	var m: int = _thread.wait_to_finish()
	_thread = null
	_thinking = false
	_board.locked = false
	if _state == "play" and m != 0:
		_play(m, false)


func _stop_thread() -> void:
	_ai.abort()
	if _thread != null:
		_thread.wait_to_finish()
		_thread = null
	_thinking = false


# ------------------------------------------------------------ buttons

func _on_undo() -> void:
	if _thinking or _state == "setup":
		return
	var has_move := false
	for e in _log:
		if bool((e as Dictionary)["by_player"]):
			has_move = true
	if not has_move:
		return
	while not _log.is_empty():  # takes back the last move of the player and the reply of the computer
		var e: Dictionary = _log.pop_back()
		game.undo()
		if bool(e["by_player"]):
			break
	_state = "play"
	_selected = -1
	_board.set_view(-1, PackedInt32Array())
	var lm := game.last_move()
	_board.set_last(OriginChess.move_from(lm) if lm >= 0 else -1, OriginChess.move_to(lm) if lm >= 0 else -1)
	_refresh()
	if game.turn != player:
		_ai_turn()


func _on_resign() -> void:
	if _state != "play" or _thinking:
		return
	_confirm("Resign?", "You give up this game.", "Resign", "Keep playing", "danger", func():
		_state = "over"
		_board.locked = true
		_refresh("You resigned")
		Sfx.play("defeat"))


func _on_new_game() -> void:
	if _state == "play" and not _log.is_empty():
		_confirm("New game?", "The game in progress will be lost.", "New Game", "Keep playing", "danger", _show_setup)
	else:
		_show_setup()


func _confirm(title: String, text: String, ok: String, cancel: String, tone: String, on_ok: Callable) -> void:
	if _dialog != null and is_instance_valid(_dialog):
		_dialog.queue_free()
	var dlg := UiDialog.new()
	dlg.title = title
	dlg.dialog_text = text
	dlg.ok_button_text = ok
	dlg.cancel_button_text = cancel
	dlg.tone = tone
	dlg.confirmed.connect(func():
		dlg.queue_free()
		on_ok.call())
	dlg.canceled.connect(func(): dlg.queue_free())
	_dialog = dlg
	add_child(dlg)
	dlg.popup_centered(Vector2i(560, 0))


# ------------------------------------------------------------ panel refresh

func _refresh(override_status: String = "") -> void:
	if _status == null:
		return
	var me_white := (player == OriginChess.WHITE)
	_top_name.text = "Computer"
	_top_sub.text = "%s  -  %s" % [level.capitalize(), "Black" if me_white else "White"]
	_top_avatar.white = not me_white
	_top_avatar.queue_redraw()
	_bottom_name.text = "You"
	_bottom_sub.text = "Human  -  %s" % ("White" if me_white else "Black")
	_bottom_avatar.white = me_white
	_bottom_avatar.queue_redraw()
	var mine := 0
	var theirs := 0
	for sq in 64:
		var pc: int = game.board[sq]
		if pc == 0:
			continue
		var val: int = PIECE_VALUE[absi(pc)]
		if (pc > 0) == me_white:
			mine += val
		else:
			theirs += val
	var diff := mine - theirs
	var material := "Material: even" if diff == 0 else ("Material: you +%d" % diff if diff > 0 else "Material: computer +%d" % -diff)
	_info_label.text = "Move %d\n%s" % [_log.size() / 2 + 1, material]
	_turn_avatar.white = (game.turn == OriginChess.WHITE)
	_turn_avatar.queue_redraw()
	var lost_by_enemy: Array = []  # pieces the computer lost (captured by me)
	var lost_by_me: Array = []
	for e in _log:
		var cap := int((e as Dictionary)["cap"])
		if cap == 0:
			continue
		if bool((e as Dictionary)["by_player"]):
			lost_by_enemy.append(cap)
		else:
			lost_by_me.append(cap)
	lost_by_enemy.sort()
	lost_by_me.sort()
	_top_strip.pieces = lost_by_me  # the strip under the computer's name: my pieces it has taken
	_top_strip.white_pieces = (player == OriginChess.WHITE)
	_bottom_strip.pieces = lost_by_enemy
	_bottom_strip.white_pieces = (player != OriginChess.WHITE)
	_top_strip.queue_redraw()
	_bottom_strip.queue_redraw()

	if override_status != "":
		_status.text = override_status
	elif _thinking:
		_status.text = "Computer is thinking..."
	elif game.in_check():
		_status.text = "Check! Your move"
	else:
		_status.text = "Your move"
	_status.add_theme_color_override("font_color", UiTheme.COL_DANGER.lightened(0.3) if (_state == "play" and game.in_check()) else UiTheme.COL_GOLD)

	var out := ""
	for i in _log.size():
		var san := String((_log[i] as Dictionary)["san"])
		if i % 2 == 0:
			out += "%d. %s" % [i / 2 + 1, san]
		else:
			out += " %s\n" % san
	_moves_label.text = out
	_undo_btn.disabled = _thinking or _state == "setup" or _log.is_empty() or not _has_player_move()
	_resign_btn.disabled = _state != "play" or _thinking
	_board.locked = _thinking or _state != "play"
	_board.queue_redraw()
	_scroll_moves.call_deferred()


func _has_player_move() -> bool:
	for e in _log:
		if bool((e as Dictionary)["by_player"]):
			return true
	return false


func _scroll_moves() -> void:
	if _moves_scroll != null and is_instance_valid(_moves_scroll):
		_moves_scroll.scroll_vertical = int(_moves_scroll.get_v_scroll_bar().max_value)

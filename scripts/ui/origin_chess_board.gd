class_name OriginChessBoard
extends Control
## The 8x8 board of Origin Chess: squares, coordinates, pieces, last move, selection, legal targets and the king in check.
## It looks like the Battle Board: the framed, rounded, gapped squares come from the active continent's MapSkin, and a piece
## is a round token (gold ring, soft shadow) with its silhouette centred inside (see draw_token). It only draws and reports
## taps (square_pressed); the rules live in OriginChess and the flow in origin_chess.gd.

signal square_pressed(sq: int)

const LAST_MOVE := Color(0.95, 0.82, 0.2, 0.34)
const SELECT := Color(0.83, 0.69, 0.22, 0.45)  # UiTheme gold
const CHECK := Color(0.9, 0.2, 0.2, 0.7)
const TARGET := Color("4fd6ff")  # same blue as the Battle Board's move area
const CAPTURE := Color("ff5a4a")  # same red as the Battle Board's attack area
# Token colours: White = ivory disc, Black = night disc, both with a ring that belongs to the navy + gold theme.
const WHITE_FILL := Color("ece4cc")
const WHITE_LINE := Color("1b2145")
const WHITE_RING := Color("d4af37")
const BLACK_FILL := Color("141a36")
const BLACK_LINE := Color("f0e6c8")
const BLACK_RING := Color("9b7be0")

var game: OriginChess = null
var flipped: bool = false  # true: Black is at the bottom
var selected: int = -1
var targets := PackedInt32Array()
var last_from: int = -1
var last_to: int = -1
var locked: bool = false  # no taps (AI thinking, game over)
var _skin: Dictionary = {}
var _skin_id: String = "?"
var _sb := StyleBoxFlat.new()


func _init() -> void:
	custom_minimum_size = Vector2(240, 240)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	mouse_filter = Control.MOUSE_FILTER_STOP


## Side of one square and the top-left corner of the board (a centred square inside the control).
func _metrics() -> Dictionary:
	var s := minf(size.x, size.y)
	return {"cell": s / 8.0, "origin": (size - Vector2(s, s)) * 0.5}


## Screen position (top-left) of a square, honouring the board orientation.
func square_rect(sq: int) -> Rect2:
	var m := _metrics()
	var cell: float = m["cell"]
	var row := sq >> 3
	var col := sq & 7
	if flipped:
		row = 7 - row
		col = 7 - col
	return Rect2((m["origin"] as Vector2) + Vector2(col, row) * cell, Vector2(cell, cell))


func square_at(pos: Vector2) -> int:
	var m := _metrics()
	var cell: float = m["cell"]
	var rel: Vector2 = (pos - (m["origin"] as Vector2)) / cell
	if rel.x < 0.0 or rel.y < 0.0 or rel.x >= 8.0 or rel.y >= 8.0:
		return -1
	var col := int(rel.x)
	var row := int(rel.y)
	if flipped:
		row = 7 - row
		col = 7 - col
	return row * 8 + col


func set_view(p_selected: int, p_targets: PackedInt32Array) -> void:
	selected = p_selected
	targets = p_targets
	queue_redraw()


func set_last(from: int, to: int) -> void:
	last_from = from
	last_to = to
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if locked:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var sq := square_at((event as InputEventMouseButton).position)
		if sq >= 0:
			accept_event()
			square_pressed.emit(sq)


## Battle section of the MapSkin of the continent being played (cached), the same look as the Battle Board.
func _bskin() -> Dictionary:
	if _skin.is_empty() or CardDatabase.active_continent != _skin_id:
		_skin_id = CardDatabase.active_continent
		_skin = MapSkin.get_skin(_skin_id)["battle"]
	return _skin


func _rr(r: Rect2, fill: Color, radius: float, border: Color = Color(0, 0, 0, 0), bw: float = 0.0, shadow: float = 0.0) -> void:
	_sb.bg_color = fill
	_sb.set_corner_radius_all(int(radius))
	_sb.set_border_width_all(int(bw))
	_sb.border_color = border
	_sb.anti_aliasing = true
	_sb.shadow_size = int(shadow)
	_sb.shadow_color = Color(0, 0, 0, 0.5)
	_sb.shadow_offset = Vector2(0, shadow * 0.4)
	draw_style_box(_sb, r)


func _draw() -> void:
	var m := _metrics()
	var cell: float = m["cell"]
	var origin: Vector2 = m["origin"]
	var font := ThemeDB.fallback_font
	var fs := maxi(10, int(cell * 0.2))
	var sk := _bskin()
	var crad := cell * float(sk["radius"])
	var gap := maxf(1.5, cell * 0.03)
	var motif := MapSkin.motif_color(sk)
	# frame (like the Battle Board)
	_rr(Rect2(origin, Vector2(cell, cell) * 8.0).grow(cell * 0.06), sk["frame_bg"], cell * 0.22, sk["frame"], 2.0, cell * 0.3)
	# squares + coordinates. The skin's two tones are close together, so the light one is lifted to keep a readable checkerboard.
	var light_col: Color = (sk["mine_light"] as Color).lightened(0.22)
	var dark_col: Color = (sk["mine_dark"] as Color).darkened(0.08)
	for sq in 64:
		var rect := square_rect(sq).grow(-gap)
		var light := (((sq >> 3) + (sq & 7)) & 1) == 0
		var base: Color = light_col if light else dark_col
		_rr(rect, base, crad, base.lightened(0.12), 1.0)
		MapSkin.draw_motif(self, String(sk["pattern"]), rect, motif, sq)
		if sq == last_from or sq == last_to:
			_rr(rect, LAST_MOVE, crad)
		if sq == selected:
			_rr(rect, SELECT, crad, UiTheme.COL_GOLD, 2.0)
	for sq in 64:
		var rect2 := square_rect(sq)
		var light2 := (((sq >> 3) + (sq & 7)) & 1) == 0
		var label_col := Color(UiTheme.COL_GOLD, 0.85) if light2 else Color(UiTheme.COL_TEXT, 0.6)
		var left_edge := (sq & 7) == (7 if flipped else 0)
		var bottom_edge := (sq >> 3) == (0 if flipped else 7)
		if left_edge:
			draw_string(font, rect2.position + Vector2(cell * 0.09, fs + cell * 0.05), str(8 - (sq >> 3)), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, label_col)
		if bottom_edge:
			draw_string(font, rect2.position + Vector2(cell * 0.91 - fs * 0.6, cell * 0.94), OriginChess.FILES[sq & 7], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, label_col)
	if game == null:
		return
	# king in check
	if game.in_check():
		var kr := square_rect(game.ksq[0 if game.turn == OriginChess.WHITE else 1])
		draw_circle(kr.get_center(), cell * 0.46, CHECK)
	# legal targets under the tokens (blue rounded tint + dot, red for a capture), like the Battle Board's move / attack area
	for t in targets:
		var tr := square_rect(t).grow(-gap)
		var is_capture: bool = game.board[t] != 0 or (selected >= 0 and absi(game.board[selected]) == OriginChess.PAWN and (t & 7) != (selected & 7))
		if is_capture:
			_rr(tr, Color(CAPTURE, 0.2), crad, Color(CAPTURE, 0.8), 2.0)
		else:
			_rr(tr, Color(TARGET, 0.22), crad, Color(TARGET, 0.85), 2.0)
			draw_circle(tr.get_center(), cell * 0.1, Color(TARGET, 0.95))
	# pieces
	for sq in 64:
		var p := game.board[sq]
		if p != 0:
			var c := square_rect(sq).get_center()
			draw_token(self, c, cell * 0.4, OriginChess.KIND_NAMES[absi(p)], p > 0, sq == selected)


## One piece as a round token centred on `center` (radius `radius`): shadow, disc, soft highlight, ring and the silhouette
## centred in the disc. Static so that the captured-pieces strip draws exactly the same thing.
static func draw_token(ci: CanvasItem, center: Vector2, radius: float, kind: String, white: bool, selected_flag: bool = false) -> void:
	var fill := WHITE_FILL if white else BLACK_FILL
	var ring := WHITE_RING if white else BLACK_RING
	var line := WHITE_LINE if white else BLACK_LINE
	ci.draw_circle(center + Vector2(0, radius * 0.18), radius, Color(0, 0, 0, 0.4))  # shadow
	ci.draw_circle(center, radius, fill)
	ci.draw_circle(center - Vector2(radius * 0.3, radius * 0.35), radius * 0.45, Color(1, 1, 1, 0.1 if not white else 0.35))  # soft highlight
	ci.draw_arc(center, radius, 0.0, TAU, 40, ring, maxf(2.0, radius * 0.11), true)
	if selected_flag:
		ci.draw_arc(center, radius + radius * 0.16, 0.0, TAU, 40, UiTheme.COL_GOLD, maxf(2.0, radius * 0.09), true)
	Art.draw_piece_centered(ci, kind, center, radius * 1.7, line, ring)

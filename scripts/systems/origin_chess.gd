class_name OriginChess
extends RefCounted
## Rules of real chess for Origin Chess (New Match > Offline > Origin Chess): legal moves, castling, en passant,
## promotion, check / checkmate / stalemate, 50-move rule, threefold repetition and insufficient material.
## No UI and no game data in here, so it can be unit tested and searched by OriginChessAI on a copy().
##
## Board: 64 ints, index = rank_row * 8 + file. Row 0 is rank 8 (the top of the screen when White is at the bottom), file 0 is "a".
## Pieces: 0 empty, +1..+6 White, -1..-6 Black (PAWN, KNIGHT, BISHOP, ROOK, QUEEN, KING).
## A move is one int: from | to << 6 | promotion piece << 12 (0 = none).

const PAWN := 1
const KNIGHT := 2
const BISHOP := 3
const ROOK := 4
const QUEEN := 5
const KING := 6
const WHITE := 1
const BLACK := -1

const CASTLE_WK := 1
const CASTLE_WQ := 2
const CASTLE_BK := 4
const CASTLE_BQ := 8

const FILES := "abcdefgh"
const LETTERS := ["", "", "N", "B", "R", "Q", "K"]
const NAMES := ["", "Pawn", "Knight", "Bishop", "Rook", "Queen", "King"]
const KIND_NAMES := ["", "pawn", "knight", "bishop", "rook", "queen", "king"]  # Art.draw_piece kinds

const KNIGHT_D := [[-2, -1], [-2, 1], [-1, -2], [-1, 2], [1, -2], [1, 2], [2, -1], [2, 1]]
const KING_D := [[-1, -1], [-1, 0], [-1, 1], [0, -1], [0, 1], [1, -1], [1, 0], [1, 1]]
const BISHOP_D := [[-1, -1], [-1, 1], [1, -1], [1, 1]]
const ROOK_D := [[-1, 0], [1, 0], [0, -1], [0, 1]]

var board := PackedInt32Array()
var turn: int = WHITE
var castling: int = 15
var ep: int = -1  # square a pawn can capture en passant on right now (-1 = none)
var halfmove: int = 0  # plies since the last capture or pawn move (50-move rule at 100)
var fullmove: int = 1
var ksq := PackedInt32Array([60, 4])  # king squares: [0] White, [1] Black
var track_keys: bool = false  # play() / undo() keep the position history for threefold repetition
var _undo: Array = []
var _keys: Array = []


func _init() -> void:
	reset()


func reset() -> void:
	board = PackedInt32Array()
	board.resize(64)
	var back := [ROOK, KNIGHT, BISHOP, QUEEN, KING, BISHOP, KNIGHT, ROOK]
	for c in 8:
		board[c] = -int(back[c])
		board[8 + c] = -PAWN
		board[48 + c] = PAWN
		board[56 + c] = int(back[c])
	turn = WHITE
	castling = 15
	ep = -1
	halfmove = 0
	fullmove = 1
	ksq = PackedInt32Array([60, 4])
	_undo.clear()
	_keys.clear()
	if track_keys:
		_keys.append(position_key())


func copy() -> OriginChess:
	var c := OriginChess.new()
	c.board = board.duplicate()
	c.turn = turn
	c.castling = castling
	c.ep = ep
	c.halfmove = halfmove
	c.fullmove = fullmove
	c.ksq = ksq.duplicate()
	return c


# ------------------------------------------------------------------ helpers

static func sq_name(sq: int) -> String:
	return FILES[sq & 7] + str(8 - (sq >> 3))


static func color_of(p: int) -> int:
	return WHITE if p > 0 else (BLACK if p < 0 else 0)


static func make_move(from: int, to: int, promo: int = 0) -> int:
	return from | (to << 6) | (promo << 12)


static func move_from(m: int) -> int:
	return m & 63


static func move_to(m: int) -> int:
	return (m >> 6) & 63


static func move_promo(m: int) -> int:
	return (m >> 12) & 7


static func _ci(side: int) -> int:
	return 0 if side == WHITE else 1


## Castling rights that survive a move from or to this square.
static func _castle_mask(sq: int) -> int:
	match sq:
		0:
			return 15 & ~CASTLE_BQ
		4:
			return 15 & ~(CASTLE_BK | CASTLE_BQ)
		7:
			return 15 & ~CASTLE_BK
		56:
			return 15 & ~CASTLE_WQ
		60:
			return 15 & ~(CASTLE_WK | CASTLE_WQ)
		63:
			return 15 & ~CASTLE_WK
	return 15


# ------------------------------------------------------------------ attacks

## Is `sq` attacked by a piece of colour `by`?
func is_attacked(sq: int, by: int) -> bool:
	var r := sq >> 3
	var c := sq & 7
	var pr := r + 1 if by == WHITE else r - 1  # a White pawn attacks upwards (towards row 0), so it stands one row below its target
	if pr >= 0 and pr < 8:
		if c > 0 and board[pr * 8 + c - 1] == by * PAWN:
			return true
		if c < 7 and board[pr * 8 + c + 1] == by * PAWN:
			return true
	for d in KNIGHT_D:
		var nr: int = r + d[0]
		var nc: int = c + d[1]
		if nr >= 0 and nr < 8 and nc >= 0 and nc < 8 and board[nr * 8 + nc] == by * KNIGHT:
			return true
	for d in KING_D:
		var nr: int = r + d[0]
		var nc: int = c + d[1]
		if nr >= 0 and nr < 8 and nc >= 0 and nc < 8 and board[nr * 8 + nc] == by * KING:
			return true
	for d in BISHOP_D:
		var nr: int = r + d[0]
		var nc: int = c + d[1]
		while nr >= 0 and nr < 8 and nc >= 0 and nc < 8:
			var p := board[nr * 8 + nc]
			if p != 0:
				if p == by * BISHOP or p == by * QUEEN:
					return true
				break
			nr += d[0]
			nc += d[1]
	for d in ROOK_D:
		var nr: int = r + d[0]
		var nc: int = c + d[1]
		while nr >= 0 and nr < 8 and nc >= 0 and nc < 8:
			var p := board[nr * 8 + nc]
			if p != 0:
				if p == by * ROOK or p == by * QUEEN:
					return true
				break
			nr += d[0]
			nc += d[1]
	return false


## Is the king of `side` in check?
func side_in_check(side: int) -> bool:
	return is_attacked(ksq[_ci(side)], -side)


func in_check() -> bool:
	return side_in_check(turn)


# ------------------------------------------------------------------ move generation

func _add_pawn(out: PackedInt32Array, from: int, to: int, promo: bool) -> void:
	if promo:
		for pt in [QUEEN, ROOK, BISHOP, KNIGHT]:
			out.append(from | (to << 6) | (int(pt) << 12))
	else:
		out.append(from | (to << 6))


## Pseudo-legal moves of the side to move (may leave the own king in check). `only_captures` = captures and promotions only (search).
func pseudo_moves(only_captures: bool = false) -> PackedInt32Array:
	var out := PackedInt32Array()
	var us := turn
	for sq in 64:
		var p := board[sq]
		if p == 0 or (p > 0) != (us == WHITE):
			continue
		var t := absi(p)
		var r := sq >> 3
		var c := sq & 7
		if t == PAWN:
			var dir := -1 if us == WHITE else 1
			var start_r := 6 if us == WHITE else 1
			var promo_r := 0 if us == WHITE else 7
			var nr := r + dir
			if nr < 0 or nr > 7:
				continue
			var to := nr * 8 + c
			if board[to] == 0 and (not only_captures or nr == promo_r):
				_add_pawn(out, sq, to, nr == promo_r)
				if r == start_r and not only_captures:
					var to2 := (nr + dir) * 8 + c
					if board[to2] == 0:
						out.append(sq | (to2 << 6))
			for dc in [-1, 1]:
				var nc: int = c + dc
				if nc < 0 or nc > 7:
					continue
				var cto := nr * 8 + nc
				var q := board[cto]
				if q != 0 and (q > 0) != (us == WHITE):
					_add_pawn(out, sq, cto, nr == promo_r)
				elif q == 0 and cto == ep:
					out.append(sq | (cto << 6))
		elif t == KNIGHT or t == KING:
			var dirs: Array = KNIGHT_D if t == KNIGHT else KING_D
			for d in dirs:
				var nr: int = r + d[0]
				var nc: int = c + d[1]
				if nr < 0 or nr > 7 or nc < 0 or nc > 7:
					continue
				var to := nr * 8 + nc
				var q := board[to]
				if q == 0:
					if not only_captures:
						out.append(sq | (to << 6))
				elif (q > 0) != (us == WHITE):
					out.append(sq | (to << 6))
		else:
			var dirs: Array = BISHOP_D if t == BISHOP else (ROOK_D if t == ROOK else KING_D)
			for d in dirs:
				var nr: int = r + d[0]
				var nc: int = c + d[1]
				while nr >= 0 and nr < 8 and nc >= 0 and nc < 8:
					var to := nr * 8 + nc
					var q := board[to]
					if q == 0:
						if not only_captures:
							out.append(sq | (to << 6))
					else:
						if (q > 0) != (us == WHITE):
							out.append(sq | (to << 6))
						break
					nr += d[0]
					nc += d[1]
	if not only_captures:
		_gen_castling(out)
	return out


func _gen_castling(out: PackedInt32Array) -> void:
	if turn == WHITE:
		if (castling & (CASTLE_WK | CASTLE_WQ)) == 0 or board[60] != KING or side_in_check(WHITE):
			return
		if (castling & CASTLE_WK) != 0 and board[61] == 0 and board[62] == 0 and board[63] == ROOK \
				and not is_attacked(61, BLACK) and not is_attacked(62, BLACK):
			out.append(60 | (62 << 6))
		if (castling & CASTLE_WQ) != 0 and board[59] == 0 and board[58] == 0 and board[57] == 0 and board[56] == ROOK \
				and not is_attacked(59, BLACK) and not is_attacked(58, BLACK):
			out.append(60 | (58 << 6))
	else:
		if (castling & (CASTLE_BK | CASTLE_BQ)) == 0 or board[4] != -KING or side_in_check(BLACK):
			return
		if (castling & CASTLE_BK) != 0 and board[5] == 0 and board[6] == 0 and board[7] == -ROOK \
				and not is_attacked(5, WHITE) and not is_attacked(6, WHITE):
			out.append(4 | (6 << 6))
		if (castling & CASTLE_BQ) != 0 and board[3] == 0 and board[2] == 0 and board[1] == 0 and board[0] == -ROOK \
				and not is_attacked(3, WHITE) and not is_attacked(2, WHITE):
			out.append(4 | (2 << 6))


func legal_moves() -> PackedInt32Array:
	var out := PackedInt32Array()
	for m in pseudo_moves():
		make(m)
		if not side_in_check(-turn):  # after make() `turn` is the opponent; the mover is -turn
			out.append(m)
		unmake()
	return out


## Legal moves that start on `sq`.
func legal_moves_from(sq: int) -> PackedInt32Array:
	var out := PackedInt32Array()
	for m in legal_moves():
		if (m & 63) == sq:
			out.append(m)
	return out


# ------------------------------------------------------------------ make / unmake

func make(m: int) -> void:
	var from := m & 63
	var to := (m >> 6) & 63
	var promo := (m >> 12) & 7
	var p := board[from]
	var t := absi(p)
	var us := turn
	var cap := board[to]
	var ep_capture := 0
	if t == PAWN and to == ep and cap == 0 and (from & 7) != (to & 7):
		var cap_sq := (from & 56) | (to & 7)  # the pawn that just moved two squares stands beside the capturer
		cap = board[cap_sq]
		board[cap_sq] = 0
		ep_capture = 1
	_undo.append([m, cap, castling, ep, halfmove, ep_capture])
	board[to] = p
	board[from] = 0
	if promo != 0:
		board[to] = us * promo
	if t == KING:
		ksq[_ci(us)] = to
		if absi((to & 7) - (from & 7)) == 2:  # castling: the rook jumps over the king
			if to > from:
				board[from + 1] = board[from + 3]
				board[from + 3] = 0
			else:
				board[from - 1] = board[from - 4]
				board[from - 4] = 0
	castling &= _castle_mask(from) & _castle_mask(to)
	ep = -1
	if t == PAWN and absi(to - from) == 16:
		ep = (from + to) >> 1
	halfmove = 0 if (t == PAWN or cap != 0) else halfmove + 1
	if us == BLACK:
		fullmove += 1
	turn = -us


func unmake() -> void:
	var e: Array = _undo.pop_back()
	var m: int = e[0]
	var cap: int = e[1]
	var from := m & 63
	var to := (m >> 6) & 63
	var promo := (m >> 12) & 7
	turn = -turn
	var us := turn
	var p := board[to]
	if promo != 0:
		p = us * PAWN
	board[from] = p
	if int(e[5]) == 1:
		board[to] = 0
		board[(from & 56) | (to & 7)] = cap
	else:
		board[to] = cap
	if absi(p) == KING:
		ksq[_ci(us)] = from
		if absi((to & 7) - (from & 7)) == 2:
			if to > from:
				board[from + 3] = board[from + 1]
				board[from + 1] = 0
			else:
				board[from - 4] = board[from - 1]
				board[from - 1] = 0
	castling = e[2]
	ep = e[3]
	halfmove = e[4]
	if us == BLACK:
		fullmove -= 1


## make() that also records the position for threefold repetition (use for real game moves).
func play(m: int) -> void:
	make(m)
	if track_keys:
		_keys.append(position_key())


func undo() -> void:
	unmake()
	if track_keys and not _keys.is_empty():
		_keys.pop_back()


func history_size() -> int:
	return _undo.size()


## The move made last (-1 if none).
func last_move() -> int:
	if _undo.is_empty():
		return -1
	return int((_undo[_undo.size() - 1] as Array)[0])


## Piece captured by the last move (0 if none).
func last_captured() -> int:
	if _undo.is_empty():
		return 0
	return int((_undo[_undo.size() - 1] as Array)[1])


# ------------------------------------------------------------------ result

func position_key() -> String:
	var bytes := PackedByteArray()
	bytes.resize(64)
	for i in 64:
		bytes[i] = board[i] + 6
	return "%s|%d|%d|%d" % [bytes.hex_encode(), turn, castling, _ep_for_key()]


## The en passant square only counts for repetition when a pawn could really take there.
func _ep_for_key() -> int:
	if ep < 0:
		return -1
	var row := (ep >> 3) + (1 if turn == WHITE else -1)  # row of the pawns that may capture
	var col := ep & 7
	for dc in [-1, 1]:
		var nc: int = col + dc
		if nc >= 0 and nc < 8 and row >= 0 and row < 8 and board[row * 8 + nc] == turn * PAWN:
			return ep
	return -1


func repetition_count() -> int:
	if _keys.is_empty():
		return 1
	var last: String = _keys[_keys.size() - 1]
	var n := 0
	for k in _keys:
		if k == last:
			n += 1
	return n


func insufficient_material() -> bool:
	var minors: Array = []  # [type, square]
	for sq in 64:
		var t := absi(board[sq])
		if t == 0 or t == KING:
			continue
		if t != KNIGHT and t != BISHOP:
			return false  # a pawn, rook or queen can always mate
		minors.append([t, sq])
	if minors.size() <= 1:
		return true  # K vs K, K + minor vs K
	for mn in minors:
		if mn[0] != BISHOP:
			return false
	var shade := -1  # all bishops on one colour of square: nobody can mate
	for mn in minors:
		var s: int = ((int(mn[1]) >> 3) + (int(mn[1]) & 7)) & 1
		if shade == -1:
			shade = s
		elif shade != s:
			return false
	return true


## {"over": bool, "winner": WHITE | BLACK | 0, "reason": String}
func outcome() -> Dictionary:
	if legal_moves().is_empty():
		if in_check():
			return {"over": true, "winner": -turn, "reason": "Checkmate"}
		return {"over": true, "winner": 0, "reason": "Stalemate"}
	if insufficient_material():
		return {"over": true, "winner": 0, "reason": "Insufficient material"}
	if halfmove >= 100:
		return {"over": true, "winner": 0, "reason": "50-move rule"}
	if repetition_count() >= 3:
		return {"over": true, "winner": 0, "reason": "Threefold repetition"}
	return {"over": false, "winner": 0, "reason": ""}


# ------------------------------------------------------------------ notation

## Standard algebraic notation of `m`, which must be a legal move of the CURRENT position (call it before play()).
func san(m: int) -> String:
	var from := m & 63
	var to := (m >> 6) & 63
	var promo := (m >> 12) & 7
	var t := absi(board[from])
	var s := ""
	if t == KING and absi((to & 7) - (from & 7)) == 2:
		s = "O-O" if to > from else "O-O-O"
	else:
		var is_cap := board[to] != 0 or (t == PAWN and (from & 7) != (to & 7))
		if t == PAWN:
			if is_cap:
				s += FILES[from & 7] + "x"
			s += sq_name(to)
			if promo != 0:
				s += "=" + String(LETTERS[promo])
		else:
			s += String(LETTERS[t])
			var ambiguous := false
			var same_file := false
			var same_rank := false
			for o in legal_moves():
				var of := o & 63
				if o != m and ((o >> 6) & 63) == to and of != from and absi(board[of]) == t:
					ambiguous = true
					if (of & 7) == (from & 7):
						same_file = true
					if (of >> 3) == (from >> 3):
						same_rank = true
			if ambiguous:
				if not same_file:
					s += FILES[from & 7]
				elif not same_rank:
					s += str(8 - (from >> 3))
				else:
					s += sq_name(from)
			if is_cap:
				s += "x"
			s += sq_name(to)
	make(m)
	if in_check():
		s += "#" if legal_moves().is_empty() else "+"
	unmake()
	return s


## Counts the leaf nodes of the legal move tree (rules test: the well-known perft numbers).
func perft(depth: int) -> int:
	if depth == 0:
		return 1
	var n := 0
	for m in legal_moves():
		make(m)
		n += perft(depth - 1)
		unmake()
	return n

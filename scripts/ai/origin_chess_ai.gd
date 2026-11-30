class_name OriginChessAI
extends RefCounted
## Computer opponent of Origin Chess: alpha-beta search (negamax) with a quiescence search, check extensions, MVV-LVA move
## ordering and a material + piece-square evaluation. Three levels:
##   easy   - looks one move ahead, plays a random move now and then
##   normal - two plies + captures, a little noise
##   hard   - iterative deepening to 5 plies within a time budget
## think() works on a copy() of the game, so it can run on a Thread.

const MATE := 100000
const VAL := [0, 100, 320, 330, 500, 900, 0]
const LEVELS := {
	"easy": {"depth": 1, "ms": 300, "noise": 70, "blunder": 0.22},
	"normal": {"depth": 2, "ms": 900, "noise": 18, "blunder": 0.0},
	"hard": {"depth": 5, "ms": 2500, "noise": 0, "blunder": 0.0},
}

static var PST_PAWN := PackedInt32Array([
	0, 0, 0, 0, 0, 0, 0, 0,
	50, 50, 50, 50, 50, 50, 50, 50,
	10, 10, 20, 30, 30, 20, 10, 10,
	5, 5, 10, 25, 25, 10, 5, 5,
	0, 0, 0, 20, 20, 0, 0, 0,
	5, -5, -10, 0, 0, -10, -5, 5,
	5, 10, 10, -20, -20, 10, 10, 5,
	0, 0, 0, 0, 0, 0, 0, 0])
static var PST_KNIGHT := PackedInt32Array([
	-50, -40, -30, -30, -30, -30, -40, -50,
	-40, -20, 0, 0, 0, 0, -20, -40,
	-30, 0, 10, 15, 15, 10, 0, -30,
	-30, 5, 15, 20, 20, 15, 5, -30,
	-30, 0, 15, 20, 20, 15, 0, -30,
	-30, 5, 10, 15, 15, 10, 5, -30,
	-40, -20, 0, 5, 5, 0, -20, -40,
	-50, -40, -30, -30, -30, -30, -40, -50])
static var PST_BISHOP := PackedInt32Array([
	-20, -10, -10, -10, -10, -10, -10, -20,
	-10, 0, 0, 0, 0, 0, 0, -10,
	-10, 0, 5, 10, 10, 5, 0, -10,
	-10, 5, 5, 10, 10, 5, 5, -10,
	-10, 0, 10, 10, 10, 10, 0, -10,
	-10, 10, 10, 10, 10, 10, 10, -10,
	-10, 5, 0, 0, 0, 0, 5, -10,
	-20, -10, -10, -10, -10, -10, -10, -20])
static var PST_ROOK := PackedInt32Array([
	0, 0, 0, 0, 0, 0, 0, 0,
	5, 10, 10, 10, 10, 10, 10, 5,
	-5, 0, 0, 0, 0, 0, 0, -5,
	-5, 0, 0, 0, 0, 0, 0, -5,
	-5, 0, 0, 0, 0, 0, 0, -5,
	-5, 0, 0, 0, 0, 0, 0, -5,
	-5, 0, 0, 0, 0, 0, 0, -5,
	0, 0, 0, 5, 5, 0, 0, 0])
static var PST_QUEEN := PackedInt32Array([
	-20, -10, -10, -5, -5, -10, -10, -20,
	-10, 0, 0, 0, 0, 0, 0, -10,
	-10, 0, 5, 5, 5, 5, 0, -10,
	-5, 0, 5, 5, 5, 5, 0, -5,
	0, 0, 5, 5, 5, 5, 0, -5,
	-10, 5, 5, 5, 5, 5, 0, -10,
	-10, 0, 5, 0, 0, 0, 0, -10,
	-20, -10, -10, -5, -5, -10, -10, -20])
static var PST_KING_MID := PackedInt32Array([
	-30, -40, -40, -50, -50, -40, -40, -30,
	-30, -40, -40, -50, -50, -40, -40, -30,
	-30, -40, -40, -50, -50, -40, -40, -30,
	-30, -40, -40, -50, -50, -40, -40, -30,
	-20, -30, -30, -40, -40, -30, -30, -20,
	-10, -20, -20, -20, -20, -20, -20, -10,
	20, 20, 0, 0, 0, 0, 20, 20,
	20, 30, 10, 0, 0, 10, 30, 20])
static var PST_KING_END := PackedInt32Array([
	-50, -40, -30, -20, -20, -30, -40, -50,
	-30, -20, -10, 0, 0, -10, -20, -30,
	-30, -10, 20, 30, 30, 20, -10, -30,
	-30, -10, 30, 40, 40, 30, -10, -30,
	-30, -10, 30, 40, 40, 30, -10, -30,
	-30, -10, 20, 30, 30, 20, -10, -30,
	-30, -30, 0, 0, 0, 0, -30, -30,
	-50, -30, -30, -30, -30, -30, -30, -50])

var _nodes: int = 0
var _deadline: int = 0
var _timed: bool = false
var _aborted: bool = false


## Stops a search that is running on another thread (the screen was closed); think() then returns the best move found so far.
func abort() -> void:
	_aborted = true


## Best move for the side to move (0 if there is no legal move). Works on `game` itself: pass game.copy() from a Thread.
func think(game: OriginChess, level: String) -> int:
	var moves := game.legal_moves()
	if moves.is_empty():
		return 0
	if moves.size() == 1:
		return moves[0]
	var cfg: Dictionary = LEVELS.get(level, LEVELS["normal"])
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	if float(cfg["blunder"]) > 0.0 and rng.randf() < float(cfg["blunder"]):
		return moves[rng.randi() % moves.size()]
	var ordered := _order(game, moves)
	var best: int = ordered[0]
	_nodes = 0
	_aborted = false
	_timed = false
	_deadline = Time.get_ticks_msec() + int(cfg["ms"])
	var noise := int(cfg["noise"])
	for depth in range(1, int(cfg["depth"]) + 1):
		_timed = depth > 1  # the first iteration always completes: there is always a move to play
		var best_here := -1
		var best_score := -MATE * 2
		var alpha := -MATE * 2
		for m in ordered:
			game.make(m)
			# with noise every root score must be exact: a narrowed window returns bounds, and noise on a bound could beat the best move
			var sc := -_search(game, depth - 1, -MATE * 2, -alpha if noise == 0 else MATE * 2, 1)
			game.unmake()
			if _aborted:
				break
			if noise > 0:
				sc += rng.randi_range(-noise, noise)
			if sc > best_score:
				best_score = sc
				best_here = m
				alpha = maxi(alpha, sc)
		if _aborted or best_here == -1:
			break
		best = best_here
		var idx := ordered.find(best)  # the best move of this depth is tried first at the next one
		if idx > 0:
			ordered.remove_at(idx)
			ordered.insert(0, best)
		if best_score >= MATE - 100:
			break  # a forced mate was found
	return best


func _search(pos: OriginChess, depth: int, alpha: int, beta: int, ply: int) -> int:
	_nodes += 1
	if _timed and (_nodes & 511) == 0 and Time.get_ticks_msec() > _deadline:
		_aborted = true
	if _aborted:
		return 0
	var checked := pos.in_check()
	if checked and ply < 8:
		depth += 1
	if depth <= 0:
		return _quiesce(pos, alpha, beta, 0)
	if pos.halfmove >= 100:
		return 0
	var legal := 0
	for m in _order(pos, pos.pseudo_moves()):
		pos.make(m)
		if pos.side_in_check(-pos.turn):
			pos.unmake()
			continue
		legal += 1
		var sc := -_search(pos, depth - 1, -beta, -alpha, ply + 1)
		pos.unmake()
		if _aborted:
			return 0
		if sc >= beta:
			return beta
		if sc > alpha:
			alpha = sc
	if legal == 0:
		return (-MATE + ply) if checked else 0
	return alpha


func _quiesce(pos: OriginChess, alpha: int, beta: int, qd: int) -> int:
	_nodes += 1
	if _timed and (_nodes & 511) == 0 and Time.get_ticks_msec() > _deadline:
		_aborted = true
	if _aborted:
		return 0
	var stand := evaluate(pos)
	if stand >= beta:
		return beta
	if stand > alpha:
		alpha = stand
	if qd >= 6:
		return alpha
	for m in _order(pos, pos.pseudo_moves(true)):
		pos.make(m)
		if pos.side_in_check(-pos.turn):
			pos.unmake()
			continue
		var sc := -_quiesce(pos, -beta, -alpha, qd + 1)
		pos.unmake()
		if _aborted:
			return 0
		if sc >= beta:
			return beta
		if sc > alpha:
			alpha = sc
	return alpha


## Captures of valuable pieces by cheap pieces first, then promotions, then the quiet moves.
func _order(pos: OriginChess, moves: PackedInt32Array) -> Array:
	var keyed := PackedInt64Array()
	for m in moves:
		var from := m & 63
		var to := (m >> 6) & 63
		var promo := (m >> 12) & 7
		var score := 0
		var victim := absi(pos.board[to])
		if victim == 0 and absi(pos.board[from]) == OriginChess.PAWN and (from & 7) != (to & 7):
			victim = OriginChess.PAWN  # en passant
		if victim != 0:
			score = int(VAL[victim]) * 10 - int(VAL[absi(pos.board[from])]) / 10
		if promo != 0:
			score += int(VAL[promo]) * 8
		keyed.append(((score + 50000) << 16) | m)
	keyed.sort()
	var out: Array = []
	for i in range(keyed.size() - 1, -1, -1):
		out.append(int(keyed[i] & 0xFFFF))
	return out


## Score in centipawns from the point of view of the side to move.
func evaluate(pos: OriginChess) -> int:
	var score := 0
	var material := 0  # non-pawn material of both sides, decides between the middlegame and the endgame king table
	for sq in 64:
		var p := pos.board[sq]
		if p == 0:
			continue
		var t := absi(p)
		if t == OriginChess.KING:
			continue
		if t != OriginChess.PAWN:
			material += int(VAL[t])
		if p > 0:
			score += int(VAL[t]) + _pst(t, sq)
		else:
			score -= int(VAL[t]) + _pst(t, sq ^ 56)
	var endgame := material <= 2600
	var wk := pos.ksq[0]
	var bk := pos.ksq[1]
	if endgame:
		score += PST_KING_END[wk] - PST_KING_END[bk ^ 56]
	else:
		score += PST_KING_MID[wk] - PST_KING_MID[bk ^ 56]
	return score if pos.turn == OriginChess.WHITE else -score


func _pst(t: int, sq: int) -> int:
	match t:
		OriginChess.PAWN:
			return PST_PAWN[sq]
		OriginChess.KNIGHT:
			return PST_KNIGHT[sq]
		OriginChess.BISHOP:
			return PST_BISHOP[sq]
		OriginChess.ROOK:
			return PST_ROOK[sq]
		OriginChess.QUEEN:
			return PST_QUEEN[sq]
	return 0

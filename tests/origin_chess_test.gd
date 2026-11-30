extends Node
## Origin Chess: rules (perft numbers of the standard start position and of the "Kiwipete" position), special moves,
## game results, notation and the AI.
## Run: godot --headless --path . res://tests/origin_chess_test.tscn   -> "ORIGIN CHESS TEST RESULT: PASS"

var failures := 0


func check(cond: bool, msg: String) -> void:
	if not cond:
		failures += 1
		push_error("FAIL: " + msg)
	else:
		print("ok  - ", msg)


## Sets a position from a FEN string (tests only).
func _fen(g: OriginChess, fen: String) -> void:
	var parts := fen.split(" ")
	g.board.fill(0)
	var map := {"p": 1, "n": 2, "b": 3, "r": 4, "q": 5, "k": 6}
	var row := 0
	var col := 0
	for ch in parts[0]:
		if ch == "/":
			row += 1
			col = 0
		elif ch.is_valid_int():
			col += int(ch)
		else:
			var t: int = map[ch.to_lower()]
			var v := t if ch == ch.to_upper() else -t
			g.board[row * 8 + col] = v
			if t == 6:
				g.ksq[0 if v > 0 else 1] = row * 8 + col
			col += 1
	g.turn = OriginChess.WHITE if parts[1] == "w" else OriginChess.BLACK
	g.castling = 0
	for ch in parts[2]:
		match ch:
			"K": g.castling |= OriginChess.CASTLE_WK
			"Q": g.castling |= OriginChess.CASTLE_WQ
			"k": g.castling |= OriginChess.CASTLE_BK
			"q": g.castling |= OriginChess.CASTLE_BQ
	g.ep = -1
	if parts[3] != "-":
		g.ep = (8 - int(parts[3][1])) * 8 + "abcdefgh".find(parts[3][0])
	g.halfmove = int(parts[4]) if parts.size() > 4 else 0
	g._undo.clear()


func _mv(g: OriginChess, s: String, promo: int = 0) -> int:
	var f := "abcdefgh".find(s[0]) + (8 - int(s[1])) * 8
	var t := "abcdefgh".find(s[2]) + (8 - int(s[3])) * 8
	return OriginChess.make_move(f, t, promo)


func _ready() -> void:
	_test_perft()
	_test_special_moves()
	_test_results()
	_test_notation()
	_test_ai()
	print("ORIGIN CHESS TEST RESULT: ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
	get_tree().quit(failures)


func _test_perft() -> void:
	var g := OriginChess.new()
	check(g.perft(1) == 20 and g.perft(2) == 400 and g.perft(3) == 8902, "start position perft 1-3 = 20 / 400 / 8902")
	check(g.perft(4) == 197281, "start position perft 4 = 197281")
	var k := OriginChess.new()
	_fen(k, "r3k2r/p1ppqpb1/bn2pnp1/3PN3/1p2P3/2N2Q1p/PPPBBPPP/R3K2R w KQkq - 0 1")
	check(k.perft(1) == 48 and k.perft(2) == 2039 and k.perft(3) == 97862, "Kiwipete (castling, pins, en passant) perft 1-3 = 48 / 2039 / 97862")
	var e := OriginChess.new()
	_fen(e, "8/2p5/3p4/KP5r/1R3p1k/8/4P1P1/8 w - - 0 1")
	check(e.perft(1) == 14 and e.perft(2) == 191 and e.perft(3) == 2812 and e.perft(4) == 43238, "endgame position (en passant pins) perft 1-4 = 14 / 191 / 2812 / 43238")
	var p := OriginChess.new()
	_fen(p, "r3k2r/Pppp1ppp/1b3nbN/nP6/BBP1P3/q4N2/Pp1P2PP/R2Q1RK1 w kq - 0 1")
	check(p.perft(1) == 6 and p.perft(2) == 264 and p.perft(3) == 9467, "promotion position perft 1-3 = 6 / 264 / 9467")
	var before := OriginChess.new().board.duplicate()
	var q := OriginChess.new()
	q.perft(3)
	check(q.board == before and q.turn == OriginChess.WHITE and q.castling == 15 and q.fullmove == 1, "make / unmake restores the position exactly")


func _test_special_moves() -> void:
	var g := OriginChess.new()
	for s in ["e2e4", "a7a6", "e4e5", "d7d5"]:
		g.play(_mv(g, s))
	check(g.ep == _sq("d6"), "a double push opens en passant")
	var ep := _mv(g, "e5d6")
	check(ep in g.legal_moves(), "en passant capture is legal")
	g.play(ep)
	check(g.board[_sq("d5")] == 0 and g.board[_sq("d6")] == OriginChess.PAWN, "en passant removes the passed pawn")
	g.undo()
	check(g.board[_sq("d5")] == -OriginChess.PAWN and g.board[_sq("e5")] == OriginChess.PAWN, "undo of en passant restores both pawns")

	var c := OriginChess.new()
	_fen(c, "r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1")
	var ks := _mv(c, "e1g1")
	var qs := _mv(c, "e1c1")
	check(ks in c.legal_moves() and qs in c.legal_moves(), "both castlings are legal when free")
	c.play(ks)
	check(c.board[_sq("g1")] == OriginChess.KING and c.board[_sq("f1")] == OriginChess.ROOK and c.board[_sq("h1")] == 0, "kingside castling moves the rook")
	check((c.castling & 3) == 0, "castling uses up White's rights")
	c.undo()
	check(c.board[_sq("e1")] == OriginChess.KING and c.board[_sq("h1")] == OriginChess.ROOK and c.castling == 15, "undo of castling restores king, rook and rights")

	var a := OriginChess.new()
	_fen(a, "r3k2r/8/8/8/8/5r2/8/R3K2R w KQkq - 0 1")
	check(not (_mv(a, "e1g1") in a.legal_moves()), "cannot castle through an attacked square")
	var b := OriginChess.new()
	_fen(b, "r3k2r/8/8/8/8/8/4r3/R3K2R w KQkq - 0 1")
	check(not (_mv(b, "e1g1") in b.legal_moves()) and not (_mv(b, "e1c1") in b.legal_moves()), "cannot castle out of check")

	var p := OriginChess.new()
	_fen(p, "4k3/P7/8/8/8/8/8/4K3 w - - 0 1")
	var promos := 0
	for m in p.legal_moves():
		if OriginChess.move_promo(m) != 0:
			promos += 1
	check(promos == 4, "a pawn on the last step has 4 promotions (%d)" % promos)
	p.play(_mv(p, "a7a8", OriginChess.QUEEN))
	check(p.board[_sq("a8")] == OriginChess.QUEEN, "promotion creates the chosen piece")
	p.undo()
	check(p.board[_sq("a7")] == OriginChess.PAWN and p.board[_sq("a8")] == 0, "undo of promotion brings the pawn back")


func _sq(name: String) -> int:
	return "abcdefgh".find(name[0]) + (8 - int(name[1])) * 8


func _test_results() -> void:
	var g := OriginChess.new()
	g.track_keys = true
	g.reset()
	for s in ["f2f3", "e7e5", "g2g4", "d8h4"]:
		g.play(_mv(g, s))
	var o := g.outcome()
	check(bool(o["over"]) and int(o["winner"]) == OriginChess.BLACK and String(o["reason"]) == "Checkmate", "fool's mate is checkmate for Black")

	var s := OriginChess.new()
	_fen(s, "7k/5Q2/6K1/8/8/8/8/8 b - - 0 1")
	var so := s.outcome()
	check(bool(so["over"]) and int(so["winner"]) == 0 and String(so["reason"]) == "Stalemate", "no legal move and no check is stalemate")

	var i := OriginChess.new()
	_fen(i, "8/8/8/4k3/8/8/2B5/4K3 w - - 0 1")
	check(String(i.outcome()["reason"]) == "Insufficient material", "king + bishop vs king is a draw")
	var i2 := OriginChess.new()
	_fen(i2, "8/8/8/4k3/8/8/2R5/4K3 w - - 0 1")
	check(not bool(i2.outcome()["over"]), "king + rook vs king can still be won")

	var r := OriginChess.new()
	r.track_keys = true
	r.reset()
	for n in 2:
		for m in ["g1f3", "g8f6", "f3g1", "f6g8"]:
			r.play(_mv(r, m))
	var ro := r.outcome()
	check(bool(ro["over"]) and String(ro["reason"]) == "Threefold repetition", "the start position a third time is a draw by repetition")
	r.undo()
	check(not bool(r.outcome()["over"]), "undo takes the repetition back")

	var f := OriginChess.new()
	_fen(f, "4k3/8/8/8/8/8/4P3/4K2R w - - 100 80")
	check(String(f.outcome()["reason"]) == "50-move rule", "100 half moves without capture or pawn move is a draw")


func _test_notation() -> void:
	var g := OriginChess.new()
	check(g.san(_mv(g, "e2e4")) == "e4" and g.san(_mv(g, "g1f3")) == "Nf3", "pawn and knight moves")
	var c := OriginChess.new()
	_fen(c, "r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1")
	check(c.san(_mv(c, "e1g1")) == "O-O" and c.san(_mv(c, "e1c1")) == "O-O-O", "castling notation")
	var d := OriginChess.new()
	_fen(d, "4k3/8/8/8/8/8/4K3/R6R w - - 0 1")
	check(d.san(_mv(d, "a1d1")) == "Rad1", "two rooks that can reach the square: file letter added")
	var m := OriginChess.new()
	for s in ["f2f3", "e7e5", "g2g4"]:
		m.play(_mv(m, s))
	check(m.san(_mv(m, "d8h4")) == "Qh4#", "checkmate gets #")
	var p := OriginChess.new()
	_fen(p, "4k3/P7/8/8/8/8/8/4K3 w - - 0 1")
	check(p.san(_mv(p, "a7a8", OriginChess.QUEEN)) == "a8=Q+", "promotion with check: a8=Q+")


func _test_ai() -> void:
	var ai := OriginChessAI.new()
	var m := OriginChess.new()
	_fen(m, "6k1/5ppp/8/8/8/8/5PPP/R5K1 w - - 0 1")
	var mv := ai.think(m, "hard")
	check(OriginChess.sq_name(OriginChess.move_from(mv)) == "a1" and OriginChess.sq_name(OriginChess.move_to(mv)) == "a8", "hard AI finds mate in one (Ra8#)")
	var h := OriginChess.new()
	_fen(h, "4k3/8/8/8/3q4/8/8/3RK3 w - - 0 1")
	var t0 := Time.get_ticks_msec()
	var take := ai.think(h, "normal")
	check(OriginChess.move_to(take) == _sq("d4"), "normal AI takes the hanging queen")
	var start := OriginChess.new()
	var t1 := Time.get_ticks_msec()
	var first := ai.think(start, "hard")
	var ms := Time.get_ticks_msec() - t1
	check(first in start.legal_moves() and ms < 5000, "hard AI answers from the start position in time (%d ms)" % ms)
	for lvl in ["easy", "normal", "hard"]:
		var game := OriginChess.new()
		var ok := true
		for ply in 8:
			var pm := ai.think(game, lvl)
			if pm == 0 or not (pm in game.legal_moves()):
				ok = false
				break
			game.make(pm)
		check(ok, "%s AI plays 8 legal plies" % lvl)
	print("(normal AI capture took %d ms)" % (Time.get_ticks_msec() - t0))

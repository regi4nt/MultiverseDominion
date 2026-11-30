extends Node
## Origin Chess screen: the card in New Match, setup -> game, tapping a piece and a target, the computer's answer, undo,
## promotion choice, resign and back.
## Run: godot --headless --path . res://tests/origin_chess_ui_test.tscn   -> "ORIGIN CHESS UI TEST RESULT: PASS"

var failures := 0


func check(cond: bool, msg: String) -> void:
	if not cond:
		failures += 1
		push_error("FAIL: " + msg)
	else:
		print("ok  - ", msg)


func _sq(name: String) -> int:
	return "abcdefgh".find(name[0]) + (8 - int(name[1])) * 8


func _ready() -> void:
	await _test_card()
	await _test_screen()
	print("ORIGIN CHESS UI TEST RESULT: ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
	get_tree().quit(failures)


func _test_card() -> void:
	var n: Control = load("res://scenes/match_setup/match_setup.tscn").instantiate()
	add_child(n)
	await get_tree().process_frame
	var bc: Control = n._cards_row.get_node("Card_battle_chess")
	var oc: Control = n._cards_row.get_node("Card_origin_chess")
	check(oc.get_index() == bc.get_index() + 1, "the Origin Chess card sits right beside Battle Chess")
	check(not (oc.get_node("Tap") as Button).disabled, "the Origin Chess card is playable")
	check(ResourceLoader.exists(n.ORIGIN_CHESS_SCENE), "the Origin Chess scene exists")
	n.queue_free()
	await get_tree().process_frame


func _test_screen() -> void:
	var s: Control = load("res://scenes/origin_chess/origin_chess.tscn").instantiate()
	add_child(s)
	await get_tree().process_frame
	await get_tree().process_frame
	check(s._state == "setup" and s.find_child("Panel", true, false) != null, "opens on the setup panel")
	check(s._panel_body.find_child("Start", true, false) != null and s._panel_body.find_child("Diff_hard", true, false) != null, "setup has difficulty choices and START")
	s.level = "easy"
	s.side_choice = "white"
	s._start_game()
	await get_tree().process_frame
	check(s._state == "play" and s.player == OriginChess.WHITE and not s._board.flipped, "White game starts, board not flipped")
	s._on_square(_sq("e2"))
	check(s._selected == _sq("e2") and s._board.targets.size() == 2, "tapping e2 selects the pawn and shows 2 targets")
	s._on_square(_sq("e4"))
	check(s.game.board[_sq("e4")] == OriginChess.PAWN and s._log.size() == 1, "tapping e4 plays the move")
	check(s._thinking, "the computer starts thinking")
	var waited := 0
	while s._thinking and waited < 600:
		await get_tree().process_frame
		waited += 1
	check(not s._thinking and s._log.size() == 2 and s.game.turn == OriginChess.WHITE, "the computer answered (%d frames)" % waited)
	s._on_undo()
	await get_tree().process_frame
	check(s._log.is_empty() and s.game.board[_sq("e2")] == OriginChess.PAWN and s.game.turn == OriginChess.WHITE, "Undo takes back my move and the reply")
	s._on_square(_sq("e5"))
	check(s._selected == -1, "tapping an empty square selects nothing")
	s._on_resign()
	check(s._state == "play", "Resign asks first")
	s._dialog.confirmed.emit()
	await get_tree().process_frame
	check(s._state == "over", "confirming Resign ends the game")
	s.queue_free()
	await get_tree().process_frame

	# Black: the board is flipped and the computer opens
	var b: Control = load("res://scenes/origin_chess/origin_chess.tscn").instantiate()
	add_child(b)
	await get_tree().process_frame
	b.level = "easy"
	b.side_choice = "black"
	b._start_game()
	var w := 0
	while b._thinking and w < 600:
		await get_tree().process_frame
		w += 1
	check(b._board.flipped and b.player == OriginChess.BLACK and b._log.size() == 1 and b.game.turn == OriginChess.BLACK, "Black game: board flipped, the computer opened")
	var a8: Rect2 = b._board.square_rect(0)
	var h1: Rect2 = b._board.square_rect(63)
	check(a8.position.x > h1.position.x and a8.position.y > h1.position.y, "flipped board: a8 is at the bottom right")
	check(b._board.square_at(a8.get_center()) == 0, "square_at agrees with square_rect when flipped")
	b.queue_free()
	await get_tree().process_frame

	# promotion: a pawn on the 7th row asks for the piece
	var p: Control = load("res://scenes/origin_chess/origin_chess.tscn").instantiate()
	add_child(p)
	await get_tree().process_frame
	p.side_choice = "white"
	p._start_game()
	p.game.board.fill(0)
	p.game.board[_sq("e1")] = OriginChess.KING
	p.game.ksq[0] = _sq("e1")
	p.game.board[_sq("e8")] = -OriginChess.KING
	p.game.ksq[1] = _sq("e8")
	p.game.board[_sq("a7")] = OriginChess.PAWN
	p.game.castling = 0
	p._on_square(_sq("a7"))
	p._on_square(_sq("a8"))
	check(p.has_node("PromotionDialog") and p.game.board[_sq("a7")] == OriginChess.PAWN, "reaching the last row opens the promotion dialog")
	p.get_node("PromotionDialog").custom_action.emit(&"knight")
	check(p.game.board[_sq("a8")] == OriginChess.KNIGHT, "choosing Knight under-promotes")
	p.queue_free()
	await get_tree().process_frame

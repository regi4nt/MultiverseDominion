extends Node
## Dev helper: renders the Origin Chess hub card and screens to /tmp/shots
## (needs a real renderer: xvfb-run godot --path . res://tests/origin_chess_shots.tscn).

func _ready() -> void:
	OS.low_processor_usage_mode = false
	SaveManager.data = SaveManager.default_data()
	SaveManager.ensure_collection()
	DirAccess.make_dir_recursive_absolute("/tmp/shots")
	for k in {"16x9": Vector2i(1280, 720), "20x9": Vector2i(1600, 720)}:
		var sz: Vector2i = {"16x9": Vector2i(1280, 720), "20x9": Vector2i(1600, 720)}[k]
		var vp := SubViewport.new()
		vp.size = sz
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		add_child(vp)
		var m: Control = load("res://scenes/match_setup/match_setup.tscn").instantiate()
		vp.add_child(m)
		await _shot(vp, "oc_hub_" + k)
		m.get_node("CardsScroll") if false else null
		m._cards_scroll.scroll_horizontal = 400
		await _shot(vp, "oc_hub_scrolled_" + k)
		m.queue_free()
		var s: Control = load("res://scenes/origin_chess/origin_chess.tscn").instantiate()
		vp.add_child(s)
		await _shot(vp, "oc_setup_" + k)
		s.level = "easy"
		s.side_choice = "white"
		s._start_game()
		for mv in ["e2e4", "e7e5", "g1f3", "b8c6", "f1c4", "g8f6"]:
			var f := "abcdefgh".find(mv[0]) + (8 - int(mv[1])) * 8
			var t := "abcdefgh".find(mv[2]) + (8 - int(mv[3])) * 8
			s.game.play(OriginChess.make_move(f, t))
			s._log.append({"san": s.game.san(OriginChess.make_move(f, t)) if false else mv, "cap": 0, "by_player": s.game.turn != s.player})
		s._board.set_last(OriginChess.sq_name(0) .length() * 0 + 21, 36) if false else null
		s._refresh()
		s._on_square(60 - 0)  # select the white king? (e1): shows no targets, just the selection
		s._selected = -1
		s._on_square(52 + 0) if false else null
		await _shot(vp, "oc_game_" + k)
		s._on_square(61)  # f1 bishop is gone: nothing
		s._on_square(62)  # g1 empty
		s._on_square(36 + 8)  # e3? empty
		s._on_square(53)  # f2 pawn
		await _shot(vp, "oc_game_sel_" + k)
		vp.queue_free()
		await get_tree().process_frame
	get_tree().quit()


func _shot(vp: SubViewport, name: String) -> void:
	for i in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	vp.get_texture().get_image().save_png("/tmp/shots/%s.png" % name)

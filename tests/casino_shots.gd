extends Node
## Dev helper: renders the Territory Casino overlay for each game / size to /tmp/shots_casino.
## xvfb-run godot --path . res://tests/casino_shots.tscn

func _shot(vp: SubViewport, name: String, frames: int = 8) -> void:
	for i in range(frames):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute("/tmp/shots_casino")
	vp.get_texture().get_image().save_png("/tmp/shots_casino/%s.png" % name)

func _ready() -> void:
	OS.low_processor_usage_mode = false
	SaveManager.data = SaveManager.default_data()
	SaveManager.ensure_collection()
	GameSession.continent_id = "aetherion"
	GameSession.faction_id = "solvaris"
	GameSession.resume_match = false
	var sizes := {"16x9": Vector2i(1280, 720), "20x9": Vector2i(1600, 720), "4x3": Vector2i(1280, 960)}
	for k in sizes:
		for g in ["coin", "dice", "slots"]:
			var vp := SubViewport.new()
			vp.size = sizes[k]
			vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			add_child(vp)
			var board: Control = load("res://scenes/territory_board/territory_board.tscn").instantiate()
			vp.add_child(board)
			board.tick.stop()
			await get_tree().process_frame
			var ctrl = board.ctrl
			ctrl.current = 0
			ctrl.players[0].is_ai = false
			ctrl._set_pending({"type": "casino", "game": g})
			await _shot(vp, "casino_%s_%s_before" % [g, k])
			if k == "16x9":
				var panel = board._casino_node.find_children("*", "HBoxContainer", true, false)
				var gp = null
				for n in board._casino_node.find_children("*", "", true, false):
					if n.get_script() != null and n.has_method("lock"):
						gp = n
				if gp != null:
					gp._on_play()
					await _shot(vp, "casino_%s_%s_after" % [g, k], 120)
			vp.queue_free()
			await get_tree().process_frame
	get_tree().quit()

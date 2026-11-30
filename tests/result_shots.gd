extends Node
## Dev helper: renders the Battle Chess RESULT screen at several screen sizes to /tmp/shots_result.
## xvfb-run godot --path . res://tests/result_shots.tscn

func _shot(vp: SubViewport, name: String, frames: int = 8) -> void:
	for i in range(frames):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute("/tmp/shots_result")
	vp.get_texture().get_image().save_png("/tmp/shots_result/%s.png" % name)

func _play(b: Control) -> void:
	b._on_auto()
	b._on_start_battle()
	b.timer.stop()
	var n := 0
	while not b.engine.finished and n < 1500:
		b._on_tick()
		n += 1
	var waited := 0.0
	while not b._result_shown and waited < 5.0:
		await get_tree().create_timer(0.1).timeout
		waited += 0.1

func _ready() -> void:
	OS.low_processor_usage_mode = false
	var sizes := {"16x9": Vector2i(1280, 720), "20x9": Vector2i(1600, 720), "4x3": Vector2i(1280, 960)}
	for k in sizes:
		SaveManager.data = SaveManager.default_data()
		SaveManager.ensure_collection()
		GameSession.continent_id = "aetherion"
		GameSession.faction_id = "solvaris"
		var vp := SubViewport.new()
		vp.size = sizes[k]
		vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		add_child(vp)
		var b: Control = load("res://scenes/battle_board/battle_board.tscn").instantiate()
		vp.add_child(b)
		await get_tree().process_frame
		await _play(b)
		await _shot(vp, "result_%s_r1" % k)
		if k == "16x9":  # a later round + the final summary
			b._next_round()
			await _play(b)
			await _shot(vp, "result_%s_r2" % k, 12)
			var guard := 0
			while not b._series_over and guard < 8:  # play on until the run ends: the longest result screen (run summary + wager + buttons)
				b._next_round()
				await _play(b)
				guard += 1
			await _shot(vp, "result_%s_final" % k, 12)
		vp.queue_free()
		await get_tree().process_frame
	get_tree().quit()

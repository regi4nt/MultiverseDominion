extends Node
## Card Hub: the continent filter ("Deck for:") only shows on the Deck tab, and the faction chips of the Deck's Units pool follow it.
## Run: godot --headless --path . res://tests/deck_continent_test.tscn   -> "DECK CONTINENT TEST RESULT: PASS"

var failures := 0


func check(cond: bool, msg: String) -> void:
	if not cond:
		failures += 1
		push_error("FAIL: " + msg)
	else:
		print("ok  - ", msg)


func _chips(coll: Control) -> Array[String]:
	var out: Array[String] = []
	for b in coll._pool_filter_row.get_children():
		out.append((b as Button).text)
	return out


func _ready() -> void:
	var backup: Dictionary = SaveManager.data.duplicate(true)
	SaveManager.data = SaveManager.default_data()
	SaveManager.ensure_collection()
	var open: Array[String] = []
	for c in GameData.continents:  # open every playable continent so each one can be chosen without the "locked" fallback
		if c.get("playable", false):
			SaveManager.unlock_continent(String(c["id"]))
			open.append(String(c["id"]))
	var coll: Control = load("res://scenes/card_collection/card_collection.tscn").instantiate()
	add_child(coll)
	await get_tree().process_frame
	check(coll._deck_cont_pick != null, "the Card Hub has a continent filter")
	for tab in ["lineup", "collection", "info"]:
		coll._show_tab(tab)
		check(not coll._deck_cont_pick.visible and not coll._deck_cont_label.visible, "the continent filter is hidden on the %s tab" % tab)
	coll._show_tab("deck")
	check(coll._deck_cont_pick.visible and coll._deck_cont_label.visible, "the continent filter shows on the Deck tab")
	coll._set_pool_tab("units")
	await get_tree().process_frame
	var seen := {}
	for cid in open:
		coll._on_deck_continent(cid)
		await get_tree().process_frame
		var names: Array[String] = []
		for f in GameData.get_continent(cid).get("factions", []):
			names.append(String(f["name"]))
		var want: Array[String] = ["All"]
		want.append_array(names)
		check(_chips(coll) == want, "%s: the faction chips are the factions of that continent" % cid)
		seen[str(want)] = true
	check(open.size() < 2 or seen.size() == open.size(), "the faction names differ between continents")
	coll.queue_free()
	SaveManager.data = backup
	SaveManager.save_game()
	print("DECK CONTINENT TEST RESULT: ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
	get_tree().quit(failures)

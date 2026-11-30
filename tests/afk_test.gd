extends Node
## AFK Base rules: building / upgrading with coins, production over time, storage cap, collecting, clock safety, save round trip.
## Run: godot --headless --path . res://tests/afk_test.tscn   -> "AFK TEST RESULT: PASS"

var failures := 0


func check(cond: bool, msg: String) -> void:
	if not cond:
		failures += 1
		push_error("FAIL: " + msg)
	else:
		print("ok  - ", msg)


func _ready() -> void:
	var backup: Dictionary = SaveManager.data.duplicate(true)
	SaveManager.data = SaveManager.default_data()
	_test_build_and_upgrade()
	_test_production_and_cap()
	_test_collect()
	_test_clock_and_save()
	await _test_ui()
	SaveManager.data = backup
	SaveManager.save_game()
	print("AFK TEST RESULT: ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
	get_tree().quit(failures)


func _test_build_and_upgrade() -> void:
	check(AfkSystem.level("mine") == 0 and AfkSystem.rate_per_hour("mine") == 0.0, "a new save has no facility built")
	check(AfkSystem.upgrade_cost("mine") == 150, "the Aether Mine costs 150 to build")
	SaveManager.data["wallet"]["coins"] = 100
	check(not AfkSystem.upgrade("mine") and AfkSystem.level("mine") == 0 and SaveManager.coins() == 100, "not enough coins: nothing is built and nothing is paid")
	SaveManager.data["wallet"]["coins"] = 1000
	check(AfkSystem.upgrade("mine", 1000.0) and AfkSystem.level("mine") == 1 and SaveManager.coins() == 850, "building the Mine pays 150 and sets level 1")
	check(AfkSystem.rate_per_hour("mine") == 20.0, "Mine level 1 makes 20 coins per hour")
	check(AfkSystem.upgrade_cost("mine") > 150, "the next level costs more")
	SaveManager.data["afk"]["levels"]["mine"] = AfkSystem.MAX_LEVEL
	check(AfkSystem.upgrade_cost("mine") == -1 and not AfkSystem.upgrade("mine"), "a facility at max level cannot be upgraded")
	SaveManager.data["afk"]["levels"]["mine"] = 1


func _test_production_and_cap() -> void:
	var t0 := 1000.0
	AfkSystem.accrue(t0)
	AfkSystem.accrue(t0 + 3600.0)
	check(AfkSystem.ready_of("mine") == 20, "one hour at level 1 gives 20 coins")
	check(AfkSystem.hold_hours() == 4.0 and AfkSystem.cap_of("mine") == 80.0, "without a Storehouse a stock holds 4 hours (80 coins)")
	AfkSystem.accrue(t0 + 3600.0 * 100.0)
	check(AfkSystem.ready_of("mine") == 80, "the stock stops filling at its cap while the player is away")
	check(AfkSystem.full_in_text("mine") == "Full", "a full stock reads Full")
	SaveManager.data["wallet"]["coins"] = 1000
	check(AfkSystem.upgrade("storage", t0 + 3600.0 * 100.0) and AfkSystem.hold_hours() == 6.0, "the Storehouse adds 2 hours of holding time")
	check(AfkSystem.stock_of("workshop") == 0.0 and AfkSystem.ready_of("hall") == 0, "unbuilt facilities produce nothing")


func _test_collect() -> void:
	var now := 1000.0 + 3600.0 * 100.0
	var before := SaveManager.coins()
	var n := AfkSystem.collect("mine", now)
	check(n == 80 and SaveManager.coins() == before + 80, "collect pays the stock into the wallet")
	check(AfkSystem.collect("mine", now) == 0, "collecting twice pays nothing the second time")
	SaveManager.data["afk"]["levels"]["spire"] = 2
	SaveManager.data["afk"]["levels"]["academy"] = 1
	AfkSystem.accrue(now)
	AfkSystem.accrue(now + 3600.0 * 3.0)  # spire: 1.2 per hour -> 3.6 crystals, academy: 12 xp per hour -> 36
	var crystals := SaveManager.crystals()
	var xp := SaveManager.profile_xp()
	var got := AfkSystem.collect_all(now + 3600.0 * 3.0)
	check(int(got.get("crystals", 0)) == 3 and SaveManager.crystals() == crystals + 3, "Crystal Spire pays whole crystals (3 of 3.6)")
	check(SaveManager.profile_xp() == xp + 36 and int(got.get("xp", 0)) == 36, "War Academy pays Player XP")
	check(AfkSystem.stock_of("spire") > 0.5 and AfkSystem.stock_of("spire") < 0.7, "the fraction of a crystal stays in the stock")


func _test_clock_and_save() -> void:
	AfkSystem.accrue(5000.0)
	var s0 := AfkSystem.stock_of("mine")
	AfkSystem.accrue(1000.0)  # the clock was set back
	check(AfkSystem.stock_of("mine") == s0, "a clock set back gives nothing")
	AfkSystem.accrue(1000.0 + 1800.0)
	check(absf(AfkSystem.stock_of("mine") - (s0 + 10.0)) < 0.01, "after a clock reset production continues from the new time")
	var text := JSON.stringify(SaveManager.data)
	var back = JSON.parse_string(text)
	SaveManager.data = SaveManager.default_data()
	SaveManager._merge(SaveManager.data, back)
	check(AfkSystem.level("mine") == 1 and AfkSystem.level("storage") == 1, "levels survive a save / load round trip")
	check(not AfkSystem.status_line().is_empty(), "the New Match card has a status line")


func _test_ui() -> void:
	SaveManager.data = SaveManager.default_data()
	SaveManager.data["wallet"]["coins"] = 5000
	var n: Control = load("res://scenes/afk_base/afk_base.tscn").instantiate()
	add_child(n)
	await get_tree().process_frame
	check(n._cards.size() == AfkSystem.facilities().size(), "the Facilities screen shows every facility")
	var up: Button = n._cards["mine"]["upgrade"]
	check(not up.disabled and up.text.begins_with("Build"), "an unbuilt facility offers Build")
	up.pressed.emit()
	check(AfkSystem.level("mine") == 1 and (n._cards["mine"]["upgrade"] as Button).text.begins_with("Upgrade"), "pressing Build builds it and the button turns into Upgrade")
	SaveManager.data["afk"]["stock"]["mine"] = 15.0
	n._refresh()
	check(not (n._cards["mine"]["collect"] as Button).disabled and not n._collect_all.disabled, "Collect and Collect All wake up when a stock is ready")
	var before := SaveManager.coins()
	n._collect_all.pressed.emit()
	check(SaveManager.coins() >= before + 15, "Collect All pays the stock")
	n.queue_free()
	var setup: Control = load("res://scenes/match_setup/match_setup.tscn").instantiate()
	add_child(setup)
	await get_tree().process_frame
	check(setup._cards_row.has_node("Card_afk") and (setup._cards_row.get_node("Card_afk") as Control).get_index() == (setup._cards_row.get_node("Card_battle_chess") as Control).get_index() + 1, "the AFK card sits right of Battle Chess")
	setup.queue_free()

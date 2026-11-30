extends Node
## AFK Base rules: building / upgrading with coins, workers (an employed unit card per facility, rarity multiplier, not playable meanwhile),
## production over time, storage cap, collecting, clock safety, save round trip.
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
	SaveManager.ensure_collection()  # the starter unit cards (workers come from the collection)
	_test_build_and_upgrade()
	_test_workers()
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
	check(AfkSystem.rate_per_hour("mine") == 0.0 and not AfkSystem.has_worker("mine"), "a built facility without a worker makes nothing")
	check(AfkSystem.hire("mine", WORKER_COMMON, 1000.0) and AfkSystem.has_worker("mine"), "a unit card can be employed in a built facility")
	check(AfkSystem.rate_per_hour("mine") == 20.0, "Mine level 1 with a Common worker makes 20 coins per hour")
	check(AfkSystem.upgrade_cost("mine") > 150, "the next level costs more")
	SaveManager.data["afk"]["levels"]["mine"] = AfkSystem.MAX_LEVEL
	check(AfkSystem.upgrade_cost("mine") == -1 and not AfkSystem.upgrade("mine"), "a facility at max level cannot be upgraded")
	SaveManager.data["afk"]["levels"]["mine"] = 1


## Unit card ids used as workers: a starter Pawn (common) and, from the card data, one rare and one epic unit (given to the player).
const WORKER_COMMON := "pawn_royal_guard"
const WORKER_COMMON2 := "pawn_sun_squire"
var _rare_id := ""
var _epic_id := ""


func _pick_unit(rarity: String) -> String:
	for u in GameData.cards.get("units", []):
		if String(u.get("rarity", "")) == rarity and String(u.get("chess", "")) != "pawn":
			return String(u["id"])
	return ""


func _test_workers() -> void:
	_rare_id = _pick_unit("rare")
	_epic_id = _pick_unit("epic")
	SaveManager.data["collection"][_rare_id] = 9
	SaveManager.data["collection"][_epic_id] = 9
	SaveManager.data["wallet"]["coins"] = 100000
	check(AfkSystem.is_hired(WORKER_COMMON) and AfkSystem.hired_at(WORKER_COMMON) == "mine", "the employed card knows where it works")
	check(not AfkSystem.hirable_ids().has(WORKER_COMMON) and AfkSystem.hirable_ids().has(_rare_id), "an employed card is not offered for a second job")
	check(not AfkSystem.hire("workshop", _rare_id), "an unbuilt facility cannot employ anybody")
	AfkSystem.upgrade("workshop", 1000.0)
	check(not AfkSystem.hire("workshop", WORKER_COMMON), "a card cannot work in two facilities at once")
	check(not AfkSystem.hire("workshop", "no_such_unit"), "an unknown card cannot be employed")
	check(not AfkSystem.hire("workshop", "champion_solvaris"), "a King / non-unit card cannot be employed")
	# the card is out of the deck / lineup and shows as 0 playable copies
	check(SaveManager.playable_count(WORKER_COMMON) == 0 and SaveManager.owned_count(WORKER_COMMON) > 0, "an employed card is owned but has 0 playable copies")
	check(int(SaveManager.playable_collection().get(WORKER_COMMON, -1)) == 0 and int(SaveManager.playable_collection().get(_rare_id, 0)) == 9, "playable_collection hides only the employed cards")
	var deck := SaveManager.get_deck()
	check(not deck.effective_unit_ids().has(WORKER_COMMON), "an employed card is not part of the deck any more")
	check(not deck.card_list().has(WORKER_COMMON), "none of its copies are in the battle deck")
	# rarity multiplier
	check(AfkSystem.hire("workshop", _rare_id, 1000.0) and absf(AfkSystem.rate_per_hour("workshop") - 6.0 * 1.25) < 0.001, "a Rare worker pays x1.25")
	check(AfkSystem.hire("workshop", _epic_id, 1000.0) and absf(AfkSystem.rate_per_hour("workshop") - 6.0 * 1.6) < 0.001, "an Epic worker pays x1.6 (replacing the Rare one)")
	check(not AfkSystem.is_hired(_rare_id) and AfkSystem.hirable_ids().has(_rare_id), "a replaced worker is free again")
	# dismissing stops the facility, pays the waiting stock and gives the card back
	AfkSystem.accrue(1000.0)
	AfkSystem.accrue(1000.0 + 3600.0)  # 1 h of the Epic worker: 9.6 Fragments
	var frags := SaveManager.fragments()
	check(AfkSystem.dismiss("workshop", 1000.0 + 3600.0) and SaveManager.fragments() == frags + 9, "dismissing pays the stock that was waiting")
	check(AfkSystem.rate_per_hour("workshop") == 0.0 and not AfkSystem.is_hired(_epic_id) and SaveManager.playable_count(_epic_id) == 9, "no worker: the facility stops and the card is playable again")
	check(not AfkSystem.dismiss("workshop"), "dismissing an empty facility does nothing")
	check(AfkSystem.upgrade_cost("workshop") > 0 and AfkSystem.upgrade("workshop", 1000.0 + 3600.0), "a facility without a worker can still be upgraded")
	# the Storehouse only helps with its worker
	AfkSystem.upgrade("storage", 1000.0)
	check(AfkSystem.hold_hours() == AfkSystem.BASE_HOLD_HOURS, "a Storehouse without a worker adds no hold time")
	check(AfkSystem.hire("storage", _rare_id, 1000.0) and absf(AfkSystem.hold_hours() - (4.0 + 2.0 * 1.25)) < 0.001, "the Storehouse with a Rare worker adds 2 x 1.25 hours per level")
	check(AfkSystem.dismiss("storage", 1000.0) and AfkSystem.hold_hours() == AfkSystem.BASE_HOLD_HOURS, "dismissing the Storehouse worker takes the bonus away")
	# a worker card that is not an owned unit card counts as nobody
	SaveManager.data["afk"]["workers"]["workshop"] = "pawn_not_owned_xyz"
	check(not AfkSystem.has_worker("workshop"), "a worker id that is not an owned unit card is ignored")
	# back to the setup the next tests expect: only the Mine (level 1, Common worker), nothing waiting, clock not started
	SaveManager.data["afk"]["workers"].erase("workshop")
	SaveManager.data["afk"]["levels"]["workshop"] = 0
	SaveManager.data["afk"]["levels"]["storage"] = 0
	SaveManager.data["afk"]["stock"] = {}
	SaveManager.data["afk"]["last"] = 0.0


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
	check(AfkSystem.upgrade("storage", t0 + 3600.0 * 100.0), "the Storehouse is built")
	check(AfkSystem.hire("storage", WORKER_COMMON2, t0 + 3600.0 * 100.0) and AfkSystem.hold_hours() == 6.0, "the Storehouse with a Common worker adds 2 hours of holding time")
	check(AfkSystem.stock_of("workshop") == 0.0 and AfkSystem.ready_of("hall") == 0, "unbuilt facilities produce nothing")


func _test_collect() -> void:
	var now := 1000.0 + 3600.0 * 100.0
	var before := SaveManager.coins()
	var n := AfkSystem.collect("mine", now)
	check(n == 80 and SaveManager.coins() == before + 80, "collect pays the stock into the wallet")
	check(AfkSystem.collect("mine", now) == 0, "collecting twice pays nothing the second time")
	SaveManager.data["afk"]["levels"]["spire"] = 2
	SaveManager.data["afk"]["levels"]["academy"] = 1
	SaveManager.data["afk"]["workers"]["spire"] = "pawn_dusk_cutpurse"  # Common workers: x1
	SaveManager.data["afk"]["workers"]["academy"] = "pawn_shade_archer"
	SaveManager.data["collection"]["pawn_dusk_cutpurse"] = 9
	SaveManager.data["collection"]["pawn_shade_archer"] = 9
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
	check(AfkSystem.worker_of("mine") == WORKER_COMMON and AfkSystem.worker_of("storage") == WORKER_COMMON2, "workers survive a save / load round trip")
	check(not AfkSystem.status_line().is_empty(), "the New Match card has a status line")


func _test_ui() -> void:
	SaveManager.data = SaveManager.default_data()
	SaveManager.ensure_collection()
	SaveManager.data["wallet"]["coins"] = 5000
	var n: Control = load("res://scenes/afk_base/afk_base.tscn").instantiate()
	add_child(n)
	await get_tree().process_frame
	check(n._cards.size() == AfkSystem.facilities().size(), "the Facilities screen shows every facility")
	var up: Button = n._cards["mine"]["upgrade"]
	check(not up.disabled and up.text.begins_with("Build"), "an unbuilt facility offers Build")
	up.pressed.emit()
	check(AfkSystem.level("mine") == 1 and (n._cards["mine"]["upgrade"] as Button).text.begins_with("Upgrade"), "pressing Build builds it and the button turns into Upgrade")
	var wb: Button = n._cards["mine"]["worker"]
	check(not wb.disabled and wb.text.contains("none") and (n._cards["spire"]["worker"] as Button).disabled, "a built facility offers a worker, an unbuilt one does not")
	wb.pressed.emit()
	await get_tree().process_frame
	var picker: Node = n.get_node_or_null("WorkerPicker")
	check(picker != null and picker.visible, "tapping Worker opens the unit picker")
	var pick: Button = null
	for b in picker.find_children("*", "Button", true, false):
		if (b as Button).text.begins_with("Royal Guard"):
			pick = b
	check(pick != null, "the picker lists the free unit cards")
	pick.pressed.emit()
	await get_tree().process_frame
	check(AfkSystem.worker_of("mine") == "pawn_royal_guard" and (n._cards["mine"]["worker"] as Button).text.contains("Royal Guard"), "picking a card employs it and the facility shows it")
	check(SaveManager.playable_count("pawn_royal_guard") == 0, "the employed card is no longer playable")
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
	check(setup._cards_row.has_node("Card_afk") and (setup._cards_row.get_node("Card_afk") as Control).get_index() == (setup._cards_row.get_node("Card_origin_chess") as Control).get_index() + 1, "the AFK card sits right of Origin Chess (which is right of Battle Chess)")
	setup.queue_free()

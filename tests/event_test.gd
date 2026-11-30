extends Node
## Events: daily missions (draw, tracking, claim, reset), achievements, hooks, screen, menu button order.
## Run: godot --headless --path . res://tests/event_test.tscn

var failures := 0


func check(cond: bool, msg: String) -> void:
	if not cond:
		failures += 1
		push_error("FAIL: " + msg)
	else:
		print("ok  - ", msg)


func _ready() -> void:
	var saved: Dictionary = SaveManager.data.duplicate(true)
	ChestSystem.time_offset = 0
	SaveManager.data["events"] = {}
	SaveManager.data["wallet"] = {"coins": 0, "fragments": 0, "tickets": 0, "crystals": 0, "chips": 0}

	var ms := EventHub.daily_missions()
	check(ms.size() == 5, "5 daily missions")
	var ids := {}
	for m in ms:
		ids[m["id"]] = true
	check(ids.size() == 5, "no duplicate missions in a day")
	check(str(EventHub.daily_missions().map(func(m): return m["id"])) == str(ms.map(func(m): return m["id"])), "same missions all day")
	var ok_pool := true
	for m in EventHub.MISSION_POOL:
		if not (m["reward"] is Dictionary) or int(m["target"]) < 1:
			ok_pool = false
	check(ok_pool, "pool entries valid")

	# tracking + claim
	var m0: Dictionary = ms[0]
	check(not EventHub.can_claim(m0, true), "not claimable at 0 progress")
	EventHub.track(String(m0["metric"]), int(m0["target"]))
	check(EventHub.is_done(m0, true) and EventHub.can_claim(m0, true), "claimable once the target is reached")
	check(EventHub.claimable_count() >= 1, "badge counts it")
	var r := EventHub.claim(String(m0["id"]), true)
	check(r["ok"] and not EventHub.can_claim(m0, true), "claim pays once")
	var paid := 0
	for k in m0["reward"]:
		if k == "coins":
			paid = int(m0["reward"][k])
	check(SaveManager.coins() == paid, "coins paid")
	check(EventHub.claim(String(m0["id"]), true)["ok"] == false, "no double claim")

	# next day: reset
	ChestSystem.time_offset = 86400
	check(EventHub.metric_value(String(m0["metric"]), true) == 0 and not EventHub.is_claimed(String(m0["id"]), true), "daily progress and claims reset the next day")
	check(EventHub.seconds_to_reset() > 0 and EventHub.seconds_to_reset() <= 86400, "reset countdown")
	ChestSystem.time_offset = 0

	# weekly / monthly / season missions
	SaveManager.data["events"] = {}
	for per in ["weekly", "monthly", "season"]:
		var pm := EventHub.missions(per)
		check(pm.size() == int(EventHub.PERIOD_COUNT[per]), "%s: %d missions" % [per, int(EventHub.PERIOD_COUNT[per])])
		var seen := {}
		for m in pm:
			seen[m["id"]] = true
		check(seen.size() == pm.size(), "%s: no duplicate missions" % per)
		check(str(pm.map(func(m): return m["id"])) == str(EventHub.missions(per).map(func(m): return m["id"])), "%s: same list all period" % per)
		var pool_ok := true
		for m in EventHub._pool_of(per):
			if not (m["reward"] is Dictionary) or int(m["target"]) < 1 or not EventHub.find(String(m["id"]), "daily").is_empty():
				pool_ok = false
		check(pool_ok, "%s: pool entries valid" % per)
		var pm0: Dictionary = pm[0]
		check(not EventHub.can_claim(pm0, per), "%s: not claimable at 0 progress" % per)
		EventHub.track(String(pm0["metric"]), int(pm0["target"]))
		check(EventHub.can_claim(pm0, per), "%s: claimable once the target is reached" % per)
		check(EventHub.claim(String(pm0["id"]), per)["ok"] and not EventHub.can_claim(pm0, per), "%s: claim pays once" % per)
		check(EventHub.claim(String(pm0["id"]), per)["ok"] == false, "%s: no double claim" % per)
		check(EventHub.seconds_to_reset(per) > 0, "%s: reset countdown" % per)
	# a long time later the weekly / monthly / season progress starts over
	var wk0: Dictionary = EventHub.missions("weekly")[0]
	EventHub.track(String(wk0["metric"]), int(wk0["target"]))
	ChestSystem.time_offset = 400 * 86400
	check(EventHub.metric_value(String(wk0["metric"]), "weekly") == 0 and EventHub.metric_value(String(wk0["metric"]), "monthly") == 0 and EventHub.metric_value(String(wk0["metric"]), "season") == 0, "weekly, monthly and season progress reset after the period")
	ChestSystem.time_offset = 0

	# hooks
	SaveManager.data["events"] = {}
	var w0 := int(SaveManager.data["stats"]["wins"])
	SaveManager.record_match(true, 5, 100, "aetherion", false)
	check(EventHub.metric_value("arena_wins", true) == 1 and EventHub.metric_value("wins", true) == 1 and EventHub.metric_value("matches", true) == 1, "Arena win is tracked")
	SaveManager.record_match(true, 5, 100, "aetherion", true)
	check(EventHub.metric_value("arena_wins", true) == 1 and EventHub.metric_value("wins", true) == 2, "Journey win is not an Arena win")
	SaveManager.record_practice(true, "normal")
	check(EventHub.metric_value("chess_wins", true) == 1 and EventHub.metric_value("chess_played", true) == 1, "Battle Chess is tracked")
	ChestSystem.slots()[0] = {"grade": "gold", "start": 1, "ready": 1}
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	ChestSystem.open(0, rng)
	check(EventHub.metric_value("chests", true) == 1 and EventHub.metric_value("gold_chests", false) >= 1, "opening a chest is tracked")
	SaveManager.data["wallet"]["tickets"] = 50
	SaveManager.data["shop"] = {"pity": 0, "pity_rare": 0, "pity_legendary": 0, "pulls": 0}
	var col0: Dictionary = SaveManager.data["collection"].duplicate(true)
	ShopSystem.pull_batch(3, rng)
	check(EventHub.metric_value("pulls", true) == 3, "gacha pulls are tracked")
	SaveManager.data["collection"] = col0

	# achievements
	var a := EventHub.find("a_win1", false)
	check(EventHub.is_done(a, false), "First Blood done after a win (stats based)")
	var cb := SaveManager.coins()
	check(EventHub.claim("a_win1", false)["ok"] and SaveManager.coins() == cb + 100 and EventHub.is_claimed("a_win1", false), "achievement claim pays and sticks")
	check(EventHub.claim("a_win1", false)["ok"] == false, "achievement claimed once")
	SaveManager.data["wallet"]["coins"] = 6000
	check(EventHub.is_done(EventHub.find("a_rich", false), false), "coin threshold achievement reads the wallet")
	check(EventHub.progress(EventHub.find("a_win50", false), false) < 50, "progress is capped at the target")
	var seen := {}
	var dup := false
	for x in EventHub.ACHIEVEMENTS:
		if seen.has(x["id"]):
			dup = true
		seen[x["id"]] = true
	check(not dup, "unique achievement ids")

	# new metrics (state is restored right after)
	var snap: Dictionary = SaveManager.data.duplicate(true)
	check(EventHub.ACHIEVEMENTS.size() >= 36, "achievement list covers the late game (%d)" % EventHub.ACHIEVEMENTS.size())
	check(EventHub.metric_value("continents", false) == (SaveManager.data["unlocked_continents"] as Array).size(), "continents metric reads the unlocked list")
	for cid in ["arcanum", "machina", "sylvaris", "drakmor", "thalassia", "eclipsia"]:
		SaveManager.unlock_continent(cid)
	check(EventHub.is_done(EventHub.find("a_cont7", false), false), "all 7 continents open -> World Walker done")
	check(not EventHub.is_done(EventHub.find("a_tutorial", false), false), "Tutorial achievement starts open")
	SaveManager.data["profile"]["tutorial_done"] = true
	check(EventHub.is_done(EventHub.find("a_tutorial", false), false), "Tutorial achievement reads the profile")
	SaveManager.data["journey_wins"] = {"aetherion": ["solvaris", "nocthyr", "valdoria", "elarion"]}
	check(EventHub.is_done(EventHub.find("a_faction4", false), false), "4 factions won on one continent -> Faction Master done")
	SaveManager.data["trading"]["realized"] = 1500
	check(EventHub.is_done(EventHub.find("a_trade1000", false), false), "Trading profit achievement reads the realized profit")
	var cards0 := EventHub.metric_value("cards", false)
	SaveManager.data["collection"]["champion_nocthyr"] = 3
	check(EventHub.metric_value("kings_b3", false) >= 1 and EventHub.is_done(EventHub.find("a_kingb3", false), false), "a King at B3 -> Royal Ascension done")
	check(cards0 > 0 and EventHub.metric_value("cards", false) >= cards0, "card count metric")
	var hw0 := EventHub.metric_value("hard_wins", false)
	SaveManager.record_match(true, 5, 100, "aetherion", false, "", {}, "hard")
	SaveManager.record_match(true, 5, 100, "aetherion", false, "", {}, "normal")
	check(EventHub.metric_value("hard_wins", false) == hw0 + 1, "only Hard wins count for Hard Mode")
	# lifetime counters of the human seat: tracked in the match / Shop, never for an AI seat or the tutorial
	var tm := MatchController.new()
	tm.setup({"continent_id": "aetherion", "faction_id": "solvaris", "difficulty": "normal", "ai_count": 3, "seed": 21})
	var dw0 := EventHub.metric_value("duel_wins", false)
	tm._track_human(tm.players[1], "duel_wins")
	check(EventHub.metric_value("duel_wins", false) == dw0, "an AI seat never counts for achievements")
	tm._track_human(tm.players[0], "duel_wins")
	check(EventHub.metric_value("duel_wins", false) == dw0 + 1, "a Duel won by the human counts")
	var mw0 := EventHub.metric_value("monsters_won", false)
	var mon_id := String(GameData.get_monsters("aetherion")[0]["id"])
	tm._monster_fight_result(tm.players[0], tm.tiles[1], mon_id, false, 3)
	check(EventHub.metric_value("monsters_won", false) == mw0, "a lost monster fight does not count")
	tm._monster_fight_result(tm.players[0], tm.tiles[1], mon_id, true, 3)
	check(EventHub.metric_value("monsters_won", false) == mw0 + 1, "a won monster fight counts")
	var tr0 := EventHub.metric_value("treasures", false)
	var mi0 := EventHub.metric_value("mines", false)
	var found_t := false
	var found_m := false
	for e in tm.deposits:
		var kind := String(GameData.get_deposit(String(e["id"])).get("kind", ""))
		if (kind == "treasure" and not found_t) or (kind == "mine" and not found_m):
			tm._find_deposit(tm.players[0], tm.tiles[int(e["tile"])])
			found_t = found_t or kind == "treasure"
			found_m = found_m or kind == "mine"
	check(found_t and found_m and EventHub.metric_value("treasures", false) == tr0 + 1 and EventHub.metric_value("mines", false) == mi0 + 1, "treasures and mines found by the human count")
	var tt := MatchController.new()
	tt.setup({"continent_id": "aetherion", "faction_id": "solvaris", "difficulty": "normal", "ai_count": 3, "seed": 21, "tutorial": true})
	tt._track_human(tt.players[0], "duel_wins")
	check(EventHub.metric_value("duel_wins", false) == dw0 + 1, "the tutorial never counts")
	SaveManager.add_currency("chips", 100000)
	var grng := RandomNumberGenerator.new()
	grng.seed = 7
	var gw0 := EventHub.metric_value("gamble_wins", false)
	var jp0 := EventHub.metric_value("jackpots", false)
	var wins := 0
	var jacks := 0
	for i in range(80):
		var gr := ShopSystem.gamble("slots", "", ShopSystem.GAMBLE_MIN, grng)
		if bool(gr["win"]):
			wins += 1
		if String(gr["detail"].get("kind", "")) == "jackpot":
			jacks += 1
	check(wins > 0 and EventHub.metric_value("gamble_wins", false) == gw0 + wins and EventHub.metric_value("jackpots", false) == jp0 + jacks, "Shop Gamble wins and jackpots are tracked (%d / %d)" % [wins, jacks])
	check(EventHub.ACHIEVEMENTS.size() >= 50, "tier 2 achievements are in the list (%d)" % EventHub.ACHIEVEMENTS.size())
	SaveManager.data = snap

	# titles: every achievement unlocks one, with a buff that the game knows
	var titles := {}
	var buffs_ok := true
	for x in EventHub.ACHIEVEMENTS:
		titles[String(x.get("title", ""))] = true
		if String(x.get("title", "")) == "" or (x.get("buff", {}) as Dictionary).is_empty():
			buffs_ok = false
		for k in (x.get("buff", {}) as Dictionary):
			if not TitleSystem.BUFF_KEYS.has(String(k)) or int(x["buff"][k]) <= 0:
				buffs_ok = false
	check(buffs_ok and titles.size() == EventHub.ACHIEVEMENTS.size(), "every achievement has its own title with a valid buff")
	check(TitleSystem.equipped_id() == "a_win1" and SaveManager.profile_title() == "Bloodied", "the first claimed title is worn at once")
	check(SaveManager.rank_title() == XpSystem.title(SaveManager.profile_level()), "the level rank stays available")
	check(TitleSystem.buff_value("start_gold") == 25 and is_equal_approx(TitleSystem.mult("coins_pct"), 1.0), "buff values of the worn title")
	check(TitleSystem.buff_text(TitleSystem.buff()) == "+25 starting gold", "buff text")
	check(not TitleSystem.equip("a_win50") and TitleSystem.equipped_id() == "a_win1", "a title that is not unlocked cannot be worn")
	var wins0 := int(SaveManager.data["stats"]["wins"])
	SaveManager.data["stats"]["wins"] = 10
	check(EventHub.claim("a_win10", false)["title"] == "Veteran" and TitleSystem.equipped_id() == "a_win1", "a later title is unlocked but not worn automatically")
	SaveManager.data["stats"]["wins"] = wins0
	check(TitleSystem.unlocked_defs().size() == 2, "two titles unlocked")
	TitleSystem.unequip()
	check(TitleSystem.equipped_id() == "" and TitleSystem.buff().is_empty() and SaveManager.profile_title() == SaveManager.rank_title(), "no title worn: the level rank shows and there is no buff")
	SaveManager.record_match(true, 5, 100, "aetherion", false)
	var reward_plain := SaveManager.last_reward
	check(TitleSystem.equip("a_win10"), "wear a claimed title")
	SaveManager.record_match(true, 5, 100, "aetherion", false)
	check(SaveManager.last_reward == int(round(float(ShopSystem.win_reward("normal")) * 1.03)) and SaveManager.last_reward > reward_plain, "Veteran: +3% Aether Coins from a match")
	SaveManager.data["profile"]["title_id"] = "a_win50"  # a saved id whose achievement is not claimed does nothing
	check(TitleSystem.equipped_id() == "" and TitleSystem.mult("coins_pct") == 1.0, "a saved title that is not unlocked is ignored")
	TitleSystem.equip("a_win1")
	var mc := MatchController.new()
	mc.setup({"continent_id": "aetherion", "faction_id": "solvaris", "difficulty": "normal", "ai_count": 3, "seed": 11})
	var mc0 := MatchController.new()
	TitleSystem.unequip()
	mc0.setup({"continent_id": "aetherion", "faction_id": "solvaris", "difficulty": "normal", "ai_count": 3, "seed": 11})
	check(mc.players[0].gold == mc0.players[0].gold + 25 and mc.players[1].gold == mc0.players[1].gold, "Bloodied: +25 starting gold for the human only")
	var kc := _king_cfg(0, 0)
	var kc_buff := _king_cfg(10, 20)
	var e0 := BattleEngine.new()
	e0.setup(kc)
	var e1 := BattleEngine.new()
	e1.setup(kc_buff)
	var k0: BattleUnit = e0.kings[0]
	var k1: BattleUnit = e1.kings[0]
	check(k1.max_hp > k0.max_hp and k1.base_atk > k0.base_atk, "King HP / ATK title buff raises our King")
	check((e1.kings[1] as BattleUnit).max_hp == (e0.kings[1] as BattleUnit).max_hp, "the enemy King is not buffed")

	# JSON round trip
	var back: Dictionary = JSON.parse_string(JSON.stringify(SaveManager.data))
	SaveManager.data["events"] = back["events"]
	check(EventHub.is_claimed("a_win1", false), "events survive save and load")

	# screen
	var screen: Control = load("res://scenes/events/events.tscn").instantiate()
	add_child(screen)
	await get_tree().process_frame
	check(screen._tab_buttons.keys() == ["mission", "achievement", "chest"], "three tabs: Mission, Achievement, Chests")
	check(screen._lists["mission"].get_child_count() == 4 + 5 + 5 + 5 + 5 and screen._section_heads.size() == 4, "Mission tab: Daily, Weekly, Monthly and Season sections in one list (4 headers + 20 missions)")
	screen._show_tab("achievement")
	await get_tree().process_frame
	var ach_rows := 0
	for g in screen._lists["achievement"].get_children():
		ach_rows += (g.get_child(1) as Control).get_child_count()
	check(ach_rows == EventHub.ACHIEVEMENTS.size() and screen._lists["achievement"].get_child_count() == EventHub.ACHIEVEMENT_CATEGORIES.size() - 1 and screen._lists["achievement"].get_parent().visible and not screen._lists["mission"].get_parent().visible, "Achievement tab lists all achievements")
	var in_other := 0
	for ad in EventHub.ACHIEVEMENTS:
		if EventHub.category_of(ad) == "other":
			in_other += 1
	check(in_other == 0 and EventHub.category_of(EventHub.find("a_rich", false)) == "wealth" and EventHub.category_of(EventHub.find("a_duel10", false)) == "territory", "every achievement sits in a real group")
	var g0: Node = screen._lists["achievement"].get_child(0)
	var body0 := g0.get_child(1) as Control
	var was_open := body0.visible
	(g0.get_child(0) as Button).pressed.emit()
	check(body0.visible != was_open and bool(screen._collapsed[String(g0.get_meta("category"))]) == was_open, "a group header folds and unfolds its list")
	(g0.get_child(0) as Button).pressed.emit()
	check(body0.visible == was_open, "folding twice restores the group")
	var before := SaveManager.coins()
	screen._on_claim("a_rich", false)
	check(EventHub.is_claimed("a_rich", false) and SaveManager.currency("crystals") >= 2, "claiming from the screen works")
	screen.queue_free()
	await get_tree().process_frame

	# menu: Events sits right above Shop
	var menu: Control = load("res://scenes/main_menu/main_menu.tscn").instantiate()
	add_child(menu)
	await get_tree().process_frame
	var names: Array[String] = []
	for b in menu.find_children("*", "Button", true, false):
		names.append((b as Button).text)
	var ei := -1
	for i in range(names.size()):
		if names[i].begins_with("Events"):
			ei = i
	check(ei >= 0 and names[ei + 1] == "Shop", "Events button sits directly above Shop (%s)" % str(names))
	menu.queue_free()

	ChestSystem.time_offset = 0
	SaveManager.data = saved
	SaveManager.save_game()
	print("EVENT TEST RESULT: ", "PASS" if failures == 0 else "FAIL (%d)" % failures)
	get_tree().quit(failures)


func _king_cfg(hp_pct: int, atk_pct: int) -> Dictionary:
	var prep := BattlePrep.new(Deck.create_default(), RandomNumberGenerator.new(), 0, 0, 1)
	var own := prep.to_side_cfg("champion_solvaris", [])
	own["title_king_hp_pct"] = hp_pct
	own["title_king_atk_pct"] = atk_pct
	return {"seed": 5, "ai_supports": [false, false], "manual_king": [true, false], "sides": [own, prep.to_side_cfg("champion_nocthyr", [])]}

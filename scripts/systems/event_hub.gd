class_name EventHub
extends RefCounted
## Events screen rules: Missions per period and permanent Achievements.
## Periods: "daily" (5 missions, resets at local midnight), "weekly" (5, resets Monday 00:00), "monthly" (5, resets on the 1st) and
## "season" (5, a season is a calendar quarter: Jan-Mar, Apr-Jun, Jul-Sep, Oct-Dec). Each draws from its own pool, seeded by the period.
## Progress is counted by `track(metric, n)` calls from the game (matches, chests, gacha ...). Rewards are claimed by hand.
## Functions that take `period` accept "daily" / "weekly" / "monthly" / "season" / "ach" (Achievements); the old bool still works (true = daily, false = ach).
## State: SaveManager.data["events"] = {"day", "daily": {metric: n}, "claimed": [mission ids], "life": {metric: n}, "ach_claimed": [ids],
## "per": {"weekly" | "monthly" | "season": {"key", "counts": {metric: n}, "claimed": [mission ids]}}}.

const DAILY_COUNT := 5
const PERIODS: Array[String] = ["daily", "weekly", "monthly", "season"]
const PERIOD_COUNT := {"daily": 5, "weekly": 5, "monthly": 5, "season": 5}  # missions shown per period

## Achievement groups of the Achievement tab: [id, name, [metrics]]. An achievement belongs to the group of its metric;
## a metric that is listed nowhere falls into the last group ("other").
const ACHIEVEMENT_CATEGORIES := [
	["matches", "Matches & Victories", ["wins", "matches", "hard_wins", "team_wins"]],
	["arena", "Arena & Battle Chess", ["arena_wins", "chess_wins"]],
	["territory", "Territory", ["duel_wins", "monsters_won", "auctions_won", "treasures", "mines"]],
	["journey", "Journey", ["trophies", "continents", "journey_full"]],
	["collection", "Collection & Chests", ["cards", "kings_b3", "pulls", "chests", "gold_chests"]],
	["wealth", "Wealth & Luck", ["coins", "trade_profit", "gamble_wins", "jackpots"]],
	["profile", "Profile", ["level", "tutorial"]],
	["other", "Other", []],
]

## Daily mission pool. `metric` is a tracked counter, `target` the amount, `reward` a wallet bundle (ChestSystem reward keys).
const MISSION_POOL := [
	{"id": "m_play", "name": "Warm-up", "desc": "Play 2 Arena or Journey matches", "metric": "matches", "target": 2, "reward": {"coins": 80, "xp": 30}},
	{"id": "m_win", "name": "Victor", "desc": "Win 1 match", "metric": "wins", "target": 1, "reward": {"coins": 120, "xp": 50}},
	{"id": "m_arena", "name": "Arena Contender", "desc": "Win 1 Arena match", "metric": "arena_wins", "target": 1, "reward": {"coins": 150, "tickets": 1}},
	{"id": "m_win3", "name": "Winning Streak", "desc": "Win 3 matches", "metric": "wins", "target": 3, "reward": {"coins": 250, "crystals": 1}},
	{"id": "m_chess", "name": "Board Games", "desc": "Play 2 Battle Chess battles", "metric": "chess_played", "target": 2, "reward": {"coins": 80, "chips": 100}},
	{"id": "m_chess_win", "name": "Grandmaster", "desc": "Win 1 Battle Chess battle", "metric": "chess_wins", "target": 1, "reward": {"coins": 100, "fragments": 15}},
	{"id": "m_chest", "name": "Treasure Hunter", "desc": "Open 1 chest", "metric": "chests", "target": 1, "reward": {"fragments": 20, "chips": 100}},
	{"id": "m_pull", "name": "Lucky Draw", "desc": "Make 3 Gacha pulls", "metric": "pulls", "target": 3, "reward": {"coins": 60, "fragments": 10}},
]

## Weekly mission pool (5 of these per week). Same format as MISSION_POOL.
const WEEKLY_POOL := [
	{"id": "w_play", "name": "Regular", "desc": "Play 10 matches this week", "metric": "matches", "target": 10, "reward": {"coins": 400, "xp": 150}},
	{"id": "w_win", "name": "Weekly Victor", "desc": "Win 6 matches", "metric": "wins", "target": 6, "reward": {"coins": 600, "tickets": 2}},
	{"id": "w_arena", "name": "Arena Regular", "desc": "Win 4 Arena matches", "metric": "arena_wins", "target": 4, "reward": {"coins": 500, "crystals": 1}},
	{"id": "w_chess", "name": "Chess Club", "desc": "Play 8 Battle Chess battles", "metric": "chess_played", "target": 8, "reward": {"coins": 300, "chips": 500}},
	{"id": "w_chess_win", "name": "Chess Champion", "desc": "Win 5 Battle Chess battles", "metric": "chess_wins", "target": 5, "reward": {"fragments": 80, "chips": 300}},
	{"id": "w_chest", "name": "Chest Collector", "desc": "Open 5 chests", "metric": "chests", "target": 5, "reward": {"fragments": 100, "crystals": 1}},
	{"id": "w_pull", "name": "Gacha Habit", "desc": "Make 15 Gacha pulls", "metric": "pulls", "target": 15, "reward": {"coins": 300, "fragments": 60}},
	{"id": "w_duel", "name": "Duelist", "desc": "Win 5 Duels in Territory matches", "metric": "duel_wins", "target": 5, "reward": {"coins": 500, "tickets": 1}},
]

## Monthly mission pool (5 of these per month).
const MONTHLY_POOL := [
	{"id": "mo_play", "name": "Dedicated", "desc": "Play 40 matches this month", "metric": "matches", "target": 40, "reward": {"coins": 1500, "xp": 500}},
	{"id": "mo_win", "name": "Monthly Conqueror", "desc": "Win 25 matches", "metric": "wins", "target": 25, "reward": {"coins": 2000, "crystals": 3}},
	{"id": "mo_arena", "name": "Arena Veteran", "desc": "Win 15 Arena matches", "metric": "arena_wins", "target": 15, "reward": {"coins": 1500, "tickets": 5}},
	{"id": "mo_chest", "name": "Vault Runner", "desc": "Open 20 chests", "metric": "chests", "target": 20, "reward": {"fragments": 400, "crystals": 2}},
	{"id": "mo_pull", "name": "Gacha Devotee", "desc": "Make 60 Gacha pulls", "metric": "pulls", "target": 60, "reward": {"coins": 1200, "fragments": 250}},
	{"id": "mo_monster", "name": "Monster Slayer", "desc": "Defeat 10 hidden monsters", "metric": "monsters_won", "target": 10, "reward": {"coins": 1500, "crystals": 2}},
	{"id": "mo_chess", "name": "Monthly Tactician", "desc": "Win 12 Battle Chess battles", "metric": "chess_wins", "target": 12, "reward": {"coins": 1200, "chips": 1500}},
]

## Season mission pool (5 of these per season = calendar quarter).
const SEASON_POOL := [
	{"id": "s_win", "name": "Season Warlord", "desc": "Win 100 matches this season", "metric": "wins", "target": 100, "reward": {"coins": 6000, "crystals": 10}},
	{"id": "s_play", "name": "Season Veteran", "desc": "Play 200 matches", "metric": "matches", "target": 200, "reward": {"coins": 5000, "xp": 2000}},
	{"id": "s_chess", "name": "Season Strategist", "desc": "Win 40 Battle Chess battles", "metric": "chess_wins", "target": 40, "reward": {"coins": 4000, "crystals": 6}},
	{"id": "s_chest", "name": "Season Hoarder", "desc": "Open 80 chests", "metric": "chests", "target": 80, "reward": {"fragments": 1500, "crystals": 8}},
	{"id": "s_auction", "name": "Season Bidder", "desc": "Win 25 auctions", "metric": "auctions_won", "target": 25, "reward": {"coins": 4000, "crystals": 6}},
	{"id": "s_arena", "name": "Season Gladiator", "desc": "Win 50 Arena matches", "metric": "arena_wins", "target": 50, "reward": {"coins": 4000, "tickets": 10}},
	{"id": "s_pull", "name": "Season Gambler", "desc": "Make 150 Gacha pulls", "metric": "pulls", "target": 150, "reward": {"coins": 3000, "fragments": 600}},
]

## Achievements. Each one also unlocks a TITLE ("title") with a small permanent buff ("buff", see TitleSystem) once its reward is claimed. Metrics: wins / matches (stats), arena_wins / chess_wins / hard_wins / chests / gold_chests (tracked), pulls (Shop), level, trophies, coins, continents (opened), journey_full (most factions that won a Journey match on one continent), cards (different cards owned), kings_b3 (Kings at B3), trade_profit (realized Trading profit in Chips), tutorial (1 once done), and the lifetime counters of the human seat monsters_won / duel_wins / team_wins / auctions_won / treasures / mines / gamble_wins / jackpots (tracked).
const ACHIEVEMENTS := [
	{"id": "a_win1", "name": "First Blood", "desc": "Win 1 match", "metric": "wins", "target": 1, "reward": {"coins": 100}, "title": "Bloodied", "buff": {"start_gold": 25}},
	{"id": "a_win10", "name": "Veteran", "desc": "Win 10 matches", "metric": "wins", "target": 10, "reward": {"coins": 400, "tickets": 2}, "title": "Veteran", "buff": {"coins_pct": 3}},
	{"id": "a_win50", "name": "Warlord", "desc": "Win 50 matches", "metric": "wins", "target": 50, "reward": {"coins": 1500, "crystals": 5}, "title": "Warlord", "buff": {"coins_pct": 6, "king_atk_pct": 2}},
	{"id": "a_win100", "name": "Conqueror", "desc": "Win 100 matches", "metric": "wins", "target": 100, "reward": {"coins": 3000, "crystals": 8}, "title": "Conqueror", "buff": {"coins_pct": 8, "king_atk_pct": 3}},
	{"id": "a_win250", "name": "Immortal", "desc": "Win 250 matches", "metric": "wins", "target": 250, "reward": {"coins": 6000, "crystals": 15}, "title": "Immortal", "buff": {"coins_pct": 10, "king_atk_pct": 4, "king_hp_pct": 4}},
	{"id": "a_hard5", "name": "Hard Mode", "desc": "Win 5 matches on Hard", "metric": "hard_wins", "target": 5, "reward": {"coins": 1000, "crystals": 3}, "title": "Ironclad", "buff": {"king_hp_pct": 5, "coins_pct": 3}},
	{"id": "a_play25", "name": "Seasoned", "desc": "Play 25 matches", "metric": "matches", "target": 25, "reward": {"coins": 300, "fragments": 50}, "title": "Seasoned", "buff": {"xp_pct": 5}},
	{"id": "a_play100", "name": "Campaigner", "desc": "Play 100 matches", "metric": "matches", "target": 100, "reward": {"coins": 800, "fragments": 150}, "title": "Campaigner", "buff": {"xp_pct": 10}},
	{"id": "a_arena5", "name": "Arena Regular", "desc": "Win 5 Arena matches", "metric": "arena_wins", "target": 5, "reward": {"coins": 300, "chips": 300}, "title": "Gladiator", "buff": {"king_atk_pct": 2}},
	{"id": "a_arena25", "name": "Arena Champion", "desc": "Win 25 Arena matches", "metric": "arena_wins", "target": 25, "reward": {"coins": 1200, "crystals": 3}, "title": "Arena Champion", "buff": {"king_atk_pct": 4, "king_hp_pct": 2}},
	{"id": "a_arena100", "name": "Arena Legend", "desc": "Win 100 Arena matches", "metric": "arena_wins", "target": 100, "reward": {"coins": 3000, "crystals": 8}, "title": "Arena Legend", "buff": {"king_atk_pct": 6, "king_hp_pct": 3}},
	{"id": "a_chess10", "name": "Tactician", "desc": "Win 10 Battle Chess battles", "metric": "chess_wins", "target": 10, "reward": {"coins": 500, "fragments": 60}, "title": "Tactician", "buff": {"king_hp_pct": 4}},
	{"id": "a_chess50", "name": "Grand Tactician", "desc": "Win 50 Battle Chess battles", "metric": "chess_wins", "target": 50, "reward": {"coins": 1500, "fragments": 150}, "title": "Grand Tactician", "buff": {"king_hp_pct": 8}},
	{"id": "a_chest5", "name": "Chest Collector", "desc": "Open 5 chests", "metric": "chests", "target": 5, "reward": {"coins": 250, "tickets": 2}, "title": "Collector", "buff": {"gate_gold": 5}},
	{"id": "a_chest25", "name": "Treasure Baron", "desc": "Open 25 chests", "metric": "chests", "target": 25, "reward": {"coins": 1000, "crystals": 3}, "title": "Treasure Baron", "buff": {"gate_gold": 12}},
	{"id": "a_chest100", "name": "Vault Keeper", "desc": "Open 100 chests", "metric": "chests", "target": 100, "reward": {"coins": 2500, "crystals": 8}, "title": "Vault Keeper", "buff": {"gate_gold": 20}},
	{"id": "a_gold", "name": "Golden Touch", "desc": "Open a Gold Chest", "metric": "gold_chests", "target": 1, "reward": {"coins": 300, "crystals": 1}, "title": "Golden Touch", "buff": {"coins_pct": 4}},
	{"id": "a_pull10", "name": "Gambler's Start", "desc": "Make 10 Gacha pulls", "metric": "pulls", "target": 10, "reward": {"coins": 200, "tickets": 1}, "title": "Gambler", "buff": {"start_gold": 40}},
	{"id": "a_pull50", "name": "Gacha Addict", "desc": "Make 50 Gacha pulls", "metric": "pulls", "target": 50, "reward": {"fragments": 150, "crystals": 2}, "title": "Lucky Star", "buff": {"start_tokens": 1}},
	{"id": "a_pull200", "name": "Gacha Legend", "desc": "Make 200 Gacha pulls", "metric": "pulls", "target": 200, "reward": {"fragments": 400, "crystals": 5}, "title": "Fortune's Favorite", "buff": {"start_tokens": 2}},
	{"id": "a_lv5", "name": "Rising Ruler", "desc": "Reach profile level 5", "metric": "level", "target": 5, "reward": {"coins": 300, "chips": 200}, "title": "Rising Ruler", "buff": {"xp_pct": 8}},
	{"id": "a_lv10", "name": "Sovereign", "desc": "Reach profile level 10", "metric": "level", "target": 10, "reward": {"coins": 800, "crystals": 3}, "title": "Sovereign", "buff": {"xp_pct": 12, "gate_gold": 5}},
	{"id": "a_lv20", "name": "Warden's Oath", "desc": "Reach profile level 20", "metric": "level", "target": 20, "reward": {"coins": 1500, "crystals": 4}, "title": "Iron Warden", "buff": {"gate_gold": 8, "start_gold": 40}},
	{"id": "a_lv30", "name": "Archon's Rise", "desc": "Reach profile level 30", "metric": "level", "target": 30, "reward": {"coins": 2500, "crystals": 8}, "title": "Starforged", "buff": {"king_atk_pct": 5, "king_hp_pct": 5}},
	{"id": "a_lv60", "name": "Dominion Lord", "desc": "Reach profile level 60", "metric": "level", "target": 60, "reward": {"coins": 10000, "crystals": 30}, "title": "Crowned Dominion", "buff": {"coins_pct": 10, "xp_pct": 10, "king_atk_pct": 5, "king_hp_pct": 5}},
	{"id": "a_trophy500", "name": "Trophy Hunter", "desc": "Reach 500 Journey trophies", "metric": "trophies", "target": 500, "reward": {"coins": 600, "tickets": 3}, "title": "Trophy Hunter", "buff": {"king_hp_pct": 6}},
	{"id": "a_trophy1100", "name": "Summit Seeker", "desc": "Reach 1100 Journey trophies", "metric": "trophies", "target": 1100, "reward": {"coins": 1500, "tickets": 5}, "title": "Summit Seeker", "buff": {"king_hp_pct": 8, "king_atk_pct": 2}},
	{"id": "a_trophy2200", "name": "Dominion Apex", "desc": "Reach 2200 Journey trophies", "metric": "trophies", "target": 2200, "reward": {"coins": 4000, "crystals": 10}, "title": "Apex Ruler", "buff": {"king_hp_pct": 8, "king_atk_pct": 6, "coins_pct": 5}},
	{"id": "a_cont4", "name": "Explorer", "desc": "Open 4 continents", "metric": "continents", "target": 4, "reward": {"coins": 800, "tickets": 3}, "title": "Pathfinder", "buff": {"gate_gold": 10}},
	{"id": "a_cont7", "name": "World Walker", "desc": "Open all 7 continents", "metric": "continents", "target": 7, "reward": {"coins": 2000, "crystals": 8}, "title": "Worldwalker", "buff": {"start_gold": 100, "gate_gold": 10}},
	{"id": "a_faction4", "name": "Faction Master", "desc": "Win a Journey match with all 4 factions of one continent", "metric": "journey_full", "target": 4, "reward": {"coins": 1000, "chips": 500, "crystals": 2}, "title": "Faction Master", "buff": {"xp_pct": 6, "coins_pct": 3}},
	{"id": "a_rich", "name": "Treasury", "desc": "Hold 5000 Aether Coins", "metric": "coins", "target": 5000, "reward": {"crystals": 2, "chips": 500}, "title": "Tycoon", "buff": {"start_gold": 80, "coins_pct": 2}},
	{"id": "a_cards60", "name": "Card Collector", "desc": "Own 60 different cards", "metric": "cards", "target": 60, "reward": {"coins": 500, "fragments": 80}, "title": "Archivist", "buff": {"xp_pct": 4, "start_gold": 30}},
	{"id": "a_cards150", "name": "Grand Archivist", "desc": "Own 150 different cards", "metric": "cards", "target": 150, "reward": {"coins": 1500, "crystals": 6}, "title": "Curator", "buff": {"start_gold": 70, "start_tokens": 1}},
	{"id": "a_kingb3", "name": "Royal Ascension", "desc": "Raise a King to B3", "metric": "kings_b3", "target": 1, "reward": {"crystals": 3, "fragments": 100}, "title": "King Ascendant", "buff": {"king_hp_pct": 4, "king_atk_pct": 4}},
	{"id": "a_trade1000", "name": "Market Mind", "desc": "Earn 1000 Chips of Trading profit", "metric": "trade_profit", "target": 1000, "reward": {"chips": 500, "coins": 300}, "title": "Broker", "buff": {"coins_pct": 3, "start_gold": 25}},
	{"id": "a_tutorial", "name": "Initiate", "desc": "Complete the Tutorial", "metric": "tutorial", "target": 1, "reward": {"coins": 150, "tickets": 1}, "title": "Initiate", "buff": {"xp_pct": 3}},
	{"id": "a_monster1", "name": "Beast Slayer", "desc": "Defeat a hidden monster in a Territory match", "metric": "monsters_won", "target": 1, "reward": {"coins": 300, "fragments": 50}, "title": "Beastbane", "buff": {"king_atk_pct": 2}},
	{"id": "a_monster10", "name": "Monster Hunter", "desc": "Defeat 10 hidden monsters", "metric": "monsters_won", "target": 10, "reward": {"coins": 1500, "crystals": 4}, "title": "Monster Hunter", "buff": {"king_atk_pct": 3, "king_hp_pct": 3}},
	{"id": "a_monster25", "name": "Apex Predator", "desc": "Defeat 25 hidden monsters", "metric": "monsters_won", "target": 25, "reward": {"coins": 3000, "crystals": 8}, "title": "Apex Predator", "buff": {"king_atk_pct": 5, "king_hp_pct": 5}},
	{"id": "a_duel10", "name": "Duelist", "desc": "Win 10 Duels in Territory matches", "metric": "duel_wins", "target": 10, "reward": {"coins": 600, "tickets": 2}, "title": "Duelist", "buff": {"king_atk_pct": 2, "start_gold": 20}},
	{"id": "a_duel50", "name": "Duel Master", "desc": "Win 50 Duels in Territory matches", "metric": "duel_wins", "target": 50, "reward": {"coins": 2500, "crystals": 6}, "title": "Blademaster", "buff": {"king_atk_pct": 4, "king_hp_pct": 2}},
	{"id": "a_team1", "name": "Better Together", "desc": "Win a 2vs2 match", "metric": "team_wins", "target": 1, "reward": {"coins": 300, "tickets": 1}, "title": "Comrade", "buff": {"xp_pct": 3, "gate_gold": 3}},
	{"id": "a_team10", "name": "Brothers in Arms", "desc": "Win 10 matches in 2vs2", "metric": "team_wins", "target": 10, "reward": {"coins": 1500, "chips": 300}, "title": "Shieldbearer", "buff": {"king_hp_pct": 4, "gate_gold": 6}},
	{"id": "a_auction5", "name": "Auctioneer", "desc": "Win 5 auctions", "metric": "auctions_won", "target": 5, "reward": {"coins": 500, "fragments": 60}, "title": "Bidder", "buff": {"start_gold": 35}},
	{"id": "a_auction25", "name": "Master Bidder", "desc": "Win 25 auctions", "metric": "auctions_won", "target": 25, "reward": {"coins": 2000, "crystals": 5}, "title": "Gavel Lord", "buff": {"start_gold": 60, "gate_gold": 6}},
	{"id": "a_treasure5", "name": "Relic Hunter", "desc": "Find 5 hidden treasures", "metric": "treasures", "target": 5, "reward": {"coins": 500, "fragments": 60}, "title": "Relic Hunter", "buff": {"gate_gold": 6}},
	{"id": "a_mine5", "name": "Mine Owner", "desc": "Strike 5 hidden mines", "metric": "mines", "target": 5, "reward": {"coins": 800, "crystals": 2}, "title": "Mine Baron", "buff": {"start_gold": 50, "gate_gold": 5}},
	{"id": "a_bet25", "name": "High Roller", "desc": "Win 25 Gamble rounds (Shop or Casino)", "metric": "gamble_wins", "target": 25, "reward": {"chips": 500, "coins": 300}, "title": "High Roller", "buff": {"coins_pct": 3}},
	{"id": "a_jackpot", "name": "Jackpot!", "desc": "Hit a slots jackpot", "metric": "jackpots", "target": 1, "reward": {"chips": 1000, "crystals": 2}, "title": "Jackpot Winner", "buff": {"coins_pct": 4, "start_gold": 30}},
]


static func _store() -> Dictionary:
	var d: Dictionary = SaveManager.data
	if not d.has("events") or not (d["events"] is Dictionary):
		d["events"] = {}
	var e: Dictionary = d["events"]
	for k in ["daily", "life"]:
		if not e.has(k) or not (e[k] is Dictionary):
			e[k] = {}
	for k in ["claimed", "ach_claimed"]:
		if not e.has(k) or not (e[k] is Array):
			e[k] = []
	if not e.has("per") or not (e["per"] is Dictionary):
		e["per"] = {}
	_roll_day(e)
	return e


## "2026-11-24" in the player's local time (ChestSystem.time_offset moves it in tests).
static func today() -> String:
	var bias := int(Time.get_time_zone_from_system().get("bias", 0)) * 60
	return Time.get_date_string_from_unix_time(ChestSystem.now() + bias)


## "daily" / "weekly" / "monthly" / "season" / "ach" ("ach" = Achievements). The old bool still works: true = daily, false = ach.
static func norm_period(p: Variant) -> String:
	if p is bool:
		return "daily" if p else "ach"
	return String(p)


static func _local_now() -> int:
	var bias := int(Time.get_time_zone_from_system().get("bias", 0)) * 60
	return ChestSystem.now() + bias


## Id of the current period ("2026-11-24", "W2967", "2026-11", "2026-S4"): changes when the period resets.
static func period_key(period: String) -> String:
	var t := _local_now()
	match period:
		"daily":
			return today()
		"weekly":
			return "W%d" % ((t / 86400 + 3) / 7)  # weeks start on Monday (day 0 of the epoch was a Thursday)
		"monthly":
			var d := Time.get_date_dict_from_unix_time(t)
			return "%04d-%02d" % [int(d["year"]), int(d["month"])]
		"season":
			var d := Time.get_date_dict_from_unix_time(t)
			return "%04d-S%d" % [int(d["year"]), (int(d["month"]) - 1) / 3 + 1]
	return ""


## Seconds until the next reset of a period (default: the daily one).
static func seconds_to_reset(period: String = "daily") -> int:
	var t := _local_now()
	match period:
		"weekly":
			var next_day := ((t / 86400 + 3) / 7 + 1) * 7 - 3
			return next_day * 86400 - t
		"monthly", "season":
			var d := Time.get_date_dict_from_unix_time(t)
			var y := int(d["year"])
			var m := int(d["month"])
			var nm := m + 1 if period == "monthly" else ((m - 1) / 3 + 1) * 3 + 1
			if nm > 12:
				nm = 1
				y += 1
			return int(Time.get_unix_time_from_datetime_dict({"year": y, "month": nm, "day": 1, "hour": 0, "minute": 0, "second": 0})) - t
	return 86400 - (t % 86400)


## "1d 4h" for long waits, "HH:MM:SS" for the last day.
static func reset_text(period: String) -> String:
	var s := seconds_to_reset(period)
	if s >= 86400:
		return "%dd %dh" % [s / 86400, (s % 86400) / 3600]
	return ChestSystem.clock_text(s)


static func _roll_day(e: Dictionary) -> void:
	var day := today()
	if String(e.get("day", "")) != day:
		e["day"] = day
		e["daily"] = {}
		e["claimed"] = []


## Counters and claims of a period. A weekly / monthly / season bucket starts empty when its period key changes.
static func _bucket(period: String) -> Dictionary:
	var e := _store()
	if period == "daily":
		return {"counts": e["daily"], "claimed": e["claimed"]}
	var per: Dictionary = e["per"]
	var key := period_key(period)
	if not per.has(period) or String((per[period] as Dictionary).get("key", "")) != key:
		per[period] = {"key": key, "counts": {}, "claimed": []}
	return per[period]


static func _pool_of(period: String) -> Array:
	match period:
		"weekly":
			return WEEKLY_POOL
		"monthly":
			return MONTHLY_POOL
		"season":
			return SEASON_POOL
	return MISSION_POOL


## The missions of a period: a period-seeded draw from its pool (same list for the whole period, a new one after the reset).
static func missions(period: Variant) -> Array:
	var p := norm_period(period)
	if not PERIODS.has(p):
		return []
	var pool := _pool_of(p)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(p + period_key(p))
	var idx: Array = range(pool.size())
	for i in range(idx.size() - 1, 0, -1):  # Fisher-Yates with the period seed
		var j := rng.randi_range(0, i)
		var tmp = idx[i]
		idx[i] = idx[j]
		idx[j] = tmp
	var out: Array = []
	for i in range(mini(int(PERIOD_COUNT[p]), idx.size())):
		out.append(pool[idx[i]])
	return out


## Today's missions.
static func daily_missions() -> Array:
	return missions("daily")


## Counts an event for today's missions and the lifetime counters.
## Id of the achievement group (ACHIEVEMENT_CATEGORIES) that `def` belongs to.
static func category_of(def: Dictionary) -> String:
	var metric := String(def.get("metric", ""))
	for c in ACHIEVEMENT_CATEGORIES:
		if (c[2] as Array).has(metric):
			return String(c[0])
	return "other"


## The achievements of one group, in tier order (smallest target first).
static func achievements_in(category_id: String) -> Array:
	var out: Array = []
	for a in ACHIEVEMENTS:
		if category_of(a) == category_id:
			out.append(a)
	out.sort_custom(func(x: Dictionary, y: Dictionary) -> bool: return int(x["target"]) < int(y["target"]))
	return out


static func track(metric: String, n: int = 1) -> void:
	if n <= 0:
		return
	var e := _store()
	e["daily"][metric] = int(e["daily"].get(metric, 0)) + n
	e["life"][metric] = int(e["life"].get(metric, 0)) + n
	for p in ["weekly", "monthly", "season"]:
		var counts: Dictionary = _bucket(p)["counts"]
		counts[metric] = int(counts.get(metric, 0)) + n


static func metric_value(metric: String, period: Variant) -> int:
	var e := _store()
	var p := norm_period(period)
	if p != "ach":
		return int((_bucket(p)["counts"] as Dictionary).get(metric, 0))
	match metric:
		"wins":
			return int(SaveManager.data["stats"].get("wins", 0))
		"matches":
			return int(SaveManager.data["stats"].get("matches_played", 0))
		"pulls":
			return int(SaveManager.data["shop"].get("pulls", 0)) + int(SaveManager.data["shop"].get("unit_pulls", 0))
		"chests":
			return maxi(ChestSystem.opened_total(), int(e["life"].get("chests", 0)))
		"level":
			return SaveManager.profile_level()
		"trophies":
			return SaveManager.trophies()
		"coins":
			return SaveManager.coins()
		"continents":
			return (SaveManager.data["unlocked_continents"] as Array).size()
		"journey_full":
			var best := 0
			for c in GameData.continents:
				best = maxi(best, SaveManager.journey_won_factions(String(c["id"])).size())
			return best
		"cards":
			var n := 0
			for id in SaveManager.data["collection"]:
				if int(SaveManager.data["collection"][id]) > 0:
					n += 1
			return n
		"kings_b3":
			var n := 0
			for c in GameData.continents:
				for f in c.get("factions", []):
					if SaveManager.king_b(String(f.get("champion", ""))) >= SaveManager.KING_MAX_COPIES:
						n += 1
			return n
		"trade_profit":
			return TradeSystem.realized()
		"tutorial":
			return 1 if bool(SaveManager.data["profile"].get("tutorial_done", false)) else 0
	return int(e["life"].get(metric, 0))


static func progress(def: Dictionary, period: Variant) -> int:
	return mini(metric_value(String(def["metric"]), period), int(def["target"]))


static func is_done(def: Dictionary, period: Variant) -> bool:
	return metric_value(String(def["metric"]), period) >= int(def["target"])


static func _claimed_list(period: String) -> Array:
	if period == "ach":
		return _store()["ach_claimed"] as Array
	return _bucket(period)["claimed"] as Array


static func is_claimed(id: String, period: Variant) -> bool:
	return _claimed_list(norm_period(period)).has(id)


static func can_claim(def: Dictionary, period: Variant) -> bool:
	return is_done(def, period) and not is_claimed(String(def["id"]), period)


## Pays the reward of a finished, unclaimed mission / achievement. Returns {"ok", "rewards", "title" (the unlocked title, "" for none), "error"}.
static func claim(id: String, period: Variant) -> Dictionary:
	var p := norm_period(period)
	var def := find(id, p)
	if def.is_empty() or not can_claim(def, p):
		return {"ok": false, "error": "Nothing to claim."}
	_claimed_list(p).append(id)
	var rewards: Dictionary = def["reward"]
	for k in rewards:
		var n := int(rewards[k])
		match String(k):
			"coins":
				SaveManager.add_coins(n)
			"fragments":
				SaveManager.add_fragments(n)
			"xp":
				SaveManager.add_xp(n)
			_:
				SaveManager.add_currency(String(k), n)
	var title := TitleSystem.on_achievement_claimed(id) if p == "ach" else ""  # an achievement also unlocks its title (worn at once when none is worn)
	SaveManager.save_game()
	return {"ok": true, "rewards": rewards, "title": title}


static func find(id: String, period: Variant) -> Dictionary:
	var p := norm_period(period)
	for d in (ACHIEVEMENTS if p == "ach" else missions(p)):
		if String(d["id"]) == id:
			return d
	return {}


## Number of finished-but-unclaimed entries (menu badge): missions of every period + achievements.
static func claimable_count() -> int:
	var n := 0
	for p in PERIODS:
		n += claimable_count_in(p)
	return n + claimable_count_in("ach")


## Menu badge: unclaimed missions / achievements plus chests that are ready to open.
static func badge_count() -> int:
	return claimable_count() + ChestSystem.ready_count()


static func claimable_count_in(period: Variant) -> int:
	var p := norm_period(period)
	var n := 0
	for d in (ACHIEVEMENTS if p == "ach" else missions(p)):
		if can_claim(d, p):
			n += 1
	return n

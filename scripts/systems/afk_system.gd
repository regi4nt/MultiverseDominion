class_name AfkSystem
extends RefCounted
## AFK Base: support facilities that produce resources by themselves, also while the game is closed.
## Every facility has a level (0 = not built yet, MAX_LEVEL at most). Level L produces `rate * L` of its resource per hour into its
## own stock; the stock fills up to the hold time of the Storehouse (hours of production) and stops there, so the player has to come
## back and collect. Upgrades are paid with Aether Coins. The save keeps only levels, stocks and the time of the last update
## (SaveManager.data["afk"]), so tuning the numbers below is safe.
## WORKERS: a facility only works while ONE unit card is employed in it (data["afk"]["workers"]: facility id -> unit card id). The
## rarity of that card multiplies the output (RARITY_MULT). An employed unit card is out of the player's decks and lineups (see
## SaveManager.playable_collection) until it is dismissed; a card can work in one facility only. Without a worker a facility
## produces nothing (and the Storehouse adds no hold time), but it can still be built and upgraded.

const MAX_LEVEL := 10
const BASE_HOLD_HOURS := 4.0
const HOLD_HOURS_PER_STORAGE_LEVEL := 2.0
const STORAGE_ID := "storage"
## Output multiplier of the employed unit card, by its rarity.
const RARITY_MULT := {"common": 1.0, "rare": 1.25, "epic": 1.6, "legendary": 2.0}

## id, name, resource ("coins" | "fragments" | "chips" | "crystals" | "tickets" | "xp" | "" for support), rate per level and hour,
## cost of level 1, cost growth per level, badge piece + colour.
const FACILITIES: Array = [
	{"id": "mine", "name": "Aether Mine", "res": "coins", "rate": 20.0, "cost": 150, "growth": 1.55, "icon": "rook", "color": "d4af37",
		"desc": "Digs Aether Coins out of the rift."},
	{"id": "academy", "name": "War Academy", "res": "xp", "rate": 12.0, "cost": 250, "growth": 1.55, "icon": "knight", "color": "e0644f",
		"desc": "Drills recruits: Player XP."},
	{"id": "workshop", "name": "Shard Workshop", "res": "fragments", "rate": 6.0, "cost": 300, "growth": 1.6, "icon": "bishop", "color": "a98be0",
		"desc": "Grinds relics into Card Fragments."},
	{"id": "chiphouse", "name": "Chip House", "res": "chips", "rate": 4.0, "cost": 400, "growth": 1.6, "icon": "pawn", "color": "59cd90",
		"desc": "Cuts Chips for Trading and the Casino."},
	{"id": "spire", "name": "Crystal Spire", "res": "crystals", "rate": 0.6, "cost": 900, "growth": 1.7, "icon": "queen", "color": "7fd8ff",
		"desc": "Slowly grows Crystals."},
	{"id": "hall", "name": "Summoning Hall", "res": "tickets", "rate": 0.25, "cost": 1500, "growth": 1.75, "icon": "king", "color": "ff9f5a",
		"desc": "Prepares Gacha Tickets."},
	{"id": "storage", "name": "Storehouse", "res": "", "rate": 0.0, "cost": 200, "growth": 1.5, "icon": "rook", "color": "3fb5a3",
		"desc": "Support: every level holds 2 more hours of production."},
]


static func facilities() -> Array:
	return FACILITIES


static func get_facility(id: String) -> Dictionary:
	for f in FACILITIES:
		if String(f["id"]) == id:
			return f
	return {}


static func _afk() -> Dictionary:
	var d: Dictionary = SaveManager.data
	if not d.has("afk") or not (d["afk"] is Dictionary):
		d["afk"] = {}
	var a: Dictionary = d["afk"]
	if not (a.get("levels") is Dictionary):
		a["levels"] = {}
	if not (a.get("stock") is Dictionary):
		a["stock"] = {}
	if not (a.get("workers") is Dictionary):
		a["workers"] = {}
	if not a.has("last"):
		a["last"] = 0.0
	return a


static func level(id: String) -> int:
	return clampi(int((_afk()["levels"] as Dictionary).get(id, 0)), 0, MAX_LEVEL)


# ------------------------------------------------------------------ workers (unit cards employed in facilities)

## Unit card employed in a facility ("" = nobody). An id that is no longer a unit card or no longer owned counts as nobody.
static func worker_of(id: String) -> String:
	var cid := String((_afk()["workers"] as Dictionary).get(id, ""))
	if cid == "" or not CardDatabase.is_unit(cid) or SaveManager.owned_count(cid) <= 0:
		return ""
	return cid


static func has_worker(id: String) -> bool:
	return worker_of(id) != ""


static func rarity_mult(rarity: String) -> float:
	return float(RARITY_MULT.get(rarity, 1.0))


## Rarity of the employed card ("" = no worker).
static func worker_rarity(id: String) -> String:
	var cid := worker_of(id)
	return String(CardDatabase.get_unit(cid).get("rarity", "common")) if cid != "" else ""


## Output multiplier of a facility: 0 without a worker, else by the rarity of the employed card (x1 common ... x2 legendary).
static func worker_mult(id: String) -> float:
	var cid := worker_of(id)
	return rarity_mult(worker_rarity(id)) if cid != "" else 0.0


## Every unit card employed somewhere (these cards are not playable).
static func hired_ids() -> Array[String]:
	var out: Array[String] = []
	for f in FACILITIES:
		var cid := worker_of(String(f["id"]))
		if cid != "" and not out.has(cid):
			out.append(cid)
	return out


static func is_hired(card_id: String) -> bool:
	return hired_at(card_id) != ""


## Facility id a unit card works in ("" = it is free).
static func hired_at(card_id: String) -> String:
	for f in FACILITIES:
		if worker_of(String(f["id"])) == card_id:
			return String(f["id"])
	return ""


## Owned unit cards that can still be employed (not working anywhere), best rarity first, then by name.
static func hirable_ids() -> Array[String]:
	var list: Array = []
	for u in CardDatabase.all_unit_ids_any_continent():
		var uid := String(u)
		if SaveManager.owned_count(uid) > 0 and not is_hired(uid) and not list.has(uid):
			list.append(uid)
	var order := ["legendary", "epic", "rare", "common"]
	list.sort_custom(func(x, y):
		var rx := order.find(String(CardDatabase.get_unit(String(x)).get("rarity", "common")))
		var ry := order.find(String(CardDatabase.get_unit(String(y)).get("rarity", "common")))
		if rx != ry:
			return rx < ry
		return String(CardDatabase.get_unit(String(x)).get("name", x)) < String(CardDatabase.get_unit(String(y)).get("name", y)))
	var out: Array[String] = []
	for x in list:
		out.append(String(x))
	return out


## Employs an owned, free unit card in a facility. A worker already there is released first (its waiting stock is paid out).
static func hire(id: String, card_id: String, now: float = -1.0) -> bool:
	if get_facility(id).is_empty() or level(id) <= 0:
		return false  # build the facility first
	if not CardDatabase.is_unit(card_id) or SaveManager.owned_count(card_id) <= 0 or is_hired(card_id):
		return false
	if has_worker(id):
		_release(id, now)
	else:
		accrue(now)
	(_afk()["workers"] as Dictionary)[id] = card_id
	SaveManager.save_game()
	return true


## Sends the worker home: its facility stops. What was waiting in the stock is paid out first. false = nobody worked there.
static func dismiss(id: String, now: float = -1.0) -> bool:
	if not has_worker(id):
		return false
	_release(id, now)
	SaveManager.save_game()
	return true


## Books the production up to now, pays the stock, then removes the worker. The Storehouse also pays every stock first, because
## its hold time (and so every cap) shrinks without its worker.
static func _release(id: String, now: float) -> void:
	accrue(now)
	if id == STORAGE_ID:
		collect_all(now)
	else:
		collect(id, now)
	(_afk()["workers"] as Dictionary).erase(id)


## Production per hour of a facility at its current level and worker (0 without a worker).
static func rate_per_hour(id: String) -> float:
	return float(get_facility(id).get("rate", 0.0)) * float(level(id)) * worker_mult(id)


## Hours of production every stock holds (grows with the Storehouse, which needs its worker; its rarity scales the bonus).
static func hold_hours() -> float:
	return BASE_HOLD_HOURS + HOLD_HOURS_PER_STORAGE_LEVEL * float(level(STORAGE_ID)) * worker_mult(STORAGE_ID)


static func cap_of(id: String) -> float:
	return rate_per_hour(id) * hold_hours()


static func stock_of(id: String) -> float:
	return minf(float((_afk()["stock"] as Dictionary).get(id, 0.0)), cap_of(id))


## Whole units ready to collect.
static func ready_of(id: String) -> int:
	return int(floor(stock_of(id) + 0.0001))


## Cost in Aether Coins of the next level; -1 at MAX_LEVEL.
static func upgrade_cost(id: String) -> int:
	var f := get_facility(id)
	var lv := level(id)
	if f.is_empty() or lv >= MAX_LEVEL:
		return -1
	return int(round(float(f["cost"]) * pow(float(f["growth"]), float(lv))))


## Adds the production since the last update to every stock (up to its cap). `now` < 0 = the real clock.
## A clock set back never gives or takes anything: the time reference just moves to it.
static func accrue(now: float = -1.0) -> void:
	var a := _afk()
	if now < 0.0:
		now = Time.get_unix_time_from_system()
	var last := float(a["last"])
	a["last"] = now
	if last <= 0.0 or now <= last:
		return
	var hours := (now - last) / 3600.0
	var stock: Dictionary = a["stock"]
	for f in FACILITIES:
		var id := String(f["id"])
		var rate := rate_per_hour(id)
		if rate <= 0.0:
			continue
		stock[id] = minf(float(stock.get(id, 0.0)) + rate * hours, cap_of(id))


## Pays the next level with coins. Production up to now is booked first, so the old rate applies to the time already passed.
static func upgrade(id: String, now: float = -1.0) -> bool:
	var cost := upgrade_cost(id)
	if cost < 0 or not SaveManager.spend_coins(cost):
		return false
	accrue(now)
	var levels: Dictionary = _afk()["levels"]
	levels[id] = level(id) + 1
	SaveManager.save_game()
	return true


## Moves the ready units of one facility into the wallet. Returns the amount paid.
static func collect(id: String, now: float = -1.0) -> int:
	accrue(now)
	var n := ready_of(id)
	if n <= 0:
		return 0
	var stock: Dictionary = _afk()["stock"]
	stock[id] = maxf(0.0, float(stock.get(id, 0.0)) - float(n))
	var res := String(get_facility(id).get("res", ""))
	match res:
		"coins":
			SaveManager.add_coins(n)
		"xp":
			SaveManager.add_xp(n)
		"":
			return 0
		_:
			SaveManager.add_currency(res, n)
	SaveManager.save_game()
	return n


## Collects every facility. Returns {resource: amount}.
static func collect_all(now: float = -1.0) -> Dictionary:
	var out: Dictionary = {}
	for f in FACILITIES:
		var n := collect(String(f["id"]), now)
		if n > 0:
			var res := String(f["res"])
			out[res] = int(out.get(res, 0)) + n
	return out


## Time until a facility's stock is full, as text ("Full", "2h 10m", "-" when it produces nothing).
static func full_in_text(id: String) -> String:
	var rate := rate_per_hour(id)
	if rate <= 0.0:
		return "-"
	var left := cap_of(id) - stock_of(id)
	if left <= 0.0001:
		return "Full"
	var mins := int(ceil(left / rate * 60.0))
	return "%dh %02dm" % [floori(mins / 60.0), mins % 60] if mins >= 60 else "%dm" % mins


static func resource_label(res: String) -> String:
	match res:
		"coins": return "Aether Coins"
		"xp": return "XP"
		"fragments": return "Fragments"
		"chips": return "Chips"
		"crystals": return "Crystals"
		"tickets": return "Tickets"
	return ""


## One line for the New Match card: what waits in the base right now.
static func status_line() -> String:
	accrue()
	var parts: Array[String] = []
	for f in FACILITIES:
		var n := ready_of(String(f["id"]))
		if n > 0:
			parts.append("%d %s" % [n, resource_label(String(f["res"]))])
	if level("mine") + level("academy") + level("workshop") + level("chiphouse") + level("spire") + level("hall") == 0:
		return "Build your first facility to earn while away"
	if parts.is_empty():
		for f in FACILITIES:
			if level(String(f["id"])) > 0 and not has_worker(String(f["id"])):
				return "Assign a unit card to a facility so it can work"
		return "Working...  nothing to collect yet"
	return "Ready: " + ", ".join(parts.slice(0, 2)) + ("  +%d more" % (parts.size() - 2) if parts.size() > 2 else "")

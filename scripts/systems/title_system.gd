class_name TitleSystem
extends RefCounted
## Achievement titles. Claiming an achievement (EventHub) unlocks its title (ACHIEVEMENTS[i].title);
## the player wears ONE title at a time and its buff (ACHIEVEMENTS[i].buff) is active in the game.
## State: SaveManager.data["profile"]["title_id"] = id of the equipped achievement ("" = none, the level rank is shown).
##
## Buff keys (all integers):
##   coins_pct     +% Aether Coins from match results and Battle Chess rewards
##   xp_pct        +% profile XP from matches and Battle Chess
##   start_gold    + gold at the start of a Territory match (not the tutorial)
##   gate_gold     + gold every time you pass the Dominion Gate (not the tutorial)
##   start_tokens  + Reroll Tokens at the start of a Territory match (not the tutorial)
##   king_hp_pct   +% King HP in battles (Battle Chess and your own duels)
##   king_atk_pct  +% King ATK in battles (Battle Chess and your own duels)

const BUFF_KEYS: Array[String] = ["coins_pct", "xp_pct", "start_gold", "gate_gold", "start_tokens", "king_hp_pct", "king_atk_pct"]

const BUFF_LABELS := {
	"coins_pct": "+%d%% Aether Coins from matches",
	"xp_pct": "+%d%% EXP from matches",
	"start_gold": "+%d starting gold",
	"gate_gold": "+%d gold at the Dominion Gate",
	"start_tokens": "+%d Reroll Token at match start",
	"king_hp_pct": "+%d%% King HP",
	"king_atk_pct": "+%d%% King ATK",
}


## Every achievement that carries a title (claimed or not).
static func all_defs() -> Array:
	var out: Array = []
	for a in EventHub.ACHIEVEMENTS:
		if String(a.get("title", "")) != "":
			out.append(a)
	return out


static func def_of(id: String) -> Dictionary:
	for a in all_defs():
		if String(a["id"]) == id:
			return a
	return {}


## A title is unlocked once its achievement's reward has been claimed.
static func is_unlocked(id: String) -> bool:
	return not def_of(id).is_empty() and EventHub.is_claimed(id, false)


static func unlocked_defs() -> Array:
	var out: Array = []
	for a in all_defs():
		if EventHub.is_claimed(String(a["id"]), false):
			out.append(a)
	return out


## Id of the worn title; "" when none (or when the saved id is not unlocked any more).
static func equipped_id() -> String:
	var id := String(SaveManager.data["profile"].get("title_id", ""))
	return id if id != "" and is_unlocked(id) else ""


static func equipped_def() -> Dictionary:
	var id := equipped_id()
	return {} if id == "" else def_of(id)


## Wears a title (it must be unlocked). Returns false when it cannot be worn.
static func equip(id: String) -> bool:
	if not is_unlocked(id):
		return false
	SaveManager.data["profile"]["title_id"] = id
	SaveManager.save_game()
	return true


static func unequip() -> void:
	SaveManager.data["profile"]["title_id"] = ""
	SaveManager.save_game()


## Name shown on the profile: the worn achievement title, else the level rank (Recruit, Squire ...).
static func display_title() -> String:
	var d := equipped_def()
	return String(d["title"]) if not d.is_empty() else XpSystem.title(SaveManager.profile_level())


## Buff of the worn title ({} = none).
static func buff() -> Dictionary:
	var d := equipped_def()
	return {} if d.is_empty() else (d.get("buff", {}) as Dictionary)


static func buff_value(key: String) -> int:
	return int(buff().get(key, 0))


## Multiplier for a "+N%" buff: 1.0 without it, 1.05 for +5%.
static func mult(key: String) -> float:
	return 1.0 + float(buff_value(key)) / 100.0


## "+3% Aether Coins from matches, +2% King ATK" for a buff dictionary.
static func buff_text(b: Dictionary) -> String:
	var parts: Array = []
	for k in BUFF_KEYS:
		if int(b.get(k, 0)) != 0:
			parts.append(String(BUFF_LABELS[k]) % int(b[k]))
	return ", ".join(parts)


## Called after an achievement is claimed: the new title is worn right away when the player has none yet.
## Returns the title name that was unlocked ("" = this achievement has no title).
static func on_achievement_claimed(id: String) -> String:
	var d := def_of(id)
	if d.is_empty():
		return ""
	if equipped_id() == "":
		equip(id)
	return String(d["title"])

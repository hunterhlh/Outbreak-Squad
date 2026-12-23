extends Node
## Saves progress to a file on the phone so it's still there next time.

const PATH := "user://save.json"
var data: Dictionary = {}


func _ready() -> void:
	load_game()


func defaults() -> Dictionary:
	return {
		"level": 1,
		"coins": 0,
		"gun": "rifle",
		"troop": "recruit",
		"owned_guns": ["rifle"],
		"owned_troops": ["recruit"],
		"upgrades": {"start_troops": 0, "damage": 0, "fire_rate": 0, "accuracy": 0, "coin_bonus": 0},
		"remove_ads": false,
		"levels_since_ad": 0,
		"campaign": {"cleared": {}, "current": {}},
		"settings": {"sound": true, "music": true, "haptics": true},
	}


func load_game() -> void:
	data = defaults()
	if not FileAccess.file_exists(PATH):
		return
	var f := FileAccess.open(PATH, FileAccess.READ)
	var parsed = JSON.parse_string(f.get_as_text())
	if parsed is Dictionary:
		for k in parsed:
			data[k] = parsed[k]
		# fill in anything newer versions added
		var d := defaults()
		for k in d:
			if not data.has(k):
				data[k] = d[k]
		for u in GameData.UPGRADE_ORDER:
			if not data.upgrades.has(u):
				data.upgrades[u] = 0


func save_game() -> void:
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	f.store_string(JSON.stringify(data))


func reset() -> void:
	data = defaults()
	save_game()


# --- helpers (JSON turns numbers into decimals, so we int() them) ---
func level() -> int:
	return int(data.level)


func coins() -> int:
	return int(data.coins)


func add_coins(amount: int) -> void:
	data.coins = coins() + amount
	save_game()


func spend(amount: int) -> bool:
	if coins() < amount:
		return false
	data.coins = coins() - amount
	save_game()
	return true


func upgrade_level(id: String) -> int:
	return int(data.upgrades.get(id, 0))


func owns_gun(id: String) -> bool:
	return id in data.owned_guns


func owns_troop(id: String) -> bool:
	return id in data.owned_troops

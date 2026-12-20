extends Node
## Balance simulator: a bot "player" with a skill level that plays up to 50 levels,
## buys random upgrades/guns/troops, sometimes watches ads, and logs how it went.
## Run: godot --headless --path . --fixed-fps 30 -- --sim --skill=avg --seed=1 --ads=0.5 --out=/path/file.json
## Not used in the real game.

var main: Node3D
var skill := "avg"           # pro / avg / casual
var max_level := 50
var max_tries := 15          # after this many fails on one level the "player" quits
var ad_rate := 0.5           # how often they watch the x3 / revive ads
var out_path := ""
var rng := RandomNumberGenerator.new()

var tries := 0
var log_rows := []
var _state := "menu"
var _wait := 0.0
var _choices := {}           # gate pair id -> x position we decided to go for
var _revived_this_try := false
var _wander_x := 0.0
var _retarget := 0.0
var _total_attempts := 0

const SKILL := {
	#            wrong gate %, react distance, move speed, aims at zombies
	#            wrong gate %, react distance, move speed, aim error (units), re-aim delay (s)
	"pro":    {"mistake": 0.0,  "react": 32.0, "speed": 7.0, "aim_err": 0.3, "retarget": 0.15},
	"avg":    {"mistake": 0.12, "react": 26.0, "speed": 5.0, "aim_err": 0.8, "retarget": 0.35},
	"casual": {"mistake": 0.28, "react": 20.0, "speed": 4.0, "aim_err": 1.4, "retarget": 0.6},
}


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--skill="):
			skill = a.substr(8)
		elif a.begins_with("--seed="):
			rng.seed = int(a.substr(7))
		elif a.begins_with("--ads="):
			ad_rate = float(a.substr(6))
		elif a.begins_with("--max="):
			max_level = int(a.substr(6))
		elif a.begins_with("--out="):
			out_path = a.substr(6)
	seed(rng.seed)


var _frames := 0


func _process(delta: float) -> void:
	_frames += 1
	if "--trace" in OS.get_cmdline_user_args() and _frames % 300 == 0:
		var l: Node3D = main.level
		print("trace f=%d state=%s lvl=%d running=%s t=%.1f count=%d enemies=%d events=%d boss=%s" % [_frames, _state, l.level_num, str(l.running), l.time, l.squad.count, l.enemies.size(), l.events.size(), str(l.boss != null)])
	_wait -= delta
	if _state == "menu" and _wait <= 0.0:
		_state = "play"
		_spend()
		var lvl: Node3D = main.level
		_choices.clear()
		_revived_this_try = false
		_total_attempts += 1
		lvl.debug = "--debug" in OS.get_cmdline_user_args()
		main.play()
		lvl.won.connect(_on_won.bind(lvl))
		lvl.lost.connect(_on_lost.bind(lvl))
	elif _state == "play":
		_steer(main.level, delta)


# ---------------- playing ----------------

func _steer(lvl: Node3D, delta: float) -> void:
	var sk: Dictionary = SKILL[skill]
	var sq: Node3D = lvl.squad
	var target_x: float = sq.position.x
	# nearest gate pair we can "see"
	var nearest_z := -INF
	var pair_id := -1
	for g in lvl.gates:
		if g.position.z > nearest_z:
			nearest_z = g.position.z
			pair_id = g.pair_id
	if pair_id >= 0 and nearest_z > -sk.react:
		if not _choices.has(pair_id):
			var pair: Array = lvl.gates.filter(func(x): return x.pair_id == pair_id)
			pair.sort_custom(func(a, b): return a.apply(sq.count) > b.apply(sq.count))
			var pick: Node3D = pair[0]
			if pair.size() > 1 and rng.randf() < sk.mistake:
				pick = pair[1]
			_choices[pair_id] = pick.position.x
		target_x = _choices[pair_id]
	else:
		# aim: every so often pick the closest threat and line up on it (with some sloppiness)
		_retarget -= delta
		if _retarget <= 0.0:
			_retarget = sk.retarget
			var best: Node3D = null
			for e in lvl.enemies:
				if e.position.z > -28.0 and (best == null or e.position.z > best.position.z or e.is_boss):
					best = e
					if e.is_boss:
						break
			if best:
				_wander_x = best.position.x + rng.randf_range(-sk.aim_err, sk.aim_err)
		target_x = _wander_x
	var step: float = sk.speed * delta
	sq.move_by(clamp(target_x - sq.position.x, -step, step))


func _on_won(coins: int, lvl: Node3D) -> void:
	if _state != "play":
		return
	_state = "menu"
	_wait = 0.05
	var watched := rng.randf() < ad_rate
	_log(lvl, true, coins * (3 if watched else 1))
	tries = 0
	if lvl.level_num >= max_level:
		_finish("done")
		return
	main.claim(coins, 3 if watched else 1)


func _on_lost(lvl: Node3D) -> void:
	if _state != "play":
		return
	# maybe watch an ad to revive (once per attempt)
	if not lvl.revived and rng.randf() < ad_rate:
		lvl.revive()
		main.ui.show_hud()
		return
	_state = "menu"
	_wait = 0.05
	_log(lvl, false, int(lvl.coins_earned) + GameData.lose_bonus(lvl.level_num))
	tries += 1
	if tries >= max_tries:
		_finish("quit at level %d" % lvl.level_num)
		return
	main.retry()


# ---------------- shopping ----------------

func _spend() -> void:
	var bought := false
	for _i in 40:
		var options := []
		for id in GameData.UPGRADE_ORDER:
			var lvl := Save.upgrade_level(id)
			if lvl < int(GameData.UPGRADES[id].max):
				options.append(["up", id, GameData.upgrade_cost(id, lvl)])
		for id in GameData.GUN_ORDER:
			if not Save.owns_gun(id):
				options.append(["gun", id, int(GameData.GUNS[id].cost)])
				break  # only the next gun in line
		for id in GameData.TROOP_ORDER:
			if not Save.owns_troop(id):
				options.append(["troop", id, int(GameData.TROOPS[id].cost)])
				break
		var affordable: Array = options.filter(func(o): return o[2] <= Save.coins())
		if affordable.is_empty() or rng.randf() < 0.15:
			break
		var o: Array = affordable[rng.randi() % affordable.size()]
		Save.spend(o[2])
		match o[0]:
			"up":
				Save.data.upgrades[o[1]] = Save.upgrade_level(o[1]) + 1
			"gun":
				Save.data.owned_guns.append(o[1])
				Save.data.gun = o[1]
			"troop":
				Save.data.owned_troops.append(o[1])
				Save.data.troop = o[1]
		bought = true
	if bought:
		Save.save_game()
		main.new_level()


# ---------------- logging ----------------

func _log(lvl: Node3D, won: bool, coins: int) -> void:
	var ups := 0
	for id in GameData.UPGRADE_ORDER:
		ups += Save.upgrade_level(id)
	log_rows.append({
		"level": lvl.level_num, "won": won, "try": tries + 1, "revived": lvl.revived,
		"peak": lvl.squad.peak_count, "end": lvl.squad.count, "time": snapped(lvl.time, 0.1), "boss": lvl.boss != null, "boss_hp": (lvl.boss.hp / lvl.boss.max_hp) if lvl.boss else -1.0,
		"coins": coins, "bank": Save.coins(), "upgrades": ups, "gun": Save.data.gun, "troop": Save.data.troop,
	})


func _finish(reason: String) -> void:
	var data := {"skill": skill, "seed": rng.seed, "ads": ad_rate, "result": reason, "attempts": _total_attempts, "rows": log_rows}
	if out_path != "":
		var f := FileAccess.open(out_path, FileAccess.WRITE)
		f.store_string(JSON.stringify(data))
	print("SIM DONE %s skill=%s attempts=%d" % [reason, skill, _total_attempts])
	get_tree().quit()

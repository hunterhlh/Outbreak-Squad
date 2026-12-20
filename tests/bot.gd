extends Node
## Test bot: plays the game by itself to check balance.
## Run: godot --headless --path . --fixed-fps 60 -- --bot [--upgrades]
## Not used in the real game.

var main: Node3D
var use_upgrades := false
var max_level := 20
var tries := 0
var results := []
var _state := "menu"
var _wait := 0.0
var shots := false
var _shot_marks := [5.0, 9.0, 16.0, 24.0]
var _boss_shot := false


func _ready() -> void:
	use_upgrades = "--upgrades" in OS.get_cmdline_user_args()
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--start="):
			Save.data.level = int(a.substr(8))
	shots = "--shots" in OS.get_cmdline_user_args()
	if shots:
		max_level = 2
		_wait = 1.0


func snap(name: String) -> void:
	if not shots:
		return
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("/home/claude/shots/%s.png" % name)


func _process(delta: float) -> void:
	_wait -= delta
	var lvl: Node3D = main.level
	if _state == "menu" and _wait <= 0.0:
		_state = "starting"
		if shots and lvl.level_num == 1:
			await snap("01_menu")
			main.ui.open_shop("guns")
			await get_tree().create_timer(0.3).timeout
			await snap("02_armory")
			main.ui.show_menu()
		if use_upgrades:
			_spend()
			lvl = main.level
		lvl = main.level
		lvl.debug = "--debug" in OS.get_cmdline_user_args()
		main.play()
		_state = "play"
		lvl.won.connect(_on_won.bind(lvl))
		lvl.lost.connect(_on_lost.bind(lvl))
	elif _state == "play":
		_steer(lvl, delta)
		if shots and lvl.level_num == 1:
			if _shot_marks.size() > 0 and lvl.time >= _shot_marks[0]:
				snap("03_play_%ds" % int(_shot_marks.pop_front()))
			if lvl.boss and not _boss_shot and lvl.boss.position.z > -40.0:
				_boss_shot = true
				snap("04_boss")


func _steer(lvl: Node3D, delta: float) -> void:
	var sq: Node3D = lvl.squad
	var target_x: float = sq.position.x
	# 1) next gate pair: go to the one that leaves us with the most soldiers
	var best_val := -INF
	var nearest_z := -INF
	for g in lvl.gates:
		if g.position.z > nearest_z:
			nearest_z = g.position.z
	if nearest_z > -INF and nearest_z > -30.0:
		for g in lvl.gates:
			if is_equal_approx(g.position.z, nearest_z):
				var v: int = g.apply(sq.count)
				if v > best_val:
					best_val = v
					target_x = g.position.x
	elif lvl.enemies.size() > 0:
		# 2) otherwise aim at the closest enemies
		var sum := 0.0
		var n := 0
		for e in lvl.enemies:
			if e.position.z > -25.0:
				sum += e.position.x
				n += 1
		if n > 0:
			target_x = sum / n
	sq.move_by(clamp(target_x - sq.position.x, -6.0 * delta, 6.0 * delta))


func _on_won(coins: int, lvl: Node3D) -> void:
	results.append("L%d WIN  try %d  peak %d  end %d  t=%.0fs  coins %d" % [lvl.level_num, tries + 1, lvl.squad.peak_count, lvl.squad.count, lvl.time, coins])
	tries = 0
	_state = "done"
	if shots and lvl.level_num == 1:
		main.ui.show_win(coins)
		await get_tree().create_timer(0.3).timeout
		await snap("05_win")
	if lvl.level_num >= max_level:
		_finish()
		return
	main.claim(coins, 1)
	_state = "menu"
	_wait = 0.1


func _on_lost(lvl: Node3D) -> void:
	results.append("L%d lose try %d  peak %d  t=%.0fs  boss=%s" % [lvl.level_num, tries + 1, lvl.squad.peak_count, lvl.time, str(lvl.boss != null)])
	tries += 1
	if tries >= 4:
		_finish()
		return
	main.retry()
	_state = "menu"
	_wait = 0.1


func _spend() -> void:
	# greedy: buy the cheapest of damage / start troops / fire rate until broke
	var bought := true
	while bought:
		bought = false
		var best_id := ""
		var best_cost := 1 << 30
		for id in ["damage", "start_troops", "fire_rate"]:
			var c := GameData.upgrade_cost(id, Save.upgrade_level(id))
			if c < best_cost:
				best_cost = c
				best_id = id
		if Save.spend(best_cost):
			Save.data.upgrades[best_id] = Save.upgrade_level(best_id) + 1
			bought = true
	Save.save_game()
	main.new_level()


func _finish() -> void:
	print("==== BOT RESULTS (upgrades=%s) ====" % str(use_upgrades))
	for r in results:
		print(r)
	print("coins left: %d  upgrades: %s" % [Save.coins(), str(Save.data.upgrades)])
	get_tree().quit()

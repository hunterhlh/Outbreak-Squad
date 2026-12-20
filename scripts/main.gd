extends Node3D
## Sets up the world (ground, sky, camera, light) and runs the game flow:
## menu -> play -> win/lose -> next level.

const LevelScript := preload("res://scripts/level.gd")
const UIScript := preload("res://scripts/ui.gd")

var level: Node3D
var ui: CanvasLayer
var bot_mode := false

const SCROLL_LOOP := 96.0
var _fire_lights: Array = []
var _scrollers: Array[Node3D] = []  # lane stripes + side props that scroll to fake movement


func _ready() -> void:
	if "--icon" in OS.get_cmdline_user_args():
		add_child(load("res://tests/icon.gd").new())
		return
	if "--showcase" in OS.get_cmdline_user_args():
		add_child(load("res://tests/showcase.gd").new())
		return
	bot_mode = "--bot" in OS.get_cmdline_user_args()
	if bot_mode or "--sim" in OS.get_cmdline_user_args():
		Save.reset()
	_build_world()
	ui = UIScript.new()
	ui.main = self
	add_child(ui)
	new_level()
	if "--sim" in OS.get_cmdline_user_args():
		var sim: Node = load("res://tests/sim.gd").new()
		sim.main = self
		add_child(sim)
	if bot_mode:
		var bot: Node = load("res://tests/bot.gd").new()
		bot.main = self
		add_child(bot)


func new_level() -> void:
	if level:
		level.queue_free()
	level = LevelScript.new()
	add_child(level)
	level.setup(Save.level())
	level.won.connect(_on_won)
	level.lost.connect(_on_lost)
	level.boss_hp_changed.connect(ui.set_boss_hp)
	ui.show_menu()


func play() -> void:
	ui.show_hud()
	level.start()


func _on_won(coins: int) -> void:
	ui.show_win(coins)


func _on_lost() -> void:
	ui.show_lose(not level.revived)


## Called from the win screen. multiplier = 3 if they watched the ad.
func claim(coins: int, multiplier: int) -> void:
	Save.add_coins(coins * multiplier)
	var finished_level := Save.level()
	Save.data.level = finished_level + 1
	Save.save_game()
	await Ads.level_finished(finished_level)
	new_level()


func claim_with_ad(coins: int) -> void:
	Ads.show_rewarded(func(ok: bool): claim(coins, 3 if ok else 1))


func revive_with_ad() -> void:
	Ads.show_rewarded(func(ok: bool):
		if ok:
			ui.show_hud()
			level.revive()
	)


func retry() -> void:
	# you keep the coins you picked up when you lose, plus a small consolation prize
	# so grinding a hard level always gets you closer to the next upgrade
	Save.add_coins(int(level.coins_earned) + GameData.lose_bonus(level.level_num))
	new_level()


func _process(delta: float) -> void:
	# flicker the fires
	var t := Time.get_ticks_msec() / 1000.0
	for i in _fire_lights.size():
		_fire_lights[i].light_energy = 2.2 + sin(t * 13.0 + i) * 0.5 + sin(t * 7.3 + i * 2.0) * 0.4
	# the road scrolls while you run; it stops when the boss shows up
	if level and level.running and level.boss == null:
		for s in _scrollers:
			s.position.z += GameData.WORLD_SPEED * delta
			if s.position.z > 14.0:
				s.position.z -= SCROLL_LOOP


# ---------------- WORLD ----------------

func _build_world() -> void:
	# spooky night: purple sky, moonlight, green fog
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.08, 0.05, 0.18)
	sky_mat.sky_horizon_color = Color(0.35, 0.22, 0.4)
	sky_mat.ground_horizon_color = Color(0.35, 0.22, 0.4)
	sky_mat.ground_bottom_color = Color(0.1, 0.1, 0.1)
	sky_mat.sun_angle_max = 8.0
	var sky := Sky.new()
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.7, 0.68, 0.9)
	env.ambient_light_energy = 0.95
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.fog_enabled = true
	env.fog_light_color = Color(0.25, 0.32, 0.25)
	env.fog_density = 0.018
	env.fog_sky_affect = 0.0
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var moon := DirectionalLight3D.new()
	moon.rotation_degrees = Vector3(-50, -25, 0)
	moon.light_color = Color(0.85, 0.88, 1.0)
	moon.light_energy = 1.4
	moon.shadow_enabled = true
	add_child(moon)
	var fill := DirectionalLight3D.new()  # soft light from the camera side so troops pop
	fill.rotation_degrees = Vector3(-30, 180, 0)
	fill.light_color = Color(1.0, 0.95, 0.85)
	fill.light_energy = 0.55
	add_child(fill)

	# cracked dark road + dead grass + curbs
	_plane(Vector2(8, 300), Vector3(0, 0, -120), Color(0.2, 0.2, 0.23))
	_plane(Vector2(60, 300), Vector3(0, -0.02, -120), Color(0.22, 0.27, 0.16))
	for side in [-1, 1]:
		_box(Vector3(0.3, 0.2, 300), Vector3(side * 4.15, 0.1, -120), Color(0.45, 0.45, 0.48))

	# everything below scrolls past to sell the "running" feeling
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var stripe_mat := _mat(Color(0.85, 0.75, 0.3))
	for i in 16:
		var z := 12.0 - i * 6.0
		_scrollers.append(_box(Vector3(0.15, 0.02, 2.2), Vector3(0, 0.01, z), Color.WHITE, stripe_mat))
	var kinds := ["tree", "grave", "car", "lamp", "grave", "fence", "tree", "car"]
	for i in 24:
		var side := -1 if i % 2 == 0 else 1
		var kind: String = kinds[i % kinds.size()]
		var p := Models.prop(kind, rng.randi() % 3)
		var x := side * rng.randf_range(5.0, 7.5)
		if kind == "car":
			x = side * 5.4
		elif kind == "fence":
			x = side * 4.7
		elif kind == "lamp":
			x = side * 4.5
			p.rotation.y = PI if side > 0 else 0.0
		else:
			p.rotation.y = rng.randf_range(-0.5, 0.5)
		if kind == "car":
			p.rotation.y = rng.randf_range(-0.6, 0.6)
			var f := Models.fire(1.4)
			f.position = Vector3(0, 0.75, -0.5)
			p.add_child(f)
			_fire_lights.append(f.get_node("FireLight"))
		p.position = Vector3(x, 0, 12.0 - i * 4.0)
		add_child(p)
		_scrollers.append(p)
	for i in 10:  # cracks + toxic slime on the road
		var d := Models.prop("crack" if i % 3 != 0 else "slime", rng.randi() % 2)
		d.position = Vector3(rng.randf_range(-3.0, 3.0), 0.012, 12.0 - i * 9.6)
		d.rotation.y = rng.randf_range(0, TAU)
		add_child(d)
		_scrollers.append(d)

	var cam := Camera3D.new()
	cam.position = Vector3(0, 10.5, 9.0)
	cam.rotation_degrees = Vector3(-40, 0, 0)
	cam.fov = 60
	add_child(cam)


func _mat(c: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = c
	return m


func _plane(size: Vector2, pos: Vector3, c: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = size
	mi.mesh = pm
	mi.material_override = _mat(c)
	mi.position = pos
	add_child(mi)
	return mi


func _box(size: Vector3, pos: Vector3, c: Color, m: StandardMaterial3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = m if m else _mat(c)
	mi.position = pos
	add_child(mi)
	return mi

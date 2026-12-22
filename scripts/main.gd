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
	if "--shots2" in OS.get_cmdline_user_args() or "--shots3" in OS.get_cmdline_user_args():
		_build_world()
		ui = UIScript.new()
		ui.main = self
		add_child(ui)
		var sh: Node = load("res://tests/shots3.gd" if "--shots3" in OS.get_cmdline_user_args() else "res://tests/shots.gd").new()
		sh.main = self
		add_child(sh)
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
	if bot_mode or "--sim" in OS.get_cmdline_user_args():
		new_level()
	else:
		ui.show_map()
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
	level.setup(Campaign.current_mods() if Campaign.in_contract() else {"level": 1})
	level.won.connect(_on_won)
	level.lost.connect(_on_lost)
	level.boss_hp_changed.connect(ui.set_boss_hp)


# ---------------- CAMPAIGN FLOW ----------------
# map -> contract briefing -> district 1..N (boss in the last) -> payout -> map

func start_contract(id: String, diff: int) -> void:
	Campaign.start_contract(id, diff)
	ui.transition(_begin_district)


func _begin_district() -> void:
	new_level()
	var c := Campaign.current_city()
	var cur := Campaign.current()
	ui.show_hud()
	var sub := "DISTRICT %d / %d" % [int(cur.district) + 1, int(c.districts)]
	if int(cur.district) == int(c.districts) - 1:
		sub = "FINAL DISTRICT  •  ALPHA DETECTED"
	ui.intro_banner(c.name, sub)
	Sfx.music("music_battle")
	if not bot_mode and not "--sim" in OS.get_cmdline_user_args():
		await get_tree().create_timer(1.3).timeout
	level.start()


## Used by tests: start whatever level is loaded.
func play() -> void:
	ui.show_hud()
	level.start()


func _on_won(coins: int) -> void:
	Save.add_coins(coins)
	Save.data.districts_cleared = int(Save.data.get("districts_cleared", 0)) + 1
	var c := Campaign.current_city()
	var diff := int(Campaign.current().diff)
	Meta.track("districts")
	if diff == 2:
		Meta.track("hard")
	if Campaign.district_won(coins):
		_last_city = c.id
		var pay := Campaign.finish_contract()
		ui.show_complete(c.name, pay, diff)
	else:
		ui.show_district(coins, int(Campaign.current().district), int(c.districts))


func next_district() -> void:
	await Ads.level_finished(int(Save.data.districts_cleared))
	ui.transition(_begin_district)


var _last_city := ""


## Called from the "city liberated" screen. multiplier = 2 if they watched the ad.
func claim_contract(pay: int, multiplier: int) -> void:
	Save.add_coins(pay * multiplier)
	await Ads.level_finished(int(Save.data.districts_cleared))
	ui.transition(func():
		ui.show_map(_last_city)
		ui._set_coins(Save.coins() - pay * multiplier)
		ui.roll_coins(Save.coins()))


func claim_contract_with_ad(pay: int) -> void:
	Ads.show_rewarded(func(ok: bool): claim_contract(pay, 2 if ok else 1))


func _on_lost() -> void:
	shake(0.6)
	Sfx.buzz(120)
	ui.show_lose(not level.revived, level.progress())


func revive_with_ad() -> void:
	Ads.show_rewarded(func(ok: bool):
		if ok:
			ui.show_hud()
			level.revive()
	)


## Try the same district again. You keep coins you picked up + a small consolation prize.
func retry() -> void:
	Save.add_coins(int(level.coins_earned) + GameData.lose_bonus(level.level_num))
	ui.transition(_begin_district)


func retreat() -> void:
	Save.add_coins(int(level.coins_earned) + GameData.lose_bonus(level.level_num))
	Campaign.abandon()
	ui.transition(func():
		if level:
			level.queue_free()
			level = null
		ui.show_map())


# ---------------- CAMERA SHAKE ----------------
var _trauma := 0.0
var _cam: Camera3D
var _cam_base := Vector3.ZERO


func shake(amount: float) -> void:
	_trauma = clamp(_trauma + amount, 0.0, 1.0)


func _shake_update(delta: float) -> void:
	if not _cam:
		return
	_trauma = max(_trauma - delta * 1.6, 0.0)
	var k := _trauma * _trauma
	var t := Time.get_ticks_msec() / 1000.0
	_cam.position = _cam_base + Vector3(sin(t * 47.0), sin(t * 53.0 + 1.0), 0) * 0.35 * k
	_cam.rotation_degrees.z = sin(t * 41.0) * 2.0 * k


func _process(delta: float) -> void:
	_shake_update(delta)
	# flicker the fires
	var t := Time.get_ticks_msec() / 1000.0
	for i in _fire_lights.size():
		_fire_lights[i].light_energy = 2.2 + sin(t * 13.0 + i) * 0.5 + sin(t * 7.3 + i * 2.0) * 0.4
	# the road scrolls while you run; it stops when the boss shows up
	if level and level.running and level.boss == null:
		if _road_mat:
			_road_mat.uv1_offset.y -= GameData.WORLD_SPEED * delta / 300.0 * _road_mat.uv1_scale.y
			_grass_mat.uv1_offset.y -= GameData.WORLD_SPEED * delta / 300.0 * _grass_mat.uv1_scale.y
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
	env.ambient_light_color = Color(0.55, 0.55, 0.8)
	env.ambient_light_energy = 0.6
	env.tonemap_mode = Environment.TONE_MAPPER_ACES
	env.tonemap_exposure = 1.15
	env.glow_enabled = true            # makes eyes, fire, tracers bloom
	env.glow_intensity = 0.9
	env.glow_bloom = 0.05
	env.glow_hdr_threshold = 1.1
	env.fog_enabled = true
	env.fog_light_color = Color(0.16, 0.2, 0.2)
	env.fog_density = 0.022
	env.fog_sky_affect = 0.0
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.12
	env.adjustment_contrast = 1.08
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var moon := DirectionalLight3D.new()
	moon.rotation_degrees = Vector3(-50, -25, 0)
	moon.light_color = Color(0.85, 0.88, 1.0)
	moon.light_energy = 1.7
	moon.shadow_enabled = false  # blob shadows under characters are cheaper and read better
	add_child(moon)
	var fill := DirectionalLight3D.new()  # soft light from the camera side so troops pop
	fill.rotation_degrees = Vector3(-30, 180, 0)
	fill.light_color = Color(1.0, 0.95, 0.85)
	fill.light_energy = 0.4
	add_child(fill)

	# cracked dark road + dead grass + curbs
	var road := _plane(Vector2(8, 300), Vector3(0, 0, -120), Color(0.2, 0.2, 0.23))
	road.material_override = _ground_mat(Color(0.11, 0.11, 0.13), Color(0.2, 0.2, 0.22), 0.05, 0.7, Vector3(8, 300, 1) * 0.12)
	_road_mat = road.material_override
	var grass := _plane(Vector2(60, 300), Vector3(0, -0.02, -120), Color(0.22, 0.27, 0.16))
	grass.material_override = _ground_mat(Color(0.12, 0.15, 0.08), Color(0.3, 0.33, 0.17), 0.12, 0.95, Vector3(60, 300, 1) * 0.25)
	_grass_mat = grass.material_override
	_add_vignette()
	for side in [-1, 1]:
		_box(Vector3(0.3, 0.2, 300), Vector3(side * 4.15, 0.1, -120), Color(0.32, 0.32, 0.34))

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
		var d := Models.prop("crack", rng.randi() % 2)
		d.position = Vector3(rng.randf_range(-3.0, 3.0), 0.012, 12.0 - i * 9.6)
		d.rotation.y = rng.randf_range(0, TAU)
		add_child(d)
		_scrollers.append(d)

	var cam := Camera3D.new()
	cam.position = Vector3(0, 10.5, 9.0)
	cam.rotation_degrees = Vector3(-40, 0, 0)
	cam.fov = 60
	add_child(cam)
	_cam = cam
	_cam_base = cam.position


var _road_mat: StandardMaterial3D
var _grass_mat: StandardMaterial3D


## Ground with a noise texture + bumps, so it reads as asphalt/dirt instead of flat plastic.
func _ground_mat(dark: Color, light: Color, freq: float, rough: float, uv: Vector3) -> StandardMaterial3D:
	var noise := FastNoiseLite.new()
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = freq
	noise.fractal_octaves = 5
	var tex := NoiseTexture2D.new()
	tex.noise = noise
	tex.seamless = true
	tex.width = 256
	tex.height = 256
	var ramp := Gradient.new()
	ramp.colors = PackedColorArray([dark, light])
	tex.color_ramp = ramp
	var bump := NoiseTexture2D.new()
	bump.noise = noise
	bump.seamless = true
	bump.as_normal_map = true
	bump.bump_strength = 1.5
	bump.width = 256
	bump.height = 256
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.normal_enabled = true
	m.normal_texture = bump
	m.roughness = rough
	m.uv1_scale = uv
	return m


## Darkened screen edges for a cinematic look.
func _add_vignette() -> void:
	var layer := CanvasLayer.new()
	layer.layer = -1
	var tex := GradientTexture2D.new()
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.45)
	tex.fill_to = Vector2(1.15, 0.45)
	var g := Gradient.new()
	g.offsets = PackedFloat32Array([0.0, 0.6, 1.0])
	g.colors = PackedColorArray([Color(0, 0, 0, 0), Color(0, 0, 0, 0.12), Color(0, 0, 0, 0.6)])
	tex.gradient = g
	var r := TextureRect.new()
	r.texture = tex
	r.set_anchors_preset(Control.PRESET_FULL_RECT)
	r.stretch_mode = TextureRect.STRETCH_SCALE
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(r)
	add_child(layer)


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

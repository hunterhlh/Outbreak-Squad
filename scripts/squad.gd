extends Node3D
## Your crowd of soldiers. Handles dragging, shooting, and growing/shrinking.

signal count_changed(count: int)
signal died

const LANE_HALF := 3.7
const MAX_VISIBLE := 55     # we never draw more than this; the number above shows the real count
const MAX_RADIUS := 1.5     # crowd squeezes together so it never gets too wide to move

var count := 1
var peak_count := 1
var drag_speed := 0.022
var gun: Dictionary
var dmg_mult := 1.0
var rate_mult := 1.0
var level: Node3D  # the level, so we can hand it bullets
var active := false

var _owed := 0.0
var _soldiers: Array[Node3D] = []
var _label: Label3D
var _phase := 0.0


func setup(start_count: int, gun_data: Dictionary, troop_data: Dictionary, damage_mult: float, fire_rate_mult: float, lvl: Node3D) -> void:
	gun = gun_data
	level = lvl
	dmg_mult = troop_data.damage * damage_mult
	rate_mult = troop_data.fire_rate * fire_rate_mult

	_label = Label3D.new()
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.font = load("res://assets/fonts/Oswald.ttf")
	_label.font_size = 130
	_label.outline_size = 30
	_label.no_depth_test = true
	_label.modulate = Color.WHITE
	_label.outline_modulate = Color(0.1, 0.3, 0.7)
	add_child(_label)

	set_count(start_count)


var _flashes: Array[MeshInstance3D] = []
var _flash_i := 0


## Quick bright flash at the gun muzzle when a bullet comes out.
func flash_at(world_pos: Vector3) -> void:
	if _flashes.is_empty():
		var q := QuadMesh.new()
		q.size = Vector2(0.28, 0.28)
		var tex := GradientTexture2D.new()
		tex.fill = GradientTexture2D.FILL_RADIAL
		tex.fill_from = Vector2(0.5, 0.5)
		tex.fill_to = Vector2(1.0, 0.5)
		var g := Gradient.new()
		g.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 0.6, 0.1, 0)])
		tex.gradient = g
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		m.albedo_texture = tex
		m.albedo_color = Color(3, 2.2, 1.2)
		q.material = m
		for i in 10:
			var f := MeshInstance3D.new()
			f.mesh = q
			f.visible = false
			f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(f)
			_flashes.append(f)
	var fl := _flashes[_flash_i]
	_flash_i = (_flash_i + 1) % _flashes.size()
	fl.global_position = world_pos + Vector3(0, 0.05, -0.15)
	fl.scale = Vector3.ONE * randf_range(0.7, 1.3)
	fl.visible = true
	get_tree().create_timer(0.045).timeout.connect(func(): fl.visible = false)


func set_count(n: int) -> void:
	count = max(n, 0)
	peak_count = max(peak_count, count)
	_rebuild_visuals()
	count_changed.emit(count)
	if count <= 0:
		died.emit()


func add(n: int) -> void:
	set_count(count + n)
	_pop()


func lose(n: int) -> void:
	set_count(count - n)
	Sfx.play("hurt", 0.1)


func _spacing(visible: int) -> float:
	return min(0.3, (MAX_RADIUS - 0.2) / sqrt(max(float(visible), 1.0)))


## How much stronger than a basic rifle squad you are (1.0 = rifle recruits, no upgrades).
func firepower() -> float:
	var gun_dps: float = gun.fire_rate * gun.damage * gun.pellets * (1.5 if gun.splash > 0.0 else 1.0)
	return dmg_mult * rate_mult * gun_dps / 2.5


## Damage per second if every bullet hits.
func dps() -> float:
	var rate: float = gun.fire_rate * rate_mult
	return gun.damage * gun.pellets * dmg_mult * pow(float(count), GameData.DAMAGE_COUNT_EXP) * rate * (1.5 if gun.splash > 0.0 else 1.0)


func radius() -> float:
	var v: int = min(count, MAX_VISIBLE)
	return _spacing(v) * sqrt(float(v)) + 0.2


func _rebuild_visuals() -> void:
	var want: int = min(count, MAX_VISIBLE)
	while _soldiers.size() < want:
		var s := Models.troop()
		s.scale = Vector3.ONE * Models.CHAR_SCALE
		add_child(s)
		_soldiers.append(s)
	while _soldiers.size() > want:
		_soldiers.pop_back().queue_free()
	# sunflower pattern = nice round blob that grows from the middle
	var sp := _spacing(want)
	for i in _soldiers.size():
		var r := sp * sqrt(float(i))
		var a := float(i) * 2.39996
		_soldiers[i].position = Vector3(cos(a) * r, 0, sin(a) * r * 0.8)
	_label.text = str(count)
	_label.position = Vector3(0, 1.5 + radius() * 0.3, 0)
	position.x = clamp(position.x, -_max_x(), _max_x())


func _max_x() -> float:
	return max(LANE_HALF - radius() * 0.9, 0.0)


func _pop() -> void:
	var t := create_tween()
	t.tween_property(_label, "scale", Vector3.ONE * 1.4, 0.08)
	t.tween_property(_label, "scale", Vector3.ONE, 0.12)


func _unhandled_input(event: InputEvent) -> void:
	if not active:
		return
	if event is InputEventScreenDrag:
		move_by(event.relative.x * drag_speed)


func move_by(dx: float) -> void:
	position.x = clamp(position.x + dx, -_max_x(), _max_x())


func _process(delta: float) -> void:
	if not active or count <= 0:
		return
	# running animation (each soldier a bit out of step so it looks natural)
	_phase += delta * 14.0
	for i in _soldiers.size():
		Models.walk(_soldiers[i], _phase + i * 1.7, 0.7)
	# bullets come out as a steady stream; more soldiers = more bullets per second
	var rate: float = gun.fire_rate * rate_mult
	var shooters := shooter_count()
	var per_sec: float = min(shooters * rate * gun.pellets, GameData.MAX_BULLETS_PER_SEC)
	_owed += per_sec * delta
	while _owed >= 1.0:
		_owed -= 1.0
		_fire_one(shooters)


## How many soldiers are "shooting": 1 guy = 1, 5 = 3, 10 = 4, 25 = 6, 50 = 8, 100 = 12, 400 = 24
func shooter_count() -> int:
	var n := int(round(sqrt(float(count)) * GameData.SHOTS_PER_SQRT))
	return clamp(n, 1, min(count, GameData.MAX_SHOOTERS))


func _fire_one(shooters: int) -> void:
	# total squad damage is split across the bullets we actually draw
	var per_bullet: float = gun.damage * dmg_mult * pow(float(count), GameData.DAMAGE_COUNT_EXP) / float(shooters)
	var x: float = position.x
	if _soldiers.size() > 0:
		x += _soldiers[randi() % min(_soldiers.size(), shooters * 3)].position.x
	var pellets: int = gun.pellets
	Sfx.play("shot_heavy" if (pellets > 1 or gun.splash > 0.0) else "shot", 0.12)
	var wobble: float = GameData.BASE_INACCURACY * (1.0 - GameData.upgrade_value("accuracy"))
	for p in pellets:
		var angle: float = randf_range(-gun.spread, gun.spread)
		if pellets > 1:
			angle = lerp(-gun.spread, gun.spread, p / float(pellets - 1))
		angle += randf_range(-wobble, wobble)
		level.spawn_bullet(Vector3(x, 0.55, -radius() * 0.6), angle, per_bullet, gun, 1.0)

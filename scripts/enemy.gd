extends Node3D
## One enemy. Its stats come from GameData.ENEMIES.

var kind := "grunt"
var hp := 1.0
var max_hp := 1.0
var speed := 1.0
var power := 1
var coins := 1.0
var hit_radius := 0.4
var is_boss := false
var at_line := false  # boss: stopped at your squad and fighting

# random movement personality (see level._wander)
const PATTERNS := ["zigzag", "drift", "lunge", "weave"]
var pattern: String = PATTERNS[randi() % PATTERNS.size()]
var speed_mult := randf_range(0.7, 1.35)
var side_speed := randf_range(1.6, 3.2)     # how fast it moves sideways
var vx := side_speed * (1.0 if randf() < 0.5 else -1.0)
var turn_timer := randf_range(0.3, 1.4)     # zigzag / lunge timing
var lunge_t := 0.0
var weave_freq := randf_range(1.2, 2.6)
var weave_phase := randf() * TAU
var wander_t := 0.0
var stumble := -randf_range(0.0, 4.0)

var _body: Node3D
var _phase := 0.0
var _step_speed := 5.0
var _bar: Node3D
var _bar_fill: MeshInstance3D
var _base_scale := 1.0
var _shape := Vector3.ONE


func setup(type_id: String, hp_mult: float) -> void:
	kind = type_id
	var d: Dictionary = GameData.ENEMIES[type_id]
	max_hp = d.hp * hp_mult
	hp = max_hp
	speed = d.speed
	power = d.power
	coins = d.coins
	is_boss = type_id == "boss"
	_base_scale = d.scale * Models.CHAR_SCALE
	hit_radius = 0.3 * _base_scale + 0.05

	_body = Models.zombie(type_id, randi() % 6)
	_body.scale = Vector3.ONE * d.scale * Models.CHAR_SCALE
	if not is_boss:  # every zombie a little different height/build
		_body.scale *= Vector3(randf_range(0.92, 1.08), randf_range(0.9, 1.12), 1.0)
		_shape = _body.scale / _body.scale.x
	add_child(_body)
	_phase = randf() * TAU
	_step_speed = (9.0 if type_id == "runner" else 5.0) * speed_mult

	if is_boss or type_id == "brute":
		_make_hp_bar(d.scale)
	if is_boss:  # big bad boss: walks out of a ring of fire
		var aura := Models.fire(2.2)
		aura.position.y = 0.2
		add_child(aura)
		var tag := Label3D.new()
		tag.text = "BOSS"
		tag.font_size = 120
		tag.outline_size = 28
		tag.modulate = Color(1, 0.3, 0.3)
		tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		tag.position.y = d.scale * 1.3 + 0.9
		add_child(tag)


func _make_hp_bar(s: float) -> void:
	_bar = Node3D.new()
	_bar.position.y = 0.95 * s + 0.35
	add_child(_bar)
	var bg := MeshInstance3D.new()
	var bg_mesh := BoxMesh.new()
	bg_mesh.size = Vector3(0.5 * s + 0.4, 0.14, 0.02)
	bg.mesh = bg_mesh
	var bg_mat := StandardMaterial3D.new()
	bg_mat.albedo_color = Color(0.1, 0.1, 0.1)
	bg_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bg.material_override = bg_mat
	_bar.add_child(bg)
	_bar_fill = MeshInstance3D.new()
	var fill_mesh := BoxMesh.new()
	fill_mesh.size = Vector3(0.5 * s + 0.4, 0.12, 0.03)
	_bar_fill.mesh = fill_mesh
	var fill_mat := StandardMaterial3D.new()
	fill_mat.albedo_color = Color(1, 0.25, 0.25)
	fill_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_bar_fill.material_override = fill_mat
	_bar.add_child(_bar_fill)


## Returns true if this hit killed it.
func hit(dmg: float) -> bool:
	hp -= dmg
	if _bar_fill:
		var f: float = clamp(hp / max_hp, 0.0, 1.0)
		_bar_fill.scale.x = max(f, 0.001)
		_bar_fill.position.x = -(1.0 - f) * (_bar_fill.mesh as BoxMesh).size.x / 2.0
	if not is_boss:
		_body.scale = _shape * _base_scale * 1.15
	return hp <= 0.0


func _process(delta: float) -> void:
	if not _body:
		return
	if not is_boss:
		_body.scale = _body.scale.lerp(_shape * _base_scale, delta * 12.0)
	if not at_line:
		_phase += delta * _step_speed
		Models.shamble(_body, _phase, 0.6)


func die() -> void:
	set_process(false)
	var t := create_tween()
	t.tween_property(self, "scale", Vector3(1.3, 0.05, 1.3), 0.15)
	t.tween_callback(queue_free)

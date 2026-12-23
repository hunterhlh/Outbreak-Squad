extends Node3D
## One level: spawns gates and enemy waves, moves everything toward the squad,
## handles bullets hitting stuff, and decides win/lose.

signal won(coins: int)
signal lost
signal boss_hp_changed(fraction: float)  # -1 = hide the bar

const SquadScript := preload("res://scripts/squad.gd")
const GateScript := preload("res://scripts/gate.gd")
const EnemyScript := preload("res://scripts/enemy.gd")

const SPAWN_Z := -50.0
const LINE_Z := -0.4          # where things "reach" the squad
const BOSS_WALK_SPEED := 3.0

var level_num := 1
var squad: Node3D
var gates: Array = []
var enemies: Array = []
var bullets: Array = []   # each one: {node, vel, dmg, splash, gain, dist}
var events: Array = []
var time := 0.0
var running := false
var finished := false
var coins_earned := 0.0
var boss: Node3D = null
var revived := false

var _bullet_mesh: CapsuleMesh
var _bullet_mats := {}
var _next_pair := 0
var _rng := RandomNumberGenerator.new()
var _spawn_hp_bonus := 1.0
var _segments := 1
var _seg_hp := 1.0  # zombies start each level softer and toughen up as it goes
var _boss_drain := 0.0
var _waiting_clear := false
var _groan_t := 1.0
var _boss_drain_rate := 1.0
var _boss_summon := 2.0
var _hp_mult := 1.0
var _boss_mult := 1.0


## mods comes from Campaign.level_mods(): level, hp, crowd, adapt, speed, runners,
## brutes_every, boss, summon, final, seed. A plain int works too (old endless mode / tests).
var mods := {}


func setup(m) -> void:
	if typeof(m) == TYPE_INT:
		m = {"level": m}
	mods = {"hp": 1.0, "crowd": 1.0, "adapt": 0.0, "speed": 1.0, "runners": 0.2,
		"brutes_every": false, "boss": 1.0, "summon": 1.0, "final": true, "seed": 0}
	mods.merge(m, true)
	var n: int = int(mods.level)
	level_num = n
	_hp_mult = GameData.zombie_hp_mult(n) * mods.hp
	_boss_mult = GameData.boss_hp_mult(n)
	var gun: Dictionary = GameData.GUNS[Save.data.gun]
	var troop: Dictionary = GameData.TROOPS[Save.data.troop]

	squad = SquadScript.new()
	add_child(squad)
	var start_count: int = GameData.BASE_START + int(GameData.upgrade_value("start_troops")) + int(troop.bonus_start)
	squad.setup(start_count, gun, troop,
		1.0 + GameData.upgrade_value("damage"),
		1.0 + GameData.upgrade_value("fire_rate"), self)
	squad.died.connect(_on_squad_died)
	# zombies "evolve" to match part of your upgrades (more on harder contracts)
	_hp_mult *= pow(max(1.0, squad.firepower()), float(mods.adapt))

	_bullet_mesh = CapsuleMesh.new()  # a stretched streak = tracer
	_bullet_mesh.radius = 0.05
	_bullet_mesh.height = 0.8
	_bullet_mesh.radial_segments = 6
	_bullet_mesh.rings = 1
	_build_events()


func start() -> void:
	running = true
	squad.active = true


# ---------------- LEVEL LAYOUT ----------------
# Same level number = same layout every time (seeded random), so levels feel designed.

var _events_total := 1
var gate_best := -999.0   # highest "+" gate passed this district (for balance logs)


## How far through the district you got (0..1). Used for the "so close!" lose screen.
func progress() -> float:
	if boss != null:
		return 0.9 + 0.1 * (1.0 - boss.hp / boss.max_hp)
	return clamp(1.0 - float(events.size()) / float(_events_total), 0.0, 1.0)


func _build_events() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = level_num * 7919 + 13 + int(mods.seed)
	_rng.seed = level_num * 104729 + 7 + int(mods.seed)
	var t := 0.3
	var segments: int = 5 + int(min(level_num, 12) / 3.0)
	_segments = segments
	for i in segments:
		# a pair of gates with a wall of zombies in front you have to chew through...
		events.append({"t": t, "type": "gates", "pair": _gate_pair(rng, i), "i": i})
		t += 3.6
		# ...then a horde comes at you
		events.append({"t": t, "type": "wave", "i": i})
		t += 3.6
	if mods.final:
		events.append({"t": t + 2.5, "type": "boss"})
	else:
		events.append({"t": t + 1.0, "type": "clear"})  # district ends once the last horde is dead
	_events_total = max(1, events.size())


func _gate_pair(rng: RandomNumberGenerator, i: int) -> Array:
	var s := 1.0 + 0.1 * (level_num - 1)
	var add_v := float(int(rng.randi_range(3, 6) * s))
	var big_add := float(int(rng.randi_range(7, 12) * s))
	var neg_v := -float(int(rng.randi_range(6, 12) * s))
	var mul_v := 2.0
	var options := [
		[["add", add_v], ["add", big_add]],
		[["add", add_v], ["mul", mul_v]],
		[["add", neg_v], ["add", add_v]],
		[["add", neg_v], ["add", big_add]],
		[["add", big_add], ["add", neg_v]],
		[["add", add_v], ["add", neg_v]],
		[["add", neg_v], ["add", add_v]],
		[["add", add_v], ["add", big_add]],
	]
	var pick: Array = options[rng.randi() % options.size()]
	if i == 0:
		pick = options[0]  # first gates are always friendly
	if rng.randf() < 0.5:
		pick = [pick[1], pick[0]]
	return pick


## A loose crowd of zombies somewhere on the road.
func _horde(rng: RandomNumberGenerator, i: int) -> Array:
	var n := level_num
	var amount := _amount(GameData.HORDE_BASE + n * GameData.HORDE_PER_LEVEL, GameData.HORDE_PER_POWER)
	var width := rng.randf_range(3.5, 6.6)
	var center := rng.randf_range(-3.3 + width / 2.0, 3.3 - width / 2.0)
	var out := _pack(rng, amount, center, width, 0.0)
	if n >= GameData.ENEMIES.brute.from_level and (i % 2 == 1 or mods.brutes_every):
		for b in 1 + int((n - 2) / 4.0):
			out.append(["brute", rng.randf_range(-2.5, 2.5), -out.size() / 7.0 * 0.7 - 1.5 - b * 2.0])
	return out


## A tight wall across the whole road, sitting just in front of the gates.
func _wall(rng: RandomNumberGenerator, i: int, guard_x: float) -> Array:
	var n := level_num
	if i == 0:
		return []  # first gates are free
	var amount := _amount(GameData.WALL_BASE + n * GameData.WALL_PER_LEVEL, GameData.WALL_PER_POWER)
	# 75% of the wall protects the better gate, the rest is a thin line in front of the other one
	var heavy := int(amount * 0.75)
	var out := _pack(rng, heavy, guard_x, 3.3, 2.5)
	out.append_array(_pack(rng, amount - heavy, -guard_x, 3.3, 2.5))
	if n >= 5 and i % 2 == 0:
		out.append(["brute", guard_x + rng.randf_range(-0.8, 0.8), 2.0])
	return out


## Zombie count grows with how strong your squad is right now, so there's always pressure.
## Past the cap we make them tougher instead of adding more (keeps phones fast).
func _amount(base: float, per_power: float) -> int:
	var power := pow(float(squad.count), GameData.DAMAGE_COUNT_EXP)
	# upgrades/guns make you stronger, and part of that brings bigger hordes (= more coins + chaos)
	power *= pow(squad.firepower(), GameData.FIREPOWER_CROWD)
	var amount := base + per_power * power
	# zombies still alive from earlier waves count against this one, so they don't pile up into an avalanche
	var alive := 0
	for e in enemies:
		if not e.is_boss:
			alive += 1
	amount = max(amount * 0.35, amount - alive * GameData.BACKLOG_DISCOUNT)
	amount *= GameData.crowd_mult(level_num)  # early levels go easy while people learn
	amount *= float(mods.crowd)
	_spawn_hp_bonus = max(1.0, amount / GameData.MAX_ZOMBIES_PER_SPAWN)
	return int(min(amount, GameData.MAX_ZOMBIES_PER_SPAWN))


## Lines zombies up in rows. Returns [type, x, z_offset] for each.
func _pack(rng: RandomNumberGenerator, amount: int, center: float, width: float, z_start: float) -> Array:
	var out := []
	var per_row: int = clamp(int(width / 0.55), 3, 12)
	for k in amount:
		var type := "grunt"
		if level_num >= GameData.ENEMIES.runner.from_level and rng.randf() < float(mods.runners):
			type = "runner"
		var col := k % per_row
		var row := int(k / float(per_row))
		var x: float = center - width / 2.0 + (col + 0.5) * width / per_row + rng.randf_range(-0.15, 0.15)
		out.append([type, clamp(x, -3.4, 3.4), z_start - row * 0.7 - rng.randf() * 0.3])
	return out


# ---------------- MAIN LOOP ----------------

func _process(delta: float) -> void:
	if not running:
		return
	time += delta
	while events.size() > 0 and events[0].t <= time:
		_run_event(events.pop_front())
	_move_gates(delta)
	if running:
		_move_enemies(delta)
	if running:
		_move_bullets(delta)
	_move_splats(delta)
	# the horde groans now and then
	_groan_t -= delta
	if _groan_t <= 0.0 and enemies.size() > 0:
		_groan_t = randf_range(1.8, 3.5)
		Sfx.pick("groan", 3, 0.12)
	if _waiting_clear and running and enemies.is_empty():
		_win()


var debug := false


func _run_event(e: Dictionary) -> void:
	if e.has("i"):
		var f: float = float(e.i) / max(1.0, float(_segments - 1))
		_seg_hp = lerp(GameData.LEVEL_START_HP, GameData.LEVEL_END_HP, f)
	if debug:
		print("  t=%4.1f %-5s count=%d alive_z=%d" % [time, e.type, squad.count, enemies.size()])
	match e.type:
		"gates":
			var pair_id := _next_pair
			_next_pair += 1
			var xs := [-1.85, 1.85]
			for side in 2:
				var g: Node3D = GateScript.new()
				add_child(g)
				g.setup(e.pair[side][0], e.pair[side][1], 3.5)
				g.pair_id = pair_id
				g.position = Vector3(xs[side], 0, SPAWN_Z)
				gates.append(g)
			# the better gate (for your squad right now) gets the thick wall in front of it
			var better := 0 if gates[gates.size() - 2].apply(squad.count) >= gates[gates.size() - 1].apply(squad.count) else 1
			for item in _wall(_rng, e.i, xs[better]):
				_spawn_enemy(item[0], Vector3(item[1], 0, SPAWN_Z + item[2]))
		"wave":
			for item in _horde(_rng, e.i):
				_spawn_enemy(item[0], Vector3(item[1], 0, SPAWN_Z + item[2]))
		"clear":
			_waiting_clear = true
		"boss":
			boss = _spawn_enemy("boss", Vector3(0, 0, -45.0))
			Sfx.play("impact")
			Sfx.play("boss_roar", 0.0)
			_shake(0.7)
			Sfx.buzz(200)
			# boss toughness is sized to YOUR squad right now: it takes about this many seconds
			# of perfect aim to kill, so missing shots costs you
			boss.max_hp = squad.dps() * GameData.boss_seconds(level_num) * float(mods.boss)
			boss.hp = boss.max_hp
			_boss_drain_rate = max(1.0, squad.count * GameData.boss_drain_pct(level_num))
			boss_hp_changed.emit(1.0)


func _spawn_enemy(type: String, pos: Vector3) -> Node3D:
	var e: Node3D = EnemyScript.new()
	add_child(e)
	e.setup(type, _boss_mult if type == "boss" else _hp_mult * _spawn_hp_bonus * _seg_hp)
	e.speed *= float(mods.speed)
	e.position = pos
	e.rotation.y = PI
	enemies.append(e)
	return e


func _move_gates(delta: float) -> void:
	for g in gates.duplicate():
		if not is_instance_valid(g) or g.is_queued_for_deletion():
			continue
		g.position.z += GameData.WORLD_SPEED * delta
		if g.position.z >= LINE_Z:
			_resolve_pair(g.pair_id)
			if not running:
				return


func _resolve_pair(pair_id: int) -> void:
	var pair := gates.filter(func(x): return x.pair_id == pair_id)
	var best: Node3D = pair[0]
	for g in pair:
		if abs(g.position.x - squad.position.x) < abs(best.position.x - squad.position.x):
			best = g
	var before: int = squad.count
	var after: int = best.apply(before)
	if best.op == "add":
		gate_best = max(gate_best, best.value)
	for g in pair:
		gates.erase(g)
		g.queue_free()
	if after > before:
		squad.add(after - before)
		Meta.track("gates")
		Meta.track("peak", squad.count)
		Sfx.play("gate_good", 0.03)
		Sfx.buzz(18)
		_float_text("+%d" % (after - before), Color("4cd964"))
	else:
		squad.set_count(after)
		Sfx.play("gate_bad", 0.03)
		Sfx.buzz(60)
		_shake(0.25)
		_float_text("%d" % (after - before), Color("ff3b30"))


func _move_enemies(delta: float) -> void:
	var line: float = LINE_Z - squad.radius() * 0.8
	for e in enemies.duplicate():
		if e.is_boss:
			_move_boss(e, delta)
		else:
			_wander(e, delta)
			if e.position.z >= line:
				_remove_enemy(e, false)
				squad.lose(e.power)
		if not running:
			return


## Zombies don't march in a straight line: each one has its own speed, weaves side to side,
## stumbles now and then, and drifts toward you once it gets close.
func _wander(e: Node3D, delta: float) -> void:
	e.wander_t += delta
	e.stumble -= delta
	if e.stumble < -randf_range(2.0, 5.0):
		e.stumble = randf_range(0.25, 0.6)  # trips for a moment
	var slow := 0.35 if e.stumble > 0.0 else 1.0
	e.position.z += (GameData.WORLD_SPEED + e.speed * e.speed_mult * slow) * delta
	var dx := 0.0
	e.turn_timer -= delta
	match e.pattern:
		"zigzag":  # sharp left-right switches
			if e.turn_timer <= 0.0:
				e.vx = -sign(e.vx) * e.side_speed
				e.turn_timer = randf_range(0.5, 1.2)
			dx = e.vx
		"drift":  # slides diagonally, bounces off the road edges
			dx = e.vx * 0.8
		"lunge":  # walks straight, then suddenly dives sideways
			if e.turn_timer <= 0.0:
				e.vx = e.side_speed * 2.2 * (1.0 if randf() < 0.5 else -1.0)
				e.turn_timer = randf_range(1.2, 2.6)
				e.lunge_t = 0.35
			e.lunge_t -= delta
			dx = e.vx if e.lunge_t > 0.0 else 0.0
		_:  # weave: smooth wide S-curves
			dx = e.side_speed * 1.2 * cos(e.weave_freq * e.wander_t + e.weave_phase)
	# right before contact they lurch at you
	if e.position.z > -4.0:
		dx += clamp(squad.position.x - e.position.x, -1.0, 1.0) * 2.5
	var old_x: float = e.position.x
	e.position.x += dx * delta * slow
	if abs(e.position.x) > 3.4:  # bounce off the road edges
		e.position.x = clamp(e.position.x, -3.4, 3.4)
		e.vx = -e.vx
	# turn to face where it's heading
	var turn: float = atan2((e.position.x - old_x) / max(delta, 0.001), GameData.WORLD_SPEED)
	e.rotation.y = lerp_angle(e.rotation.y, PI - turn * 0.8, delta * 6.0)


func _move_boss(e: Node3D, delta: float) -> void:
	var stop_z: float = LINE_Z - squad.radius() - e.hit_radius
	e.wander_t += delta
	# the boss strafes unpredictably, so you have to chase it with your aim
	e.turn_timer -= delta
	if e.turn_timer <= 0.0:
		e.turn_timer = randf_range(1.0, 2.2)
		e.vx = randf_range(-3.0, 3.0)  # where it's heading next
	e.position.x = clamp(move_toward(e.position.x, e.vx, GameData.BOSS_SIDE_SPEED * delta), -3.0, 3.0)
	# and it keeps calling in packs of zombies
	_boss_summon -= delta
	if _boss_summon <= 0.0:
		_boss_summon = GameData.BOSS_SUMMON_EVERY
		var pack := int((GameData.BOSS_SUMMON_BASE + GameData.BOSS_SUMMON_PER_LEVEL * level_num) * float(mods.summon))
		pack = min(pack, 2 + int(squad.count * 0.3))  # never bury a small squad
		for k in pack:
			_spawn_enemy("runner" if k % 3 == 0 else "grunt",
				Vector3(clamp(e.position.x + randf_range(-2.5, 2.5), -3.4, 3.4), 0, e.position.z - 1.0 - randf() * 2.0))
	if e.position.z < stop_z:
		e.position.z = min(e.position.z + BOSS_WALK_SPEED * delta, stop_z)
		e.at_line = false
	else:
		# boss reached the squad: it hunts you down and slams the ground
		if not e.at_line:
			_slam_t = 2.0
			Sfx.play("boss_roar")
			_shake(0.3)
		e.at_line = true
		e.vx = squad.position.x   # chase the squad instead of wandering
		_boss_slam(e, delta)
		if abs(e.position.x - squad.position.x) > e.hit_radius + squad.radius() * 0.6:
			return  # out of its claws for now (it's coming though)
		_boss_drain += _boss_drain_rate * delta
		if _boss_drain >= 1.0:
			var n := int(_boss_drain)
			_boss_drain -= n
			squad.lose(n)
			_shake(0.12)
			Sfx.buzz(25)


var _slam_t := 2.0
var _slam_ring: MeshInstance3D = null
var _slam_x := 0.0
const SLAM_EVERY := 3.2
const SLAM_WINDUP := 0.9
const SLAM_RADIUS := 2.2


## Every few seconds the boss marks a red circle where you stand, then smashes it.
## Get out of the circle in time or lose a big chunk of the squad.
func _boss_slam(e: Node3D, delta: float) -> void:
	_slam_t -= delta
	if _slam_ring == null and _slam_t <= SLAM_WINDUP:
		_slam_x = squad.position.x
		_slam_ring = MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		cyl.top_radius = SLAM_RADIUS
		cyl.bottom_radius = SLAM_RADIUS
		cyl.height = 0.02
		cyl.radial_segments = 40
		_slam_ring.mesh = cyl
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = Color(1.6, 0.1, 0.05, 0.35)
		_slam_ring.material_override = m
		_slam_ring.position = Vector3(_slam_x, 0.06, squad.position.z)
		_slam_ring.scale = Vector3(0.2, 1, 0.2)
		add_child(_slam_ring)
		var t := _slam_ring.create_tween()
		t.tween_property(_slam_ring, "scale", Vector3.ONE, SLAM_WINDUP * 0.8).set_trans(Tween.TRANS_CUBIC)
		# boss rears up
		var b := e.create_tween()
		b.tween_property(e, "position:y", 0.9, SLAM_WINDUP * 0.85).set_trans(Tween.TRANS_SINE)
		b.tween_property(e, "position:y", 0.0, SLAM_WINDUP * 0.15).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		Sfx.play("groan0", 0.1)
	if _slam_t <= 0.0:
		_slam_t = SLAM_EVERY
		Sfx.play("impact")
		_shake(0.7)
		Sfx.buzz(90)
		if abs(squad.position.x - _slam_x) < SLAM_RADIUS:
			var n: int = max(1, int(ceil(squad.count * min(0.1 + 0.004 * level_num, 0.22))))
			squad.lose(n)
			_float_text("-%d" % n, Color("ff3b30"))
		if _slam_ring:
			var r := _slam_ring
			_slam_ring = null
			var f := r.create_tween()
			f.tween_property(r, "scale", Vector3(1.3, 1, 1.3), 0.15)
			f.tween_callback(r.queue_free)


# ---------------- BULLETS ----------------

func spawn_bullet(pos: Vector3, angle: float, dmg: float, gun: Dictionary, gain: float) -> void:
	var node := MeshInstance3D.new()
	node.mesh = _bullet_mesh
	if not _bullet_mats.has(gun.color):
		# bright tracer that blooms (HDR color > 1)
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = GameData.color(gun.color) * 3.5
		_bullet_mats[gun.color] = m
	node.material_override = _bullet_mats[gun.color]
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var dir := Vector3(sin(angle), 0, -cos(angle))
	node.position = pos
	node.rotation = Vector3(-PI / 2.0, -angle, 0)  # lay the streak along its flight path
	if gun.splash > 0.0:
		node.scale = Vector3.ONE * 2.2
	add_child(node)
	squad.flash_at(pos)
	bullets.append({"node": node, "vel": dir * gun.speed, "dmg": dmg, "splash": gun.splash, "gain": gain, "dist": 0.0})


func _move_bullets(delta: float) -> void:
	for i in range(bullets.size() - 1, -1, -1):
		var b: Dictionary = bullets[i]
		var node: Node3D = b.node
		var old_z := node.position.z
		var step: Vector3 = b.vel * delta
		node.position += step
		b.dist += step.length()
		var hit := false
		for e in enemies:
			var r: float = e.hit_radius + 0.1
			if abs(node.position.x - e.position.x) < r and node.position.z <= e.position.z + r and old_z >= e.position.z - r:
				_damage(e, b.dmg, b.splash)
				hit = true
				break
		if not hit:
			for g in gates:
				if abs(node.position.x - g.position.x) < g.width / 2.0 and node.position.z <= g.position.z and old_z >= g.position.z:
					g.on_hit(1.0)  # each bullet = +1
					hit = true
					break
		if not running:
			return  # level just ended (bullets already cleared)
		if hit or b.dist > GameData.BULLET_RANGE:
			node.queue_free()
			bullets.remove_at(i)


func _damage(target: Node3D, dmg: float, splash: float) -> void:
	var targets := [target]
	if splash > 0.0:
		targets = enemies.filter(func(e): return e.position.distance_to(target.position) <= splash)
	for e in targets:
		if e.hit(dmg):
			coins_earned += e.coins
			Meta.track("kills")
			_remove_enemy(e, true)
			Sfx.pick("zdie", 3, 0.15)
			if e == boss:
				boss = null
				Meta.track("boss")
				boss_hp_changed.emit(-1.0)
				Sfx.play("impact")
				_shake(0.9)
				Sfx.buzz(250)
				_win()
		else:
			Sfx.play("hit", 0.2)
			if e == boss:
				boss_hp_changed.emit(e.hp / e.max_hp)


func _remove_enemy(e: Node3D, killed: bool) -> void:
	enemies.erase(e)
	if killed:
		_splat(e.position, e._base_scale)
		e.die()
	else:
		e.queue_free()


# ---------------- JUICE ----------------

func _shake(amount: float) -> void:
	var m := get_parent()
	if m and m.has_method("shake"):
		m.shake(amount)


## Big "+12" / "-8" that floats up out of the squad.
func _float_text(text: String, color: Color) -> void:
	var l := Label3D.new()
	l.text = text
	l.font = load("res://assets/fonts/Oswald.ttf")
	l.font_size = 170
	l.outline_size = 36
	l.modulate = color
	l.outline_modulate = Color(0, 0, 0, 0.8)
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.position = squad.position + Vector3(0, 2.2, -0.5)
	add_child(l)
	l.scale = Vector3.ONE * 0.4
	var t := create_tween().set_parallel(true)
	t.tween_property(l, "scale", Vector3.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	t.tween_property(l, "position:y", l.position.y + 1.6, 1.0)
	t.tween_property(l, "modulate:a", 0.0, 0.5).set_delay(0.6)
	t.chain().tween_callback(l.queue_free)


# ---------------- GORE SPLATS ----------------
var _splats: Array[MeshInstance3D] = []
var _splat_mesh: QuadMesh


## Dark blood/goo stain left on the road where a zombie drops (recycled, max 40).
func _splat(at: Vector3, size: float) -> void:
	if not _splat_mesh:
		var tex := GradientTexture2D.new()
		tex.fill = GradientTexture2D.FILL_RADIAL
		tex.fill_from = Vector2(0.5, 0.5)
		tex.fill_to = Vector2(1.0, 0.5)
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.45, 0.75, 1.0])
		g.colors = PackedColorArray([Color(0.28, 0.02, 0.02, 0.9), Color(0.22, 0.03, 0.02, 0.8), Color(0.15, 0.2, 0.05, 0.4), Color(0, 0, 0, 0)])
		tex.gradient = g
		var m := StandardMaterial3D.new()
		m.albedo_texture = tex
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_splat_mesh = QuadMesh.new()
		_splat_mesh.orientation = PlaneMesh.FACE_Y
		_splat_mesh.size = Vector2(0.7, 0.7)
		_splat_mesh.material = m
	var s: MeshInstance3D
	if _splats.size() >= 40:
		s = _splats.pop_front()
	else:
		s = MeshInstance3D.new()
		s.mesh = _splat_mesh
		s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(s)
	_splats.append(s)
	s.position = Vector3(at.x, 0.015 + _splats.size() * 0.0002, at.z)
	s.rotation.y = randf() * TAU
	s.scale = Vector3.ONE * size * randf_range(0.8, 1.3)


func _move_splats(delta: float) -> void:
	if boss != null:
		return
	for s in _splats:
		s.position.z += GameData.WORLD_SPEED * delta


# ---------------- WIN / LOSE ----------------

func _win() -> void:
	if finished:
		return
	finished = true
	running = false
	squad.active = false
	for e in enemies.duplicate():
		_remove_enemy(e, true)
	_clear_bullets()
	var bonus := 20 + level_num * 6
	var total := int((coins_earned + bonus) * (1.0 + GameData.upgrade_value("coin_bonus")))
	await get_tree().create_timer(0.8).timeout
	won.emit(total)


func _on_squad_died() -> void:
	if not running:
		return
	running = false
	squad.active = false
	_clear_bullets()
	lost.emit()


func _clear_bullets() -> void:
	for b in bullets:
		b.node.queue_free()
	bullets.clear()


func revive() -> void:
	revived = true
	squad.set_count(max(6, int(squad.peak_count * 0.4)))
	for e in enemies.duplicate():
		if not e.is_boss and e.position.z > -25.0:
			_remove_enemy(e, true)
	if boss:
		boss.position.z -= 10.0
		boss.at_line = false
		boss.position.y = 0.0
	_boss_drain = 0.0
	_slam_t = 2.0
	if _slam_ring:
		_slam_ring.queue_free()
		_slam_ring = null
	running = true
	squad.active = true

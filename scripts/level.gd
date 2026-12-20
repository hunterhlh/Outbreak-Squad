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

var _bullet_mesh: SphereMesh
var _bullet_mats := {}
var _next_pair := 0
var _rng := RandomNumberGenerator.new()
var _spawn_hp_bonus := 1.0
var _segments := 1
var _seg_hp := 1.0  # zombies start each level softer and toughen up as it goes
var _boss_drain := 0.0
var _hp_mult := 1.0
var _boss_mult := 1.0


func setup(n: int) -> void:
	level_num = n
	var k := float(n - 1)
	_hp_mult = GameData.zombie_hp_mult(n)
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

	_bullet_mesh = SphereMesh.new()
	_bullet_mesh.radius = 0.07
	_bullet_mesh.height = 0.14
	_build_events()


func start() -> void:
	running = true
	squad.active = true


# ---------------- LEVEL LAYOUT ----------------
# Same level number = same layout every time (seeded random), so levels feel designed.

func _build_events() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = level_num * 7919 + 13
	_rng.seed = level_num * 104729 + 7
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
	events.append({"t": t + 2.5, "type": "boss"})


func _gate_pair(rng: RandomNumberGenerator, i: int) -> Array:
	var s := 1.0 + 0.1 * (level_num - 1)
	var add_v := float(int(rng.randi_range(2, 5) * s))
	var big_add := float(int(rng.randi_range(5, 9) * s))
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
	if n >= GameData.ENEMIES.brute.from_level and i % 2 == 1:
		for b in 1 + int((n - 2) / 4.0):
			out.append(["brute", rng.randf_range(-2.5, 2.5), -out.size() / 7.0 * 0.7 - 1.5 - b * 2.0])
	return out


## A tight wall across the whole road, sitting just in front of the gates.
func _wall(rng: RandomNumberGenerator, i: int) -> Array:
	var n := level_num
	if i == 0:
		return []  # first gates are free
	var amount := _amount(GameData.WALL_BASE + n * GameData.WALL_PER_LEVEL, GameData.WALL_PER_POWER)
	var out := _pack(rng, amount, 0.0, 6.6, 2.5)
	if n >= 5 and i % 2 == 0:
		out.append(["brute", rng.randf_range(-1.5, 1.5), 2.0])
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
	_spawn_hp_bonus = max(1.0, amount / GameData.MAX_ZOMBIES_PER_SPAWN)
	return int(min(amount, GameData.MAX_ZOMBIES_PER_SPAWN))


## Lines zombies up in rows. Returns [type, x, z_offset] for each.
func _pack(rng: RandomNumberGenerator, amount: int, center: float, width: float, z_start: float) -> Array:
	var out := []
	var per_row: int = clamp(int(width / 0.55), 3, 12)
	for k in amount:
		var type := "grunt"
		if level_num >= GameData.ENEMIES.runner.from_level and rng.randf() < 0.2:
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
			for item in _wall(_rng, e.i):
				_spawn_enemy(item[0], Vector3(item[1], 0, SPAWN_Z + item[2]))
		"wave":
			for item in _horde(_rng, e.i):
				_spawn_enemy(item[0], Vector3(item[1], 0, SPAWN_Z + item[2]))
		"boss":
			boss = _spawn_enemy("boss", Vector3(0, 0, -45.0))
			boss_hp_changed.emit(1.0)


func _spawn_enemy(type: String, pos: Vector3) -> Node3D:
	var e: Node3D = EnemyScript.new()
	add_child(e)
	e.setup(type, _boss_mult if type == "boss" else _hp_mult * _spawn_hp_bonus * _seg_hp)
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
	for g in pair:
		gates.erase(g)
		g.queue_free()
	if after > before:
		squad.add(after - before)
	else:
		squad.set_count(after)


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
	# the boss stalks you: lumbers toward your side of the road with a heavy sway
	var target_x: float = squad.position.x + sin(e.wander_t * 0.9) * 1.6
	e.position.x = clamp(move_toward(e.position.x, target_x, GameData.BOSS_SIDE_SPEED * delta), -3.0, 3.0)
	if e.position.z < stop_z:
		e.position.z = min(e.position.z + BOSS_WALK_SPEED * delta, stop_z)
		e.at_line = false
	else:
		# boss reached the squad: it eats soldiers while it's on top of them
		e.at_line = true
		if abs(e.position.x - squad.position.x) > e.hit_radius + squad.radius() * 0.6:
			return  # you dodged out of its reach (but now you have to aim to hit it)
		_boss_drain += e.power * (1.0 + 0.25 * (level_num - 1)) * delta
		if _boss_drain >= 1.0:
			var n := int(_boss_drain)
			_boss_drain -= n
			squad.lose(n)


# ---------------- BULLETS ----------------

func spawn_bullet(pos: Vector3, angle: float, dmg: float, gun: Dictionary, gain: float) -> void:
	var node := MeshInstance3D.new()
	node.mesh = _bullet_mesh
	if not _bullet_mats.has(gun.color):
		var m := StandardMaterial3D.new()
		m.albedo_color = GameData.color(gun.color)
		m.emission_enabled = true
		m.emission = GameData.color(gun.color)
		m.emission_energy_multiplier = 2.0
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_bullet_mats[gun.color] = m
	node.material_override = _bullet_mats[gun.color]
	if gun.splash > 0.0:
		node.scale = Vector3.ONE * 2.5
	node.position = pos
	add_child(node)
	var dir := Vector3(sin(angle), 0, -cos(angle))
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
			_remove_enemy(e, true)
			if e == boss:
				boss = null
				boss_hp_changed.emit(-1.0)
				_win()
		elif e == boss:
			boss_hp_changed.emit(e.hp / e.max_hp)


func _remove_enemy(e: Node3D, killed: bool) -> void:
	enemies.erase(e)
	if killed:
		e.die()
	else:
		e.queue_free()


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
	_boss_drain = 0.0
	running = true
	squad.active = true

extends Node
## Builds every character and prop out of colored boxes, in code. No art files needed.
## Characters face -Z (forward). Each character is:
##   root (Node3D)
##     child 0 = Body (everything except legs)
##     child 1 = LegL, child 2 = LegR   (rotate these to walk)

var _cache := {}
var _mat: StandardMaterial3D
var _glow: StandardMaterial3D

const CHAR_SCALE := 1.3  # makes every character bigger on screen



func _ready() -> void:
	_mat = StandardMaterial3D.new()
	_mat.vertex_color_use_as_albedo = true
	_mat.vertex_color_is_srgb = true
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat.roughness = 0.9
	_glow = StandardMaterial3D.new()
	_glow.vertex_color_use_as_albedo = true
	_glow.vertex_color_is_srgb = true
	_glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_glow.cull_mode = BaseMaterial3D.CULL_DISABLED


# ---------------- box builder ----------------

class Builder:
	const DIRS := [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 1, 0), Vector3(0, -1, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]
	var solid := SurfaceTool.new()
	var glow := SurfaceTool.new()
	var has_glow := false
	var has_solid := false

	func _init() -> void:
		solid.begin(Mesh.PRIMITIVE_TRIANGLES)
		glow.begin(Mesh.PRIMITIVE_TRIANGLES)

	func box(center: Vector3, size: Vector3, hex: String, glowing := false) -> void:
		part(center, Vector3.ZERO, Vector3.ZERO, size, hex, glowing)

	## A box hung off a pivot point (like a shoulder or neck), rotated by rot (radians).
	## local_center is where the box sits relative to the pivot before rotating.
	func part(pivot: Vector3, rot: Vector3, local_center: Vector3, size: Vector3, hex: String, glowing := false) -> void:
		var st := glow if glowing else solid
		if glowing:
			has_glow = true
		else:
			has_solid = true
		var basis := Basis.from_euler(rot)
		var col := Color.html(hex)
		var h := size / 2.0
		for n: Vector3 in DIRS:
			var u := Vector3(n.y, n.z, n.x)
			var v: Vector3 = n.cross(u)
			var c: Vector3 = local_center + n * h
			var uu: Vector3 = u * h
			var vv: Vector3 = v * h
			var p := [c - uu - vv, c + uu - vv, c + uu + vv, c - uu + vv]
			var shade: float = 1.0 + n.y * 0.12
			st.set_color(Color(col.r * shade, col.g * shade, col.b * shade))
			st.set_normal(basis * n)
			for idx in [0, 1, 2, 0, 2, 3]:
				st.add_vertex(pivot + basis * (p[idx] as Vector3))

	## Where a point on a rotated part ends up (used to attach heads/arms to a leaning torso).
	func at(pivot: Vector3, rot: Vector3, local: Vector3) -> Vector3:
		return pivot + Basis.from_euler(rot) * local

	func build(mat: Material, glow_mat: Material) -> ArrayMesh:
		var mesh := ArrayMesh.new()
		if has_solid:
			solid.commit(mesh)
			mesh.surface_set_material(mesh.get_surface_count() - 1, mat)
		if has_glow:
			glow.commit(mesh)
			mesh.surface_set_material(mesh.get_surface_count() - 1, glow_mat)
		return mesh


func _mesh(key: String, maker: Callable) -> ArrayMesh:
	if not _cache.has(key):
		var b := Builder.new()
		maker.call(b)
		_cache[key] = b.build(_mat, _glow)
	return _cache[key]


func _assemble(body: ArrayMesh, leg: ArrayMesh, hip_y: float, hip_x: float) -> Node3D:
	var root := Node3D.new()
	var b := MeshInstance3D.new()
	b.name = "Body"
	b.mesh = body
	root.add_child(b)
	for side in [-1, 1]:
		var l := MeshInstance3D.new()
		l.name = "LegL" if side < 0 else "LegR"
		l.mesh = leg
		l.position = Vector3(side * hip_x, hip_y, 0)
		root.add_child(l)
	return root


## Animate legs + body. phase keeps going up over time; amount = how big the steps are.
static func walk(model: Node3D, phase: float, amount: float) -> void:
	var s := sin(phase)
	model.get_child(1).rotation.x = s * amount
	model.get_child(2).rotation.x = -s * amount
	model.get_child(0).position.y = abs(cos(phase)) * 0.03


## Zombie shamble: one leg drags (a limp), body rocks side to side and lurches forward.
static func shamble(model: Node3D, phase: float, amount: float) -> void:
	var s := sin(phase)
	model.get_child(1).rotation.x = s * amount
	model.get_child(2).rotation.x = -s * amount * 0.45
	var body: Node3D = model.get_child(0)
	body.rotation.z = s * 0.1
	body.rotation.x = -abs(s) * 0.07
	body.position.y = abs(cos(phase)) * 0.025


# ---------------- TROOPS (yellow hazmat suits) ----------------

const ORANGE := "fcc419"        # suit (yellow)
const ORANGE_LIGHT := "ffe066"  # hood
const ORANGE_DARK := "f08c00"   # trim
const RUBBER := "212529"   # gloves, boots, tape
const VISOR := "1b3a4b"

func troop() -> Node3D:
	var body := _mesh("troop_hazmat_y", func(b: Builder):
		# baggy suit
		b.box(Vector3(0, 0.49, 0), Vector3(0.28, 0.3, 0.19), ORANGE)                # torso
		b.box(Vector3(0, 0.36, 0), Vector3(0.29, 0.04, 0.2), RUBBER)                # taped waist
		b.box(Vector3(0.06, 0.55, -0.097), Vector3(0.07, 0.07, 0.01), "212529")     # hazard patch
		b.box(Vector3(0.06, 0.55, -0.1), Vector3(0.03, 0.03, 0.01), "fcc419")
		# air tank on the back
		b.box(Vector3(0, 0.52, 0.13), Vector3(0.14, 0.26, 0.08), "ced4da")
		b.box(Vector3(0, 0.66, 0.13), Vector3(0.05, 0.04, 0.05), "495057")
		b.box(Vector3(0, 0.47, 0.172), Vector3(0.145, 0.03, 0.01), ORANGE_DARK)
		# hood + visor + respirator
		b.box(Vector3(0, 0.75, 0.01), Vector3(0.22, 0.22, 0.21), ORANGE_LIGHT)     # hood
		b.box(Vector3(0, 0.77, -0.096), Vector3(0.16, 0.08, 0.01), VISOR)         # visor
		b.box(Vector3(-0.04, 0.79, -0.1), Vector3(0.04, 0.015, 0.01), "a5d8ff", true)  # glare
		b.box(Vector3(0, 0.69, -0.11), Vector3(0.09, 0.06, 0.04), "495057")       # mask
		b.box(Vector3(-0.065, 0.68, -0.11), Vector3(0.045, 0.05, 0.05), RUBBER)   # filters
		b.box(Vector3(0.065, 0.68, -0.11), Vector3(0.045, 0.05, 0.05), RUBBER)
		# arms forward, gloves, gun
		for side in [-1, 1]:
			b.box(Vector3(side * 0.16, 0.52, -0.08), Vector3(0.08, 0.08, 0.2), ORANGE)
			b.box(Vector3(side * 0.16, 0.52, -0.18), Vector3(0.085, 0.085, 0.025), RUBBER)  # wrist tape
			b.box(Vector3(side * 0.15, 0.52, -0.21), Vector3(0.07, 0.07, 0.05), RUBBER)    # glove
		b.box(Vector3(0.06, 0.53, -0.32), Vector3(0.06, 0.08, 0.38), "343a40")       # gun
		b.box(Vector3(0.06, 0.48, -0.24), Vector3(0.05, 0.08, 0.05), "343a40")
	)
	var leg := _mesh("leg_hazmat_y", func(b: Builder):
		b.box(Vector3(0, -0.13, 0), Vector3(0.11, 0.26, 0.12), ORANGE)
		b.box(Vector3(0, -0.26, 0), Vector3(0.115, 0.03, 0.125), RUBBER)          # ankle tape
		b.box(Vector3(0, -0.31, -0.02), Vector3(0.12, 0.07, 0.16), RUBBER)        # rubber boot
	)
	return _assemble(body, leg, 0.34, 0.07)


# ---------------- ZOMBIES ----------------
# Built from rotated boxes: hunched torso, tilted head with open jaw, one arm reaching,
# one hanging, torn clothes, blood stains, sometimes exposed ribs.

const ZOMBIE_SHIRTS := ["4a4e69", "5e503f", "3d405b", "6d6875", "7f5539", "52796f"]
const ZOMBIE_PANTS := ["2f2a24", "33415c", "3a3a3a", "4b3b2a"]
const BLOOD := "6a0d0d"
const BLOOD_DARK := "3d0606"
const BONE := "b5aa98"


func zombie(kind: String, variant: int) -> Node3D:
	var v := variant % 6
	var o := {
		"shirt": ZOMBIE_SHIRTS[v], "pants": ZOMBIE_PANTS[v % 4], "skin": ["8a9a7b", "7d8f6e", "94a18a"][v % 3],
		"w": 1.0, "lean": -0.28, "head_tilt": [0.25, -0.2, 0.35, -0.3, 0.15, -0.1][v],
		"reach_left": v % 2 == 0, "ribs": v % 3 == 0, "hair": v % 4 != 1, "tank_top": false,
		"big_arm": false, "spikes": false, "brain": false,
	}
	match kind:
		"runner":
			o.w = 0.85
			o.lean = -0.5
			o.skin = "a3b18a"
		"brute":
			o.w = 1.5
			o.lean = -0.18
			o.skin = "6b7d5c"
			o.shirt = "3a3a3a"
			o.tank_top = true
			o.ribs = false
			v = 0
		"boss":
			o.w = 1.6
			o.lean = -0.2
			o.skin = "5e6e4f"
			o.shirt = "2b2d42"
			o.tank_top = true
			o.big_arm = true
			o.spikes = true
			o.brain = true
			o.ribs = true
			v = 0
	var key := "z_%s_%d" % [kind, v]
	var body := _mesh(key, func(b: Builder): _zombie_parts(b, o))
	var leg := _mesh("zleg_%s_%d" % [kind, v], func(b: Builder):
		var lw: float = 0.1 * (1.0 + (o.w - 1.0) * 0.6)
		b.box(Vector3(0, -0.1, 0), Vector3(lw, 0.2, 0.11), o.pants)            # thigh
		b.box(Vector3(0, -0.27, 0), Vector3(lw * 0.9, 0.15, 0.1), o.pants)     # shin
		b.box(Vector3(0.01, -0.2, -0.051), Vector3(lw * 0.5, 0.05, 0.01), o.skin) # rip in the jeans
		b.box(Vector3(0.02, -0.2, -0.052), Vector3(0.03, 0.04, 0.01), BLOOD_DARK)
		b.box(Vector3(0, -0.355, -0.03), Vector3(lw * 0.95, 0.04, 0.15), "2b2b2b") # beat-up shoe
	)
	return _assemble(body, leg, 0.38, 0.07 * (1.0 + (o.w - 1.0) * 0.6))


func _zombie_parts(b: Builder, o: Dictionary) -> void:
	var w: float = o.w
	var skin: String = o.skin
	var shirt: String = o.shirt
	var torso_rot := Vector3(o.lean, 0, 0.06)
	var hip := Vector3(0, 0.4, 0)

	b.box(Vector3(0, 0.38, 0), Vector3(0.24 * w, 0.08, 0.15 * w), o.pants)      # pelvis

	# torso (leaning forward)
	b.part(hip, torso_rot, Vector3(0, 0.15, 0), Vector3(0.26 * w, 0.3, 0.16 * w), shirt)
	if o.tank_top:  # big guys: skin showing on the chest and shoulders
		b.part(hip, torso_rot, Vector3(0, 0.25, -0.005), Vector3(0.2 * w, 0.1, 0.16 * w + 0.01), skin)
		b.part(hip, torso_rot, Vector3(0, 0.04, -0.085 * w), Vector3(0.18 * w, 0.06, 0.02), skin)  # belly
	b.part(hip, torso_rot, Vector3(0.04 * w, 0.02, -0.081 * w), Vector3(0.12 * w, 0.07, 0.01), skin)  # torn shirt hole
	b.part(hip, torso_rot, Vector3(-0.07 * w, -0.03, -0.075 * w), Vector3(0.06, 0.08, 0.02), shirt)  # hanging rag
	b.part(hip, torso_rot, Vector3(0.08 * w, -0.05, -0.075 * w), Vector3(0.04, 0.1, 0.02), shirt)
	b.part(hip, torso_rot, Vector3(-0.06 * w, 0.18, -0.082 * w), Vector3(0.08, 0.11, 0.01), BLOOD)  # blood
	b.part(hip, torso_rot, Vector3(0.07 * w, 0.09, -0.082 * w), Vector3(0.05, 0.05, 0.01), BLOOD_DARK)
	if o.ribs:
		b.part(hip, torso_rot, Vector3(0.05 * w, 0.14, -0.082 * w), Vector3(0.11, 0.12, 0.01), BLOOD_DARK)
		for k in 3:
			b.part(hip, torso_rot, Vector3(0.05 * w + k * 0.005, 0.1 + k * 0.035, -0.086 * w), Vector3(0.08 - k * 0.01, 0.012, 0.01), BONE)

	# head (tilted, hanging forward)
	var neck := b.at(hip, torso_rot, Vector3(0, 0.3, 0))
	var head_rot := Vector3(o.lean - 0.15, 0.1, o.head_tilt)
	b.part(neck, head_rot, Vector3(0, 0.03, 0), Vector3(0.07, 0.06, 0.07), skin)               # neck
	b.part(neck, head_rot, Vector3(0, 0.13, 0), Vector3(0.18, 0.17, 0.18), skin)              # skull
	b.part(neck, head_rot, Vector3(0, 0.035, -0.015), Vector3(0.14, 0.05, 0.14), skin)        # dropped jaw
	b.part(neck, head_rot, Vector3(0, 0.07, -0.091), Vector3(0.1, 0.035, 0.01), "1a0505")     # open mouth
	b.part(neck, head_rot, Vector3(-0.02, 0.065, -0.093), Vector3(0.02, 0.02, 0.01), BONE)   # teeth
	b.part(neck, head_rot, Vector3(0.025, 0.07, -0.093), Vector3(0.02, 0.02, 0.01), BONE)
	for side in [-1, 1]:
		b.part(neck, head_rot, Vector3(side * 0.045, 0.15, -0.091), Vector3(0.05, 0.04, 0.01), "1f2116")  # sunken sockets
		b.part(neck, head_rot, Vector3(side * 0.045, 0.15, -0.094), Vector3(0.018, 0.018, 0.01), "e03131", true)  # dim red eyes
	b.part(neck, head_rot, Vector3(0.05, 0.2, -0.091), Vector3(0.045, 0.04, 0.01), BLOOD)        # head wound
	b.part(neck, head_rot, Vector3(-0.092, 0.12, 0), Vector3(0.015, 0.05, 0.04), skin)          # ear
	if o.hair:
		b.part(neck, head_rot, Vector3(-0.03, 0.225, 0.02), Vector3(0.13, 0.03, 0.15), "2b2a24")  # patchy hair
		b.part(neck, head_rot, Vector3(0.06, 0.2, 0.07), Vector3(0.06, 0.06, 0.06), "2b2a24")
	if o.brain:
		b.part(neck, head_rot, Vector3(0.02, 0.225, -0.01), Vector3(0.11, 0.05, 0.11), "e64980", true)  # exposed brain

	# arms: one reaching out, one hanging
	for side in [-1, 1]:
		var shoulder := b.at(hip, torso_rot, Vector3(side * (0.15 * w + 0.02), 0.26, 0))
		var reaching: bool = (side < 0) == o.reach_left
		var rot := Vector3(1.25, 0, side * -0.08) if reaching else Vector3(0.35, 0, side * 0.18)
		var thick := 0.07 * (1.0 + (w - 1.0) * 0.8)
		if o.big_arm and side > 0:
			thick *= 1.8
			rot = Vector3(0.6, 0, 0.25)
		b.part(shoulder, rot, Vector3(0, -0.04, 0), Vector3(thick + 0.012, 0.09, thick + 0.012), shirt)  # torn sleeve
		b.part(shoulder, rot, Vector3(0, -0.11, 0), Vector3(thick, 0.18, thick), skin)              # upper arm
		b.part(shoulder, rot, Vector3(0, -0.27, -0.015), Vector3(thick * 0.88, 0.16, thick * 0.88), skin)  # forearm
		b.part(shoulder, rot, Vector3(0, -0.37, -0.02), Vector3(thick * 1.05, 0.06, thick * 0.6), "6f7d62")  # hand
		b.part(shoulder, rot, Vector3(0, -0.19, -thick / 2.0 - 0.003), Vector3(thick * 0.6, 0.05, 0.01), BLOOD_DARK)  # bite mark
		if o.big_arm and side > 0:
			for k in 3:  # claws
				b.part(shoulder, rot, Vector3(-0.04 + k * 0.04, -0.42, -0.02), Vector3(0.025, 0.07, 0.025), BONE)

	if o.spikes:
		for k in 4:
			b.part(hip, torso_rot, Vector3(-0.1 + k * 0.065, 0.24 - k * 0.02, 0.1 * w), Vector3(0.035, 0.12, 0.035), BONE)


# ---------------- FIRE ----------------

var _flame_mat: StandardMaterial3D
var _smoke_mat: StandardMaterial3D


## Flames + smoke + a flickering glow. size ~1 = car fire.
func fire(size := 1.0) -> Node3D:
	if not _flame_mat:
		_flame_mat = StandardMaterial3D.new()
		_flame_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_flame_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_flame_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_flame_mat.vertex_color_use_as_albedo = true
		_flame_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		# soft round puff instead of hard squares
		var puff := GradientTexture2D.new()
		puff.fill = GradientTexture2D.FILL_RADIAL
		puff.fill_from = Vector2(0.5, 0.5)
		puff.fill_to = Vector2(1.0, 0.5)
		var g := Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.5, 1.0])
		g.colors = PackedColorArray([Color(1, 1, 1, 1), Color(1, 1, 1, 0.45), Color(1, 1, 1, 0)])
		puff.gradient = g
		puff.width = 64
		puff.height = 64
		_flame_mat.albedo_texture = puff
		_smoke_mat = _flame_mat.duplicate()
		_smoke_mat.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	var root := Node3D.new()
	root.add_child(_particles(_flame_mat, 40 * size, 0.7, Vector3(0.45, 0.1, 0.8) * size, 2.2 * size, 0.45 * size,
		[Color(1, 0.95, 0.5, 0.0), Color(1, 0.8, 0.2, 0.9), Color(1, 0.35, 0.05, 0.7), Color(0.6, 0.05, 0.0, 0.0)]))
	var smoke := _particles(_smoke_mat, 18 * size, 2.4, Vector3(0.4, 0.1, 0.6) * size, 1.6 * size, 0.9 * size,
		[Color(0.2, 0.2, 0.2, 0.0), Color(0.15, 0.14, 0.14, 0.55), Color(0.1, 0.1, 0.1, 0.0)])
	smoke.position.y = 0.6 * size
	root.add_child(smoke)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.55, 0.15)
	light.light_energy = 2.5
	light.omni_range = 4.5 * size
	light.position.y = 0.8
	light.name = "FireLight"
	root.add_child(light)
	return root


func _particles(mat: Material, amount: float, life: float, box: Vector3, rise: float, quad: float, colors: Array) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(quad, quad)
	q.material = mat
	p.mesh = q
	p.amount = int(amount)
	p.lifetime = life
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	p.emission_box_extents = box
	p.direction = Vector3(0, 1, 0)
	p.spread = 12.0
	p.gravity = Vector3(0, rise, 0)
	p.initial_velocity_min = 0.2
	p.initial_velocity_max = 0.8
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.3
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.6))
	curve.add_point(Vector2(0.4, 1.0))
	curve.add_point(Vector2(1, 0.3))
	p.scale_amount_curve = curve
	var g := Gradient.new()
	var offs := PackedFloat32Array()
	var cols := PackedColorArray()
	for i in colors.size():
		offs.append(float(i) / (colors.size() - 1))
		cols.append(colors[i])
	g.offsets = offs
	g.colors = cols
	p.color_ramp = g
	return p


# ---------------- PROPS ----------------

func prop(kind: String, variant: int) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	match kind:
		"tree":
			mi.mesh = _mesh("tree_%d" % variant, func(b: Builder):
				var h := 2.4 + variant * 0.5
				b.box(Vector3(0, h / 2.0, 0), Vector3(0.22, h, 0.22), "3d2b1f")
				b.box(Vector3(0.35, h * 0.7, 0), Vector3(0.7, 0.1, 0.1), "3d2b1f")
				b.box(Vector3(0.65, h * 0.85, 0), Vector3(0.1, 0.4, 0.1), "3d2b1f")
				b.box(Vector3(-0.3, h * 0.55, 0.1), Vector3(0.6, 0.09, 0.09), "3d2b1f")
				b.box(Vector3(-0.55, h * 0.68, 0.1), Vector3(0.09, 0.3, 0.09), "3d2b1f")
				b.box(Vector3(0.05, h + 0.15, 0), Vector3(0.09, 0.4, 0.09), "3d2b1f"))
		"grave":
			mi.mesh = _mesh("grave_%d" % variant, func(b: Builder):
				if variant % 2 == 0:
					b.box(Vector3(0, 0.4, 0), Vector3(0.5, 0.8, 0.15), "868e96")
					b.box(Vector3(0, 0.82, 0), Vector3(0.4, 0.08, 0.15), "868e96")
				else:
					b.box(Vector3(0, 0.55, 0), Vector3(0.12, 1.1, 0.12), "adb5bd")
					b.box(Vector3(0, 0.8, 0), Vector3(0.5, 0.12, 0.12), "adb5bd")
				b.box(Vector3(0, 0.03, 0.35), Vector3(0.55, 0.06, 0.6), "3a2e22"))  # dirt mound
		"car":
			mi.mesh = _mesh("car_%d" % variant, func(b: Builder):
				var paint: String = ["8b3a3a", "3a5a8b", "6b6b3a"][variant % 3]
				b.box(Vector3(0, 0.45, 0), Vector3(1.3, 0.5, 2.4), paint)
				b.box(Vector3(0, 0.85, 0.15), Vector3(1.15, 0.4, 1.2), paint)
				b.box(Vector3(0, 0.85, -0.46), Vector3(1.05, 0.32, 0.02), "1f2a30")  # broken windshield
				for x in [-0.6, 0.6]:
					for z in [-0.75, 0.75]:
						b.box(Vector3(x, 0.2, z), Vector3(0.2, 0.4, 0.4), "1a1a1a")
				b.box(Vector3(-0.3, 0.71, -0.8), Vector3(0.3, 0.02, 0.3), "5c3a1e"))  # rust
		"lamp":
			mi.mesh = _mesh("lamp", func(b: Builder):
				b.box(Vector3(0, 1.6, 0), Vector3(0.12, 3.2, 0.12), "343a40")
				b.box(Vector3(0.4, 3.15, 0), Vector3(0.8, 0.08, 0.1), "343a40")
				b.box(Vector3(0.7, 3.05, 0), Vector3(0.25, 0.1, 0.18), "ffe066", true))
		"fence":
			mi.mesh = _mesh("fence", func(b: Builder):
				for i in 4:
					b.box(Vector3(0, 0.45, -0.9 + i * 0.6), Vector3(0.08, 0.9 - (i % 2) * 0.25, 0.08), "5a4632")
				b.box(Vector3(0, 0.55, 0), Vector3(0.05, 0.07, 2.0), "5a4632"))
		"crack":
			mi.mesh = _mesh("crack_%d" % variant, func(b: Builder):
				b.box(Vector3(0, 0, 0), Vector3(0.06, 0.01, 1.2), "1a1b1f")
				b.box(Vector3(0.25, 0, -0.5), Vector3(0.5, 0.01, 0.05), "1a1b1f")
				b.box(Vector3(-0.2, 0, 0.4), Vector3(0.4, 0.01, 0.05), "1a1b1f"))
		"slime":
			mi.mesh = _mesh("slime", func(b: Builder):
				b.box(Vector3(0, 0, 0), Vector3(0.6, 0.01, 0.45), "5c940d")
				b.box(Vector3(0.25, 0, 0.25), Vector3(0.25, 0.01, 0.25), "5c940d"))
	return mi

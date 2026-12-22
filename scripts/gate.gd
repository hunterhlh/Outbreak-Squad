extends Node3D
## A gate like "+10", "x2" or "-8". Shoot "+" and "-" gates to raise the number.

var op := "add"   # "add" or "mul"
var value := 0.0
var width := 3.3
var pair_id := 0
var max_value := 9999.0   # a "+" gate stops climbing here (set by the level)

var _mat: StandardMaterial3D
var _label: Label3D
var _shown := ""


func setup(operation: String, start_value: float, gate_width: float) -> void:
	op = operation
	value = start_value
	width = gate_width

	_mat = StandardMaterial3D.new()
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var panel := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(width - 0.2, 2.4, 0.12)
	panel.mesh = box
	panel.material_override = _mat
	panel.position.y = 1.2
	add_child(panel)

	var post_mesh := CylinderMesh.new()  # rounded glowing pillars
	post_mesh.top_radius = 0.09
	post_mesh.bottom_radius = 0.11
	post_mesh.height = 2.7
	post_mesh.radial_segments = 12
	var post_mat := StandardMaterial3D.new()
	post_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	post_mat.albedo_color = Color(1.6, 1.6, 1.7)
	for side in [-1, 1]:
		var post := MeshInstance3D.new()
		post.mesh = post_mesh
		post.material_override = post_mat
		post.position = Vector3(side * (width / 2.0 - 0.1), 1.35, 0)
		add_child(post)

	_label = Label3D.new()
	_label.font = load("res://assets/fonts/Oswald.ttf")
	_label.font_size = 230
	_label.outline_size = 48
	_label.outline_modulate = Color(0, 0, 0, 0.55)
	_label.position = Vector3(0, 1.3, 0.1)
	_label.no_depth_test = true
	add_child(_label)
	_refresh()


func display_text() -> String:
	if op == "mul":
		return "x" + str(int(value))
	var v := int(round(value))
	var txt := ("+" if v >= 0 else "") + str(v)
	if value >= max_value:
		txt += "\nMAX"
	return txt


func on_hit(gain: float) -> void:
	if op == "mul":
		return
	if value >= max_value:
		return
	value = min(value + gain, max_value)
	_refresh()


func apply(count: int) -> int:
	if op == "mul":
		return int(count * value)
	return count + int(round(value))


func _refresh() -> void:
	var txt := display_text()
	if txt == _shown:
		return
	var was_negative := _shown.begins_with("-")
	_shown = txt
	_label.text = txt
	if op == "mul":
		_mat.albedo_color = Color(0.25, 0.55, 1.0, 0.62)
	elif value < 0:
		_mat.albedo_color = Color(1.0, 0.2, 0.2, 0.62)
	else:
		_mat.albedo_color = Color(0.2, 0.9, 0.35, 0.62)
	# little punch when it flips from red to green - feels great
	if was_negative and not txt.begins_with("-"):
		var t := create_tween()
		t.tween_property(self, "scale", Vector3.ONE * 1.15, 0.08)
		t.tween_property(self, "scale", Vector3.ONE, 0.15)

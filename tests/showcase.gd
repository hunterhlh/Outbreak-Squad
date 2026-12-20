extends Node3D
## Close-up lineup of the characters (for checking models). Run with: -- --showcase

func _ready() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.12, 0.1, 0.18)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.7, 0.68, 0.9)
	env.ambient_light_energy = 0.95
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var moon := DirectionalLight3D.new()
	moon.rotation_degrees = Vector3(-40, -30, 0)
	moon.light_energy = 1.4
	add_child(moon)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-20, 160, 0)
	fill.light_energy = 0.6
	add_child(fill)
	var items := [["troop", 0], ["troop", 1], ["grunt", 0], ["grunt", 3], ["runner", 1], ["brute", 0]]
	for i in items.size():
		var m: Node3D
		if items[i][0] == "troop":
			m = Models.troop()
			m.rotation.y = PI if items[i][1] == 0 else 0.6
		else:
			m = Models.zombie(items[i][0], items[i][1])
			m.rotation.y = PI
		m.position = Vector3(-2.0 + i * 0.8, 0, 0)
		if items[i][0] == "brute":
			m.scale = Vector3.ONE * 1.4
		add_child(m)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 0.9, 3.0)
	cam.rotation_degrees = Vector3(-10, 0, 0)
	cam.fov = 50
	add_child(cam)
	await get_tree().create_timer(0.5).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("/home/claude/shots/showcase.png")
	get_tree().quit()

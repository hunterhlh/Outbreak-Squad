extends Node3D
## Renders the 1024x1024 app icon. Run with: -- --icon

func _ready() -> void:
	get_window().size = Vector2i(1024, 1024)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.16, 0.08, 0.24)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.7, 0.95)
	env.ambient_light_energy = 0.9
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-25, 20, 0)
	key.light_energy = 1.6
	add_child(key)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-15, 200, 0)
	rim.light_color = Color(0.6, 1.0, 0.6)
	rim.light_energy = 0.8
	add_child(rim)
	# zombies behind
	var spots := [Vector3(-0.75, 0, -1.4), Vector3(0.8, 0, -1.6), Vector3(-0.2, 0, -2.6), Vector3(1.4, 0, -2.8), Vector3(-1.5, 0, -2.5)]
	for i in spots.size():
		var z := Models.hero_zombie("brute" if i == 0 else "grunt", i)
		z.position = spots[i]
		z.rotation.y = PI + randf_range(-0.3, 0.3)  # facing the camera
		z.scale = Vector3.ONE * (1.1 if i == 0 else 1.0)
		add_child(z)
	# hero trooper up front, facing the camera
	var t := Models.hero_troop()
	t.rotation.y = PI - 0.35
	t.scale = Vector3.ONE * 1.25
	t.position = Vector3(0.1, 0, 0.2)
	add_child(t)
	var cam := Camera3D.new()
	cam.position = Vector3(0.05, 1.05, 1.55)
	cam.rotation_degrees = Vector3(-6, 0, 0)
	cam.fov = 42
	add_child(cam)
	await get_tree().create_timer(0.4).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("/home/claude/shots/icon_raw.png")
	get_tree().quit()

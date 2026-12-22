extends Node
## Walks through the real screens and saves screenshots. Run with: -- --shots2
var main: Node3D


func snap(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("/home/claude/shots/%s.png" % name)


func wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _ready() -> void:
	Save.reset()
	# pretend we've made some progress so the map has a mix of states
	Save.data.campaign.cleared = {"port_haven": 2, "saltmarsh": 1, "bayview": 0}
	Save.data.coins = 4820
	main.ui.show_map()
	await wait(1.0)
	await snap("m1_map")
	main.ui.open_contract("cedar_falls")
	await wait(0.6)
	await snap("m2_contract")
	main.ui._contract_diff = 2
	main.ui._fill_contract()
	await wait(0.3)
	await snap("m3_contract_hard")
	main.ui._contract.visible = false
	main.ui.open_shop("upgrades")
	await wait(0.8)
	await snap("m4_shop")
	main.start_contract("cedar_falls", 1)
	await wait(0.6)
	await snap("m5_banner")
	# steer toward zombies a bit like a player would
	for i in 30:
		await wait(0.5)
		if main.level and main.level.enemies.size() > 0:
			main.level.squad.move_by(clamp(main.level.enemies[0].position.x - main.level.squad.position.x, -1.0, 1.0))
		if i == 14:
			await snap("m6_play")
	await snap("m7_play")
	main.ui.show_complete("CEDAR FALLS", 2340, 1)
	await wait(1.3)
	await snap("m8_complete")
	main.ui.show_district(212, 1, 3)
	await wait(0.6)
	await snap("m9_district")
	get_tree().quit()

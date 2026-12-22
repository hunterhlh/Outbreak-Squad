extends Node
## Screenshots of the daily systems. Run with: -- --shots3
var main: Node3D


func snap(name: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("/home/claude/shots/%s.png" % name)


func wait(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _ready() -> void:
	Save.reset()
	Save.data.campaign.cleared = {"port_haven": 2, "saltmarsh": 1, "bayview": 0}
	Save.data.coins = 4820
	Save.data.meta = {}
	Meta._roll_day()
	Meta.track("kills", 400)   # finish one order (whatever today's are) and half another
	for o in Meta.orders():
		o.prog = int(o.target) if o == Meta.orders()[0] else int(o.target) / 2
	main.ui.show_map()
	await wait(1.2)
	await snap("d1_map")
	main.ui.open_daily()
	await wait(0.8)
	await snap("d2_daily")
	main.ui._meta_close()
	main.ui.open_orders()
	await wait(0.6)
	await snap("d3_orders")
	main.ui._meta_close()
	main.ui.open_crate()
	await wait(0.6)
	await snap("d4_crate")
	main.ui.open_crate()
	var amt := Meta.open_crate(false)
	await wait(0.2)
	main.ui._meta_close()
	main.ui.open_crate()
	await wait(0.5)
	await snap("d5_crate_wait")
	main.ui._meta_close()
	main.ui.open_shop("upgrades")
	await wait(0.8)
	await snap("d6_shop")
	Save.data.districts_cleared = 0
	main.start_contract("cedar_falls", 1)
	await wait(2.5)
	await snap("d7_tutorial")
	main.ui.show_lose(true, 0.82)
	await wait(1.2)
	await snap("d8_lose")
	main.ui._hide_all()
	main.ui.show_map()
	main.ui._meta.visible = false
	main.ui.open_alerts_ask()
	await wait(0.7)
	await snap("d9_alerts")
	for n in Notify.plan():
		print("NOTIF +%.1fh  %s | %s" % [n.delay / 3600.0, n.title, n.body])
	print("SHOTS3 OK crate=", amt, " orders=", Meta.orders())
	get_tree().quit()

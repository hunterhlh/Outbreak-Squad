extends CanvasLayer
## All the screens: HUD, main menu, shops, win and lose popups. Built in code.

var main: Node3D

var _root: Control
var _hud: Control
var _menu: Control
var _shop: Control
var _win: Control
var _lose: Control

var _level_label: Label
var _coins_label: Label
var _boss_bar: ProgressBar
var _menu_level: Label
var _menu_coins: Label
var _no_ads_btn: Button
var _shop_title: Label
var _shop_list: VBoxContainer
var _shop_kind := ""
var _win_coins: Label
var _win_ad_btn: Button
var _win_plain_btn: Button
var _lose_revive_btn: Button
var _pending_coins := 0

const GREEN := Color(0.2, 0.75, 0.3)
const BLUE := Color(0.2, 0.5, 0.95)
const ORANGE := Color(1.0, 0.6, 0.1)
const GRAY := Color(0.35, 0.37, 0.42)
const DARK := Color(0.08, 0.09, 0.12, 0.92)
const GOLD := Color(1.0, 0.85, 0.25)


func _ready() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_build_hud()
	_build_menu()
	_build_shop()
	_build_win()
	_build_lose()


# ---------------- SCREENS ----------------

func show_menu() -> void:
	_hide_all()
	_menu.visible = true
	_menu_level.text = "LEVEL %d" % Save.level()
	_menu_coins.text = "%d" % Save.coins()
	_no_ads_btn.visible = not Save.data.remove_ads
	_boss_bar.visible = false


func show_hud() -> void:
	_hide_all()
	_hud.visible = true
	_level_label.text = "LEVEL %d" % Save.level()
	_coins_label.text = "%d" % Save.coins()


func show_win(coins: int) -> void:
	_hide_all()
	_pending_coins = coins
	_win.visible = true
	_win_coins.text = "+%d" % coins
	_win_ad_btn.text = "CLAIM %d   ▶ AD" % (coins * 3)
	_win_plain_btn.text = "No thanks, claim %d" % coins


func show_lose(can_revive: bool) -> void:
	_hide_all()
	_lose.visible = true
	_lose_revive_btn.visible = can_revive


func set_boss_hp(fraction: float) -> void:
	_boss_bar.visible = fraction >= 0.0
	_boss_bar.value = fraction * 100.0


func _hide_all() -> void:
	for c in [_hud, _menu, _shop, _win, _lose]:
		c.visible = false


# ---------------- HUD ----------------

func _build_hud() -> void:
	_hud = _full(Control.MOUSE_FILTER_IGNORE)
	var top := HBoxContainer.new()
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_left = 30
	top.offset_right = -30
	top.offset_top = 50
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(top)
	_level_label = _label("LEVEL 1", 40)
	_level_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_level_label)
	top.add_child(_coin_icon())
	_coins_label = _label("0", 40)
	top.add_child(_coins_label)

	_boss_bar = ProgressBar.new()
	_boss_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_boss_bar.offset_left = 140
	_boss_bar.offset_right = -140
	_boss_bar.offset_top = 125
	_boss_bar.offset_bottom = 147
	_boss_bar.show_percentage = false
	_boss_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.1, 0.1, 0.1, 0.8)
	bg.set_corner_radius_all(10)
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color(0.85, 0.15, 0.25)
	fill.set_corner_radius_all(10)
	_boss_bar.add_theme_stylebox_override("background", bg)
	_boss_bar.add_theme_stylebox_override("fill", fill)
	_boss_bar.visible = false
	_root.add_child(_boss_bar)


# ---------------- MENU ----------------

func _build_menu() -> void:
	_menu = _full(Control.MOUSE_FILTER_IGNORE)

	var top := HBoxContainer.new()
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_left = 30
	top.offset_right = -30
	top.offset_top = 50
	_menu.add_child(top)
	_no_ads_btn = _button("NO ADS", ORANGE, 28)
	_no_ads_btn.custom_minimum_size = Vector2(170, 70)
	_no_ads_btn.pressed.connect(func(): Ads.buy_remove_ads(func(_ok): show_menu()))
	top.add_child(_no_ads_btn)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(spacer)
	top.add_child(_coin_icon())
	_menu_coins = _label("0", 40)
	top.add_child(_menu_coins)

	var title := _label("OUTBREAK\nSQUAD", 92)
	title.set_anchors_preset(Control.PRESET_TOP_WIDE)
	title.offset_top = 140
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_color_override("font_outline_color", Color(0.1, 0.2, 0.5))
	title.add_theme_constant_override("outline_size", 22)
	_menu.add_child(title)
	_menu_level = _label("LEVEL 1", 48)
	_menu_level.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_menu_level.offset_top = 405
	_menu_level.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_menu.add_child(_menu_level)

	var bottom := VBoxContainer.new()
	bottom.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bottom.offset_left = 40
	bottom.offset_right = -40
	bottom.offset_top = -330
	bottom.offset_bottom = -60
	bottom.add_theme_constant_override("separation", 20)
	_menu.add_child(bottom)

	var play := _button("PLAY", GREEN, 64)
	play.custom_minimum_size = Vector2(0, 140)
	play.pressed.connect(func(): main.play())
	bottom.add_child(play)
	var hint := _label("drag to move", 28)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.modulate = Color(1, 1, 1, 0.8)
	bottom.add_child(hint)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	bottom.add_child(row)
	for info in [["UPGRADES", "upgrades", BLUE], ["ARMORY", "guns", BLUE], ["TROOPS", "troops", BLUE]]:
		var b := _button(info[0], info[2], 30)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var kind: String = info[1]
		b.pressed.connect(func(): open_shop(kind))
		row.add_child(b)


# ---------------- SHOP (upgrades / guns / troops) ----------------

func _build_shop() -> void:
	_shop = _full(Control.MOUSE_FILTER_STOP)
	var panel := _panel()
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.offset_left = 30
	panel.offset_right = -30
	panel.offset_top = 120
	panel.offset_bottom = -60
	_shop.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 18)
	panel.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	_shop_title = _label("SHOP", 52)
	_shop_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_shop_title)
	head.add_child(_coin_icon())
	var coins := _label("0", 36)
	coins.name = "ShopCoins"
	head.add_child(coins)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	_shop_list = VBoxContainer.new()
	_shop_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_shop_list.add_theme_constant_override("separation", 14)
	scroll.add_child(_shop_list)
	var close := _button("BACK", GRAY, 36)
	close.pressed.connect(show_menu)
	v.add_child(close)


func open_shop(kind: String) -> void:
	_shop_kind = kind
	_hide_all()
	_shop.visible = true
	_refresh_shop()


func _refresh_shop() -> void:
	for c in _shop_list.get_children():
		c.queue_free()
	(_shop.find_child("ShopCoins", true, false) as Label).text = "%d" % Save.coins()
	match _shop_kind:
		"upgrades":
			_shop_title.text = "UPGRADES"
			for id in GameData.UPGRADE_ORDER:
				var u: Dictionary = GameData.UPGRADES[id]
				var lvl := Save.upgrade_level(id)
				var desc := "Level %d" % lvl
				if lvl >= int(u.max):
					_shop_row(u.name, desc, "MAX", GRAY, Callable())
				else:
					var cost := GameData.upgrade_cost(id, lvl)
					_shop_row(u.name, desc, "%d" % cost, GREEN if Save.coins() >= cost else GRAY,
						func(): _buy_upgrade(id, cost))
		"guns":
			_shop_title.text = "ARMORY"
			for id in GameData.GUN_ORDER:
				var g: Dictionary = GameData.GUNS[id]
				var desc := "DMG %.1f  x%d   RATE %.1f/s" % [g.damage, g.pellets, g.fire_rate]
				if g.splash > 0.0:
					desc += "  BOOM"
				_unlock_row(g.name, desc, id, int(g.cost), Save.owns_gun(id), Save.data.gun == id, "owned_guns", "gun")
		"troops":
			_shop_title.text = "TROOPS"
			for id in GameData.TROOP_ORDER:
				var t: Dictionary = GameData.TROOPS[id]
				var desc := "DMG x%.1f  RATE x%.2f" % [t.damage, t.fire_rate]
				if int(t.bonus_start) > 0:
					desc += "  +%d start" % int(t.bonus_start)
				_unlock_row(t.name, desc, id, int(t.cost), Save.owns_troop(id), Save.data.troop == id, "owned_troops", "troop")


func _unlock_row(title: String, desc: String, id: String, cost: int, owned: bool, equipped: bool, owned_key: String, equip_key: String) -> void:
	if equipped:
		_shop_row(title, desc, "EQUIPPED", GRAY, Callable())
	elif owned:
		_shop_row(title, desc, "EQUIP", BLUE, func():
			Save.data[equip_key] = id
			Save.save_game()
			main.new_level()
			open_shop(_shop_kind))
	else:
		_shop_row(title, desc, "%d" % cost, GREEN if Save.coins() >= cost else GRAY, func():
			if Save.spend(cost):
				Save.data[owned_key].append(id)
				Save.data[equip_key] = id
				Save.save_game()
				main.new_level()
				open_shop(_shop_kind))


func _buy_upgrade(id: String, cost: int) -> void:
	if Save.spend(cost):
		Save.data.upgrades[id] = Save.upgrade_level(id) + 1
		Save.save_game()
		main.new_level()  # rebuild squad with new stats
		open_shop("upgrades")


func _shop_row(title: String, desc: String, btn_text: String, btn_color: Color, on_press: Callable) -> void:
	var row := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1, 1, 1, 0.07)
	sb.set_corner_radius_all(16)
	sb.set_content_margin_all(18)
	row.add_theme_stylebox_override("panel", sb)
	var h := HBoxContainer.new()
	row.add_child(h)
	var texts := VBoxContainer.new()
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(texts)
	texts.add_child(_label(title, 38))
	var d := _label(desc, 24)
	d.modulate = Color(1, 1, 1, 0.7)
	texts.add_child(d)
	var b := _button(btn_text, btn_color, 30)
	b.custom_minimum_size = Vector2(210, 80)
	if on_press.is_valid():
		b.pressed.connect(on_press)
	else:
		b.disabled = true
	h.add_child(b)
	_shop_list.add_child(row)


# ---------------- WIN / LOSE ----------------

func _build_win() -> void:
	_win = _full(Control.MOUSE_FILTER_STOP)
	var v := _popup(_win, "LEVEL COMPLETE!")
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(row)
	row.add_child(_coin_icon())
	_win_coins = _label("+0", 64)
	row.add_child(_win_coins)
	_win_ad_btn = _button("CLAIM x3", GREEN, 40)
	_win_ad_btn.custom_minimum_size = Vector2(0, 120)
	_win_ad_btn.pressed.connect(func(): main.claim_with_ad(_pending_coins))
	v.add_child(_win_ad_btn)
	_win_plain_btn = _flat_button("No thanks")
	_win_plain_btn.pressed.connect(func(): main.claim(_pending_coins, 1))
	v.add_child(_win_plain_btn)


func _build_lose() -> void:
	_lose = _full(Control.MOUSE_FILTER_STOP)
	var v := _popup(_lose, "OVERRUN!")
	_lose_revive_btn = _button("REVIVE   ▶ AD", GREEN, 40)
	_lose_revive_btn.custom_minimum_size = Vector2(0, 120)
	_lose_revive_btn.pressed.connect(func(): main.revive_with_ad())
	v.add_child(_lose_revive_btn)
	var retry := _flat_button("Try again")
	retry.pressed.connect(func(): main.retry())
	v.add_child(retry)


func _popup(parent: Control, title: String) -> VBoxContainer:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.45)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	parent.add_child(dim)
	var panel := _panel()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(600, 0)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	parent.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 28)
	panel.add_child(v)
	var t := _label(title, 60)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	return v


# ---------------- LITTLE HELPERS ----------------

func _full(filter: int) -> Control:
	var c := Control.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = filter
	c.visible = false
	_root.add_child(c)
	return c


func _label(text: String, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.6))
	l.add_theme_constant_override("outline_size", 8)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _button(text: String, color: Color, size: int) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", size)
	b.custom_minimum_size = Vector2(0, 90)
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = color
		if state == "hover":
			sb.bg_color = color.lightened(0.1)
		elif state == "pressed":
			sb.bg_color = color.darkened(0.2)
		elif state == "disabled":
			sb.bg_color = color.darkened(0.3)
		elif state == "focus":
			sb.draw_center = false
		sb.set_corner_radius_all(22)
		sb.set_content_margin_all(12)
		sb.border_width_bottom = 6
		sb.border_color = color.darkened(0.35)
		b.add_theme_stylebox_override(state, sb)
	return b


func _flat_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.flat = true
	b.add_theme_font_size_override("font_size", 30)
	b.modulate = Color(1, 1, 1, 0.75)
	return b


func _panel() -> PanelContainer:
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = DARK
	sb.set_corner_radius_all(30)
	sb.set_content_margin_all(36)
	p.add_theme_stylebox_override("panel", sb)
	return p


func _coin_icon() -> Control:
	var p := Panel.new()
	p.custom_minimum_size = Vector2(40, 40)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = GOLD
	sb.set_corner_radius_all(20)
	sb.border_width_bottom = 4
	sb.border_color = GOLD.darkened(0.35)
	p.add_theme_stylebox_override("panel", sb)
	return p

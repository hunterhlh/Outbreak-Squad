extends CanvasLayer
## All the screens: world map, contract briefing, HUD, shops, settings, results. Built in code.

var main: Node3D

# palette
const HAZARD := Color("f2c12e")
const HAZARD_D := Color("b8861a")
const RED := Color("ff3b30")
const GREEN := Color("34c759")
const BLUE := Color("2f80ed")
const GRAY := Color("3a3f47")
const INK := Color("0b0d10")
const GLASS := Color(0.055, 0.065, 0.08, 0.94)
const GOLD := Color("ffd43b")

var theme_main: Theme
var font_bold: FontVariation
var font_med: FontVariation

var _root: Control
var _topbar: Control
var _coins_label: Label
var _cities_label: Label
var _map_layer: Control
var _map_scroll: ScrollContainer
var _map: Control
var _dock: Control
var _no_ads_btn: Button
var _contract: Control
var _contract_city := ""
var _contract_diff := 1
var _contract_body: VBoxContainer
var _hud: Control
var _hud_city: Label
var _hud_pips: HBoxContainer
var _hud_coins: Label
var _boss_bar: ProgressBar
var _boss_tag: Label
var _banner: Control
var _banner_title: Label
var _banner_sub: Label
var _district: Control
var _district_title: Label
var _district_coins: Label
var _complete: Control
var _complete_city: Label
var _complete_pay: Label
var _complete_stars: HBoxContainer
var _complete_ad_btn: Button
var _lose: Control
var _lose_revive_btn: Button
var _shop: Control
var _shop_title: Label
var _shop_list: VBoxContainer
var _shop_coins: Label
var _shop_kind := ""
var _settings: Control
var _fade: ColorRect
var _pending := 0
var _shown_coins := 0
var _side_btns := {}        # "daily"/"orders"/"crate" -> {btn, dot, sub}
var _meta: Control
var _shop_back := Callable()
var _lose_progress: ProgressBar
var _lose_pct: Label
var _lose_title: Label
var _tut: Control
var _tick := 0.0
var _daily_shown_day := ""
var _hud_top: Control
var _side_col: Control
var _next_btn: Button
var _safe_top := 0.0
var _shop_box: Control
var _safe_bottom := 0.0


func _ready() -> void:
	_make_theme()
	_root = Control.new()
	_root.theme = theme_main
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_build_map()
	_build_topbar()
	_build_hud()
	_build_banner()
	_build_contract()
	_build_shop()
	_build_settings()
	_build_district()
	_build_complete()
	_build_lose()
	_build_side_buttons()
	_meta = _full(Control.MOUSE_FILTER_STOP)
	Meta.order_done.connect(func(t): _toast("ORDER COMPLETE  •  " + t.to_upper(), GREEN))
	_fade = ColorRect.new()
	_fade.color = Color(0, 0, 0, 0)
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_fade)
	_apply_safe_area()
	get_viewport().size_changed.connect(_apply_safe_area)


func _process(delta: float) -> void:
	if _hud.visible and main and main.level:
		_hud_coins.text = "%d" % int(main.level.coins_earned)
	_tick -= delta
	if _tick <= 0.0 and _map_layer.visible:
		_tick = 1.0
		_refresh_side()


# ================================================================ THEME

func _make_theme() -> void:
	var base: Font = load("res://assets/fonts/Oswald.ttf")
	var ts := TextServerManager.get_primary_interface()
	font_bold = FontVariation.new()
	font_bold.base_font = base
	font_bold.variation_opentype = {ts.name_to_tag("wght"): 700}
	font_bold.spacing_glyph = 1
	font_med = FontVariation.new()
	font_med.base_font = base
	font_med.variation_opentype = {ts.name_to_tag("wght"): 500}
	theme_main = Theme.new()
	theme_main.default_font = font_med
	theme_main.default_font_size = 28
	var sb := StyleBoxEmpty.new()
	theme_main.set_stylebox("panel", "ScrollContainer", sb)


# ================================================================ SCREEN SWITCHING

func _hide_all() -> void:
	for c in [_map_layer, _topbar, _hud, _contract, _shop, _settings, _district, _complete, _lose, _banner, _meta]:
		c.visible = false


## Fade to black, switch, fade back. Feels a lot more "premium" than instant cuts.
func transition(switch: Callable) -> void:
	_fade.mouse_filter = Control.MOUSE_FILTER_STOP
	var t := create_tween()
	t.tween_property(_fade, "color:a", 1.0, 0.18)
	t.tween_callback(switch)
	t.tween_property(_fade, "color:a", 0.0, 0.25)
	t.tween_callback(func(): _fade.mouse_filter = Control.MOUSE_FILTER_IGNORE)


func show_map(flash_city := "") -> void:
	_hide_all()
	_map_layer.visible = true
	_topbar.visible = true
	_no_ads_btn.visible = not Save.data.remove_ads
	_refresh_topbar()
	Sfx.music("music_menu")
	await get_tree().process_frame
	var target: float = _map.frontier_y() - get_viewport().get_visible_rect().size.y * 0.5
	_map_scroll.scroll_vertical = int(clamp(target, 0, _map.MAP_H))
	if flash_city != "":
		_map.flash_city(flash_city)
	_refresh_side()
	_refresh_next_btn()
	# right after a win is when people say yes to alerts
	if flash_city != "" and Notify.should_ask():
		await get_tree().create_timer(1.2).timeout
		if _map_layer.visible:
			open_alerts_ask()
		return
	# just liberated a city: slide the next contract right in so they keep going
	if flash_city != "" and _frontier_id() != "" and DisplayServer.get_name() != "headless":
		await get_tree().create_timer(1.6).timeout
		if _map_layer.visible and not _contract.visible and not _meta.visible:
			open_contract(_frontier_id())
		return
	# first visit of the day: pop the daily supply drop
	if Meta.daily_available() and _daily_shown_day != Meta.today() and DisplayServer.get_name() != "headless":
		_daily_shown_day = Meta.today()
		await get_tree().create_timer(0.5).timeout
		if _map_layer.visible and not _contract.visible:
			open_daily()


# old name, used by tests
func show_menu() -> void:
	show_map()


func show_hud() -> void:
	_hide_all()
	_hud.visible = true
	_boss_bar.visible = false
	_boss_tag.visible = false
	var cur := Campaign.current()
	var c := Campaign.current_city()
	if c.is_empty():
		return
	_hud_city.text = c.name
	for ch in _hud_pips.get_children():
		ch.queue_free()
	for i in int(c.districts):
		var pip := ColorRect.new()
		pip.custom_minimum_size = Vector2(34, 8)
		pip.color = GREEN if i < int(cur.district) else (HAZARD if i == int(cur.district) else Color(1, 1, 1, 0.2))
		_hud_pips.add_child(pip)
	if int(Save.data.get("districts_cleared", 0)) == 0:
		_show_tutorial()


func set_boss_hp(fraction: float) -> void:
	_boss_bar.visible = fraction >= 0.0
	_boss_tag.visible = fraction >= 0.0
	_boss_bar.value = fraction * 100.0


func _refresh_topbar() -> void:
	_cities_label.text = "%d / %d CITIES LIBERATED" % [Campaign.liberated_count(), Campaign.CITIES.size()]
	_set_coins(Save.coins())


func _set_coins(n: int) -> void:
	_shown_coins = n
	_coins_label.text = _fmt(n)
	if _shop_coins:
		_shop_coins.text = _fmt(n)


func _fmt(n: int) -> String:
	if n >= 100000:
		return "%.1fK" % (n / 1000.0)
	var s := str(n)
	if n >= 1000:
		s = s.substr(0, s.length() - 3) + "," + s.substr(s.length() - 3)
	return s


## Coin counter rolls up instead of snapping (classic reward feel).
func roll_coins(to: int) -> void:
	var from := _shown_coins
	var t := create_tween()
	t.tween_method(func(v: float):
		_set_coins(int(v))
		if int(v) % 7 == 0:
			Sfx.play("tick", 0.15), float(from), float(to), 0.9).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)


# ================================================================ MAP + TOP BAR

func _build_map() -> void:
	_map_layer = _full(Control.MOUSE_FILTER_IGNORE)
	var bg := ColorRect.new()
	bg.color = Color("06121a")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_map_layer.add_child(bg)
	_map_scroll = ScrollContainer.new()
	_map_scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	_map_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_map_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	_map_layer.add_child(_map_scroll)
	_map = load("res://scripts/map_screen.gd").new()
	_map.font = font_bold
	_map.city_tapped.connect(open_contract)
	_map_scroll.add_child(_map)

	# bottom dock
	_dock = PanelContainer.new()
	_dock.add_theme_stylebox_override("panel", _glass(0, 0.0))
	_dock.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_dock.offset_top = -290
	_map_layer.add_child(_dock)
	var dv := VBoxContainer.new()
	dv.add_theme_constant_override("separation", 12)
	_dock.add_child(dv)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	dv.add_child(row)
	for info in [["UPGRADES", "upgrades"], ["ARMORY", "guns"], ["SQUAD", "troops"]]:
		var b := _button(info[0], GRAY, 30)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 96
		var kind: String = info[1]
		b.pressed.connect(func(): open_shop(kind))
		row.add_child(b)
	_next_btn = _button("DEPLOY", HAZARD, 34)
	_next_btn.add_theme_color_override("font_color", INK)
	_next_btn.add_theme_color_override("font_hover_color", INK)
	_next_btn.add_theme_color_override("font_pressed_color", INK)
	_next_btn.custom_minimum_size.y = 92
	_next_btn.pressed.connect(func():
		var id := _frontier_id()
		if id != "":
			open_contract(id))
	dv.add_child(_next_btn)
	dv.move_child(_next_btn, 0)
	var hint := _label("OR TAP ANY CITY ON THE MAP", 18, Color(1, 1, 1, 0.4))
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	dv.add_child(hint)


func _build_topbar() -> void:
	_topbar = PanelContainer.new()
	_topbar.add_theme_stylebox_override("panel", _glass(0, 0.0))
	_topbar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_topbar.offset_bottom = 120
	_root.add_child(_topbar)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 14)
	_topbar.add_child(h)
	var titles := VBoxContainer.new()
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	titles.add_theme_constant_override("separation", -6)
	h.add_child(titles)
	var logo := _label("OUTBREAK SQUAD", 40, HAZARD, true)
	titles.add_child(logo)
	_cities_label = _label("0 / 15 CITIES LIBERATED", 18, Color(1, 1, 1, 0.6))
	titles.add_child(_cities_label)
	_no_ads_btn = _button("NO ADS", Color("8e44ad"), 20)
	_no_ads_btn.custom_minimum_size = Vector2(110, 60)
	_no_ads_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_no_ads_btn.pressed.connect(func(): Ads.buy_remove_ads(func(_ok): show_map()))
	h.add_child(_no_ads_btn)
	h.add_child(_coin_pill())
	var gear := _button("⚙", GRAY, 30)
	gear.custom_minimum_size = Vector2(64, 64)
	gear.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	gear.pressed.connect(func(): _settings.visible = true)
	h.add_child(gear)


func _coin_pill() -> Control:
	var pill := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0, 0, 0, 0.45)
	sb.set_corner_radius_all(30)
	sb.content_margin_left = 10
	sb.content_margin_right = 18
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	pill.add_theme_stylebox_override("panel", sb)
	pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 8)
	pill.add_child(h)
	h.add_child(_coin_icon(34))
	_coins_label = _label("0", 30, Color.WHITE, true)
	h.add_child(_coins_label)
	return pill


# ================================================================ CONTRACT BRIEFING

func _build_contract() -> void:
	_contract = _full(Control.MOUSE_FILTER_STOP)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.gui_input.connect(func(e): if e is InputEventMouseButton and e.pressed: _contract.visible = false)
	_contract.add_child(dim)
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", _glass(26, 34.0, HAZARD))
	card.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	card.offset_top = -900
	card.offset_left = 18
	card.offset_right = -18
	card.offset_bottom = -18
	_contract.add_child(card)
	_contract_body = VBoxContainer.new()
	_contract_body.add_theme_constant_override("separation", 14)
	card.add_child(_contract_body)


func open_contract(id: String) -> void:
	var c := Campaign.city(id)
	Sfx.play("click")
	if not Campaign.is_unlocked(id):
		_toast("Liberate a neighboring city first")
		return
	_contract_city = id
	_contract_diff = clamp(Campaign.best(id) + 1, 0, 2) if Campaign.is_liberated(id) else 1
	if Campaign.liberated_count() == 0:
		_contract_diff = 0
	_fill_contract()
	_contract.visible = true
	var card: Control = _contract.get_child(1)
	card.position.y += 120
	card.modulate.a = 0.0
	var t := create_tween().set_parallel(true)
	t.tween_property(card, "position:y", card.position.y - 120, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	t.tween_property(card, "modulate:a", 1.0, 0.2)
	Sfx.play("whoosh")


func _fill_contract() -> void:
	for ch in _contract_body.get_children():
		ch.queue_free()
	var c := Campaign.city(_contract_city)
	var d: Dictionary = Campaign.DIFFS[_contract_diff]
	var dcol := Color(d.color)
	var head := HBoxContainer.new()
	_contract_body.add_child(head)
	var hv := VBoxContainer.new()
	hv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hv.add_theme_constant_override("separation", -4)
	head.add_child(hv)
	hv.add_child(_label("CONTRACT  •  " + c.region, 20, HAZARD))
	hv.add_child(_label(c.name, 64, Color.WHITE, true))
	var close := _button("✕", GRAY, 28)
	close.custom_minimum_size = Vector2(64, 64)
	close.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	close.pressed.connect(func(): _contract.visible = false)
	head.add_child(close)

	var status := "LIBERATED" if Campaign.is_liberated(c.id) else "INFECTED"
	var info := _label("%s   •   THREAT LEVEL %d   •   %d DISTRICTS" % [status, c.base, c.districts], 22,
		GREEN if Campaign.is_liberated(c.id) else RED)
	_contract_body.add_child(info)
	_contract_body.add_child(_divider())

	# difficulty picker
	_contract_body.add_child(_label("DIFFICULTY", 20, Color(1, 1, 1, 0.5)))
	var picker := HBoxContainer.new()
	picker.add_theme_constant_override("separation", 10)
	_contract_body.add_child(picker)
	for i in 3:
		var di: Dictionary = Campaign.DIFFS[i]
		var b := _button(di.name, Color(di.color) if i == _contract_diff else GRAY, 28)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size.y = 84
		if i == _contract_diff:
			b.add_theme_color_override("font_color", INK)
		var idx := i
		b.pressed.connect(func():
			_contract_diff = idx
			_fill_contract())
		picker.add_child(b)
		if Campaign.best(c.id) >= i:
			b.text += "  ★"

	# reward + threat breakdown
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 8)
	_contract_body.add_child(grid)
	grid.add_child(_label("CONTRACT PAY", 22, Color(1, 1, 1, 0.55)))
	var payrow := HBoxContainer.new()
	payrow.add_theme_constant_override("separation", 8)
	payrow.add_child(_coin_icon(30))
	var pay := Campaign.payout(c, _contract_diff)
	payrow.add_child(_label(_fmt(pay) + ("  (replay)" if Campaign.best(c.id) >= _contract_diff else ""), 30, GOLD, true))
	grid.add_child(payrow)
	grid.add_child(_label("ZOMBIE EVOLUTION", 22, Color(1, 1, 1, 0.55)))
	grid.add_child(_label("Adapts %d%% to your upgrades" % int(d.adapt * 100), 24, dcol))
	grid.add_child(_label("REWARD", 22, Color(1, 1, 1, 0.55)))
	grid.add_child(_label("x%.1f" % d.reward, 24, dcol))

	_contract_body.add_child(_label("MUTATIONS", 20, Color(1, 1, 1, 0.5)))
	var muts := Campaign.mutations(c, _contract_diff)
	if muts.is_empty():
		_contract_body.add_child(_label("None — standard infected", 24, Color(1, 1, 1, 0.7)))
	for m in muts:
		var mu: Dictionary = Campaign.MUTATIONS[m]
		var chip := HBoxContainer.new()
		chip.add_theme_constant_override("separation", 12)
		var tag := PanelContainer.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(RED, 0.2)
		sb.border_color = RED
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(8)
		sb.set_content_margin_all(6)
		tag.add_theme_stylebox_override("panel", sb)
		tag.add_child(_label(mu.name, 22, Color.WHITE, true))
		chip.add_child(tag)
		chip.add_child(_label(mu.desc, 22, Color(1, 1, 1, 0.75)))
		_contract_body.add_child(chip)

	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_contract_body.add_child(spacer)
	var deploy := _button("DEPLOY SQUAD", HAZARD, 44)
	deploy.add_theme_color_override("font_color", INK)
	deploy.custom_minimum_size.y = 120
	deploy.pressed.connect(func():
		Sfx.play("confirm")
		main.start_contract(_contract_city, _contract_diff))
	_contract_body.add_child(deploy)


# ================================================================ HUD + BANNER

func _build_hud() -> void:
	_hud = _full(Control.MOUSE_FILTER_IGNORE)
	var top := VBoxContainer.new()
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_left = 28
	top.offset_right = -28
	top.offset_top = 40
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_theme_constant_override("separation", 6)
	_hud.add_child(top)
	_hud_top = top
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(row)
	_hud_city = _label("CITY", 36, Color.WHITE, true)
	_hud_city.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_hud_city)
	row.add_child(_coin_icon(30))
	_hud_coins = _label("0", 32, Color.WHITE, true)
	row.add_child(_hud_coins)
	_hud_pips = HBoxContainer.new()
	_hud_pips.add_theme_constant_override("separation", 6)
	_hud_pips.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_child(_hud_pips)

	_boss_tag = _label("ALPHA INFECTED", 22, RED, true)
	_boss_tag.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_boss_tag.offset_top = 128
	_boss_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hud.add_child(_boss_tag)
	_boss_bar = ProgressBar.new()
	_boss_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_boss_bar.offset_left = 90
	_boss_bar.offset_right = -90
	_boss_bar.offset_top = 166
	_boss_bar.offset_bottom = 186
	_boss_bar.show_percentage = false
	_boss_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0, 0, 0, 0.6)
	bg.set_corner_radius_all(4)
	bg.border_color = Color(RED, 0.6)
	bg.set_border_width_all(2)
	var fill := StyleBoxFlat.new()
	fill.bg_color = RED
	fill.set_corner_radius_all(3)
	_boss_bar.add_theme_stylebox_override("background", bg)
	_boss_bar.add_theme_stylebox_override("fill", fill)
	_hud.add_child(_boss_bar)


func _build_banner() -> void:
	_banner = _full(Control.MOUSE_FILTER_IGNORE)
	var strip := ColorRect.new()
	strip.color = Color(0, 0, 0, 0.55)
	strip.set_anchors_preset(Control.PRESET_CENTER)
	strip.custom_minimum_size = Vector2(720, 190)
	strip.offset_left = -360
	strip.offset_right = 360
	strip.offset_top = -260
	strip.offset_bottom = -70
	_banner.add_child(strip)
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	strip.add_child(v)
	_banner_sub = _label("DISTRICT 1 / 3", 26, HAZARD, true)
	_banner_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_banner_sub)
	_banner_title = _label("CITY", 76, Color.WHITE, true)
	_banner_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_banner_title)


## Big cinematic title card at the start of each district.
func intro_banner(title: String, sub: String) -> void:
	_banner_title.text = title
	_banner_sub.text = sub
	_banner.visible = true
	_banner.modulate.a = 0.0
	_banner_title.position.x = -120
	var t := create_tween()
	t.tween_property(_banner, "modulate:a", 1.0, 0.25)
	t.parallel().tween_property(_banner_title, "position:x", 0.0, 0.45).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)
	t.tween_interval(1.4)
	t.tween_property(_banner, "modulate:a", 0.0, 0.4)
	t.tween_callback(func(): _banner.visible = false)
	Sfx.play("whoosh")


# ================================================================ RESULTS

func _build_district() -> void:
	_district = _full(Control.MOUSE_FILTER_STOP)
	var v := _popup(_district, "DISTRICT SECURED", GREEN)
	_district_title = _label("DISTRICT 1 / 3", 28, Color(1, 1, 1, 0.7))
	_district_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_district_title)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	row.add_child(_coin_icon(44))
	_district_coins = _label("+0", 60, GOLD, true)
	row.add_child(_district_coins)
	v.add_child(row)
	var go := _button("NEXT DISTRICT", HAZARD, 40)
	go.add_theme_color_override("font_color", INK)
	go.custom_minimum_size.y = 110
	go.pressed.connect(func(): main.next_district())
	v.add_child(go)


func show_district(coins: int, done: int, total: int) -> void:
	_hide_all()
	_district.visible = true
	_district_title.text = "DISTRICT %d / %d CLEARED" % [done, total]
	_district_coins.text = "+%d" % coins
	_pop_in(_district.get_child(1))
	Sfx.play("confirm")
	Sfx.play("coin")


func _build_complete() -> void:
	_complete = _full(Control.MOUSE_FILTER_STOP)
	var v := _popup(_complete, "CITY LIBERATED", GREEN)
	_complete_city = _label("CITY", 56, Color.WHITE, true)
	_complete_city.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_complete_city)
	_complete_stars = HBoxContainer.new()
	_complete_stars.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(_complete_stars)
	v.add_child(_label("CONTRACT PAYOUT", 22, Color(1, 1, 1, 0.55)))
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 10)
	row.add_child(_coin_icon(52))
	_complete_pay = _label("0", 72, GOLD, true)
	row.add_child(_complete_pay)
	v.add_child(row)
	_complete_ad_btn = _button("DOUBLE IT   ▶ AD", GREEN, 38)
	_complete_ad_btn.custom_minimum_size.y = 110
	_complete_ad_btn.pressed.connect(func(): main.claim_contract_with_ad(_pending))
	v.add_child(_complete_ad_btn)
	var plain := _flat_button("Collect")
	plain.pressed.connect(func(): main.claim_contract(_pending, 1))
	v.add_child(plain)


func show_complete(city_name: String, pay: int, diff: int) -> void:
	_hide_all()
	_pending = pay
	_complete.visible = true
	_complete_city.text = city_name
	for ch in _complete_stars.get_children():
		ch.queue_free()
	for i in 3:
		var s := _label("★", 64, GOLD if i <= diff else Color(1, 1, 1, 0.15), true)
		_complete_stars.add_child(s)
	_complete_ad_btn.text = "DOUBLE IT  %s   ▶ AD" % _fmt(pay * 2)
	_pop_in(_complete.get_child(1))
	# payout rolls up
	create_tween().tween_method(func(v: float): _complete_pay.text = _fmt(int(v)), 0.0, float(pay), 1.0).set_ease(Tween.EASE_OUT)
	Sfx.play("victory")


func _build_lose() -> void:
	_lose = _full(Control.MOUSE_FILTER_STOP)
	var v := _popup(_lose, "SQUAD OVERRUN", RED)
	_lose_title = v.get_child(1)
	_lose_pct = _label("DISTRICT 0% CLEARED", 28, Color(1, 1, 1, 0.8), true)
	_lose_pct.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_lose_pct)
	_lose_progress = _bar(RED)
	v.add_child(_lose_progress)
	var up := _button("UPGRADE SQUAD", BLUE, 30)
	up.custom_minimum_size.y = 84
	up.pressed.connect(func(): open_shop("upgrades", func():
		_hide_all()
		_lose.visible = true
		_lose_revive_btn.visible = false))
	v.add_child(up)
	_lose_revive_btn = _button("REVIVE SQUAD   ▶ AD", GREEN, 38)
	_lose_revive_btn.custom_minimum_size.y = 110
	_lose_revive_btn.pressed.connect(func(): main.revive_with_ad())
	v.add_child(_lose_revive_btn)
	var retry := _button("RETRY DISTRICT", GRAY, 32)
	retry.custom_minimum_size.y = 90
	retry.pressed.connect(func(): main.retry())
	v.add_child(retry)
	var back := _flat_button("Retreat to map")
	back.pressed.connect(func(): main.retreat())
	v.add_child(back)


func show_lose(can_revive: bool, progress := 0.0) -> void:
	_hide_all()
	_lose.visible = true
	_lose_revive_btn.visible = can_revive
	# near-miss framing: "so close" makes people hit retry instead of quitting
	_lose_title.text = "SO CLOSE!" if progress >= 0.7 else "SQUAD OVERRUN"
	_lose_pct.text = "DISTRICT %d%% CLEARED" % int(progress * 100)
	_lose_progress.value = 0
	create_tween().tween_property(_lose_progress, "value", progress * 100.0, 0.7).set_delay(0.25).set_trans(Tween.TRANS_CUBIC)
	_pop_in(_lose.get_child(1))
	Sfx.play("defeat")


# ================================================================ SHOP

func _build_shop() -> void:
	_shop = _full(Control.MOUSE_FILTER_STOP)
	var bg := ColorRect.new()
	bg.color = Color(0.02, 0.03, 0.04, 0.96)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_shop.add_child(bg)
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 24
	v.offset_right = -24
	v.offset_top = 50
	v.offset_bottom = -40
	_shop_box = v
	v.add_theme_constant_override("separation", 18)
	_shop.add_child(v)
	var head := HBoxContainer.new()
	v.add_child(head)
	_shop_title = _label("SHOP", 60, HAZARD, true)
	_shop_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_shop_title)
	head.add_child(_coin_icon(34))
	_shop_coins = _label("0", 34, Color.WHITE, true)
	head.add_child(_shop_coins)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	_shop_list = VBoxContainer.new()
	_shop_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_shop_list.add_theme_constant_override("separation", 14)
	scroll.add_child(_shop_list)
	var close := _button("BACK TO MAP", GRAY, 32)
	close.custom_minimum_size.y = 96
	close.pressed.connect(func():
		if _shop_back.is_valid():
			var back := _shop_back
			_shop_back = Callable()
			transition(back)
		else:
			transition(show_map))
	v.add_child(close)


func open_shop(kind: String, back := Callable()) -> void:
	_shop_back = back
	_shop_kind = kind
	transition(func():
		_hide_all()
		_shop.visible = true
		_refresh_shop())


func _refresh_shop() -> void:
	for c in _shop_list.get_children():
		c.queue_free()
	_shop_coins.text = _fmt(Save.coins())
	if Meta.shop_ads_left() > 0:
		_shop_row("FREE COINS", "+%s coins  •  %d left today" % [_fmt(Meta.shop_ad_reward()), Meta.shop_ads_left()], "▶ AD", Color("8e44ad"), func():
			Ads.show_rewarded(func(ok: bool):
				if ok:
					Meta.claim_shop_ad()
					Sfx.play("coin")
					Sfx.buzz(30)
					_refresh_shop()))
	match _shop_kind:
		"upgrades":
			_shop_title.text = "UPGRADES"
			for id in GameData.UPGRADE_ORDER:
				var u: Dictionary = GameData.UPGRADES[id]
				var lvl := Save.upgrade_level(id)
				var desc := "LEVEL %d" % lvl
				if lvl >= int(u.max):
					_shop_row(u.name, desc, "MAX", GRAY, Callable(), lvl, int(u.max))
				else:
					var cost := GameData.upgrade_cost(id, lvl)
					_shop_row(u.name, desc, _fmt(cost), GREEN if Save.coins() >= cost else GRAY,
						func(): _buy_upgrade(id, cost), lvl, int(u.max))
		"guns":
			_shop_title.text = "ARMORY"
			for id in GameData.GUN_ORDER:
				var g: Dictionary = GameData.GUNS[id]
				var desc := "DMG %.1f  x%d   •   %.1f SHOTS/S" % [g.damage, g.pellets, g.fire_rate]
				if g.splash > 0.0:
					desc += "   •   EXPLOSIVE"
				_unlock_row(g.name, desc, id, int(g.cost), Save.owns_gun(id), Save.data.gun == id, "owned_guns", "gun")
		"troops":
			_shop_title.text = "SQUAD"
			for id in GameData.TROOP_ORDER:
				var t: Dictionary = GameData.TROOPS[id]
				var desc := "DMG x%.1f   •   RATE x%.2f" % [t.damage, t.fire_rate]
				if int(t.bonus_start) > 0:
					desc += "   •   +%d START" % int(t.bonus_start)
				_unlock_row(t.name, desc, id, int(t.cost), Save.owns_troop(id), Save.data.troop == id, "owned_troops", "troop")


func _unlock_row(title: String, desc: String, id: String, cost: int, owned: bool, equipped: bool, owned_key: String, equip_key: String) -> void:
	if equipped:
		_shop_row(title, desc, "EQUIPPED", GREEN.darkened(0.4), Callable())
	elif owned:
		_shop_row(title, desc, "EQUIP", BLUE, func():
			Save.data[equip_key] = id
			Save.save_game()
			Sfx.play("confirm")
			_refresh_shop())
	else:
		_shop_row(title, desc, _fmt(cost), GREEN if Save.coins() >= cost else GRAY, func():
			if Save.spend(cost):
				Save.data[owned_key].append(id)
				Save.data[equip_key] = id
				Save.save_game()
				Sfx.play("coin")
				Sfx.buzz(30)
				_refresh_shop()
			else:
				_toast("Not enough coins"))


func _buy_upgrade(id: String, cost: int) -> void:
	if Save.spend(cost):
		Meta.track("upgrade")
		Save.data.upgrades[id] = Save.upgrade_level(id) + 1
		Save.save_game()
		Sfx.play("coin")
		Sfx.buzz(25)
		_refresh_shop()
	else:
		_toast("Not enough coins")


func _shop_row(title: String, desc: String, btn_text: String, btn_color: Color, on_press: Callable, lvl := -1, max_lvl := 0) -> void:
	var row := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1, 1, 1, 0.05)
	sb.border_color = Color(1, 1, 1, 0.08)
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(18)
	sb.set_content_margin_all(20)
	row.add_theme_stylebox_override("panel", sb)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 16)
	row.add_child(h)
	var texts := VBoxContainer.new()
	texts.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	h.add_child(texts)
	texts.add_child(_label(title.to_upper(), 36, Color.WHITE, true))
	texts.add_child(_label(desc, 20, Color(1, 1, 1, 0.6)))
	if lvl >= 0:  # progress bar of upgrade levels
		var bar := ProgressBar.new()
		bar.custom_minimum_size = Vector2(0, 8)
		bar.show_percentage = false
		bar.max_value = max_lvl
		bar.value = lvl
		var bgs := StyleBoxFlat.new()
		bgs.bg_color = Color(1, 1, 1, 0.1)
		bgs.set_corner_radius_all(4)
		var fs := StyleBoxFlat.new()
		fs.bg_color = HAZARD
		fs.set_corner_radius_all(4)
		bar.add_theme_stylebox_override("background", bgs)
		bar.add_theme_stylebox_override("fill", fs)
		texts.add_child(bar)
	var b := _button(btn_text, btn_color, 30)
	b.custom_minimum_size = Vector2(200, 84)
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if on_press.is_valid():
		b.pressed.connect(on_press)
	else:
		b.disabled = true
	h.add_child(b)
	_shop_list.add_child(row)


# ================================================================ SETTINGS

func _build_settings() -> void:
	_settings = _full(Control.MOUSE_FILTER_STOP)
	var v := _popup(_settings, "SETTINGS", HAZARD)
	for info in [["SOUND", "sound"], ["MUSIC", "music"], ["VIBRATION", "haptics"], ["ALERTS", "notify"]]:
		var row := HBoxContainer.new()
		var l := _label(info[0], 34, Color.WHITE, true)
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(l)
		var key: String = info[1]
		var tog := CheckButton.new()
		tog.button_pressed = bool(Save.data.settings.get(key, true))
		tog.scale = Vector2(1.6, 1.6)
		tog.toggled.connect(func(on: bool):
			Save.data.settings[key] = on
			Save.save_game()
			if key == "music":
				Sfx.refresh_music()
			if key == "notify":
				if on and not Notify.has_permission():
					Notify.request_permission()
				Notify.reschedule()
			Sfx.play("click"))
		row.add_child(tog)
		v.add_child(row)
	var close := _button("DONE", HAZARD, 34)
	close.add_theme_color_override("font_color", INK)
	close.custom_minimum_size.y = 96
	close.pressed.connect(func(): _settings.visible = false)
	v.add_child(close)


# ================================================================ HELPERS

func _toast(text: String, accent := RED) -> void:
	var l := _label(text, 26, Color.WHITE, true)
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _glass(14, 18.0, accent))
	p.add_child(l)
	p.set_anchors_preset(Control.PRESET_CENTER_TOP)
	p.offset_top = 150 + _safe_top
	_root.add_child(p)
	await get_tree().process_frame
	p.position.x = (get_viewport().get_visible_rect().size.x - p.size.x) / 2.0
	var t := create_tween()
	t.tween_interval(1.4)
	t.tween_property(p, "modulate:a", 0.0, 0.3)
	t.tween_callback(p.queue_free)
	Sfx.play("gate_bad" if accent == RED else "confirm")


func _pop_in(c: Control) -> void:
	c.pivot_offset = c.size / 2.0
	c.scale = Vector2(0.85, 0.85)
	c.modulate.a = 0.0
	var t := create_tween().set_parallel(true)
	t.tween_property(c, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	t.tween_property(c, "modulate:a", 1.0, 0.2)


func _full(filter: int) -> Control:
	var c := Control.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = filter
	c.visible = false
	_root.add_child(c)
	return c


func _label(text: String, size: int, color := Color.WHITE, bold := false) -> Label:
	var l := Label.new()
	l.text = text
	if bold:
		l.add_theme_font_override("font", font_bold)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.55))
	l.add_theme_constant_override("outline_size", 6 if size >= 30 else 3)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _glass(margin: int, radius: float, border := Color(1, 1, 1, 0.08)) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = GLASS
	sb.set_corner_radius_all(int(radius))
	sb.set_content_margin_all(margin if margin > 0 else 20)
	sb.border_color = Color(border, 0.6)
	sb.border_width_top = 2 if radius > 0 else 0
	sb.border_width_bottom = 2
	sb.border_width_left = 2 if radius > 0 else 0
	sb.border_width_right = 2 if radius > 0 else 0
	sb.shadow_color = Color(0, 0, 0, 0.5)
	sb.shadow_size = 18 if radius > 0 else 0
	return sb


func _divider() -> Control:
	var r := ColorRect.new()
	r.color = Color(1, 1, 1, 0.1)
	r.custom_minimum_size = Vector2(0, 2)
	return r


func _button(text: String, color: Color, size: int) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_override("font", font_bold)
	b.add_theme_font_size_override("font_size", size)
	b.custom_minimum_size = Vector2(0, 90)
	b.focus_mode = Control.FOCUS_NONE
	for state in ["normal", "hover", "pressed", "disabled"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = color
		if state == "hover":
			sb.bg_color = color.lightened(0.08)
		elif state == "pressed":
			sb.bg_color = color.darkened(0.15)
		elif state == "disabled":
			sb.bg_color = color.darkened(0.35)
		sb.set_corner_radius_all(16)
		sb.set_content_margin_all(12)
		sb.border_width_bottom = 2 if state == "pressed" else 7
		sb.border_color = color.darkened(0.45)
		sb.shadow_color = Color(0, 0, 0, 0.35)
		sb.shadow_size = 6
		sb.shadow_offset = Vector2(0, 4)
		b.add_theme_stylebox_override(state, sb)
	# squish on press + click sound
	b.button_down.connect(func():
		b.pivot_offset = b.size / 2.0
		create_tween().tween_property(b, "scale", Vector2(0.95, 0.95), 0.06)
		Sfx.play("click", 0.05))
	b.button_up.connect(func(): create_tween().tween_property(b, "scale", Vector2.ONE, 0.12).set_trans(Tween.TRANS_BACK))
	return b


func _flat_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", 28)
	b.add_theme_color_override("font_color", Color(1, 1, 1, 0.6))
	return b


func _popup(parent: Control, title: String, accent: Color) -> VBoxContainer:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	parent.add_child(dim)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _glass(36, 30.0, accent))
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.custom_minimum_size = Vector2(640, 0)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	parent.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 22)
	panel.add_child(v)
	var stripe := ColorRect.new()
	stripe.color = accent
	stripe.custom_minimum_size = Vector2(0, 6)
	v.add_child(stripe)
	var t := _label(title, 58, accent, true)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	return v


func _coin_icon(size: int) -> Control:
	var p := Panel.new()
	p.custom_minimum_size = Vector2(size, size)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = GOLD
	sb.set_corner_radius_all(size / 2)
	sb.border_width_bottom = max(3, size / 10)
	sb.border_width_top = 1
	sb.border_color = GOLD.darkened(0.4)
	p.add_theme_stylebox_override("panel", sb)
	var inner := Panel.new()
	var isb := StyleBoxFlat.new()
	isb.bg_color = Color(0, 0, 0, 0)
	isb.border_color = GOLD.darkened(0.25)
	isb.set_border_width_all(max(2, size / 14))
	isb.set_corner_radius_all(size / 2)
	inner.add_theme_stylebox_override("panel", isb)
	inner.set_anchors_preset(Control.PRESET_FULL_RECT)
	inner.offset_left = size * 0.2
	inner.offset_top = size * 0.2
	inner.offset_right = -size * 0.2
	inner.offset_bottom = -size * 0.2
	inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(inner)
	return p


# ================================================================ DAILY SYSTEMS (map side buttons + popups)

func _build_side_buttons() -> void:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	col.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	col.offset_left = -124
	col.offset_right = -16
	col.offset_top = 140
	_map_layer.add_child(col)
	_side_col = col
	for info in [["daily", "", "DAILY", HAZARD], ["orders", "", "ORDERS", BLUE], ["crate", "", "CRATE", GREEN]]:
		var key: String = info[0]
		var b := _button("", GRAY, 20)
		b.custom_minimum_size = Vector2(108, 108)
		var sb: StyleBoxFlat = b.get_theme_stylebox("normal").duplicate()
		sb.bg_color = Color(0.06, 0.08, 0.1, 0.92)
		sb.border_color = info[3]
		sb.set_border_width_all(3)
		sb.border_width_bottom = 7
		b.add_theme_stylebox_override("normal", sb)
		b.add_theme_stylebox_override("hover", sb)
		var v := VBoxContainer.new()
		v.set_anchors_preset(Control.PRESET_FULL_RECT)
		v.alignment = BoxContainer.ALIGNMENT_CENTER
		v.add_theme_constant_override("separation", -4)
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(v)
		var icon := _icon(key, 54)
		icon.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		v.add_child(icon)
		var sub := _label(info[2], 18, info[3], true)
		sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(sub)
		var dot := Panel.new()
		var dsb := StyleBoxFlat.new()
		dsb.bg_color = RED
		dsb.set_corner_radius_all(14)
		dsb.border_color = Color.WHITE
		dsb.set_border_width_all(3)
		dot.add_theme_stylebox_override("panel", dsb)
		dot.custom_minimum_size = Vector2(28, 28)
		dot.size = Vector2(28, 28)
		dot.position = Vector2(86, -8)
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(dot)
		match key:
			"daily": b.pressed.connect(open_daily)
			"orders": b.pressed.connect(open_orders)
			"crate": b.pressed.connect(open_crate)
		col.add_child(b)
		_side_btns[key] = {"btn": b, "dot": dot, "sub": sub, "icon": icon}


func _refresh_side() -> void:
	if _side_btns.is_empty():
		return
	var dots := {"daily": Meta.daily_available(), "orders": Meta.orders_claimable() > 0, "crate": Meta.crate_ready()}
	for k in dots:
		var d: Panel = _side_btns[k].dot
		var was := d.visible
		d.visible = dots[k]
		if d.visible and not was:
			_pulse(_side_btns[k].btn)
	_side_btns.crate.sub.text = "OPEN!" if Meta.crate_ready() else Meta.fmt_time(Meta.crate_seconds_left())


func _pulse(c: Control) -> void:
	c.pivot_offset = c.size / 2.0
	var t := create_tween().set_loops(3)
	t.tween_property(c, "scale", Vector2(1.1, 1.1), 0.18)
	t.tween_property(c, "scale", Vector2.ONE, 0.18)


func _meta_open(title: String, accent: Color) -> VBoxContainer:
	for ch in _meta.get_children():
		ch.queue_free()
	_meta.visible = true
	var v := _popup(_meta, title, accent)
	_pop_in(_meta.get_child(_meta.get_child_count() - 1))
	Sfx.play("whoosh")
	return v


func _meta_close() -> void:
	_meta.visible = false
	_refresh_side()


func _bar(color: Color) -> ProgressBar:
	var pb := ProgressBar.new()
	pb.show_percentage = false
	pb.custom_minimum_size = Vector2(0, 22)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(1, 1, 1, 0.08)
	bg.set_corner_radius_all(11)
	var fg := StyleBoxFlat.new()
	fg.bg_color = color
	fg.set_corner_radius_all(11)
	pb.add_theme_stylebox_override("background", bg)
	pb.add_theme_stylebox_override("fill", fg)
	pb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return pb


func _reward_burst(amount: int) -> void:
	Sfx.play("coin")
	Sfx.play("victory", 0.0, -6.0)
	Sfx.buzz(40)
	_set_coins(Save.coins() - amount)
	roll_coins(Save.coins())


# ---------- daily supply drop: 7-day calendar ----------

func open_daily() -> void:
	var v := _meta_open("DAILY SUPPLY DROP", HAZARD)
	var avail := Meta.daily_available()
	var today_i := Meta.daily_index()
	var sub := _label("Log in every day. Miss a day and the streak resets." if avail else "Come back tomorrow for Day %d!" % ((today_i + 1) % 7 + 1), 22, Color(1, 1, 1, 0.6))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)
	var rows := [HBoxContainer.new(), HBoxContainer.new()]
	for r in rows:
		r.alignment = BoxContainer.ALIGNMENT_CENTER
		r.add_theme_constant_override("separation", 10)
		v.add_child(r)
	for i in 7:
		var grid: HBoxContainer = rows[0] if i < 4 else rows[1]
		var cell := PanelContainer.new()
		var claimed := i < today_i or (i == today_i and not avail)
		var is_today := i == today_i and avail
		var col := GREEN if claimed else (HAZARD if is_today else GRAY)
		var sb := _glass(8, 14.0, col)
		sb.bg_color = Color(col, 0.22) if (claimed or is_today) else Color(0.1, 0.12, 0.15, 0.9)
		sb.set_border_width_all(3 if is_today else 2)
		cell.add_theme_stylebox_override("panel", sb)
		cell.custom_minimum_size = Vector2(134, 130) if i < 6 else Vector2(278, 130)
		var cv := VBoxContainer.new()
		cv.alignment = BoxContainer.ALIGNMENT_CENTER
		cv.add_theme_constant_override("separation", 0)
		cell.add_child(cv)
		var d := _label("DAY %d" % (i + 1), 20, Color(1, 1, 1, 0.7), true)
		d.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cv.add_child(d)
		var ic := _icon("check" if claimed else ("cache" if i == 6 else "coin"), 56 if i == 6 else 48)
		ic.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		cv.add_child(ic)
		var amt := _label(_fmt(Meta.daily_reward(i)), 24, GOLD, true)
		amt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cv.add_child(amt)
		grid.add_child(cell)
		if is_today:
			cell.pivot_offset = cell.custom_minimum_size / 2.0
			var t := cell.create_tween().set_loops()
			t.tween_property(cell, "scale", Vector2(1.06, 1.06), 0.5).set_trans(Tween.TRANS_SINE)
			t.tween_property(cell, "scale", Vector2.ONE, 0.5).set_trans(Tween.TRANS_SINE)
	if avail:
		var amount := Meta.daily_reward(today_i)
		var ad := _button("CLAIM x2   %s   ▶ AD" % _fmt(amount * 2), GREEN, 32)
		ad.custom_minimum_size.y = 100
		ad.pressed.connect(func(): Ads.show_rewarded(func(ok: bool):
			var got := Meta.claim_daily(2 if ok else 1)
			_meta_close()
			_reward_burst(got)))
		v.add_child(ad)
		var plain := _flat_button("Claim %s" % _fmt(amount))
		plain.pressed.connect(func():
			var got := Meta.claim_daily(1)
			_meta_close()
			_reward_burst(got))
		v.add_child(plain)
	else:
		var ok := _button("OK", GRAY, 32)
		ok.pressed.connect(_meta_close)
		v.add_child(ok)


# ---------- daily orders: 3 missions + bonus ----------

func open_orders() -> void:
	var v := _meta_open("DAILY ORDERS", BLUE)
	var sub := _label("New orders every day. Finish all 3 for a bonus cache.", 22, Color(1, 1, 1, 0.6))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)
	var list := Meta.orders()
	for i in list.size():
		var o: Dictionary = list[i]
		var row := PanelContainer.new()
		row.add_theme_stylebox_override("panel", _glass(16, 16.0, Color(1, 1, 1, 0.1)))
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 14)
		row.add_child(h)
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(info)
		info.add_child(_label(String(o.text).to_upper(), 26, Color.WHITE, true))
		var pb := _bar(BLUE)
		pb.max_value = int(o.target)
		pb.value = min(int(o.prog), int(o.target))
		info.add_child(pb)
		info.add_child(_label("%d / %d   •   +%s coins" % [min(int(o.prog), int(o.target)), int(o.target), _fmt(Meta.order_reward())], 20, Color(1, 1, 1, 0.55)))
		var done := int(o.prog) >= int(o.target)
		var b: Button
		if bool(o.claimed):
			b = _button("✔", GRAY, 30)
			b.disabled = true
		elif done:
			b = _button("CLAIM", GREEN, 28)
			var idx := i
			b.pressed.connect(func():
				var got := Meta.claim_order(idx)
				_reward_burst(got)
				open_orders())
		else:
			b = _button("—", GRAY, 28)
			b.disabled = true
		b.custom_minimum_size = Vector2(130, 80)
		b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(b)
		v.add_child(row)
	var bonus := _button("BONUS CACHE  %s" % _fmt(Meta.bonus_reward()), HAZARD if Meta.bonus_ready() else GRAY, 30)
	bonus.add_theme_color_override("font_color", INK if Meta.bonus_ready() else Color(1, 1, 1, 0.5))
	bonus.disabled = not Meta.bonus_ready()
	bonus.custom_minimum_size.y = 90
	bonus.pressed.connect(func():
		var got := Meta.claim_bonus()
		_reward_burst(got)
		open_orders())
	v.add_child(bonus)
	var close := _flat_button("Close")
	close.pressed.connect(_meta_close)
	v.add_child(close)


# ---------- supply crate: free every few hours, or now with an ad ----------

func open_crate() -> void:
	var v := _meta_open("SUPPLY CRATE", GREEN)
	var crate := _icon("crate", 170)
	crate.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(crate)
	var ready := Meta.crate_ready()
	var sub := _label("A fresh crate drops every %d hours. Could be a jackpot." % int(Meta.CRATE_HOURS) if ready else "Next crate in %s" % Meta.fmt_time(Meta.crate_seconds_left()), 24, Color(1, 1, 1, 0.65))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(sub)
	var result := _label("", 64, GOLD, true)
	result.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result.visible = false
	var reveal := func(amount: int):
		crate.pivot_offset = crate.size / 2.0
		var t := create_tween()
		t.tween_property(crate, "rotation", 0.15, 0.07)
		t.tween_property(crate, "rotation", -0.15, 0.07)
		t.tween_property(crate, "rotation", 0.15, 0.07)
		t.tween_property(crate, "rotation", 0.0, 0.07)
		t.tween_callback(func():
			crate.set_meta("kind", "burst")
			crate.queue_redraw()
			result.text = "+%s" % _fmt(amount)
			if amount >= Meta.unit() * 3:
				result.text = "JACKPOT!  +%s" % _fmt(amount)
			result.visible = true
			_pop_in(result)
			_reward_burst(amount)
			for ch in v.get_children():
				if ch is Button and ch.text != "Close":
					ch.queue_free())
	v.add_child(result)
	if ready:
		var b := _button("OPEN", GREEN, 38)
		b.custom_minimum_size.y = 104
		b.pressed.connect(func(): reveal.call(Meta.open_crate(false)))
		v.add_child(b)
	elif Meta.crate_ads_left() > 0:
		var b := _button("OPEN NOW   ▶ AD", Color("8e44ad"), 34)
		b.custom_minimum_size.y = 104
		b.pressed.connect(func(): Ads.show_rewarded(func(ok: bool):
			if ok:
				reveal.call(Meta.open_crate(true))))
		v.add_child(b)
		var left := _label("%d ad openings left today" % Meta.crate_ads_left(), 20, Color(1, 1, 1, 0.45))
		left.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(left)
	var close := _flat_button("Close")
	close.pressed.connect(_meta_close)
	v.add_child(close)


# ---------- first-time tutorial hint ----------

func _show_tutorial() -> void:
	if _tut:
		_tut.queue_free()
	_tut = VBoxContainer.new()
	_tut.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_tut.offset_top = -330
	_tut.offset_left = -200
	_tut.offset_right = 200
	_tut.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(_tut)
	var holder := Control.new()
	holder.custom_minimum_size = Vector2(400, 100)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tut.add_child(holder)
	var hand := _icon("touch", 90)
	hand.position = Vector2(155, 5)
	holder.add_child(hand)
	var txt := _label("DRAG TO MOVE  •  SHOOT THE GATES", 30, Color.WHITE, true)
	txt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tut.add_child(txt)
	var t := hand.create_tween().set_loops(6)
	t.tween_property(hand, "position:x", 110.0, 0.55).set_trans(Tween.TRANS_SINE).as_relative()
	t.tween_property(hand, "position:x", -220.0, 1.1).set_trans(Tween.TRANS_SINE).as_relative()
	t.tween_property(hand, "position:x", 110.0, 0.55).set_trans(Tween.TRANS_SINE).as_relative()
	var tut := _tut
	get_tree().create_timer(6.5).timeout.connect(func():
		if is_instance_valid(tut):
			var f := tut.create_tween()
			f.tween_property(tut, "modulate:a", 0.0, 0.4)
			f.tween_callback(tut.queue_free))


# ---------- hand-drawn icons (no fonts/emoji needed, looks the same on every phone) ----------

func _icon(kind: String, size: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(size, size)
	c.size = Vector2(size, size)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.set_meta("kind", kind)
	c.draw.connect(func(): _draw_icon(c, String(c.get_meta("kind")), float(size)))
	return c


func _draw_icon(c: Control, kind: String, s: float) -> void:
	var o := Color(0, 0, 0, 0.55)
	match kind:
		"daily":
			var r := Rect2(s * 0.1, s * 0.16, s * 0.8, s * 0.74)
			c.draw_rect(r.grow(2), o)
			c.draw_rect(r, Color("f1f3f5"))
			c.draw_rect(Rect2(r.position, Vector2(r.size.x, s * 0.2)), RED)
			for x in [0.3, 0.7]:
				c.draw_rect(Rect2(s * x - s * 0.04, s * 0.08, s * 0.08, s * 0.18), Color("6c7580"))
			for row in 3:
				for col in 4:
					var col_c := HAZARD if (row == 2 and col == 3) else Color("9aa3ad")
					c.draw_rect(Rect2(s * (0.18 + col * 0.17), s * (0.44 + row * 0.14), s * 0.1, s * 0.08), col_c)
		"orders":
			var r := Rect2(s * 0.16, s * 0.14, s * 0.68, s * 0.78)
			c.draw_rect(r.grow(2), o)
			c.draw_rect(r, Color("c89b5c"))
			c.draw_rect(r.grow(-s * 0.07), Color("f5f1e8"))
			c.draw_rect(Rect2(s * 0.36, s * 0.06, s * 0.28, s * 0.14), Color("6c7580"))
			for i in 3:
				var y := s * (0.38 + i * 0.16)
				c.draw_polyline(PackedVector2Array([Vector2(s * 0.27, y), Vector2(s * 0.31, y + s * 0.04), Vector2(s * 0.38, y - s * 0.04)]), GREEN if i < 2 else Color("9aa3ad"), max(2.0, s * 0.045))
				c.draw_rect(Rect2(s * 0.44, y - s * 0.02, s * 0.3, s * 0.05), Color("6c7580"))
		"crate", "cache":
			var wood := Color("b07a3c") if kind == "crate" else GOLD.darkened(0.1)
			var dark := wood.darkened(0.35)
			var r := Rect2(s * 0.1, s * 0.18, s * 0.8, s * 0.7)
			c.draw_rect(r.grow(3), o)
			c.draw_rect(r, wood)
			for i in 4:
				c.draw_line(Vector2(r.position.x, r.position.y + r.size.y * i / 4.0), Vector2(r.end.x, r.position.y + r.size.y * i / 4.0), dark, max(1.5, s * 0.02))
			c.draw_rect(r, dark, false, max(2.0, s * 0.06))
			c.draw_line(r.position, r.end, dark, max(2.0, s * 0.06))
			c.draw_line(Vector2(r.position.x, r.end.y), Vector2(r.end.x, r.position.y), dark, max(2.0, s * 0.06))
			var band := Rect2(s * 0.38, s * 0.42, s * 0.24, s * 0.22)
			c.draw_rect(band, HAZARD if kind == "crate" else RED)
			c.draw_rect(band, INK, false, max(1.5, s * 0.02))
		"coin":
			c.draw_circle(Vector2(s / 2, s / 2 + 2), s * 0.38, o)
			c.draw_circle(Vector2(s / 2, s / 2), s * 0.38, GOLD.darkened(0.25))
			c.draw_circle(Vector2(s / 2, s / 2 - 2), s * 0.36, GOLD)
			c.draw_arc(Vector2(s / 2, s / 2 - 2), s * 0.24, 0, TAU, 32, GOLD.darkened(0.25), max(2.0, s * 0.05))
		"check":
			c.draw_circle(Vector2(s / 2, s / 2), s * 0.4, GREEN)
			c.draw_polyline(PackedVector2Array([Vector2(s * 0.3, s * 0.52), Vector2(s * 0.44, s * 0.65), Vector2(s * 0.7, s * 0.36)]), Color.WHITE, max(3.0, s * 0.09))
		"burst":
			var pts := PackedVector2Array()
			for i in 24:
				var a := TAU * i / 24.0
				var rr := s * (0.48 if i % 2 == 0 else 0.26)
				pts.append(Vector2(s / 2, s / 2) + Vector2(cos(a), sin(a)) * rr)
			c.draw_colored_polygon(pts, GOLD)
			c.draw_circle(Vector2(s / 2, s / 2), s * 0.2, Color.WHITE)
		"touch":
			c.draw_circle(Vector2(s / 2, s / 2), s * 0.42, Color(1, 1, 1, 0.18))
			c.draw_arc(Vector2(s / 2, s / 2), s * 0.42, 0, TAU, 40, Color(1, 1, 1, 0.8), 3.0)
			c.draw_circle(Vector2(s / 2, s / 2), s * 0.2, Color.WHITE)


# ---------- friendly ask before the system "Allow notifications?" box ----------

func open_alerts_ask() -> void:
	var v := _meta_open("STAY IN THE FIGHT", HAZARD)
	var bell := _icon("crate", 120)
	bell.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(bell)
	var t := _label("Get an alert when your supply crate lands,\nyour daily drop is ready, or a city needs backup.", 26, Color(1, 1, 1, 0.75))
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var yes := _button("TURN ON ALERTS", GREEN, 34)
	yes.custom_minimum_size.y = 100
	yes.pressed.connect(func():
		Save.data.settings.notify = true
		Notify.request_permission()
		_meta_close())
	v.add_child(yes)
	var no := _flat_button("Not now")
	no.pressed.connect(func():
		Save.data.notify_asked = true
		Save.save_game()
		_meta_close())
	v.add_child(no)


# ---------- next city button ----------

func _frontier_id() -> String:
	for c in Campaign.CITIES:
		if Campaign.is_unlocked(c.id) and not Campaign.is_liberated(c.id):
			return c.id
	return ""


func _refresh_next_btn() -> void:
	if _next_btn == null:
		return
	var id := _frontier_id()
	if id == "":
		_next_btn.text = "ALL CITIES LIBERATED  •  REPLAY ON HARD"
		_next_btn.disabled = true
		return
	_next_btn.disabled = false
	_next_btn.text = "▶  DEPLOY TO %s" % String(Campaign.city(id).name).to_upper()
	_next_btn.pivot_offset = _next_btn.size / 2.0
	if not _next_btn.has_meta("pulsing"):
		_next_btn.set_meta("pulsing", true)
		var t := _next_btn.create_tween().set_loops()
		t.tween_property(_next_btn, "scale", Vector2(1.03, 1.03), 0.6).set_trans(Tween.TRANS_SINE)
		t.tween_property(_next_btn, "scale", Vector2.ONE, 0.6).set_trans(Tween.TRANS_SINE)


# ---------- keep UI out from under the notch / status bar / home bar ----------

func _apply_safe_area() -> void:
	var win := DisplayServer.window_get_size()
	var safe := DisplayServer.get_display_safe_area()
	var vp := get_viewport().get_visible_rect().size
	if win.y <= 0 or safe.size.y <= 0:
		return
	var k := vp.y / float(win.y)
	_safe_top = max(0.0, safe.position.y * k)
	_safe_bottom = max(0.0, (win.y - safe.end.y) * k)
	if "--notch" in OS.get_cmdline_user_args():
		_safe_top = 110.0   # preview an iPhone notch on PC
		_safe_bottom = 60.0
	elif OS.has_feature("ios") and _safe_top < 1.0:
		_safe_top = 40.0   # fallback if the phone doesn't report it
	if _topbar:
		var sb: StyleBoxFlat = _topbar.get_theme_stylebox("panel").duplicate()
		sb.content_margin_top = 20 + _safe_top
		_topbar.add_theme_stylebox_override("panel", sb)
		_topbar.offset_bottom = 120 + _safe_top
	if _hud_top:
		_hud_top.offset_top = max(40.0, _safe_top + 10.0)
	if _boss_tag:
		_boss_tag.offset_top = 128 + _safe_top
	if _boss_bar:
		_boss_bar.offset_top = 166 + _safe_top
		_boss_bar.offset_bottom = 186 + _safe_top
	if _side_col:
		_side_col.offset_top = 140 + _safe_top
	if _shop_box:
		_shop_box.offset_top = 50 + _safe_top
		_shop_box.offset_bottom = -40 - _safe_bottom
	if _dock:
		var db: StyleBoxFlat = _dock.get_theme_stylebox("panel").duplicate()
		db.content_margin_bottom = 20 + _safe_bottom
		_dock.add_theme_stylebox_override("panel", db)
		_dock.offset_top = -290 - _safe_bottom

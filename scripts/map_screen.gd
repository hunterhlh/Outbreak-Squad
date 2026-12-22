extends Control
## The campaign world map: a tall tactical map you scroll through, from the coast (bottom)
## up to Ground Zero (top). Drawn entirely in code.

signal city_tapped(id: String)

const MAP_W := 720.0
const MAP_H := 2100.0
const MARGIN_TOP := 140.0     # room for the top bar
const MARGIN_BOTTOM := 260.0  # room for the bottom dock

const C_OCEAN_TOP := Color("0b1a22")
const C_OCEAN_BOT := Color("06121a")
const C_LAND := Color("1e2a1f")
const C_LAND_EDGE := Color("3b4a33")
const C_GRID := Color(0.6, 0.9, 0.7, 0.05)
const C_INFECTED := Color("ff3b30")
const C_FREE := Color("4cd964")
const C_LOCKED := Color("5a6068")
const C_ROAD := Color("f2c12e")

var font: Font
var _land: PackedVector2Array
var _islands: Array[PackedVector2Array] = []
var _t := 0.0
var _pressed_at := Vector2.ZERO
var highlight := ""  # city that just got liberated (plays a flash)
var _highlight_t := 0.0


func _ready() -> void:
	custom_minimum_size = Vector2(MAP_W, MAP_H)
	mouse_filter = Control.MOUSE_FILTER_PASS
	_make_land()


func _make_land() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1337
	var noise := FastNoiseLite.new()
	noise.seed = 9
	noise.frequency = 0.012
	_land = PackedVector2Array()
	# trace a rough continent shape with a noisy coastline
	var steps := 160
	for i in steps:
		var a := TAU * i / steps
		var c := Vector2(MAP_W * 0.5, MAP_H * 0.5)
		var r := Vector2(MAP_W * 0.47, MAP_H * 0.46)
		var p := c + Vector2(cos(a) * r.x, sin(a) * r.y)
		var n := noise.get_noise_2d(p.x, p.y)
		p += (p - c).normalized() * n * 90.0
		p.x = clamp(p.x, 18.0, MAP_W - 18.0)
		_land.append(p)
	for k in 5:
		var center := Vector2(rng.randf_range(40, MAP_W - 40), rng.randf_range(200, MAP_H - 200))
		center.x = 30.0 if k % 2 == 0 else MAP_W - 30.0
		var isl := PackedVector2Array()
		var rr := rng.randf_range(18, 34)
		for i in 14:
			var a := TAU * i / 14
			isl.append(center + Vector2(cos(a), sin(a)) * rr * rng.randf_range(0.7, 1.2))
		_islands.append(isl)


func city_pos(c: Dictionary) -> Vector2:
	var usable := MAP_H - MARGIN_TOP - MARGIN_BOTTOM
	return Vector2(c.x * MAP_W, MARGIN_TOP + c.y * usable)


func flash_city(id: String) -> void:
	highlight = id
	_highlight_t = 0.0


func _process(delta: float) -> void:
	_t += delta
	_highlight_t += delta
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_pressed_at = event.position
		elif event.position.distance_to(_pressed_at) < 18.0:  # a tap, not a scroll
			var best := ""
			var best_d := 70.0
			for c in Campaign.CITIES:
				var d := city_pos(c).distance_to(event.position)
				if d < best_d:
					best_d = d
					best = c.id
			if best != "":
				city_tapped.emit(best)


func _draw() -> void:
	# ocean
	draw_rect(Rect2(0, 0, MAP_W, MAP_H), C_OCEAN_BOT)
	for i in 12:  # soft vertical gradient
		var y := MAP_H * i / 12.0
		draw_rect(Rect2(0, y, MAP_W, MAP_H / 12.0 + 1), C_OCEAN_TOP.lerp(C_OCEAN_BOT, i / 12.0))
	# land with an edge glow
	for isl in _islands:
		draw_colored_polygon(isl, C_LAND)
		draw_polyline(isl + PackedVector2Array([isl[0]]), C_LAND_EDGE, 2.0, true)
	draw_colored_polygon(_land, C_LAND)
	var edge := _land.duplicate()
	edge.append(_land[0])
	draw_polyline(edge, C_LAND_EDGE, 3.0, true)
	draw_polyline(edge, Color(C_LAND_EDGE, 0.25), 9.0, true)
	# region tints (the north is colder, the hive is red)
	_region_band(0.0, 0.14, Color(0.6, 0.1, 0.1, 0.10))
	_region_band(0.14, 0.38, Color(0.6, 0.75, 0.9, 0.05))
	_region_band(0.38, 0.66, Color(0.7, 0.55, 0.3, 0.04))
	# tactical grid
	var g := 60.0
	var x := 0.0
	while x < MAP_W:
		draw_line(Vector2(x, 0), Vector2(x, MAP_H), C_GRID, 1.0)
		x += g
	var y := 0.0
	while y < MAP_H:
		draw_line(Vector2(0, y), Vector2(MAP_W, y), C_GRID, 1.0)
		y += g
	# region names
	_region_label("THE HIVE", 0.03)
	_region_label("THE NORTH", 0.2)
	_region_label("HEARTLAND", 0.5)
	_region_label("THE COAST", 0.8)
	# infection clouds around infected cities
	for c in Campaign.CITIES:
		if not Campaign.is_liberated(c.id):
			var p := city_pos(c)
			var pulse := 0.5 + 0.5 * sin(_t * 1.5 + p.y)
			for r in [90.0, 65.0, 42.0]:
				draw_circle(p, r + pulse * 6.0, Color(C_INFECTED, 0.035))
	# roads
	for c in Campaign.CITIES:
		for nid in c.next:
			var n := Campaign.city(nid)
			var a := city_pos(c)
			var b := city_pos(n)
			var both_free: bool = Campaign.is_liberated(c.id) and Campaign.is_liberated(nid)
			var open: bool = Campaign.is_liberated(c.id) or Campaign.is_unlocked(nid)
			if both_free:
				draw_line(a, b, Color(C_FREE, 0.55), 4.0, true)
			elif open:
				_dashed(a, b, Color(C_ROAD, 0.75), 4.0, 14.0, _t * 30.0)
			else:
				_dashed(a, b, Color(C_LOCKED, 0.4), 3.0, 10.0, 0.0)
	# cities
	for c in Campaign.CITIES:
		_draw_city(c)


func _region_band(y0: float, y1: float, col: Color) -> void:
	var usable := MAP_H - MARGIN_TOP - MARGIN_BOTTOM
	draw_rect(Rect2(0, MARGIN_TOP + y0 * usable, MAP_W, (y1 - y0) * usable), col)


func _region_label(text: String, y: float) -> void:
	if not font:
		return
	var usable := MAP_H - MARGIN_TOP - MARGIN_BOTTOM
	var py := MARGIN_TOP + y * usable
	draw_string(font, Vector2(24, py), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 30, Color(1, 1, 1, 0.12))


func _dashed(a: Vector2, b: Vector2, col: Color, w: float, dash: float, offset: float) -> void:
	var length := a.distance_to(b)
	var dir := (b - a) / length
	var s := fmod(offset, dash * 2.0) - dash * 2.0
	while s < length:
		var s0: float = max(s, 0.0)
		var s1: float = min(s + dash, length)
		if s1 > s0:
			draw_line(a + dir * s0, a + dir * s1, col, w, true)
		s += dash * 2.0


func _draw_city(c: Dictionary) -> void:
	var p := city_pos(c)
	var free := Campaign.is_liberated(c.id)
	var open := Campaign.is_unlocked(c.id)
	var col := C_FREE if free else (C_INFECTED if open else C_LOCKED)
	var is_frontier := open and not free
	# glow + ring
	if is_frontier:
		var pulse := 0.5 + 0.5 * sin(_t * 4.0)
		draw_circle(p, 34.0 + pulse * 8.0, Color(col, 0.18))
		draw_arc(p, 40.0 + pulse * 10.0, 0, TAU, 48, Color(col, 0.6 - pulse * 0.5), 3.0, true)
	if c.id == highlight and _highlight_t < 2.5:
		var k := _highlight_t / 2.5
		draw_arc(p, 30.0 + k * 140.0, 0, TAU, 64, Color(C_FREE, 1.0 - k), 6.0, true)
	draw_circle(p, 26.0, Color(0.04, 0.05, 0.06, 0.95))
	draw_arc(p, 26.0, 0, TAU, 40, col, 4.0, true)
	if free:
		# check mark + stars for the best difficulty beaten
		draw_polyline(PackedVector2Array([p + Vector2(-11, 1), p + Vector2(-3, 9), p + Vector2(12, -8)]), col, 5.0, true)
		var stars := Campaign.best(c.id) + 1
		for i in 3:
			_star(p + Vector2(-26 + i * 26, 40), 9.0, Color("ffd43b") if i < stars else Color(1, 1, 1, 0.15))
	elif open:
		# infected: biohazard-ish skull
		draw_circle(p + Vector2(0, -3), 11.0, col)
		draw_rect(Rect2(p + Vector2(-7, 4), Vector2(14, 8)), col)
		draw_circle(p + Vector2(-4, -4), 3.5, Color.BLACK)
		draw_circle(p + Vector2(4, -4), 3.5, Color.BLACK)
	else:
		# padlock
		draw_arc(p + Vector2(0, -5), 7.0, PI, TAU, 12, col, 3.0, true)
		draw_rect(Rect2(p + Vector2(-10, -4), Vector2(20, 15)), col)
	if font:
		var name_col := Color(1, 1, 1, 0.95) if open else Color(1, 1, 1, 0.4)
		var w := font.get_string_size(c.name, HORIZONTAL_ALIGNMENT_LEFT, -1, 26).x
		var ty := 60.0 if free else 52.0
		draw_string_outline(font, p + Vector2(-w / 2.0, ty + 6), c.name, HORIZONTAL_ALIGNMENT_LEFT, -1, 26, 6, Color(0, 0, 0, 0.8))
		draw_string(font, p + Vector2(-w / 2.0, ty + 6), c.name, HORIZONTAL_ALIGNMENT_LEFT, -1, 26, name_col)
		if open and not free:
			var tag := "THREAT %d" % c.base
			var tw := font.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 18).x
			draw_string(font, p + Vector2(-tw / 2.0, ty + 28), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 18, Color(col, 0.9))


func _star(c: Vector2, r: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in 10:
		var a := -PI / 2.0 + TAU * i / 10.0
		var rr := r if i % 2 == 0 else r * 0.45
		pts.append(c + Vector2(cos(a), sin(a)) * rr)
	draw_colored_polygon(pts, col)


## Where the map should scroll to so the next city to clear is in view.
func frontier_y() -> float:
	var best_y := MAP_H
	for c in Campaign.CITIES:
		if Campaign.is_unlocked(c.id) and not Campaign.is_liberated(c.id):
			best_y = min(best_y, city_pos(c).y)
	if best_y == MAP_H:
		best_y = city_pos(Campaign.CITIES[-1]).y
	return best_y

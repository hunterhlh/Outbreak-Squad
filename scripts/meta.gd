extends Node
## "Come back tomorrow" systems — the stuff that turns a fun game into a daily habit.
##   - Daily Supply Drop: a 7-day login calendar. Day 7 is a big cache. Miss a day and the streak resets.
##   - Daily Orders: 3 small missions that change every day, plus a bonus for finishing all 3.
##   - Supply Crate: free every few hours, or open it early by watching an ad.
##   - Free coins for an ad in the shop (a few per day).
## All rewards scale with how far into the campaign the player is, so they never feel worthless.

signal order_done(text: String)
signal changed

const DAILY_MULT := [1.0, 1.5, 2.0, 2.5, 3.0, 4.0, 8.0]
const CRATE_HOURS := 4.0
const CRATE_ADS_PER_DAY := 3
const SHOP_ADS_PER_DAY := 5

# kind, text (%d = target), targets per difficulty tier
const ORDER_POOL := [
	{"kind": "kills",     "text": "Kill %d zombies",            "targets": [150, 300, 600]},
	{"kind": "districts", "text": "Secure %d district{s}",        "targets": [2, 3, 5]},
	{"kind": "gates",     "text": "Run through %d green gate{s}", "targets": [8, 15, 25]},
	{"kind": "boss",      "text": "Defeat %d Alpha",            "targets": [1, 1, 2]},
	{"kind": "upgrade",   "text": "Buy %d upgrade{s}",            "targets": [1, 2, 3]},
	{"kind": "hard",      "text": "Secure %d district{s} on HARD", "targets": [1, 1, 2]},
	{"kind": "peak",      "text": "Grow your squad to %d",      "targets": [40, 80, 150]},
]


func _ready() -> void:
	_roll_day()


# ---------------- helpers ----------------

func today() -> String:
	return Time.get_date_string_from_system()


func _day_number(date: String) -> int:
	if date == "":
		return -99999
	var d := Time.get_unix_time_from_datetime_string(date + "T00:00:00")
	return int(d / 86400)


func now() -> float:
	return Time.get_unix_time_from_system()


func _m() -> Dictionary:
	if not Save.data.has("meta"):
		Save.data.meta = {}
	var m: Dictionary = Save.data.meta
	for k in {"daily_last": "", "daily_streak": 0, "orders_day": "", "orders": [], "orders_bonus": false,
			"crate_at": 0.0, "ads_day": "", "crate_ads": 0, "shop_ads": 0}:
		if not m.has(k):
			m[k] = {"daily_last": "", "daily_streak": 0, "orders_day": "", "orders": [], "orders_bonus": false,
				"crate_at": 0.0, "ads_day": "", "crate_ads": 0, "shop_ads": 0}[k]
	return m


## Base reward unit: grows as you liberate cities so rewards keep mattering.
func unit() -> int:
	return 80 + 55 * Campaign.liberated_count()


func _tier() -> int:
	var n := Campaign.liberated_count()
	return 0 if n < 4 else (1 if n < 9 else 2)


func _roll_day() -> void:
	var m := _m()
	var t := today()
	if m.ads_day != t:
		m.ads_day = t
		m.crate_ads = 0
		m.shop_ads = 0
	if m.orders_day != t:
		m.orders_day = t
		m.orders_bonus = false
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(t)
		var pool := ORDER_POOL.duplicate()
		var list := []
		for i in 3:
			var o: Dictionary = pool.pop_at(rng.randi_range(0, pool.size() - 1))
			var target: int = o.targets[_tier()]
			list.append({"kind": o.kind, "text": (o.text % target).replace("{s}", "" if target == 1 else "s"), "target": target, "prog": 0, "claimed": false})
		m.orders = list
	if float(m.crate_at) <= 0.0:
		m.crate_at = now()  # first crate is ready right away


# ---------------- daily supply drop ----------------

func daily_available() -> bool:
	_roll_day()
	return _m().daily_last != today()


## Which calendar day (0-6) you'd claim today.
func daily_index() -> int:
	var m := _m()
	if not daily_available():
		return (int(m.daily_streak) - 1) % 7
	var gap := _day_number(today()) - _day_number(m.daily_last)
	var streak := int(m.daily_streak) if gap == 1 else 0
	return streak % 7


func daily_reward(i: int) -> int:
	return int(round(unit() * 1.2 * DAILY_MULT[i] / 5.0) * 5)


func claim_daily(mult: int) -> int:
	if not daily_available():
		return 0
	var m := _m()
	var i := daily_index()
	var gap := _day_number(today()) - _day_number(m.daily_last)
	m.daily_streak = (int(m.daily_streak) + 1) if gap == 1 else 1
	m.daily_last = today()
	var amt := daily_reward(i) * mult
	Save.add_coins(amt)
	changed.emit()
	return amt


# ---------------- daily orders ----------------

func orders() -> Array:
	_roll_day()
	return _m().orders


func track(kind: String, n := 1) -> void:
	_roll_day()
	for o in _m().orders:
		if o.kind != kind or bool(o.claimed):
			continue
		var was_done := int(o.prog) >= int(o.target)
		if kind == "peak":
			o.prog = max(int(o.prog), n)
		else:
			o.prog = int(o.prog) + n
		if not was_done and int(o.prog) >= int(o.target):
			order_done.emit(o.text)
	changed.emit()


func order_reward() -> int:
	return int(round(unit() * 1.5 / 5.0) * 5)


func bonus_reward() -> int:
	return int(round(unit() * 5.0 / 5.0) * 5)


func claim_order(i: int) -> int:
	var o: Dictionary = orders()[i]
	if bool(o.claimed) or int(o.prog) < int(o.target):
		return 0
	o.claimed = true
	Save.add_coins(order_reward())
	changed.emit()
	return order_reward()


func bonus_ready() -> bool:
	if bool(_m().orders_bonus):
		return false
	for o in orders():
		if not bool(o.claimed):
			return false
	return true


func claim_bonus() -> int:
	if not bonus_ready():
		return 0
	_m().orders_bonus = true
	Save.add_coins(bonus_reward())
	changed.emit()
	return bonus_reward()


func orders_claimable() -> int:
	var n := 0
	for o in orders():
		if not bool(o.claimed) and int(o.prog) >= int(o.target):
			n += 1
	return n + (1 if bonus_ready() else 0)


# ---------------- supply crate ----------------

func crate_seconds_left() -> float:
	_roll_day()
	return max(0.0, float(_m().crate_at) - now())


func crate_ready() -> bool:
	return crate_seconds_left() <= 0.0


func crate_ads_left() -> int:
	_roll_day()
	return CRATE_ADS_PER_DAY - int(_m().crate_ads)


## Opens the crate. Returns coins. Random roll so it feels like a surprise.
func open_crate(with_ad: bool) -> int:
	var m := _m()
	if with_ad:
		m.crate_ads = int(m.crate_ads) + 1
	var roll := randf()
	var mult := 1.0
	if roll > 0.95:
		mult = 4.0     # jackpot
	elif roll > 0.75:
		mult = 2.0
	var amt := int(round(unit() * randf_range(0.8, 1.3) * mult / 5.0) * 5)
	m.crate_at = now() + CRATE_HOURS * 3600.0
	Save.add_coins(amt)
	changed.emit()
	return amt


func fmt_time(sec: float) -> String:
	var s := int(sec)
	if s >= 3600:
		return "%dh %02dm" % [s / 3600, (s % 3600) / 60]
	return "%dm %02ds" % [s / 60, s % 60]


# ---------------- free coins (shop) ----------------

func shop_ads_left() -> int:
	_roll_day()
	return SHOP_ADS_PER_DAY - int(_m().shop_ads)


func shop_ad_reward() -> int:
	return int(round(unit() * 0.9 / 5.0) * 5)


func claim_shop_ad() -> int:
	_m().shop_ads = int(_m().shop_ads) + 1
	Save.add_coins(shop_ad_reward())
	changed.emit()
	return shop_ad_reward()


## Anything on the map with a red dot?
func anything_to_claim() -> bool:
	return daily_available() or orders_claimable() > 0 or crate_ready()

extends Node
## Local push notifications ("Cedar Falls needs you, Commander").
## Nothing goes through a server: every time the player leaves the app we cancel the old
## reminders and schedule fresh ones from what's going on in their game right now.
## Quiet hours: nothing lands between 9pm and 10am local time.
## Uses the Notification Scheduler plugin (addons/ + ios/plugins/). On PC/headless this does nothing.

const IDS := [101, 102, 103, 104, 105, 106]
const QUIET_START := 21   # 9pm
const QUIET_END := 10     # 10am

var _ns: Node = null
var _ready_ok := false


func _ready() -> void:
	if not (OS.has_feature("ios") or OS.has_feature("android")):
		return
	if not Engine.has_singleton("NotificationSchedulerPlugin"):
		return
	_ns = load("res://addons/NotificationSchedulerPlugin/NotificationScheduler.gd").new()
	add_child(_ns)
	_ns.initialization_completed.connect(_on_init)
	_ns.post_notifications_permission_granted.connect(func(_p): reschedule())
	_ns.initialize()


func _on_init() -> void:
	_ready_ok = true
	if OS.has_feature("android"):
		var ch = load("res://addons/NotificationSchedulerPlugin/model/NotificationChannel.gd").new()
		ch.set_id("outbreak").set_name("Squad alerts").set_description("Crates, daily drops and the war effort")
		_ns.create_notification_channel(ch)
	_ns.set_badge_count(0)
	reschedule()


func enabled() -> bool:
	return bool(Save.data.settings.get("notify", true))


func available() -> bool:
	return _ns != null and _ready_ok


func has_permission() -> bool:
	return available() and _ns.has_post_notifications_permission()


## Shows the system "Allow notifications?" box. Only call after our own friendly ask.
func request_permission() -> void:
	Save.data.notify_asked = true
	Save.save_game()
	if available():
		_ns.request_post_notifications_permission()


## Should we show our own "want alerts?" popup now? Only once, after they're hooked.
func should_ask() -> bool:
	return available() and not bool(Save.data.get("notify_asked", false)) and not has_permission() \
		and Campaign.liberated_count() >= 1


# ---------------- leaving / coming back ----------------

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_WM_CLOSE_REQUEST:
		Save.save_game()
		reschedule()
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		if available():
			_ns.set_badge_count(0)
		reschedule()


func reschedule() -> void:
	if not available():
		return
	for id in IDS:
		_ns.cancel(id)
	if not enabled() or not has_permission():
		return
	for n in plan():
		var d = load("res://addons/NotificationSchedulerPlugin/model/NotificationData.gd").new()
		d.set_id(n.id).set_channel_id("outbreak").set_title(n.title).set_content(n.body).set_delay(int(n.delay)).set_badge_count(1)
		_ns.schedule(d)


# ---------------- what to send ----------------

## The next city on the map (the one they should go liberate).
func frontier_name() -> String:
	for c in Campaign.CITIES:
		if Campaign.is_unlocked(c.id) and not Campaign.is_liberated(c.id):
			return String(c.name).capitalize()
	return "The wasteland"


## List of {id, delay (seconds from now), title, body}. Pure logic so it can be tested on PC.
func plan() -> Array:
	var out := []
	var city := frontier_name()
	var now := Time.get_unix_time_from_system()
	var rng := RandomNumberGenerator.new()
	rng.seed = int(now / 86400)

	# 1) crate ready (only if it's a while away, otherwise they'll still be playing)
	var crate_in := Meta.crate_seconds_left()
	if crate_in > 20 * 60:
		out.append(_n(101, crate_in, "Supply crate landed 📦", ["A fresh crate just dropped at base. Could be a jackpot.", "Supplies are in. Grab your crate before the horde does."]))

	# 2) daily drop tomorrow, early evening (protects the streak)
	var streak_day := (Meta.daily_index() + (0 if Meta.daily_available() else 1)) % 7 + 1
	var tomorrow_6pm := _next_local_hour(18, 1)
	out.append(_n(102, tomorrow_6pm - now, "Day %d supply drop is ready" % streak_day,
		["Don't break your streak, Commander. Day %d rewards are waiting." % streak_day if streak_day < 7 else "DAY 7: the big supply cache is waiting. Don't miss it!"]))

	# 3-6) "come back" ladder if they don't open the app
	out.append(_n(103, 50 * 3600, "%s needs you!" % city, [
		"The horde is pushing into %s. Your squad is standing by." % city,
		"Survivors in %s are calling for backup, Commander." % city,
		"Radio check from %s: 'We can't hold much longer.'" % city]))
	out.append(_n(104, 3 * 86400, "The infection is spreading ☣️", [
		"Zombies are spilling out of %s. Only your squad can stop it." % city,
		"Outbreak levels rising near %s. Deploy now?" % city]))
	out.append(_n(105, 7 * 86400, "Your squad is waiting, Commander", [
		"It's been a week. Bonus supplies are waiting at base.",
		"The zone needs you. Your squad hasn't moved without you."]))
	out.append(_n(106, 14 * 86400, "Still out there, Commander?", [
		"%s is almost lost. One more push could turn it around." % city]))

	# never in the middle of the night
	for n in out:
		n.delay = _avoid_quiet(now, float(n.delay))
		n.body = n.body[rng.randi_range(0, n.body.size() - 1)]
	# at most one alert per 6 hours, so it never feels spammy
	out.sort_custom(func(a, b): return a.delay < b.delay)
	var kept := []
	for n in out:
		if kept.is_empty() or n.delay - kept[-1].delay >= 6 * 3600:
			kept.append(n)
	return kept


func _n(id: int, delay: float, title: String, bodies: Array) -> Dictionary:
	return {"id": id, "delay": delay, "title": title, "body": bodies}


func _bias_sec() -> int:
	return int(Time.get_time_zone_from_system().get("bias", 0)) * 60


## Unix time of the next HH:00 local, `days_ahead` days from today.
func _next_local_hour(hour: int, days_ahead: int) -> float:
	var local := Time.get_unix_time_from_system() + _bias_sec()
	var day_start: float = floor(local / 86400.0) * 86400.0
	return day_start + days_ahead * 86400.0 + hour * 3600.0 - _bias_sec()


func _avoid_quiet(now: float, delay: float) -> float:
	var when_local := now + delay + _bias_sec()
	var hour := int(fposmod(when_local, 86400.0) / 3600.0)
	if hour >= QUIET_START:
		when_local += (24 - hour + QUIET_END) * 3600.0 - fposmod(when_local, 3600.0)
	elif hour < QUIET_END:
		when_local += (QUIET_END - hour) * 3600.0 - fposmod(when_local, 3600.0)
	return max(60.0, when_local - _bias_sec() - now)

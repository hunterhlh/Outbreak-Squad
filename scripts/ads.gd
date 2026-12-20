extends Node
## Every ad and purchase in the game goes through this file.
## Right now these are FAKE (a gray "ad" screen for a second) so you can test the flow.
## Later we swap the insides for the real AdMob plugin + store billing, and nothing else changes.

const INTERSTITIAL_EVERY := 3       # show a full-screen ad every N completed levels...
const INTERSTITIAL_FROM_LEVEL := 4  # ...but never before this level (let people get hooked first)
const INTERSTITIAL_MIN_GAP_SEC := 90

var _last_interstitial_ms := -1000000
var _overlay: CanvasLayer


## Rewarded ad: player chooses to watch, gets a reward. on_done gets true if they finished it.
func show_rewarded(on_done: Callable) -> void:
	await _fake_ad("Rewarded ad\n(placeholder)")
	on_done.call(true)


## Called after each level win. Decides by itself whether to show a full-screen ad.
func level_finished(level_num: int) -> void:
	if Save.data.remove_ads:
		return
	Save.data.levels_since_ad = int(Save.data.levels_since_ad) + 1
	var gap_ok := Time.get_ticks_msec() - _last_interstitial_ms > INTERSTITIAL_MIN_GAP_SEC * 1000
	if level_num >= INTERSTITIAL_FROM_LEVEL and int(Save.data.levels_since_ad) >= INTERSTITIAL_EVERY and gap_ok:
		Save.data.levels_since_ad = 0
		_last_interstitial_ms = Time.get_ticks_msec()
		await _fake_ad("Interstitial ad\n(placeholder)")
	Save.save_game()


## In-app purchase: remove ads. TODO: real Google Play / App Store billing.
func buy_remove_ads(on_done: Callable) -> void:
	await _fake_ad("Store purchase\n(placeholder)")
	Save.data.remove_ads = true
	Save.save_game()
	on_done.call(true)


func _fake_ad(text: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	_overlay = CanvasLayer.new()
	_overlay.layer = 100
	var bg := ColorRect.new()
	bg.color = Color(0.15, 0.15, 0.15, 0.97)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	var lbl := Label.new()
	lbl.text = text
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.set_anchors_preset(Control.PRESET_FULL_RECT)
	lbl.add_theme_font_size_override("font_size", 44)
	bg.add_child(lbl)
	_overlay.add_child(bg)
	get_tree().root.add_child(_overlay)
	await get_tree().create_timer(1.2).timeout
	_overlay.queue_free()

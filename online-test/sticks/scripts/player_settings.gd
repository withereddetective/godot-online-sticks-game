extends Node

const SETTINGS_PATH: String = "user://player_settings.cfg"
const ACTION_DEFAULTS: Dictionary = {
	"attack_left": KEY_Q,
	"attack_right": KEY_W,
	"target_left": KEY_O,
	"target_right": KEY_P,
	"target_other_hand": KEY_E,
	"split_increase": KEY_UP,
	"split_decrease": KEY_DOWN,
	"split": KEY_CTRL,
	"rollback": KEY_SPACE,
	"chat": KEY_ENTER,
	"forfeit": KEY_ALT,
}
const ACTION_LOCATION_DEFAULTS: Dictionary = {
	"split": KEY_LOCATION_RIGHT,
	"forfeit": KEY_LOCATION_RIGHT,
}

var volume: float = 1.0
var player_color: Color = Color.WHITE
var keybinds: Dictionary = ACTION_DEFAULTS.duplicate()
var key_locations: Dictionary = {}


func _ready() -> void:
	for action: String in ACTION_DEFAULTS:
		key_locations[action] = int(ACTION_LOCATION_DEFAULTS.get(action, KEY_LOCATION_UNSPECIFIED))
	_load()
	_apply_volume()


func get_key(action: String) -> int:
	return int(keybinds.get(action, ACTION_DEFAULTS.get(action, 0)))


func get_key_location(action: String) -> int:
	return int(key_locations.get(action, KEY_LOCATION_UNSPECIFIED))


func set_key(action: String, keycode: int, location: int) -> String:
	if not ACTION_DEFAULTS.has(action):
		return "Unknown action."
	for other_action: String in keybinds:
		if (
			other_action != action
			and int(keybinds[other_action]) == keycode
			and get_key_location(other_action) == location
		):
			return "%s is already assigned." % OS.get_keycode_string(keycode)
	keybinds[action] = keycode
	key_locations[action] = location
	_save()
	return ""


func set_volume(value: float) -> void:
	volume = clampf(value, 0.0, 1.0)
	_apply_volume()
	_save()


func set_player_color(value: Color) -> void:
	player_color = value
	_save()


func event_matches(action: String, event: InputEvent) -> bool:
	if not event is InputEventKey:
		return false
	var key_event: InputEventKey = event as InputEventKey
	return (
		key_event.pressed
		and not key_event.echo
		and key_event.keycode == get_key(action)
		and key_event.location == get_key_location(action)
	)


func _apply_volume() -> void:
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(volume, 0.0001)))
	AudioServer.set_bus_mute(0, is_zero_approx(volume))


func _load() -> void:
	var config := ConfigFile.new()
	var error: Error = config.load(SETTINGS_PATH)
	if error == ERR_FILE_NOT_FOUND:
		_save()
		return
	if error != OK:
		push_error("Could not load player settings: %s" % error_string(error))
		return
	volume = clampf(float(config.get_value("audio", "volume", 1.0)), 0.0, 1.0)
	var stored_color: String = str(config.get_value("player", "color", "#ffffff"))
	player_color = Color.from_string("#" + stored_color.trim_prefix("#"), Color.WHITE)
	var saved_keys: Dictionary = {}
	var saved_locations: Dictionary = {}
	var assigned_keys: Dictionary = {}
	for action: String in ACTION_DEFAULTS:
		var keycode: int = int(config.get_value("keybinds", action, ACTION_DEFAULTS[action]))
		var location: int = int(
			config.get_value(
				"keybinds",
				"%s_location" % action,
				ACTION_LOCATION_DEFAULTS.get(action, KEY_LOCATION_UNSPECIFIED)
			)
		)
		var signature: String = "%d:%d" % [keycode, location]
		if keycode > 0 and not assigned_keys.has(signature):
			saved_keys[action] = keycode
			saved_locations[action] = location
			assigned_keys[signature] = true
	for action: String in ACTION_DEFAULTS:
		if saved_keys.has(action):
			continue
		var default_key: int = int(ACTION_DEFAULTS[action])
		var default_location: int = int(
			ACTION_LOCATION_DEFAULTS.get(action, KEY_LOCATION_UNSPECIFIED)
		)
		var signature: String = "%d:%d" % [default_key, default_location]
		if assigned_keys.has(signature):
			for fallback_action: String in ACTION_DEFAULTS:
				var fallback_key: int = int(ACTION_DEFAULTS[fallback_action])
				var fallback_location: int = int(
					ACTION_LOCATION_DEFAULTS.get(fallback_action, KEY_LOCATION_UNSPECIFIED)
				)
				var fallback_signature: String = "%d:%d" % [fallback_key, fallback_location]
				if not assigned_keys.has(fallback_signature):
					default_key = fallback_key
					default_location = fallback_location
					signature = fallback_signature
					break
		saved_keys[action] = default_key
		saved_locations[action] = default_location
		assigned_keys[signature] = true
	keybinds = saved_keys
	key_locations = saved_locations


func _save() -> void:
	var config := ConfigFile.new()
	config.set_value("audio", "volume", volume)
	config.set_value("player", "color", "#" + player_color.to_html(false).trim_prefix("#"))
	for action: String in ACTION_DEFAULTS:
		config.set_value("keybinds", action, get_key(action))
		config.set_value("keybinds", "%s_location" % action, get_key_location(action))
	var error: Error = config.save(SETTINGS_PATH)
	if error != OK:
		push_error("Could not save player settings: %s" % error_string(error))

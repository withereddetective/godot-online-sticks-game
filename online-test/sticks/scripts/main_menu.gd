extends Control

@onready var main_buttons: VBoxContainer = $CenterContainer/VBoxContainer/MainButtons
@onready var host_menu: VBoxContainer = $CenterContainer/VBoxContainer/HostMenu
@onready var join_menu: VBoxContainer = $CenterContainer/VBoxContainer/JoinMenu
@onready var singleplayer_menu: VBoxContainer = $CenterContainer/VBoxContainer/SingleplayerMenu
@onready var settings_exact_five: CheckButton = $CenterContainer/VBoxContainer/HostMenu/SettingsButton1
@onready var settings_split_turn: CheckButton = $CenterContainer/VBoxContainer/HostMenu/SettingsButton2
@onready var settings_self_hit: CheckButton = $CenterContainer/VBoxContainer/HostMenu/SettingsButton3
@onready var singleplayer_exact_five: CheckButton = $CenterContainer/VBoxContainer/SingleplayerMenu/SettingsButton1
@onready var singleplayer_split_turn: CheckButton = $CenterContainer/VBoxContainer/SingleplayerMenu/SettingsButton2
@onready var singleplayer_self_hit: CheckButton = $CenterContainer/VBoxContainer/SingleplayerMenu/SettingsButton3
@onready var host_allow_swearing: CheckButton = $CenterContainer/VBoxContainer/HostMenu/AllowSwearing
@onready var singleplayer_allow_swearing: CheckButton = $CenterContainer/VBoxContainer/SingleplayerMenu/AllowSwearing
@onready var ai_difficulty: OptionButton = $CenterContainer/VBoxContainer/SingleplayerMenu/AIDifficulty
@onready var ai_first: CheckButton = $CenterContainer/VBoxContainer/SingleplayerMenu/AIFirst
@onready var host_color: Button = $CenterContainer/VBoxContainer/HostMenu/PlayerColorPicker
@onready var join_color: Button = $CenterContainer/VBoxContainer/JoinMenu/PlayerColorPicker
@onready var singleplayer_color: Button = $CenterContainer/VBoxContainer/SingleplayerMenu/PlayerColorPicker
@onready var host_name_input: LineEdit = $CenterContainer/VBoxContainer/HostMenu/NameInput
@onready var host_port_input: SpinBox = $CenterContainer/VBoxContainer/HostMenu/PortInput
@onready var join_name_input: LineEdit = $CenterContainer/VBoxContainer/JoinMenu/NameInput
@onready var address_input: LineEdit = $CenterContainer/VBoxContainer/JoinMenu/AddressInput
@onready var join_port_input: SpinBox = $CenterContainer/VBoxContainer/JoinMenu/PortInput
@onready var status_label: Label = $CenterContainer/VBoxContainer/StatusLabel

var settings_menu: VBoxContainer
var settings_error_label: Label
var keybind_buttons: Dictionary = {}
var key_capture_action: String = ""
var color_picker_window: Window


func _ready() -> void:
	host_color.pressed.connect(_open_color_picker)
	join_color.pressed.connect(_open_color_picker)
	singleplayer_color.pressed.connect(_open_color_picker)
	_update_color_button_labels()
	ai_difficulty.add_item("Easy")
	ai_difficulty.add_item("Medium")
	ai_difficulty.add_item("Hard")
	ai_difficulty.select(0)
	$CenterContainer/VBoxContainer/MainButtons/HostButton.pressed.connect(_show_host_menu)
	$CenterContainer/VBoxContainer/MainButtons/JoinButton.pressed.connect(_show_join_menu)
	$CenterContainer/VBoxContainer/MainButtons/SingleplayerButton.pressed.connect(_show_singleplayer_menu)
	$CenterContainer/VBoxContainer/HostMenu/BeginButton.pressed.connect(_on_host_pressed)
	$CenterContainer/VBoxContainer/HostMenu/BackButton.pressed.connect(_show_main_menu)
	$CenterContainer/VBoxContainer/JoinMenu/JoinButton.pressed.connect(_on_join_pressed)
	$CenterContainer/VBoxContainer/JoinMenu/BackButton.pressed.connect(_show_main_menu)
	$CenterContainer/VBoxContainer/SingleplayerMenu/BeginButton.pressed.connect(_on_singleplayer_pressed)
	$CenterContainer/VBoxContainer/SingleplayerMenu/BackButton.pressed.connect(_show_main_menu)
	$FooterButtons/SettingsButton.pressed.connect(_show_settings)
	$FooterButtons/CreditsButton.pressed.connect(_show_credits)
	_build_settings_menu()


func _unhandled_key_input(event: InputEvent) -> void:
	if key_capture_action.is_empty() or not event is InputEventKey or not event.pressed or event.echo:
		return
	var keycode: int = (event as InputEventKey).keycode
	if keycode <= 0:
		return
	if keycode == KEY_ESCAPE:
		settings_error_label.text = ""
		key_capture_action = ""
		_update_keybind_button_texts()
		get_viewport().set_input_as_handled()
		return
	settings_error_label.text = PlayerSettings.set_key(
		key_capture_action,
		keycode,
		(event as InputEventKey).location
	)
	if settings_error_label.text.is_empty():
		_update_keybind_button(key_capture_action)
	key_capture_action = ""
	_update_keybind_button_texts()
	get_viewport().set_input_as_handled()


func _build_settings_menu() -> void:
	settings_menu = VBoxContainer.new()
	settings_menu.hide()
	settings_menu.add_theme_constant_override("separation", 8)
	$CenterContainer/VBoxContainer.add_child(settings_menu)
	var heading := Label.new()
	heading.text = "Settings"
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	settings_menu.add_child(heading)
	var volume_label := Label.new()
	volume_label.text = "Volume"
	settings_menu.add_child(volume_label)
	var volume_slider := HSlider.new()
	volume_slider.min_value = 0.0
	volume_slider.max_value = 1.0
	volume_slider.step = 0.01
	volume_slider.value = PlayerSettings.volume
	volume_slider.value_changed.connect(PlayerSettings.set_volume)
	settings_menu.add_child(volume_slider)
	var key_scroll := ScrollContainer.new()
	key_scroll.custom_minimum_size = Vector2(440, 350)
	key_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	settings_menu.add_child(key_scroll)
	var key_rows := VBoxContainer.new()
	key_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	key_scroll.add_child(key_rows)
	var action_labels: Dictionary = {
		"attack_left": "Select left hand",
		"attack_right": "Select right hand",
		"target_left": "Target opponent's left",
		"target_right": "Target opponent's right",
		"target_other_hand": "Open split / combine menu",
		"split_increase": "Increase split value",
		"split_decrease": "Decrease split value",
		"split": "Combine / split",
		"rollback": "Request rollback",
		"chat": "Enter chat",
		"forfeit": "Forfeit",
	}
	for action: String in action_labels:
		var row := HBoxContainer.new()
		key_rows.add_child(row)
		var label := Label.new()
		label.text = str(action_labels[action])
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(label)
		var button := Button.new()
		button.custom_minimum_size.x = 130
		button.pressed.connect(_begin_key_capture.bind(action))
		row.add_child(button)
		keybind_buttons[action] = button
		_update_keybind_button(action)
	settings_error_label = Label.new()
	settings_error_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	settings_menu.add_child(settings_error_label)
	var back_button := Button.new()
	back_button.text = "Back"
	back_button.pressed.connect(_show_main_menu)
	settings_menu.add_child(back_button)


func _begin_key_capture(action: String) -> void:
	key_capture_action = action
	settings_error_label.text = "Press a key to assign (Esc cancels)."
	keybind_buttons[action].text = "Press a key..."


func _update_keybind_button(action: String) -> void:
	if keybind_buttons.has(action):
		var key_name: String = OS.get_keycode_string(PlayerSettings.get_key(action))
		if PlayerSettings.get_key_location(action) == KEY_LOCATION_RIGHT:
			key_name = "Right %s" % key_name
		elif PlayerSettings.get_key_location(action) == KEY_LOCATION_LEFT:
			key_name = "Left %s" % key_name
		keybind_buttons[action].text = key_name


func _update_keybind_button_texts() -> void:
	for action: String in keybind_buttons:
		_update_keybind_button(action)


func _save_player_color(color: Color) -> void:
	PlayerSettings.set_player_color(color)
	_update_color_button_labels()


func _update_color_button_labels() -> void:
	var color_text: String = "#" + PlayerSettings.player_color.to_html(false).trim_prefix("#").to_upper()
	for button: Button in [host_color, join_color, singleplayer_color]:
		button.text = "Name color: %s" % color_text


func _open_color_picker() -> void:
	if color_picker_window != null:
		return
	color_picker_window = Window.new()
	color_picker_window.title = "Choose name color"
	color_picker_window.size = Vector2i(440, 560)
	color_picker_window.min_size = Vector2i(400, 440)
	color_picker_window.exclusive = true
	color_picker_window.close_requested.connect(_close_color_picker)
	var contents := VBoxContainer.new()
	contents.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	contents.add_theme_constant_override("separation", 8)
	color_picker_window.add_child(contents)
	var instructions := Label.new()
	instructions.text = "Scroll to see all color controls."
	instructions.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	contents.add_child(instructions)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	contents.add_child(scroll)
	var picker := ColorPicker.new()
	picker.color = PlayerSettings.player_color
	picker.custom_minimum_size = Vector2(400, 680)
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	picker.color_changed.connect(_save_player_color)
	scroll.add_child(picker)
	var close_button := Button.new()
	close_button.text = "Done"
	close_button.pressed.connect(_close_color_picker)
	contents.add_child(close_button)
	add_child(color_picker_window)
	color_picker_window.popup_centered()


func _close_color_picker() -> void:
	if color_picker_window == null:
		return
	color_picker_window.queue_free()
	color_picker_window = null


func _show_settings() -> void:
	main_buttons.hide()
	host_menu.hide()
	join_menu.hide()
	singleplayer_menu.hide()
	settings_menu.show()
	$FooterButtons.hide()
	status_label.text = ""


func _show_credits() -> void:
	var credits := AcceptDialog.new()
	credits.title = "Credits"
	credits.dialog_text = "Art by Colby\nMusic by Kevin MacLeod"
	add_child(credits)
	credits.confirmed.connect(credits.queue_free)
	credits.close_requested.connect(credits.queue_free)
	credits.popup_centered()


func _show_host_menu() -> void:
	main_buttons.hide()
	join_menu.hide()
	host_menu.show()
	status_label.text = ""


func _show_join_menu() -> void:
	main_buttons.hide()
	host_menu.hide()
	singleplayer_menu.hide()
	join_menu.show()
	status_label.text = ""


func _show_singleplayer_menu() -> void:
	main_buttons.hide()
	host_menu.hide()
	join_menu.hide()
	singleplayer_menu.show()
	status_label.text = ""


func _show_main_menu() -> void:
	host_menu.hide()
	join_menu.hide()
	singleplayer_menu.hide()
	key_capture_action = ""
	if settings_menu != null:
		settings_menu.hide()
	main_buttons.show()
	$FooterButtons.show()
	status_label.text = ""


func _on_host_pressed() -> void:
	if not _valid_port(host_port_input):
		return
	var settings: Dictionary = {
		"exact_five": settings_exact_five.button_pressed,
		"split_is_turn": settings_split_turn.button_pressed,
		"self_hit": settings_self_hit.button_pressed,
		"allow_swearing": host_allow_swearing.button_pressed,
	}
	if not SticksNetwork.start_host(
		int(host_port_input.value),
		settings,
		host_name_input.text.strip_edges(),
		PlayerSettings.player_color
	):
		status_label.text = "Could not start the server. Check the port and try again."
		return
	get_tree().change_scene_to_file("res://sticks/scenes/main_game.tscn")


func _on_join_pressed() -> void:
	if not _valid_port(join_port_input):
		return
	if address_input.text.strip_edges().is_empty():
		status_label.text = "Enter the host's IPv4 address."
		return
	if not SticksNetwork.start_client(
		address_input.text.strip_edges(),
		int(join_port_input.value),
		join_name_input.text.strip_edges(),
		PlayerSettings.player_color
	):
		status_label.text = "Could not start the client."
		return
	get_tree().change_scene_to_file("res://sticks/scenes/main_game.tscn")


func _on_singleplayer_pressed() -> void:
	LowLevelNetworkHandler.stop_network()
	SticksNetwork.is_host = false
	SticksNetwork.singleplayer = true
	SticksNetwork.singleplayer_settings = {
		"exact_five": singleplayer_exact_five.button_pressed,
		"split_is_turn": singleplayer_split_turn.button_pressed,
		"self_hit": singleplayer_self_hit.button_pressed,
		"allow_swearing": singleplayer_allow_swearing.button_pressed,
		"ai_difficulty": ["easy", "medium", "hard"][ai_difficulty.selected],
		"ai_go_first": ai_first.button_pressed,
	}
	SticksNetwork.local_player_name = ""
	SticksNetwork.local_player_color = "#" + PlayerSettings.player_color.to_html(false).trim_prefix("#")
	get_tree().change_scene_to_file("res://sticks/scenes/main_game.tscn")


func _valid_port(input: SpinBox) -> bool:
	if input.value < 1 or input.value > 65535:
		status_label.text = "Port must be between 1 and 65535."
		return false
	return true

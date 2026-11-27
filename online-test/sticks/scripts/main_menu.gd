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
@onready var host_name_input: LineEdit = $CenterContainer/VBoxContainer/HostMenu/NameInput
@onready var host_port_input: SpinBox = $CenterContainer/VBoxContainer/HostMenu/PortInput
@onready var join_name_input: LineEdit = $CenterContainer/VBoxContainer/JoinMenu/NameInput
@onready var address_input: LineEdit = $CenterContainer/VBoxContainer/JoinMenu/AddressInput
@onready var join_port_input: SpinBox = $CenterContainer/VBoxContainer/JoinMenu/PortInput
@onready var status_label: Label = $CenterContainer/VBoxContainer/StatusLabel


func _ready() -> void:
	$CenterContainer/VBoxContainer/MainButtons/HostButton.pressed.connect(_show_host_menu)
	$CenterContainer/VBoxContainer/MainButtons/JoinButton.pressed.connect(_show_join_menu)
	$CenterContainer/VBoxContainer/MainButtons/SingleplayerButton.pressed.connect(_show_singleplayer_menu)
	$CenterContainer/VBoxContainer/HostMenu/BeginButton.pressed.connect(_on_host_pressed)
	$CenterContainer/VBoxContainer/HostMenu/BackButton.pressed.connect(_show_main_menu)
	$CenterContainer/VBoxContainer/JoinMenu/JoinButton.pressed.connect(_on_join_pressed)
	$CenterContainer/VBoxContainer/JoinMenu/BackButton.pressed.connect(_show_main_menu)
	$CenterContainer/VBoxContainer/SingleplayerMenu/BeginButton.pressed.connect(_on_singleplayer_pressed)
	$CenterContainer/VBoxContainer/SingleplayerMenu/BackButton.pressed.connect(_show_main_menu)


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
	main_buttons.show()
	status_label.text = ""


func _on_host_pressed() -> void:
	if not _valid_port(host_port_input):
		return
	var settings: Dictionary = {
		"exact_five": settings_exact_five.button_pressed,
		"split_is_turn": settings_split_turn.button_pressed,
		"self_hit": settings_self_hit.button_pressed,
	}
	if not SticksNetwork.start_host(int(host_port_input.value), settings, host_name_input.text.strip_edges()):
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
		join_name_input.text.strip_edges()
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
	}
	get_tree().change_scene_to_file("res://sticks/scenes/main_game.tscn")


func _valid_port(input: SpinBox) -> bool:
	if input.value < 1 or input.value > 65535:
		status_label.text = "Port must be between 1 and 65535."
		return false
	return true

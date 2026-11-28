extends Control

const STICK_TEXTURES: Array[Texture2D] = [
	preload("res://assets/one_stick.png"),
	preload("res://assets/two_stick.png"),
	preload("res://assets/three_stick.png"),
	preload("res://assets/four_stick.png"),
]
const STICKS_AI = preload("res://sticks/scripts/sticks_ai.gd")
const MUSIC_TRACKS: Array[AudioStream] = [
	preload("res://assets/music/Kevin MacLeod Chee Zee Cave.mp3"),
	preload("res://assets/music/Kevin MacLeod Constance.mp3"),
	preload("res://assets/music/Kevin MacLeod Lightless Dawn.mp3"),
	preload("res://assets/music/Kevin MacLeod New Friendly.mp3"),
	preload("res://assets/music/Kevin MacLeod Shiny Tech.mp3"),
]
const CHAT_MODERATION_PATH: String = "res://sticks/data/chat_moderation.json"
const AI_RESPONSES_PATH: String = "res://sticks/data/ai_responses.json"
const HOST_PLAYER_ID: int = 256 # Outside ENet's 0-255 peer ID range.
const AI_PLAYER_ID: int = -1
const MAX_LOG_ENTRIES: int = 80
const MAX_CHAT_LENGTH: int = 200

var local_id: int = -1
var local_player: int = -1
var state: Dictionary = {}
var lobby_queue: Array[int] = []
var active_players: Array[int] = []
var player_names: Dictionary = {}
var player_colors: Dictionary = {}
var host_settings: Dictionary = {}
var selected_source: int = -1
var connection_closed: bool = false
var has_registered: bool = false
var next_player_number: int = 2
var turn_history: Array[Dictionary] = []
var rollback_snapshot: Dictionary = {}
var rollback_pending: bool = false
var rollback_available: bool = false
var rollback_requester_id: int = -1
var rollback_responder_id: int = -1
var rollback_denied_player_id: int = -1
var rollback_dialog_mode: String = ""
var event_log: Array[String] = []
var spectator_choices: Dictionary = {}
var latest_spectator_choice_player: int = -1
var last_preview_text: String = ""
var ui_built: bool = false
var event_log_scroll: ScrollContainer

var status_label: RichTextLabel
var lobby_label: RichTextLabel
var turn_label: RichTextLabel
var choice_label: RichTextLabel
var event_log_label: RichTextLabel
var chat_input: LineEdit
var player_labels: Array[RichTextLabel] = []
var hand_values: Array = [[], []]
var source_buttons: Array[Button] = []
var opponent_buttons: Array[Button] = []
var self_hit_buttons: Array[Button] = []
var split_left: SpinBox
var split_right_label: Label
var split_button: Button
var play_again_button: Button
var queue_button: Button
var rollback_button: Button
var forfeit_button: Button
var rollback_dialog: ConfirmationDialog
var menu_button: Button
var music_player: AudioStreamPlayer
var music_track_index: int = -1
var moderation_words: Dictionary = {}
var ai_responses: Dictionary = {}
var ai_result_spoken: bool = false


func _ready() -> void:
	_build_ui()
	_load_chat_moderation()
	_load_ai_responses()
	_start_background_music()
	SticksNetwork.peer_joined.connect(_on_peer_joined)
	SticksNetwork.peer_left.connect(_on_peer_left)
	SticksNetwork.server_message.connect(_on_server_message)
	SticksNetwork.client_message.connect(_on_client_message)
	SticksNetwork.client_connected.connect(_on_client_connected)
	SticksNetwork.client_disconnected.connect(_on_client_disconnected)
	SticksNetwork.client_connection_failed.connect(_on_client_connection_failed)
	ui_built = true
	if SticksNetwork.singleplayer:
		local_id = HOST_PLAYER_ID
		local_player = 0
		player_names[HOST_PLAYER_ID] = _display_name(SticksNetwork.local_player_name, "You")
		player_colors[HOST_PLAYER_ID] = SticksNetwork.local_player_color
		player_names[AI_PLAYER_ID] = "AI"
		player_colors[AI_PLAYER_ID] = "#ffffff"
		host_settings = SticksNetwork.singleplayer_settings.duplicate(true)
		active_players = [HOST_PLAYER_ID, AI_PLAYER_ID]
		_start_singleplayer_game()
		_reset_turn_history()
		_log_event("Singleplayer game started.")
		status_label.text = "Playing against AI."
		if int(state["turn"]) == 1:
			get_tree().create_timer(0.4).timeout.connect(_take_ai_turn)
	elif SticksNetwork.is_host:
		local_id = HOST_PLAYER_ID
		player_names[HOST_PLAYER_ID] = _display_name(SticksNetwork.local_player_name, "Player 1")
		player_colors[HOST_PLAYER_ID] = SticksNetwork.local_player_color
		host_settings = SticksNetwork.host_settings.duplicate(true)
		lobby_queue = [HOST_PLAYER_ID]
		_log_event("%s joined the lobby." % _player_name(HOST_PLAYER_ID))
		for peer_id: int in SticksNetwork.peer_players:
			_add_peer_to_queue(peer_id)
		_refresh()
		if lobby_queue.size() >= 2:
			_start_next_match("A new player joined the lobby.")
		else:
			_publish_lobby(_host_connection_instructions())
	else:
		status_label.text = "Connecting to the host..."
		if SticksNetwork.client_is_connected:
			_register_local_player()
	_refresh()


func _unhandled_key_input(event: InputEvent) -> void:
	if chat_input != null and chat_input.has_focus():
		return
	if PlayerSettings.event_matches("chat", event):
		chat_input.grab_focus()
	elif PlayerSettings.event_matches("attack_left", event):
		if not source_buttons[0].disabled:
			_select_source(0)
	elif PlayerSettings.event_matches("attack_right", event):
		if not source_buttons[1].disabled:
			_select_source(1)
	elif PlayerSettings.event_matches("target_left", event):
		if not opponent_buttons[0].disabled:
			_hit_opponent(0)
	elif PlayerSettings.event_matches("target_right", event):
		if not opponent_buttons[1].disabled:
			_hit_opponent(1)
	elif PlayerSettings.event_matches("split_increase", event):
		if split_left.editable:
			split_left.value = minf(split_left.max_value, split_left.value + 1.0)
	elif PlayerSettings.event_matches("split_decrease", event):
		if split_left.editable:
			split_left.value = maxf(split_left.min_value, split_left.value - 1.0)
	elif PlayerSettings.event_matches("split", event):
		if not split_button.disabled:
			_split_hands()
	elif PlayerSettings.event_matches("rollback", event):
		if not rollback_button.disabled and rollback_button.visible:
			_request_rollback_confirmation()
	elif PlayerSettings.event_matches("forfeit", event):
		if forfeit_button.visible and not forfeit_button.disabled:
			_forfeit_match()
	else:
		return
	get_viewport().set_input_as_handled()


func _start_singleplayer_game() -> void:
	state = SticksRules.new_game(host_settings)
	if bool(host_settings.get("ai_go_first", false)):
		state["turn"] = 1
	ai_result_spoken = false


func _start_background_music() -> void:
	music_player = AudioStreamPlayer.new()
	music_player.finished.connect(_play_next_music_track)
	add_child(music_player)
	_play_next_music_track()


func _play_next_music_track() -> void:
	music_track_index = (music_track_index + 1) % MUSIC_TRACKS.size()
	music_player.stream = MUSIC_TRACKS[music_track_index]
	music_player.play()


func _load_chat_moderation() -> void:
	var parsed: Variant = _load_json(CHAT_MODERATION_PATH)
	if parsed is Dictionary:
		moderation_words = parsed
		if not moderation_words.get("curses", []) is Array or not moderation_words.get("slurs", []) is Array:
			push_error("Chat moderation data must provide curses and slurs arrays.")
			moderation_words = {"curses": [], "slurs": []}
	else:
		moderation_words = {"curses": [], "slurs": []}


func _load_ai_responses() -> void:
	var parsed: Variant = _load_json(AI_RESPONSES_PATH)
	if parsed is Dictionary:
		ai_responses = parsed
	else:
		ai_responses = {}


func _load_json(path: String) -> Variant:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("Could not read data file %s: %s" % [path, error_string(FileAccess.get_open_error())])
		return null
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	if parsed == null:
		push_error("Could not parse JSON data file: %s" % path)
	return parsed


func _ai_speak(scenario: String) -> void:
	var difficulty: String = str(host_settings.get("ai_difficulty", "hard"))
	var difficulty_responses: Variant = ai_responses.get(difficulty, {})
	if not difficulty_responses is Dictionary:
		push_error("AI response data is missing difficulty: %s" % difficulty)
		return
	var responses: Variant = difficulty_responses.get(scenario, [])
	if not responses is Array or responses.is_empty():
		push_error("AI response data is missing scenario: %s" % scenario)
		return
	_log_event("[color=#ffffff]AI[/color]: %s" % _escape_bbcode(str(responses[randi_range(0, responses.size() - 1)])))


func _moderate_chat(content: String) -> Dictionary:
	var banned_words: Dictionary = {}
	var banned: bool = false
	var word_lists: Array = [moderation_words.get("slurs", [])]
	if not bool(host_settings.get("allow_swearing", false)):
		word_lists.append(moderation_words.get("curses", []))
	for word_list: Variant in word_lists:
		if not word_list is Array:
			continue
		for word_value: Variant in word_list:
			var word: String = str(word_value).strip_edges().to_lower()
			if word.is_empty() or word.contains(" "):
				push_warning("Ignoring invalid chat moderation word: %s" % str(word_value))
				continue
			banned_words[word] = true

	var filtered: String = ""
	var index: int = 0
	while index < content.length():
		if not _is_chat_word_character(content.substr(index, 1)):
			filtered += content.substr(index, 1)
			index += 1
			continue
		var word_start: int = index
		while index < content.length() and _is_chat_word_character(content.substr(index, 1)):
			index += 1
		var word: String = content.substr(word_start, index - word_start)
		if banned_words.has(word.to_lower()):
			filtered += "fiddlesticks"
			banned = true
		else:
			filtered += word
	return {"text": filtered, "banned": banned}


func _is_chat_word_character(character: String) -> bool:
	return (
		character == "_"
		or character.to_lower() != character.to_upper()
		or character.is_valid_int()
	)


func _build_ui() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var background := ColorRect.new()
	background.color = Color("#171c2c")
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)

	var outer := MarginContainer.new()
	outer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	outer.add_theme_constant_override("margin_left", 276)
	outer.add_theme_constant_override("margin_right", 8)
	outer.add_theme_constant_override("margin_top", 12)
	outer.add_theme_constant_override("margin_bottom", 12)
	add_child(outer)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	outer.add_child(scroll)

	var layout := VBoxContainer.new()
	layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	layout.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	layout.add_theme_constant_override("separation", 6)
	scroll.add_child(layout)

	var title := Label.new()
	title.text = "STICKS"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 28)
	layout.add_child(title)

	var instructions := Label.new()
	instructions.text = "Hit with a live hand, or split / combine without selecting an attack hand."
	instructions.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	layout.add_child(instructions)

	lobby_label = RichTextLabel.new()
	lobby_label.bbcode_enabled = true
	lobby_label.fit_content = true
	lobby_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lobby_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(lobby_label)

	turn_label = RichTextLabel.new()
	turn_label.bbcode_enabled = true
	turn_label.fit_content = true
	turn_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	layout.add_child(turn_label)

	choice_label = RichTextLabel.new()
	choice_label.bbcode_enabled = true
	choice_label.fit_content = true
	choice_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	choice_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(choice_label)

	var player_boards := HBoxContainer.new()
	player_boards.alignment = BoxContainer.ALIGNMENT_CENTER
	player_boards.add_theme_constant_override("separation", 8)
	player_boards.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	layout.add_child(player_boards)
	for player in 2:
		var board := VBoxContainer.new()
		board.alignment = BoxContainer.ALIGNMENT_CENTER
		board.add_theme_constant_override("separation", 4)
		player_boards.add_child(board)
		var player_label := RichTextLabel.new()
		player_label.bbcode_enabled = true
		player_label.fit_content = true
		player_label.custom_minimum_size.x = 140
		player_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		player_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		board.add_child(player_label)
		player_labels.append(player_label)
		var hands_row := HBoxContainer.new()
		hands_row.alignment = BoxContainer.ALIGNMENT_CENTER
		hands_row.add_theme_constant_override("separation", 4)
		board.add_child(hands_row)
		for hand in 2:
			var hand_box := VBoxContainer.new()
			hand_box.custom_minimum_size = Vector2(76, 110)
			hand_box.alignment = BoxContainer.ALIGNMENT_CENTER
			hands_row.add_child(hand_box)
			var side_label := Label.new()
			side_label.text = "LEFT HAND" if hand == 0 else "RIGHT HAND"
			side_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			side_label.add_theme_font_size_override("font_size", 12)
			hand_box.add_child(side_label)
			var texture := TextureRect.new()
			texture.custom_minimum_size = Vector2(64, 64)
			texture.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
			texture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			hand_box.add_child(texture)
			var value_label := Label.new()
			value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			hand_box.add_child(value_label)
			hand_values[player].append({"texture": texture, "label": value_label})

	var actions := VBoxContainer.new()
	actions.add_theme_constant_override("separation", 6)
	layout.add_child(actions)
	var source_row := GridContainer.new()
	source_row.columns = 2
	source_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(source_row)
	for hand in 2:
		var source_button := Button.new()
		source_button.text = "Attack with left" if hand == 0 else "Attack with right"
		source_button.tooltip_text = "Attack with your %s hand" % ("left" if hand == 0 else "right")
		source_button.add_theme_font_size_override("font_size", 14)
		source_button.toggle_mode = true
		source_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		source_button.pressed.connect(_select_source.bind(hand))
		source_row.add_child(source_button)
		source_buttons.append(source_button)

	var target_row := GridContainer.new()
	target_row.columns = 2
	target_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(target_row)
	for hand in 2:
		var target_button := Button.new()
		target_button.text = "Opponent's left" if hand == 0 else "Opponent's right"
		target_button.tooltip_text = "Hit the opponent's %s hand" % ("left" if hand == 0 else "right")
		target_button.add_theme_font_size_override("font_size", 14)
		target_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		target_button.pressed.connect(_hit_opponent.bind(hand))
		target_row.add_child(target_button)
		opponent_buttons.append(target_button)

	var self_row := GridContainer.new()
	self_row.columns = 2
	self_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(self_row)
	for hand in 2:
		var self_button := Button.new()
		self_button.text = "Your left hand" if hand == 0 else "Your right hand"
		self_button.tooltip_text = "Hit your %s hand" % ("left" if hand == 0 else "right")
		self_button.add_theme_font_size_override("font_size", 14)
		self_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		self_button.pressed.connect(_hit_self.bind(hand))
		self_row.add_child(self_button)
		self_hit_buttons.append(self_button)

	var split_row := VBoxContainer.new()
	split_row.alignment = BoxContainer.ALIGNMENT_CENTER
	split_row.add_theme_constant_override("separation", 4)
	actions.add_child(split_row)
	var split_controls := HBoxContainer.new()
	split_controls.alignment = BoxContainer.ALIGNMENT_CENTER
	split_controls.add_theme_constant_override("separation", 6)
	split_row.add_child(split_controls)
	var split_label := Label.new()
	split_label.text = "New left hand:"
	split_controls.add_child(split_label)
	split_left = SpinBox.new()
	split_left.min_value = 0
	split_left.max_value = 4
	split_left.step = 1
	split_left.value_changed.connect(_update_split_right)
	split_controls.add_child(split_left)
	split_right_label = Label.new()
	split_controls.add_child(split_right_label)
	split_button = Button.new()
	split_button.text = "Split / combine"
	split_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	split_button.pressed.connect(_split_hands)
	split_row.add_child(split_button)

	play_again_button = Button.new()
	play_again_button.text = "Play Again"
	play_again_button.pressed.connect(_play_again)
	play_again_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	layout.add_child(play_again_button)

	queue_button = Button.new()
	queue_button.hide()
	queue_button.pressed.connect(_toggle_queue)
	queue_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	layout.add_child(queue_button)

	rollback_button = Button.new()
	rollback_button.hide()
	rollback_button.text = "Request rollback"
	rollback_button.pressed.connect(_request_rollback_confirmation)
	rollback_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	layout.add_child(rollback_button)

	forfeit_button = Button.new()
	forfeit_button.hide()
	forfeit_button.text = "Forfeit"
	forfeit_button.pressed.connect(_forfeit_match)
	forfeit_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	layout.add_child(forfeit_button)

	status_label = RichTextLabel.new()
	status_label.bbcode_enabled = true
	status_label.fit_content = true
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(status_label)
	menu_button = Button.new()
	menu_button.text = "Leave lobby"
	menu_button.pressed.connect(_return_to_menu)
	menu_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	layout.add_child(menu_button)

	_build_event_chat_panel()

	rollback_dialog = ConfirmationDialog.new()
	rollback_dialog.confirmed.connect(_on_rollback_dialog_confirmed)
	rollback_dialog.canceled.connect(_on_rollback_dialog_canceled)
	add_child(rollback_dialog)


func _build_event_chat_panel() -> void:
	var panel := PanelContainer.new()
	panel.anchor_left = 0.0
	panel.anchor_top = 0.0
	panel.anchor_right = 0.0
	panel.anchor_bottom = 1.0
	panel.offset_left = 12.0
	panel.offset_top = 12.0
	panel.offset_right = 264.0
	panel.offset_bottom = -12.0
	panel.custom_minimum_size = Vector2(252, 0)
	panel.z_index = 2
	add_child(panel)

	var contents := VBoxContainer.new()
	contents.add_theme_constant_override("separation", 4)
	panel.add_child(contents)

	var heading := Label.new()
	heading.text = "Events and chat"
	contents.add_child(heading)

	event_log_scroll = ScrollContainer.new()
	event_log_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	event_log_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	event_log_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	event_log_scroll.clip_contents = true
	contents.add_child(event_log_scroll)

	event_log_label = RichTextLabel.new()
	event_log_label.bbcode_enabled = true
	event_log_label.fit_content = true
	event_log_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	event_log_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	event_log_label.size_flags_vertical = Control.SIZE_SHRINK_END
	event_log_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	event_log_scroll.add_child(event_log_label)

	var chat_row := HBoxContainer.new()
	contents.add_child(chat_row)
	chat_input = LineEdit.new()
	chat_input.placeholder_text = "Message"
	chat_input.max_length = MAX_CHAT_LENGTH
	chat_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chat_input.text_submitted.connect(_send_chat)
	chat_row.add_child(chat_input)

	var send_button := Button.new()
	send_button.text = "Send"
	send_button.pressed.connect(_send_chat.bind(""))
	chat_row.add_child(send_button)


func _select_source(hand: int) -> void:
	selected_source = hand
	_publish_choice_preview("Selected %s hand to attack." % _hand_name(hand))
	_refresh()


func _hit_opponent(hand: int) -> void:
	_publish_choice_preview("Targeted %s's %s hand." % [
		_player_name(active_players[1 - local_player]),
		_hand_name(hand),
	])
	_send_action({"type": "hit", "source": selected_source, "target_player": 1 - local_player, "target_hand": hand})


func _hit_self(hand: int) -> void:
	_publish_choice_preview("Targeted your %s hand." % _hand_name(hand))
	_send_action({"type": "hit", "source": selected_source, "target_player": local_player, "target_hand": hand})


func _split_hands() -> void:
	_publish_choice_preview("Set split to %d left, %d right." % [
		int(split_left.value),
		_own_hand_total() - int(split_left.value),
	])
	_send_action({"type": "split", "left": int(split_left.value)})


func _send_action(action: Dictionary) -> void:
	if connection_closed or local_player < 0 or state.is_empty() or state["turn"] != local_player:
		return
	if SticksNetwork.is_host or SticksNetwork.singleplayer:
		_apply_host_action(local_player, action)
	else:
		SticksNetwork.send_to_server({"type": "action", "action": action})


func _apply_host_action(
	player: int,
	action: Dictionary,
	schedule_ai: bool = true,
	actor_peer_id: int = -1
) -> void:
	var previous_turn: int = int(state.get("turn", -1))
	var error: String = SticksRules.apply_action(state, player, action)
	if not error.is_empty():
		if actor_peer_id >= 0:
			SticksNetwork.send_to_peer(actor_peer_id, {"type": "error", "message": error})
		else:
			status_label.text = error
		return
	if int(state["turn"]) != previous_turn:
		turn_history.append(state.duplicate(true))
		rollback_denied_player_id = -1
		while turn_history.size() > 3:
			turn_history.pop_front()
		rollback_available = turn_history.size() >= 3
		rollback_snapshot.clear()
		if rollback_available:
			rollback_snapshot = turn_history[0].duplicate(true)
		last_preview_text = ""
	var message: String = "Game in progress."
	if state["winner"] >= 0:
		message = "%s wins! Press Play Again to continue." % _player_name(
			active_players[int(state["winner"])]
		)
		_log_event("%s won the game." % _player_name(active_players[int(state["winner"])]))
		if SticksNetwork.singleplayer and not ai_result_spoken:
			_ai_speak("ai_wins" if int(state["winner"]) == 1 else "ai_loses")
			ai_result_spoken = true
	if SticksNetwork.singleplayer:
		status_label.text = message
		_refresh()
		if schedule_ai and state["winner"] < 0 and state["turn"] == 1:
			get_tree().create_timer(0.4).timeout.connect(_take_ai_turn)
	else:
		_publish_lobby(message)


func _take_ai_turn() -> void:
	if not SticksNetwork.singleplayer or state.is_empty() or state["winner"] >= 0 or state["turn"] != 1:
		return

	for action_index in 2:
		if state["winner"] >= 0 or state["turn"] != 1:
			return
		var action: Dictionary = STICKS_AI.choose_action(
			state,
			1,
			str(host_settings.get("ai_difficulty", "hard"))
		)
		if action.is_empty():
			push_error("AI could not find a legal move.")
			return
		_apply_host_action(1, action, false)
		if state["winner"] >= 0 or state["turn"] != 1:
			return
		if not state["split_used"]:
			push_error("AI move did not end its turn.")
			return


func _forfeit_match() -> void:
	if local_player < 0 or state.is_empty() or state["winner"] >= 0 or active_players.size() != 2:
		return
	if SticksNetwork.singleplayer:
		state["winner"] = 1
		ai_result_spoken = true
		_ai_speak("player_forfeit")
		_log_event("%s forfeited the game." % _player_name(HOST_PLAYER_ID))
		status_label.text = "You forfeited. Press Play Again to start another game."
		_refresh()
	elif SticksNetwork.is_host:
		_forfeit_player(local_id)
	else:
		SticksNetwork.send_to_server({"type": "forfeit"})


func _forfeit_player(peer_id: int) -> void:
	var player: int = active_players.find(peer_id)
	if player < 0 or state.is_empty() or state["winner"] >= 0:
		return
	var survivor_id: int = active_players[1 - player]
	state["winner"] = 1 - player
	var ordered_queue: Array[int] = [survivor_id]
	for queued_id: int in lobby_queue:
		if queued_id != peer_id and queued_id != survivor_id and _is_connected(queued_id):
			ordered_queue.append(queued_id)
	if _is_connected(peer_id):
		ordered_queue.append(peer_id)
	lobby_queue = ordered_queue
	_log_event("%s forfeited the game." % _player_name(peer_id))
	_publish_lobby("%s forfeited. The opponent wins." % _player_name(peer_id))


func _toggle_queue() -> void:
	if local_player >= 0 or connection_closed:
		return
	if SticksNetwork.singleplayer:
		return
	if SticksNetwork.is_host:
		_toggle_host_queue(local_id)
	else:
		SticksNetwork.send_to_server({"type": "toggle_queue"})


func _toggle_host_queue(peer_id: int) -> void:
	if active_players.has(peer_id) or not _is_connected(peer_id):
		return
	if lobby_queue.has(peer_id):
		lobby_queue.erase(peer_id)
		_log_event("%s left the queue." % _player_name(peer_id))
	else:
		lobby_queue.append(peer_id)
		_log_event("%s joined the back of the queue." % _player_name(peer_id))
	if active_players.is_empty() and lobby_queue.size() >= 2:
		_start_next_match("A new game is starting.")
	else:
		_publish_lobby("Queue updated.")


func _send_chat(_submitted_text: String = "") -> void:
	var content: String = chat_input.text.strip_edges().left(MAX_CHAT_LENGTH)
	if content.is_empty() or connection_closed or local_id < 0:
		return
	chat_input.clear()
	if SticksNetwork.is_host or SticksNetwork.singleplayer:
		_handle_chat(local_id, content)
	else:
		SticksNetwork.send_to_server({"type": "chat", "message": content})


func _handle_chat(sender_id: int, content: String) -> void:
	var moderation: Dictionary = _moderate_chat(content.strip_edges().left(MAX_CHAT_LENGTH))
	var clean_content: String = str(moderation["text"])
	if clean_content.is_empty():
		return
	_log_event("%s: %s" % [_player_name(sender_id), _escape_bbcode(clean_content)])
	if SticksNetwork.singleplayer and sender_id == local_id:
		_ai_speak("player_banned_word" if bool(moderation["banned"]) else "player_chat")
	if not SticksNetwork.singleplayer:
		_publish_lobby("")


func _append_event(text: String) -> void:
	event_log.append(text)
	while event_log.size() > MAX_LOG_ENTRIES:
		event_log.pop_front()
	_render_event_log()


func _log_event(text: String) -> void:
	_append_event(text)


func _render_event_log() -> void:
	if event_log_label == null:
		return
	event_log_label.text = "\n".join(event_log)
	if event_log_scroll != null:
		_fit_event_log_to_panel.call_deferred()


func _fit_event_log_to_panel() -> void:
	if event_log_scroll == null or event_log_label == null or event_log_scroll.size.y <= 0.0:
		return
	while (
		event_log.size() > 1
		and event_log_label.get_combined_minimum_size().y > event_log_scroll.size.y
	):
		event_log.pop_front()
		event_log_label.text = "\n".join(event_log)


func _request_rollback_confirmation() -> void:
	if not _can_request_rollback():
		return
	rollback_dialog_mode = "request"
	rollback_dialog.title = "Request rollback"
	rollback_dialog.dialog_text = "Ask your opponent to undo the last two turns?"
	rollback_dialog.ok_button_text = "Yes"
	rollback_dialog.cancel_button_text = "No"
	rollback_dialog.popup_centered()


func _can_request_rollback() -> bool:
	return (
		not state.is_empty()
		and state["winner"] < 0
		and rollback_available
		and not rollback_pending
		and local_player >= 0
		and state["turn"] == local_player
	)


func _on_rollback_dialog_confirmed() -> void:
	var mode: String = rollback_dialog_mode
	rollback_dialog_mode = ""
	if mode == "request":
		if SticksNetwork.singleplayer:
			_apply_rollback()
		elif SticksNetwork.is_host:
			_begin_rollback_request(local_id)
		else:
			SticksNetwork.send_to_server({"type": "rollback_request"})
	elif mode == "offer":
		if SticksNetwork.is_host:
			_resolve_rollback(true)
		else:
			SticksNetwork.send_to_server({"type": "rollback_response", "agree": true})


func _on_rollback_dialog_canceled() -> void:
	var mode: String = rollback_dialog_mode
	rollback_dialog_mode = ""
	if mode == "offer":
		if SticksNetwork.is_host:
			_resolve_rollback(false)
		else:
			SticksNetwork.send_to_server({"type": "rollback_response", "agree": false})


func _begin_rollback_request(requester_id: int) -> void:
	if rollback_pending or not _can_player_request_rollback(requester_id):
		return
	rollback_pending = true
	rollback_requester_id = requester_id
	rollback_responder_id = active_players[1 - active_players.find(requester_id)]
	_refresh()
	if SticksNetwork.singleplayer:
		_apply_rollback()
	else:
		_publish_lobby("Rollback request sent.")
		if rollback_responder_id == HOST_PLAYER_ID:
			_show_rollback_offer()
		else:
			SticksNetwork.send_to_peer(rollback_responder_id, {
				"type": "rollback_offer",
				"requester": _plain_player_name(requester_id),
			})


func _can_player_request_rollback(peer_id: int) -> bool:
	var player: int = active_players.find(peer_id)
	return (
		player >= 0
		and not state.is_empty()
		and state["winner"] < 0
		and state["turn"] == player
		and not rollback_snapshot.is_empty()
	)


func _show_rollback_offer() -> void:
	rollback_dialog_mode = "offer"
	rollback_dialog.title = "Rollback request"
	rollback_dialog.dialog_text = "Your opponent asked to undo the last two turns. Agree?"
	rollback_dialog.ok_button_text = "Agree"
	rollback_dialog.cancel_button_text = "Decline"
	rollback_dialog.popup_centered()


func _resolve_rollback(agreed: bool) -> void:
	if not rollback_pending:
		return
	var requester_id: int = rollback_requester_id
	var requester_name: String = _player_name(rollback_requester_id)
	rollback_pending = false
	rollback_requester_id = -1
	rollback_responder_id = -1
	if agreed:
		_apply_rollback()
	else:
		rollback_denied_player_id = requester_id
		_log_event("%s's rollback request was declined." % requester_name)
		_publish_lobby("Rollback declined.")


func _apply_rollback() -> void:
	if rollback_snapshot.is_empty():
		return
	state = rollback_snapshot.duplicate(true)
	_reset_turn_history()
	rollback_pending = false
	rollback_requester_id = -1
	rollback_responder_id = -1
	selected_source = -1
	last_preview_text = ""
	_clear_spectator_choices()
	_log_event("The last two turns were rolled back by agreement.")
	if SticksNetwork.singleplayer:
		_ai_speak("rollback")
		status_label.text = "The AI agreed to roll back the last two turns."
		_refresh()
		if state["winner"] < 0 and state["turn"] == 1:
			get_tree().create_timer(0.4).timeout.connect(_take_ai_turn)
	else:
		_publish_lobby("Last two turns rolled back.")


func _publish_choice_preview(choice: String) -> void:
	if not _is_local_turn() or choice == last_preview_text:
		return
	last_preview_text = choice
	if SticksNetwork.singleplayer:
		return
	var preview: Dictionary = {
		"player_id": local_id,
		"choice": choice,
	}
	if SticksNetwork.is_host:
		_receive_spectator_preview(preview)
		for peer_id: int in SticksNetwork.peer_players:
			if not active_players.has(peer_id):
				SticksNetwork.send_to_peer(peer_id, {"type": "preview", "preview": preview})
	else:
		SticksNetwork.send_to_server({"type": "preview", "choice": choice})


func _receive_spectator_preview(preview: Dictionary) -> void:
	if local_player >= 0:
		return
	var player_id: int = int(preview.get("player_id", -1))
	if not active_players.has(player_id):
		return
	spectator_choices[player_id] = str(preview.get("choice", ""))
	latest_spectator_choice_player = player_id
	_refresh_choice_label()


func _clear_spectator_choices() -> void:
	spectator_choices.clear()
	latest_spectator_choice_player = -1
	_refresh_choice_label()


func _reset_turn_history() -> void:
	turn_history.clear()
	turn_history.append(state.duplicate(true))
	rollback_snapshot.clear()
	rollback_available = false
	rollback_denied_player_id = -1


func _refresh_choice_label() -> void:
	if (
		local_player >= 0
		or latest_spectator_choice_player < 0
		or not spectator_choices.has(latest_spectator_choice_player)
	):
		choice_label.text = ""
		return
	var latest_player: int = latest_spectator_choice_player
	choice_label.text = "%s's last choice: %s" % [
		_player_name(latest_player),
		str(spectator_choices[latest_player]),
	]


func _is_local_turn() -> bool:
	return (
		not state.is_empty()
		and local_player >= 0
		and state["winner"] < 0
		and state["turn"] == local_player
	)


func _hand_name(hand: int) -> String:
	return "left" if hand == 0 else "right"


func _own_hand_total() -> int:
	if local_player < 0 or state.is_empty():
		return 0
	return int(state["hands"][local_player][0]) + int(state["hands"][local_player][1])


func _play_again() -> void:
	if connection_closed or state.is_empty() or state["winner"] < 0:
		return
	if not active_players.has(local_id):
		return
	if SticksNetwork.singleplayer:
		_start_singleplayer_game()
		_reset_turn_history()
		_clear_spectator_choices()
		_log_event("A new singleplayer game started.")
		status_label.text = "Playing against AI."
		_refresh()
		if int(state["turn"]) == 1:
			get_tree().create_timer(0.4).timeout.connect(_take_ai_turn)
		return
	if SticksNetwork.is_host:
		_advance_match()
	else:
		SticksNetwork.send_to_server({"type": "play_again"})


func _advance_match() -> void:
	if state.is_empty() or state["winner"] < 0 or active_players.size() != 2:
		return
	var winner_id: int = active_players[int(state["winner"])]
	var loser_id: int = active_players[1 - int(state["winner"])]
	var next_queue: Array[int] = [winner_id]
	for peer_id in lobby_queue:
		if _is_connected(peer_id) and not next_queue.has(peer_id):
			next_queue.append(peer_id)
	if _is_connected(loser_id) and not next_queue.has(loser_id):
		next_queue.append(loser_id)
	lobby_queue = next_queue
	active_players.clear()
	state.clear()
	turn_history.clear()
	rollback_snapshot.clear()
	rollback_available = false
	last_preview_text = ""
	_clear_spectator_choices()
	_start_next_match("A new game is starting.")


func _on_peer_joined(peer_id: int) -> void:
	if not SticksNetwork.is_host:
		return
	_add_peer_to_queue(peer_id)
	if active_players.is_empty() and lobby_queue.size() >= 2:
		_start_next_match("A new player joined the lobby.")
	else:
		var message: String = "A new player joined the lobby."
		if active_players.is_empty():
			message = "Waiting for another player."
		_publish_lobby(message)


func _on_peer_left(peer_id: int) -> void:
	if not SticksNetwork.is_host:
		return
	var quit_name: String = _player_name(peer_id)
	_append_event("%s left the lobby." % quit_name)
	var queue_index: int = lobby_queue.find(peer_id)
	if queue_index >= 0:
		lobby_queue.remove_at(queue_index)
	player_names.erase(peer_id)
	player_colors.erase(peer_id)
	if active_players.has(peer_id):
		var quit_player: int = active_players.find(peer_id)
		var survivor_id: int = active_players[1 - quit_player]
		active_players.clear()
		if not lobby_queue.has(survivor_id) and _is_connected(survivor_id):
			lobby_queue.push_front(survivor_id)
		if not state.is_empty():
			state["winner"] = 1 - quit_player
			_append_event("%s won by forfeit." % _player_name(survivor_id))
		var quit_message: String = "%s quit." % quit_name
		if lobby_queue.size() >= 2:
			_start_next_match("%s The next game is starting." % quit_message)
		else:
			_publish_lobby("%s Waiting for another player." % quit_message)
	else:
		_publish_lobby("%s left the queue." % quit_name)


func _on_server_message(peer_id: int, message: Dictionary) -> void:
	if not SticksNetwork.is_host:
		return
	match message.get("type", ""):
		"register":
			if not SticksNetwork.peer_players.has(peer_id):
				return
			_add_peer_to_queue(peer_id)
			var requested_name: String = _clean_player_name(str(message.get("name", "")))
			if not requested_name.is_empty():
				player_names[peer_id] = requested_name
			player_colors[peer_id] = str(SticksNetwork.peer_colors.get(peer_id, "#ffffff"))
			_append_event("%s joined the lobby." % _player_name(peer_id))
			_publish_lobby("%s joined the lobby." % _player_name(peer_id))
		"action":
			var player: int = active_players.find(peer_id)
			if player < 0:
				SticksNetwork.send_to_peer(peer_id, {"type": "error", "message": "Spectators cannot take game actions."})
				return
			_apply_host_action(player, message.get("action", {}), true, peer_id)
		"play_again":
			if active_players.has(peer_id):
				_advance_match()
		"toggle_queue":
			_toggle_host_queue(peer_id)
		"forfeit":
			if active_players.has(peer_id):
				_forfeit_player(peer_id)
		"chat":
			if SticksNetwork.peer_players.has(peer_id):
				_handle_chat(peer_id, str(message.get("message", "")))
		"preview":
			if active_players.has(peer_id) and not state.is_empty() and state["turn"] == active_players.find(peer_id) and state["winner"] < 0:
				_broadcast_spectator_preview(peer_id, str(message.get("choice", "")))
		"rollback_request":
			_begin_rollback_request(peer_id)
		"rollback_response":
			if peer_id == rollback_responder_id:
				_resolve_rollback(bool(message.get("agree", false)))


func _on_client_message(message: Dictionary) -> void:
	match message.get("type", ""):
		"lobby":
			var previous_player: int = local_player
			var previous_active: Array[int] = active_players.duplicate()
			var previous_winner: int = int(state.get("winner", -1))
			var previous_turn: int = int(state.get("turn", -1))
			var received_state: Variant = message.get("state")
			state = received_state if received_state is Dictionary else {}
			local_id = int(message.get("local_id", -1))
			lobby_queue = _int_array(message.get("queue", []))
			active_players = _int_array(message.get("active", []))
			player_names = _name_dictionary(message.get("names", {}))
			player_colors = _color_dictionary(message.get("colors", {}))
			if previous_active != active_players or (previous_winner >= 0 and state.get("winner", -1) < 0) or message.get("message", "") == "Last two turns rolled back.":
				_clear_spectator_choices()
			event_log = _string_array(message.get("events", []))
			rollback_available = bool(message.get("rollback_available", false))
			rollback_pending = bool(message.get("rollback_pending", false))
			rollback_denied_player_id = int(message.get("rollback_denied_player_id", -1))
			local_player = active_players.find(local_id)
			if previous_turn != int(state.get("turn", -1)):
				last_preview_text = ""
			if previous_player != local_player:
				selected_source = -1
				last_preview_text = ""
			status_label.text = str(message.get("message", ""))
			_render_event_log()
			_refresh()
		"preview":
			var received_preview: Variant = message.get("preview", {})
			if received_preview is Dictionary:
				_receive_spectator_preview(received_preview)
		"rollback_offer":
			rollback_requester_id = -1
			rollback_dialog_mode = "offer"
			rollback_dialog.title = "Rollback request"
			rollback_dialog.dialog_text = "Your opponent asked to undo the last two turns. Agree?"
			rollback_dialog.ok_button_text = "Agree"
			rollback_dialog.cancel_button_text = "Decline"
			rollback_dialog.popup_centered()
		"error":
			status_label.text = str(message.get("message", "The action was rejected."))


func _on_client_connected() -> void:
	_register_local_player()


func _on_client_disconnected() -> void:
	connection_closed = true
	status_label.text = "The host disconnected. Leave the lobby to return to the menu."
	state.clear()
	_refresh()


func _on_client_connection_failed() -> void:
	connection_closed = true
	status_label.text = "Connection failed. Check the host IPv4 address and port, and allow UDP port %d through the host firewall/router." % SticksNetwork.network_port
	state.clear()
	_refresh()


func _register_local_player() -> void:
	if SticksNetwork.is_host or has_registered or not SticksNetwork.client_is_connected:
		return
	has_registered = true
	SticksNetwork.send_to_server({
		"type": "register",
		"name": SticksNetwork.local_player_name,
		"color": SticksNetwork.local_player_color,
	})


func _start_next_match(message: String) -> void:
	if not active_players.is_empty() or lobby_queue.size() < 2:
		return
	var first_player: int = lobby_queue.pop_front()
	var second_player: int = lobby_queue.pop_front()
	active_players = [first_player, second_player]
	state = SticksRules.new_game(host_settings)
	_reset_turn_history()
	rollback_pending = false
	rollback_requester_id = -1
	rollback_responder_id = -1
	rollback_denied_player_id = -1
	ai_result_spoken = false
	last_preview_text = ""
	_clear_spectator_choices()
	_publish_lobby(message)


func _publish_lobby(message: String) -> void:
	if not SticksNetwork.is_host:
		return
	_receive_lobby(_lobby_message(HOST_PLAYER_ID, message))
	for peer_id: int in SticksNetwork.peer_players:
		SticksNetwork.send_to_peer(peer_id, _lobby_message(peer_id, message))


func _lobby_message(recipient_id: int, message: String) -> Dictionary:
	return {
		"type": "lobby",
		"state": state,
		"queue": lobby_queue,
		"active": active_players,
		"names": _wire_name_dictionary(),
		"colors": _wire_color_dictionary(),
		"events": event_log,
		"rollback_available": rollback_available,
		"rollback_pending": rollback_pending,
		"rollback_denied_player_id": rollback_denied_player_id,
		"local_id": recipient_id,
		"message": message,
	}


func _receive_lobby(message: Dictionary) -> void:
	var previous_player: int = local_player
	var previous_active: Array[int] = active_players.duplicate()
	var previous_winner: int = int(state.get("winner", -1))
	var previous_turn: int = int(state.get("turn", -1))
	state = message["state"].duplicate(true)
	local_id = int(message["local_id"])
	lobby_queue = _int_array(message["queue"])
	active_players = _int_array(message["active"])
	player_names = _name_dictionary(message["names"])
	player_colors = _color_dictionary(message.get("colors", {}))
	if previous_active != active_players or (previous_winner >= 0 and state.get("winner", -1) < 0) or message.get("message", "") == "Last two turns rolled back.":
		_clear_spectator_choices()
	event_log = _string_array(message.get("events", []))
	rollback_available = bool(message.get("rollback_available", false))
	rollback_pending = bool(message.get("rollback_pending", false))
	rollback_denied_player_id = int(message.get("rollback_denied_player_id", -1))
	local_player = active_players.find(local_id)
	if previous_player != local_player:
		selected_source = -1
		last_preview_text = ""
	if previous_turn != int(state.get("turn", -1)):
		last_preview_text = ""
	status_label.text = str(message["message"])
	_render_event_log()
	_refresh()


func _int_array(value: Variant) -> Array[int]:
	var result: Array[int] = []
	if value is Array:
		for item in value:
			result.append(int(item))
	return result


func _name_dictionary(value: Variant) -> Dictionary:
	var result: Dictionary = {}
	if value is Dictionary:
		for key in value:
			result[int(key)] = str(value[key])
	return result


func _color_dictionary(value: Variant) -> Dictionary:
	var result: Dictionary = {}
	if value is Dictionary:
		for key in value:
			result[int(key)] = "#" + Color.from_string(
				str(value[key]),
				Color.WHITE
			).to_html(false).trim_prefix("#")
	return result


func _string_array(value: Variant) -> Array[String]:
	var result: Array[String] = []
	if value is Array:
		for item in value:
			result.append(str(item))
	return result


func _broadcast_spectator_preview(peer_id: int, choice: String) -> void:
	var preview: Dictionary = {
		"player_id": peer_id,
		"choice": choice.left(120),
	}
	if not active_players.has(local_id):
		_receive_spectator_preview(preview)
	for spectator_id: int in SticksNetwork.peer_players:
		if not active_players.has(spectator_id):
			SticksNetwork.send_to_peer(spectator_id, {"type": "preview", "preview": preview})


func _wire_name_dictionary() -> Dictionary:
	var result: Dictionary = {}
	for peer_id: int in player_names:
		result[str(peer_id)] = player_names[peer_id]
	return result


func _wire_color_dictionary() -> Dictionary:
	var result: Dictionary = {}
	for peer_id: int in player_colors:
		result[str(peer_id)] = player_colors[peer_id]
	return result


func _add_peer_to_queue(peer_id: int) -> void:
	if not player_colors.has(peer_id):
		player_colors[peer_id] = str(SticksNetwork.peer_colors.get(peer_id, "#ffffff"))
	if not player_names.has(peer_id):
		var fallback: String = "Player %d" % next_player_number
		player_names[peer_id] = _display_name(
			str(SticksNetwork.peer_names.get(peer_id, "")),
			fallback
		)
		next_player_number += 1
	if not lobby_queue.has(peer_id) and not active_players.has(peer_id):
		lobby_queue.append(peer_id)


func _clean_player_name(value: String) -> String:
	return value.strip_edges().left(24)


func _display_name(value: String, fallback: String) -> String:
	var cleaned_name: String = _clean_player_name(value)
	return cleaned_name if not cleaned_name.is_empty() else fallback


func _is_connected(peer_id: int) -> bool:
	return peer_id == HOST_PLAYER_ID or SticksNetwork.peer_players.has(peer_id)


func _host_connection_instructions() -> String:
	var local_addresses: PackedStringArray = PackedStringArray()
	for address in IP.get_local_addresses():
		var parts: PackedStringArray = address.split(".")
		if parts.size() != 4:
			continue
		var is_ipv4: bool = true
		for part in parts:
			if not part.is_valid_int() or int(part) < 0 or int(part) > 255:
				is_ipv4 = false
				break
		if is_ipv4 and not address.begins_with("127.") and not address.begins_with("169.254."):
			local_addresses.append(address)
	var port: int = SticksNetwork.network_port
	var lan_address: String = ", ".join(local_addresses)
	if lan_address.is_empty():
		lan_address = "Find this computer's local IPv4 address in network settings"
	return "Same network: share %s:%d. Different networks: share your public IPv4 address and forward UDP port %d." % [lan_address, port, port]


func _refresh() -> void:
	var ready: bool = local_id >= 0 and not connection_closed
	var in_match: bool = active_players.size() == 2 and ready
	in_match = in_match and not state.is_empty()
	var winner: int = int(state.get("winner", -1)) if ready else -1
	var waiting_order: Array[String] = []
	for peer_id in lobby_queue:
		waiting_order.append(_player_name(peer_id))
	if connection_closed:
		lobby_label.text = "Lobby unavailable."
	elif local_id < 0:
		lobby_label.text = "Connecting to lobby..."
	elif in_match:
		lobby_label.text = "In game: %s vs %s\nQueue: %s" % [
			_player_name(active_players[0]),
			_player_name(active_players[1]),
			", ".join(waiting_order) if not waiting_order.is_empty() else "Nobody",
		]
	else:
		lobby_label.text = "Queue: %s" % (
			", ".join(waiting_order) if not waiting_order.is_empty() else "Nobody"
		)

	if not ready:
		turn_label.text = "Host unavailable." if connection_closed else "Waiting for the server..."
		for player in 2:
			player_labels[player].text = "Player %d" % (player + 1)
			for hand in 2:
				hand_values[player][hand]["texture"].texture = null
				hand_values[player][hand]["label"].text = "-"
		_set_actions_enabled(false)
		play_again_button.hide()
		queue_button.hide()
		rollback_button.hide()
		forfeit_button.hide()
		_update_split_right()
		return

	if not in_match:
		turn_label.text = "Waiting for another player..."
		for player in 2:
			player_labels[player].text = "Player %d" % (player + 1)
			for hand in 2:
				hand_values[player][hand]["texture"].texture = null
				hand_values[player][hand]["label"].text = "-"
	else:
		for player in 2:
			var player_id: int = active_players[player]
			player_labels[player].text = "%s%s" % [
				_player_name(player_id),
				" (you)" if player_id == local_id else "",
			]
			for hand in 2:
				var value: int = state["hands"][player][hand]
				var card: Dictionary = hand_values[player][hand]
				card["texture"].texture = STICK_TEXTURES[value - 1] if value > 0 else null
				card["label"].text = "%d sticks" % value if value > 0 else "OUT"
		if winner >= 0:
			turn_label.text = "%s wins!" % _player_name(active_players[winner])
		elif local_player < 0:
			turn_label.text = "You are spectating. %s's turn." % _player_name(
				active_players[int(state["turn"])]
			)
		elif state["turn"] == local_player:
			turn_label.text = "Your turn"
		else:
			turn_label.text = "%s's turn" % _player_name(active_players[int(state["turn"])])

	_refresh_actions()
	play_again_button.visible = winner >= 0 and active_players.has(local_id) and not connection_closed
	queue_button.visible = local_player < 0 and not connection_closed and not SticksNetwork.singleplayer
	queue_button.text = "Leave queue" if lobby_queue.has(local_id) else "Join queue"
	rollback_button.visible = _is_local_turn()
	rollback_button.disabled = (
		not rollback_available
		or rollback_pending
		or rollback_denied_player_id == local_id
	)
	forfeit_button.visible = (
		local_player >= 0
		and not state.is_empty()
		and state["winner"] < 0
		and active_players.size() == 2
		and not connection_closed
	)
	menu_button.text = "Main menu" if SticksNetwork.singleplayer else "Leave lobby"
	_refresh_choice_label()
	_update_split_right()


func _refresh_actions() -> void:
	var is_turn: bool = (
		local_player >= 0
		and not state.is_empty()
		and state["turn"] == local_player
		and state["winner"] < 0
		and active_players.size() == 2
		and not connection_closed
	)
	var own_hands: Array = state["hands"][local_player] if local_player >= 0 and not state.is_empty() else [0, 0]
	var opponent_hands: Array = state["hands"][1 - local_player] if local_player >= 0 and not state.is_empty() else [0, 0]
	var settings: Dictionary = state.get("settings", {})
	var can_attack: bool = is_turn and selected_source >= 0 and selected_source < 2 and own_hands[selected_source] > 0
	for hand in 2:
		source_buttons[hand].disabled = not is_turn or own_hands[hand] == 0
		opponent_buttons[hand].disabled = not can_attack or opponent_hands[hand] == 0
		var self_target_valid: bool = settings.get("self_hit", false) and hand != selected_source
		self_hit_buttons[hand].visible = settings.get("self_hit", false)
		self_hit_buttons[hand].disabled = not can_attack or not self_target_valid or own_hands[hand] == 0
		source_buttons[hand].button_pressed = selected_source == hand

	var split_possible: bool = false
	if local_player >= 0 and not state.is_empty():
		var total: int = own_hands[0] + own_hands[1]
		var new_left: int = int(split_left.value)
		var new_right: int = total - new_left
		split_possible = (
			new_left >= 0
			and new_left <= 4
			and new_right >= 0
			and new_right <= 4
			and (new_left != own_hands[0] or new_right != own_hands[1])
			and new_left != own_hands[1]
			and new_right != own_hands[0]
			and not state["split_used"]
		)
		split_left.min_value = max(0, total - 4)
		split_left.max_value = min(4, total)
		split_left.editable = is_turn and not state["split_used"] and _has_valid_split(total, own_hands)
	else:
		split_left.editable = false
	split_button.disabled = not is_turn or not split_possible


func _has_valid_split(total: int, hands: Array) -> bool:
	for left in range(max(0, total - 4), min(4, total) + 1):
		var right: int = total - left
		if (left != hands[0] or right != hands[1]) and left != hands[1] and right != hands[0]:
			return true
	return false


func _set_actions_enabled(enabled: bool) -> void:
	for button in source_buttons + opponent_buttons + self_hit_buttons:
		button.disabled = not enabled
	split_left.editable = enabled
	split_button.disabled = not enabled


func _update_split_right(value: float = -1.0) -> void:
	if state.is_empty() or local_player < 0:
		split_right_label.text = "Right hand: -"
		return
	var hands: Array = state["hands"][local_player]
	var right: int = hands[0] + hands[1] - int(split_left.value)
	split_right_label.text = "Right hand: %d" % right
	if value >= 0.0 and ui_built and _is_local_turn():
		_publish_choice_preview("Set split to %d left, %d right." % [
			int(split_left.value),
			right,
		])


func _player_name(peer_id: int) -> String:
	var color: String = Color.from_string(
		str(player_colors.get(peer_id, "#ffffff")),
		Color.WHITE
	).to_html().trim_prefix("#")
	return "[color=#%s]%s[/color]" % [color, _escape_bbcode(_plain_player_name(peer_id))]


func _plain_player_name(peer_id: int) -> String:
	if peer_id == HOST_PLAYER_ID:
		return str(player_names.get(peer_id, "Player 1"))
	if peer_id == AI_PLAYER_ID:
		return "AI"
	return str(player_names.get(peer_id, "Player %d" % (peer_id + 1)))


func _escape_bbcode(value: String) -> String:
	return value.replace("[", "[lb]")


func _return_to_menu() -> void:
	LowLevelNetworkHandler.stop_network()
	SticksNetwork.is_host = false
	SticksNetwork.singleplayer = false
	connection_closed = false
	get_tree().change_scene_to_file("res://sticks/scenes/main_menu.tscn")

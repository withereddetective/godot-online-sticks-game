extends Control

const STICK_TEXTURES: Array[Texture2D] = [
	preload("res://assets/one_stick.png"),
	preload("res://assets/two_stick.png"),
	preload("res://assets/three_stick.png"),
	preload("res://assets/four_stick.png"),
]
const HOST_PLAYER_ID: int = 256 # Outside ENet's 0-255 peer ID range.

var local_id: int = -1
var local_player: int = -1
var state: Dictionary = {}
var lobby_queue: Array[int] = []
var active_players: Array[int] = []
var player_names: Dictionary = {}
var host_settings: Dictionary = {}
var selected_source: int = -1
var connection_closed: bool = false
var has_registered: bool = false
var next_player_number: int = 2

var status_label: Label
var lobby_label: Label
var turn_label: Label
var player_labels: Array[Label] = []
var hand_values: Array = [[], []]
var source_buttons: Array[Button] = []
var opponent_buttons: Array[Button] = []
var self_hit_buttons: Array[Button] = []
var split_left: SpinBox
var split_right_label: Label
var split_button: Button
var play_again_button: Button


func _ready() -> void:
	_build_ui()
	SticksNetwork.peer_joined.connect(_on_peer_joined)
	SticksNetwork.peer_left.connect(_on_peer_left)
	SticksNetwork.server_message.connect(_on_server_message)
	SticksNetwork.client_message.connect(_on_client_message)
	SticksNetwork.client_connected.connect(_on_client_connected)
	SticksNetwork.client_disconnected.connect(_on_client_disconnected)
	SticksNetwork.client_connection_failed.connect(_on_client_connection_failed)
	if SticksNetwork.is_host:
		local_id = HOST_PLAYER_ID
		player_names[HOST_PLAYER_ID] = _display_name(SticksNetwork.local_player_name, "Player 1")
		host_settings = SticksNetwork.host_settings.duplicate(true)
		lobby_queue = [HOST_PLAYER_ID]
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


func _build_ui() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var background := ColorRect.new()
	background.color = Color("#171c2c")
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)

	var outer := MarginContainer.new()
	outer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	outer.add_theme_constant_override("margin_left", 8)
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

	lobby_label = Label.new()
	lobby_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lobby_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(lobby_label)

	turn_label = Label.new()
	turn_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	layout.add_child(turn_label)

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
		var player_label := Label.new()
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

	status_label = Label.new()
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(status_label)
	var menu_button := Button.new()
	menu_button.text = "Leave lobby"
	menu_button.pressed.connect(_return_to_menu)
	menu_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	layout.add_child(menu_button)


func _select_source(hand: int) -> void:
	selected_source = hand
	_refresh()


func _hit_opponent(hand: int) -> void:
	_send_action({"type": "hit", "source": selected_source, "target_player": 1 - local_player, "target_hand": hand})


func _hit_self(hand: int) -> void:
	_send_action({"type": "hit", "source": selected_source, "target_player": local_player, "target_hand": hand})


func _split_hands() -> void:
	_send_action({"type": "split", "left": int(split_left.value)})


func _send_action(action: Dictionary) -> void:
	if connection_closed or local_player < 0 or state.is_empty() or state["turn"] != local_player:
		return
	if SticksNetwork.is_host:
		_apply_host_action(local_player, action)
	else:
		SticksNetwork.send_to_server({"type": "action", "action": action})


func _apply_host_action(player: int, action: Dictionary) -> void:
	var error: String = SticksRules.apply_action(state, player, action)
	if not error.is_empty():
		status_label.text = error
		return
	var message: String = "Game in progress."
	if state["winner"] >= 0:
		message = "%s wins! Press Play Again to continue." % _player_name(
			active_players[int(state["winner"])]
		)
	_publish_lobby(message)


func _play_again() -> void:
	if connection_closed or state.is_empty() or state["winner"] < 0:
		return
	if not active_players.has(local_id):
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
	var queue_index: int = lobby_queue.find(peer_id)
	if queue_index >= 0:
		lobby_queue.remove_at(queue_index)
	player_names.erase(peer_id)
	if active_players.has(peer_id):
		var quit_player: int = active_players.find(peer_id)
		var survivor_id: int = active_players[1 - quit_player]
		active_players.clear()
		if not lobby_queue.has(survivor_id) and _is_connected(survivor_id):
			lobby_queue.push_front(survivor_id)
		if not state.is_empty():
			state["winner"] = 1 - quit_player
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
			_publish_lobby("%s joined the lobby." % _player_name(peer_id))
		"action":
			var player: int = active_players.find(peer_id)
			if player < 0:
				SticksNetwork.send_to_peer(peer_id, {"type": "error", "message": "Spectators cannot take game actions."})
				return
			var error: String = SticksRules.apply_action(state, player, message.get("action", {}))
			if not error.is_empty():
				SticksNetwork.send_to_peer(peer_id, {"type": "error", "message": error})
				return
			var result_message: String = "Game in progress."
			if state["winner"] >= 0:
				result_message = "%s wins! Press Play Again to continue." % _player_name(
					active_players[int(state["winner"])]
				)
			_publish_lobby(result_message)
		"play_again":
			if active_players.has(peer_id):
				_advance_match()


func _on_client_message(message: Dictionary) -> void:
	match message.get("type", ""):
		"lobby":
			var previous_player: int = local_player
			var received_state: Variant = message.get("state")
			state = received_state if received_state is Dictionary else {}
			local_id = int(message.get("local_id", -1))
			lobby_queue = _int_array(message.get("queue", []))
			active_players = _int_array(message.get("active", []))
			player_names = _name_dictionary(message.get("names", {}))
			local_player = active_players.find(local_id)
			if previous_player != local_player:
				selected_source = -1
			status_label.text = str(message.get("message", ""))
			_refresh()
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
	})


func _start_next_match(message: String) -> void:
	if not active_players.is_empty() or lobby_queue.size() < 2:
		return
	var first_player: int = lobby_queue.pop_front()
	var second_player: int = lobby_queue.pop_front()
	active_players = [first_player, second_player]
	state = SticksRules.new_game(host_settings)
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
		"local_id": recipient_id,
		"message": message,
	}


func _receive_lobby(message: Dictionary) -> void:
	var previous_player: int = local_player
	state = message["state"].duplicate(true)
	local_id = int(message["local_id"])
	lobby_queue = _int_array(message["queue"])
	active_players = _int_array(message["active"])
	player_names = _name_dictionary(message["names"])
	local_player = active_players.find(local_id)
	if previous_player != local_player:
		selected_source = -1
	status_label.text = str(message["message"])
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


func _wire_name_dictionary() -> Dictionary:
	var result: Dictionary = {}
	for peer_id: int in player_names:
		result[str(peer_id)] = player_names[peer_id]
	return result


func _add_peer_to_queue(peer_id: int) -> void:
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
			", ".join(waiting_order) if not waiting_order.is_empty() else _player_name(local_id)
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


func _update_split_right(_value: float = 0.0) -> void:
	if state.is_empty() or local_player < 0:
		split_right_label.text = "Right hand: -"
		return
	var hands: Array = state["hands"][local_player]
	var right: int = hands[0] + hands[1] - int(split_left.value)
	split_right_label.text = "Right hand: %d" % right


func _player_name(peer_id: int) -> String:
	if peer_id == HOST_PLAYER_ID:
		return str(player_names.get(peer_id, "Player 1"))
	return str(player_names.get(peer_id, "Player %d" % (peer_id + 1)))


func _return_to_menu() -> void:
	LowLevelNetworkHandler.stop_network()
	SticksNetwork.is_host = false
	connection_closed = false
	get_tree().change_scene_to_file("res://sticks/scenes/main_menu.tscn")

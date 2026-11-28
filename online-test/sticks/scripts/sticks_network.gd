extends Node

signal peer_joined(peer_id: int)
signal peer_left(peer_id: int)
signal server_message(peer_id: int, message: Dictionary)
signal client_message(message: Dictionary)
signal client_connected
signal client_disconnected
signal client_connection_failed

const PACKET_TYPE: int = 20
const MAX_CLIENTS: int = 32

var is_host: bool = false
var singleplayer: bool = false
var singleplayer_settings: Dictionary = {
	"exact_five": false,
	"split_is_turn": false,
	"self_hit": false,
}
var host_settings: Dictionary = {}
var peer_players: Dictionary = {}
var peer_names: Dictionary = {}
var peer_colors: Dictionary = {}
var local_player_name: String = ""
var local_player_color: String = "#ffffff"
var client_is_connected: bool = false
var network_port: int = 42869


func _ready() -> void:
	LowLevelNetworkHandler.on_peer_connected.connect(_on_peer_connected)
	LowLevelNetworkHandler.on_peer_disconnected.connect(_on_peer_disconnected)
	ServerNetworkGlobals.handle_sticks_game_packet.connect(_on_server_packet)
	ClientNetworkGlobals.handle_sticks_game_packet.connect(_on_client_packet)
	LowLevelNetworkHandler.on_connected_to_server.connect(_on_client_connected)
	LowLevelNetworkHandler.on_disconnected_to_server.connect(_on_client_disconnected)
	LowLevelNetworkHandler.on_connection_failed.connect(_on_client_connection_failed)


func start_host(
	port: int,
	settings: Dictionary,
	player_name: String = "",
	player_color: Color = Color.WHITE
) -> bool:
	LowLevelNetworkHandler.stop_network()
	is_host = true
	singleplayer = false
	network_port = port
	host_settings = settings.duplicate(true)
	local_player_name = _clean_player_name(player_name)
	local_player_color = "#" + player_color.to_html(false).trim_prefix("#")
	client_is_connected = false
	peer_players.clear()
	peer_names.clear()
	peer_colors.clear()
	LowLevelNetworkHandler.start_server("0.0.0.0", port)
	return LowLevelNetworkHandler.connection != null


func start_client(
	address: String,
	port: int,
	player_name: String = "",
	player_color: Color = Color.WHITE
) -> bool:
	LowLevelNetworkHandler.stop_network()
	is_host = false
	singleplayer = false
	network_port = port
	local_player_name = _clean_player_name(player_name)
	local_player_color = "#" + player_color.to_html(false).trim_prefix("#")
	client_is_connected = false
	peer_players.clear()
	peer_names.clear()
	peer_colors.clear()
	LowLevelNetworkHandler.start_client(address, port)
	return LowLevelNetworkHandler.connection != null


func send_to_peer(peer_id: int, message: Dictionary) -> void:
	if not LowLevelNetworkHandler.client_peers.has(peer_id):
		push_error("Cannot send sticks message: peer is not connected.")
		return
	LowLevelNetworkHandler.client_peers[peer_id].send(
		0, _encode_message(message), ENetPacketPeer.FLAG_RELIABLE
	)


func send_to_server(message: Dictionary) -> void:
	var peer: ENetPacketPeer = LowLevelNetworkHandler.server_peer
	if peer == null:
		push_error("Cannot send sticks message: not connected to a server.")
		return
	peer.send(0, _encode_message(message), ENetPacketPeer.FLAG_RELIABLE)


func _on_peer_connected(peer_id: int) -> void:
	if peer_players.size() >= MAX_CLIENTS:
		LowLevelNetworkHandler.client_peers[peer_id].peer_disconnect()
		return
	peer_players[peer_id] = 1
	peer_joined.emit(peer_id)


func _on_peer_disconnected(peer_id: int) -> void:
	if peer_players.erase(peer_id):
		peer_left.emit(peer_id)
	peer_names.erase(peer_id)
	peer_colors.erase(peer_id)


func _on_server_packet(peer_id: int, data: PackedByteArray) -> void:
	if not peer_players.has(peer_id):
		return
	var message: Dictionary = _decode_message(data)
	if not message.is_empty():
		if message.get("type", "") == "register":
			peer_names[peer_id] = _clean_player_name(str(message.get("name", "")))
			peer_colors[peer_id] = _clean_player_color(str(message.get("color", "#ffffff")))
		server_message.emit(peer_id, message)


func _on_client_packet(data: PackedByteArray) -> void:
	var message: Dictionary = _decode_message(data)
	if not message.is_empty():
		client_message.emit(message)


func _on_client_connected() -> void:
	client_is_connected = true
	client_connected.emit()


func _on_client_disconnected() -> void:
	client_is_connected = false
	client_disconnected.emit()


func _on_client_connection_failed() -> void:
	client_is_connected = false
	client_connection_failed.emit()


func _clean_player_name(player_name: String) -> String:
	return player_name.strip_edges().left(24)


func _clean_player_color(value: String) -> String:
	return "#" + Color.from_string(value, Color.WHITE).to_html(false).trim_prefix("#")


func _encode_message(message: Dictionary) -> PackedByteArray:
	var packet: PackedByteArray = PackedByteArray([PACKET_TYPE])
	packet.append_array(JSON.stringify(message).to_utf8_buffer())
	return packet


func _decode_message(data: PackedByteArray) -> Dictionary:
	if data.size() < 2 or data.decode_u8(0) != PACKET_TYPE:
		return {}
	var parsed: Variant = JSON.parse_string(data.slice(1).get_string_from_utf8())
	if parsed is Dictionary:
		return parsed
	push_warning("Ignoring malformed sticks game packet.")
	return {}

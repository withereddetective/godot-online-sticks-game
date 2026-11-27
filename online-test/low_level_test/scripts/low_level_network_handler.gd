extends Node

# server signals
signal on_peer_connected(peer_id: int)
signal on_peer_disconnected(peer_id: int)
signal on_server_packet(peer_id: int, data: PackedByteArray)

# client signals
signal on_connected_to_server()
signal on_disconnected_to_server()
signal on_connection_failed()
signal on_client_packet(data: PackedByteArray)

const CLIENT_CONNECT_TIMEOUT: float = 10.0
const PEER_TIMEOUT_FACTOR: int = 4
const PEER_TIMEOUT_MIN_MS: int = 2000
const PEER_TIMEOUT_MAX_MS: int = 5000
const PEER_PING_INTERVAL_MS: int = 500

# server variables
var available_peer_ids: Array = range(255, -1, -1)
var client_peers: Dictionary[int, ENetPacketPeer]

# client variables
var server_peer: ENetPacketPeer

# general variables
var connection: ENetConnection
var is_server: bool = false
var client_connect_elapsed: float = 0.0
var client_has_connected: bool = false

func _process(delta: float) -> void:
	if connection == null: return
	
	handle_events()
	if connection == null or is_server or client_has_connected:
		return
	client_connect_elapsed += delta
	if client_connect_elapsed >= CLIENT_CONNECT_TIMEOUT:
		disconnected_to_server()


func handle_events() -> void:
	var packet_event: Array = connection.service()
	var event_type: ENetConnection.EventType = packet_event[0]
	
	while event_type != ENetConnection.EVENT_NONE:
		var peer: ENetPacketPeer = packet_event[1]
		
		match event_type:
			ENetConnection.EVENT_ERROR:
				push_warning("package resulted in an unknown error")
				return
			
			ENetConnection.EVENT_CONNECT:
				if is_server:
					peer_connected(peer)
				else:
					connected_to_server()
			
			ENetConnection.EVENT_DISCONNECT:
				if is_server:
					peer_disconnected(peer)
				else:
					disconnected_to_server()
					return
			
			ENetConnection.EVENT_RECEIVE:
				if is_server:
					on_server_packet.emit(peer.get_meta("id"), peer.get_packet())
				else:
					on_client_packet.emit(peer.get_packet())
		
		packet_event = connection.service()
		event_type = packet_event[0]


func start_server(ip_address: String = "127.0.0.1", port: int = 42869) -> void:
	connection = ENetConnection.new()
	var error: Error = connection.create_host_bound(ip_address, port)
	if error:
		print("server starting failed: ", error_string(error))
		connection = null
		return
	
	print("server started")
	is_server = true


func peer_connected(peer: ENetPacketPeer) -> void:
	var peer_id: int = available_peer_ids.pop_back()
	_configure_peer(peer)
	peer.set_meta("id", peer_id)
	client_peers[peer_id] = peer
	print("peer connected with assigned id: ", peer_id)
	on_peer_connected.emit(peer_id)


func peer_disconnected(peer: ENetPacketPeer) -> void:
	var peer_id: int = peer.get_meta("id")
	available_peer_ids.push_back(peer_id)
	client_peers.erase(peer_id)
	print("successfully disconnected: ", peer_id, " from server")
	on_peer_disconnected.emit(peer_id)


func start_client(ip_address: String = "127.0.0.1", port: int = 42869) -> void:
	connection = ENetConnection.new()
	var error: Error = connection.create_host(1)
	if error:
		print("server starting failed: ", error_string(error))
		connection = null
		return
	
	print("client started")
	server_peer = connection.connect_to_host(ip_address, port)
	if server_peer == null:
		push_error("client connection could not be created")
		connection.destroy()
		connection = null


func disconnect_client() -> void:
	if is_server: return
	
	server_peer.peer_disconnect()


func stop_network() -> void:
	if connection != null:
		connection.destroy()
	connection = null
	server_peer = null
	client_peers.clear()
	is_server = false
	client_connect_elapsed = 0.0
	client_has_connected = false


func connected_to_server() -> void:
	client_has_connected = true
	client_connect_elapsed = 0.0
	if server_peer != null:
		_configure_peer(server_peer)
	print("successfully connected to server")
	on_connected_to_server.emit()


func _configure_peer(peer: ENetPacketPeer) -> void:
	peer.ping_interval(PEER_PING_INTERVAL_MS)
	peer.set_timeout(PEER_TIMEOUT_FACTOR, PEER_TIMEOUT_MIN_MS, PEER_TIMEOUT_MAX_MS)


func disconnected_to_server() -> void:
	var failed_before_connect: bool = not client_has_connected
	stop_network()
	if failed_before_connect:
		push_warning("Could not connect to server before the connection timed out.")
		on_connection_failed.emit()
	else:
		print("successfully disconnected from server")
		on_disconnected_to_server.emit()

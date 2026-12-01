extends Node
## Host-star transport: one WebRTC connection per guest, with separate control/state channels,
## numeric room-code discovery, public lobby browser support, and live UDP/SCTP RTT ping.

signal status_changed(text: String)
signal room_joined
signal peer_connected(id: String)
signal peer_disconnected(id: String)
signal data_connected
signal partner_left
signal packet_received(packet: Dictionary)
signal code_rotated(new_code: String)
signal room_unlocked
signal kicked_by_host
signal lobbies_loaded(lobbies: Array, error: String)
signal ping_updated(pings: Dictionary)

const FALLBACK_ICE := [{"urls": ["stun:stun.cloudflare.com:3478"]}]
const MAX_PACKET_BYTES := 32768
# webrtc-native's WebRTCLibDataChannel::_get_max_packet_size returns 16384. PacketPeer
# does not bind this C++ accessor to GDScript; also respect the remote SCTP SDP limit.
const NATIVE_CHANNEL_LIMIT := 16384
const DEPLOYED_ENDPOINT := "https://episode-one-racer-signaling.nuclearmeltdown.workers.dev"
const PING_INTERVAL := 1.5
const HEARTBEAT_INTERVAL := 30.0
const CODE_PATTERN := "^\\d{6}$"
const UUID_PATTERN := "^[a-fA-F0-9-]{36}$"
const MpSessionStateScript := preload("res://scripts/mp_session_state.gd")

class Link extends RefCounted:
	var peer: WebRTCPeerConnection
	var control: WebRTCDataChannel
	var state: WebRTCDataChannel
	var connected := false
	var remote_description_ready := false
	var max_packet_size := MAX_PACKET_BYTES if OS.has_feature("web") else NATIVE_CHANNEL_LIMIT
	var pending_candidates: Array[Dictionary] = []
	var pending_sessions: Array[Dictionary] = []

var room_id := ""
var room_code := ""
var role := ""
var peer_id := ""
var signaling_endpoint := ""
var connected := false
var room_locked := false
var peer_pings: Dictionary = {}
var mp: Node

var _socket: WebSocketPeer
var _links: Dictionary[String, Link] = {}
var _known_peers: Dictionary[String, bool] = {}
var _ice_request: HTTPRequest
var _lobbies_request: HTTPRequest
var _ice_servers: Array = FALLBACK_ICE.duplicate(true)
var _ice_ready := false
var _last_socket_state := WebSocketPeer.STATE_CLOSED
var _ping_timer := 0.0
var _heartbeat_timer := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mp = MpSessionStateScript.new()
	mp.name = "MpSessionState"
	add_child(mp)
	mp.setup(self)


func in_room() -> bool:
	return _socket != null and not room_id.is_empty()


func ping_of(id: String) -> int:
	return int(peer_pings[id]) if peer_pings.has(id) else -1


func my_ping_ms() -> int:
	if role == "host":
		return 0
	return ping_of(peer_id)


func max_guest_ping_ms() -> int:
	var worst := -1
	for id in connected_peer_ids():
		var p := ping_of(id)
		if p >= 0:
			worst = maxi(worst, p)
	return worst


func endpoint() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--signaling-url="):
			return arg.substr(16).strip_edges().trim_suffix("/")
	var configured := OS.get_environment("EOR_SIGNALING_URL").strip_edges().trim_suffix("/")
	return configured if not configured.is_empty() else DEPLOYED_ENDPOINT


func _normalize_ws_base(server_endpoint: String) -> String:
	var base := server_endpoint.strip_edges().trim_suffix("/")
	if base.is_empty():
		base = endpoint()
	if base.begins_with("https://"):
		base = "wss://" + base.substr(8)
	elif base.begins_with("http://"):
		base = "ws://" + base.substr(7)
	return base


func connected_peer_ids() -> Array[String]:
	var ids: Array[String] = []
	for id in _links:
		if _links[id].connected:
			ids.append(id)
	ids.sort()
	return ids


func _process(delta: float) -> void:
	if _socket:
		var active_socket := _socket
		active_socket.poll()
		var socket_state := active_socket.get_ready_state()
		if socket_state == WebSocketPeer.STATE_OPEN:
			while _socket == active_socket and active_socket.get_available_packet_count() > 0:
				_handle_signal(active_socket.get_packet().get_string_from_utf8())
			if role == "host" and not room_id.is_empty():
				_heartbeat_timer += delta
				if _heartbeat_timer >= HEARTBEAT_INTERVAL:
					_heartbeat_timer = 0.0
					_send_signaling({"type": "heartbeat"})
		elif socket_state == WebSocketPeer.STATE_CLOSED and _last_socket_state != WebSocketPeer.STATE_CLOSED:
			_end_room(Ui320.own("Connection to room lost.", "Verbindung zur Lobby getrennt."))
		_last_socket_state = socket_state
	for id: String in _links.keys():
		var link: Link = _links.get(id)
		if link == null or link.peer == null:
			continue
		link.peer.poll()
		if _links.get(id) != link:
			continue
		var conn_state := link.peer.get_connection_state()
		if conn_state == WebRTCPeerConnection.STATE_FAILED or conn_state == WebRTCPeerConnection.STATE_CLOSED:
			_drop_link(id)
			continue
		var control_state := link.control.get_ready_state()
		var snapshot_state := link.state.get_ready_state()
		if control_state == WebRTCDataChannel.STATE_OPEN and snapshot_state == WebRTCDataChannel.STATE_OPEN:
			if not link.connected:
				link.connected = true
				connected = true
				status_changed.emit(Ui320.own("Connected.", "Verbunden."))
				peer_connected.emit(id)
				data_connected.emit()
			for channel in [link.control, link.state]:
				while _links.get(id) == link and channel.get_available_packet_count() > 0:
					var bytes: PackedByteArray = channel.get_packet()
					if bytes.size() <= MAX_PACKET_BYTES:
						_handle_data(bytes.get_string_from_utf8(), id)
		elif link.connected and (control_state == WebRTCDataChannel.STATE_CLOSED or snapshot_state == WebRTCDataChannel.STATE_CLOSED):
			_drop_link(id)
	if role == "host" and connected:
		_ping_timer += delta
		if _ping_timer >= PING_INTERVAL:
			_ping_timer = 0.0
			_send_pings()


func _send_pings() -> void:
	var now := Time.get_ticks_msec()
	peer_pings["host"] = 0
	for id in connected_peer_ids():
		send_packet({"type": "_ping", "t": now}, id, true)
	send_packet({"type": "_pings", "pings": peer_pings}, "", true)


func create_room(server_endpoint: String = "", preferred_code: String = "") -> Error:
	disconnect_session()
	var base := _normalize_ws_base(server_endpoint)
	if not (base.begins_with("ws://") or base.begins_with("wss://")):
		status_changed.emit(Ui320.own("Online service is not configured.", "Der Onlinedienst ist noch nicht konfiguriert."))
		return ERR_UNCONFIGURED
	var clean_pref := preferred_code.strip_edges()
	var path := "%s/ws/host" % base
	if not clean_pref.is_empty():
		var code_re := RegEx.new()
		code_re.compile(CODE_PATTERN)
		if code_re.search(clean_pref) == null:
			status_changed.emit(Ui320.own("Lobby code must be 6 digits.", "Der Lobby-Code muss aus sechs Ziffern bestehen."))
			return ERR_INVALID_PARAMETER
		path += "?code=%s" % clean_pref
		room_code = clean_pref
	role = "host"
	signaling_endpoint = base
	return _connect_socket(path, Ui320.own("Creating lobby...", "Erstelle Lobby..."))


func join_by_code(code: String, server_endpoint: String = "") -> Error:
	disconnect_session()
	var clean_code := code.strip_edges()
	var code_re := RegEx.new()
	code_re.compile(CODE_PATTERN)
	if code_re.search(clean_code) == null:
		status_changed.emit(Ui320.own("Lobby code must be 6 digits.", "Der Lobby-Code muss aus sechs Ziffern bestehen."))
		return ERR_INVALID_PARAMETER
	var base := _normalize_ws_base(server_endpoint)
	if not (base.begins_with("ws://") or base.begins_with("wss://")):
		status_changed.emit(Ui320.own("Online service is not configured.", "Der Onlinedienst ist noch nicht konfiguriert."))
		return ERR_UNCONFIGURED
	room_code = clean_code
	role = "guest"
	signaling_endpoint = base
	return _connect_socket("%s/ws/code/%s?role=guest" % [base, room_code], Ui320.own("Connecting to lobby %s...", "Verbinde mit Code %s...") % room_code)


func join_public_room(target_room_id: String, server_endpoint: String = "") -> Error:
	disconnect_session()
	var clean_id := target_room_id.strip_edges().to_lower()
	var uuid_re := RegEx.new()
	uuid_re.compile(UUID_PATTERN)
	if uuid_re.search(clean_id) == null:
		status_changed.emit(Ui320.own("Invalid lobby ID.", "Ungültige Lobby-Kennung."))
		return ERR_INVALID_PARAMETER
	var base := _normalize_ws_base(server_endpoint)
	if not (base.begins_with("ws://") or base.begins_with("wss://")):
		status_changed.emit(Ui320.own("Online service is not configured.", "Der Onlinedienst ist noch nicht konfiguriert."))
		return ERR_UNCONFIGURED
	room_id = clean_id
	role = "guest"
	signaling_endpoint = base
	return _connect_socket("%s/ws/room/%s?role=guest" % [base, clean_id], Ui320.own("Joining public lobby...", "Trete öffentlicher Lobby bei..."))


func open_room(server_endpoint: String, code: String, as_host: bool) -> Error:
	return create_room(server_endpoint, code) if as_host else join_by_code(code, server_endpoint)


func _connect_socket(url: String, initial_status: String) -> Error:
	_socket = WebSocketPeer.new()
	var err := _socket.connect_to_url(url)
	if err != OK:
		_socket = null
		status_changed.emit(Ui320.own("Could not reach online service.", "Onlinedienst nicht erreichbar."))
		return err
	_last_socket_state = WebSocketPeer.STATE_CONNECTING
	status_changed.emit(initial_status)
	return OK


func fetch_public_lobbies(server_endpoint: String = "") -> Error:
	var base := _normalize_ws_base(server_endpoint)
	if not (base.begins_with("ws://") or base.begins_with("wss://")):
		lobbies_loaded.emit([], Ui320.own("Online service is not configured.", "Der Onlinedienst ist noch nicht konfiguriert."))
		return ERR_UNCONFIGURED
	if _lobbies_request:
		_lobbies_request.cancel_request()
		_lobbies_request.queue_free()
		_lobbies_request = null
	_lobbies_request = HTTPRequest.new()
	_lobbies_request.timeout = 8.0
	add_child(_lobbies_request)
	_lobbies_request.request_completed.connect(_on_lobbies_response)
	var http_base := base.replace("wss://", "https://").replace("ws://", "http://")
	var err := _lobbies_request.request("%s/lobbies" % http_base)
	if err != OK:
		_lobbies_request.queue_free()
		_lobbies_request = null
		lobbies_loaded.emit([], Ui320.own("Could not reach lobby server.", "Lobby-Server nicht erreichbar."))
	return err


func _on_lobbies_response(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if _lobbies_request:
		_lobbies_request.queue_free()
		_lobbies_request = null
	if result != HTTPRequest.RESULT_SUCCESS or response_code != 200:
		lobbies_loaded.emit([], Ui320.own("Server unreachable (HTTP %d).", "Server nicht erreichbar (HTTP %d).") % response_code)
		return
	var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
	if parsed is Dictionary and parsed.get("lobbies") is Array:
		lobbies_loaded.emit(parsed.lobbies, "")
	else:
		lobbies_loaded.emit([], Ui320.own("Invalid server response.", "Ungültige Antwort vom Lobby-Server."))


func send_packet(packet: Dictionary, to_peer: String = "", unreliable: bool = false) -> Error:
	var destinations: Array[String] = []
	if to_peer.is_empty():
		destinations = connected_peer_ids()
	elif role == "guest" and to_peer != "host":
		return ERR_UNAUTHORIZED
	elif _links.has(to_peer) and _links[to_peer].connected:
		destinations.append(to_peer)
	if destinations.is_empty():
		return ERR_UNAVAILABLE
	var bytes := JSON.stringify(packet).to_utf8_buffer()
	if bytes.size() > MAX_PACKET_BYTES:
		return ERR_INVALID_DATA
	for id in destinations:
		if bytes.size() > _links[id].max_packet_size:
			return ERR_INVALID_DATA
	var result := OK
	for id in destinations:
		var channel := _links[id].state if unreliable else _links[id].control
		# Superseded snapshots must not build an unlimited send backlog.
		if unreliable and channel.get_buffered_amount() > MAX_PACKET_BYTES * 8:
			result = ERR_BUSY
			continue
		var err := channel.put_packet(bytes)
		if err != OK:
			result = err
	return result


func lock_room() -> Error:
	return _host_signal({"type": "lock"})


func unlock_room() -> Error:
	room_locked = false
	return _host_signal({"type": "unlock"})


func rotate_room_code() -> Error:
	return _host_signal({"type": "rotate_code"})


func update_room_meta(lobby_name: String, host_name: String, is_public: bool, settings: Dictionary) -> Error:
	return _host_signal({
		"type": "meta",
		"lobby_name": lobby_name,
		"host_name": host_name,
		"is_public": is_public,
		"settings": settings,
	})


func kick_peer(target_peer_id: String) -> Error:
	return _host_signal({"type": "kick", "target": target_peer_id})


func _host_signal(payload: Dictionary) -> Error:
	if role != "host":
		return ERR_UNAUTHORIZED
	if _socket == null or _socket.get_ready_state() != WebSocketPeer.STATE_OPEN:
		return ERR_UNAVAILABLE
	return _socket.send_text(JSON.stringify(payload))


func disconnect_session() -> void:
	connected = false
	room_id = ""
	room_code = ""
	role = ""
	peer_id = ""
	room_locked = false
	peer_pings.clear()
	_ping_timer = 0.0
	_heartbeat_timer = 0.0
	_ice_ready = false
	_ice_servers = FALLBACK_ICE.duplicate(true)
	if _ice_request:
		_ice_request.cancel_request()
		_ice_request.queue_free()
		_ice_request = null
	if _lobbies_request:
		_lobbies_request.cancel_request()
		_lobbies_request.queue_free()
		_lobbies_request = null
	for link in _links.values():
		_close_link(link)
	_links.clear()
	_known_peers.clear()
	if _socket:
		if _socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
			_socket.send_text(JSON.stringify({"type": "leave"}))
		_socket.close(1000, "left room")
		_socket = null
	_last_socket_state = WebSocketPeer.STATE_CLOSED
	status_changed.emit(Ui320.own("Disconnected.", "Getrennt."))


func _end_room(message: String) -> void:
	var ids := connected_peer_ids()
	var had_room := not room_id.is_empty() or not room_code.is_empty()
	disconnect_session()
	for id in ids:
		peer_disconnected.emit(id)
	status_changed.emit(message)
	if had_room:
		partner_left.emit()


func _close_link(link: Link) -> void:
	if link.control:
		link.control.close()
	if link.state:
		link.state.close()
	if link.peer:
		link.peer.close()


func _drop_link(id: String) -> void:
	if role == "guest" and id == "host":
		_end_room(Ui320.own("Connection to host lost.", "Verbindung zum Host getrennt."))
		return
	var link: Link = _links.get(id)
	var was_connected := link != null and link.connected
	if link:
		_close_link(link)
	_links.erase(id)
	_known_peers.erase(id)
	peer_pings.erase(id)
	connected = not connected_peer_ids().is_empty()
	if was_connected:
		peer_disconnected.emit(id)
		if not connected:
			partner_left.emit()


func _handle_signal(raw: String) -> void:
	var parsed: Variant = JSON.parse_string(raw)
	if not parsed is Dictionary:
		return
	var message: Dictionary = parsed
	match String(message.get("type", "")):
		"joined":
			peer_id = String(message.get("peer_id", ""))
			var rid := String(message.get("room_id", ""))
			if not rid.is_empty():
				room_id = rid
			var c := String(message.get("code", ""))
			if not c.is_empty():
				room_code = c
			if peer_id.is_empty() or room_id.is_empty() or (role == "host" and peer_id != "host"):
				_end_room(Ui320.own("Invalid participant ID from server.", "Ungültige Teilnehmerkennung vom Server."))
				return
			if role == "host":
				peer_pings["host"] = 0
				_heartbeat_timer = 0.0
				status_changed.emit(Ui320.own("Lobby %s open. Waiting for racers...", "Lobby %s offen. Warte auf Mitspieler...") % room_code)
			else:
				status_changed.emit(Ui320.own("Connected. Waiting for host...", "Verbunden. Warte auf Host..."))
			room_joined.emit()
			_request_ice(String(message.get("token", "")))
		"peer_joined":
			var id := String(message.get("peer_id", ""))
			if id.is_empty() or id == peer_id or (role == "guest" and id != "host"):
				return
			_known_peers[id] = true
			_try_start_webrtc(id)
		"session", "candidate":
			var id := String(message.get("from", ""))
			if not _known_peers.has(id) or String(message.get("to", "")) != peer_id:
				return
			var link: Link = _links.get(id)
			if link == null:
				link = Link.new()
				_links[id] = link
			if message.type == "session":
				if link.peer:
					_apply_remote_session(id, message)
				else:
					link.pending_sessions.append(message.duplicate(true))
			elif link.remote_description_ready:
				_add_candidate(id, message)
			else:
				link.pending_candidates.append(message.duplicate(true))
		"peer_left":
			_drop_link(String(message.get("peer_id", "")))
		"room_closed":
			_end_room(Ui320.own("The host closed the lobby.", "Der Host hat die Lobby geschlossen."))
		"kicked":
			status_changed.emit(Ui320.t("M405"))
			kicked_by_host.emit()
			disconnect_session()
		"code_rotated":
			var next_code := String(message.get("code", ""))
			if not next_code.is_empty():
				room_code = next_code
				code_rotated.emit(room_code)
				status_changed.emit(Ui320.own("New lobby code generated.", "Neuer Lobby-Code erzeugt."))
		"locked":
			room_locked = true
		"unlocked":
			room_locked = false
			room_unlocked.emit()
		"meta_updated":
			pass
		"error":
			status_changed.emit(String(message.get("message", Ui320.own("Connection error.", "Verbindungsfehler."))))


func _request_ice(token: String) -> void:
	if token.is_empty() or room_id.is_empty():
		_finish_ice()
		return
	_ice_request = HTTPRequest.new()
	_ice_request.timeout = 12.0
	add_child(_ice_request)
	_ice_request.request_completed.connect(_on_ice_response)
	var http_base := signaling_endpoint.replace("wss://", "https://").replace("ws://", "http://")
	var url := "%s/ice/%s?token=%s" % [http_base, room_id, token.uri_encode()]
	if _ice_request.request(url) != OK:
		_finish_ice()


func _on_ice_response(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result == HTTPRequest.RESULT_SUCCESS and response_code == 200:
		var parsed: Variant = JSON.parse_string(body.get_string_from_utf8())
		if parsed is Dictionary and parsed.get("iceServers") is Array:
			_ice_servers = parsed.iceServers
	else:
		status_changed.emit(Ui320.own("Relay unavailable; using direct connection.", "Relay nicht verfügbar; direkte Verbindung aktiv."))
	_finish_ice()


func _finish_ice() -> void:
	_ice_ready = true
	if _ice_request:
		_ice_request.queue_free()
		_ice_request = null
	for id in _known_peers:
		_try_start_webrtc(id)


func _try_start_webrtc(id: String) -> void:
	if not _ice_ready:
		return
	var link: Link = _links.get(id)
	if link == null:
		link = Link.new()
		_links[id] = link
	if link.peer:
		return
	link.peer = WebRTCPeerConnection.new()
	var err := link.peer.initialize({"iceServers": _ice_servers})
	if err != OK:
		_drop_link(id)
		status_changed.emit(Ui320.own("Connection init failed (%s).", "Verbindungsstart fehlgeschlagen (%s).") % error_string(err))
		return
	link.peer.session_description_created.connect(_on_session_description_created.bind(id))
	link.peer.ice_candidate_created.connect(_on_ice_candidate_created.bind(id))
	link.control = link.peer.create_data_channel("control", {"id": 1, "negotiated": true, "ordered": true})
	link.state = link.peer.create_data_channel("state", {"id": 2, "negotiated": true, "ordered": false, "maxRetransmits": 0})
	if link.control == null or link.state == null:
		_drop_link(id)
		status_changed.emit(Ui320.own("Data channels could not be opened.", "Datenkanäle konnten nicht geöffnet werden."))
		return
	if role == "host":
		var offer_error := link.peer.create_offer()
		if offer_error != OK:
			status_changed.emit(Ui320.own("Connection offer failed (%s).", "Verbindungsangebot fehlgeschlagen (%s).") % error_string(offer_error))
	for message in link.pending_sessions:
		_apply_remote_session(id, message)
	link.pending_sessions.clear()


func _on_session_description_created(kind: String, sdp: String, id: String) -> void:
	var link: Link = _links.get(id)
	if link == null:
		return
	var err := link.peer.set_local_description(kind, sdp)
	if err != OK:
		status_changed.emit(Ui320.own("Local session setup failed (%s).", "Lokale Verbindungsdaten fehlgeschlagen (%s).") % error_string(err))
		return
	_send_signaling({"type": "session", "sdp_type": kind, "sdp": sdp, "to": id})


func _on_ice_candidate_created(mid: String, index: int, candidate: String, id: String) -> void:
	_send_signaling({"type": "candidate", "mid": mid, "index": index, "candidate": candidate, "to": id})


func _send_signaling(message: Dictionary) -> void:
	if _socket and _socket.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_socket.send_text(JSON.stringify(message))


func _add_candidate(id: String, candidate: Dictionary) -> void:
	var link: Link = _links.get(id)
	if link == null or link.peer == null:
		return
	var err := link.peer.add_ice_candidate(String(candidate.mid), int(candidate.index), String(candidate.candidate))
	if err != OK:
		status_changed.emit(Ui320.own("Route candidate rejected (%s).", "Verbindungsroute abgelehnt (%s).") % error_string(err))


func _apply_remote_session(id: String, message: Dictionary) -> void:
	var link: Link = _links.get(id)
	if link == null or link.peer == null:
		return
	var sdp := String(message.get("sdp", ""))
	# PacketPeer's C++ get_max_packet_size is not exposed to GDScript. Respect the
	# remote SCTP limit advertised in SDP; put_packet also reports native send errors.
	for line in sdp.split("\n"):
		if line.begins_with("a=max-message-size:"):
			var maximum := line.substr(19).strip_edges().to_int()
			if maximum > 0:
				link.max_packet_size = mini(link.max_packet_size, maximum)
	var err := link.peer.set_remote_description(String(message.get("sdp_type", "")), sdp)
	if err != OK:
		status_changed.emit(Ui320.own("Remote session setup failed (%s).", "Verbindungsaufbau fehlgeschlagen (%s).") % error_string(err))
		return
	link.remote_description_ready = true
	for candidate in link.pending_candidates:
		_add_candidate(id, candidate)
	link.pending_candidates.clear()


func _handle_data(raw: String, sender: String) -> void:
	var parsed: Variant = JSON.parse_string(raw)
	if not parsed is Dictionary:
		return
	var kind := String(parsed.get("type", ""))
	if kind == "_ping" and role == "guest" and sender == "host":
		send_packet({"type": "_pong", "t": int(parsed.get("t", 0))}, "host", true)
		return
	if kind == "_pong" and role == "host" and sender != "host":
		var sent := int(parsed.get("t", 0))
		var rtt := clampi(Time.get_ticks_msec() - sent, 0, 9999)
		if peer_pings.has(sender):
			peer_pings[sender] = int(round(0.7 * float(peer_pings[sender]) + 0.3 * float(rtt)))
		else:
			peer_pings[sender] = rtt
		ping_updated.emit(peer_pings)
		return
	if kind == "_pings" and role == "guest" and sender == "host":
		var incoming = parsed.get("pings")
		if incoming is Dictionary:
			var next: Dictionary = {}
			for k in incoming:
				next[String(k)] = int(incoming[k])
			peer_pings = next
			ping_updated.emit(peer_pings)
		return
	# The peer connection, never a claimed field in the payload, identifies its sender.
	parsed["_sender"] = sender
	packet_received.emit(parsed)

extends Node
## Three actual native WebRTC processes: routing, sender isolation, both channels and guest loss.

var _role := ""
var _finished := false
var _started := false
var _received: Dictionary = {}
var _departing := ""
var _guest_complete := false


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--test-role="):
			_role = arg.substr(12)
	OnlineSession.room_joined.connect(_on_joined)
	OnlineSession.peer_connected.connect(_on_connected)
	OnlineSession.peer_disconnected.connect(_on_disconnected)
	OnlineSession.packet_received.connect(_on_packet)
	OnlineSession.partner_left.connect(_on_partner_left)
	OnlineSession.ping_updated.connect(_on_ping_updated)
	if _role != "host" and _role != "guest":
		_finish(1, "missing --test-role=host|guest")
		return
	if OnlineSession.open_room("http://127.0.0.1:8787", "482910", _role == "host") != OK:
		_finish(1, "could not open signaling room")
		return
	_timeout()


func _on_joined() -> void:
	print("ROOM_READY ", _role, " ", OnlineSession.peer_id)


func _on_connected(id: String) -> void:
	var link = OnlineSession._links[id]
	if link.control.get_id() != 1 or not link.control.is_ordered() \
			or link.state.get_id() != 2 or link.state.is_ordered() or link.state.get_max_retransmits() != 0:
		_finish(1, "control/state channel negotiation differs from intended transport")
		return
	print("WEBRTC_READY ", _role, " ", id)
	if _role == "host" and OnlineSession.connected_peer_ids().size() == 2 and not _started:
		_started = true
		await get_tree().create_timer(0.25).timeout
		var ids := OnlineSession.connected_peer_ids()
		if OnlineSession.send_packet({"type": "too_large", "payload": "x".repeat(33000)}) != ERR_INVALID_DATA:
			_finish(1, "oversized application packet was accepted")
			return
		_send({"type": "ping", "peers": ids})
		_send({"type": "state_probe"}, "", true)
		_send({"type": "large_state", "payload": "x".repeat(16000)}, "", true)
		_send({"type": "private", "target": ids[0]}, ids[0])
		_send({"type": "taunt_voice", "pilot": 2, "sound_slot": Sfx.voice_slot(1, 2, 0x15)})
		OnlineSession._send_pings()


func _send(packet: Dictionary, target := "", unreliable := false) -> void:
	if OnlineSession.send_packet(packet, target, unreliable) != OK:
		_finish(1, "packet send failed: %s" % packet.get("type"))


func _on_packet(packet: Dictionary) -> void:
	var sender := String(packet.get("_sender", ""))
	var kind := String(packet.get("type", ""))
	if _role == "guest":
		if sender != "host":
			_finish(1, "guest accepted a packet from a non-host connection")
			return
		match kind:
			"ping":
				if OnlineSession.connected_peer_ids() != ["host"]:
					_finish(1, "guest has an unexpected direct connection")
					return
				for other: String in packet.peers:
					if other != OnlineSession.peer_id and OnlineSession.send_packet({"type": "forged"}, other) != ERR_UNAUTHORIZED:
						_finish(1, "guest was allowed to address another guest")
						return
				_send({"type": "pong", "_sender": "host"}) # receiver must overwrite the forgery
			"state_probe":
				_send({"type": "state_ack", "_sender": "host"}, "", true)
			"large_state":
				if String(packet.get("payload", "")).length() != 16000:
					_finish(1, "large twelve-pod-sized state packet was truncated")
					return
				_send({"type": "large_ack"})
			"private":
				if packet.get("target") != OnlineSession.peer_id:
					_finish(1, "host private packet leaked to another guest")
					return
				_send({"type": "private_ack"})
			"taunt_voice":
				if int(packet.get("pilot", -1)) != 2 or int(packet.get("sound_slot", -1)) != Sfx.voice_slot(1, 2, 0x15):
					_finish(1, "taunt event was corrupted")
					return
				_guest_complete = true
				_send({"type": "taunt_ack"})
			"depart":
				_finish(0, "PASS guest directed routing, authenticated sender and both channels")
			"survivor":
				_send({"type": "survivor_ack"})
		return
	if sender == "host" or not OnlineSession.connected_peer_ids().has(sender):
		_finish(1, "host trusted a forged sender id")
		return
	if kind == "survivor_ack":
		_finish(0, "PASS host two native guests, sender isolation, control/state routing and guest disconnect")
		return
	if not _received.has(sender):
		_received[sender] = {}
	_received[sender][kind] = true
	_maybe_finish_host()


func _on_ping_updated(_pings: Dictionary) -> void:
	if _role == "host":
		_maybe_finish_host()


func _maybe_finish_host() -> void:
	var ids := OnlineSession.connected_peer_ids()
	if ids.size() != 2 or not _departing.is_empty():
		return
	for id in ids:
		for required in ["pong", "state_ack", "large_ack", "taunt_ack"]:
			if not _received.get(id, {}).has(required):
				return
	if not _received[ids[0]].has("private_ack") or _received[ids[1]].has("private_ack"):
		return
	for id in ids:
		if OnlineSession.ping_of(id) < 0:
			OnlineSession._send_pings()
			return
	_departing = ids[0]
	_send({"type": "depart"}, _departing)


func _on_disconnected(id: String) -> void:
	if _role == "host":
		if id != _departing or OnlineSession.connected_peer_ids().size() != 1 or not OnlineSession.connected:
			_finish(1, "one guest disconnect ended or damaged the room")
			return
		_send({"type": "survivor"})


func _on_partner_left() -> void:
	if _role == "guest" and _guest_complete:
		_finish(0, "PASS guest host-disconnect handling, authenticated sender and both channels")
	elif not _finished:
		_finish(1, "room ended before expected roundtrips")


func _timeout() -> void:
	await get_tree().create_timer(40.0).timeout
	if not _finished:
		_finish(1, "timed out waiting for three-peer WebRTC roundtrips")


func _finish(code: int, message: String) -> void:
	if _finished:
		return
	_finished = true
	print(message)
	OnlineSession.disconnect_session()
	get_tree().quit(code)

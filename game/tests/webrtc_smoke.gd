extends SceneTree

var host: WebRTCPeerConnection
var guest: WebRTCPeerConnection
var host_channel: WebRTCDataChannel
var guest_channel: WebRTCDataChannel


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	if not ClassDB.class_exists("WebRTCPeerConnection"):
		_fail("WebRTC GDExtension did not register WebRTCPeerConnection")
		return
	host = WebRTCPeerConnection.new()
	guest = WebRTCPeerConnection.new()
	var host_init := host.initialize()
	var guest_init := guest.initialize()
	if host_init != OK or guest_init != OK:
		print("initialize errors", host_init, guest_init)
		_fail("Could not initialize local WebRTC peers")
		return
	host_channel = host.create_data_channel("smoke", {"id": 1, "negotiated": true})
	guest_channel = guest.create_data_channel("smoke", {"id": 1, "negotiated": true})
	if host_channel == null or guest_channel == null:
		_fail("Could not create negotiated WebRTC data channels")
		return
	host.session_description_created.connect(_host_description)
	guest.session_description_created.connect(_guest_description)
	host.ice_candidate_created.connect(_host_candidate)
	guest.ice_candidate_created.connect(_guest_candidate)
	var offer_error := host.create_offer()
	if offer_error != OK:
		print("offer error", offer_error)
		_fail("Could not create a WebRTC offer")
		return

	var open := false
	for i in 900:
		host.poll()
		guest.poll()
		if host_channel.get_ready_state() == WebRTCDataChannel.STATE_OPEN \
				and guest_channel.get_ready_state() == WebRTCDataChannel.STATE_OPEN:
			open = true
			break
		await process_frame
	if not open:
		print("peer states", host.get_connection_state(), guest.get_connection_state(),
				"signaling", host.get_signaling_state(), guest.get_signaling_state(),
				"gathering", host.get_gathering_state(), guest.get_gathering_state(),
				"channels", host_channel.get_ready_state(), guest_channel.get_ready_state())
		_fail("The local WebRTC data channels did not open")
		return

	if host_channel.put_packet("race-ping".to_utf8_buffer()) != OK:
		_fail("Could not send a WebRTC data packet")
		return
	var received := false
	for i in 120:
		host.poll()
		guest.poll()
		if guest_channel.get_available_packet_count() > 0:
			received = guest_channel.get_packet().get_string_from_utf8() == "race-ping"
			break
		await process_frame
	if not received:
		_fail("The guest did not receive the WebRTC data packet")
		return

	host.close()
	guest.close()
	print("PASS WebRTC local negotiation and data-channel packet")
	quit(0)


func _host_description(kind: String, sdp: String) -> void:
	var local_error := host.set_local_description(kind, sdp)
	var remote_error := guest.set_remote_description(kind, sdp)
	if local_error != OK or remote_error != OK:
		push_error("Host SDP failed: local %s, remote %s" % [error_string(local_error), error_string(remote_error)])


func _guest_description(kind: String, sdp: String) -> void:
	var local_error := guest.set_local_description(kind, sdp)
	var remote_error := host.set_remote_description(kind, sdp)
	if local_error != OK or remote_error != OK:
		push_error("Guest SDP failed: local %s, remote %s" % [error_string(local_error), error_string(remote_error)])


func _host_candidate(media: String, index: int, candidate: String) -> void:
	var err := guest.add_ice_candidate(media, index, candidate)
	if err != OK:
		push_error("Host ICE candidate rejected: %s" % error_string(err))


func _guest_candidate(media: String, index: int, candidate: String) -> void:
	var err := host.add_ice_candidate(media, index, candidate)
	if err != OK:
		push_error("Guest ICE candidate rejected: %s" % error_string(err))


func _fail(reason: String) -> void:
	push_error(reason)
	if host:
		host.close()
	if guest:
		guest.close()
	quit(1)

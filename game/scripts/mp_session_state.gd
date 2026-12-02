class_name MpSessionState
extends Node
## Persistent multiplayer lobby, pod selection & weighted track-voting state machine.
## Owned by the OnlineSession autoload so room state survives menu <-> race transitions.

signal state_changed
signal phase_changed(new_phase: int)
signal roulette_tick(ticket_index: int, final_landed: bool)
signal race_launch_requested
signal kicked_or_closed(reason: String)

enum Phase { IDLE, BAR_LOBBY, POD_SELECT, TRACK_VOTE, TRACK_ROULETTE, RACING }

const PHASE_DURATION := 60.0
const READY_COUNTDOWN := 3.0
const ROULETTE_SPIN_TIME := 2.4
const ROULETTE_HOLD_TIME := 1.2

var phase := Phase.IDLE
var lobby_name := ""
var is_public := false
var code_hidden := false
var settings := {
	"laps": 3,
	"upgrade_level": 3,
	"stats_mode": GameState.MP_STATS_BALANCED,
	"base_pilot": 0,
	"bots": true,
	"ai_speed": 1,
	"hardcore": false,
	"mirror": false,
}
var members: Dictionary = {}   # peer_id -> { id, name, ready, pilot, pod_confirmed, vote_track, vote_confirmed }
var ready_countdown := -1.0
var phase_time_left := 0.0
var roulette := {}             # { tickets, winner_index, winner_track, seed }
var roulette_cursor := 0
var roulette_landed := false
var status_text := ""

var _session: Node
var _sync_t := 0.0
var _last_whole_sec := -1
var _roulette_elapsed := 0.0
var _roulette_steps: Array[int] = []
var _roulette_times: Array[float] = []
var _roulette_step_pos := -1
var _roulette_launched := false


func setup(session: Node) -> void:
	_session = session
	process_mode = Node.PROCESS_MODE_ALWAYS
	_session.room_joined.connect(_on_room_joined)
	_session.peer_connected.connect(_on_peer_connected)
	_session.peer_disconnected.connect(_on_peer_disconnected)
	_session.packet_received.connect(_on_packet)
	_session.partner_left.connect(_on_partner_left)
	_session.kicked_by_host.connect(_on_kicked)
	_session.code_rotated.connect(_on_code_rotated)
	_session.room_unlocked.connect(func(): state_changed.emit())
	_session.status_changed.connect(func(txt: String):
		status_text = txt
		state_changed.emit()
	)
	_session.ping_updated.connect(func(_p: Dictionary): state_changed.emit())


func reset() -> void:
	phase = Phase.IDLE
	members.clear()
	ready_countdown = -1.0
	phase_time_left = 0.0
	roulette.clear()
	roulette_cursor = 0
	roulette_landed = false
	_roulette_elapsed = 0.0
	_roulette_steps.clear()
	_roulette_times.clear()
	_roulette_step_pos = -1
	_roulette_launched = false
	GameState.online_all_unlocked = false
	state_changed.emit()


func is_host() -> bool:
	return _session != null and _session.role == "host"


func local_id() -> String:
	return String(_session.peer_id) if _session else "host"


func local_member() -> Dictionary:
	return members.get(local_id(), {})


func sorted_member_ids() -> Array[String]:
	var ids: Array[String] = []
	for k in members:
		ids.append(String(k))
	ids.sort_custom(func(a: String, b: String) -> bool:
		if a == "host": return true
		if b == "host": return false
		return a < b
	)
	return ids


func set_local_display_name(new_name: String) -> void:
	var clean := _clean_name(new_name, "Pilot", 20)
	GameState.mp_display_name = clean
	GameState.save_mp_prefs()
	var lid := local_id()
	if members.has(lid):
		members[lid].name = clean
		if is_host():
			_sync_directory_meta()
			_broadcast_state()
		else:
			_send_hello()
		state_changed.emit()


func set_lobby_name(new_name: String) -> void:
	if not is_host():
		return
	var clean := _clean_name(new_name, _default_lobby_name(), 32)
	lobby_name = clean
	GameState.mp_lobby_name = clean
	GameState.save_mp_prefs()
	_sync_directory_meta()
	_broadcast_state()
	state_changed.emit()


func set_public(pub: bool) -> void:
	if not is_host() or phase != Phase.BAR_LOBBY:
		return
	is_public = pub
	_sync_directory_meta()
	_broadcast_state()
	state_changed.emit()


func set_code_hidden(hidden: bool) -> void:
	code_hidden = hidden
	GameState.mp_code_hidden = hidden
	GameState.save_mp_prefs()
	state_changed.emit()


func set_setting(key: String, value: Variant) -> void:
	if not is_host() or phase != Phase.BAR_LOBBY:
		return
	match key:
		"laps":
			settings.laps = clampi(int(value), 1, 5)
		"upgrade_level":
			settings.upgrade_level = clampi(int(value), 0, 5)
		"stats_mode":
			settings.stats_mode = GameState.MP_STATS_IDENTICAL if String(value) == GameState.MP_STATS_IDENTICAL else GameState.MP_STATS_BALANCED
		"base_pilot":
			settings.base_pilot = clampi(int(value), 0, 22)
		"bots":
			settings.bots = bool(value)
		"ai_speed":
			settings.ai_speed = clampi(int(value), 0, 2)
		"hardcore":
			settings.hardcore = bool(value)
		"mirror":
			settings.mirror = bool(value)
		_:
			return
	_sync_directory_meta()
	_broadcast_state()
	state_changed.emit()


func host_create_lobby(server_endpoint := "", preferred_code := "") -> Error:
	reset()
	code_hidden = GameState.mp_code_hidden
	var dname := _clean_name(GameState.mp_display_name, "Pilot", 20)
	GameState.mp_display_name = dname
	lobby_name = _clean_name(GameState.mp_lobby_name, _default_lobby_name(), 32)
	is_public = false
	settings = {
		"laps": clampi(GameState.laps, 1, 5),
		"upgrade_level": clampi(GameState.online_upgrade_level, 0, 5),
		"stats_mode": GameState.MP_STATS_IDENTICAL if GameState.online_stats_mode == GameState.MP_STATS_IDENTICAL else GameState.MP_STATS_BALANCED,
		"base_pilot": clampi(GameState.online_base_pilot, 0, 22),
		"bots": true,
		"ai_speed": clampi(GameState.ai_speed, 0, 2),
		"hardcore": GameState.hardcore,
		"mirror": GameState.mirror,
	}
	return _session.create_room(server_endpoint, preferred_code)


func guest_join_code(code: String, server_endpoint := "") -> Error:
	reset()
	code_hidden = GameState.mp_code_hidden
	return _session.join_by_code(code, server_endpoint)


func guest_join_public(room_id: String, server_endpoint := "") -> Error:
	reset()
	code_hidden = GameState.mp_code_hidden
	return _session.join_public_room(room_id, server_endpoint)


func leave_room() -> void:
	if _session:
		_session.disconnect_session()
	reset()


func toggle_local_ready() -> void:
	var m := local_member()
	set_local_ready(not bool(m.get("ready", false)))


func set_local_ready(ready: bool) -> void:
	if phase != Phase.BAR_LOBBY:
		return
	var lid := local_id()
	if is_host():
		if members.has(lid):
			members[lid].ready = ready
		_recompute_ready_countdown()
		_broadcast_state()
		state_changed.emit()
	else:
		if members.has(lid):
			members[lid].ready = ready
		_session.send_packet({"type": "mp_ready", "ready": ready}, "host")
		state_changed.emit()


func host_start_solo_with_bots() -> void:
	if not is_host() or phase != Phase.BAR_LOBBY:
		return
	if members.size() != 1 or not bool(settings.bots):
		return
	_host_begin_pod_select()


func set_local_pod(pilot_id: int, confirmed: bool) -> void:
	if phase != Phase.POD_SELECT:
		return
	var clean_pilot := clampi(pilot_id, 0, GameState.pods.size() - 1)
	GameState.pilot = clean_pilot
	var lid := local_id()
	if members.has(lid):
		members[lid].pilot = clean_pilot
		members[lid].pod_confirmed = confirmed
	if is_host():
		_broadcast_state()
		state_changed.emit()
		if _all_pods_confirmed():
			_host_begin_track_vote()
	else:
		_session.send_packet({"type": "mp_pod_pick", "pilot": clean_pilot, "confirmed": confirmed}, "host")
		state_changed.emit()


func set_local_vote(track_id: int, confirmed: bool) -> void:
	if phase != Phase.TRACK_VOTE:
		return
	var clean_track := clampi(track_id, -1, 24)
	var lid := local_id()
	if members.has(lid):
		members[lid].vote_track = clean_track
		members[lid].vote_confirmed = confirmed and clean_track >= 0
	if is_host():
		_broadcast_state()
		state_changed.emit()
		if _all_tracks_voted():
			_host_begin_roulette()
	else:
		_session.send_packet({"type": "mp_track_vote", "track": clean_track, "confirmed": confirmed and clean_track >= 0}, "host")
		state_changed.emit()


func on_race_returned_to_lobby() -> void:
	if not _session or not _session.in_room():
		reset()
		return
	GameState.online_all_unlocked = false
	GameState.online = false
	phase = Phase.BAR_LOBBY
	ready_countdown = -1.0
	phase_time_left = 0.0
	roulette.clear()
	roulette_cursor = 0
	roulette_landed = false
	if is_host():
		var connected_ids: Array = _session.connected_peer_ids()
		for k in members.keys():
			if String(k) != "host" and not connected_ids.has(String(k)):
				members.erase(k)
		for k in members:
			members[k].ready = false
			members[k].pod_confirmed = false
			members[k].vote_confirmed = false
			members[k].vote_track = -1
		_session.unlock_room()
		_sync_directory_meta()
		_session.send_packet({"type": "mp_return_lobby"})
		_broadcast_state()
	else:
		for k in members:
			members[k].ready = false
			members[k].pod_confirmed = false
			members[k].vote_confirmed = false
			members[k].vote_track = -1
	phase_changed.emit(phase)
	state_changed.emit()


func confirmed_pod_count() -> int:
	var n := 0
	for k in members:
		if bool(members[k].pod_confirmed):
			n += 1
	return n


func confirmed_vote_count() -> int:
	var n := 0
	for k in members:
		if bool(members[k].vote_confirmed) and int(members[k].vote_track) >= 0:
			n += 1
	return n


## Builds the ticket pool where every confirmed player vote = 1 lottery ticket (1:1 weighted).
## Used by both host roulette roll and headless tests.
static func build_vote_tickets(roster_members: Dictionary, ordered_ids: Array[String], fallback_rng := RandomNumberGenerator.new()) -> Array[Dictionary]:
	var tickets: Array[Dictionary] = []
	for id in ordered_ids:
		if not roster_members.has(id):
			continue
		var m: Dictionary = roster_members[id]
		var tr := int(m.get("vote_track", -1))
		if bool(m.get("vote_confirmed", false)) and tr >= 0 and tr < 25:
			tickets.append({"peer_id": id, "voter": String(m.get("name", "Pilot")), "track": tr})
	if tickets.is_empty():
		for id in ordered_ids:
			if not roster_members.has(id):
				continue
			var m: Dictionary = roster_members[id]
			var tr := int(m.get("vote_track", -1))
			if tr >= 0 and tr < 25:
				tickets.append({"peer_id": id, "voter": String(m.get("name", "Pilot")), "track": tr})
	if tickets.is_empty():
		tickets.append({"peer_id": "random", "voter": "ZUFALL", "track": fallback_rng.randi() % 25})
	return tickets


func vote_summary() -> Array[Dictionary]:
	var counts: Dictionary = {}
	for k in members:
		var m: Dictionary = members[k]
		if bool(m.get("vote_confirmed", false)) and int(m.get("vote_track", -1)) >= 0:
			var t := int(m.vote_track)
			counts[t] = int(counts.get(t, 0)) + 1
	var out: Array[Dictionary] = []
	for t in counts:
		out.append({"track": int(t), "votes": int(counts[t])})
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a.votes > b.votes if a.votes != b.votes else a.track < b.track
	)
	return out


func _process(delta: float) -> void:
	if phase == Phase.BAR_LOBBY:
		if is_host() and ready_countdown >= 0.0:
			ready_countdown -= delta
			var whole := ceili(maxf(ready_countdown, 0.0))
			if whole != _last_whole_sec:
				_last_whole_sec = whole
				_broadcast_state()
				state_changed.emit()
			if ready_countdown <= 0.0:
				ready_countdown = -1.0
				_host_begin_pod_select()
	elif phase == Phase.POD_SELECT or phase == Phase.TRACK_VOTE:
		phase_time_left = maxf(phase_time_left - delta, 0.0)
		var whole := ceili(phase_time_left)
		if whole != _last_whole_sec:
			_last_whole_sec = whole
			state_changed.emit()
		if is_host():
			_sync_t += delta
			if _sync_t >= 1.0:
				_sync_t = 0.0
				_broadcast_state()
			if phase_time_left <= 0.0:
				if phase == Phase.POD_SELECT:
					_host_begin_track_vote()
				else:
					_host_begin_roulette()
	elif phase == Phase.TRACK_ROULETTE:
		_step_roulette(delta)


func _on_room_joined() -> void:
	var lid := local_id()
	var dname := _clean_name(GameState.mp_display_name, "Pilot", 20)
	members.clear()
	members[lid] = _make_member(lid, dname, clampi(GameState.pilot, 0, GameState.pods.size() - 1))
	phase = Phase.BAR_LOBBY
	ready_countdown = -1.0
	if is_host():
		_sync_directory_meta()
	phase_changed.emit(phase)
	state_changed.emit()


func _on_code_rotated(_code: String) -> void:
	state_changed.emit()


func _on_peer_connected(id: String) -> void:
	if is_host():
		if not members.has(id):
			members[id] = _make_member(id, Ui320.own("Racer", "Mitspieler"), 0)
		if phase == Phase.BAR_LOBBY:
			ready_countdown = -1.0
			_last_whole_sec = -1
		_broadcast_state()
		state_changed.emit()
	elif id == "host":
		_send_hello()


func _on_peer_disconnected(id: String) -> void:
	if not is_host():
		return
	members.erase(id)
	GameState.online_player_names.erase(id)
	if phase == Phase.BAR_LOBBY:
		ready_countdown = -1.0
		_recompute_ready_countdown()
	elif phase == Phase.POD_SELECT and _all_pods_confirmed():
		_host_begin_track_vote()
		return
	elif phase == Phase.TRACK_VOTE and _all_tracks_voted():
		_host_begin_roulette()
		return
	_sync_directory_meta()
	_broadcast_state()
	state_changed.emit()


func _on_partner_left() -> void:
	if not is_host() and phase != Phase.IDLE:
		var msg := status_text if not status_text.is_empty() else Ui320.own("Connection to lobby lost.", "Die Verbindung zur Lobby wurde getrennt.")
		reset()
		kicked_or_closed.emit(msg)


func _on_kicked() -> void:
	var msg := Ui320.t("M405")
	reset()
	kicked_or_closed.emit(msg)


func _on_packet(packet: Dictionary) -> void:
	var sender := String(packet.get("_sender", ""))
	var kind := String(packet.get("type", ""))
	if not kind.begins_with("mp_"):
		return
	if is_host():
		if not _session.connected_peer_ids().has(sender):
			return
		match kind:
			"mp_hello":
				var fallback := Ui320.own("Racer", "Mitspieler")
				var m: Dictionary = members.get(sender, _make_member(sender, fallback, 0))
				m.name = _clean_name(String(packet.get("name", fallback)), fallback, 20)
				m.pilot = clampi(int(packet.get("pilot", m.pilot)), 0, GameState.pods.size() - 1)
				members[sender] = m
				if phase == Phase.BAR_LOBBY:
					m.ready = false
					_recompute_ready_countdown()
				_sync_directory_meta()
				_broadcast_state()
				state_changed.emit()
			"mp_ready":
				if phase != Phase.BAR_LOBBY or not members.has(sender):
					return
				members[sender].ready = bool(packet.get("ready", false))
				_recompute_ready_countdown()
				_broadcast_state()
				state_changed.emit()
			"mp_pod_pick":
				if phase != Phase.POD_SELECT or not members.has(sender):
					return
				members[sender].pilot = clampi(int(packet.get("pilot", 0)), 0, GameState.pods.size() - 1)
				members[sender].pod_confirmed = bool(packet.get("confirmed", false))
				_broadcast_state()
				state_changed.emit()
				if _all_pods_confirmed():
					_host_begin_track_vote()
			"mp_track_vote":
				if phase != Phase.TRACK_VOTE or not members.has(sender):
					return
				members[sender].vote_track = clampi(int(packet.get("track", -1)), -1, 24)
				members[sender].vote_confirmed = bool(packet.get("confirmed", false)) and int(members[sender].vote_track) >= 0
				_broadcast_state()
				state_changed.emit()
				if _all_tracks_voted():
					_host_begin_roulette()
		return

	if sender != "host":
		return
	match kind:
		"mp_lobby_state":
			_apply_lobby_snapshot(packet)
		"mp_phase_pod":
			phase = Phase.POD_SELECT
			ready_countdown = -1.0
			phase_time_left = float(packet.get("duration", PHASE_DURATION))
			_last_whole_sec = ceili(phase_time_left)
			for k in members:
				members[k].pod_confirmed = false
			GameState.online_all_unlocked = true
			phase_changed.emit(phase)
			state_changed.emit()
		"mp_phase_vote":
			phase = Phase.TRACK_VOTE
			phase_time_left = float(packet.get("duration", PHASE_DURATION))
			_last_whole_sec = ceili(phase_time_left)
			for k in members:
				members[k].vote_track = -1
				members[k].vote_confirmed = false
			GameState.online_all_unlocked = true
			phase_changed.emit(phase)
			state_changed.emit()
		"mp_vote_result":
			_enter_roulette_from_packet(packet)
		"mp_return_lobby":
			if phase != Phase.BAR_LOBBY:
				on_race_returned_to_lobby()


func _send_hello() -> void:
	if _session and _session.connected:
		var m := local_member()
		_session.send_packet({
			"type": "mp_hello",
			"name": _clean_name(GameState.mp_display_name, "Pilot", 20),
			"pilot": int(m.get("pilot", clampi(GameState.pilot, 0, GameState.pods.size() - 1))),
		}, "host")


func _recompute_ready_countdown() -> void:
	if not is_host() or phase != Phase.BAR_LOBBY:
		ready_countdown = -1.0
		return
	if members.size() < 2:
		ready_countdown = -1.0
		return
	for k in members:
		if not bool(members[k].ready):
			ready_countdown = -1.0
			return
	if ready_countdown < 0.0:
		ready_countdown = READY_COUNTDOWN
		_last_whole_sec = ceili(READY_COUNTDOWN)


func _all_pods_confirmed() -> bool:
	if members.is_empty():
		return false
	for k in members:
		if not bool(members[k].pod_confirmed):
			return false
	return true


func _all_tracks_voted() -> bool:
	if members.is_empty():
		return false
	for k in members:
		var m: Dictionary = members[k]
		if not bool(m.vote_confirmed) or int(m.vote_track) < 0:
			return false
	return true


func _host_begin_pod_select() -> void:
	if not is_host():
		return
	_session.lock_room()
	phase = Phase.POD_SELECT
	ready_countdown = -1.0
	phase_time_left = PHASE_DURATION
	_sync_t = 0.0
	_last_whole_sec = ceili(PHASE_DURATION)
	for k in members:
		members[k].pod_confirmed = false
		members[k].vote_confirmed = false
		members[k].vote_track = -1
	GameState.online_all_unlocked = true
	_session.send_packet({"type": "mp_phase_pod", "duration": PHASE_DURATION})
	_broadcast_state()
	phase_changed.emit(phase)
	state_changed.emit()


func _host_begin_track_vote() -> void:
	if not is_host() or phase == Phase.TRACK_VOTE:
		return
	phase = Phase.TRACK_VOTE
	phase_time_left = PHASE_DURATION
	_sync_t = 0.0
	_last_whole_sec = ceili(PHASE_DURATION)
	for k in members:
		members[k].vote_confirmed = false
		members[k].vote_track = -1
	GameState.online_all_unlocked = true
	_session.send_packet({"type": "mp_phase_vote", "duration": PHASE_DURATION})
	_broadcast_state()
	phase_changed.emit(phase)
	state_changed.emit()


func _host_begin_roulette() -> void:
	if not is_host() or phase == Phase.TRACK_ROULETTE:
		return
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var ids := sorted_member_ids()
	var tickets := build_vote_tickets(members, ids, rng)
	var winner_idx := rng.randi() % tickets.size()
	var winner_track := int(tickets[winner_idx].track)
	var race_seed := int(rng.randi())
	var roster: Array[Dictionary] = []
	for id in ids:
		var m: Dictionary = members[id]
		roster.append({
			"id": id,
			"name": String(m.name),
			"pilot": int(m.pilot),
		})
	var payload := {
		"type": "mp_vote_result",
		"tickets": tickets,
		"winner_index": winner_idx,
		"winner_track": winner_track,
		"seed": race_seed,
		"roster": roster,
		"settings": settings.duplicate(true),
	}
	_session.send_packet(payload)
	_enter_roulette_from_packet(payload)


func _enter_roulette_from_packet(packet: Dictionary) -> void:
	var raw_tickets: Array = packet.get("tickets", [])
	var tickets: Array[Dictionary] = []
	for item in raw_tickets:
		if item is Dictionary:
			tickets.append({
				"peer_id": String(item.get("peer_id", "")),
				"voter": String(item.get("voter", "")),
				"track": clampi(int(item.get("track", 0)), 0, 24),
			})
	if tickets.is_empty():
		tickets.append({"peer_id": "random", "voter": Ui320.own("RANDOM", "ZUFALL"), "track": clampi(int(packet.get("winner_track", 0)), 0, 24)})
	var winner_idx := clampi(int(packet.get("winner_index", 0)), 0, tickets.size() - 1)
	var winner_track := clampi(int(packet.get("winner_track", tickets[winner_idx].track)), 0, 24)
	var race_seed := int(packet.get("seed", 1))
	var s: Dictionary = packet.get("settings", settings)
	settings = {
		"laps": clampi(int(s.get("laps", 3)), 1, 5),
		"upgrade_level": clampi(int(s.get("upgrade_level", 3)), 0, 5),
		"stats_mode": GameState.MP_STATS_IDENTICAL if String(s.get("stats_mode", GameState.MP_STATS_BALANCED)) == GameState.MP_STATS_IDENTICAL else GameState.MP_STATS_BALANCED,
		"base_pilot": clampi(int(s.get("base_pilot", 0)), 0, 22),
		"bots": bool(s.get("bots", true)),
		"ai_speed": clampi(int(s.get("ai_speed", 1)), 0, 2),
		"hardcore": bool(s.get("hardcore", false)),
		"mirror": bool(s.get("mirror", false)),
	}
	var roster: Array[Dictionary] = []
	var names_map: Dictionary = {}
	var raw_roster: Array = packet.get("roster", [])
	var lid := local_id()
	var my_pilot := clampi(int(local_member().get("pilot", GameState.pilot)), 0, GameState.pods.size() - 1)
	for row in raw_roster:
		if not row is Dictionary:
			continue
		var rid := String(row.get("id", ""))
		var rname := String(row.get("name", "Pilot"))
		var rpilot := clampi(int(row.get("pilot", 0)), 0, GameState.pods.size() - 1)
		if rid == lid:
			my_pilot = rpilot
		names_map[rid] = rname
		roster.append({"id": rid, "name": rname, "pilot": rpilot})

	GameState.online = true
	GameState.online_host = is_host()
	GameState.online_seed = race_seed
	GameState.online_bots = bool(settings.bots)
	GameState.online_upgrade_level = int(settings.upgrade_level)
	GameState.online_stats_mode = String(settings.stats_mode)
	GameState.online_base_pilot = int(settings.base_pilot)
	GameState.online_roster = roster
	GameState.online_player_names = names_map
	GameState.pilot = my_pilot
	GameState.track = winner_track
	GameState.laps = int(settings.laps)
	GameState.ai_speed = int(settings.ai_speed)
	GameState.hardcore = bool(settings.hardcore)
	GameState.mirror = bool(settings.mirror)
	GameState.tournament = false

	roulette = {
		"tickets": tickets,
		"winner_index": winner_idx,
		"winner_track": winner_track,
		"seed": race_seed,
	}
	_prepare_roulette_schedule(tickets.size(), winner_idx)
	phase = Phase.TRACK_ROULETTE
	phase_changed.emit(phase)
	state_changed.emit()


func _prepare_roulette_schedule(count: int, winner_idx: int) -> void:
	_roulette_elapsed = 0.0
	_roulette_step_pos = -1
	_roulette_launched = false
	roulette_landed = false
	_roulette_steps.clear()
	_roulette_times.clear()
	var total_steps := maxi(16, count * 4)
	var start_idx := posmod(winner_idx - (total_steps - 1), count)
	var sum_weights := 0.0
	var weights: Array[float] = []
	for i in total_steps:
		var u := float(i) / maxf(float(total_steps - 1), 1.0)
		var w := 0.35 + 2.4 * u * u
		weights.append(w)
		sum_weights += w
	var t := 0.0
	for i in total_steps:
		_roulette_times.append(t)
		_roulette_steps.append(posmod(start_idx + i, count))
		t += (weights[i] / sum_weights) * ROULETTE_SPIN_TIME
	roulette_cursor = _roulette_steps[0]


func _step_roulette(dt: float) -> void:
	_roulette_elapsed += dt
	while _roulette_step_pos + 1 < _roulette_times.size() and _roulette_elapsed >= _roulette_times[_roulette_step_pos + 1]:
		_roulette_step_pos += 1
		roulette_cursor = _roulette_steps[_roulette_step_pos]
		var landed := _roulette_step_pos == _roulette_steps.size() - 1
		if not landed:
			roulette_tick.emit(roulette_cursor, false)
	if not roulette_landed and _roulette_elapsed >= ROULETTE_SPIN_TIME:
		roulette_landed = true
		roulette_cursor = int(roulette.get("winner_index", 0))
		roulette_tick.emit(roulette_cursor, true)
		state_changed.emit()
	if not _roulette_launched and _roulette_elapsed >= ROULETTE_SPIN_TIME + ROULETTE_HOLD_TIME:
		_roulette_launched = true
		phase = Phase.RACING
		GameState.online_all_unlocked = false
		phase_changed.emit(phase)
		race_launch_requested.emit()


func _apply_lobby_snapshot(packet: Dictionary) -> void:
	lobby_name = String(packet.get("lobby_name", lobby_name))
	is_public = bool(packet.get("is_public", false))
	var s: Dictionary = packet.get("settings", {})
	if not s.is_empty():
		settings = {
			"laps": clampi(int(s.get("laps", 3)), 1, 5),
			"upgrade_level": clampi(int(s.get("upgrade_level", 3)), 0, 5),
			"stats_mode": GameState.MP_STATS_IDENTICAL if String(s.get("stats_mode", GameState.MP_STATS_BALANCED)) == GameState.MP_STATS_IDENTICAL else GameState.MP_STATS_BALANCED,
			"base_pilot": clampi(int(s.get("base_pilot", 0)), 0, 22),
			"bots": bool(s.get("bots", true)),
			"ai_speed": clampi(int(s.get("ai_speed", 1)), 0, 2),
			"hardcore": bool(s.get("hardcore", false)),
			"mirror": bool(s.get("mirror", false)),
		}
	ready_countdown = float(packet.get("ready_countdown", -1.0))
	var server_left := float(packet.get("phase_time_left", phase_time_left))
	if absf(server_left - phase_time_left) > 1.2:
		phase_time_left = server_left
	var raw_members: Array = packet.get("members", [])
	var next: Dictionary = {}
	for item in raw_members:
		if not item is Dictionary:
			continue
		var id := String(item.get("id", ""))
		if id.is_empty():
			continue
		next[id] = {
			"id": id,
			"name": String(item.get("name", "Pilot")),
			"ready": bool(item.get("ready", false)),
			"pilot": clampi(int(item.get("pilot", 0)), 0, GameState.pods.size() - 1),
			"pod_confirmed": bool(item.get("pod_confirmed", false)),
			"vote_track": clampi(int(item.get("vote_track", -1)), -1, 24),
			"vote_confirmed": bool(item.get("vote_confirmed", false)),
		}
	members = next
	state_changed.emit()


func _broadcast_state() -> void:
	if not is_host() or not _session or _session.connected_peer_ids().is_empty():
		return
	var rows: Array[Dictionary] = []
	for id in sorted_member_ids():
		rows.append(members[id].duplicate())
	_session.send_packet({
		"type": "mp_lobby_state",
		"phase": phase,
		"lobby_name": lobby_name,
		"is_public": is_public,
		"settings": settings.duplicate(),
		"ready_countdown": ready_countdown,
		"phase_time_left": phase_time_left,
		"members": rows,
	})


func _sync_directory_meta() -> void:
	if not is_host() or not _session or not _session.in_room():
		return
	var host_name := String(members.get("host", {}).get("name", GameState.mp_display_name))
	_session.update_room_meta(lobby_name, host_name, is_public, settings)


func _default_lobby_name() -> String:
	var n := _clean_name(GameState.mp_display_name, "Pilot", 20)
	return "%ss Lobby" % n


static func _make_member(id: String, name: String, pilot: int) -> Dictionary:
	return {
		"id": id,
		"name": name,
		"ready": false,
		"pilot": pilot,
		"pod_confirmed": false,
		"vote_track": -1,
		"vote_confirmed": false,
	}


static func _clean_name(raw: String, fallback: String, limit: int) -> String:
	var s := raw.strip_edges().substr(0, limit)
	return s if not s.is_empty() else fallback

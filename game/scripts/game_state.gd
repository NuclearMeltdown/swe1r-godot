extends Node
## Autoload GameState: the original's profile and save image (swrSaveProfile, swrSaveData) and the
## race setup the hangar hands to Race. Tables come from data/hangar.json, upgrades.json and
## pod_data.json. With `infinite_money` the truguts never drop (to try every shop item).
## Saved as JSON in user://, split like the original (tgfd.dat + one .sav per player). Both are
## mirrored in the exact original binary layout as well; the JSON form remains the port's
## primary format (architecture replacement, documented in docs/fehlt.md).

const GLOBAL := "user://tgfd.json"        # swrSaveData: records and free-play unlocks
const GLOBAL_BINARY := "user://tgfd.dat"  # the original 0x10003 + 0xfd4-byte image
const PROFILES := "user://profiles/"     # one .json/.sav per player
const DEFAULT_PILOTS := 0x22e01
const DEFAULT_TRUGUTS := 400
const RECORD_EMPTY := 3599.99
const MONEY := 999999

# CalculateUpgradedStat: per category the step per level 1..5 and the limits.
const UPGRADE_ADD := [[0.05, 0.1, 0.15, 0.2, 0.25], [116.0, 232.0, 348.0, 464.0, 578.0], [],
		[40.0, 80.0, 120.0, 160.0, 200.0], [], [1.6, 3.2, 4.8, 6.4, 8.0], [0.1, 0.2, 0.3, 0.4, 0.45]]
const UPGRADE_MUL := {2: [0.14, 0.28, 0.42, 0.56, 0.7], 4: [0.08, 0.17, 0.26, 0.35, 0.44]}
const UPGRADE_FIELD := ["traction", "turn_response", "acceleration", "max_speed", "air_brake",
		"cool_rate", "repair_rate"]
const UPGRADE_LIMIT := [[0.01, 1.0], [50.0, 1000.0], [0.1, 5.0], [450.0, 650.0], [1.0, 1000.0],
		[1.0, 20.0], [0.0, 1.0]]

var infinite_money := false
var profile_infinite_money := false  # per-profile flag (only set when the profile JSON asks for it)
var all_pods := false          # test switch: --test-unlocks makes every pod selectable
var all_tracks := false        # test switch: --test-unlocks opens every circuit and track
var all_upgrades := false      # test switch: --test-unlocks opens every shop part (AI tests)

# profile (swrSaveProfile)
var player_name := ""
var pilot := 0
var tracks_unlocked := PackedByteArray([1, 1, 1])   # per circuit, bit n = track n
var circuits_completed := 0
var beat_place := PackedInt32Array([0, 0, 0, 0])      # per circuit, 2 bits per track (place 1..3)
var pilots_unlocked := DEFAULT_PILOTS
var truguts := DEFAULT_TRUGUTS
var pit_droids := 1
var levels := PackedByteArray([0, 0, 0, 0, 0, 0, 0])
var healths := PackedByteArray([255, 255, 255, 255, 255, 255, 255])

# save image (swrSaveData)
var beat_global := PackedByteArray([7, 3, 1, 0])     # free play: tracks open per circuit
var unlock_flags := 3
var pilots_global := DEFAULT_PILOTS                    # unlockedPilotsMask
var records := {}                                      # track*2+mirror -> {time3, lap, name3, name_lap, pilot3, pilot_lap}
var save_profiles: Array = []                          # raw tgfd.dat profile slots 0..3, unknown bytes kept
var save_checksum := -1                                # elfSaveLoad checksum field, preserved like SaveGameData
var profile_meta := {}                                 # unknown .sav bytes kept verbatim across load/save
var secret_pods := 0                                   # session only: bits 23/24 (unlock_secret)
var secret_used := false                               # 0x4d79ec
var startup_movies_seen := false                       # once per application run, not saved
var planet_movies_seen := 0                            # swrSaveData.profiles[0]+0x3c (0xe364f0), reset on load/new

# hangar / race setup
var tournament := true
var circuit := 0
var track := 0                 # index into hangar.json tracks (= data/tracks/NN)
var laps := 3
var racers := 12
var ai_speed := 1              # 0 slow, 1 average, 2 fast, 3 master
var mirror := false
var winnings := 1              # 1 fair, 2 skilled, 3 winner takes all
var hardcore := false          # own addition: tournament races without respawn, for a bigger purse
var junkyard: Array = []       # 16 x [cat or -1, level, health]
var last_result := {}          # filled by Race: place, times, truguts won
var menu_return := -1          # hangar state to open when the menu scene starts (after a race)
var demo := PackedInt32Array() # swrRace_demoMode: the demo's tracks (0xe29890), empty when off
var demo_i := 0                # the race of the demo being run (0x50c960)
var demo_starts := 0           # swrObjJdge_demoHudCycleIndex, counts demo race starts
var demo_seen := false         # swrObjJdge_demoHudCycled: input may skip demo races

# Online match setup, shared by the lobby and the race scene.
const MP_PREFS := "user://mp_prefs.json"
const MP_LEVEL_SPEED := [490, 530, 570, 610, 650, 650]
const MP_STATS_BALANCED := "balanced"
const MP_STATS_IDENTICAL := "identical"

var mp_display_name := ""
var mp_lobby_name := ""
var mp_code_hidden := false

var online := false
var online_host := false
var online_host_pilot := -1
var online_guest_pilot := -1
var online_remote_pilot := -1
var online_seed := 0
var online_roster: Array[Dictionary] = []    # immutable match roster, peer id identifies humans
var online_bots := true
var online_upgrade_level := 3
var online_stats_mode := MP_STATS_BALANCED
var online_base_pilot := 0
var online_player_names: Dictionary = {}
var online_all_unlocked := false
var _mp_avg_cache: Dictionary = {}

var hangar: Dictionary
var upgrades: Array
var pods: Array


func _ready() -> void:
	if not preload("res://scripts/start.gd").data_ready():
		return   # the start scene asks for the setup
	hangar = _json(DataPaths.path("hangar.json"))
	upgrades = _json(DataPaths.path("upgrades.json"))
	pods = _json(DataPaths.path("pod_data.json"))
	for t in 25:
		for m in 2:
			# swrRace_InitDefaultGameData: empty record names are 32x 'A', not an empty string.
			records[t * 2 + m] = {time3 = RECORD_EMPTY, lap = RECORD_EMPTY,
					name3 = "A".repeat(32), name_lap = "A".repeat(32),
					pilot3 = int(hangar.tracks[t].favourite), pilot_lap = int(hangar.tracks[t].favourite)}
	load_global()
	var args := OS.get_cmdline_user_args()
	var debug := args.has("--debug") or args.has("--test")
	if args.has("--test-unlocks"):
		infinite_money = true
		all_pods = true
		all_tracks = true
		all_upgrades = true
	if infinite_money:
		truguts = MONEY
	if debug and args.has("--unlock-all"):
		unlock_all()
	load_mp_prefs()
	generate_junkyard()


static func _json(path: String) -> Variant:
	return JSON.parse_string(FileAccess.get_file_as_string(path))


## Text key for the AI speed tier (0..3); master uses its own key T683.
func ai_speed_key(idx: int) -> String:
	return "T683" if idx >= 3 else "T%d" % (219 + clampi(idx, 0, 2))


## swrRace_CheatUnlockAll.
func unlock_all() -> void:
	unlock_flags |= 0x20
	beat_global = PackedByteArray([0xff, 0xff, 0xff, 0xf])
	pilots_unlocked = 0xfffffff
	pilots_global = 0xfffffff
	tracks_unlocked = PackedByteArray([0x7f, 0x7f, 0x7f])
	circuits_completed = 0xf


func _has_infinite_money() -> bool:
	return infinite_money or profile_infinite_money


## swrRace_GenerateDefaultDataSAV for the working profile.
func new_profile(n: String) -> void:
	player_name = n
	pilot = 0
	tracks_unlocked = PackedByteArray([1, 1, 1])
	circuits_completed = 0
	beat_place = PackedInt32Array([0, 0, 0, 0])
	pilots_unlocked = DEFAULT_PILOTS
	profile_infinite_money = false
	truguts = MONEY if _has_infinite_money() else DEFAULT_TRUGUTS
	pit_droids = 1
	levels = PackedByteArray([0, 0, 0, 0, 0, 0, 0])
	healths = PackedByteArray([255, 255, 255, 255, 255, 255, 255])
	profile_meta = {}
	planet_movies_seen = 0


func spend(amount: int) -> void:
	truguts = MONEY if _has_infinite_money() else truguts - amount


# --- pilots and tracks ---

## Pilots selectable in vehicle select: base pilots 0..22 plus the two secret pods as separate
## extra pilots (23 Jinn Reeso right after 8 Mars Guo, 24 Cy Yunga right after 22 "Bullseye"
## Navior), unlocked simultaneously whenever their original base racer is unlocked.
func pilot_list(multiplayer_all := false) -> Array[int]:
	var out: Array[int] = []
	var mask := pilots_unlocked if tournament else (pilots_global | (pilots_unlocked if profile_infinite_money else 0))
	for i in mini(pods.size(), 23):
		var on := all_pods or multiplayer_all or (mask | DEFAULT_PILOTS) & (1 << i)
		if on:
			out.append(i)
		for s in range(23, pods.size()):
			if int(pods[s].get("base", -1)) == i and (on or (secret_pods & (1 << s)) != 0):
				out.append(s)
	return out


## Maps secret pods 23/24 to their base racer 8/22 for shared handling stats, voices, portraits
## and flags, while keeping 23/24 as independent selectable pilots with their own pod/puppet/name.
func base_pilot(i: int) -> int:
	return i if i < 23 else int(pods[i].get("base", i)) if i >= 0 and i < pods.size() else i


## Classic vehicle-select chord (Ctrl+N+K / Ctrl+C+Y): unlocks secret pod 23/24 for the session
## as its own separate entry without overwriting Mars Guo (8) or "Bullseye" Navior (22).
func unlock_secret(base: int) -> bool:
	for i in range(23, pods.size()):
		if int(pods[i].get("base", -1)) != base:
			continue
		if (secret_pods & (1 << i)) != 0:
			return false
		secret_pods |= 1 << i
		secret_used = true
		return true
	return false


func secret_for(base: int) -> int:
	for i in range(23, pods.size()):
		if int(pods[i].get("base", -1)) == base:
			return i
	return -1


func pilot_name(i: int) -> String:
	var p: Dictionary = pods[i]
	return (p.name + " " + p.last).strip_edges() if p.last != "" else p.name


func circuit_count() -> int:
	return int(hangar.circuit_sizes.size())


func circuit_track(c: int, i: int) -> int:
	return int(hangar.circuit_tracks[c * 7 + i])


## HandleCircuits: highest selectable circuit and the tracks open in circuit c.
func circuit_max() -> int:
	if all_tracks or online_all_unlocked:
		return 3
	if tournament:
		return 3 if circuits_completed else 2
	return 3 if beat_global[3] else 2


## UnlockDataBase[1..4]: the circuits' track masks; circuitsCompleted is the invitational one.
func circuit_open_tracks(c: int) -> int:
	var mask: int = (tracks_unlocked[c] if c < 3 else circuits_completed) \
			if tournament else beat_global[c]
	if all_tracks or online_all_unlocked:
		mask = 0x7f
	var n := 0
	for i in int(hangar.circuit_sizes[c]):
		if mask & (1 << i):
			n += 1
	return n


## Best place of track i in circuit c from beatTrackPlace, stored as 4 - place (0 = not yet).
func best_place(c: int, i: int) -> int:
	return (beat_place[c] >> (i * 2)) & 3


## Number of tracks the profile has opened (the shop's progress measure, 43e840).
func open_track_count() -> int:
	var n := 0
	for c in 4:
		var mask: int = tracks_unlocked[c] if c < 3 else circuits_completed
		for i in int(hangar.circuit_sizes[c]):
			if mask & (1 << i):
				n += 1
	return n


# --- upgrades ---

func upgrade(cat: int, level: int) -> Dictionary:
	return upgrades[cat * 6 + level]


## Pod stats of a pilot with the profile's (or the given) upgrades (ApplyUpgradesToStats).
## swrRace_ApplyUpgradesToStats 0x449d00 / CalculateUpgradedStat 0x4493f0: apply the seven
## category upgrades to the base stats.
func stats_for(p: int, lv := levels, hp := healths) -> PodStats:
	var base := PodStats.by_id(p)
	var s: PodStats = base.duplicate()
	for cat in 7:
		var l: int = lv[cat]
		if l < 1 or l > 5:
			continue
		var h: float = hp[cat] / 255.0
		var v: float = s.get(UPGRADE_FIELD[cat])
		if UPGRADE_MUL.has(cat):
			var k: float = UPGRADE_MUL[cat][l - 1]
			v *= (1.0 - h) * k + (1.0 - k)
		else:
			v += h * UPGRADE_ADD[cat][l - 1]
		s.set(UPGRADE_FIELD[cat], clampf(v, UPGRADE_LIMIT[cat][0], UPGRADE_LIMIT[cat][1]))
	return s


## Normalizes base performance stats to the player's pod before applying AI upgrades,
## preserving each opponent's name, hover height and collision radius.
func ai_stats_for(opponent_pilot: int, player_pilot: int, lv := levels, hp := healths) -> PodStats:
	var s := stats_for(player_pilot, lv, hp)
	var own := PodStats.by_id(opponent_pilot)
	s.racer_name = own.racer_name
	s.hover_height = own.hover_height
	s.intersect_radius = own.intersect_radius
	s.bump_mass = own.bump_mass
	s.damage_immunity = own.damage_immunity
	return s


func _mp_average_stats(upgrade_level: int) -> PodStats:
	var lv := clampi(upgrade_level, 0, 5)
	if _mp_avg_cache.has(lv):
		return _mp_avg_cache[lv] as PodStats
	var lvs := PackedByteArray([lv, lv, lv, lv, lv, lv, lv])
	var hps := PackedByteArray([255, 255, 255, 255, 255, 255, 255])
	var avg := PodStats.new()
	var fields := ["traction", "turn_response", "max_turn_rate", "acceleration", "max_speed",
			"air_brake", "deceleration", "boost_thrust", "heat_rate", "cool_rate",
			"hover_height", "repair_rate", "bump_mass", "damage_immunity", "intersect_radius"]
	var sums := {}
	for f: String in fields:
		sums[f] = 0.0
	var count := 0
	for i in PodStats.all().size():
		if PodStats.by_id(i).racer_name.is_empty():
			continue
		var st := stats_for(i, lvs, hps)
		for f: String in fields:
			sums[f] += float(st.get(f))
		count += 1
	if count > 0:
		for f: String in fields:
			avg.set(f, float(sums[f]) / float(count))
	_mp_avg_cache[lv] = avg
	return avg


## Multiplayer stats across two host-selected modes:
## - "balanced" (default): average speed triad (max_speed, acceleration, boost_thrust) and collision
##   baseline across all 23 racers at the lobby upgrade level, equalized boost duty cycle while
##   keeping each pod's burn duration, and full un-damped pod-own handling & repair_rate.
## - "identical" (Fairplay): all pods clone the selected base_pilot at the lobby upgrade level.
func mp_stats_for(pilot_id: int, upgrade_level: int, stats_mode := "", base_pilot_id := -1) -> PodStats:
	var mode := stats_mode if not stats_mode.is_empty() else online_stats_mode
	var lv := clampi(upgrade_level, 0, 5)
	var lvs := PackedByteArray([lv, lv, lv, lv, lv, lv, lv])
	var hps := PackedByteArray([255, 255, 255, 255, 255, 255, 255])
	var own := PodStats.by_id(pilot_id)
	if mode == MP_STATS_IDENTICAL:
		var bp := clampi(base_pilot_id if base_pilot_id >= 0 else online_base_pilot, 0, 22)
		var s := stats_for(bp, lvs, hps)
		s.racer_name = own.racer_name
		s.hover_height = own.hover_height
		return s
	var avg := _mp_average_stats(lv)
	var s := stats_for(pilot_id, lvs, hps)
	s.racer_name = own.racer_name
	s.hover_height = own.hover_height
	s.max_speed = avg.max_speed
	s.acceleration = avg.acceleration
	s.boost_thrust = avg.boost_thrust
	s.bump_mass = avg.bump_mass
	s.damage_immunity = avg.damage_immunity
	s.intersect_radius = avg.intersect_radius
	var target_ratio := avg.cool_rate / maxf(avg.heat_rate, 0.01)
	s.cool_rate = clampf(s.heat_rate * target_ratio, UPGRADE_LIMIT[5][0], UPGRADE_LIMIT[5][1])
	return s


func mp_upgrade_speed_kmh(upgrade_level: int, stats_mode := "", base_pilot_id := -1) -> int:
	if PodStats.all().is_empty():
		return MP_LEVEL_SPEED[clampi(upgrade_level, 0, MP_LEVEL_SPEED.size() - 1)]
	return roundi(mp_stats_for(0, upgrade_level, stats_mode, base_pilot_id).max_speed)


func mp_short_pilot_name(pilot_id: int) -> String:
	var clean_id := clampi(base_pilot(pilot_id), 0, 22)
	var nm := ""
	if clean_id < pods.size():
		nm = String(pods[clean_id].get("name", ""))
	if nm.is_empty():
		nm = PodStats.by_id(clean_id).racer_name.split(" ")[0]
	nm = nm.replace("\"", "").replace("'", "").strip_edges()
	return nm if not nm.is_empty() else "Anakin"


func load_mp_prefs() -> void:
	mp_display_name = player_name.strip_edges().substr(0, 20)
	if FileAccess.file_exists(MP_PREFS):
		var parsed = _json(MP_PREFS)
		if parsed is Dictionary:
			var saved_name := String(parsed.get("display_name", "")).strip_edges().substr(0, 20)
			if not saved_name.is_empty():
				mp_display_name = saved_name
			mp_lobby_name = String(parsed.get("lobby_name", "")).strip_edges().substr(0, 32)
			mp_code_hidden = bool(parsed.get("code_hidden", false))
	if mp_display_name.is_empty():
		mp_display_name = "Pilot"


func save_mp_prefs() -> void:
	var f := FileAccess.open(MP_PREFS, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({
		"display_name": mp_display_name.strip_edges().substr(0, 20),
		"lobby_name": mp_lobby_name.strip_edges().substr(0, 32),
		"code_hidden": mp_code_hidden,
	}))


## The seven 0.05..1 bars of the statistics panel (ComputeStatBars).
## swrRace_ComputeStatBars 0x449330: the garage display bars for the seven categories.
static func stat_bars(s: PodStats) -> PackedFloat32Array:
	var b := PackedFloat32Array([s.traction, s.turn_response * 0.001,
			1.0 - sqrt(s.acceleration) * 0.4761905, (s.max_speed - 450.0) * 0.005,
			8.0 / sqrt(s.air_brake * 0.5) - 1.68, s.cool_rate * 0.05, s.repair_rate])
	for i in 7:
		b[i] = clampf(b[i], 0.05, 1.0)
	return b


## GenerateJunkyardStock: 16 slots, one random part of every category somewhere.
func generate_junkyard() -> void:
	junkyard.clear()
	for j in 16:
		junkyard.append([-1, randi_range(1, 5), randi_range(102, 230)])
	for cat in 7:
		var free: Array[int] = []
		for j in 16:
			if junkyard[j][0] < 0:
				free.append(j)
		junkyard[free.pick_random()][0] = cat


## Watto's list: every new part the profile may buy, as [cat, level, health] (BuildPartMenuList 0x43e840).
func shop_stock() -> Array:
	var out := []
	var open := open_track_count()
	for cat in 7:
		for l in 6:
			var u := upgrade(cat, l)
			if l == levels[cat]:
				continue
			if not all_upgrades and int(u.unlock) > open - 3:
				continue
			out.append([cat, l, 255])
	return out


func junkyard_stock() -> Array:
	var out := []
	for slot: Array in junkyard:
		if slot[0] >= 0:
			out.append(slot.duplicate())
	out.sort_custom(func(a, b): return a[0] < b[0])
	return out


## Trade-in of the installed part of cat and the cost of a part (0x43eb50: 1 - ftol(-price * hp * k)).
func trade_in(cat: int) -> int:
	return maxi(ceili(int(upgrade(cat, levels[cat]).price) * healths[cat] / 255.0), 1)


func cost(cat: int, level: int, health: int) -> int:
	return maxi(ceili(int(upgrade(cat, level).price) * health / 255.0), 1)


## Worth of the player's parts at their health, the yardstick for the opponents' budgets.
func parts_value() -> int:
	var v := 0
	for cat in 7:
		v += cost(cat, levels[cat], healths[cat])
	return v


## An opponent's upgrade levels (docs/ki.md): a budget close to the player's parts value, spent
## level by level on categories drawn by its own random preferences, parts always new.
func ai_levels(rng: RandomNumberGenerator, pacer := false) -> PackedByteArray:
	var lv := PackedByteArray([0, 0, 0, 0, 0, 0, 0])
	var lo := 1.00 if pacer else (0.90 if ((not tournament and ai_speed >= 2) or (tournament and circuit >= 2)) else 0.85)
	var hi := 1.18 if pacer else 1.15
	var left := int(parts_value() * rng.randf_range(lo, hi))
	var like := PackedFloat32Array()
	for cat in 7:
		like.append(rng.randf() ** 2)
		left -= int(upgrade(cat, 0).price)   # the stock parts are part of the worth
	while true:
		var total := 0.0
		var step := PackedInt32Array()
		for cat in 7:
			var d := 1 << 30
			if lv[cat] < 5:
				d = int(upgrade(cat, lv[cat] + 1).price) - int(upgrade(cat, lv[cat]).price)
			step.append(d)
			if d <= left:
				total += like[cat] + 0.02
		if total == 0.0:
			return lv
		var r := rng.randf() * total
		for cat in 7:
			if step[cat] > left:
				continue
			r -= like[cat] + 0.02
			if r <= 0.0:
				lv[cat] += 1
				left -= step[cat]
				break
	return lv


func affordable(cat: int, level: int, health: int) -> bool:
	return _has_infinite_money() or cost(cat, level, health) <= truguts + trade_in(cat)


## Buys a part (440800): the old one goes back to the seller. Returns false if too expensive.
func buy(cat: int, level: int, health: int, from_junkyard := false) -> bool:
	if not affordable(cat, level, health):
		return false
	spend(cost(cat, level, health) - trade_in(cat))
	if from_junkyard:
		for slot: Array in junkyard:
			if slot[0] == cat and slot[1] == level and slot[2] == health:
				slot[1] = levels[cat]
				slot[2] = healths[cat]
				break
	levels[cat] = level
	healths[cat] = health
	save_game()
	return true


func buy_pit_droid() -> bool:
	if pit_droids >= 4 or (not _has_infinite_money() and truguts < 1000):
		return false
	spend(1000)
	pit_droids += 1
	save_game()
	return true


## swrRace_UpdatePartsHealth (43d720): the race damage (x255, at most 1530) wears random
## upgraded parts in chunks of 25..76, then the pit droids (255 each) repair in chunks.
func wear_parts(total_damage: float) -> void:
	var budget := mini(int(total_damage * 255.0), 1530)
	if Array(levels).all(func(l: int) -> bool: return l == 0):
		return
	var chunk := 25 + int(randf() * 52.0)
	while chunk <= budget:
		var p := randi() % 7
		if levels[p] > 0:
			healths[p] = maxi(healths[p] - chunk, 0)
		budget -= chunk
		chunk = 25 + int(randf() * 52.0)
	var missing := 0
	for p in 7:
		if levels[p] == 0:
			healths[p] = 255
		missing += 255 - healths[p]
	var repair := pit_droids * 255
	if repair >= missing:
		healths = PackedByteArray([255, 255, 255, 255, 255, 255, 255])
		return
	chunk = 25 + int(randf() * 52.0)
	while chunk <= repair:
		var p := randi() % 7
		if healths[p] < 255:
			if 255 - healths[p] < chunk:
				repair -= (chunk + healths[p] + 1) & 0xff    # the original's byte arithmetic
				healths[p] = 255
			else:
				healths[p] += chunk
				repair -= chunk
		chunk = 25 + int(randf() * 52.0)


# --- results screen (439ce0) ---

## Index of the current track in its circuit (swrObjHang_trackInCircuitIdx), -1 if none.
## SelectDemoTracks (440c10): five different tracks, each a random circuit 0..3 and a random
## track in it, kept when the profile has it open (with first: free play's masks instead).
func select_demo(first := -1) -> void:
	demo = PackedInt32Array()
	if first >= 0:
		demo.append(first)
	var open := 0
	for c in 4:
		var mask: int = beat_global[c] if first >= 0 else (tracks_unlocked[c] if c < 3 else circuits_completed)
		for i in int(hangar.circuit_sizes[c]):
			open += mask >> i & 1
	if open < 5:
		demo = PackedInt32Array()             # the original would spin here forever
		return
	while demo.size() < 5:
		var c := int(randf() * 4.0)
		var i := int(randf() * int(hangar.circuit_sizes[c]))
		var mask: int = beat_global[c] if first >= 0 else (tracks_unlocked[c] if c < 3 else circuits_completed)
		if mask & (1 << i) and not circuit_track(c, i) in demo:
			demo.append(circuit_track(c, i))
	demo_i = 0


func track_in_circuit() -> int:
	for i in int(hangar.circuit_sizes[circuit]):
		if circuit_track(circuit, i) == track:
			return i
	return -1


## Race and lap record of the current track; the race record only over three laps.
func enter_records(total: float, best: float, laps_run: int) -> void:
	var r: Dictionary = records[track * 2 + int(mirror)]
	if laps_run == 3 and total > 0.0 and total < RECORD_EMPTY and total < float(r.time3):
		r.time3 = total
		r.name3 = player_name
		r.erase("name3_raw")
		r.pilot3 = pilot
	if best > 0.0 and best < RECORD_EMPTY and best < float(r.lap):
		r.lap = best
		r.name_lap = player_name
		r.erase("name_lap_raw")
		r.pilot_lap = pilot


## Tournament win: the track's favourite pilot joins (g_aTrackInfos +0xa). Returns him or -1.
func unlock_favourite() -> int:
	var f := int(hangar.tracks[track].favourite)
	if f == 2 and track != 1:
		f = 0
	if f <= 0 or pilots_unlocked & (1 << f):
		return -1
	pilots_unlocked |= 1 << f
	pilots_global |= pilots_unlocked
	save_game()
	return f


## Prize, next track or circuit, best place and the global unlocks. Returns the truguts won.
func tournament_result(place: int, total_damage: float) -> int:
	var c := circuit
	var i := track_in_circuit()
	var won := 0
	if i >= 0 and place <= required_place(c, i):
		var prev := best_place(c, i)
		if track_pays(c, i):
			won = prize(place)
			truguts += won
			if c < 3:
				var last := int(hangar.circuit_sizes[c]) - 1
				if i == last and not circuits_completed & (1 << c):
					circuits_completed |= 1 << c
					circuit = 3                         # the circuit opens an invitational track
					track = circuit_track(3, c)
				elif i < last and not tracks_unlocked[c] & (1 << (i + 1)):
					track = circuit_track(c, i + 1)
				tracks_unlocked[c] |= 1 << (i + 1)
			wear_parts(total_damage)
		if c == 2 and i == int(hangar.circuit_sizes[2]) - 1:
			select_demo()                       # 43a479: the credits demo after the last circuit
		if prev < 4 - place:
			beat_place[c] = (beat_place[c] & ~(3 << (i * 2))) | ((4 - place) << (i * 2))
			if beat_place[0] == 0x3fff and beat_place[1] == 0x3fff and beat_place[2] == 0x3fff:
				if not circuits_completed & 8:
					circuits_completed |= 8
					circuit = 3
					track = circuit_track(3, 3)
				elif beat_place[3] == 0xff:
					unlock_flags |= 0x20
	for k in 4:
		var m: int = tracks_unlocked[k] if k < 3 else circuits_completed
		beat_global[k] = maxi(beat_global[k], m)
	save_game()
	return won


## User-requested Hardcore bounty: results can reopen after the unlock movie, so pay it once.
func award_race_bonus() -> int:
	if bool(last_result.get("online", false)) or not bool(last_result.get("hardcore", false)):
		return 0
	var bonus := clampi(int(last_result.get("ram_bonus", 0)), 0, 1200)
	if bool(last_result.get("ram_bonus_paid", false)):
		return bonus
	last_result.ram_bonus_paid = true
	truguts += bonus
	if bonus > 0 and not player_name.is_empty(): save_game()
	return bonus


# --- winnings (CourseInfoMenu price table) ---

## hang->winnings (swrObjHang_Init): truguts per split (fair, skilled, winner takes all) and place.
const PURSE := [[800, 700, 600, 100], [1200, 600, 300, 100], [2200, 0, 0, 0]]


const HARDCORE_PURSE := 1.5


## Prize of a place (1..4) on the current circuit: x1.0 / 1.5 / 2.0 / 2.5, hardcore x1.5 on top.
func prize(place: int) -> int:
	if place < 1 or place > 4:
		return 0
	var k := HARDCORE_PURSE if hardcore and tournament else 1.0
	return int((1.0 + circuit * 0.5) * PURSE[winnings - 1][place - 1] * k)


## GetRequiredPlaceToProceed: 4th on the first six tracks of circuits 0-2, else 3rd.
static func required_place(c: int, i: int) -> int:
	return 3 if c > 2 or i > 5 else 4


## isTrackUnlocked: the track still pays out (not yet placed, or the next one still closed).
func track_pays(c: int, i: int) -> bool:
	var next_open := c < 3 and tracks_unlocked[c] & (1 << (i + 1)) != 0
	return not ((required_place(c, i) > 3 or best_place(c, i) != 0) and (c > 2 or next_open))


# --- save ---

func _reset_global_preserve_slot0() -> void:
	# swrRace_ResetGameData(0) 0x421b20 + InitDefaultGameData 0x44e320 when pilots_global == 0 (0x421d80).
	var slot0: Dictionary = (save_profiles[0] as Dictionary).duplicate(true) \
			if not save_profiles.is_empty() and save_profiles[0] is Dictionary \
			else _profile_slot_defaults(0)
	beat_global = PackedByteArray([7, 3, 1, 0])
	unlock_flags = 3
	pilots_global = DEFAULT_PILOTS
	for t in 25:
		for m in 2:
			var fav := int(hangar.tracks[t].favourite)
			records[t * 2 + m] = {time3 = RECORD_EMPTY, lap = RECORD_EMPTY,
					name3 = "A".repeat(32), name_lap = "A".repeat(32),
					pilot3 = fav, pilot_lap = fav}
	save_profiles = [slot0, _profile_slot_defaults(1), _profile_slot_defaults(2), _profile_slot_defaults(3)]
	save_checksum = _fresh_global_checksum()


## Writes the working profile and the global data (swrRace_SaveProfile + tgfd.dat).
## Both files are mirrored in the original binary layout as well; the JSON stays the primary
## port format because Godot has no equivalent of the Win32 FILE image writer.
func save_game() -> void:
	if pilots_global == 0:
		_reset_global_preserve_slot0()
	# swrRace_SaveGameData writes the image verbatim; only InitDefaultGameData sets the checksum.
	# Keep the loaded value, and compute the native default-image checksum once for a new install.
	if save_checksum < 0:
		save_checksum = _fresh_global_checksum()
	var p := {}
	if player_name != "":
		p = {name = player_name, pilot = pilot,
				tracks = Array(tracks_unlocked), circuits = circuits_completed, beat = Array(beat_place),
				pilots = pilots_unlocked, truguts = truguts, droids = pit_droids,
				levels = Array(levels), healths = Array(healths)}
		if profile_infinite_money:
			p["infinite_money"] = true
		p.merge(profile_meta, true)
		save_profiles = _global_profile_slots(p)
	var g := {beat_global = Array(beat_global), flags = unlock_flags, pilots = pilots_global,
			records = records, profiles = save_profiles, checksum = save_checksum}
	_store(GLOBAL, g)
	if player_name == "":
		_store_binary_global(GLOBAL_BINARY, g)
		return
	DirAccess.make_dir_recursive_absolute(PROFILES)
	_store(_profile_path(player_name), p)
	_store_binary_profile(_sav_path(player_name), p)
	var gb := g.duplicate()
	gb.merge({name = player_name, pilot = pilot, tracks = Array(tracks_unlocked),
			circuits = circuits_completed, beat = Array(beat_place),
			pilots_unlocked = pilots_unlocked, truguts = truguts, droids = pit_droids,
			levels = Array(levels), healths = Array(healths)})
	_store_binary_global(GLOBAL_BINARY, gb)


## swrSaveData.profiles[0..3]: slot 0 is the active working profile (CopyProfileToSave(0,0));
## slots 1..3 keep the stored/default profiles with linkedToSave=1 and saveSlot=i.
func _global_profile_slots(active: Dictionary) -> Array:
	var out: Array = []
	for s in 4:
		var slot: Dictionary = (save_profiles[s] as Dictionary).duplicate(true) \
				if s < save_profiles.size() and save_profiles[s] is Dictionary \
				else _profile_slot_defaults(s)
		if s == 0 and not active.is_empty():
			slot.merge(active, true)
			if not active.get("infinite_money", false):
				slot.erase("infinite_money")
			if not _name_raw_matches(str(slot.get("name", "")), slot.get("name_raw")):
				slot.erase("name_raw")
		out.append(slot)
	# swrRace_SaveCurrentProfile: linkedToSave mirrors the working profile into saveSlot first,
	# then copies it to slot 0 unconditionally.
	if not active.is_empty() and int(active.get("linked", 1)) == 1:
		var target := int(active.get("save_slot", 0))
		if target >= 0 and target < 4 and target != 0:
			var mirrored: Dictionary = (out[target] as Dictionary).duplicate(true)
			mirrored.merge(active, true)
			if not active.get("infinite_money", false):
				mirrored.erase("infinite_money")
			if not _name_raw_matches(str(mirrored.get("name", "")), mirrored.get("name_raw")):
				mirrored.erase("name_raw")
			out[target] = mirrored
	return out


## swrRace_InitDefaultGameData computes the checksum on the freshly generated default image,
## before ResetGameData restores profiles[0]. Reproduce that image so a new install's first
## tgfd.dat carries the native checksum instead of a checksum of the player's later state.
func _fresh_global_checksum() -> int:
	var d := {profiles = [], records = {}, checksum = 0}
	for s in 4:
		d.profiles.append(_profile_slot_defaults(s))
	for i in 50:
		var fav := int(hangar.tracks[i >> 1].favourite)
		d.records[i] = {time3 = RECORD_EMPTY, lap = RECORD_EMPTY,
				name3 = "A".repeat(32), name_lap = "A".repeat(32),
				pilot3 = fav, pilot_lap = fav}
	return _crc32(_write_global_binary(d).slice(4))


static func _store(path: String, d: Dictionary) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(d))


static func _profile_path(n: String) -> String:
	return PROFILES + n.to_lower().validate_filename() + ".json"


static func _sav_path(n: String) -> String:
	return PROFILES + n.to_lower().validate_filename() + ".sav"


## elfSaveLoad version magic prefixed to tgfd.dat and every .sav.
const SAVE_MAGIC := 0x10003
const SAVE_IMAGE := 0xfd4
const SAVE_PROFILE := 0x50


static func _put_u8(b: PackedByteArray, o: int, v: int) -> void:
	b[o] = v & 0xff


static func _put_u16(b: PackedByteArray, o: int, v: int) -> void:
	b.encode_u16(o, v & 0xffff)


static func _put_u32(b: PackedByteArray, o: int, v: int) -> void:
	b.encode_u32(o, v & 0xffffffff)


static func _put_f32(b: PackedByteArray, o: int, v: float) -> void:
	b.encode_float(o, v)


## Fixed 32-byte char field. The native arrays are not NUL-terminated (record names
## default to 32x 'A'), so all 32 bytes are written, not 31.
static func _put_name(b: PackedByteArray, o: int, n: String) -> void:
	var raw := n.to_utf8_buffer()
	for i in mini(raw.size(), 32):
		b[o + i] = raw[i]


## swrRace_GenerateDefaultDataSAV(1, slot): empty name, linkedToSave=1, saveSlot=slot,
## pilot 0, tracks {1,1,1}, pilots 0x22e01, 400 truguts, one droid, full health.
static func _profile_slot_defaults(slot: int) -> Dictionary:
	return {name = "", pilot = 0, tracks = [1, 1, 1], circuits = 0, beat = [0, 0, 0, 0],
			pilots = DEFAULT_PILOTS, truguts = DEFAULT_TRUGUTS, droids = 1,
			levels = [0, 0, 0, 0, 0, 0, 0], healths = [255, 255, 255, 255, 255, 255, 255],
			unk20 = 0, linked = 1, save_slot = slot, unk23 = 0, unk29 = 0, unk32 = [0, 0],
			unk3c = 0, unk4f = 0}


## True only when a preserved 32-byte native name_raw array actually decodes to `name`.
static func _name_raw_matches(name: String, raw: Variant) -> bool:
	if not raw is Array or (raw as Array).is_empty():
		return false
	var bytes := PackedByteArray()
	var arr: Array = raw
	for i in mini(arr.size(), 32):
		var v := int(arr[i]) & 0xff
		if v == 0:
			break
		bytes.append(v)
	return bytes.get_string_from_utf8() == name


## swrSaveProfile is 0x50 bytes (types.h): name[32], linkedToSave, pilotId, track masks,
## circuitsCompleted, beatTrackPlace[4], pilotsUnlocked, truguts, pit droids, upgrades.
static func _write_profile(b: PackedByteArray, o: int, d: Dictionary) -> void:
	var nm := str(d.get("name", ""))
	if d.has("name_raw") and _name_raw_matches(nm, d["name_raw"]):
		var raw: Array = d["name_raw"]
		for i in mini(raw.size(), 32):
			b[o + i] = int(raw[i]) & 0xff
	else:
		_put_name(b, o, nm)
	_put_u8(b, o + 0x20, int(d.get("unk20", 0)))
	_put_u8(b, o + 0x21, int(d.get("linked", d.get("linked_to_save", 1))))
	_put_u8(b, o + 0x22, int(d.get("save_slot", 0)))
	_put_u8(b, o + 0x23, int(d.get("unk23", 0)))
	_put_u8(b, o + 0x24, int(d.get("pilot", 0)))
	var tracks: Array = d.get("tracks", [1, 1, 1])
	for i in 3:
		_put_u8(b, o + 0x25 + i, int(tracks[i]) if i < tracks.size() else 1)
	_put_u8(b, o + 0x28, int(d.get("circuits", 0)))
	_put_u8(b, o + 0x29, int(d.get("unk29", 0)))
	var beat: Array = d.get("beat", [0, 0, 0, 0])
	for i in 4:
		_put_u16(b, o + 0x2a + 2 * i, int(beat[i]) if i < beat.size() else 0)
	var unk32: Array = d.get("unk32", [0, 0])
	for i in 2:
		_put_u8(b, o + 0x32 + i, int(unk32[i]) if i < unk32.size() else 0)
	_put_u32(b, o + 0x34, int(d.get("pilots", d.get("pilots_unlocked", DEFAULT_PILOTS))))
	_put_u32(b, o + 0x38, int(d.get("truguts", DEFAULT_TRUGUTS)))
	_put_u32(b, o + 0x3c, int(d.get("unk3c", 0)))
	_put_u8(b, o + 0x40, int(d.get("droids", 1)))
	var levels: Array = d.get("levels", [0, 0, 0, 0, 0, 0, 0])
	var healths: Array = d.get("healths", [255, 255, 255, 255, 255, 255, 255])
	for i in 7:
		_put_u8(b, o + 0x41 + i, int(levels[i]) if i < levels.size() else 0)
		_put_u8(b, o + 0x48 + i, int(healths[i]) if i < healths.size() else 255)
	_put_u8(b, o + 0x4f, int(d.get("unk4f", 0)))


static func _read_profile(b: PackedByteArray, o: int) -> Dictionary:
	var full := b.slice(o, o + 32)
	var raw := full
	var zero := raw.find(0)
	if zero >= 0:
		raw = raw.slice(0, zero)
	return {name = raw.get_string_from_utf8(), name_raw = Array(full), pilot = b[o + 0x24],
			tracks = [b[o + 0x25], b[o + 0x26], b[o + 0x27]],
			circuits = b[o + 0x28],
			beat = [b.decode_u16(o + 0x2a), b.decode_u16(o + 0x2c),
					b.decode_u16(o + 0x2e), b.decode_u16(o + 0x30)],
			pilots = b.decode_u32(o + 0x34), truguts = b.decode_s32(o + 0x38),
			droids = b[o + 0x40], levels = Array(b.slice(o + 0x41, o + 0x48)),
			healths = Array(b.slice(o + 0x48, o + 0x4f)),
			unk20 = b[o + 0x20], linked = b[o + 0x21], save_slot = b[o + 0x22],
			unk23 = b[o + 0x23], unk29 = b[o + 0x29],
			unk32 = [b[o + 0x32], b[o + 0x33]], unk3c = b.decode_u32(o + 0x3c),
			unk4f = b[o + 0x4f]}


## elfSaveLoad CRC32 (polynomial 0x04c11db7, reflected table construction as 0x44e4a0).
static func _crc32(data: PackedByteArray) -> int:
	var crc := -1
	for byte: int in data:
		crc ^= byte << 24
		for bit in 8:
			crc = ((crc << 1) ^ 0x04c11db7) if (crc & 0x80000000) else (crc << 1)
			crc &= 0xffffffff
	return crc ^ 0xffffffff


## Record names are fixed 32-byte arrays and may contain bytes that are not valid UTF-8.
## When read from a native image, name3_raw/name_lap_raw keep those bytes for exact rewrites;
## setting a new record erases the raw key so the current player name wins.
static func _put_record_name(b: PackedByteArray, o: int, r: Dictionary, key: String) -> void:
	var raw_key := key + "_raw"
	if r.has(raw_key) and r[raw_key] is Array:
		var raw: Array = r[raw_key]
		for i in mini(raw.size(), 32):
			b[o + i] = int(raw[i]) & 0xff
	else:
		_put_name(b, o, str(r.get(key, "")))


## swrSaveData is 0xfd4 bytes, preceded by SAVE_MAGIC (types.h). Records are indexed
## [track*2 + mirror]; checksum covers the 0xfd0 bytes after itself.
static func _write_global_binary(d: Dictionary) -> PackedByteArray:
	var b := PackedByteArray()
	b.resize(SAVE_IMAGE)
	b.fill(0)
	_put_u8(b, 0x04, int(d.get("unk4", 1)))
	_put_u8(b, 0x05, int(d.get("sfx_volume", 225)))
	_put_u16(b, 0x06, int(d.get("music_volume", 200)))
	_put_u32(b, 0x08, int(d.get("flags", 3)))
	var beat: Array = d.get("beat_global", [7, 3, 1, 0])
	for i in 4:
		_put_u8(b, 0x0c + i, int(beat[i]) if i < beat.size() else 0)
	_put_u32(b, 0x10, int(d.get("pilots", DEFAULT_PILOTS)))
	var profiles: Array = d.get("profiles", [])
	for s in 4:
		var profile: Dictionary
		if s < profiles.size() and profiles[s] is Dictionary:
			profile = profiles[s]
		elif s == 0 and d.get("profile", {}) is Dictionary:
			profile = d.get("profile", {})
		else:
			profile = _profile_slot_defaults(s)
		_write_profile(b, 0x14 + SAVE_PROFILE * s, profile)
	var rec: Dictionary = d.get("records", {})
	for i in 50:
		var r: Dictionary = rec.get(i, rec.get(str(i), {}))
		_put_f32(b, 0x154 + 4 * i, float(r.get("time3", RECORD_EMPTY)))
		_put_f32(b, 0x21c + 4 * i, float(r.get("lap", RECORD_EMPTY)))
		_put_record_name(b, 0x2e4 + 32 * i, r, "name3")
		_put_record_name(b, 0x924 + 32 * i, r, "name_lap")
		_put_u8(b, 0xf64 + i, int(r.get("pilot3", 0)))
		_put_u8(b, 0xf96 + i, int(r.get("pilot_lap", 0)))
	var tail: Array = d.get("unkfc8", [])
	for i in mini(tail.size(), 12):
		_put_u8(b, 0xfc8 + i, int(tail[i]))
	var checksum := int(d.get("checksum", -1))
	if checksum < 0:
		checksum = _crc32(b.slice(4, SAVE_IMAGE))
	_put_u32(b, 0, checksum)
	return b


## Parses the complete 0xfd4-byte swrSaveData image, including all four embedded profile
## slots, the audio bytes and the unnamed 0xfc8 tail.
static func _read_global_image(b: PackedByteArray) -> Dictionary:
	var d := {checksum = b.decode_u32(0),
			unk4 = b[0x04], sfx_volume = b[0x05], music_volume = b.decode_u16(0x06),
			flags = b.decode_u32(0x08),
			beat_global = [b[0x0c], b[0x0d], b[0x0e], b[0x0f]],
			pilots = b.decode_u32(0x10), profiles = [], records = {},
			unkfc8 = Array(b.slice(0xfc8, 0xfd4))}
	for s in 4:
		d.profiles.append(_read_profile(b, 0x14 + SAVE_PROFILE * s))
	for i in 50:
		var n3 := b.slice(0x2e4 + 32 * i, 0x304 + 32 * i)
		var nl := b.slice(0x924 + 32 * i, 0x944 + 32 * i)
		d.records[i] = {time3 = b.decode_float(0x154 + 4 * i),
				lap = b.decode_float(0x21c + 4 * i),
				name3 = n3.get_string_from_utf8(), name_lap = nl.get_string_from_utf8(),
				name3_raw = Array(n3), name_lap_raw = Array(nl),
				pilot3 = b[0xf64 + i], pilot_lap = b[0xf96 + i]}
	return d


static func _store_binary_global(path: String, d: Dictionary) -> void:
	var profile := {name = d.get("name", ""), pilot = d.get("pilot", 0),
			tracks = d.get("tracks", [1, 1, 1]), circuits = d.get("circuits", 0),
			beat = d.get("beat", [0, 0, 0, 0]), pilots = d.get("pilots_unlocked", DEFAULT_PILOTS),
			truguts = d.get("truguts", DEFAULT_TRUGUTS), droids = d.get("droids", 1),
			levels = d.get("levels", [0, 0, 0, 0, 0, 0, 0]),
			healths = d.get("healths", [255, 255, 255, 255, 255, 255, 255])} if d.has("name") else {}
	var src := d.duplicate()
	if not profile.is_empty():
		src.profile = profile
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return
	var b := PackedByteArray()
	b.resize(4)
	b.encode_u32(0, SAVE_MAGIC)
	f.store_buffer(b)
	f.store_buffer(_write_global_binary(src))


static func _store_binary_profile(path: String, d: Dictionary) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return
	var b := PackedByteArray()
	b.resize(4 + SAVE_PROFILE)
	b.fill(0)
	b.encode_u32(0, SAVE_MAGIC)
	_write_profile(b, 4, d)
	f.store_buffer(b)


static func _read_binary(path: String, size: int) -> PackedByteArray:
	var raw := FileAccess.get_file_as_bytes(path)
	if raw.size() < 4 + size or raw.decode_u32(0) != SAVE_MAGIC:
		return PackedByteArray()
	return raw.slice(4, 4 + size)


func _apply_profile_dict(d: Dictionary, fallback_name := "") -> void:
	player_name = d.get("name", fallback_name)
	pilot = int(d.get("pilot", 0))
	tracks_unlocked = PackedByteArray(d.get("tracks", [1, 1, 1]))
	circuits_completed = int(d.get("circuits", 0))
	beat_place = PackedInt32Array(d.get("beat", [0, 0, 0, 0]))
	pilots_unlocked = int(d.get("pilots", DEFAULT_PILOTS))
	profile_infinite_money = bool(d.get("infinite_money", false))
	truguts = MONEY if _has_infinite_money() else int(d.get("truguts", DEFAULT_TRUGUTS))
	pit_droids = int(d.get("droids", 1))
	levels = PackedByteArray(d.get("levels", [0, 0, 0, 0, 0, 0, 0]))
	healths = PackedByteArray(d.get("healths", [255, 255, 255, 255, 255, 255, 255]))
	profile_meta = {}
	for k in ["name_raw", "unk20", "linked", "save_slot", "unk23", "unk29", "unk32", "unk3c", "unk4f"]:
		if d.has(k):
			if k == "name_raw" and not _name_raw_matches(player_name, d[k]):
				continue
			profile_meta[k] = d[k]
	# swrRace_LoadProfile 0x421850 clears unk3c after copying the profile into saveData.profiles[0].
	profile_meta["unk3c"] = 0


func load_global() -> void:
	var d = _json(GLOBAL) if FileAccess.file_exists(GLOBAL) else null
	if not d is Dictionary:
		var b := _read_binary(GLOBAL_BINARY, SAVE_IMAGE)
		if b.is_empty():
			return
		d = _read_global_image(b)
	beat_global = PackedByteArray(d.get("beat_global", [7, 3, 1, 0]))
	unlock_flags = int(d.get("flags", 3))
	pilots_global = int(d.get("pilots", DEFAULT_PILOTS))
	save_checksum = int(d.get("checksum", -1))
	var p = d.get("profiles", [])
	save_profiles = p if p is Array else []
	# swrRace_LoadGameData 0x421b90 clears the working profile's unk3c after loading the image.
	planet_movies_seen = 0
	if not save_profiles.is_empty() and save_profiles[0] is Dictionary:
		save_profiles[0]["unk3c"] = 0
	var r: Dictionary = d.get("records", {})
	for k in r:
		records[int(k)] = r[k]
	if pilots_global == 0:
		_reset_global_preserve_slot0()
	# 0x421810 -> 0x44e500(0, 0): restore slot 0 as active working profile on startup.
	if not save_profiles.is_empty() and save_profiles[0] is Dictionary:
		var slot0_name := str(save_profiles[0].get("name", ""))
		if slot0_name != "" and profile_exists(slot0_name):
			if not load_profile(slot0_name):
				_apply_profile_dict(save_profiles[0], slot0_name)


## Saved player names, sorted (swrConfig_RefreshPlayerListMenu lists the .sav files).
func profile_names() -> PackedStringArray:
	var out := PackedStringArray()
	if not DirAccess.dir_exists_absolute(PROFILES):
		return out
	var files := DirAccess.get_files_at(PROFILES)
	var json_stems := {}
	for f in files:
		if f.ends_with(".json"):
			var d = _json(PROFILES + f)
			if d is Dictionary and d.get("name", "") != "":
				json_stems[f.get_basename().to_lower()] = true
				if not out.has(d.name):
					out.append(d.name)
	for f in files:
		if f.ends_with(".sav"):
			if json_stems.has(f.get_basename().to_lower()):
				continue
			var b := _read_binary(PROFILES + f, SAVE_PROFILE)
			if not b.is_empty():
				var n := str(_read_profile(b, 0).name)
				if n != "" and not out.has(n) and profile_exists(n):
					out.append(n)
	out.sort()
	return out


func profile_exists(n: String) -> bool:
	return FileAccess.file_exists(_profile_path(n)) or FileAccess.file_exists(_sav_path(n))


## swrRace_LoadProfile: false when the file is missing or broken.
func load_profile(n: String) -> bool:
	var d = _json(_profile_path(n)) if FileAccess.file_exists(_profile_path(n)) else null
	if not d is Dictionary:
		var b := _read_binary(_sav_path(n), SAVE_PROFILE)
		if b.is_empty():
			return false
		d = _read_profile(b, 0)
	_apply_profile_dict(d, n)
	if save_profiles.is_empty():
		save_profiles = [_profile_slot_defaults(0), _profile_slot_defaults(1),
				_profile_slot_defaults(2), _profile_slot_defaults(3)]
	var slot0: Dictionary = (save_profiles[0] as Dictionary).duplicate(true)
	slot0.merge(d, true)
	if not d.get("infinite_money", false):
		slot0.erase("infinite_money")
	if not _name_raw_matches(str(slot0.get("name", "")), slot0.get("name_raw")):
		slot0.erase("name_raw")
	slot0["unk3c"] = 0
	planet_movies_seen = 0
	save_profiles[0] = slot0
	generate_junkyard()
	return true


func delete_profile(n: String) -> void:
	DirAccess.remove_absolute(_profile_path(n))
	DirAccess.remove_absolute(_sav_path(n))
	var was_active := n == player_name
	var slot0_matches := not save_profiles.is_empty() and save_profiles[0] is Dictionary \
			and str(save_profiles[0].get("name", "")) == n
	if was_active:
		new_profile("")
	if slot0_matches:
		save_profiles[0] = _profile_slot_defaults(0)
	if was_active or slot0_matches:
		save_game()

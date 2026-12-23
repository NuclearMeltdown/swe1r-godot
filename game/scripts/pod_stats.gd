class_name PodStats
extends Resource
## A racer's stat block in the original game's units, read from
## data/racers.json (extracted from SWEP1RCR.EXE by tools/extract_racers.py).
## Pod converts the units; the conversion factors live there.

const DATA := "res://data/racers.json"

@export var racer_name := ""
@export var traction := 0.5             ## antiskid, 0..1
@export var turn_response := 300.0
@export var max_turn_rate := 110.0      ## deg/s
@export var acceleration := 3.0         ## lower accelerates faster
@export var max_speed := 490.0          ## km/h as shown on the speedometer
@export var air_brake := 30.0
@export var deceleration := 60.0
@export var boost_thrust := 200.0       ## km/h on top of max_speed
@export var heat_rate := 13.0           ## heat points per second while boosting
@export var cool_rate := 9.0            ## heat points per second while not boosting
@export var hover_height := 4.99
@export var repair_rate := 0.4          ## damage per second while repairing
@export var bump_mass := 50.0
@export var damage_immunity := 0.6      ## 0..1
@export var intersect_radius := 5.0

static var _all: Array[PodStats] = []


static func all() -> Array[PodStats]:
	if _all.is_empty():
		var json: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DataPaths.path("racers.json")))
		for row: Dictionary in json["racers"]:
			var s := PodStats.new()
			s.racer_name = row["name"]
			for key: String in row:
				if key != "name":
					s.set(key, float(row[key]))
			_all.append(s)
	return _all


## Row i belongs to pilot i (pod_data id).
static func by_id(i: int) -> PodStats:
	var a := all()
	i = GameState.base_pilot(i)          # the secret pods keep their base racer's handling
	return a[i] if i >= 0 and i < a.size() else a[0]


static func by_name(n: String) -> PodStats:
	for s in all():
		if s.racer_name.begins_with(n):
			return s
	return all()[0]

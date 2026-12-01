extends Node
## B26: the original tgfd.dat/.sav binary layouts are written and read back field-for-field.
## This is the port writer <-> port reader roundtrip plus layout/size checks. Native byte equality
## is covered separately by save_native_golden_smoke.gd with the real ANAKIN.sav/tgfd.dat files.

var failed := false


func check(ok: bool, why: String) -> void:
	if not ok:
		failed = true
		push_error(why)


func _ready() -> void:
	var profile := {
		name = "Kurzer Test",
		pilot = 7,
		tracks = [0x15, 3, 1],
		circuits = 5,
		beat = [0x3fff, 0x00aa, 0x0055, 0x0001],
		pilots_unlocked = 0x1234567,
		truguts = 4321,
		droids = 3,
		levels = [1, 2, 3, 4, 5, 1, 2],
		healths = [255, 200, 150, 100, 50, 25, 0],
	}
	var psav := "user://save_format_test.sav"
	GameState._store_binary_profile(psav, profile)
	var raw := FileAccess.get_file_as_bytes(psav)
	check(raw.size() == 4 + GameState.SAVE_PROFILE, "profile .sav must be magic + 0x50 bytes")
	check(raw.decode_u32(0) == GameState.SAVE_MAGIC, "profile .sav must carry magic 0x10003")
	var back := GameState._read_profile(raw.slice(4), 0)
	check(back.name == profile.name, "profile name roundtrip")
	check(int(back.pilot) == profile.pilot, "pilot id roundtrip")
	check(Array(back.tracks) == profile.tracks, "track masks roundtrip")
	check(int(back.circuits) == profile.circuits, "circuits roundtrip")
	check(Array(back.beat) == profile.beat, "beatTrackPlace roundtrip")
	check(int(back.pilots) == profile.pilots_unlocked, "pilotsUnlocked roundtrip")
	check(int(back.truguts) == profile.truguts, "truguts roundtrip")
	check(int(back.droids) == profile.droids, "pit droid count roundtrip")
	check(Array(back.levels) == profile.levels, "upgrade levels roundtrip")
	check(Array(back.healths) == profile.healths, "upgrade health roundtrip")

	var records := {}
	for i in 50:
		records[i] = {time3 = 60.5 + i, lap = 20.25 + i, name3 = "R%d" % i,
				name_lap = "L%d" % i, pilot3 = i % 23, pilot_lap = (i + 1) % 23}
	var payload := {beat_global = [7, 3, 1, 0], flags = 0x23, pilots = 0x22e01,
			records = records, name = profile.name, pilot = profile.pilot,
			tracks = profile.tracks, circuits = profile.circuits, beat = profile.beat,
			pilots_unlocked = profile.pilots_unlocked, truguts = profile.truguts,
			droids = profile.droids, levels = profile.levels, healths = profile.healths}
	var tdat := "user://save_format_test.dat"
	GameState._store_binary_global(tdat, payload)
	var g := FileAccess.get_file_as_bytes(tdat)
	check(g.size() == 4 + GameState.SAVE_IMAGE, "tgfd.dat must be magic + 0xfd4 bytes")
	check(g.decode_u32(0) == GameState.SAVE_MAGIC, "tgfd.dat must carry magic 0x10003")
	var image := g.slice(4)
	check(image.decode_u32(0) == GameState._crc32(image.slice(4)), "tgfd.dat CRC32 mismatch")
	check(image.decode_u32(0x08) == 0x23, "unlockFlags roundtrip")
	check([image[0x0c], image[0x0d], image[0x0e], image[0x0f]] == [7, 3, 1, 0],
			"beatTracksGlobal roundtrip")
	check(image.decode_u32(0x10) == 0x22e01, "pilotsUnlockedGlobal roundtrip")
	var slot := GameState._read_profile(image, 0x14)
	check(slot.name == profile.name and int(slot.truguts) == profile.truguts,
			"embedded profile slot roundtrip")
	var r17: Dictionary = records[17]
	check(is_equal_approx(image.decode_float(0x154 + 4 * 17), float(r17.time3)),
			"record3LapTimes roundtrip")
	check(is_equal_approx(image.decode_float(0x21c + 4 * 17), float(r17.lap)),
			"recordLapTimes roundtrip")
	check(image.slice(0x2e4 + 32 * 17, 0x2e4 + 32 * 17 + 4).get_string_from_utf8() == "R17",
			"record3LapNames roundtrip")
	check(image.slice(0x924 + 32 * 17, 0x924 + 32 * 17 + 4).get_string_from_utf8() == "L17",
			"recordLapNames roundtrip")
	check(image[0xf64 + 17] == int(r17.pilot3) and image[0xf96 + 17] == int(r17.pilot_lap),
			"record pilots roundtrip")
	DirAccess.remove_absolute(psav)
	DirAccess.remove_absolute(tdat)
	print("FAIL save format" if failed else "PASS original tgfd.dat/.sav layouts, CRC32 and port writer/reader roundtrip")
	get_tree().quit(1 if failed else 0)

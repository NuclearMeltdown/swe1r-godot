extends Node

func _ready() -> void:
	var failures: Array[String] = []
	for index in GameState.pods.size():
		var pod: Dictionary = GameState.pods[index]
		var alt_id := int(pod.alt)
		var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(OrigModel.model_path(alt_id) + ".json"))
		var pilot_node := -1
		for n in info.nodes.size():
			if info.nodes[n].name == "part59":
				pilot_node = n
				break
		var expected := 0
		for mesh: Dictionary in info.meshes:
			if int(mesh.node) == pilot_node:
				expected += 1
		var display := OrigModel.new()
		display.hide_seated_pilot = true
		if not display.load_model(alt_id):
			failures.append("model %d missing" % alt_id)
		elif display.removed_seated_surfaces != expected:
			failures.append("pilot %d removed %d of %d seated surfaces" % [index, display.removed_seated_surfaces, expected])
		elif expected == 0:
			# Ark Roose's original alt13 has no part59 and no textures shared with his pilot.
			var pilot: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(OrigModel.model_path(int(pod.puppet)) + ".json"))
			var pilot_textures := {}
			for mat: Dictionary in pilot.materials:
				if mat.has("tex"): pilot_textures[int(mat.tex)] = true
			for mat: Dictionary in info.materials:
				if mat.has("tex") and pilot_textures.has(int(mat.tex)):
					failures.append("pilot %d has unclassified cockpit material" % index)
		display.free()
	var race_model := OrigModel.new()
	race_model.load_model(int(GameState.pods[0].alt))
	if race_model.removed_seated_surfaces != 0:
		failures.append("ordinary models unexpectedly remove their pilot")
	race_model.free()
	if failures.is_empty():
		print("PASS cockpit pilot surfaces in all %d display pods; normal race model untouched" % GameState.pods.size())
	else:
		for message in failures: push_error(message)
	get_tree().quit(0 if failures.is_empty() else 1)

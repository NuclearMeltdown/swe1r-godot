extends Node3D
## swrObjTrig_AddTriggerDescriptions 0x47d3a0: SpawnFlag (108) instances model 197
## at (centre.x+8, centre.y, centre.z-24). Model 196 is its actual knockdown clip;
## after it finishes the original swaps to model 197 child 0 (fallen).

var model: OrigModel
var impact: OrigModel
var fallen := false


func setup() -> void:
	model = OrigModel.create(197)
	add_child(model)
	_state(1)


func hit(direction: Vector3) -> void:
	if fallen or impact != null:
		return
	# HandleTrigger108 0x47c920 aligns the falling flag with the pod's XY travel.
	var horizontal := Vector3(direction.x, 0.0, direction.z)
	if horizontal.length_squared() > 0.000001:
		rotation.y = atan2(-horizontal.x, -horizontal.z)
	model.visible = false
	impact = OrigModel.create(196)
	add_child(impact)
	# Model 196's own animation duration (data/models/196.json: 2.2 s), not a guessed timer.
	var dur := 2.2
	if not impact._anims.is_empty():
		dur = float(impact._anims[0].state.dur)
	impact.play_clip(0.0, dur, 1.0, false)


func _process(_dt: float) -> void:
	if impact != null and impact.clip_done():
		impact.queue_free()
		impact = null
		fallen = true
		_state(0)
		model.visible = true


func _state(which: int) -> void:
	# The importer preserves both children of model 197's root selector.
	var parts := model.part(0).get_children()
	for i in parts.size():
		(parts[i] as Node3D).visible = i == which

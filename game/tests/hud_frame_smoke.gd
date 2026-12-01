extends Node
## GPU pixels from the actual HUD frame: native4603f0 has its blue top panel
## when modebit1 is clear; only the progress ring keeps the inset bottom line.
const VIEWPORTS := [Vector2i(640,480),Vector2i(768,480),Vector2i(960,540),Vector2i(1120,480)]
var failures := 0
var checks := 0

func check(ok: bool, why: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		if failures <= 12:
			push_error(why)

func pixel(pixels: Image, x: int, y: float) -> Color:
	return pixels.get_pixel(x,int(y*pixels.get_height()/240.0))

func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("HUD frame regression requires an actual rendering display")
		get_tree().quit(1)
		return
	var viewport := SubViewport.new()
	viewport.disable_3d = true
	viewport.transparent_bg = true
	viewport.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	var pod := Pod.new()
	var race := Race.new()
	var hud := Hud.new()
	hud.pod = pod
	hud.race = race
	viewport.add_child(hud)
	hud.set_process(false)
	hud._ui.set_process(false)
	hud._ui.set_anchors_preset(Control.PRESET_TOP_LEFT)
	hud._mma = 0.0
	var previous_mode: int = Hud.hud_mode
	var texture := Ui320.texture(75).get_image()
	print("Native header texture75: size%s upper%s lower%s" % [texture.get_size(),texture.get_pixel(2,1),texture.get_pixel(2,14)])
	var rendered := 0
	for dimensions: Vector2i in VIEWPORTS:
		viewport.size = dimensions
		hud._ui.size = Vector2(dimensions)
		for mode: int in [Hud.GAP_ARROWS,Hud.MAP_FAR,Hud.MAP_NEAR,Hud.MAP_FULL,Hud.OFF,Hud.PROGRESS_RING]:
			Hud.hud_mode = mode
			await get_tree().process_frame
			hud._frame()
			hud._ui.queue_redraw()
			await RenderingServer.frame_post_draw
			var pixels := viewport.get_texture().get_image()
			check(not pixels.is_empty() and pixels.get_size() == dimensions,"Missing/frozen GPU HUD image %s mode%d" % [dimensions,mode])
			if pixels.is_empty() or pixels.get_size() != dimensions:
				continue
			var k := dimensions.y/240.0
			var bottom := pixel(pixels,dimensions.x/2,221.0)
			var context := "%s mode%d" % [dimensions,mode]
			if mode == Hud.PROGRESS_RING:
				var top := pixel(pixels,dimensions.x/2,24.0)
				check(top.a < 0.02,context+" progress ring unexpectedly has the blue top gradient")
				check(bottom.a > 0.15 and bottom.g > bottom.r and bottom.g > bottom.b,context+" legitimate native bottom ring frame disappeared")
			else:
				check(bottom.a < 0.02,context+" unwanted horizontal line remains below damage/speedometer")
				for x: int in [int(2.0*k),dimensions.x/2,dimensions.x-1-int(2.0*k)]:
					var upper := pixel(pixels,x,24.0)
					var lower := pixel(pixels,x,37.0)
					check(upper.a > 0.3 and upper.b > upper.g*1.1 and upper.g > 0.1,context+" blue panel missing at x%d: %s" % [x,upper])
					check(upper.a > lower.a+0.2,context+" blue panel alpha does not fade vertically at x%d: %s→%s" % [x,upper,lower])
			rendered += 1
	Hud.hud_mode = previous_mode
	hud.free()
	pod.free()
	race.track.free()
	race.pause_menu.ui.free()
	race.pause_menu.free()
	race.free()
	viewport.free()
	print(("FAIL" if failures else "PASS")+" actual HUD frame pixels: %dimages,4ratios, normal/gap/minimap full-width fading blue header without bottom bar; native progress-ring bars retained; %dchecks/%dfailures" % [rendered,checks,failures])
	get_tree().quit(1 if failures else 0)

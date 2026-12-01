extends Node3D
## 16:10/ultrawide HUD placement and real physics occlusion, independent of the visual renderer.


func _ready() -> void:
	var ui := Ui320.new()
	ui.set_anchors_preset(Control.PRESET_TOP_LEFT)
	ui.wide_layout = true
	for dimensions in [Vector2(1200, 900), Vector2(1280, 800), Vector2(1600, 900), Vector2(2100, 900)]:
		ui.size = dimensions
		var width: float = dimensions.x * 240.0 / dimensions.y
		assert(is_equal_approx(ui.anchor_x(25.0), 25.0), "left HUD margin moved")
		assert(is_equal_approx(width - ui.anchor_x(278.0), 42.0), "right HUD margin changed")
		assert(is_equal_approx(ui.anchor_x(160.0), width * 0.5), "banner not centred")
		var crop := Ui320.cover_rect(Vector2(640, 480), dimensions)
		assert(Rect2(Vector2.ZERO, Vector2(640, 480)).encloses(crop), "background crops outside source")
		assert(is_equal_approx(crop.size.x / crop.size.y, dimensions.x / dimensions.y), "background distorted")
	ui.free()
	var race := Race.new()
	var test_pod := Pod.new()
	var camera := ChaseCamera.new()
	add_child(camera)
	camera.set_process(false)
	camera.current = true
	race._cam = camera
	Scenery.sun_positions = [Vector3(0, 0, -100)]
	Scenery.sun_scales = [1.0]
	Scenery.sun_tints = [Color.WHITE]
	Weather.sun_alpha = -1
	var hud := Hud.new()
	hud.race = race
	hud.pod = test_pod
	add_child(hud)
	hud.set_process(false)
	for test in [[2.5, 0xa3], [1.5, 0xa2], [0.5, 0xa1]]:
		race._countdown = test[0]
		hud._ui._sprites.clear()
		assert(hud._draw_countdown() and hud._ui._sprites.has(test[1]), "Countdown used the wrong original glyph")
		assert(hud._ui.tga_slots[test[1]] == Ui320.texture(18 + test[1] - 0xa0), "Countdown glyph texture missing")
		assert(hud._ui._sprites[test[1]][5] & Ui320.CENTRED, "Countdown glyph must be centred")
	await get_tree().physics_frame
	hud._sun_and_lensflare(1.0)
	assert(hud._ui._sprites.has(Hud.SUN_SLOT), "unobstructed sun missing")
	for i in 8:
		if hud._ui._sprites.has(Hud.FLARE_SLOT + i):
			assert(hud._ui._sprites[Hud.FLARE_SLOT + i][4].a <= 0.201, "opaque flare")
	var wall := StaticBody3D.new()
	wall.position.z = -10.0
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	wall.add_child(shape)
	add_child(wall)
	await get_tree().physics_frame
	await get_tree().physics_frame
	hud._ui._sprites.clear()
	hud._sun_and_lensflare(1.0)
	assert(not hud._ui._sprites.has(Hud.SUN_SLOT), "sun visible through track geometry")
	wall.collision_layer = 1 << 30
	await get_tree().physics_frame
	await get_tree().physics_frame
	hud._sun_and_lensflare(1.0)
	assert(hud._ui._sprites.has(Hud.SUN_SLOT), "racer body incorrectly hides sun")
	hud.free()
	test_pod.free()
	race.track.free()
	race.pause_menu.ui.free()
	race.pause_menu.free()
	race.free()
	print("PASS HUD edge/centre anchors at4:3/16:10/16:9/21:9, cover crop and real sun occlusion/transparent flares")
	get_tree().quit()

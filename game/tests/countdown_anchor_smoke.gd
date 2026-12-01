extends Node
## GPU regression: a centred sprite must stay centred while its scaled left edge
## crosses the HUD anchor boundary. No race or game assets are needed for the probe.

const SLOT := 9000
const SCALES := [1.3, 1.0, 0.77, 0.75, 0.73, 0.5, 0.25]
const VIEWPORTS := [Vector2i(640, 480), Vector2i(768, 480), Vector2i(960, 540), Vector2i(1120, 480)]


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Countdown anchor smoke requires a real rendering display")
		get_tree().quit(1)
		return
	var viewport := SubViewport.new()
	viewport.disable_3d = true
	viewport.transparent_bg = true
	viewport.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	var ui := Ui320.new()
	ui.set_anchors_preset(Control.PRESET_TOP_LEFT)
	ui.wide_layout = true
	viewport.add_child(ui)
	ui.set_process(false)
	var source := Image.create(128, 48, false, Image.FORMAT_RGBA8)
	source.fill(Color.WHITE)
	ui.tga_slots[SLOT] = ImageTexture.create_from_image(source)
	var failures := 0
	var rendered := 0
	for dimensions: Vector2i in VIEWPORTS:
		viewport.size = dimensions
		ui.size = Vector2(dimensions)
		for scale_factor: float in SCALES:
			# Each individual measurement explicitly submits and renders a fresh frame.
			await get_tree().process_frame
			ui.sprite(SLOT, 160.0, 100.0, scale_factor, scale_factor, Color.WHITE, Ui320.CENTRED)
			ui.queue_redraw()
			await RenderingServer.frame_post_draw
			var image := viewport.get_texture().get_image()
			if image.is_empty() or image.get_size() != dimensions:
				push_error("Missing GPU frame for %s scale %.2f" % [dimensions, scale_factor])
				get_tree().quit(1)
				return
			image.convert(Image.FORMAT_RGBA8)
			var bounds := _visible_bounds(image)
			var expected := Vector2(dimensions.x * 0.5, dimensions.y * 100.0 / 240.0)
			var centre := Vector2(bounds.position) + Vector2(bounds.size) * 0.5
			var expected_size := Vector2(128, 48) * scale_factor * dimensions.y / 240.0
			# The size assertion rejects stale captures as the probe shrinks each frame.
			var valid := bounds.has_area() and centre.distance_to(expected) <= 1.0
			valid = valid and absf(bounds.size.x - expected_size.x) <= 2.0
			valid = valid and absf(bounds.size.y - expected_size.y) <= 2.0
			if not valid:
				failures += 1
				print("FAIL countdown raster %s scale=%.2f bounds=%s centre=%s expected=%s" % [dimensions, scale_factor, bounds, centre, expected])
			rendered += 1
	viewport.queue_free()
	if failures:
		push_error("Countdown anchor raster: %d/%d rendered frames failed" % [failures, rendered])
		get_tree().quit(1)
		return
	print("PASS countdown anchor raster: %d GPU frames, 4:3/16:10/16:9/21:9, scales 1.30..0.25, centre and fresh rendered size verified" % rendered)
	get_tree().quit()


func _visible_bounds(image: Image) -> Rect2i:
	var pixels := image.get_data()
	var dimensions := image.get_size()
	var minimum := dimensions
	var maximum := Vector2i(-1, -1)
	for y in dimensions.y:
		for x in dimensions.x:
			if pixels[(y * dimensions.x + x) * 4 + 3] > 127:
				minimum.x = mini(minimum.x, x)
				minimum.y = mini(minimum.y, y)
				maximum.x = maxi(maximum.x, x)
				maximum.y = maxi(maximum.y, y)
	return Rect2i(minimum, maximum - minimum + Vector2i.ONE) if maximum.x >= 0 else Rect2i()

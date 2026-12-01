extends Node

var _fails := 0


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_fails += 1
		push_error("HD_ASSETS FAIL: " + msg)


func _ready() -> void:
	_check(OrigModel.has_hd_models(), "expected HD pod models installed")
	_check(Ui320.has_hd_ui(), "expected HD UI fonts installed")

	# 1. HD fonts: 8x atlas scale and identical glyph metrics vs stock.
	Ui320.use_hd_ui = true
	Ui320.reload_hd_ui()
	var ui := Ui320.new()
	add_child(ui)
	_check(Ui320._font_scale.size() == 5, "expected 5 fonts loaded")
	for fi in Ui320._font_scale.size():
		_check(Ui320._font_scale[fi] == Vector2(8.0, 8.0),
				"font%d expected 8x scale, got %s" % [fi, Ui320._font_scale[fi]])
	var hd_sizes := {}
	for fi in 5:
		var fd: Dictionary = Ui320._fonts.fonts[fi]
		var sample := "01:23.45" if fi in [1, 2] else "ANAKIN SKYWALKER ÄÖÜ"
		hd_sizes[fi] = [Ui320.string_width(sample, fd), Ui320.string_height(sample, fd)]

	Ui320.use_hd_ui = false
	Ui320.reload_hd_ui()
	for fi in Ui320._font_scale.size():
		_check(Ui320._font_scale[fi] == Vector2.ONE,
				"stock font%d expected 1x scale, got %s" % [fi, Ui320._font_scale[fi]])
		var fd: Dictionary = Ui320._fonts.fonts[fi]
		var sample := "01:23.45" if fi in [1, 2] else "ANAKIN SKYWALKER ÄÖÜ"
		_check(hd_sizes[fi][0] == Ui320.string_width(sample, fd) and hd_sizes[fi][1] == Ui320.string_height(sample, fd),
				"font%d string metrics changed under HD" % fi)
	Ui320.use_hd_ui = Controls.hd_ui
	Ui320.reload_hd_ui()
	ui.queue_free()

	# 2. Logical size metadata preserves 320x240 / 640x480 layout when HD sprites are larger.
	var synth := ImageTexture.create_from_image(Image.create(256, 128, false, Image.FORMAT_RGBA8))
	_check(Ui320.logical_size(synth) == Vector2(256, 128), "plain texture logical_size mismatch")
	synth.set_meta("logical_size", Vector2(32, 16))
	_check(Ui320.logical_size(synth) == Vector2(32, 16), "HD override logical_size metadata ignored")

	# 3. All 25 pods in OrigModel + PodModel with HD ON and bounded geometry (no sentinel explosions).
	OrigModel.use_hd_models = true
	for i in GameState.pods.size():
		var pd: Dictionary = GameState.pods[i]
		var pod_id := int(pd.pod)
		var mdl := OrigModel.new()
		_check(mdl.load_model(pod_id), "HD load failed for pod %d (pilot %d)" % [pod_id, i])
		if i < 23:
			_check(mdl.is_hd, "expected HD override active for pilot %d pod %d" % [i, pod_id])
			_check(mdl._scene_rest.size() >= 10, "HD pod %d missing display_scene poses" % pod_id)
		else:
			_check(not mdl.is_hd, "secret pilot %d pod %d unexpectedly marked HD" % [i, pod_id])
		mdl.free()

		var pm := PodModel.new()
		pm.setup(i)
		add_child(pm)
		_check(pm._turners.size() >= 3, "pilot %d PodModel missing turners" % i)
		for mi: MeshInstance3D in pm.find_children("*", "MeshInstance3D", true, false):
			if not PodModel._shown(mi, pm):
				continue
			var aabb := (pm.global_transform.affine_inverse() * mi.global_transform) * mi.get_aabb()
			_check(aabb.size.length() < 40.0 and aabb.get_center().length() < 40.0,
					"pilot %d mesh exploded bounds: pos=%s size=%s" % [i, aabb.position, aabb.size])
		pm.free()

	# 4. Stock fallback & texture cache separation.
	OrigModel.use_hd_models = false
	var stock_anakin := OrigModel.new()
	_check(stock_anakin.load_model(2) and not stock_anakin.is_hd, "stock fallback failed for pod 2")
	_check(not OrigModel._textures.has(1648), "HD-only texture leaked into stock texture cache")
	stock_anakin.free()
	OrigModel.use_hd_models = Controls.hd_models

	print("FAIL hd_assets_smoke (%d failures)" % _fails if _fails else "PASS hd_assets_smoke (all 5 HD fonts, logical size, 25 pods, stock fallback)")
	get_tree().quit(1 if _fails else 0)

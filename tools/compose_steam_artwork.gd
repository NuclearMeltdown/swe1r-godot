extends SceneTree
## Composites a subtle Godot Engine corner badge onto official SWE1R Steam artwork (headless).
## Usage: godot --headless -s tools/compose_steam_artwork.gd -- --src=... --badge=... --out=... --corner=bl --frac=0.16 --margin=22


static func _blend_pixel(img: Image, x: int, y: int, src: Color) -> void:
	if src.a <= 0.001:
		return
	var dst := img.get_pixel(x, y)
	var out_a := src.a + dst.a * (1.0 - src.a)
	if out_a <= 0.0001:
		img.set_pixel(x, y, Color(0, 0, 0, 0))
		return
	var out_rgb := (Vector3(src.r, src.g, src.b) * src.a + Vector3(dst.r, dst.g, dst.b) * dst.a * (1.0 - src.a)) / out_a
	img.set_pixel(x, y, Color(out_rgb.x, out_rgb.y, out_rgb.z, out_a))


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		args = OS.get_cmdline_args()

	var src_path := ""
	var badge_path := ""
	var out_path := ""
	var corner := "bl"
	var frac := 0.16
	var margin := 22
	var max_w := 0
	var max_h := 0

	for a: String in args:
		if a.begins_with("--src="): src_path = a.trim_prefix("--src=")
		elif a.begins_with("--badge="): badge_path = a.trim_prefix("--badge=")
		elif a.begins_with("--out="): out_path = a.trim_prefix("--out=")
		elif a.begins_with("--corner="): corner = a.trim_prefix("--corner=").to_lower()
		elif a.begins_with("--frac="): frac = float(a.trim_prefix("--frac="))
		elif a.begins_with("--margin="): margin = int(a.trim_prefix("--margin="))
		elif a.begins_with("--max-w="): max_w = int(a.trim_prefix("--max-w="))
		elif a.begins_with("--max-h="): max_h = int(a.trim_prefix("--max-h="))

	if src_path.is_empty() or badge_path.is_empty() or out_path.is_empty():
		push_error("compose_steam_artwork: --src, --badge, and --out are required")
		quit(1)
		return

	var canvas := Image.load_from_file(src_path)
	if canvas == null or canvas.is_empty():
		push_error("compose_steam_artwork: failed to load source image: %s" % src_path)
		quit(1)
		return
	canvas.convert(Image.FORMAT_RGBA8)

	if max_w > 0 and max_h > 0 and (canvas.get_width() > max_w or canvas.get_height() > max_h):
		canvas.resize(max_w, max_h, Image.INTERPOLATE_LANCZOS)

	var badge := Image.load_from_file(badge_path)
	if badge == null or badge.is_empty():
		push_error("compose_steam_artwork: failed to load badge image: %s" % badge_path)
		quit(1)
		return
	badge.convert(Image.FORMAT_RGBA8)

	var w := canvas.get_width()
	var h := canvas.get_height()
	var d := clampi(int(round(minf(float(w), float(h)) * frac)), 24, 192)
	var r := float(d) * 0.5
	var m := clampi(margin, 2, mini(w, h) / 4)

	var cx := float(m) + r
	var cy := float(h - m) - r
	match corner:
		"tl":
			cx = float(m) + r
			cy = float(m) + r
		"tr":
			cx = float(w - m) - r
			cy = float(m) + r
		"br":
			cx = float(w - m) - r
			cy = float(h - m) - r
		_:
			cx = float(m) + r
			cy = float(h - m) - r

	var border_w := clampf(float(d) * 0.048, 1.5, 4.5)
	var shadow_blur := clampf(float(d) * 0.08, 2.0, 9.0)
	var shadow_dy := clampf(float(d) * 0.04, 1.0, 4.0)
	var pad := int(ceil(r + shadow_blur + shadow_dy + 3.0))

	var x0 := maxi(0, int(floor(cx)) - pad)
	var x1 := mini(w - 1, int(ceil(cx)) + pad)
	var y0 := maxi(0, int(floor(cy)) - pad)
	var y1 := mini(h - 1, int(ceil(cy)) + pad)

	var fill_col := Color(0.035, 0.075, 0.13, 0.84)
	var ring_col := Color(0.32, 0.62, 0.86, 0.92)
	var sh_col := Color(0.0, 0.0, 0.0, 0.48)

	for y in range(y0, y1 + 1):
		for x in range(x0, x1 + 1):
			var px := float(x) + 0.5
			var py := float(y) + 0.5
			var dist := Vector2(px - cx, py - cy).length()
			var sh_dist := Vector2(px - cx, py - (cy + shadow_dy)).length()
			if dist > r - 0.5 and sh_dist < r + shadow_blur:
				var st := clampf(1.0 - (sh_dist - r) / shadow_blur, 0.0, 1.0)
				_blend_pixel(canvas, x, y, Color(sh_col.r, sh_col.g, sh_col.b, sh_col.a * st * st))
			var outer_a := clampf((r + 0.75) - dist, 0.0, 1.0)
			if outer_a <= 0.0:
				continue
			var ring_t := clampf(dist - (r - border_w), 0.0, 1.0)
			var col := fill_col.lerp(ring_col, ring_t)
			col.a *= outer_a
			_blend_pixel(canvas, x, y, col)

	var logo_sz := maxi(16, int(round(float(d) * 0.76)))
	var scaled_badge := badge.duplicate() as Image
	scaled_badge.resize(logo_sz, logo_sz, Image.INTERPOLATE_LANCZOS)
	var dst_x := int(round(cx - float(logo_sz) * 0.5))
	var dst_y := int(round(cy - float(logo_sz) * 0.5))
	canvas.blend_rect(scaled_badge, Rect2i(0, 0, logo_sz, logo_sz), Vector2i(dst_x, dst_y))

	DirAccess.make_dir_recursive_absolute(out_path.get_base_dir())
	var err := canvas.save_png(out_path)
	if err != OK:
		push_error("compose_steam_artwork: failed to save PNG (%d): %s" % [err, out_path])
		quit(1)
		return
	quit(0)

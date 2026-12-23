class_name Ui320
extends Control
## The original's 2D layer (swrSprite + swrText): sprites and bitmap text in a 320x240 design
## space, stretched to this control like the original (x and y scaled separately).
## Immediate mode: menus queue sprites and texts every frame; the next draw shows them and
## clears the queues. Sprites draw in slot order (the original walks its sprite array), then
## the texts in the order they were queued (at most 128, swrText_CreateTextEntry1).

const W := 320.0
const H := 240.0
const MAX_TEXTS := 128
const SUPPORTED_LANGS := ["en", "de", "fr", "es", "it"]

# sprite flags (swrSprite.flags)
const MIRROR_X := 0x4
const MIRROR_Y := 0x8
const ROTATE := 0x100
const CENTRED := 0x1000
const HALF := 0x10000           # 640x480 art: Draw1 flag 0x40 doubles the viewport, so half size
const FIT_COVER := 0x20000      # static backgrounds: preserve ratio and crop to the viewport

static var use_hd_ui := true
static var _fonts := {}         # fonts.json
static var _font_tex: Array[Texture2D] = []
static var _font_scale: Array[Vector2] = []
static var _texts := {}         # texts.json
static var _localized_texts := {}
static var _own_texts := {}
static var _raw_keys := {}      # English values -> original key, for data tables that kept plain labels
static var _raw_bodies := {}
static var _language := "en"
static var _slots := {}         # sprite slot -> texture index
static var _slot_default := {}  # the same as loaded, for slots a menu points back
static var _sprite_tex := {}
static var _upscale: ShaderMaterial      # shared by every layer: sharp edges at any window size

var fade_back := Color(0, 0, 0, 0)    # full-screen colour under the sprites (swrSprite_unk2)
var fade_front := Color(0, 0, 0, 0)   # full-screen colour over the sprites (swrSprite_unk1)
var letterbox := false                # black bars 0..16 and 155..240 (swrSprite_unk_visible)
var wide_layout := false              # race HUD anchors: left, centre and right groups
var wide_span_slots := PackedInt32Array([5,6]) # explicitly stretchable panels, per UI instance
var screen_space_slots := {}          # projected sprites already use the full viewport

var tga_slots := {}                   # slot -> picture in place of its sprite (front-end TGAs, race slots)
var _sprites := {}                    # slot -> [x, y, sx, sy, colour, flags, rotation]
var _queue: Array = []                # [x, y, colour, text]
var _rects: Array = []                # [Rect2, colour]
var _dots: Array = []                 # [x, y, colour, text], uncapped
var _lines: Array = []                # minimap paths, drawn before markers
var _paths: Array = []                # cached path segments submitted in one canvas command
var _map_dots: Array = []             # [PackedVector2Array, colour, dot_size, group_x]


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	if _upscale == null:
		_upscale = ShaderMaterial.new()
		_upscale.shader = load("res://shaders/ui_upscale.gdshader")
	material = _upscale
	_load_static()


static func has_hd_ui() -> bool:
	for dir: String in [DataPaths.path("hd/fonts"), DataPaths.path("hd/sprites"), DataPaths.path("hd/ui_images")]:
		if not DirAccess.dir_exists_absolute(dir):
			continue
		for f: String in DirAccess.get_files_at(dir):
			var ext := f.get_extension().to_lower()
			if ext in ["png", "tga"]:
				return true
	return false


static func reload_hd_ui() -> void:
	_sprite_tex.clear()
	if not _fonts.is_empty():
		_load_fonts()
	PcUi.reload_hd_ui()


static func _load_fonts() -> void:
	_font_tex.clear()
	_font_scale.clear()
	for f in _fonts.fonts.size():
		var hd_path := DataPaths.path("hd/fonts/font%d.png" % f)
		var is_hd := use_hd_ui and FileAccess.file_exists(hd_path)
		var tex := _png(hd_path if is_hd else DataPaths.path("fonts/font%d.png" % f), is_hd)
		_font_tex.append(tex)
		var pages := maxi(int(_fonts.fonts[f].get("pages", 1)), 1)
		_font_scale.append(Vector2(tex.get_width() / 64.0, tex.get_height() / (128.0 * float(pages)))
				if tex else Vector2.ONE)


static func _load_static() -> void:
	if not _fonts.is_empty():
		return
	_fonts = JSON.parse_string(FileAccess.get_file_as_string(DataPaths.path("fonts/fonts.json")))
	_load_fonts()
	_load_texts()
	var slots = JSON.parse_string(FileAccess.get_file_as_string(DataPaths.path("sprite_slots.json")))
	for k: String in slots:
		_slots[int(k)] = int(slots[k].tex) if slots[k].tex != null else -1
	_slot_default = _slots.duplicate()


const PORT_TEXTS_EN := {
	"T683": "~f4~sMaster",
}


static func _load_texts() -> void:
	var tp := DataPaths.path("texts.json")
	if not _texts.is_empty() or not FileAccess.file_exists(tp):
		return
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(tp))
	if not data is Dictionary:
		return
	_texts = data
	for pk: String in PORT_TEXTS_EN:
		if not _texts.has(pk):
			_texts[pk] = PORT_TEXTS_EN[pk]
	for key: String in _texts:
		var value: String = _texts[key]
		_raw_keys[value] = key
		_raw_bodies[_without_prefix(value)] = key


static func _png(path: String, mipmaps := false) -> Texture2D:
	var img := Image.new()
	img.load_png_from_buffer(FileAccess.get_file_as_bytes(path))
	if mipmaps:
		img.fix_alpha_edges()
		img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


static func _png_size(path: String) -> Vector2:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() < 24:
		return Vector2.ZERO
	var b := f.get_buffer(24)
	if b[0] != 0x89 or b[1] != 0x50 or b[2] != 0x4E or b[3] != 0x47:
		return Vector2.ZERO
	var w := (int(b[16]) << 24) | (int(b[17]) << 16) | (int(b[18]) << 8) | int(b[19])
	var h := (int(b[20]) << 24) | (int(b[21]) << 16) | (int(b[22]) << 8) | int(b[23])
	return Vector2(w, h)


static func logical_size(tex: Texture2D) -> Vector2:
	return tex.get_meta("logical_size", tex.get_size()) if tex else Vector2.ZERO


## Screen text n (SCREENTEXT_n) or PC text (key "M<n>"), with its format codes.
static func t(n: Variant) -> String:
	_load_static()
	var key: String = n if n is String else "T%d" % n
	return _localized_texts.get(key,_texts.get(key,""))


static func available_languages() -> PackedStringArray:
	var languages := PackedStringArray(["en"])
	for lang: String in ["de", "fr", "es", "it"]:
		if FileAccess.file_exists("res://locales/%s.json" % lang) \
				or FileAccess.file_exists(DataPaths.path("locales/%s/texts.json" % lang)):
			languages.append(lang)
	return languages


static func set_language(language: String) -> bool:
	_load_texts()
	if not available_languages().has(language):
		return false
	_localized_texts = {}
	_own_texts = {}
	if language != "en":
		var builtin_path := "res://locales/%s.json" % language
		if FileAccess.file_exists(builtin_path):
			var bdata: Variant = JSON.parse_string(FileAccess.get_file_as_string(builtin_path))
			if bdata is Dictionary:
				var btexts: Variant = bdata.get("texts")
				if btexts is Dictionary:
					_localized_texts.merge(btexts, true)
				var bown: Variant = bdata.get("_own")
				if bown is Dictionary:
					_own_texts.merge(bown, true)
		var legacy_path := DataPaths.path("texts_%s.json" % language)
		if FileAccess.file_exists(legacy_path):
			var ldata: Variant = JSON.parse_string(FileAccess.get_file_as_string(legacy_path))
			if ldata is Dictionary:
				_localized_texts.merge(ldata, true)
		var custom_path := DataPaths.path("locales/%s/texts.json" % language)
		if FileAccess.file_exists(custom_path):
			var cdata: Variant = JSON.parse_string(FileAccess.get_file_as_string(custom_path))
			if cdata is Dictionary:
				_localized_texts.merge(cdata, true)
		if _localized_texts.is_empty():
			return false
	_language = language
	return true


## Port-owned labels, as opposed to text imported from the original.
static func own(english: String, german := "") -> String:
	if _language == "en":
		return english
	if _language == "de" and not german.is_empty():
		return german
	if _own_texts.has(english):
		return str(_own_texts[english])
	return english


static func _without_prefix(value: String) -> String:
	var i := 0
	while i+1 < value.length() and value[i] == "~" and value[i+1] != "~":
		i += 3 if value[i+1] == "f" and i+2 < value.length() else 2
	return value.substr(i)


## Upgrade/pod tables and some PC widgets store the English value rather than its key.
## Resolve those exact labels too; retain the caller's alignment/font prefix.
static func translate_raw(value: String) -> String:
	if _localized_texts.is_empty():
		return value
	if _raw_keys.has(value):
		return str(_localized_texts.get(_raw_keys[value],value))
	var body := _without_prefix(value)
	if _raw_bodies.has(body):
		var key: String = _raw_bodies[body]
		if _localized_texts.has(key):
			return value.substr(0,value.length()-body.length())+_without_prefix(str(_localized_texts[key]))
	return value


static func sprite_texture(slot: int) -> Texture2D:
	_load_static()
	return texture(_slots.get(slot, slot))


## Sprite texture `tex` itself, past the slot table.
static func texture(tex: int) -> Texture2D:
	if not _sprite_tex.has(tex):
		var hd_path := DataPaths.path("hd/sprites/%03d.png" % tex)
		var stock_path := DataPaths.path("sprites/%03d.png" % tex)
		if use_hd_ui and FileAccess.file_exists(hd_path):
			var t := _png(hd_path, true)
			if FileAccess.file_exists(stock_path):
				var sz := _png_size(stock_path)
				if sz != Vector2.ZERO:
					t.set_meta("logical_size", sz)
			_sprite_tex[tex] = t
		else:
			_sprite_tex[tex] = _png(stock_path) if FileAccess.file_exists(stock_path) else null
	return _sprite_tex[tex]


## Points a sprite slot at another texture (the menus' InitTrackSprites / planet slots).
static func set_slot(slot: int, tex: int) -> void:
	_load_static()
	_slots[slot] = tex


## Points slots `from`..`to` back at their loaded textures (a menu reloading its sprites).
static func reset_slots(from: int, to: int) -> void:
	_load_static()
	for s in range(from, to + 1):
		if _slot_default.has(s):
			_slots[s] = _slot_default[s]


## The front end's TGA pictures in their slots (0x45879f: GetTextureFromTGA, then NewSprite).
func use_tgas() -> void:
	var path := DataPaths.path("sprite_tga.json")
	if not tga_slots.is_empty() or not FileAccess.file_exists(path):
		return
	var m = JSON.parse_string(FileAccess.get_file_as_string(path))
	for k: String in m:
		var tex := PcUi.tga(m[k])
		if tex:
			tga_slots[int(k)] = tex


static func sprite_size(slot: int) -> Vector2:
	return logical_size(sprite_texture(slot))


## Shows sprite `slot` this frame at (x, y), scaled by (sx, sy) of its texture size.
func sprite(slot: int, x: float, y: float, sx := 1.0, sy := 1.0, colour := Color.WHITE,
		flags := 0, rotation_deg := 0.0) -> void:
	_sprites[slot] = [x, y, sx, sy, colour, flags, rotation_deg]


## Shows sprite `slot` swept from its top-left corner round the middle of its left edge,
## `fill` 0..1 of the way (the speed dial's boost and heat bars, 0x45fe70).
func wipe(slot: int, x: float, y: float, fill: float, colour := Color.WHITE) -> void:
	_sprites[slot] = [x, y, 1.0, 1.0, colour, 0, 0.0, clampf(fill, 0.0, 1.0)]


## Queues a text without the 128 cap (the minimap's dots), drawn before the other texts.
func dot(x: float, y: float, s: String, colour := Color.WHITE) -> void:
	_dots.append([x, y, colour, s])


## Queues a filled rectangle this frame, drawn after the sprites (stat bars, DrawStatBar).
func rect(x: float, y: float, w: float, h: float, colour: Color) -> void:
	_rects.append([Rect2(x, y, w, h), colour])


func line(a: Vector2, b: Vector2, colour: Color, width := 0.7) -> void:
	_lines.append([a, b, colour, width])


func path_segments(points: PackedVector2Array, colour: Color, group_x := 264.0) -> void:
	_paths.append([points, colour, group_x])


func map_dots(points: PackedVector2Array, colour: Color, dot_size := 1.25, group_x := 264.0) -> void:
	_map_dots.append([points, colour, dot_size, group_x])


## Queues a text entry (swrText_CreateTextEntry1); colour 255-based like the original.
func text(x: float, y: float, s: String, colour := Color.WHITE) -> void:
	if _queue.size() < MAX_TEXTS and s != "":
		_queue.append([x, y, colour, _normalise_font_prefix(s)])


## Translated strings already carry formatting. A caller may prepend alignment or shadow
## before their font code; the renderer expects that code first, before any visible glyph.
static func _normalise_font_prefix(s: String) -> String:
	var font := ""
	var prefix := ""
	var i := 0
	while i + 1 < s.length() and s[i] == "~":
		var code := s[i + 1]
		if code == "n" or code == "t":
			break
		if (code == "f" or code == "F") and i + 2 < s.length() and s[i + 2] >= "0" and s[i + 2] <= "9":
			font = s.substr(i, 3)
			i += 3
		else:
			prefix += s.substr(i, 2)
			i += 2
	return font + prefix + s.substr(i)


## Width of s up to its end or ~n, in font units (swrText_GetStringWidth).
static func string_width(s: String, font: Dictionary, from := 0) -> int:
	var w := 0
	var i := from
	while i < s.length():
		var c := s.unicode_at(i)
		if c == 0x7e:
			i += 1
			if i >= s.length() or s.unicode_at(i) == 0x6e:
				break
			var code := s[i]
			if (code == "f" or code == "F") and i + 1 < s.length():
				i += 2
				continue
			if code != "t":
				i += 1
				continue
			c = 0x7e
		var g = _glyph(font, c)
		if g:
			w += g[1]
		i += 1
	return w


## Average glyph height of s up to its end or ~n (swrText_GetStringHeight 0x42df70).
static func string_height(s: String, font: Dictionary) -> int:
	var total := 0
	var count := 0
	var i := 0
	while i < s.length():
		var c := s.unicode_at(i)
		if c == 0x7e:
			i += 1
			if i >= s.length() or s.unicode_at(i) == 0x6e:
				break
			var code := s[i]
			if (code == "f" or code == "F") and i + 1 < s.length():
				i += 2
				continue
			if code != "t":
				i += 1
				continue
			c = 0x7e
		var g = _glyph(font, c)
		if g:
			total += int(g[7])
			count += 1
		i += 1
	return total / count if count else 0


# The glyph that carries the advance of c (ext chars: the base char, or the accent alone).
static func _glyph(font: Dictionary, c: int):
	c = _fold(font, c)
	if c > 0x96 and font.has("ext"):
		var e = _fonts.ext_map.get(str(c))
		if e != null:
			var pair: Array = _fonts.ext_pairs[str(int(e))]
			if int(pair[1]) == 0xff:
				return font.ext[int(pair[0])]
			c = int(pair[1])
	if c < int(font.first) or c > int(font.last):
		return null
	return font.glyphs[str(c)]


static func _fold(font: Dictionary, c: int) -> int:
	if c == 0x5f:
		return 0x20
	if c >= 0x61 and c <= 0x7a and int(font.last) < 0x61:
		return c - 0x20
	return c


func _process(_dt: float) -> void:
	queue_redraw()


## Widescreen: the 320x240 screen scales by height alone and sits in the middle; fades and the
## letterbox bars still cover the whole window.
var _off := Vector2.ZERO
var clip_43 := false   # sprites end at the 4:3 edge (menus); off by default for the rest


func logical_width() -> float:
	return maxf(W, size.x * H / maxf(size.y, 1.0)) if wide_layout else W


func anchor_x(x: float) -> float:
	if not wide_layout: return x
	var extra := logical_width() - W
	return x + (extra if x >= 208.0 else extra * 0.5 if x > 112.0 else 0.0)


## The mouse in 320x240 screen space (same centring as _draw).
func to_ui_pos(local_pos: Vector2) -> Vector2:
	var k := size.y / H if size.y > 0.0 else 1.0
	var offset := 0.0 if wide_layout else roundf((size.x - W * k) * 0.5)
	return (local_pos - Vector2(offset, 0.0)) / k


func mouse_pos() -> Vector2:
	return to_ui_pos(get_local_mouse_position())


func _draw() -> void:
	var k := Vector2.ONE * (size.y / H)
	_off = Vector2.ZERO if wide_layout else Vector2(roundf((size.x - W * k.x) * 0.5), 0.0)
	if fade_back.a > 0.0:
		draw_rect(Rect2(Vector2.ZERO, size), fade_back)
	draw_set_transform(_off)
	var slots := _sprites.keys()
	slots.sort()
	for slot: int in slots:
		_draw_sprite(slot, _sprites[slot], k)
	for r: Array in _rects:
		var area: Rect2 = r[0]
		var end_x := anchor_x(area.end.x)
		area.position.x = anchor_x(area.position.x)
		area.size.x = end_x - area.position.x
		draw_rect(Rect2(area.position * k, area.size * k), r[1])
	for e: Array in _lines:
		var a: Vector2 = e[0]
		var b: Vector2 = e[1]
		a.x = anchor_x(a.x)
		b.x = anchor_x(b.x)
		draw_line(a * k, b * k, e[2], e[3] * k.x, true)
	for e: Array in _paths:
		var shift := anchor_x(e[2]) - float(e[2])
		draw_set_transform(_off + Vector2(shift * k.x, 0.0), 0.0, k)
		draw_multiline(e[0], e[1], 0.7, true)
	draw_set_transform(_off)
	for e: Array in _map_dots:
		var shift := anchor_x(e[3]) - float(e[3])
		var col: Color = e[1]
		var sz := float(e[2]) * k.x
		var half := sz * 0.5
		for pt: Vector2 in e[0]:
			draw_rect(Rect2(Vector2((pt.x + shift) * k.x - half, pt.y * k.y - half), Vector2(sz, sz)), col)
	for e: Array in _dots:
		_draw_text(e[0], e[1], e[2], e[3], k)
	for e: Array in _queue:
		_draw_text(e[0], e[1], e[2], e[3], k)
	draw_set_transform(Vector2.ZERO)
	if letterbox:
		draw_rect(Rect2(0, 0, size.x, 16.0 * k.y), Color.BLACK)
		draw_rect(Rect2(0, 155.0 * k.y, size.x, size.y), Color.BLACK)
	if fade_front.a > 0.0:
		draw_rect(Rect2(Vector2.ZERO, size), fade_front)
	_sprites.clear()
	_queue.clear()
	_rects.clear()
	_dots.clear()
	_lines.clear()
	_paths.clear()
	_map_dots.clear()


func _draw_sprite(slot: int, s: Array, k: Vector2) -> void:
	var tex: Texture2D = tga_slots[slot] if tga_slots.has(slot) else sprite_texture(slot)
	if tex == null:
		return
	var flags: int = s[5]
	if flags & FIT_COVER:
		var crop := cover_rect(tex.get_size(), size)
		draw_set_transform(Vector2.ZERO)
		draw_texture_rect_region(tex, Rect2(Vector2.ZERO, size), crop, s[4])
		draw_set_transform(_off)
		return
	var sz := logical_size(tex) * Vector2(s[2], s[3])
	if flags & HALF:
		sz *= 0.5
	var pos := Vector2(s[0], s[1])
	if flags & HALF:
		pos *= 0.5   # the doubled viewport takes 640x480 positions too
	if not screen_space_slots.has(slot):
		# Only explicitly registered HUD panels span groups; other art keeps its proportions.
		if wide_layout and slot in wide_span_slots:
			var left := pos.x - sz.x * 0.5 if flags & CENTRED else pos.x
			sz.x = anchor_x(left + sz.x) - anchor_x(left)
		# Choose the screen anchor from the declared position, before centring/scaling.
		# A shrinking countdown glyph's left edge must not switch HUD anchor groups.
		pos.x = anchor_x(pos.x)
	if flags & CENTRED:
		pos -= sz * 0.5
	if s.size() > 7 and s[7] < 1.0:
		_draw_wipe(tex, pos, sz, s[7], s[4], k)
		return
	var src := Rect2(Vector2.ZERO, tex.get_size())
	# a negative source size alone flips; Godot keeps the position, so it stays at 0
	if flags & MIRROR_X:
		src.size.x = -src.size.x
	if flags & MIRROR_Y:
		src.size.y = -src.size.y
	if flags & ROTATE and s[6] != 0.0:
		var pivot := Vector2(s[0], s[1]) * k
		if not screen_space_slots.has(slot): pivot.x = anchor_x(s[0]) * k.x
		draw_set_transform(_off + pivot, deg_to_rad(s[6]), Vector2.ONE)
		draw_texture_rect_region(tex, Rect2(pos * k - pivot, sz * k), src, s[4])
		draw_set_transform(_off)
	else:
		var dst := Rect2(pos * k, sz * k)
		if clip_43 and dst.size.x > 0.0:
			# the original's screen ends at the 4:3 edge: fly-ins stay out of the side bars
			var t0 := clampf(-dst.position.x / dst.size.x, 0.0, 1.0)
			var t1 := clampf((W * k.x - dst.position.x) / dst.size.x, 0.0, 1.0)
			if t1 <= t0:
				return
			if t0 > 0.0 or t1 < 1.0:
				var w := absf(src.size.x)
				src.position.x = (1.0 - t1) * w if src.size.x < 0.0 else t0 * w
				src.size.x *= t1 - t0
				dst = Rect2(dst.position.x + t0 * dst.size.x, dst.position.y, (t1 - t0) * dst.size.x, dst.size.y)
		draw_texture_rect_region(tex, dst, src, s[4])


static func cover_rect(texture_size: Vector2, viewport_size: Vector2) -> Rect2:
	var scale_factor := maxf(viewport_size.x / maxf(texture_size.x, 1.0), viewport_size.y / maxf(texture_size.y, 1.0))
	var visible := viewport_size / maxf(scale_factor, 0.0001)
	return Rect2((texture_size - visible) * 0.5, visible)


# A fan in UV space from (0, 0.5): (0, 1), the corners passed, then the moving point, so the
# arc fills from its bottom end up.
func _draw_wipe(tex: Texture2D, pos: Vector2, sz: Vector2, p: float, colour: Color, k: Vector2) -> void:
	if p <= 0.001:
		return
	var uv := PackedVector2Array([Vector2(0, 0.5), Vector2(0, 1)])
	if p > 0.25:
		uv.append(Vector2(1, 1))
	if p > 0.75:
		uv.append(Vector2(1, 0))
	if p < 0.25:
		uv.append(Vector2(4.0 * p, 1))
	elif p < 0.75:
		uv.append(Vector2(1, 1.5 - 2.0 * p))
	else:
		uv.append(Vector2(4.0 - 4.0 * p, 0))
	var pts := PackedVector2Array()
	for u in uv:
		pts.append((pos + u * sz) * k)
	draw_polygon(pts, PackedColorArray([colour]), uv, tex)


# swrText_RenderString + swrText_DrawString.
func _draw_text(x: float, y: float, colour: Color, s: String, k: Vector2) -> void:
	var slot := 0
	var half := false
	var i := 0
	if s.length() >= 3 and s.unicode_at(0) == 0x7e and (s[1] == "f" or s[1] == "F"):
		slot = s.unicode_at(2) - 0x30
		half = s[1] == "F"
		i = 3
	var fi: int = _fonts.slots[clampi(slot, 0, _fonts.slots.size() - 1)]
	var font: Dictionary = _fonts.fonts[fi]
	var tex := _font_tex[fi]
	var fscale: Vector2 = _font_scale[fi] if fi < _font_scale.size() else Vector2.ONE
	if half:
		k *= 0.5     # swrText_halfScale: the whole entry lands in 640x480 space
	x = anchor_x(x * 0.5) * 2.0 if half else anchor_x(x)
	var start_x := x
	var pen := Vector2(x, y)
	var col := colour
	var shadow := false
	var outline := false
	var outline4 := false
	while i < s.length():
		var c := s.unicode_at(i)
		i += 1
		if c == 0x7e and i < s.length():
			var code := s[i]
			i += 1
			match code:
				"c":
					pen.x = start_x - string_width(s, font, i) / 2
					continue
				"r":
					pen.x = start_x - string_width(s, font, i)
					continue
				"n":
					pen.x = start_x
					pen.y += int(font.line)
					continue
				"s":
					shadow = not shadow
					continue
				"o":
					outline = not outline
					continue
				"k":
					outline4 = not outline4
					continue
				"p":
					shadow = false
					outline = false
					outline4 = false
					continue
				"~", "b":
					continue
				"t":
					c = 0x7e
				_:
					if code >= "0" and code <= "9":
						var rgb: Array = _fonts.colours[code.unicode_at(0) - 0x30]
						col = Color8(rgb[0], rgb[1], rgb[2], int(colour.a * 255.0))
						continue
					c = code.unicode_at(0)
		c = _fold(font, c)
		var base := c
		if c > 0x96 and font.has("ext"):
			var e = _fonts.ext_map.get(str(c))
			if e != null:
				var pair: Array = _fonts.ext_pairs[str(int(e))]
				var accent: Array = font.ext[int(pair[0])]
				_glyph_quad(tex, accent, pen, col, shadow, outline, outline4, k, fscale)
				base = int(pair[1])
				if base == 0xff:
					pen.x += accent[1]
					continue
		if base < int(font.first) or base > int(font.last):
			continue
		var g: Array = font.glyphs[str(base)]
		_glyph_quad(tex, g, pen, col, shadow, outline, outline4, k, fscale)
		pen.x += g[1]


const _N8 := [Vector2(-1, -1), Vector2(0, -1), Vector2(1, -1), Vector2(-1, 0), Vector2(1, 0),
		Vector2(-1, 1), Vector2(0, 1), Vector2(1, 1)]
const _N4 := [Vector2(0, -1), Vector2(-1, 0), Vector2(1, 0), Vector2(0, 1)]


func _glyph_quad(tex: Texture2D, g: Array, pen: Vector2, col: Color, shadow: bool, outline: bool,
		outline4: bool, k: Vector2, fscale := Vector2.ONE) -> void:
	if int(g[4]) < 0:
		return
	var page := int(g[0]) & 0xff
	var src := Rect2(float(g[4]) * fscale.x, float(page * 128 + int(g[5])) * fscale.y,
			float(g[6]) * fscale.x, float(g[7]) * fscale.y)
	var dst_sz := Vector2(g[6], g[7]) * k
	var pos := Vector2(pen.x - g[3], pen.y - g[2])
	var black := Color(0, 0, 0, col.a)
	if shadow:
		draw_texture_rect_region(tex, Rect2((pos + Vector2.ONE) * k, dst_sz), src, black)
	if outline:
		for d: Vector2 in _N8:
			draw_texture_rect_region(tex, Rect2((pos + d) * k, dst_sz), src, black)
	if outline4:
		for d: Vector2 in _N4:
			draw_texture_rect_region(tex, Rect2((pos + d) * k, dst_sz), src, black)
	draw_texture_rect_region(tex, Rect2(pos * k, dst_sz), src, col)

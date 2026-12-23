class_name PcUi
extends Ui320
## The PC version's 640x480 window menus (swrUI): pages from data/ui_pc.json drawn with the
## original TGA widgets from data/ui_images. A page stack (swrUI_PushMenuPage / PopMenuPage),
## keyboard and mouse focus, lists, a text entry, the slide-in page transition, confirm dialogs
## (swrUI_ShowConfirmDialog) and timed messages (swrText_ShowTimedMessage).
## The owner reacts to `ui_event(page, id, kind)`; kind is "press", "select", "enter", "dialog",
## or "left"/"right" on a spin id. `opened(page)` fires after every push or pop so the owner can
## set the page up again.

signal ui_event(page: int, id: int, kind: String)
signal sound(id: int)              # swrUI sounds: 0x58 focus, 0x54 activate
signal opened(page: int)

const PW := 640.0
const PH := 480.0
const STAGGER := 0.25         # page transition mode 1: delay per element (StepPageTransition)

# element flags (swrUI_unk.flags)
const F_NOFOCUS := 0x4
const F_VISIBLE := 0x40
const F_DISABLED := 0x100
const F_CENTRE_X := 0x10000
const F_CENTRE_Y := 0x20000
const F_CENTRE := 0x40000
const F_RIGHT := 0x80000
const F_INDENT5 := 0x100000
const F_INDENT1 := 0x200000
const F_BACK := 0x1000000     # the page's Esc button
# sprite flags
const S_MIRROR_X := 0x400000
const S_MIRROR_Y := 0x200000

const FOCUSABLE := [2, 5, 6, 10, 15]
const F_NUMBER := 0x1000000   # class 6: shows its value (the bit is F_BACK on buttons)
const F_CHECKED := 0x20000    # class 10
const SLIDER_STEP := 5        # +0x558, not read yet
const SLIDER_REPEAT := 0.1    # the click handler's repeat timer (41a750)
# button highlight flags (+0x4f0, swrUI_BuildHighlightSprites 418cb0)
const HL_SINGLE := 0xe00000          # one fixed sprite in both states
const HL_WIDE := 0x1010000           # caps 7d8/7de, 7d9, 7da; focused 7db, 7dc, 7dd
const HL_SMALL := 0x80000            # 7d4, 7d5; focused 7d6, 7d7
const HL_LARGE := 0x100000           # 7d0, 7d1; focused 7d2, 7d3
const LIST_PAD := Vector2i(20, 26)   # swrUI_SetSpriteSelectionBBox_Maybe 4197f0: list inset
const LIST_GAP := 5                  # list +0x524, set in swrUI_NewList

static var _root := {}
static var _tga_paths := {}   # lower-case name -> path
static var _hd_tga_paths := {} # lower-case name -> hd override path
static var _tga := {}

var stack: Array[int] = []
var focus := -1
var off_ids := {}              # id -> true (cleared per page push)
var on_ids := {}               # id -> true: shown although built without swrUI_VISIBLE (0x40)
var texts := {}               # id -> text override
var lists := {}               # id -> {items: PackedStringArray, sel: int, top: int}
var entry := ""               # the page's text entry (class 9)
var entry_max := 24
var entry_on := true          # typing allowed (swrUI_RunCallbacks2 enables the entry)
var dialog := {}              # {msg, buttons, sel, tag}
var page_node := {}

var _nodes := {}              # id -> element of the current page
var _order: Array = []        # focusable ids in tree order
var _offset := {}             # top-level child index -> Vector2 transition offset (ids repeat)
var _delay := {}              # top-level child index -> seconds before it moves
var _msg := ""
var _msg_t := 0.0
var _blink := 0.0
var _mouse := Vector2(-1, -1)
var _hl := {}                 # id -> focused button sprites
var spin_ids := {}            # id -> true: left/right emit "left"/"right" instead of moving focus
var dropdown_ids := {}        # explicit select rows, with an arrow and an opaque popup
var values := {}              # id -> text in the joystick list's value column
var cells := {}               # id -> text centred in the element's own rect, on its top line
var off_match: Array = []     # [id, class, rect x0 or -1]: hides elements sharing an id with others
var sliders := {}             # id -> 0..100: class 6 value (+0x54c)
var checked := {}             # id -> bool: class 10 state (element flag 0x20000), flipped on press
var box_off := {}             # id -> true: class 10 row drawn without its box
var popup := {}               # {id, items, sel}: a dropdown under its row, "pick" sends the choice
var custom_draw: Callable = Callable()   # optional overlay drawn on top of page nodes (under popups)
var _drag := -1               # slider held by the mouse
var _list_drag := -1          # class-6 vertical list scrollbar held by the mouse
var _list_drag_offset := 0.0
var _hold := 0.0              # slider key repeat
var input_off := false        # the owner reads raw input (key capture)
var keys_off := false         # mouse only: the owner keeps the keys (hangar pages 0x81..0x88)
var _block_frames := 0        # blocks accidental hover/key bleed after cinematics


func block_input_frames(frames := 2) -> void:
	_block_frames = maxi(_block_frames, frames)
	focus = -1


func _init() -> void:
	super._init()
	mouse_filter = Control.MOUSE_FILTER_PASS
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	if _root.is_empty():
		_root = JSON.parse_string(FileAccess.get_file_as_string(DataPaths.path("ui_pc.json")))
		_wrap16(_root)
		var ui_img_dir := DataPaths.path("ui_images")
		for f in DirAccess.get_files_at(ui_img_dir):
			if f.get_extension().to_lower() == "tga":
				_tga_paths[f.get_basename().to_lower()] = ui_img_dir.path_join(f)
		_scan_hd_tgas()


static func _scan_hd_tgas() -> void:
	_hd_tga_paths.clear()
	var dir := DataPaths.path("hd/ui_images")
	if not DirAccess.dir_exists_absolute(dir):
		return
	for f in DirAccess.get_files_at(dir):
		var ext := f.get_extension().to_lower()
		if ext == "png" or ext == "tga":
			var key := f.get_basename().to_lower()
			# Prefer PNG over TGA if both exist in hd/ui_images.
			if not _hd_tga_paths.has(key) or ext == "png":
				_hd_tga_paths[key] = dir + "/" + f


static func reload_hd_ui() -> void:
	_tga.clear()
	_scan_hd_tgas()


static func _tga_size(path: String) -> Vector2:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() < 18:
		return Vector2.ZERO
	var b := f.get_buffer(18)
	var w := int(b[12]) | (int(b[13]) << 8)
	var h := int(b[14]) | (int(b[15]) << 8)
	return Vector2(w, h)


static func tga(name: String) -> Texture2D:
	name = name.to_lower()
	if not _tga.has(name):
		var tex: Texture2D = null
		if Ui320.use_hd_ui and _hd_tga_paths.has(name):
			var p: String = _hd_tga_paths[name]
			var img := Image.new()
			var ok := img.load_png_from_buffer(FileAccess.get_file_as_bytes(p)) if p.get_extension().to_lower() == "png" \
					else img.load_tga_from_buffer(FileAccess.get_file_as_bytes(p))
			if ok == OK:
				img.fix_alpha_edges()
				img.generate_mipmaps()
				tex = ImageTexture.create_from_image(img)
				if _tga_paths.has(name):
					var sz := _tga_size(_tga_paths[name])
					if sz != Vector2.ZERO:
						tex.set_meta("logical_size", sz)
		if tex == null and _tga_paths.has(name):
			var img := Image.new()
			if img.load_tga_from_buffer(FileAccess.get_file_as_bytes(_tga_paths[name])) == OK:
				tex = ImageTexture.create_from_image(img)
		_tga[name] = tex
	return _tga[name]


## The dump keeps 32-bit coordinates the game only reads as 16 bits (the class-10 boxes' y).
static func _wrap16(n: Dictionary) -> void:
	for a: Array in [n.get("rect", [])] + n.get("sprites", []).map(func(s: Dictionary) -> Array: return s.rect):
		for i in a.size():
			if a[i] > 32767 or a[i] < -32768:
				a[i] = ((int(a[i]) + 32768) & 0xffff) - 32768
	for c: Dictionary in n.get("children", []):
		_wrap16(c)


static func find_page(id: int) -> Dictionary:
	for p: Dictionary in _root.children:
		if int(p.id) == id:
			return p
	return {}


func page() -> int:
	return stack[-1] if not stack.is_empty() else -1


func push_page(id: int) -> void:
	stack.append(id)
	_open(id)


func pop_page() -> void:
	if not stack.is_empty():
		stack.pop_back()
	if not stack.is_empty():
		_open(stack[-1])


func clear() -> void:
	stack.clear()
	page_node = {}
	_nodes.clear()
	_offset.clear()
	dialog = {}


func _open(id: int) -> void:
	page_node = find_page(id).duplicate(true)
	_nodes.clear()
	_order.clear()
	off_ids.clear()
	on_ids.clear()
	texts.clear()
	entry = ""
	dialog = {}
	_index(page_node)
	focus = -1   # nothing focused until a nav key or the mouse (swrUI_FocusFirstOnNav 41b420)
	_hl.clear()
	# the original slides only when the caller asks (third argument at 4158f5); its menus don't
	_offset.clear()
	_delay.clear()
	spin_ids.clear()
	dropdown_ids.clear()
	values.clear()
	cells.clear()
	off_match.clear()
	sliders.clear()
	checked.clear()
	box_off.clear()
	popup = {}
	custom_draw = Callable()
	_drag = -1
	input_off = false
	keys_off = false
	opened.emit(id)


## swrUI_ReparentElement: shows another page's elements on the current one (the hangar pages
## borrow the BACK and OK buttons of page 200017, 0x419180..). The shared tree stays untouched.
func attach(id: int) -> void:
	page_node = page_node.duplicate()
	page_node.children = page_node.get("children", []) + find_page(id).get("children", [])
	_nodes.clear()
	_order.clear()
	_index(page_node)


## Adds a copy of an element dy pixels lower (and optionally dx right) under a new id.
func clone(src: int, id: int, dy: int, dx := 0) -> void:
	var c := _shifted(node(src), dy, dx)
	c.id = id
	page_node = page_node.duplicate()
	page_node.children = page_node.get("children", []) + [c]
	_nodes.clear()
	_order.clear()
	_index(page_node)


static func _shifted(n: Dictionary, dy: int, dx := 0) -> Dictionary:
	var c := n.duplicate(true)
	c.rect[0] += dx
	c.rect[1] += dy
	c.rect[2] += dx
	c.rect[3] += dy
	for s: Dictionary in c.get("sprites", []):
		s.rect[0] += dx
		s.rect[1] += dy
		s.rect[2] += dx
		s.rect[3] += dy
	c.children = c.get("children", []).map(func(k: Dictionary) -> Dictionary: return _shifted(k, dy, dx))
	return c


func open_popup(id: int, items: PackedStringArray, sel: int) -> void:
	popup = {id = id, items = items, sel = clampi(sel, 0, items.size() - 1)}


## Makes elements of a non-focusable class (value cells) focusable, in the given order.
func add_focus(ids: Array) -> void:
	for id: int in ids:
		if not _order.has(id):
			_order.append(id)


func drop_focus(ids: Array) -> void:
	for id: int in ids:
		_order.erase(id)


func _index(n: Dictionary) -> void:
	for c: Dictionary in n.get("children", []):
		_nodes[int(c.id)] = c
		var fl := _flags(c)
		if int(c["class"]) & 0x7fffffff in FOCUSABLE and fl & F_NOFOCUS == 0:
			_order.append(int(c.id))
		_index(c)


static func _flags(n: Dictionary) -> int:
	return ("0x" + str(n.flags)).hex_to_int()


func node(id: int) -> Dictionary:
	return _nodes.get(id, {})


func visible_id(id: int) -> bool:
	return _nodes.has(id) and not off_ids.has(id) and (_flags(_nodes[id]) & F_VISIBLE != 0 or on_ids.has(id))


func set_list(id: int, items: PackedStringArray, sel := 0) -> void:
	# -1 is the original's empty list selection (no current player); 0 selects the first row.
	var index := -1 if items.is_empty() else clampi(sel, -1, items.size() - 1)
	lists[id] = {items = items, sel = index, top = 0}


func list_selected(id: int) -> String:
	var l: Dictionary = lists.get(id, {})
	if l.is_empty() or l.items.is_empty() or int(l.sel) < 0:
		return ""
	return l.items[l.sel]


## swrUI_ShowConfirmDialog 4145b0: title, message plus one to three buttons; answers with
## "dialog" events whose id is the chosen button index. swrUI_NewDialog 4146c0 sizes the box
## from a font-6 title (GetPaddedTextBBox 4176f0), the message as a list about eight times as
## wide as high (417740) and the button row (GetButtonRowBBox 4177b0), centred on the page.
## Without a title the game name stands in (the original passes its window class buffer).
func confirm(msg: String, buttons: PackedStringArray, tag := 0, title := "") -> void:
	if title == "":
		title = str(ProjectSettings.get_setting("application/config/name", ""))
	var f6 := _font(6)
	var f0 := _font(0)
	var tw := string_width(title, f6) + 20
	var th := string_height(title, f6) + 30
	var s := floori(sqrt((string_height(msg, f0) + 5) * string_width(msg, f0) / 8.0))
	var mw := 8 * s + 0x3c
	var mh := s + 0x50
	var n := buttons.size()
	var bw := 150
	var maxh := 0
	for b in buttons:
		bw = maxi(bw, 3 * string_width(b, f0))
		maxh = maxi(maxh, string_height(b, f0))
	var rw := (bw * n if n <= 2 else 2 * bw) + 20 * n
	var rh := (maxh + 20) * (2 if n > 2 else 1)
	var w := maxi(maxi(tw, mw), rw)
	var h := th + mh + 2 * rh
	var x := (640 - w) >> 1
	var y := (480 - h) >> 1
	var ml := x + ((w - mw) >> 1)
	var mt := y + th - 1
	var rl := x + ((w - rw) >> 1) + 10
	var rt := mt + mh - 1 + 10
	var rects: Array[Rect2] = []
	for i in n:
		var bh := 3 * string_height(buttons[i], f0)
		var col := i if n <= 2 else (0 if i < 2 else 1)
		var row := 0 if n <= 2 or i == 0 else 1
		rects.append(Rect2(rl + col * (bw + 20), rt + row * (bh + 10), bw, bh))
	dialog = {msg = msg, buttons = buttons, sel = 0, tag = tag, title = title, box = Rect2(x, y, w, h),
			title_at = Vector2(x + ((w - tw) >> 1) + 10, y + 10), list = Rect2(ml, mt, mw, mh),
			lines = _wrap(msg, mw - 2 * LIST_PAD.x, 0), rects = rects}


## swrText_ShowTimedMessage.
func timed_message(s: String, seconds := 2.0) -> void:
	_msg = s
	_msg_t = seconds


# --- transition (StartPageTransition 4156a0 / StepPageTransition 416930) ---

func _start_transition() -> void:
	_offset.clear()
	_delay.clear()
	var kids: Array = page_node.get("children", [])
	var mode := randi() % 2
	var margin := _side_margin()
	for i in kids.size():
		var c: Dictionary = kids[i]
		var r: Array = c.rect
		var w := float(r[2] - r[0] + 1)
		var h := float(r[3] - r[1] + 1)
		var dx := _edge_dx(c)
		if mode == 0:
			var go_left := dx < 0.0 or (dx == 0.0 and i % 2 == 0)
			_offset[i] = Vector2(-margin - w - (r[0] + dx) if go_left else PW + margin - (r[0] + dx), 0)
			_delay[i] = 0.0
		else:
			_offset[i] = Vector2(0, -h - r[1])
			_delay[i] = (kids.size() - 1 - i) * STAGGER


func _step_transition(dt: float) -> void:
	for id: int in _offset:
		if _delay[id] > 0.0:
			_delay[id] -= dt
			continue
		var o: Vector2 = _offset[id]
		for a in 2:
			if o[a] != 0.0:
				var step := maxf(absf(o[a]) / 10.0, 1.0)
				o[a] = 0.0 if absf(o[a]) <= step else o[a] - signf(o[a]) * step
		_offset[id] = o


func in_transition() -> bool:
	for id: int in _offset:
		if _offset[id] != Vector2.ZERO:
			return true
	return false


# --- input ---

func _process(dt: float) -> void:
	_blink = fmod(_blink + dt, 1.0)
	if _msg_t > 0.0:
		_msg_t -= dt
	if not stack.is_empty():
		_step_transition(dt)
		if _block_frames > 0:
			_block_frames -= 1
			focus = -1
		else:
			_keys()
	elif _block_frames > 0:
		_block_frames -= 1
	queue_redraw()


func _keys() -> void:
	if input_off or keys_off:
		return
	if not dialog.is_empty():
		if Input.is_action_just_pressed("ui_left") or Input.is_action_just_pressed("ui_up"):
			dialog.sel = maxi(dialog.sel - 1, 0)
		elif Input.is_action_just_pressed("ui_right") or Input.is_action_just_pressed("ui_down"):
			dialog.sel = mini(dialog.sel + 1, dialog.buttons.size() - 1)
		elif Input.is_action_just_pressed("ui_accept"):
			_answer(dialog.sel)
		elif Input.is_action_just_pressed("ui_cancel"):
			_answer(dialog.buttons.size() - 1)
		return
	if not popup.is_empty():
		if Input.is_action_just_pressed("ui_up") and popup.sel > 0:
			popup.sel -= 1
			sound.emit(0x58)
		elif Input.is_action_just_pressed("ui_down") and popup.sel < popup.items.size() - 1:
			popup.sel += 1
			sound.emit(0x58)
		elif Input.is_action_just_pressed("ui_accept"):
			_pick(popup.sel)
		elif Input.is_action_just_pressed("ui_cancel"):
			popup = {}
		return
	if focus < 0 and not _order.is_empty():
		for a in ["ui_up", "ui_down", "ui_left", "ui_right", "ui_focus_next"]:
			if Input.is_action_just_pressed(a):
				_set_focus(_order[0])
				return
	var n := node(focus)
	var is_list := not n.is_empty() and int(n["class"]) & 0x7fffffff == 5 and lists.has(focus)
	if sliders.has(focus):   # 41a640: left/right step the value, held keys repeat
		var d := int(Input.is_action_pressed("ui_right")) - int(Input.is_action_pressed("ui_left"))
		if d == 0:
			_hold = 0.0
		elif Input.is_action_just_pressed("ui_left") or Input.is_action_just_pressed("ui_right"):
			_hold = -0.3
			_slide(focus, sliders[focus] + d * SLIDER_STEP)
			return
		else:
			_hold += get_process_delta_time()
			if _hold >= SLIDER_REPEAT:
				_hold = 0.0
				_slide(focus, sliders[focus] + d * SLIDER_STEP)
			return
	if Input.is_action_just_pressed("ui_up"):
		if is_list and lists[focus].sel > 0:
			_list_move(focus, -1)
		else:
			_move_focus(Vector2.UP)
	elif Input.is_action_just_pressed("ui_down"):
		if is_list and lists[focus].sel < lists[focus].items.size() - 1:
			_list_move(focus, 1)
		else:
			_move_focus(Vector2.DOWN)
	elif Input.is_action_just_pressed("ui_left"):
		if spin_ids.has(focus):
			sound.emit(0x58)
			_emit(focus, "left")
		else:
			_move_focus(Vector2.LEFT)
	elif Input.is_action_just_pressed("ui_right"):
		if spin_ids.has(focus):
			sound.emit(0x58)
			_emit(focus, "right")
		else:
			_move_focus(Vector2.RIGHT)
	elif Input.is_action_just_pressed("ui_accept"):
		if entry_on and _has_entry() and (entry != "" or focus == _entry_id()):
			_emit(_entry_id(), "enter")
		elif focus >= 0:
			_activate(focus)
	elif Input.is_action_just_pressed("ui_cancel"):
		if entry_on and _has_entry():
			_emit(_entry_id(), "cancel")
			return
		for id: int in _nodes:
			if int(_nodes[id]["class"]) & 0x7fffffff == 2 and _flags(_nodes[id]) & F_BACK and visible_id(id):
				_activate(id)
				return


func _slide(id: int, v: int) -> void:
	v = clampi(v, 0, 100)
	if v != sliders[id]:
		sliders[id] = v
		sound.emit(0x48)
		_emit(id, "change")


func _pick(i: int) -> void:
	var id: int = popup.id
	popup.sel = i
	sound.emit(0x54)
	_emit(id, "pick")
	popup = {}


# The class-6 bar: caps at x0 and x1, the stretch between (sprites 1-3), minus and plus centred in
# the caps, the gradient over the stretch as wide as the value (416690 / 419db0).
func _slider_parts(n: Dictionary) -> Dictionary:
	var sp: Array = n.sprites
	var l: Array = sp[1].rect.map(func(v: float) -> int: return int(v))
	var r: Array = sp[3].rect.map(func(v: float) -> int: return int(v))
	var m: Array = sp[2].rect.map(func(v: float) -> int: return int(v))
	var e: Array = n.rect.map(func(v: float) -> int: return int(v))
	return {minus = Rect2((l[0] + l[2] + 1 - 18) >> 1, (l[1] + l[3] + 1 - 18) >> 1, 18, 18),
			plus = Rect2((r[0] + r[2] + 1 - 18) >> 1, (r[1] + r[3] + 1 - 18) >> 1, 18, 18),
			bar = Rect2(m[0], e[1] + ((e[3] - e[1] + 1 - 14) >> 1) + 1, m[2] - m[0] + 1, 14)}


func _slider_mouse(id: int, p: Vector2, click: bool) -> void:
	var parts := _slider_parts(node(id))
	if click and parts.minus.grow(2).has_point(p):
		_slide(id, sliders[id] - SLIDER_STEP)
	elif click and parts.plus.grow(2).has_point(p):
		_slide(id, sliders[id] + SLIDER_STEP)
	elif not click or parts.bar.grow_individual(4, 16, 4, 16).has_point(p):
		_drag = id
		_slide(id, roundi((p.x - parts.bar.position.x) / parts.bar.size.x * 100.0))


func _input(event: InputEvent) -> void:
	if stack.is_empty() or input_off or _block_frames > 0:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		_drag = -1
		_list_drag = -1
	if event is InputEventMouseMotion:
		_mouse = (event.position - _ui_off()) / _ui_scale()
		if not popup.is_empty():
			var row := _popup_row(_mouse)
			if row >= 0 and row != popup.sel:
				popup.sel = row
				sound.emit(0x58)
			return
		if _list_drag >= 0 and lists.has(_list_drag):
			_list_scroll_to(_list_drag, _mouse.y - _list_drag_offset)
			return
		if _drag >= 0 and sliders.has(_drag):
			_slider_mouse(_drag, _mouse, false)
			return
		if not dialog.is_empty():
			for i in dialog.buttons.size():
				if _dialog_button(i).has_point(_mouse):
					dialog.sel = i
		var id := _hit(_mouse)
		if id >= 0 and id != focus and dialog.is_empty():
			_set_focus(id)
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_mouse = (event.position - _ui_off()) / _ui_scale()
		if not dialog.is_empty():
			for i in dialog.buttons.size():
				if _dialog_button(i).has_point(_mouse):
					_answer(i)
			return
		if not popup.is_empty():
			var row := _popup_row(_mouse)
			if row >= 0:
				_pick(row)
			else:
				popup = {}
			return
		var id := _hit(_mouse)
		if sliders.has(id):
			_set_focus(id)
			_slider_mouse(id, _mouse, true)
			return
		if id >= 0 and int(node(id).get("class", 0)) & 0x7fffffff == 5 and lists.has(id):
			var sg := _list_scrollbar(id)
			if not sg.is_empty():
				var bar_rect := Rect2(sg.x, sg.top, 46, sg.bottom - sg.top + 1)
				if bar_rect.has_point(_mouse):
					_set_focus(id)
					var thumb_rect := Rect2(sg.x + 14, sg.thumb_top, 18, sg.thumb_h)
					_list_drag = id
					_list_drag_offset = _mouse.y - sg.thumb_top if thumb_rect.has_point(_mouse) else sg.thumb_h * 0.5
					if not thumb_rect.has_point(_mouse):
						_list_scroll_to(id, _mouse.y - _list_drag_offset)
					return
		if id < 0:
			id = _hotspot(_mouse)     # class 7: clicks only, the page proc turns them into input
			if id >= 0:
				_emit(id, "press")
			return
		var n := node(id)
		if int(n["class"]) & 0x7fffffff == 5 and lists.has(id):
			var row := _list_row_at(id, _mouse.y)
			if row >= 0:
				lists[id].sel = row
				_emit(id, "select")
				if event.double_click:
					_emit(id, "press")
		else:
			_activate(id)
	elif event is InputEventKey and event.pressed and entry_on and _has_entry() and dialog.is_empty():
		if event.keycode == KEY_BACKSPACE:
			entry = entry.left(-1)
		elif event.unicode >= 0x20 and event.unicode < 0x7f and entry.length() < entry_max:
			entry += char(event.unicode)


func _has_entry() -> bool:
	return _entry_id() >= 0


func _entry_id() -> int:
	for id: int in _nodes:
		if int(_nodes[id]["class"]) & 0x7fffffff == 9 and visible_id(id):
			return id
	return -1


func _hit(p: Vector2) -> int:
	for id: int in _order:
		if visible_id(id) and _rect(node(id)).has_point(p):
			return id
	return -1


func _hotspot(p: Vector2) -> int:
	for id: int in _nodes:
		if int(_nodes[id]["class"]) & 0x7fffffff == 7 and visible_id(id) \
				and _rect(_nodes[id]).has_point(p):
			return id
	return -1


func _set_focus(id: int) -> void:
	if id != focus:
		focus = id
		sound.emit(0x58)


func _move_focus(dir: Vector2) -> void:
	var cur := _rect(node(focus)).get_center() if focus >= 0 else Vector2(PW / 2, 0)
	var best := -1
	var best_d := INF
	for id: int in _order:
		if id == focus or not visible_id(id) or _flags(node(id)) & F_DISABLED:
			continue
		var d := _rect(node(id)).get_center() - cur
		var along := d.dot(dir)
		if along <= 0.0:
			continue
		var score := along + absf(d.dot(Vector2(dir.y, dir.x))) * 2.0
		if score < best_d:
			best_d = score
			best = id
	if best >= 0:
		_set_focus(best)


func _list_move(id: int, d: int) -> void:
	var l: Dictionary = lists[id]
	l.sel = clampi(maxi(int(l.sel), 0) + d, 0, l.items.size() - 1)
	sound.emit(0x58)
	_emit(id, "select")


func _activate(id: int) -> void:
	if _flags(node(id)) & F_DISABLED:
		return
	if checked.has(id):   # ToggleChecked 414590
		checked[id] = not checked[id]
	sound.emit(0x54)
	_emit(id, "press")


func _answer(i: int) -> void:
	var tag: int = dialog.tag
	dialog = {}
	sound.emit(0x54)
	ui_event.emit(page(), tag * 16 + i, "dialog")


func _emit(id: int, kind: String) -> void:
	ui_event.emit(page(), id, kind)


# --- layout ---

func _rect(n: Dictionary) -> Rect2:
	if n.is_empty():
		return Rect2()
	var r: Array = n.rect
	return Rect2(r[0] + _edge_dx(n), r[1], r[2] - r[0] + 1, r[3] - r[1] + 1)


## Extra horizontal margin (in 640x480 logical px) on each side when wider than 4:3.
func _side_margin() -> float:
	return maxf(_ui_off().x / maxf(_ui_scale(), 0.0001), 0.0)


## Widescreen 16:9 menu anchoring: screen-edge BACK/SETTINGS/EXIT stem buttons (HL_WIDE at x=0)
## attach directly to the true left viewport edge so their stem emerges from the screen border,
## and OK buttons (ok_button at x>=630) anchor to the true right viewport edge.
func _edge_dx(n: Dictionary) -> float:
	var margin := _side_margin()
	if margin <= 0.0 or n.is_empty():
		return 0.0
	var cls := int(n.get("class", 0)) & 0x7fffffff
	if cls != 2:
		return 0.0
	var r: Array = n.get("rect", [])
	if r.size() < 4:
		return 0.0
	var fl := _flags(n)
	if int(r[0]) <= 0 and (fl & HL_WIDE) != 0:
		return -margin
	if int(r[2]) >= 630:
		for s: Dictionary in n.get("sprites", []):
			if str(s.get("tex", "")).to_lower() == "ok_button":
				return margin
	return 0.0


func _line(font: int) -> float:
	return float(_fonts.fonts[_fonts.slots[clampi(font, 0, _fonts.slots.size() - 1)]].line)


## Rows [index, y, height] from the list's top item. swrUI_NewList (413520) insets the rect by
## 20/26 (4197f0); RefreshListLayout (417ca0) stacks the items from the inner top, each as high
## as its average glyph height plus 5 (+0x524), and places those that start above the inner bottom.
func _list_layout(id: int) -> Array:
	var n := node(id)
	var l: Dictionary = lists[id]
	var r: Array = n.rect
	var fd := _font(int(n.font))
	var bottom := int(r[3]) - LIST_PAD.y
	var y := int(r[1]) + LIST_PAD.y
	var rows := []
	for i in range(l.top, l.items.size()):
		if y >= bottom:
			break
		var h := string_height(l.items[i], fd)
		rows.append([i, y, h])
		y += h + LIST_GAP
	return rows


func _list_row_at(id: int, y: float) -> int:
	for row: Array in _list_layout(id):
		if y >= row[1] and y < row[1] + row[2] + LIST_GAP:
			return row[0]
	return -1


## RefreshListLayout (417ca0) creates a class-6 vertical scrollbar at inner_r - 32 when a list
## cannot show all its rows. The bar uses the native vslider cap/track art; its thumb follows top.
func _list_scrollbar(id: int) -> Dictionary:
	var n := node(id)
	var l: Dictionary = lists.get(id, {})
	if n.is_empty() or l.is_empty() or l.items.is_empty():
		return {}
	var r: Array = n.rect
	var fd := _font(int(n.font))
	var y := int(r[1]) + LIST_PAD.y
	var bottom := int(r[3]) - LIST_PAD.y
	var capacity := 0
	for item: String in l.items:
		if y >= bottom:
			break
		capacity += 1
		y += string_height(item, fd) + LIST_GAP
	if l.items.size() <= capacity:
		return {}
	var x := int(r[2]) - LIST_PAD.x - 32
	var track_top := int(r[1]) + LIST_PAD.y + 22
	var track_bottom := int(r[3]) - LIST_PAD.y - 22
	var track_h := track_bottom - track_top + 1
	if track_h <= 0:
		return {}
	var max_top := maxi(l.items.size() - capacity, 0)
	var thumb_h := clampi(roundi(float(track_h) * capacity / l.items.size()), mini(38, track_h), track_h)
	var travel := track_h - thumb_h
	var thumb_top := track_top + (roundi(float(travel) * l.top / max_top) if max_top > 0 else 0)
	return {x = x, top = int(r[1]) + LIST_PAD.y, bottom = int(r[3]) - LIST_PAD.y,
			track_top = track_top, track_bottom = track_bottom, track_h = track_h,
			thumb_top = thumb_top, thumb_h = thumb_h, travel = travel, max_top = max_top,
			capacity = capacity}


func _list_scroll_to(id: int, thumb_top: float) -> void:
	var g := _list_scrollbar(id)
	if g.is_empty():
		return
	var travel: int = g.travel
	var l: Dictionary = lists[id]
	var new_top := roundi(clampf((thumb_top - g.track_top) / float(maxi(travel, 1)), 0.0, 1.0) * g.max_top)
	if new_top == l.top:
		return
	l.top = new_top
	var new_sel := int(l.sel)
	if new_sel >= 0:
		new_sel = clampi(new_sel, new_top, mini(l.items.size() - 1, new_top + g.capacity - 1))
	if new_sel != l.sel:
		l.sel = new_sel
		sound.emit(0x58)
		_emit(id, "select")


func _draw_list_scrollbar(id: int, g: Dictionary, off: Vector2, k: Vector2) -> void:
	var focused := id == focus
	var cap := "vsliderbar_end_selected" if focused else "vsliderbar_end"
	var track := "vsliderbar_strch_selected" if focused else "vsliderbar_strch"
	_draw_widget_sprite({tex = cap, rect = [g.x, g.top, g.x + 45, g.top + 44],
			pos = [0, 0], flag = "0", rgba = [255, 255, 255, 255]}, off, false, k)
	_draw_widget_sprite({tex = track, rect = [g.x, g.track_top, g.x + 45, g.track_bottom],
			pos = [0, 0], flag = "0", rgba = [255, 255, 255, 255]}, off, false, k)
	_draw_widget_sprite({tex = cap, rect = [g.x, g.bottom - 44, g.x + 45, g.bottom],
			pos = [0, 0], flag = "%x" % S_MIRROR_Y, rgba = [255, 255, 255, 255]}, off, false, k)
	var thumb_x: int = g.x + 14
	var thumb_bottom := int(g.thumb_top + g.thumb_h - 1)
	var thumb_rect: Array = [thumb_x, g.thumb_top, thumb_x + 17, thumb_bottom]
	_draw_widget_sprite({tex = "slider_point_center", rect = thumb_rect,
			pos = [0, 0], flag = "0", rgba = [255, 255, 255, 255]}, off, false, k)
	_draw_widget_sprite({tex = "slider_point", rect = thumb_rect,
			pos = [0, 0], flag = "0", rgba = [255, 255, 255, 255]}, off, false, k)


func _font(font: int) -> Dictionary:
	return _fonts.fonts[_fonts.slots[clampi(font, 0, _fonts.slots.size() - 1)]]


func element_text(n: Dictionary) -> String:
	var id := int(n.id)
	if texts.has(id):
		return texts[id]
	var s: String = n.get("text", "")

	var re := RegEx.create_from_string("^/?(SCREEN|MONDO)TEXT_(?:H_)?(\\d+)/")
	var m := re.search(s)
	if m:
		return t(("M" if m.get_string(1) == "MONDO" else "T") + str(int(m.get_string(2))))
	if s.begins_with("M") and s.substr(1).is_valid_int():
		return t(s)
	return s


# --- drawing ---

## Widescreen: uniform scale by height, the 640x480 page centred.
func _ui_scale() -> float:
	return size.y / PH


func _ui_off() -> Vector2:
	return Vector2(roundf((size.x - PW * _ui_scale()) * 0.5), 0.0)


func _draw() -> void:
	if page_node.is_empty():
		return
	var k := Vector2.ONE * _ui_scale()
	draw_set_transform(_ui_off())
	var kids: Array = page_node.get("children", [])
	for i in kids.size():
		_draw_node(kids[i], _offset.get(i, Vector2.ZERO), k)
	if custom_draw.is_valid():
		custom_draw.call(self, k)
	if not popup.is_empty():
		_draw_popup(k)
	if not dialog.is_empty():
		_draw_dialog(k)
	if _msg_t > 0.0:
		_text640(PW / 2, PH / 2, "~c~s" + _msg, Color.WHITE, 6, k)


func _draw_node(n: Dictionary, off: Vector2, k: Vector2) -> void:
	var id := int(n.id)
	if not visible_id(id):
		return
	off += Vector2(_edge_dx(n), 0.0)
	var fl := _flags(n)
	var cls := int(n["class"]) & 0x7fffffff
	for m: Array in off_match:
		if m[0] == id and m[1] == cls and (m[2] < 0 or m[2] == int(n.rect[0])):
			return
	# open dialog: hide the page's buttons and lists so they don't shine through its 0x82 backdrop
	# (deliberate deviation: the dialog reads cleanly over the bare page art)
	if not dialog.is_empty() and (cls == 2 or cls == 5):
		return
	var focused := id == focus and dialog.is_empty()
	var sprites: Array = n.get("sprites", [])
	if dropdown_ids.has(id):
		sprites = []
	var mod := Color.WHITE
	if focused and (cls == 2 or cls == 15) and fl & (HL_SINGLE | HL_WIDE | HL_SMALL | HL_LARGE):
		if fl & HL_SINGLE == 0:
			if not _hl.has(id):
				_hl[id] = _highlight_sprites(n, fl)
			sprites = _hl[id]
		# swrUI_SetSelected: selected elements re-roll their sprites' alpha every frame (419140)
		mod.a = randi_range(100, 255) / 255.0
	elif focused and cls == 5 and n.has("focusSprites"):
		# a focused list swaps its inner frame (BuildPanelFrame 419830 with selected = 1) and flickers too
		if not _hl.has(id):
			_hl[id] = sprites.slice(0, 9) + n.focusSprites + sprites.slice(15)
		sprites = _hl[id]
		mod.a = randi_range(100, 255) / 255.0
	elif cls == 6 and sprites.size() >= 7:
		sprites = _slider_sprites(n, sprites, focused)
	# 419140 only re-rolls the sprites from +0x54 on, +0x58 of them (0 = 20); lists flicker just their bars
	var fr: Array = n.get("flicker", [0, 0])
	var lo: int = fr[0]
	var hi: int = lo + (fr[1] if fr[1] else 20)
	for i in sprites.size():
		_draw_widget_sprite(sprites[i], off, fl & F_DISABLED != 0, k, mod if i >= lo and i < hi else Color.WHITE)
	var cols: Array = n.get("colors", [])
	# focused text takes colour 5 (+0x4d0, 4172f0 / 41b630)
	var col := _c(cols[4] if focused and cls != 1 else cols[0]) if cols.size() > 4 else Color.WHITE
	if fl & F_DISABLED:
		col.a = 100.0 / 255.0
	match cls:
		5:
			_draw_list(n, off, cols, k)
		11:   # page title (417be0): right of the left cap, its text bottom 8 px above the cap's
			var s := element_text(n)
			var cap: Array = sprites[0].get("texSize", [0, 0]) if not sprites.is_empty() else [0, 0]
			var r: Array = n.rect
			var font := int(n.font)
			_text640(int(r[0]) + int(cap[0]) + off.x,
					int(r[1]) + int(cap[1]) - string_height(s, _font(font)) - 8 + off.y, s, col, font, k)
		6:
			if fl & F_NUMBER:   # the value centred in the rect
				var s := str(sliders.get(id, 0))
				var r: Array = n.rect
				var font := int(n.font)
				var fd := _font(font)
				_text640(((int(r[0]) + int(r[2]) + 1 - string_width(s, fd)) >> 1) + off.x,
						((int(r[1]) + int(r[3]) + 1 - string_height(s, fd)) >> 1) + off.y, s, col, font, k)
			return
		10:   # 417940: left of the box unless the element centres (0x40000)
			if dropdown_ids.has(id):
				_draw_dropdown(n, off, col, k)
				return
			var s := element_text(n)
			var kids: Array = n.get("children", [])
			if s != "" and fl & F_CENTRE:
				_draw_aligned(n, s, off, col, k)
			elif s != "":
				var r: Array = n.rect
				var font := int(n.font)
				var x := int(r[0]) + (int(_rect(kids[0]).size.x) + 5 if fl & F_CENTRE_X and not kids.is_empty()
						else (int(sprites[1].texSize[0]) + 2 if sprites.size() > 1 else 0))
				var y := int(r[1]) + ((int(r[3]) - int(r[1]) + 1 - string_height(s, _font(font))) >> 1)
				_text640(x + off.x, y + off.y, s, col, font, k)
			if box_off.has(id) or kids.is_empty() or kids[0].get("sprites", []).is_empty():
				return
			var b: Dictionary = kids[0].sprites[0].duplicate()
			b.tex = "tiny_box_selected" if checked.get(id, fl & F_CHECKED != 0) else "tiny_box"
			_draw_widget_sprite(b, off, fl & F_DISABLED != 0, k)
			return
		9:
			var r := _rect(n)
			var cursor := "_" if _blink < 0.5 else ""
			_text640(r.position.x + 30 + off.x, r.position.y + (r.size.y - _line(6)) / 2 + 6 + off.y,
					entry + cursor, col, 6, k)
		_:
			var s := element_text(n)
			if s != "":
				_draw_aligned(n, s, off, col, k)
			var r: Array = n.rect
			if values.has(id):   # centred in the list's second column (x 169-262 on the joystick page)
				var v: String = values[id]
				var x := (int(r[0]) + 137 + int(r[2]) - 16 - string_width(v, _font(int(n.font)))) >> 1
				_text640(x + off.x, int(r[1]) + off.y, v, col, int(n.font), k)
			if cells.has(id):    # centred in the element's own column, on the row's label line
				var v: String = cells[id]
				var x := (int(r[0]) + int(r[2]) + 1 - string_width(v, _font(int(n.font)))) >> 1
				_text640(x + off.x, int(r[1]) + off.y, v, col, int(n.font), k)
	for c: Dictionary in n.get("children", []):
		_draw_node(c, off, k)


func _slider_sprites(n: Dictionary, sp: Array, focused: bool) -> Array:
	var parts := _slider_parts(n)
	var out := [sp[0]]
	for i in [1, 2, 3]:   # BuildSliderSprites 419db0 with selected = 1 takes the _selected caps
		var s: Dictionary = sp[i].duplicate()
		if focused:
			s.tex = str(s.tex) + "_selected"
		out.append(s)
	for i in [4, 5]:
		var s: Dictionary = sp[i].duplicate()
		var r: Rect2 = parts.minus if i == 4 else parts.plus
		s.rect = [r.position.x, r.position.y, r.end.x - 1, r.end.y - 1]
		out.append(s)
	var bar: Rect2 = parts.bar
	var w := int(bar.size.x * sliders.get(int(n.id), 0) / 100.0)
	if w > 0:
		var g: Dictionary = sp[6].duplicate()
		g.rect = [bar.position.x, bar.position.y, bar.position.x + w - 1, bar.end.y - 1]
		out.append(g)
	return out


# BuildHighlightSprites with selected = 1: the focused caps, laid out by their own widths like the
# normal ones (cap from x0, stretched middle, X-mirrored cap ending at x1).
func _highlight_sprites(n: Dictionary, fl: int) -> Array:
	var ids: Array
	var dy: int
	if fl & HL_WIDE:
		ids = [0x7db, 0x7dc, 0x7dd]
		dy = -14 if fl & 0x20000 else -26
	elif fl & HL_SMALL:
		ids = [0x7d6, 0x7d7, 0x7d6]
		dy = -7
	else:
		ids = [0x7d2, 0x7d3, 0x7d2]
		dy = -20
	var mirror := (S_MIRROR_Y if fl & 0x20000 else 0) | (S_MIRROR_X if fl & 0x40000 else 0)
	var out := _cap_sprites(n.rect, ids, dy, mirror)
	return out if not out.is_empty() else n.get("sprites", [])


## Cap from x0, stretched middle, X-mirrored cap ending at x1, each as high as its texture.
func _cap_sprites(r: Array, ids: Array, dy: int, mirror := 0) -> Array:
	var names: Dictionary = _root.get("textures", {})
	var tex: Array = ids.map(func(i: int) -> Texture2D: return tga(str(names.get(str(i), ""))))
	if tex.has(null):
		return []
	var lw := int(Ui320.logical_size(tex[0]).x)
	var rw := int(Ui320.logical_size(tex[2]).x)
	var xs := [[r[0], r[0] + lw - 1], [r[0] + lw, r[2] - rw], [r[2] - rw + 1, r[2]]]
	var out := []
	for i in 3:
		var h := int(Ui320.logical_size(tex[i]).y)
		out.append({"tex": names[str(ids[i])], "rect": [xs[i][0], r[1], xs[i][1], r[1] + h - 1],
				"pos": [0, dy], "flag": "%x" % (mirror | (S_MIRROR_X if i == 2 else 0)),
				"rgba": [255, 255, 255, 255]})
	return out


func _draw_widget_sprite(s: Dictionary, off: Vector2, disabled: bool, k: Vector2,
		mod := Color.WHITE) -> void:
	var tex := tga(str(s.tex))
	if tex == null:
		return
	var r: Array = s.rect
	var p: Array = s.pos
	var dst := Rect2(Vector2(r[0] + p[0], r[1] + p[1]) + off, Vector2(r[2] - r[0] + 1, r[3] - r[1] + 1))
	var fl := ("0x" + str(s.flag)).hex_to_int()
	var src := Rect2(Vector2.ZERO, tex.get_size())
	# a negative source size alone flips; Godot keeps the position, so it stays at 0
	if fl & S_MIRROR_X:
		src.size.x = -src.size.x
	if fl & S_MIRROR_Y:
		src.size.y = -src.size.y
	var col := _c(s.rgba) * mod
	if disabled:
		col.a *= 100.0 / 255.0
	draw_texture_rect_region(tex, Rect2(dst.position * k, dst.size * k), src, col)


# swrUI_DrawTextAligned (417540).
func _draw_aligned(n: Dictionary, s: String, off: Vector2, col: Color, k: Vector2) -> void:
	# buttons and class 3/15 pass the element's own text flags (+0x4d8, 415e55/416011); class 10
	# adds centring (417b3f); the rest use the element flags
	var fl := _flags(n)
	var cls := int(n.get("class", 0))
	if cls in [2, 3, 10, 15]:
		fl = ("0x" + str(n.get("align", "0"))).hex_to_int()
		if cls == 10:
			fl |= F_CENTRE
	var font := int(n.font)
	var fd: Dictionary = _fonts.fonts[_fonts.slots[clampi(font, 0, _fonts.slots.size() - 1)]]
	var r: Array = n.rect
	var x := int(r[0])
	var y := int(r[1])
	# 417587..4175ef: string width and average glyph height against the inclusive rect
	var w := string_width(s, fd)
	var h := string_height(s, fd)
	if fl & F_CENTRE:
		x += (int(r[2]) - w - int(r[0]) + 1) >> 1
		y += (int(r[3]) - h - int(r[1]) + 1) >> 1
	elif fl & F_CENTRE_X:
		x += (int(r[2]) - w - int(r[0]) + 1) >> 1
	elif fl & F_CENTRE_Y:
		y += (int(r[3]) - h - int(r[1]) + 1) >> 1
	elif fl & F_RIGHT:
		x = int(r[2]) - w
	if fl & F_INDENT5:
		x += 5 * int(_space(font))
	elif fl & F_INDENT1:
		x += int(_space(font))
	_text640(x + off.x, y + off.y, s, col, font, k)


func _space(font: int) -> float:
	return float(string_width(" ", _fonts.fonts[_fonts.slots[clampi(font, 0, _fonts.slots.size() - 1)]]))


func _draw_list(n: Dictionary, off: Vector2, cols: Array, k: Vector2) -> void:
	var id := int(n.id)
	if not lists.has(id):
		return
	var l: Dictionary = lists[id]
	if l.sel >= 0 and l.sel < l.top:
		l.top = l.sel
	var rows := _list_layout(id)
	while l.sel >= 0 and l.top < l.sel and (rows.is_empty() or rows[-1][0] < l.sel):
		l.top += 1
		rows = _list_layout(id)
	var r: Array = n.rect
	var x := int(r[0]) + LIST_PAD.x
	var font := int(n.font)
	for row: Array in rows:
		if row[0] == l.sel:
			_draw_select_frame(x - 10, int(r[2]) - LIST_PAD.x + 10, row[1] - 10, off, k)
		# every item draws in the list's first colour (AddListItem 41392e, LabelProc 415be0)
		_text640(x + off.x, row[1] + off.y, l.items[row[0]], _c(cols[0]), font, k)
	var scrollbar := _list_scrollbar(id)
	if not scrollbar.is_empty():
		_draw_list_scrollbar(id, scrollbar, off, k)


## swrUI_BuildEditSelectionSprites (41aa90): end cap, stretched middle, mirrored end cap, the cap's
## height, from 10 px outside the inner rect and 10 px above the item.
func _draw_select_frame(left: int, right: int, top: int, off: Vector2, k: Vector2) -> void:
	var tex_names: Dictionary = _root.get("textures", {})
	var cap := tga(str(tex_names.get("3007", "")))
	var mid := tga(str(tex_names.get("3008", "")))
	if cap == null or mid == null:
		return
	var cap_sz := Ui320.logical_size(cap)
	var w := cap_sz.x
	var h := cap_sz.y
	var raw_cap := cap.get_size()
	var src := Rect2(Vector2.ZERO, raw_cap)
	# selected elements re-roll their sprites' alpha every drawn frame (msg 9 in the default proc
	# 415870 -> swrUI_RandomizeSpriteAlpha 419140), 100..255
	var mod := Color(1, 1, 1, randi_range(100, 255) / 255.0)
	for part: Array in [[cap, left, w, src], [mid, left + w, right - left - 2 * w + 1, Rect2(Vector2.ZERO, mid.get_size())],
			[cap, right - w + 1, w, Rect2(Vector2.ZERO, Vector2(-raw_cap.x, raw_cap.y))]]:
		var dst := Rect2(Vector2(part[1], top) + off, Vector2(part[2], h))
		draw_texture_rect_region(part[0], Rect2(dst.position * k, dst.size * k), part[3], mod)


func _popup_box() -> Rect2:
	var r := _rect(node(popup.id))
	var h: float = popup.items.size() * _popup_h() + 16
	var w := r.size.x - 20.0
	for item: String in popup.items:
		w = maxf(w, string_width(item, _font(int(node(popup.id).font))) + 32.0)
	w = minf(w, PW - 16.0)
	var y := r.end.y + 3 if r.end.y + 3 + h <= PH - 8 else r.position.y - 3 - h
	return Rect2(clampf(r.position.x + 20, 8, PW - w - 8), maxf(8, y), w, h)


func _popup_h() -> float:
	var font := _font(int(node(popup.id).font))
	var height := 16.0
	for item: String in popup.items:
		height = maxf(height, string_height(item, font))
	return height + 10.0


func _popup_row(p: Vector2) -> int:
	var b := _popup_box().grow(-8)
	if not b.has_point(p):
		return -1
	return clampi(int((p.y - b.position.y) / _popup_h()), 0, popup.items.size() - 1)


func _draw_popup(k: Vector2) -> void:
	var box := _popup_box()
	draw_rect(Rect2((box.position + Vector2(4, 4)) * k, box.size * k), Color(0, 0, 0, 0.8))
	draw_rect(Rect2(box.position * k, box.size * k), Color8(3, 17, 24, 253))
	draw_rect(Rect2(box.position * k, box.size * k), Color8(50, 220, 230), false, 1.5 * k.x)
	var font := int(node(popup.id).font)
	for i in popup.items.size():
		var y: float = box.position.y + 8 + i * _popup_h()
		var sel: bool = i == popup.sel
		if sel:
			draw_rect(Rect2(Vector2(box.position.x + 5, y) * k, Vector2(box.size.x - 10, _popup_h()) * k), Color8(12, 83, 96))
			draw_rect(Rect2(Vector2(box.position.x + 5, y) * k, Vector2(box.size.x - 10, _popup_h()) * k), Color8(220, 240, 40), false, k.x)
		_text640(box.position.x + 14, y + 5, popup.items[i], Color.WHITE if sel else Color8(183, 245, 255),
				font, k)


func _draw_dropdown(n: Dictionary, off: Vector2, col: Color, k: Vector2) -> void:
	var r := _rect(n)
	r.position += off + Vector2(20, 0)
	r.size.x -= 20
	draw_rect(Rect2(r.position * k, r.size * k), Color8(3, 17, 24, 240))
	draw_rect(Rect2(r.position * k, r.size * k), Color8(50, 220, 230), false, k.x)
	var font := int(n.font)
	var text := element_text(n)
	_text640(r.position.x + 6, r.position.y + (r.size.y - string_height(text, _font(font))) * 0.5,
			text, col, font, k)
	var c := Vector2(r.end.x - 10, r.get_center().y)
	draw_polyline(PackedVector2Array([(c + Vector2(-4, -2)) * k, (c + Vector2(0, 2)) * k,
			(c + Vector2(4, -2)) * k]), Color8(220, 240, 40), 2.0 * k.x)


func _dialog_button(i: int) -> Rect2:
	return dialog.rects[i]


## The dialog as swrUI_NewDialog builds it: the background texture over the box in black at
## alpha 0x82, the title label (font 6), the message list (font 0, BuildPanelFrame 419830) and
## the buttons as HL_LARGE class-2 elements, the focused one flickering like any selection.
func _draw_dialog(k: Vector2) -> void:
	var box: Rect2 = dialog.box
	_draw_widget_sprite(_spr("background", int(box.position.x), int(box.position.y), int(box.end.x) - 1,
			int(box.end.y) - 1, 0x30000, [0, 0, 0, 0x82]), Vector2.ZERO, false, k)
	var txt := Color8(183, 245, 255)
	_text640(dialog.title_at.x, dialog.title_at.y, dialog.title, txt, 6, k)
	var m: Rect2 = dialog.list
	for s: Dictionary in _panel_sprites(int(m.position.x), int(m.position.y), int(m.end.x) - 1, int(m.end.y) - 1):
		_draw_widget_sprite(s, Vector2.ZERO, false, k)
	var f0 := _font(0)
	var y := int(m.position.y) + LIST_PAD.y
	var inner := int(m.size.x) - 2 * LIST_PAD.x
	for line: String in dialog.lines:
		_text640(int(m.position.x) + LIST_PAD.x + ((inner - string_width(line, f0)) >> 1), y, line, txt, 0, k)
		y += string_height(line, f0) + LIST_GAP
	for i in dialog.buttons.size():
		var b: Rect2 = dialog.rects[i]
		var sel: bool = i == dialog.sel
		var r := [int(b.position.x), int(b.position.y), int(b.end.x) - 1, int(b.end.y) - 1]
		var mod := Color(1, 1, 1, randi_range(100, 255) / 255.0) if sel else Color.WHITE
		for s: Dictionary in _cap_sprites(r, [0x7d2, 0x7d3, 0x7d2] if sel else [0x7d0, 0x7d1, 0x7d0], -20):
			_draw_widget_sprite(s, Vector2.ZERO, false, k, mod)
		var t: String = dialog.buttons[i]
		_text640(r[0] + ((r[2] - string_width(t, f0) - r[0] + 1) >> 1),
				r[1] + ((r[3] - string_height(t, f0) - r[1] + 1) >> 1), t, Color.WHITE if sel else txt, 0, k)


static func _spr(tex: String, l: int, t: int, r: int, b: int, flag: int, rgba := [255, 255, 255, 255]) -> Dictionary:
	return {"tex": tex, "rect": [l, t, r, b], "pos": [0, 0], "flag": "%x" % flag, "rgba": rgba}


## swrUI_BuildPanelFrame 419830 on an inclusive list rect, as in the generated list frames:
## black inset background, 40x26 corners (the top ones Y-mirrored), edges, bars on top and bottom.
static func _panel_sprites(l: int, t: int, r: int, b: int) -> Array:
	return [
		_spr("background", l + 10, t + 10, r - 10, b - 10, 0x30000, [0, 0, 0, 150]),
		_spr("edit_window_corner", l, t, l + 39, t + 25, 0x230000),
		_spr("edit_window_hor", l + 40, t, r - 36, t + 25, 0x230000),
		_spr("edit_window_corner", r - 39, t, r, t + 25, 0x630000),
		_spr("edit_window_vert", l, t + 26, l + 39, b - 22, 0x30000),
		_spr("edit_window_vert", r - 39, t + 26, r, b - 22, 0x430000),
		_spr("edit_window_corner", l, b - 25, l + 39, b, 0x30000),
		_spr("edit_window_hor", l + 40, b - 25, r - 36, b, 0x30000),
		_spr("edit_window_corner", r - 39, b - 25, r, b, 0x430000),
		_spr("edit_window_bar_end", l + 40, t, l + 55, t + 15, 0x30000),
		_spr("edit_window_bar_strch", l + 56, t, r - 56, t + 15, 0x30000),
		_spr("edit_window_bar_end", r - 55, t, r - 40, t + 15, 0x430000),
		_spr("edit_window_bar_end", l + 40, b - 15, l + 55, b, 0x30000),
		_spr("edit_window_bar_strch", l + 56, b - 15, r - 56, b, 0x30000),
		_spr("edit_window_bar_end", r - 55, b - 15, r - 40, b, 0x430000)]


func _frame(corner: String, hor: String, vert: String, r: Rect2, k: Vector2) -> void:
	var c := tga(corner)
	var h := tga(hor)
	var v := tga(vert)
	if c == null or h == null or v == null:
		return
	var cs := Ui320.logical_size(c)
	var hs := Ui320.logical_size(h)
	var vs := Ui320.logical_size(v)
	var raw_c := c.get_size()
	var raw_h := h.get_size()
	var raw_v := v.get_size()
	draw_texture_rect(h, Rect2(Vector2(r.position.x + cs.x, r.position.y) * k,
			Vector2(r.size.x - 2 * cs.x, hs.y) * k), false)
	draw_texture_rect_region(h, Rect2(Vector2(r.position.x + cs.x, r.end.y - hs.y) * k,
			Vector2(r.size.x - 2 * cs.x, hs.y) * k), Rect2(0, raw_h.y, raw_h.x, -raw_h.y))
	draw_texture_rect(v, Rect2(Vector2(r.position.x, r.position.y + cs.y) * k,
			Vector2(vs.x, r.size.y - 2 * cs.y) * k), false)
	draw_texture_rect_region(v, Rect2(Vector2(r.end.x - vs.x, r.position.y + cs.y) * k,
			Vector2(vs.x, r.size.y - 2 * cs.y) * k), Rect2(raw_v.x, 0, -raw_v.x, raw_v.y))
	for i in 4:
		var p := Vector2(r.position.x if i % 2 == 0 else r.end.x - cs.x,
				r.position.y if i < 2 else r.end.y - cs.y)
		var src := Rect2(Vector2.ZERO, raw_c)
		if i % 2 == 1:
			src = Rect2(raw_c.x, src.position.y, -raw_c.x, src.size.y)
		if i >= 2:
			src = Rect2(src.position.x, raw_c.y, src.size.x, -raw_c.y)
		draw_texture_rect_region(c, Rect2(p * k, cs * k), src)


func _wrap(s: String, width: float, font_slot := 6) -> PackedStringArray:
	var font := _font(font_slot)
	var out := PackedStringArray()
	for para in s.split("~n"):
		var line := ""
		for w in para.split(" "):
			var cand := w if line == "" else line + " " + w
			if line != "" and string_width(cand, font) > width:
				out.append(line)
				line = w
			else:
				line = cand
		out.append(line)
	return out


# Text in 640x480 space: swrUI_DrawText's "~F<font>" prefix halves the 320x240 scale.
func _text640(x: float, y: float, s: String, col: Color, font: int, k: Vector2) -> void:
	if font == 6:
		y += 6
	_draw_text(x, y, col, "~F%d%s" % [font, s], k * 2.0)


static func _c(a: Array) -> Color:
	return Color8(a[0], a[1], a[2], a[3] if a.size() > 3 else 255)

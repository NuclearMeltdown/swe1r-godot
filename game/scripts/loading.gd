extends CanvasLayer
## Loading screen: black with a progress bar, above every scene. change_scene() shows it and
## loads the next scene in the background; a scene that builds itself in _ready (the race)
## reports its own progress with step() and hides the bar once the first frames are drawn.

## The original's bar (DirectDraw_InitProgressBar 0x408510, swrUI_UpdateProgressBar 0x408640):
## x = width/3, width = width/3, y = height - height/8, 10 lines high at 480; a 1-line frame
## and the fill, both blitted from one surface colour-filled with 0xff (pure blue in RGB565).
class Bar extends Control:
	const BLUE := Color(0.0, 7.0 / 63.0, 1.0)

	var value := 0.0:
		set(v):
			value = clampf(v, 0.0, 1.0)
			queue_redraw()

	func _draw() -> void:
		var s := size
		var line := maxf(1.0, roundf(s.y / 480.0))
		var r := Rect2(floorf(s.x / 3.0), s.y - floorf(s.y / 8.0),
				floorf(s.x / 3.0), roundf(s.y * 10.0 / 480.0))
		draw_rect(Rect2(r.position, Vector2(r.size.x, line)), BLUE)
		draw_rect(Rect2(r.position.x, r.end.y - line, r.size.x, line), BLUE)
		draw_rect(Rect2(r.position, Vector2(line, r.size.y)), BLUE)
		draw_rect(Rect2(r.end.x - line, r.position.y, line, r.size.y), BLUE)
		draw_rect(Rect2(r.position, Vector2(floorf(r.size.x * value), r.size.y)), BLUE)


var _bar: Bar
var _from := 0.0                                # share of the bar the scene file itself fills
var _busy := false


func _ready() -> void:
	layer = 128
	process_mode = Node.PROCESS_MODE_ALWAYS
	var bg := ColorRect.new()
	bg.color = Color.BLACK
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)
	_bar = Bar.new()
	_bar.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.add_child(_bar)
	visible = false


## Shows the bar, loads `path` on a worker thread and switches to it. A scene that keeps
## building in its _ready gets the rest of the bar (`share` is what the file load takes).
func change_scene(path: String, share := 1.0) -> void:
	if _busy:                                   # callers in a per-frame loop ask more than once
		return
	_busy = true
	show_bar(0.0)
	_from = share
	await _drawn()
	# Load scripted scenes on the main thread. Threaded parsing can return a PackedScene that fails
	# when instantiated during startup, before its attached script has registered its global class.
	var scene := ResourceLoader.load(path) as PackedScene
	if scene == null:
		push_error("Could not load scene: %s" % path)
		_busy = false
		hide_bar()
		return
	_bar.value = share
	get_tree().change_scene_to_packed(scene)
	_busy = false
	if share >= 1.0:
		await _drawn()
		hide_bar()


func show_bar(value := 0.0) -> void:
	_bar.value = value
	visible = true


## Called by a scene building itself: moves the bar to `f` (0..1 of the scene's part) and
## waits until that frame is on screen, so the window never hangs on a stale image.
func step(f: float) -> void:
	if not visible:
		return
	_bar.value = _from + (1.0 - _from) * f
	await _drawn()


## Hides the bar after the scene has drawn a few frames (first-frame shader and GI setup).
func finish() -> void:
	if not visible:
		return
	_bar.value = 1.0
	for i in 3:
		await _drawn()
	hide_bar()


func hide_bar() -> void:
	visible = false
	_from = 0.0


func _drawn() -> void:
	await get_tree().process_frame
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw

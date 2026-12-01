class_name PauseMenu
extends CanvasLayer
## In-race Esc menu (requestPause 4456b0, updatePauseMenu 445860, UpdateInRaceMenu 42ae00,
## swrRace_InRace_EscMenu 42a840, ActivateEscMenuEntry 42ab80). Pauses the tree while open; on
## close it reports the menu result like endPause's 'Swap' event: 0 resume, 1 abort, 2 restart.
## Entries 3 (quit game) and 4 only exist with the debug menu, so they are left out.

signal closed(result: int)

enum { CLOSED, OPEN, OPENING, CLOSING }   # pauseState 0..3

const SEL_COL := Color8(255, 250, 50)
const IDLE_COL := Color8(170, 160, 0)
const BAR := 0x1a                         # the backdrop's sprite slot

var state := CLOSED
var scroll := 0.0        # InRace_PauseMenu_ScrollInOut
var sel := 0             # 0x50c04c
var confirm := false     # 0x50c064, asks before aborting
var result := 0          # 0x50c054
var ui := Ui320.new()
var pauses_simulation := true


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 10
	add_child(ui)
	ui.tga_slots[BAR] = Ui320.texture(0x4b)   # swrPlayerHUD_LoadRaceHUD 464630 points it there


func _exit_tree() -> void:
	if state != CLOSED:
		Sfx.music_dim = false


func open() -> void:
	if state != CLOSED:
		return
	_snd(0x4e)
	Sfx.music_dim = true
	state = OPENING
	sel = 0
	confirm = false
	result = 0
	if pauses_simulation:
		get_tree().paused = true


func _unpause() -> void:
	_snd(0x4d)
	state = CLOSING


func _entries() -> Array:
	# rows by draw position: 1 restarts at once, 2 asks before aborting; asked, 1 confirms
	return [366, 367, 368] if confirm else [535, 536, 657]


func _activate(i: int) -> void:
	match i:
		0:
			result = 0
			_unpause()
		1:
			result = 1 if confirm else 2
			_unpause()
		2:
			confirm = not confirm
			if confirm:
				sel = 1


func _process(dt: float) -> void:
	match state:
		CLOSED:
			return
		OPENING:
			scroll = minf(scroll + dt * 4.0, 1.0)
			if scroll >= 1.0:
				state = OPEN
		CLOSING:
			scroll -= dt * 4.0
			if scroll <= 0.0:
				scroll = 0.0
				state = CLOSED
				Sfx.music_dim = false
				if pauses_simulation:
					get_tree().paused = false
				closed.emit(result)
				return
	if Sfx.racing:
		# swrObjJdge_OnCycleHudButton 0x462d02..0x462d15: keep slot 0x8f softly active while paused.
		Sfx.keep(0x8f, 6, 0.25, 0.2)
	if state == OPEN:
		_input_step()
	_draw_menu()


func _input_step() -> void:
	var n := _entries().size()
	var prev := sel
	if Input.is_action_just_pressed("ui_up"):
		sel = maxi(sel - 1, 1 if confirm else 0)
		if sel != prev:
			_snd(0x55)
	elif Input.is_action_just_pressed("ui_down"):
		sel = mini(sel + 1, n - 1)
		if sel != prev:
			_snd(0x55)
	elif Input.is_action_just_pressed("ui_accept"):
		_activate(sel)
	elif Input.is_action_just_pressed("ui_cancel") or Input.is_action_just_pressed("pause"):
		sel = 0
		_activate(0)
	if confirm and state == OPEN:
		sel = clampi(sel, 1, 2)   # the question line can't be picked


func _draw_menu() -> void:
	var a := scroll
	# backdrop (swrObjJdge_DrawHudBar 460320): drops in from above while scrolling, hidden at 0
	if a > 0.0:
		ui.sprite(BAR, 160, 90 - (1.0 - a) * 80, 32.5, 3.90625, Color8(0, 55, 71, int(a * 254)), Ui320.CENTRED)
	var flicker := randf() * 0.25 + 0.75
	var items := _entries()
	for i in items.size():
		var c := SEL_COL * flicker if i == sel else IDLE_COL
		c.a = a
		ui.text(160, 66 + 12 * i, "~c~s" + Ui320.t(items[i]), c)


func _snd(id: int) -> void:
	# 0x4456d8, 0x445789, 0x42af58: pause sounds play via playASound(vol=1.0), not playUISound.
	Sfx.play(id, 6, 0.25, 1.0)

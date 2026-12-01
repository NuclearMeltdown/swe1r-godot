extends Node
## B54: pause menu entries, confirm question and result codes (42a840/42ab80/42ae00).

var failed := false


func check(ok: bool, why: String) -> void:
	if not ok:
		failed = true
		push_error(why)


func _ready() -> void:
	var p := PauseMenu.new()
	p.pauses_simulation = false
	add_child(p)
	await get_tree().process_frame
	p.open()
	p.state = PauseMenu.OPEN
	check(p._entries() == [535, 536, 657], "pause entries must be 535/536/657")
	p.sel = 0
	p._activate(0)
	check(p.result == 0, "resume must report result 0")
	p.state = PauseMenu.OPEN
	p.confirm = false
	p._activate(2)
	check(p.confirm and p._entries() == [366, 367, 368] and p.sel == 1,
			"abort must open the 366/367/368 question with Yes focused")
	p._activate(1)
	check(p.result == 1, "confirmed abort must report result 1")
	p.state = PauseMenu.OPEN
	p.confirm = false
	p.sel = 1
	p._activate(1)
	check(p.result == 2, "restart entry must report result 2 without a question")
	p.scroll = 0.0
	p.state = PauseMenu.OPENING
	p._process(0.25)
	check(p.state == PauseMenu.OPEN, "menu must finish its 0.25 s entrance")
	p._unpause()
	p._process(0.3)
	check(p.state == PauseMenu.CLOSED, "menu must finish its 0.25 s exit")
	p.queue_free()
	await get_tree().process_frame
	print("FAIL pause menu" if failed else "PASS pause entries, confirm question, result codes and 0.25 s scroll")
	get_tree().quit(1 if failed else 0)

extends Control
## Start scene: the project ships no content of the original game. Without the data converted
## by tools/setup_data.py (Einrichten.bat) it shows how to get it; otherwise it goes on to the front end.

const REQUIRED := ["hangar.json", "upgrades.json", "pod_data.json", "racers.json", "texts.json",
		"ui_pc.json", "sprite_slots.json", "fonts/fonts.json"]


static func data_ready() -> bool:
	for f in REQUIRED:
		if not FileAccess.file_exists("res://data/" + f):
			return false
	return true


func _ready() -> void:
	if data_ready():
		Loading.change_scene("res://scenes/menu.tscn")
		return
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.05, 0.05, 0.08)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_CENTER)
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BOTH
	box.add_theme_constant_override("separation", 24)
	add_child(box)
	var label := Label.new()
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 22)
	label.text = "Spieldaten fehlen.\n\nDieses Projekt enthält keine Inhalte des Originalspiels.\n" \
			+ "Starte Einrichten.bat und gib den Ordner deiner PC-Version von\n" \
			+ "STAR WARS Episode I Racer an (der Ordner mit SWEP1RCR.EXE).\n\n" \
			+ "Game data missing. This project contains no content of the original game.\n" \
			+ "Run Einrichten.bat and point it at your PC copy of STAR WARS Episode I Racer."
	box.add_child(label)
	var quit := Button.new()
	quit.text = "Beenden / Quit"
	quit.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	quit.pressed.connect(get_tree().quit)
	box.add_child(quit)
	quit.grab_focus.call_deferred()
	print("game data missing: run Einrichten.bat")

extends CanvasLayer
## Cantina Bar Multiplayer wrapper hosting the authentic Star Wars MpBarUi overlay.

signal closed

const MpBarUiScript := preload("res://scripts/mp_bar_ui.gd")

var bar: Control


func _ready() -> void:
	layer = 32
	bar = MpBarUiScript.new()
	add_child(bar)
	bar.closed.connect(func(): closed.emit())

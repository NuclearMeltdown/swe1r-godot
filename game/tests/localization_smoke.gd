extends Node
## Exercises native widgets and text lookups. Settings persistence uses a temporary file.
const TEMP_SETTINGS := "user://localization-smoke.cfg"
var failed := false

func check(ok: bool, reason: String) -> void:
	if not ok:
		failed = true
		push_error(reason)

func _ready() -> void:
	var original := Controls.snapshot()
	var base: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/texts.json"))
	var german: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/locales/de/texts.json"))
	Controls.set_language("en")
	check(Ui320.t(69) == base.T69,"English source text lookup failed")
	var pc := PcUi.new()
	add_child(pc)
	var settings := SettingsPages.new(pc)
	add_child(settings)
	pc.push_page(SettingsPages.P_MENU)
	settings.event(SettingsPages.P_MENU,34,"press")
	check(pc.page() == SettingsPages.P_LANGUAGE,"Language settings page must open from the menu")
	settings.event(SettingsPages.P_LANGUAGE,SettingsPages.LANGUAGE_ROW,"right")
	check(Controls.language == "de" and Ui320.t(69) == german.T69,"Language selector must refresh the active source texts immediately")
	check(pc.texts[SettingsPages.LANGUAGE_ROW].contains("DEUTSCH"),"Current language widget did not refresh")
	check(pc.element_text(pc.node(4)) == german.M34,"Native Cancel label did not follow the selected language")
	check(Ui320.translate_raw(base.T69) == german.T69,"Plain text imported in data tables must translate too")
	pc.text(0,0,base.T69)
	check(pc._queue[-1][3] == base.T69,"Player-provided text must retain its literal spelling")
	var font: Dictionary = Ui320._fonts.fonts[Ui320._fonts.slots[5]]
	for letter in "ÄÖÜäöüß":
		check(Ui320._glyph(font,letter.unicode_at(0)) != null,"Native bitmap font must support German character")
	settings.event(SettingsPages.P_LANGUAGE,4,"press")
	check(Controls.language == "en" and Ui320.t(69) == base.T69,"Cancel must restore the previous language")
	settings.event(SettingsPages.P_MENU,34,"press")
	settings.event(SettingsPages.P_LANGUAGE,SettingsPages.LANGUAGE_ROW,"right")
	settings.event(SettingsPages.P_LANGUAGE,38,"press")
	check(Controls.language == "en","Restore must use the language from page entry")
	settings.event(SettingsPages.P_LANGUAGE,SettingsPages.LANGUAGE_ROW,"right")
	settings.event(SettingsPages.P_LANGUAGE,37,"press")
	check(Controls.language == "en","Language default must remain English")
	Controls.set_language("de")
	Controls.save(TEMP_SETTINGS)
	Controls.set_language("en")
	Controls._load(TEMP_SETTINGS)
	check(Controls.language == "de" and Ui320.t(69) == german.T69,"Saved language must survive reloading settings")
	Controls.restore(original)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEMP_SETTINGS))
	pc.queue_free()
	settings.queue_free()
	await get_tree().process_frame
	print("PASS language widget, English/German source texts, umlauts, Cancel/Restore/Default and persistence" if not failed else "FAIL localization smoke")
	get_tree().quit(1 if failed else 0)

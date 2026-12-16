extends "res://SoupModOptions/ModOptions.gd"

# Adds a "Character Preload" page to Mod Options.
# CharacterSelect.gd reads the values from menu.menus["CharPreload"].

const PL_PAGE = "CharPreload"


func _ready():
	var m = generate_menu(PL_PAGE, "Character Preload")
	m.add_label("pl_lbl", "Loads characters in the background on character select")
	# value is the item index: 0 = usual, 1 = all that fit, 2 = off
	var mode = m.add_dropdown_menu("mode", "Preload", 0)
	mode.add_item("My usual characters")
	mode.add_item("All that fit the memory limit")
	mode.add_item("Off")
	m.add_number_spinbox("count", "Usual characters to preload", 6, {"min_value": 1, "max_value": 30})
	m.add_number_spinbox("budget_gb", "Memory limit (GB)", 3, {"min_value": 1, "max_value": 12})
	m.add_bool("clean_broken", "Delete broken caches on next launch", true)
	add_menu(m)


# Mod Options connects these for every page; nothing to do on ours.
func _CharPreload_opened(_node):
	pass


func _CharPreload_closed(_node):
	pass


func _CharPreload_late_init(_node):
	pass

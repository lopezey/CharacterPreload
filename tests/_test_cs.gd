extends "res://_CharPreload/CharacterSelect.gd"
# Fake loader: each load takes 150 ms on the worker and records what ran.
var events = []
var mode_override = 0
var ev_lock = Mutex.new()
func _ev(e):
	ev_lock.lock(); events.append(e); ev_lock.unlock()
func _init():
	bttContainer = Control.new()
	importWarningLabel = Label.new()
func net_isCharacterAvailable(_name):
	return true
func _prepare_list_char(index, hideName = false):
	currentlyLoading = true
	_ev(["start", index, _pl_bg_running])
	loadingText = "progress " + str(index)
	OS.delay_msec(150)
	curFighter = "F" + str(index)
	return []
func _instance_loaded_char(p, c, f):
	return null if f in loadedChars else PackedScene.new()
func _on_button_mouse_entered(button):
	pass
func _should_warn_texture_cap(button, capped):
	return false
func _select_loaded_character(button):
	_ev(["selected", button.get_meta("i")])
func _pl_fighter_name(index):
	return "F" + str(index)
func _pl_setting(key, default):
	if key == "mode": return mode_override
	if key == "count": return 4
	return default
func _pl_online():
	return false
func is_visible_in_tree():
	return true
func _pl_job_cost(index):
	return 1

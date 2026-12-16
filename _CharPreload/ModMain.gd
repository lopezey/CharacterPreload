extends Node

const BROKEN_LIST = "user://char_preload/broken.json"
const CACHE_DIR = "user://char_cache/"


func _init(modLoader = ModLoader):
	# Runs at boot, before the character select screen mounts any cache, so
	# Windows has no open handle on the files we delete.
	_delete_broken_caches()
	modLoader.installScriptExtension("res://_CharPreload/CharacterSelect.gd")
	modLoader.installScriptExtension("res://_CharPreload/ModOptions.gd")


# Deletes the caches that last session's character select flagged as broken
# (the "[!] Broken imports" warning or a "(broken)" portrait). Healthy caches stay.
func _delete_broken_caches():
	var f = File.new()
	if not f.file_exists(BROKEN_LIST) or f.open(BROKEN_LIST, File.READ) != OK:
		return
	var parsed = JSON.parse(f.get_as_text())
	f.close()
	var dir = Directory.new()
	if parsed.error == OK and typeof(parsed.result) == TYPE_DICTIONARY:
		for path in parsed.result.keys():
			if typeof(path) != TYPE_STRING:
				continue
			if not path.begins_with(CACHE_DIR) or not path.ends_with(".pck") or path.find("..") != -1:
				continue
			if dir.file_exists(path):
				if dir.remove(path) == OK:
					print("CharPreload: deleted broken cache ", path, " (", parsed.result[path], ")")
				else:
					print("CharPreload: could not delete broken cache ", path)
	dir.remove(BROKEN_LIST)

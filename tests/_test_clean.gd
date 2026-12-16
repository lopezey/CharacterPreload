extends SceneTree
class FakeLoader:
	var installed = []
	func installScriptExtension(p):
		installed.append(p)
func _touch(p):
	var f = File.new(); f.open(p, File.WRITE); f.store_string("x"); f.close()
func _initialize():
	var d = Directory.new()
	d.make_dir_recursive("user://char_cache"); d.make_dir_recursive("user://char_preload")
	_touch("user://char_cache/good.pck"); _touch("user://char_cache/bad.pck"); _touch("user://keepme.pck")
	var f = File.new(); f.open("user://char_preload/broken.json", File.WRITE)
	f.store_string(JSON.print({"user://char_cache/bad.pck": "F-x__Bad", "user://char_cache/../keepme.pck": "evil", "res://icon2.png": "evil2", "user://char_cache/missing.pck": "gone"}))
	f.close()
	var fake = FakeLoader.new()
	load("res://_CharPreload/ModMain.gd").new(fake)
	var ok = not d.file_exists("user://char_cache/bad.pck") and d.file_exists("user://char_cache/good.pck") and d.file_exists("user://keepme.pck") and not d.file_exists("user://char_preload/broken.json") and fake.installed.size() == 2
	print("bad gone: ", not d.file_exists("user://char_cache/bad.pck"), "  good kept: ", d.file_exists("user://char_cache/good.pck"), "  outside path untouched: ", d.file_exists("user://keepme.pck"), "  list cleared: ", not d.file_exists("user://char_preload/broken.json"), "  scripts installed: ", fake.installed)
	print("CLEAN RESULT ", "PASS" if ok else "FAIL")
	print("USERDIR ", OS.get_user_data_dir())
	quit()

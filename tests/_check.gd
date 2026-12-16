extends SceneTree

# same steps as ModLoader.installScriptExtension
func _extend(path):
	var s = ResourceLoader.load(path)
	if not (s is Script):
		print("CHECK FAIL load ", path)
		return false
	if not s.can_instance():
		print("CHECK FAIL compile ", path)
		return false
	var inst = s.new()
	if inst is Node:
		inst.free()
	s.take_over_path(s.get_base_script().resource_path)
	print("CHECK OK ", path, " extends ", s.get_base_script().resource_path)
	return true

func _initialize():
	var ok = true
	for p in ["res://ui/CSS/CharacterSelect.gd", "res://SoupModOptions/ModOptions.gd", "res://_CharPreload/ModMain.gd"]:
		var s = load(p)
		var good = s != null and s.can_instance()
		print("CHECK ", "OK " if good else "FAIL ", p)
		ok = ok and good
	# other mods that extend the same scripts go first when run_tests.py found them
	var f = File.new()
	for p in ["res://YourOnlySelect/CharacterSelect.gd", "res://_tri_char_codex/CharSelect.gd", "res://_CharPreload/CharacterSelect.gd",
			"res://YourOnlySelect/ModOptions.gd", "res://_CharPreload/ModOptions.gd"]:
		if not p.begins_with("res://_CharPreload/") and not f.file_exists(p):
			print("CHECK skip (not installed) ", p)
			continue
		ok = _extend(p) and ok
	print("CHECK RESULT ", "PASS" if ok else "FAIL")
	quit()

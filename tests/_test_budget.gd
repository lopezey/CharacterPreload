extends SceneTree
const GB = 1073741824
var cs
var step = 0
var t = 0.0
var fails = []
func check(cond, msg):
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond: fails.append(msg)
func starts(c):
	var out = []
	for e in c.events:
		if e[0] == "start": out.append(e[1])
	return out
func btn(i):
	var b = Node.new(); b.name = "B" + str(i); b.set_meta("i", i); return b
func make():
	var c = load("res://_test_budget_cs.gd").new()
	c._pl_main_tid = OS.get_thread_caller_id()
	c.loadingLabel = Label.new()
	c.loaded_mods = true
	for i in 8:
		c.charList.append(["Char" + str(i), "res://_Fake" + str(i) + "/c.tscn", ""])
		c.name_to_index["F" + str(i)] = i
	return c
func _stex(path, w, h):
	# only bytes 4-9 (width, custom width, height) matter to the estimate
	var f = File.new(); f.open(path, File.WRITE)
	f.store_buffer("GDST".to_ascii()); f.store_16(w); f.store_16(0); f.store_16(h); f.store_16(0)
	f.store_buffer(PoolByteArray([0, 0, 0, 0, 0, 0, 0, 0])); f.close()
func _make_fake_cache():
	var d = Directory.new(); d.make_dir_recursive("user://fake")
	_stex("user://fake/a.stex", 4000, 2000)
	_stex("user://fake/b.stex", 300, 100)
	var f = File.new(); f.open("user://fake/s.sample", File.WRITE)
	var snd = PoolByteArray(); snd.resize(12345); f.store_buffer(snd); f.close()
	var p = PCKPacker.new()
	p.pck_start("user://fake/cache.pck")
	p.add_file("res://.import/a.png-123.stex", "user://fake/a.stex")
	p.add_file("res://.import/b.png-456.stex", "user://fake/b.stex")
	p.add_file("res://.import/hit.wav-789.sample", "user://fake/s.sample")
	p.add_file("res://_Fake0/character/Fake.tscn", "user://fake/s.sample")
	p.flush()
	return "user://fake/cache.pck"
func _initialize():
	# 1. size estimate of a cache built the way the game builds them (PCKPacker)
	var est = load("res://_test_budget_cs.gd").new()
	var pck = _make_fake_cache()
	# 4000x2000 + 300x100 textures as RGBA, plus 12345 bytes of audio
	var full = 4000 * 2000 * 4 + 300 * 100 * 4 + 12345
	# cap 1024: 4000x2000 halves twice to 1000x500; 300x100 is under the cap
	var capped = 1000 * 500 * 4 + 300 * 100 * 4 + 12345
	check(est._pl_pck_cost(pck, 0) == full, "estimate, no cap: " + str(est._pl_pck_cost(pck, 0)) + " (want " + str(full) + ")")
	check(est._pl_pck_cost(pck, 1024) == capped, "estimate with a 1024 px texture cap: " + str(est._pl_pck_cost(pck, 1024)) + " (want " + str(capped) + ")")
	check(est._pl_pck_cost("user://nope.pck", 0) == -1, "missing cache gives -1")
	est.free()
	# 2. budget: all mode, 2.5 GB
	Directory.new().remove("user://char_preload/history.json")
	var ml = root.get_node("ModLoader")
	if ml.has_meta("char_preload_spent"): ml.remove_meta("char_preload_spent")
	cs = make()
	cs.mode_override = 1
	cs._pl_queue_preloads()
func _idle(delta):
	t += delta
	match step:
		0:
			if cs.loads_settled():
				var s = starts(cs)
				print("  loaded: ", s)
				check(s == [0, 1, 4], "fills the budget: 1 GB + 1 GB + 0.25 GB, skips uncached and what doesn't fit")
				check(abs(cs._pl_spent_bytes() - 2.25 * GB) < 1, "spent 2.25 GB")
				# a click still loads even over budget, and counts toward it
				cs.events.clear()
				cs.start_char_load(6, false, btn(6))
				step = 1; t = 0
		1:
			if cs.loads_settled():
				check(starts(cs) == [6], "a click loads regardless of the budget")
				check(abs(cs._pl_spent_bytes() - 3.25 * GB) < 1, "the click counts toward the budget")
				# a new character select screen in the same session remembers what is loaded
				if cs.loadThread != null and cs.loadThread.is_active(): cs.loadThread.wait_to_finish()
				var cs2 = make()
				cs2.mode_override = 1
				cs2.budget_gb = 4.0
				cs2._pl_queue_preloads()
				cs = cs2
				step = 2; t = 0
		2:
			if cs.loads_settled():
				var s = starts(cs)
				print("  second screen loaded: ", s)
				check(s == [6, 0, 1, 4], "next screen reloads what's already counted for free and adds nothing past 4 GB, got " + str(s))
				if cs.loadThread != null and cs.loadThread.is_active(): cs.loadThread.wait_to_finish()
				Directory.new().remove("user://char_preload/history.json")
				print("TEST RESULT ", "PASS" if fails.empty() else "FAIL " + str(fails))
				quit(); step = 99
	if t > 10 and step != 99:
		print("TEST RESULT FAIL timeout at step ", step); quit(); step = 99

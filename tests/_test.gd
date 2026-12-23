extends SceneTree
var cs
var step = 0
var t = 0.0
var fails = []
var label_starts_on_worker = 0
func check(cond, msg):
	print(("  ok   " if cond else "  FAIL ") + msg)
	if not cond: fails.append(msg)
func btn(i):
	var b = Node.new(); b.name = "B" + str(i); b.set_meta("i", i); return b
func starts():
	var out = []
	for e in cs.events:
		if e[0] == "start": out.append(e[1])
	return out
func _initialize():
	cs = load("res://_test_cs.gd").new()
	cs.loaded_mods = true
	cs._pl_main_tid = OS.get_thread_caller_id()
	cs.loadingLabel = Label.new()
	for i in 8:
		cs.charList.append(["Char" + str(i), "res://_Fake" + str(i) + "/c.tscn", ""])
		cs.name_to_index["F" + str(i)] = i
	# history: 3 most, then 1, then 5, then 0; 6 and 7 never picked
	var picks = []
	for k in [0, 5, 5, 1, 1, 1, 3, 3, 3, 3]:
		picks.append(cs._pl_key(k))
	cs._pl_write_json(cs.PL_HISTORY, {"picks": picks})
	print("ranked: ", cs._pl_ranked_keys())
	cs.loadingText = "Idle"
	cs._pl_queue_preloads()
func _idle(delta):
	t += delta
	match step:
		0:
			# while the first background job runs, the UI must not be locked
			if t > 0.06 and not cs.events.empty():
				OS.delay_msec(20) # past the load's own label text
				cs._process(0.016)
				check(cs._pl_bg_running, "a background job is running")
				check(not cs.currentlyLoading, "buttons stay clickable during a background load")
				check(cs.loadingText == "Idle", "label text kept during background load (got '" + cs.loadingText + "')")
				# user clicks char 6 (not preloaded) and char 1 (queued in background)
				cs.loadingText = "Loading Char6 scene..."
				cs.start_char_load(6, false, btn(6))
				check(cs.currentlyLoading, "a click locks the buttons like the game does")
				step = 1; t = 0
		1:
			if cs.loads_settled():
				var s = starts()
				print("  load order: ", s)
				check(s.size() == 5, "4 preloads + 1 pick ran, each once")
				check(s[0] == 3 and s[1] == 6, "the pick ran right after the job that was already running")
				check(s.slice(2, 4) == [1, 5, 0], "rest of the preloads in usual order")
				var sel = []
				for e in cs.events:
					if e[0] == "selected": sel.append(e[1])
				check(sel == [6], "only the clicked character got selected")
				check(not cs.currentlyLoading, "buttons unlocked when all loads finished")
				check(cs.loadingLabel.percent_visible >= 0.99, "label shown for the pick, untouched by preloads")
				check(cs._pl_unfinished == 0 and cs._load_finishes_pending == 0, "no background finishes left over")
				var h = cs._pl_read_json(cs.PL_HISTORY, {}).get("picks", [])
				check(h.size() == 11 and h[10] == cs._pl_key(6), "pick of char 6 recorded in history")
				# click a preloaded character: should be instant (already loaded)
				cs.events.clear()
				cs.start_char_load(3, false, btn(3))
				step = 2; t = 0
		2:
			if cs.loads_settled():
				check(t < 0.5, "already-preloaded character selected without a reload (%.2fs)" % t)
				# cancel: queue everything, then cancel while the first one runs
				cs.events.clear()
				cs.loadedChars.clear()
				cs.mode_override = 1
				cs._pl_queue_preloads()
				step = 3; t = 0
		3:
			if t > 0.05:
				cs._pl_cancel_bg()
				step = 4; t = 0
		4:
			if cs.loads_settled():
				check(starts().size() == 1, "cancel drops queued preloads, only the running one finishes (ran " + str(starts().size()) + ")")
				check(t < 0.4, "load thread free again quickly after cancel (%.2fs)" % t)
				# replay/online style load (no button) cancels background work first
				cs.events.clear()
				cs.loadedChars.clear()
				cs._pl_queue_preloads()
				step = 5; t = 0
		5:
			if t > 0.05:
				cs.start_char_load(2)
				step = 6; t = 0
		6:
			if cs.loads_settled():
				var s = starts()
				check(s.size() == 2 and s[1] == 2, "replay load runs right after the current job with preloads dropped, got " + str(s))
				# the game numbers each click: a load whose click was replaced must not be selected
				cs.events.clear()
				cs.loadedChars.clear()
				cs._selection_request = 2
				cs.callv("start_char_load", [4, false, btn(4), 1])
				cs.callv("start_char_load", [5, false, btn(5), 2])
				step = 7; t = 0
		7:
			if cs.loads_settled():
				var sel = []
				for e in cs.events:
					if e[0] == "selected": sel.append(e[1])
				check(starts() == [4, 5] and sel == [5], "takes the game's click number and selects only the newest click, got " + str(sel))
				if cs.loadThread != null:
					cs.loadThread.wait_to_finish()
				print("TEST RESULT ", "PASS" if fails.empty() else "FAIL " + str(fails))
				var d = Directory.new()
				d.remove(cs.PL_HISTORY)
				d.remove(cs.PL_DIR)
				quit()
				step = 99
	if t > 10 and step != 99:
		print("TEST RESULT FAIL timeout at step ", step, " events ", cs.events)
		quit()
		step = 99
	return false

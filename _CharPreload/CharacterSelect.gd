extends "res://ui/CSS/CharacterSelect.gd"

# Character Preload
#
# While the character select screen is open, loads the custom characters you
# usually pick on the game's own load thread, so clicking one is as fast as a
# base character. Your clicks always go ahead of background loads, and
# background loads are dropped before anything that waits on the load thread
# (starting a match, online lock-in, replays, leaving the screen, quitting).
#
# Also notes which caches the game flags as broken; ModMain deletes those at the
# next launch, before they are mounted.

const PL_PAGE = "CharPreload"
const PL_DIR = "user://char_preload"
const PL_HISTORY = "user://char_preload/history.json"
const PL_BROKEN = "user://char_preload/broken.json"
const PL_HISTORY_MAX = 60
const PL_DECAY = 0.92 # how fast old picks stop counting
const PL_BG = "char_preload_bg" # marks a background job in _load_queue

var _pl_lock = Mutex.new()
var _pl_main_tid = -1
var _pl_started = false # this visit's background loads were queued
var _pl_bg_running = false # the load thread is on a background job
var _pl_fg_running = false # the load thread is on a job someone waits for
var _pl_unfinished = 0 # loads done on the load thread that the main thread still has to finish
var _pl_hold_text = "" # loading label text to keep while background jobs run
var _pl_quiet = false
var _pl_broken_seen = {}

# Memory budget. Loaded characters stay in video memory until the game closes
# (all of yours together are ~11 GB of textures), so background loads stop once
# this session's loaded characters reach the limit.
const PL_GB = 1073741824
const PL_SPENT_META = "char_preload_spent" # on ModLoader: lasts the whole session
var _pl_budget = 3 * PL_GB
var _pl_tex_cap = 0
var _pl_n_loaded = 0
var _pl_n_over = 0
var _pl_n_uncached = 0

# A load needs the main thread to keep running frames, so the main thread must
# never sit waiting for a load that is still running: the game froze when it did
# (Back button or closing the window during a background load).
const PL_QUIT_TIMEOUT = 20.0
var _pl_parked_thread = null # load thread finishing on its own while this screen is away
var _pl_quit_app = false # the window was closed during a load: quit once it is done
var _pl_quit_wait = 0.0
var _pl_quit_call = [] # the quit button's own handler, when that is what we're holding back


func _ready():
	_pl_main_tid = OS.get_thread_caller_id()


func _enter_tree():
	_pl_unpark()
	call_deferred("_pl_take_quit_button")


# The main menu's quit button closes the game at once, which waits for the load
# thread: after Back during a load, let that load finish first.
func _pl_take_quit_button():
	if not is_inside_tree() or owner == null:
		return
	var button = owner.get_node_or_null("%QuitProgramButton")
	if button == null:
		return
	for c in button.get_signal_connection_list("pressed"):
		if c.method == "_on_quit_program_button_pressed" and c.target != self:
			button.disconnect("pressed", c.target, c.method)
			button.connect("pressed", self, "_pl_quit_button_pressed", [c.target, c.method])


func _pl_quit_button_pressed(target, method):
	_pl_cancel_bg()
	if _pl_worker_busy():
		_pl_quit_call = [target, method]
		_pl_quit_app = true
		_pl_quit_wait = 0.0
	else:
		target.call(method)


func _process(delta):
	if _pl_main_tid == -1:
		_pl_main_tid = OS.get_thread_caller_id()
	if _pl_quit_app:
		_pl_quit_wait += delta
		if not _pl_worker_busy() or _pl_quit_wait > PL_QUIT_TIMEOUT:
			_pl_quit_app = false
			_pl_quit_app_now()
		return
	if not loaded_mods:
		return
	if buffer_go:
		_pl_wait_worker() # the game's own _process is about to wait for it
	if not is_visible_in_tree() or _pl_online():
		if _pl_started:
			_pl_cancel_bg()
			_pl_started = false
		return
	if _pl_bg_running:
		# a background load writes its own progress into the label: keep ours
		loadingText = _pl_hold_text
		if loadingLabel != null:
			loadingLabel.text = _pl_hold_text
		# and it must not lock the buttons unless a pick is waiting behind it
		if not _pl_user_waiting():
			currentlyLoading = false
	if not _pl_started and createdButtons and not _buttons_dirty and not _create_buttons_queued and buttons.size() > 0:
		_pl_started = true
		_pl_queue_preloads()


func _notification(what):
	if what == NOTIFICATION_WM_QUIT_REQUEST:
		_pl_cancel_bg()
		# closing waits for the load thread: let the running load finish first
		if _pl_worker_busy() and not _pl_quit_app:
			Engine.get_main_loop().set_auto_accept_quit(false)
			_pl_quit_app = true
			_pl_quit_wait = 0.0


# Runs before the game's _exit_tree, which waits for the load thread. Global.reload
# (the Back button) takes this screen out and keeps it for the next visit, so a
# running load can finish on its own instead; the thread is taken back on return.
func _exit_tree():
	_pl_cancel_bg()
	if _pl_worker_busy() and _pl_kept_by_reload():
		_pl_parked_thread = loadThread
		loadThread = null
	else:
		_pl_wait_worker()


# For the waits that can't be put off. The load thread hands its textures to the main
# thread, so the main thread has to keep taking them or both sides wait forever.
func _pl_wait_worker():
	var from = OS.get_ticks_msec()
	while _pl_worker_busy() and OS.get_ticks_msec() - from < PL_QUIT_TIMEOUT * 1000:
		VisualServer.force_sync()
		OS.delay_msec(1)


func _pl_kept_by_reload():
	return "reloading" in Global and Global.reloading \
			and "character_select_node" in Global and Global.character_select_node == self


func _pl_unpark():
	if _pl_parked_thread != null and loadThread == null:
		loadThread = _pl_parked_thread
		_pl_parked_thread = null


func _pl_worker_busy():
	_pl_lock.lock()
	var busy = loadThread != null and loadThread.is_active() and not _load_worker_done
	_pl_lock.unlock()
	return busy


func _pl_quit_app_now():
	if _pl_quit_call.size() == 2 and is_instance_valid(_pl_quit_call[0]):
		_pl_quit_call[0].call(_pl_quit_call[1])
		return
	Engine.get_main_loop().quit()


# A background load that just started marks the game as loading until our next
# frame, and the game ignores clicks while that is set.
func _on_button_pressed(button):
	if _pl_bg_running and not _pl_user_waiting():
		currentlyLoading = false
	._on_button_pressed(button)


## Load queue ##

# Same as the game's, but a pick goes ahead of background jobs, and the queue is
# locked because the main thread now also removes jobs from it.
# request is the game's number for this click: it ignores a load whose click was replaced by a newer one.
func start_char_load(index, hideName = false, button = null, request = -1):
	if button == null:
		# replays and online loads wait for the whole queue to settle
		_pl_cancel_bg()
	_pl_lock.lock()
	_pl_drop_bg_locked(index)
	var at = _load_queue.size()
	for i in _load_queue.size():
		if _pl_is_bg(_load_queue[i]):
			at = i
			break
	_load_queue.insert(at, [index, hideName, button, request])
	if button != null and OS.get_thread_caller_id() == _pl_main_tid:
		currentlyLoading = true
		_pl_hold_text = loadingText
	_pl_lock.unlock()
	_pl_ensure_worker()


func _pl_ensure_worker():
	_pl_unpark()
	_pl_lock.lock()
	if loadThread != null and loadThread.is_active() and not _load_worker_done:
		_pl_lock.unlock()
		return
	_load_worker_done = false
	_pl_lock.unlock()
	if loadThread != null and loadThread.is_active():
		loadThread.wait_to_finish()
	if CHAR_LOAD_THREAD:
		loadThread = Thread.new()
		loadThread.start(self, "_load_queue_worker", null)
	else:
		_load_queue_worker(null)


func loads_settled():
	_pl_lock.lock()
	var settled = _load_queue.size() == 0 and _load_worker_done \
			and _load_finishes_pending == 0 and _pl_unfinished == 0
	_pl_lock.unlock()
	return settled


func _load_queue_worker(_unused = null):
	while true:
		_pl_lock.lock()
		if _load_queue.size() == 0:
			_loaded_char_packed = null
			_load_worker_done = true
			_pl_bg_running = false
			_pl_fg_running = false
			_pl_lock.unlock()
			_pl_report()
			return
		var job = _load_queue.pop_front()
		var bg = _pl_is_bg(job)
		if bg and not _pl_bg_running:
			_pl_hold_text = loadingText
		_pl_bg_running = bg
		_pl_fg_running = not bg
		_pl_lock.unlock()

		var fighter = _pl_fighter_name(job[0])
		var cost = -1
		if bg:
			# only characters with a cache, and only what fits in the budget
			cost = _pl_job_cost(job[0])
			if cost < 0:
				_pl_n_uncached += 1
				continue
			if _pl_spent_bytes() + _pl_extra_cost(fighter, cost) > _pl_budget:
				_pl_n_over += 1
				continue

		# only prepares it: buttons and the loaded list are the main thread's job
		var miss = _prepare_list_char(job[0], job[1])
		var capped = _loaded_char_capped
		var loaded_scene = null
		if miss == []:
			loaded_scene = _instance_loaded_char(_loaded_char_packed, _loaded_char_path, curFighter)
		_pl_lock.lock()
		_pl_unfinished += 1
		_pl_lock.unlock()
		call_deferred("_pl_finish_job", bg, job[2], miss, loaded_scene, _loaded_char_path, curFighter, capped, -1 if bg else job[3])
		if miss == []:
			if bg:
				_pl_n_loaded += 1
			else:
				cost = _pl_job_cost(job[0]) # a pick counts toward the budget too
			_pl_add_spent(fighter, cost)


# Main thread. The game's _finish_char_load takes one off _load_finishes_pending,
# so it's added here: the load thread must not change that count at the same time.
func _pl_finish_job(bg, button, miss, loaded_scene, char_path, fighter, capped, request):
	_load_finishes_pending += 1
	_pl_quiet = bg
	_finish_char_load(button, miss, loaded_scene, char_path, fighter, capped, request)
	_pl_quiet = false
	_pl_lock.lock()
	_pl_unfinished -= 1
	_pl_lock.unlock()
	if bg:
		loadingText = _pl_hold_text
	elif button != null and miss == []:
		_pl_record_pick(fighter)
	if _pl_user_waiting():
		currentlyLoading = true


## Keep background loads off the loading label ##

func _pl_on_bg_worker():
	return _pl_bg_running and OS.get_thread_caller_id() != _pl_main_tid


func loadingLabel_start():
	if _pl_on_bg_worker():
		return
	.loadingLabel_start()


func loadingLabel_stop():
	if _pl_on_bg_worker():
		return
	.loadingLabel_stop()


func loadingLabel_vanish():
	if _pl_quiet or _pl_on_bg_worker():
		return
	.loadingLabel_vanish()


## Drop background jobs before anything waits on the load thread ##

func quit():
	_pl_cancel_bg()
	.quit()


func go():
	_pl_cancel_bg()
	.go()


func net_startMatch():
	_pl_cancel_bg()
	.net_startMatch()


func _on_css_packet_received(packet_name):
	_pl_cancel_bg()
	._on_css_packet_received(packet_name)


func _on_network_match_locked_in(match_data):
	_pl_cancel_bg()
	_pl_wait_worker()
	._on_network_match_locked_in(match_data)


func _pl_is_bg(job):
	return job.size() > 3 and typeof(job[3]) == TYPE_STRING and job[3] == PL_BG


func _pl_drop_bg_locked(index):
	for i in range(_load_queue.size() - 1, -1, -1):
		if _pl_is_bg(_load_queue[i]) and _load_queue[i][0] == index:
			_load_queue.remove(i)


func _pl_cancel_bg():
	_pl_lock.lock()
	for i in range(_load_queue.size() - 1, -1, -1):
		if _pl_is_bg(_load_queue[i]):
			_load_queue.remove(i)
	_pl_lock.unlock()


# Online, lock-in and the host's GO wait on the load thread, so a background
# load there would stall them: no preloading in online matches.
func _pl_online():
	return Network.multiplayer_active or SteamLobby.LOBBY_ID != 0


func _pl_user_waiting():
	_pl_lock.lock()
	var waiting = _pl_fg_running
	if not waiting:
		for job in _load_queue:
			if not _pl_is_bg(job):
				waiting = true
				break
	_pl_lock.unlock()
	return waiting


## What to preload ##

func _pl_queue_preloads():
	var mode = int(_pl_setting("mode", 0)) # 0 usual, 1 all that fit, 2 off
	if mode == 2 or charList.empty():
		return
	_pl_budget = int(clamp(float(_pl_setting("budget_gb", 3)), 0.5, 64.0) * PL_GB)
	_pl_tex_cap = 0
	if "texture_cap" in Global:
		_pl_tex_cap = max(0, int(Global.texture_cap))
	var key_to_index = {}
	for i in charList.size():
		key_to_index[_pl_key(i)] = i
	var order = []
	for key in _pl_ranked_keys():
		if key_to_index.has(key):
			order.append(key_to_index[key])
	if mode == 0:
		var count = int(clamp(int(_pl_setting("count", 6)), 1, 30))
		while order.size() > count:
			order.pop_back()
	else:
		for i in charList.size():
			if not (i in order):
				order.append(i)
	var queued = 0
	_pl_lock.lock()
	var in_queue = {}
	for job in _load_queue:
		in_queue[job[0]] = true
	for i in order:
		var fighter = _pl_fighter_name(i)
		if in_queue.has(i) or fighter in loadedChars or errorMessage.has(fighter):
			continue
		_load_queue.append([i, true, null, PL_BG])
		queued += 1
	_pl_lock.unlock()
	if queued > 0:
		print("CharPreload: preloading ", queued, " characters")
		_pl_ensure_worker()


# Same name the game builds in update_fighter_vars, without touching the cur*
# vars the load thread uses.
func _pl_fighter_name(index):
	var path = charList[index][1]
	var folder = "res://" + path.split("://")[1].split("/")[0]
	return str("F-" + str(folder_to_hash(folder)) + "__" + charList[index][0]).validate_node_name()


# Survives mod updates (the fighter name has the mod's hash in it).
func _pl_key(index):
	return str(charList[index][1]) + "|" + str(charList[index][0])


func _pl_ranked_keys():
	var picks = _pl_read_json(PL_HISTORY, {}).get("picks", [])
	if typeof(picks) != TYPE_ARRAY:
		return []
	var score = {}
	var n = picks.size()
	for i in n:
		var key = str(picks[i])
		score[key] = score.get(key, 0.0) + pow(PL_DECAY, n - 1 - i)
	var keys = score.keys()
	var ranked = []
	for key in keys:
		ranked.append([score[key], key])
	ranked.sort_custom(self, "_pl_by_score")
	var out = []
	for r in ranked:
		out.append(r[1])
	return out


func _pl_by_score(a, b):
	return a[0] > b[0]


func _pl_record_pick(fighter):
	if not name_to_index.has(fighter):
		return
	var data = _pl_read_json(PL_HISTORY, {})
	var picks = data.get("picks", [])
	if typeof(picks) != TYPE_ARRAY:
		picks = []
	picks.append(_pl_key(name_to_index[fighter]))
	while picks.size() > PL_HISTORY_MAX:
		picks.pop_front()
	data["picks"] = picks
	_pl_write_json(PL_HISTORY, data)


## Memory budget ##

# Bytes a character takes once loaded: its textures decoded to RGBA (shrunk by
# the game's texture cap like _decode_texture_batch does) plus its audio,
# read from the headers in its cache file. -1 if it has no cache yet.
func _pl_job_cost(index):
	var path = _pl_cache_path(_pl_fighter_name(index))
	if path == "":
		return -1
	return _pl_pck_cost(path, _pl_tex_cap)


func _pl_pck_cost(path, cap):
	var f = File.new()
	if not f.file_exists(path) or f.open(path, File.READ) != OK:
		return -1
	if f.get_len() < 88 or f.get_buffer(4).get_string_from_ascii() != "GDPC":
		f.close()
		return -1
	f.seek(84) # magic, 4 version ints, 16 reserved ints
	var count = f.get_32()
	var stex = []
	var cost = 0
	for _i in count:
		var name = f.get_buffer(f.get_32())
		while name.size() > 0 and name[name.size() - 1] == 0:
			name.resize(name.size() - 1)
		var file_name = name.get_string_from_utf8()
		var offset = f.get_64()
		var size = f.get_64()
		f.get_buffer(16) # md5
		if file_name.ends_with(".stex"):
			stex.append(offset)
		elif file_name.ends_with(".sample") or file_name.ends_with(".oggstr") or file_name.ends_with(".mp3str"):
			cost += size
	for offset in stex:
		f.seek(offset + 4)
		var w = f.get_16()
		f.get_16()
		var h = f.get_16()
		if cap > 0:
			while max(w, h) > cap and min(w, h) > 1:
				w = max(int(w / 2), 1)
				h = max(int(h / 2), 1)
		cost += w * h * 4
	f.close()
	return cost


func _pl_spent():
	if not ModLoader.has_meta(PL_SPENT_META):
		ModLoader.set_meta(PL_SPENT_META, {})
	return ModLoader.get_meta(PL_SPENT_META)


func _pl_spent_bytes():
	_pl_lock.lock()
	var total = 0
	var spent = _pl_spent()
	for k in spent:
		total += spent[k]
	_pl_lock.unlock()
	return total


# A character already loaded this session costs nothing more.
func _pl_extra_cost(fighter, cost):
	_pl_lock.lock()
	var counted = _pl_spent().has(fighter)
	_pl_lock.unlock()
	return 0 if counted else cost


func _pl_add_spent(fighter, cost):
	if cost < 0:
		return
	_pl_lock.lock()
	_pl_spent()[fighter] = cost
	_pl_lock.unlock()


func _pl_report():
	if _pl_n_loaded + _pl_n_over + _pl_n_uncached == 0:
		return
	print("CharPreload: preloaded ", _pl_n_loaded, ", skipped ", _pl_n_over, " over the ",
			stepify(float(_pl_budget) / PL_GB, 0.1), " GB limit and ", _pl_n_uncached,
			" never loaded before; this session's characters use ",
			stepify(float(_pl_spent_bytes()) / PL_GB, 0.01), " GB")
	_pl_n_loaded = 0
	_pl_n_over = 0
	_pl_n_uncached = 0


## Broken caches ##

func _update_import_warning():
	._update_import_warning()
	_pl_note_broken()


# Remembers the cache of every character in the game's "[!] Broken imports"
# warning; ModMain deletes them at the next launch.
func _pl_note_broken():
	if importWarnings.empty() and errorMessage.empty():
		return
	if not _pl_setting("clean_broken", true):
		return
	var fighters = importWarnings.keys() + errorMessage.keys()
	var data = null
	for fighter in fighters:
		if _pl_broken_seen.has(fighter):
			continue
		_pl_broken_seen[fighter] = true
		var path = _pl_cache_path(fighter)
		if path == "":
			continue
		if data == null:
			data = _pl_read_json(PL_BROKEN, {})
		data[path] = str(fighter)
	if data != null:
		_pl_write_json(PL_BROKEN, data)


func _pl_cache_path(fighter):
	var folder = name_to_folder.get(fighter, "")
	if folder == "" or folder == null:
		return ""
	var md = ModLoader._readMetadata(folder + "/_metadata")
	if typeof(md) != TYPE_DICTIONARY or not md.has("name") or not md.has("author"):
		return ""
	if charPackages.has(md.name):
		return str(charPackages[md.name])
	return "user://char_cache/" + _char_cache_name(md, str(folder_to_hash(folder)))


## Helpers ##

func _pl_setting(key, default):
	var tree = get_tree()
	if tree == null:
		return default
	var mo = tree.get_root().get_node_or_null("Main/ModOptions")
	if mo == null or not ("menu" in mo) or mo.menu == null or not mo.menu.menus.has(PL_PAGE):
		return default
	var values = mo.menu.menus[PL_PAGE].current_values
	if typeof(values) != TYPE_DICTIONARY or not values.has(key):
		return default
	return values[key]


func _pl_read_json(path, fallback):
	var f = File.new()
	if not f.file_exists(path) or f.open(path, File.READ) != OK:
		return fallback
	var parsed = JSON.parse(f.get_as_text())
	f.close()
	if parsed.error != OK or typeof(parsed.result) != typeof(fallback):
		return fallback
	return parsed.result


func _pl_write_json(path, data):
	var dir = Directory.new()
	if not dir.dir_exists(PL_DIR):
		dir.make_dir_recursive(PL_DIR)
	var f = File.new()
	if f.open(path, File.WRITE) == OK:
		f.store_string(JSON.print(data))
		f.close()

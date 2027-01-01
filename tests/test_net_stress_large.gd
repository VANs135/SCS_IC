extends SceneTree

## 铁幕联机大规模对局压力基线：任意 10.x 剧本（默认 10.1）量每步开销、
## 快照/视图大小、committed 字节与落盘量。

const SessionScript = preload("res://scripts/net/match_session.gd")
const StoreScript = preload("res://scripts/net/match_store.gd")
const Proto = preload("res://scripts/net/protocol.gd")

var _steps := 20
var _scenario := "10.1"
var _use_store := false


func _init() -> void:
	for raw in OS.get_cmdline_user_args():
		var arg := str(raw)
		if arg.begins_with("--steps="):
			_steps = maxi(1, int(arg.trim_prefix("--steps=")))
		elif arg.begins_with("--scenario="):
			_scenario = arg.trim_prefix("--scenario=")
		elif arg == "--store":
			_use_store = true
	call_deferred("_run")


func _run() -> void:
	print("IC STRESS_LARGE scenario=%s steps=%d store=%s" % [
		_scenario, _steps, str(_use_store)])
	var st := GameState.new()
	var seed_value := 1001 + int(_scenario.replace("10.", "")) * 100
	var loaded: bool = st.load_work("iron-curtain", _scenario, seed_value)
	print("CASE iron-curtain %s loaded=%s units=%d active=%s phase=%s setup=%s" % [
		_scenario, str(loaded), st.unit_defs.size(), str(st.active_side),
		str(st.phase_key()), str(st.setup_active)])
	if not loaded:
		quit(1)
		return
	# 压测直接跳到战争期移动阶段，避开初设/增援待选；不改变数量与规则本身。
	st.setup_active = false
	st.finish_reinforcement_decisions()
	if st.profile != null:
		st.profile.mode = "war"
		st.profile.war_turn = 1
	st.phase = GameState.Phase.MOVEMENT
	var side := str(st.active_side)
	var other := "wp" if side != "wp" else "nato"
	var session = SessionScript.new()
	var store = null
	if _use_store:
		store = StoreScript.new()
		store.setup("user://net_stress_ic", "m_%s_%d" % [
			_scenario.replace(".", "_"), int(Time.get_ticks_usec())])
	var started: Dictionary = session.setup_new(st, {"a": side, "b": other}, store,
		"iron-curtain", _scenario)
	if not bool(started.get("ok", false)):
		print("SETUP_FAIL ", str(started))
		quit(1)
		return
	for i in 30:
		st.push_undo("stress", str(st.active_side))
	var snap: Dictionary = session.snapshot()
	var snap_text := JSON.stringify(snap)
	var view_a: Dictionary = session.view_for("a")
	var view_text := JSON.stringify(view_a)
	var undo_bounded := st.undo_stack.size() <= st.UNDO_LIMIT
	var undo_in_snap := (snap.get("state", {}) as Dictionary).has("undo_stack") \
		or snap_text.contains("\"undo_stack\"")
	print("  SIZE snapshot=%d viewA=%d viewB=%d" % [
		snap_text.length(), view_text.length(),
		JSON.stringify(session.view_for("b")).length()])
	print("  BOUNDS undo_in_snapshot=%s undo_limit=%d undo_size=%d log_window=%d" % [
		str(undo_in_snap), st.UNDO_LIMIT, st.undo_stack.size(), st.log_lines.size()])
	if undo_in_snap or not undo_bounded:
		print("BOUNDS_FAIL")
		quit(1)
		return
	for raw_seat in session.seats.keys():
		var sid := str(raw_seat)
		session.mark_slim(sid)
		session.mark_delta(sid)
		session.note_welcome(sid, session.view_for(sid))
	var drive_uid := ""
	for raw_uid in st.unit_state.keys():
		if str((st.unit_state[raw_uid] as Dictionary).get("hex", "")) != "":
			drive_uid = str(raw_uid)
			break
	if drive_uid == "":
		for raw_uid in st.unit_defs.keys():
			drive_uid = str(raw_uid)
			break
	var total_usec := 0
	var total_bytes := 0
	var max_bytes := 0
	var ok_n := 0
	var fail_n := 0
	for i in _steps:
		var cmd := Proto.make_command("a", Proto.new_command_id(), session.seq,
			"finish_move", {"unitIds": [drive_uid]})
		var t := Time.get_ticks_usec()
		var r: Dictionary = session.submit(cmd)
		total_usec += Time.get_ticks_usec() - t
		if bool(r.get("ok", false)):
			ok_n += 1
			for seat in (r.get("messages", {}) as Dictionary):
				var n := JSON.stringify((r.get("messages", {}) as Dictionary)[seat]).length()
				total_bytes += n
				if n > max_bytes:
					max_bytes = n
		else:
			fail_n += 1
			if fail_n <= 2:
				print("  CMD_FAIL code=", str(r.get("code", "")),
					" detail=", str(r.get("detail", "")))
			break
	print("  CMD steps_ok=%d fail=%d avg_ms=%.2f total_ms=%.2f avg_msg_chars=%d max_msg_chars=%d" % [
		ok_n, fail_n, float(total_usec) / 1000.0 / maxi(1, ok_n),
		float(total_usec) / 1000.0,
		total_bytes / maxi(1, ok_n), max_bytes])
	if _use_store and store != null:
		store.close_log()
		var log_bytes := FileAccess.get_file_as_bytes(store.log_path()).size() \
			if FileAccess.file_exists(store.log_path()) else 0
		print("  STORE log_bytes=%d bytes_per_step=%d" % [
			log_bytes, log_bytes / maxi(1, _steps)])
	quit(0)

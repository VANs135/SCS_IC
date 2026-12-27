extends SceneTree

## Iron Curtain 批次 4 review 修复 · Run-Up 面板验收（6.0e/f）：
##  - 堆在动 / 欠续掷骰时「宣布结束」按钮禁用，点了也被规则层拒绝（不能绕过续掷骰）；
##  - 续掷骰骰 1 → 6.0f 本方 Movement Phase 完成，自动过段换手（不用再点一次结束阶段）；
##  - 续掷骰继续 → 「宣布结束」可用，点后换手并推进 Run-Up 回合。
##  - 5.3b 增援窗（逐格手动选格）：Run-Up 接手时先停在增援阶段、增援窗开着（若当回合有增援批），
##    点「确认」后进移动阶段。
## 运行：godot --headless --path . --script tests/test_ic_runup_ui.gd

var fails := 0
var passes := 0


func check(label: String, got, want) -> void:
	if str(got) == str(want):
		passes += 1
	else:
		fails += 1
		print("FAIL  %s  got=%s want=%s" % [label, str(got), str(want)])


func check_true(label: String, cond: bool) -> void:
	check(label, cond, true)


func _init() -> void:
	call_deferred("_run")


## 把 state 的下一颗骰子钉成 want（1..6）：找一个首个 randi_range 结果等于 want 的种子。
func _force_roll(gs, want: int) -> void:
	for sd in range(1, 600):
		var probe := RandomNumberGenerator.new()
		probe.seed = sd
		if probe.randi_range(1, 6) == want:
			gs.rng.seed = sd
			return


func _movable(gs, side: String) -> Array:
	for raw in gs.unit_state:
		var uid := str(raw)
		if gs.unit_side(uid) != side or not gs.is_alive(uid):
			continue
		if gs.movement_block_reason(uid) != "":
			continue
		var start := str(gs.unit_state[uid].get("hex", ""))
		if start == "":
			continue
		var field: Dictionary = gs.walk_field(uid)
		var reach: Dictionary = field.get("dist", {})
		var best := ""
		for h in reach:
			var hx := str(h)
			if hx != start and gs.hexes.has(hx):
				best = hx
				break
		if best != "":
			return [uid, start, best]
	return []


func _run() -> void:
	var packed = load("res://main.tscn")
	var app = packed.instantiate()
	app.work_id = "iron-curtain"
	app.scenario_id = "10.1"
	app.game_mode = "SOLO"
	app.game_seed = 20261226
	root.add_child(app)
	await process_frame
	await process_frame
	await process_frame

	var gs = app.state
	check_true("app: 10.1 loaded", gs != null and gs.profile != null)
	check("app: 10.1 opens in run-up", str(gs.profile.get("mode")), "runup")
	# R3：Run-Up 回合序是增援 → 移动；增援窗开着时点「结束阶段」只结算增援段（按全部入场收尾），
	# 停在移动阶段开头，不连带结束移动阶段。
	for i in range(4):
		if gs.phase_key() == "movement":
			break
		app._on_action("end")
		await process_frame
	check("app: run-up movement phase open", gs.phase_key(), "movement")
	check("app: run-up first side is nato", str(gs.active_side), "nato")
	app._refresh()
	await process_frame
	check_true("ui: run-up window visible", app.runup_window.visible)
	check_true("ui: end button exists", app.runup_end_btn != null)
	if app.runup_end_btn == null:
		app.queue_free()
		await process_frame
		print("IC RUNUP UI  passes=%d  fails=%d" % [passes, fails])
		quit(1)
		return
	check("ui: declare enabled with no open stack", app.runup_end_btn.disabled, false)
	# 联机 UI 同单机：非行动席保留 Run-Up 窗控件但置灰，点击 no-op
	app.net_guest = {}
	app.local_side = "wp"
	app.runup_sig = ""
	app._refresh_runup_window()
	check("net: non-active declare disabled", app.runup_end_btn.disabled, true)
	check("net: non-active roll disabled", app.runup_roll_btn.disabled, true)
	var side_before_net := str(gs.active_side)
	app._runup_end()
	app._runup_roll()
	check("net: non-active runup stays movement", gs.phase_key(), "movement")
	check("net: non-active runup keeps side", str(gs.active_side), side_before_net)
	app.local_side = "nato"
	app.runup_sig = ""
	app._refresh_runup_window()
	check("net: active declare enabled", app.runup_end_btn.disabled, false)
	check("net: active roll enabled", app.runup_roll_btn.disabled, false)
	app.net_guest = null
	app.local_side = ""
	app.runup_sig = ""
	app._refresh_runup_window()

	# ---------- 6.0e/f：开堆之后必须掷续掷骰，「宣布结束」被禁用且点了也不放行
	var pick := _movable(gs, "nato")
	check_true("a nato unit can move", not pick.is_empty())
	if pick.is_empty():
		app.queue_free()
		await process_frame
		print("IC RUNUP UI  passes=%d  fails=%d" % [passes, fails])
		quit(1)
		return
	check_true("move lands", gs.move_unit(str(pick[0]), str(pick[2])))
	app._refresh()
	await process_frame
	check("ui: declare disabled while the stack is open", app.runup_end_btn.disabled, true)
	var side_before := str(gs.active_side)
	app._runup_end()
	await process_frame
	check("6.0f: clicking declare cannot skip the roll", gs.phase_key(), "movement")
	check("6.0f: still the same side to move", str(gs.active_side), side_before)
	check_true("6.0f: the phase is not marked done", not bool(app._runup_mod().done))

	# ---------- 6.0f：续掷骰骰 1 → 本方 Movement Phase 完成，自动换手
	_force_roll(gs, 1)
	app._runup_roll()
	await process_frame
	await process_frame
	check("6.0f roll 1 hands over to wp", str(gs.active_side), "wp")
	check_true("roll 1 does not leave the run-up", str(gs.profile.get("mode")) == "runup")
	check("run-up turn still 1", int(gs.profile.runup_turn), 1)

	# ---------- 5.3b 增援窗：wp 接手先停在增援阶段（增援窗打开），确认后进移动阶段
	check("wp opens in reinforcement (5.3b entry window)", gs.phase_key(), "reinforcement")
	check_true("wp reinforcement window is open", gs.reinforcement_hold_pending)
	app._refresh()
	await process_frame
	check_true("ui: reinforcement window visible for wp", app.reinf_window.visible)
	app._reinf_confirm()
	await process_frame
	await process_frame
	check("wp movement phase open", gs.phase_key(), "movement")
	check_true("confirm closes the reinforcement window", not gs.reinforcement_hold_pending)

	# ---------- 续掷骰继续 → 仍在本方移动阶段，「宣布结束」恢复可用
	app._refresh()
	await process_frame
	check("ui: declare enabled for the new side", app.runup_end_btn.disabled, false)
	var pick2 := _movable(gs, "wp")
	check_true("a wp unit can move", not pick2.is_empty())
	if not pick2.is_empty():
		check_true("wp move lands", gs.move_unit(str(pick2[0]), str(pick2[2])))
		app._refresh()
		await process_frame
		check("ui: declare disabled again while wp's stack is open", app.runup_end_btn.disabled, true)
		_force_roll(gs, 5)
		app._runup_roll()
		await process_frame
		check("roll 5 keeps wp in movement", gs.phase_key(), "movement")
		check("roll 5 keeps wp as the active side", str(gs.active_side), "wp")
		app._refresh()
		await process_frame
		check("ui: declare re-enabled after the continuation roll", app.runup_end_btn.disabled, false)
		app._runup_end()
		await process_frame
		await process_frame
		check("6.0f declare ends wp's movement phase", str(gs.active_side), "nato")
		check("run-up turn advances after both sides", int(gs.profile.runup_turn), 2)

	app.queue_free()
	await process_frame
	print("IC RUNUP UI  passes=%d  fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
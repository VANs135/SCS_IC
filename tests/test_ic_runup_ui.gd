extends SceneTree

## Iron Curtain 批次 4 review 修复 · Run-Up 面板验收（6.0e/f）：
##  - 堆在动 / 欠续掷骰时「宣布结束」按钮禁用，点了也被规则层拒绝（不能绕过续掷骰）；
##  - 续掷骰骰 1 → 6.0f 本方 Movement Phase 完成，自动过段换手（不用再点一次结束阶段）；
##  - 续掷骰继续 → 「宣布结束」可用，点后换手并推进 Run-Up 回合。
##  - 5.3b 增援窗（逐格手动选格）：Run-Up 接手时先停在增援阶段、增援窗开着（若当回合有增援批），
##    点「确认」后进移动阶段。
##  - 批次43：Run-Up 窗全程常显（增援段也显示，与增援窗让位不重叠）；单位还在走（没点停下
##    /没走完 MP）时「掷续掷骰」禁用，直接调用也被规则层拒绝。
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
	# 批次43：增援段 Run-Up 窗口也常显，和增援窗（10,52）让位不重叠；增援段按钮置灰。
	app._refresh()
	await process_frame
	check("batch43: run-up window visible in reinforcement", app.runup_window.visible, true)
	check("batch43: run-up roll disabled in reinforcement", app.runup_roll_btn.disabled, true)
	check("batch43: run-up declare disabled in reinforcement", app.runup_end_btn.disabled, true)
	if app.reinf_window.visible and app.runup_window.visible:
		check_true("batch43: run-up window sits below the reinforcement window",
			app.runup_window.position.y >= app.reinf_window.position.y + app.reinf_window.size.y)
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
	check("ui: roll disabled before any stack moved", app.runup_roll_btn.disabled, true)

	# ---------- 批次44：6.2a 可整备格在盘面高亮（薄荷青），Run-Up 窗清单里的格号可点击定位
	var step_uid := ""
	var step_hex := ""
	for raw in gs.unit_state:
		var su := str(raw)
		if gs.unit_side(su) == "nato" and gs.is_alive(su) \
				and str(gs.unit_state[su].get("hex", "")) != "":
			step_uid = su
			step_hex = str(gs.unit_state[su]["hex"])
			break
	check_true("batch44: found a nato unit on map", step_uid != "" and step_hex != "")
	if step_uid != "":
		gs.unit_state[step_uid]["step_loss"] = true
		app.runup_sig = ""
		app._refresh()
		await process_frame
		await process_frame
		check_true("batch44: 6.2a assemble hex highlighted on board (%s)" % step_hex,
			app.board.highlights.has(step_hex))
		# 批次104：清单里换成这一枚的算子图面（不再是一行「格号 + 减损数 + 整备」）
		check_true("batch104: reduced counter art listed in the run-up window",
			app._runup_cells.get(step_uid) != null)
		# 复原，免得影响后续流程
		gs.unit_state[step_uid]["step_loss"] = false
		app.board.victory_focus = ""
		app._runup_pick = ""
		app.runup_sig = ""
		app._refresh()
		await process_frame
		check_true("batch44: highlight clears once no reduced unit remains",
			not app.board.highlights.has(step_hex))
		check("batch104: counter row empties with it", app._runup_cells.size(), 0)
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
	check("net: active roll stays disabled until a stack is stopped", app.runup_roll_btn.disabled, true)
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

	# ---------- 批次43：单位还在走（没点停下、也没走完 MP）→ 掷续掷骰禁用，点了也被规则层拒绝
	check("batch43: roll disabled while the mover has not stopped", app.runup_roll_btn.disabled, true)
	check_true("batch43: unfinished mover detected", app._runup_mod().unfinished_movers(gs).has(str(pick[0])))
	app._runup_roll()
	await process_frame
	check("batch43: clicking roll while moving is refused", app._runup_mod().rolls.size(), 0)
	check_true("batch43: refused roll keeps the stack open", str(app._runup_mod().open_hex) != "")
	check("batch43: refused roll keeps the same side", str(gs.active_side), side_before)

	# ---------- 停下（结束移动）后才轮到续掷骰
	gs.finish_move([str(pick[0])])
	app._refresh()
	await process_frame
	check("batch43: roll enabled after the mover stops", app.runup_roll_btn.disabled, false)
	check("batch43: no unfinished movers after stop", app._runup_mod().unfinished_movers(gs).size(), 0)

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
	check("batch43: run-up window also visible for wp in reinforcement", app.runup_window.visible, true)
	check("batch43: wp run-up buttons greyed in reinforcement",
		app.runup_roll_btn.disabled and app.runup_end_btn.disabled, true)
	if app.reinf_window.visible:
		check_true("batch43: wp run-up window clear of the reinforcement window",
			app.runup_window.position.y >= app.reinf_window.position.y + app.reinf_window.size.y)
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
		check("batch43: wp roll disabled while moving", app.runup_roll_btn.disabled, true)
		app._runup_roll()
		await process_frame
		check("batch43: wp roll refused while moving", app._runup_mod().rolls.size(), 1)
		gs.finish_move([str(pick2[0])])
		app._refresh()
		await process_frame
		check("batch43: wp roll enabled after stop", app.runup_roll_btn.disabled, false)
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
	# ---------- 批次104：6.2a 减损清单改成「一排算子图 + 唯一的整备按钮」——
	# 点算子图即选中并把盘面定位到它所在格；点那唯一的「整备」就整备它所在的那一堆。
	# 另起一局，免得整备动作（算作这一堆动过、欠续掷骰）搅乱上面的流程。
	var app2 = packed.instantiate()
	app2.work_id = "iron-curtain"
	app2.scenario_id = "10.1"
	app2.game_mode = "SOLO"
	app2.game_seed = 20261226
	root.add_child(app2)
	for i in 3:
		await process_frame
	var gs2 = app2.state
	for i in range(4):
		if gs2.phase_key() == "movement":
			break
		app2._on_action("end")
		await process_frame
	check("batch104: second game opens in movement", gs2.phase_key(), "movement")
	var r_uid := ""
	var r_hex := ""
	for raw in gs2.unit_state:
		var u := str(raw)
		if gs2.unit_side(u) == str(gs2.active_side) and gs2.is_alive(u) \
				and str(gs2.unit_state[u].get("hex", "")) != "":
			r_uid = u
			r_hex = str(gs2.unit_state[u]["hex"])
			break
	check_true("batch104: found a unit of the active side", r_uid != "")
	if r_uid != "":
		gs2.unit_state[r_uid]["step_loss"] = true
		app2.runup_sig = ""
		app2._refresh()
		await process_frame
		await process_frame
		var cell: Control = app2._runup_cells.get(r_uid)
		check_true("batch104: the reduced unit shows up as counter art", cell != null)
		check("batch104: one 整备 button only (greyed until picked)",
			app2.runup_asm_btn.text, "整备")
		check("batch104: 整备 greyed before picking", app2.runup_asm_btn.disabled, true)
		if cell != null:
			var ev := InputEventMouseButton.new()
			ev.button_index = MOUSE_BUTTON_LEFT
			ev.pressed = true
			cell.gui_input.emit(ev)
			await process_frame
		check("batch104: clicking the counter art selects it", app2._runup_pick, r_uid)
		check("batch104: clicking the counter art focuses its hex", app2.board.victory_focus, r_hex)
		check("batch104: pick keeps the phase", gs2.phase_key(), "movement")
		check("batch104: 整备 names the picked stack", app2.runup_asm_btn.text, "整备 %s（1 减损）" % r_hex)
		check("batch104: 整备 enabled for the pick", app2.runup_asm_btn.disabled, false)
		app2._runup_assemble_pick()
		await process_frame
		await process_frame
		check("batch104: 整备 flips the picked stack back to full", gs2.is_step_lost(r_uid), false)
		check_true("batch104: 整备 owes the continuation roll", bool(app2._runup_mod().pending_roll))
		check("batch104: pick cleared once nothing is reduced", app2._runup_pick, "")
		check("batch104: 整备 goes back to grey", app2.runup_asm_btn.disabled, true)
		check("batch104: roll now available", app2.runup_roll_btn.disabled, false)
	app2.queue_free()
	await process_frame
	print("IC RUNUP UI  passes=%d  fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
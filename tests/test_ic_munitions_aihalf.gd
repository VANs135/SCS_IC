extends SceneTree

## Iron Curtain 回归：7.5 特种弹药时段落在 AI 半回合里时，玩家点盘面格必须能打出去。
## 10.6 / 10.8 的先手是北约，玩家扮华约时，战争回合的特种弹药「华约时段」出现在
## AI 的半个回合内（simple_ai._step_special_munitions 返回 waiting 等玩家作答）。
## 此时 _ai_running 为真，盘面点击曾被「AI 半回合」闸门整段吃掉：
## 已释放核武、点了【核打击】，点格却既无打击也无任何提示。
## 运行：godot --headless --path . --script res://tests/test_ic_munitions_aihalf.gd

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


func _run() -> void:
	var packed = load("res://main.tscn")
	var app = packed.instantiate()
	app.work_id = "iron-curtain"
	app.scenario_id = "10.8"
	app.game_mode = "PVE"
	app.player_side = "wp"
	app.ai_side = "nato"
	app.game_seed = 20261226
	app.ai_delay = 0.0
	app.scenario_options = {"total_surprise": true}
	root.add_child(app)
	await process_frame
	await process_frame
	await process_frame
	var gs = app.state
	var p = gs.profile
	check_true("10.8 loads", gs != null)
	check("starts at war turn 1 (6.0 total surprise)", int(p.war_turn), 1)
	check("first active side is NATO", str(gs.active_side), "nato")
	# 走到华约时段：期间替玩家确认 7.3b 空战指派（窗口那一步由 airbox 用例覆盖）
	var frames := 0
	var air_done := false
	while frames < 12000:
		frames += 1
		if str(p.munitions.stage) == "active" and str(p.munitions.cur_side()) == "wp":
			break
		if gs.phase == GameState.Phase.AIR_WAR and p.airwar.stage == p.airwar.STAGE_ASSIGN \
				and not air_done:
			air_done = true
			p.air_confirm("wp")
		await process_frame
	check("reaches WP special munitions slot", str(p.munitions.cur_side()), "wp")
	check("that slot sits inside the AI half-turn", app._ai_running, true)
	check("spec window shown for the human slot", app.spec_window.visible, true)
	check("spec slot operable", app._ic_side_operable("wp"), true)
	# 没点【核打击】前，盘面点击仍归 AI：不进入瞄准等待态
	check("no aim yet", app.spec_aim_kind, "")
	check("not waiting on a target hex yet", app._spec_aim_waiting(), false)
	# 释放 + 瞄准
	app._spec_release("nuclear")
	check("release accepted", bool(p.munitions.is_released("wp", "nuclear")), true)
	app._spec_aim("nuclear")
	await process_frame
	check("aim armed", app.spec_aim_kind, "nuclear")
	check("aim waiting state opens the board gate", app._spec_aim_waiting(), true)
	# 点一格：必须真打出去（扣 1 枚 + 落 Nuke 标记）
	var target := ""
	for hx in gs.hexes:
		if not (gs.hex_units(str(hx)) as Array).is_empty():
			target = str(hx)
			break
	check_true("target hex found", target != "")
	var before: int = int(p.munitions.left["wp"]["nuclear"])
	app._on_hex_clicked(target)
	await process_frame
	check("strike spent one marker inside the AI half-turn",
		int(p.munitions.left["wp"]["nuclear"]), before - 1)
	check_true("Nuke marker landed", p.munitions.nuke.has(target))
	# 再点同一格＝同回合重复（7.5a）：仍耗 1 枚，但不再掷骰、不出战果
	var before2: int = int(p.munitions.left["wp"]["nuclear"])
	app._on_hex_clicked(target)
	await process_frame
	check("repeat strike spent a marker", int(p.munitions.left["wp"]["nuclear"]), before2 - 1)
	check("repeat strike flagged repeat", bool(p.munitions.last_strike.get("repeat", false)), true)
	check("repeat strike rolled no dice",
		(p.munitions.last_strike.get("results", [1]) as Array).size(), 0)
	# 取消瞄准后：本方时段还在，盘面点击只当看格（不吞掉、也不误走、不耗弹）
	app._spec_aim("nuclear")
	await process_frame
	check("aim cancelled", app.spec_aim_kind, "")
	check("gate closed again", app._spec_aim_waiting(), false)
	check("slot still open for the human", app._spec_slot_open(), true)
	var left_before: int = int(p.munitions.left["wp"]["nuclear"])
	app.board.selected_hex = ""
	app.selected_hex = ""
	app._on_hex_clicked(target)
	await process_frame
	check("unarmed click peeks the hex", app.selected_hex, target)
	check("unarmed click spends no marker", int(p.munitions.left["wp"]["nuclear"]), left_before)
	# 交回 AI：华约时段收尾后 AI 继续自己的阶段
	app._spec_finish()
	await process_frame
	check_true("WP slot finished", bool(p.munitions.done["wp"]))
	print("IC MUNITIONS AI HALF  pass=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)

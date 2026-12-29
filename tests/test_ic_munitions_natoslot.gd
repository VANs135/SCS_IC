extends SceneTree

## Iron Curtain 回归：玩家扮北约、剧本先手为华约时（7.5 第二个时段落在 AI 半回合里）
##  + 1945 剧本无核/化标记时【释放】先堵住。
## 运行：godot --headless --path . --script res://tests/test_ic_munitions_natoslot.gd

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


func _slot_buttons(app) -> Array:
	var out: Array = []
	for c in app.spec_actions.get_children():
		if c is Button:
			out.append(c)
	return out


func _first_target(gs) -> String:
	for hx in gs.hexes:
		if not (gs.hex_units(str(hx)) as Array).is_empty():
			return str(hx)
	return ""


## A：10.7（先手华约）玩家扮北约 —— 北约时段在 AI 半回合内。
func _case_nato_slot_in_ai_half() -> void:
	var packed = load("res://main.tscn")
	var app = packed.instantiate()
	app.work_id = "iron-curtain"
	app.scenario_id = "10.7"
	app.game_mode = "PVE"
	app.player_side = "nato"
	app.ai_side = "wp"
	app.game_seed = 20261226
	app.ai_delay = 0.0
	app.scenario_options = {"total_surprise": true}
	root.add_child(app)
	for i in 3:
		await process_frame
	var gs = app.state
	var p = gs.profile
	var frames := 0
	var air_done := false
	while frames < 12000:
		frames += 1
		if str(p.munitions.stage) == "active" and str(p.munitions.cur_side()) == "nato":
			break
		if gs.phase == GameState.Phase.AIR_WAR and p.airwar.stage == p.airwar.STAGE_ASSIGN \
				and not air_done:
			air_done = true
			p.air_confirm("nato")
		await process_frame
	check("10.7 reaches NATO slot", str(p.munitions.cur_side()), "nato")
	check("NATO slot sits in the AI half-turn", app._ai_running, true)
	check("spec window shown", app.spec_window.visible, true)
	check("slot open for the human", app._spec_slot_open(), true)
	check("no aim yet", app._spec_aim_waiting(), false)
	# 未点【核打击】时点盘面：只当看格，不被闸门吞掉、也不报「AI 行动中」
	var target := _first_target(gs)
	check_true("target hex found", target != "")
	app._on_hex_clicked(target)
	await process_frame
	check("unsighted click peeks the hex but is not swallowed", app.selected_hex, target)
	check("peek spends no marker", int(p.munitions.left["nato"]["nuclear"]), 12)
	# 释放 + 瞄准 + 点格：必须真打出去
	app._spec_release("nuclear")
	await process_frame
	check("release accepted inside the AI half-turn",
		bool(p.munitions.is_released("nato", "nuclear")), true)
	app._spec_aim("nuclear")
	await process_frame
	check("aim armed", app.spec_aim_kind, "nuclear")
	check("aim opens the strike gate", app._spec_aim_waiting(), true)
	var before: int = int(p.munitions.left["nato"]["nuclear"])
	app._on_hex_clicked(target)
	await process_frame
	check("strike spent one marker", int(p.munitions.left["nato"]["nuclear"]), before - 1)
	check_true("Nuke marker landed", p.munitions.nuke.has(target))
	check("marker records the releasing side", str(p.munitions.nuke_at(target).get("by", "")), "nato")
	app.queue_free()
	await process_frame


## B：10.2（1945，先手华约）玩家扮北约 —— 剧本 0 核 0 化，【释放】先堵住。
func _case_no_markers_1945() -> void:
	var packed = load("res://main.tscn")
	var app = packed.instantiate()
	app.work_id = "iron-curtain"
	app.scenario_id = "10.2"
	app.game_mode = "PVE"
	app.player_side = "nato"
	app.ai_side = "wp"
	app.game_seed = 20261226
	app.ai_delay = 0.0
	app.scenario_options = {"total_surprise": true}
	root.add_child(app)
	for i in 3:
		await process_frame
	var gs = app.state
	var p = gs.profile
	var frames := 0
	var air_done := false
	while frames < 12000:
		frames += 1
		if str(p.munitions.stage) == "active" and str(p.munitions.cur_side()) == "nato":
			break
		if gs.phase == GameState.Phase.AIR_WAR and p.airwar.stage == p.airwar.STAGE_ASSIGN \
				and not air_done:
			air_done = true
			p.air_confirm("nato")
		await process_frame
	check("10.2 reaches NATO slot", str(p.munitions.cur_side()), "nato")
	check("no nuke markers in a 1945 scenario", int(p.munitions.left["nato"]["nuclear"]), 0)
	var bs := _slot_buttons(app)
	check("two shared slots", bs.size(), 2)
	check("release nuke slot text", (bs[0] as Button).text, "释放核武")
	check("release slot disabled with no stock", (bs[0] as Button).disabled, true)
	check("reason says the scenario has none", str((bs[0] as Button).get_meta("why", "")),
		"本剧本无此类弹药标记")
	check("chem slot also disabled", (bs[1] as Button).disabled, true)
	# 直接调释放也不该在 0 枚时把死路打开（按钮已经堵住，行为保持安静）
	check("nothing released", bool(p.munitions.is_released("nato", "nuclear")), false)
	app.queue_free()
	await process_frame


func _run() -> void:
	await _case_nato_slot_in_ai_half()
	await _case_no_markers_1945()
	print("IC MUNITIONS NATO SLOT  pass=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)

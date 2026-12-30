extends SceneTree

## 批次 84：撤退折损指派窗（9.0b/9.0d）的容量口径。
## 缺陷：`apply_retreat_loss()` 用 `loss_capacity(uid, true)` 算 required，而界面
## （`_retloss_capacity` / `_retloss_cell` / `_retloss_group_row` / `_retloss_add`）与
## 联机裁判（`decision_flow._retreat_loss_decision`）还在用带 7.2a 中签保护的
## `loss_capacity(uid)`。被保护的单位容量算成 0 → 卡片 0/0、点算子无效、确认也落不了账，
## 于是 62/89 年代（有保护集合）里华约撤进 EZOC 时窗就卡住。
## 运行：godot --headless --path . --script tests/test_ic_retreat_loss_ui_capacity.gd

const DecisionFlow = preload("res://scripts/core/decision_flow.gd")

var fails := 0
var passes := 0


func check(label: String, got, want) -> void:
	if str(got) == str(want):
		passes += 1
		print("PASS  ", label)
	else:
		fails += 1
		print("FAIL  %s  got=%s want=%s" % [label, str(got), str(want)])


func check_true(label: String, cond: bool) -> void:
	check(label, cond, true)


func _init() -> void:
	call_deferred("_run")


func _settle(n := 6) -> void:
	for i in n:
		await process_frame


func _fresh(scenario: String) -> GameState:
	var gs = GameState.new()
	gs.load_work("iron-curtain", scenario)
	gs.profile.mode = "war"
	gs.active_side = "nato"
	gs.phase = GameState.Phase.COMBAT
	return gs


func _pick(gs, side: String, cls: Array) -> String:
	for uid in gs.unit_defs:
		var d: Dictionary = gs.unit_defs[uid]
		if str(d.get("side", "")) != side:
			continue
		if not cls.has(str(d.get("class", ""))):
			continue
		if gs.is_on_map(str(uid)):
			return str(uid)
	return ""


func _run() -> void:
	# ---------------------------------------------------------------- 1) 决策层口径
	var gs := _fresh("10.8")
	var uid := _pick(gs, "wp", ["infantry", "armor", "mech_infantry"])
	check_true("10.8: found an on-map WP ground unit", uid != "")
	if uid != "":
		gs.profile._loss_plan = {uid: true}
		check("被 7.2a 保护：战损容量为 0", gs.loss_capacity(uid), 0)
		check("被 7.2a 保护：撤退折损容量仍等于步数",
			gs.loss_capacity(uid, true), gs.unit_steps(uid))
		gs.retreat_loss_pending.append({"ids": [uid], "count": 1, "side": "wp"})
		var d: Dictionary = DecisionFlow.board_decision(gs)
		check("待选是撤退折损", d.get("kind", ""), "retreat_loss")
		var opts: Dictionary = d.get("options", {})
		check("要付 1 点（不是 0 点）", int(opts.get("count", -1)), 1)
		check("被保护单位仍列出", (opts.get("units", []) as Array).size(), 1)
		if not (opts.get("units", []) as Array).is_empty():
			check("列出时容量是步数", int(opts["units"][0].get("capacity", 0)), gs.unit_steps(uid))
		check_true("按决策点数落账能过校验", gs.apply_retreat_loss([uid]))
		check("落账后待选清空", gs.retreat_loss_pending.size(), 0)
		check_true("该单位真的掉了面", bool(gs.unit_state[uid].get("step_loss", false)))

	# ---------------------------------------------------------------- 2) 界面层
	var a = load("res://main.tscn").instantiate()
	a.work_id = "iron-curtain"
	a.scenario_id = "10.8"
	a.game_mode = "SOLO"
	a.player_side = "wp"
	a.game_seed = 1989
	root.add_child(a)
	await _settle(8)
	check_true("盘面已装配", a.state != null)
	if a.state != null:
		var hx_uid := ""
		for u in a.state.unit_state:
			var s := str(u)
			if a.state.is_on_map(s) and a.state.unit_side(s) == "wp" \
					and ["infantry", "armor", "mech_infantry"].has(str(a.state.unit_defs[s].get("class", ""))):
				hx_uid = s
				break
		check_true("10.8 盘面有华约地面单位", hx_uid != "")
		if hx_uid != "":
			a.state.profile._loss_plan = {hx_uid: true}
			check("界面：战损容量仍为 0（保护生效）", a._unit_hp(hx_uid), 0)
			check("界面：撤退折损容量忽略保护",
				a._retreat_loss_hp(hx_uid), a.state.loss_capacity(hx_uid, true))
			check_true("界面：撤退折损容量大于 0", a._retreat_loss_hp(hx_uid) > 0)
			a.state.retreat_loss_pending.append({"ids": [hx_uid], "count": 1, "side": "wp"})
			a._open_retreat_loss()
			await _settle(2)
			check_true("卡片打开", a.choice_card.visible)
			check("卡片容量按步数算", a._retloss_capacity([hx_uid]),
				a.state.loss_capacity(hx_uid, true))
			check("卡片要 1 点", a.choice_count.text, "0/1")
			check_true("未指派时确认不可点", a.choice_ok.disabled)
			a._retloss_add(hx_uid)
			await _settle(2)
			check("点算子能记上 1 点", int(a._retloss_pick.get(hx_uid, 0)), 1)
			check("计数变 1/1", a.choice_count.text, "1/1")
			check_true("派满后确认可点", not a.choice_ok.disabled)
			# 确认按钮实际发出的就是 `_retloss_log`；它必须能过引擎侧的 required 校验，
			# 否则 apply_retreat_loss 返回 false、卡片原地不动 —— 就是卡死那种表现。
			check("界面组出的单子长度等于要点数", a._retloss_log.size(), 1)
			check_true("这个单子能落账（不再卡住）",
				a.state.apply_retreat_loss(a._retloss_log.duplicate()))
			check("落账后待选清空", a.state.retreat_loss_pending.size(), 0)
			check_true("落账后单位掉面", bool(a.state.unit_state[hx_uid].get("step_loss", false)))
	a.queue_free()
	await _settle(2)

	print("IC RETREAT LOSS UI CAP  passes=%d  fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)

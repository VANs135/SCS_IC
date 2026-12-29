extends SceneTree

## Iron Curtain 批次79：PVE 里 2.3b 闸门不许把 AI 卡死。
##  - AI（先手 wp）在自己那批按默认「入盒」落账后，停在玩家的 2.3b 待选上，并把原因交回玩家；
##  - 玩家在特殊资产盒窗里把本方那批点掉 → AI 自动接回去（不用玩家再点一次「结束阶段」），
##    随后停在 7.3b「等玩家封存空军名册」这一既有等待点上，而不是停在 2.3b 闸门上；
##  - 玩家确认本方名册后 AI 继续执行（进度继续往上走）。
## 运行：godot --headless --path . --script tests/test_ic_pve_resume.gd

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


func _run() -> void:
	var app = load("res://main.tscn").instantiate()
	app.work_id = "iron-curtain"
	app.scenario_id = "10.5"
	app.game_mode = "PVE"
	app.player_side = "nato"
	app.ai_side = "wp"
	app.game_seed = 20261226
	app.ai_delay = 0.0
	root.add_child(app)
	for i in 4:
		await process_frame
	var gs = app.state
	var prof = gs.profile
	# 直接推到战争回合 2（双方各一批 2.3b 到货，先手 wp = AI）
	prof.mode = "war"
	prof.war_turn = 2
	gs.active_side = "wp"
	prof.on_turn_begin(gs)
	gs.phase = GameState.Phase.AIR_WAR
	app.ic_opt_sig = ""
	app._refresh()
	for i in 3:
		await process_frame
	check_true("PVE: the AI seat's batch is already flushed to the Box",
		prof.special_pending_for("wp").is_empty())
	check_true("PVE: the player seat's batch is waiting", not prof.special_pending_for("nato").is_empty())

	# ---- AI 跑起来，必须停在 2.3b 闸门上（不是空转，也不是把玩家那批代落掉）
	app._ai_turn()
	var guard := 0
	while app._ai_running and guard < 2000:
		guard += 1
		await process_frame
	check("PVE: AI stop keeps the air phase (2.3b gate)", gs.phase_key(), "airWar")
	check_true("PVE: AI reports the 2.3b reason to the player",
		app._ai_last_report.contains("2.3b"))
	check_true("PVE: the player's batch is still nobody's but the player's",
		not prof.special_pending_for("nato").is_empty())

	# ---- 玩家在窗里点掉本方那批 → AI 自动接回去
	for u in prof.special_pending_units("nato"):
		app._ic_opt_pick(str((u as Dictionary).get("unitId", "")))
	app._ic_opt_apply("box")
	for i in 3:
		await process_frame
	check("PVE: the player's batch is decided through the window",
		prof.special_pending_units("nato").size(), 0)
	check_true("PVE: the AI picks the half-turn back up on its own", app._ai_running)
	var airmod = app._airbox_mod()
	for i in 30:
		await process_frame
	check_true("PVE: the AI has its own air roster sealed", bool(airmod.assigned.get("wp", false)))

	# ---- 玩家封存本方名册 → AI 继续执行（7.3b 的既有等待点之后）
	app._airbox_confirm("nato")
	guard = 0
	while app._ai_running and guard < 1200:
		guard += 1
		if app._ai_progress >= 3:
			break
		await process_frame
	check_true("PVE: the AI keeps executing once the player seals the roster",
		app._ai_progress >= 2)

	app.queue_free()
	await process_frame
	print("test_ic_pve_resume: %d passed, %d failed" % [passes, fails])
	quit(0 if fails == 0 else 1)

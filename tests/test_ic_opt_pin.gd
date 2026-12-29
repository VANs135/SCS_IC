extends SceneTree

## Iron Curtain 2.3b「回合准备阶段必须定去向」验收（批次79）：
##  - 到货必须在这一段准备阶段就选「入盒 / 地面增援」，不选不许过阶段
##    （待选不按行动方切：本回合只要有一方还没定，哪一方都过不去）；
##  - 只要本方还有待选，特殊资产盒窗钉在最前、不许收起，别的浮窗给它让位；
##  - 到货即点名一次（每「回合|待选枚数」一次）；
##  - 答完 → 闸门放开、窗口回到「盒内算子」常态、可以自己收起；
##  - PVE：AI 那一方按默认进盒落账，人类那一方没定之前全回合都卡在准备阶段。
## 运行：godot --headless --path . --script tests/test_ic_opt_pin.gd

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


func _grid(app) -> GridContainer:
	if app.ic_opt_list == null or app.ic_opt_list.get_child_count() < 1:
		return null
	return app.ic_opt_list.get_child(0) as GridContainer


func _tiles(app) -> int:
	var g := _grid(app)
	return g.get_child_count() if g != null else 0


func _init() -> void:
	call_deferred("_run")


func _boot(packed, game_mode: String, player_side: String):
	var app = packed.instantiate()
	app.work_id = "iron-curtain"
	app.scenario_id = "10.5"
	app.game_mode = game_mode
	if player_side != "":
		app.player_side = player_side
		app.ai_side = "nato" if player_side == "wp" else "wp"
	app.game_seed = 20261226
	app.ai_delay = 0.0
	root.add_child(app)
	for i in 3:
		await process_frame
	app._refresh()
	return app


## 直接推到战争回合 2（10.5 双方各有一批 2.3b 到货，先手 wp）。
func _arrive_war_t2(app, side: String) -> void:
	var prof = app.state.profile
	prof.mode = "war"
	prof.war_turn = 2
	app.state.active_side = side
	prof.on_turn_begin(app.state)
	app.ic_opt_sig = ""
	app._refresh()


func _run() -> void:
	var packed = load("res://main.tscn")
	var app = await _boot(packed, "SOLO", "")
	var gs = app.state
	var prof = gs.profile
	check("viewer side is the first side (wp) in SOLO", app._viewer_side(), "wp")
	check("no pending before the arrival", app._ic_opt_pinned(), false)

	_arrive_war_t2(app, "wp")
	check_true("2.3b: war-T2 queues a batch for wp", not prof.special_pending_for("wp").is_empty())
	check_true("2.3b: war-T2 queues a batch for nato", not prof.special_pending_for("nato").is_empty())

	# ---- 到货即点名 + 钉住：窗自己展开、不许收起、最前
	check("covering batch present → window is pinned", app._ic_opt_pinned(), true)
	check_true("window opened by itself for the pending batch", app.ic_opt_window.visible)
	check_true("two-way buttons appear for the pending batch", app.ic_opt_actions.visible)
	check("grid lists only our own batch (not the opponent's)",
		_tiles(app), prof.special_pending_units("wp").size())
	check_true("arrival is announced at once (pin key set)", str(app.ic_opt_pin_key) != "")
	check_true("announcement key carries the pending count",
		str(app.ic_opt_pin_key).ends_with("|%d" % prof.special_pending_units("wp").size()))
	check_true("toast says the decision must be made in this prep phase",
		app.toast_label.text.contains("特殊资产到货") and app.toast_label.text.contains("不选过不了"))
	app.ic_opt_btn.pressed.emit()
	check("2.3b: the pinned window refuses to be closed", app.ic_opt_window.visible, true)
	check_true("refusal explains why in the why-box",
		app.why_box.visible and app.why_label.text.contains("2.3b"))

	# ---- 援军窗（同停右上）：不再把 2.3b 窗盖掉/收走，而是自己下移
	app._open_track_window(2, {"wp_units": [str(prof.special_pending_units("wp")[0].get("unitId", ""))]})
	await process_frame
	check("2.3b: the pinned window survives the 援军窗", app.ic_opt_window.visible, true)
	check("援军窗 yields below the pinned window (y > 46)", app.track_window.position.y > 46.0, true)
	check("pinned window still lists our batch after the 援军窗", _tiles(app),
		prof.special_pending_units("wp").size())

	# ---- 1.4 顺序：这批去向定完（两扇窗关掉）之后才开空军指派窗
	gs.phase = GameState.Phase.AIR_WAR
	app.ic_opt_sig = ""
	app._refresh()
	check("1.4: undecided batches close the air-assignment gate", app._air_after_reinforcements(), false)
	var airmod = app._airbox_mod()
	check_true("1.4: the air window stays shut while 2.3b is undecided",
		airmod != null and not app._airbox_visible(airmod))
	app._airbox_confirm("wp")
	check("1.4: air roster cannot be sealed before 2.3b", bool(airmod.assigned.get("wp", false)), false)
	check_true("refusal explains the 1.4 order in the why-box",
		app.why_box.visible and app.why_label.text.contains("1.4"))

	# ---- 不选过不了阶段：待选不按行动方切，双方都没定就双方都过不去
	var blk := str(prof.phase_end_block(gs))
	check_true("2.3b: the prep gate holds while any side is undecided", blk.begins_with("2.3b"))
	check_true("the gate names both sides while both are undecided",
		blk.contains(gs.side_name("wp")) and blk.contains(gs.side_name("nato")))

	# ---- 答完本方：同机视角自动交给还欠账的那一方（否则这一阶段谁也过不去）
	var uids: Array = []
	for u in prof.special_pending_units("wp"):
		uids.append(str((u as Dictionary).get("unitId", "")))
	var r: Dictionary = prof.resolve_special_pending(gs, "wp", uids, "box")
	check_true("2.3b: answering the batch resolves it", bool(r.get("ok", false)))
	app.ic_opt_sig = ""
	app._refresh()
	check("SOLO hands the view to the side still owing a batch", app._viewer_side(), "nato")
	check("the window now lists the other side's batch", _tiles(app),
		prof.special_pending_units("nato").size())
	check("still pinned while that side owes a decision", app._ic_opt_pinned(), true)
	check_true("the two-way buttons stay up for that side", app.ic_opt_actions.visible)
	blk = str(prof.phase_end_block(gs))
	check_true("2.3b: the opponent's undecided batch still holds the phase",
		blk.begins_with("2.3b") and blk.contains(gs.side_name("nato")))

	# ---- 双方都答完：闸门放开、视角回到行动方、窗回到常态可收起
	var nato_uids: Array = []
	for u in prof.special_pending_units("nato"):
		nato_uids.append(str((u as Dictionary).get("unitId", "")))
	var rn: Dictionary = prof.resolve_special_pending(gs, "nato", nato_uids, "box")
	check_true("2.3b: the opponent batch resolves too", bool(rn.get("ok", false)))
	check_true("2.3b: with every batch decided the 2.3b gate releases the phase",
		not str(prof.phase_end_block(gs)).begins_with("2.3b"))
	app.ic_opt_sig = ""
	app._refresh()
	check("after both batches the view follows the acting side again", app._viewer_side(), "wp")
	check("no own pending → window not pinned anymore", app._ic_opt_pinned(), false)
	check("after answering, the two-way buttons go away", app.ic_opt_actions.visible, false)
	check("after answering, the grid goes back to the Box counters",
		_tiles(app), prof.landing_module().pool_for("wp").size())
	app.ic_opt_btn.pressed.emit()
	check("2.3b: with nothing left the window can be closed again",
		app.ic_opt_window.visible, false)
	check("1.4: air-assignment gate opens once every batch is decided",
		app._air_after_reinforcements(), true)
	app.ic_opt_sig = ""
	app._refresh()
	check_true("1.4: the air window shows up after the 2.3b windows are done",
		airmod != null and app._airbox_visible(airmod))

	app.queue_free()
	await process_frame

	# ---- PVE：AI 方按默认进盒落账，人类方没定之前全回合卡住
	var pve = await _boot(packed, "PVE", "nato")
	var gs2 = pve.state
	var prof2 = gs2.profile
	_arrive_war_t2(pve, "wp")
	for i in 4:
		await process_frame
	pve.ic_opt_sig = ""
	pve._refresh()
	check_true("PVE: the AI seat's batch is flushed to Box for it",
		prof2.special_pending_for("wp").is_empty())
	check_true("PVE: the human seat's batch waits for the player",
		not prof2.special_pending_for("nato").is_empty())
	check_true("PVE: the human window lists its own batch",
		pve.ic_opt_window.visible and pve.ic_opt_actions.visible)
	check_true("PVE: the AI cannot pass the prep phase before the player decides",
		str(prof2.phase_end_block(gs2)).begins_with("2.3b"))
	check("PVE: the air gate waits for the player's batch too",
		pve._air_after_reinforcements(), false)
	var huids: Array = []
	for u in prof2.special_pending_units("nato"):
		huids.append(str((u as Dictionary).get("unitId", "")))
	prof2.resolve_special_pending(gs2, "nato", huids, "regular")
	check("PVE: once the player decides, the phase is free again",
		str(prof2.phase_end_block(gs2)), "")
	pve.queue_free()
	await process_frame

	print("test_ic_opt_pin: %d passed, %d failed" % [passes, fails])
	quit(0 if fails == 0 else 1)

extends SceneTree

## Iron Curtain 批次44：浮窗压在参谋立绘/气泡上时，点击归浮窗、不归参谋。
##  - Godot 的 Control 指针命中按树序（后兄弟优先），不看 z_index；原先 staff_dock 最后才加入树，
##    作品选项窗（z_index 32）虽然画在上面，重叠处（10.4 起选项清单长，压到右下角立绘）的点击却先被
##    StaffPortrait 截走 → 点浮窗按钮反把参谋室打开了；
##  - 修法：staff_dock 在树序里排到盘面正后方、所有浮窗之前；重叠处的指针命中浮窗按钮并可正常点动；
##  - 没被浮窗压住的立绘区域仍可正常点开参谋室。
## 运行：godot --headless --path . --script tests/test_ic_staff_overlay.gd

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


func _hover(app, pos: Vector2):
	var ev := InputEventMouseMotion.new()
	ev.position = pos
	ev.global_position = pos
	app.get_viewport().push_input(ev, true)
	await process_frame
	await process_frame
	return app.get_viewport().gui_get_hovered_control()


func _click(app, pos: Vector2) -> void:
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		ev.position = pos
		ev.global_position = pos
		app.get_viewport().push_input(ev, true)
		await process_frame
	await process_frame


func _run() -> void:
	# 参谋是测试中的可选功能、默认关：本测例验的是参谋立绘与浮窗的点击归属，
	# 先把它打开（只改内存值，结尾还原，不动玩家真档）。
	var old_staff := AppSettings.staff_enabled
	AppSettings.staff_enabled = true
	var app = load("res://main.tscn").instantiate()
	app.work_id = "iron-curtain"
	app.scenario_id = "10.4"
	app.game_mode = "SOLO"
	app.game_seed = 20261225
	root.add_child(app)
	for i in range(4):
		await process_frame
	app.size = Vector2(896, 414)
	app.position = Vector2.ZERO
	for i in range(3):
		await process_frame
	app._refresh()
	await process_frame
	app._ic_opt_toggle()
	await process_frame
	await process_frame
	check_true("ic_opt window visible", app.ic_opt_window.visible)
	check("staff dock sits right after the board in tree order",
		app.staff_dock.get_index(), app.board.get_index() + 1)
	check_true("staff dock is an earlier sibling than the option window",
		app.staff_dock.get_index() < app.ic_opt_window.get_index())
	check_true("staff dock is an earlier sibling than the Run-Up window",
		app.staff_dock.get_index() < app.runup_window.get_index())
	check_true("staff dock is an earlier sibling than the airbox window",
		app.staff_dock.get_index() < app.airbox_window.get_index())

	var portrait: Control = app.staff_dock.portrait
	var pr: Rect2 = portrait.get_global_rect()
	# 批次74：新窗的常态内容很短（只平铺盒内算子），不一定自然压到立绘；
	# 这里把窗拉到立绘上方，专门验证「重叠处点击归浮窗」这条树序修复。
	app.ic_opt_window.size = Vector2(app.ic_opt_window.size.x, maxf(260.0, pr.size.y + 40.0))
	app.ic_opt_window.position = Vector2(pr.position.x + 40.0, pr.position.y - 20.0)
	await process_frame
	await process_frame
	var wr: Rect2 = app.ic_opt_window.get_global_rect()
	check_true("10.4 option window overlaps the staff portrait area", wr.intersects(pr))
	# 批次61：2.3b 候选改成「算子图格」后窗收短，压在立绘上的是窗体本身而不是某一枚按钮；
	# 这里验证的是“窗压在立绘上时点击不漏给参谋”，再另点一枚图格确认窗内交互没被参谋挡住。
	var ix0 := maxf(wr.position.x, pr.position.x)
	var iy0 := maxf(wr.position.y, pr.position.y)
	var ix1 := minf(wr.end.x, pr.end.x)
	var iy1 := minf(wr.end.y, pr.end.y)
	check_true("option window / portrait overlap is non-empty", ix1 > ix0 and iy1 > iy0)
	var pos := Vector2((ix0 + ix1) * 0.5, (iy0 + iy1) * 0.5)
	check_true("probe point really sits over the portrait", pr.has_point(pos))
	var hov = await _hover(app, pos)
	var hp := str(hov.get_path()) if hov != null else ""
	check_true("pointer over the option window is not grabbed by staff (%s)" % hp,
		hov != null and not hp.contains("StaffDock"))
	check_true("pointer lands on the option window (%s)" % hp,
		hp.contains("ic_opt") or hov == app.ic_opt_window or (hov != null and app.ic_opt_window.is_ancestor_of(hov)))
	var prof = app.state.profile
	var card_before: bool = app.staff_dock.card.visible
	await _click(app, pos)
	await process_frame
	await process_frame
	check("clicking the option window does not open the staff room",
		app.staff_dock.card.visible, card_before)
	# 窗内算子图格仍然可点：到货待选时点一枚图即选中（批次74 的交互口径）
	var prof0 = app.state.profile
	prof0.mode = "war"
	prof0.war_turn = 2
	app.state.active_side = "wp"
	prof0.on_turn_begin(app.state)
	app.ic_opt_sig = ""
	app._refresh()
	await process_frame
	var grid: GridContainer = app.ic_opt_list.get_child(0) as GridContainer \
		if app.ic_opt_list.get_child_count() > 0 else null
	check_true("option window still lists clickable counter tiles",
		grid != null and grid.get_child_count() > 0)
	if grid != null and grid.get_child_count() > 0:
		var tile: Control = grid.get_child(0) as Control
		var uid := str(tile.get_meta("uid", ""))
		await _click(app, tile.get_global_rect().get_center())
		await process_frame
		await process_frame
		check_true("clicking a counter tile picks it for the Box / reinforcement choice",
			app.ic_opt_sel.has(uid))

	# 把待选批次落掉（双方都要落：同机视角会交接给还欠账的那一方，留下一批窗就钉住关不掉），
	# 否则关窗后下一次刷新会因「有待选」自动再展开。
	for sd in ["wp", "nato"]:
		var all_uids: Array = []
		for u in prof0.special_pending_units(sd):
			all_uids.append(str((u as Dictionary).get("unitId", "")))
		if not all_uids.is_empty():
			prof0.resolve_special_pending(app.state, sd, all_uids, "box")
	app.ic_opt_sig = ""
	app._refresh()

	# 关掉作品选项窗后，露出来的立绘仍可正常点开参谋室。
	app._ic_opt_toggle()
	await process_frame
	await process_frame
	check_true("option window closed", not app.ic_opt_window.visible)
	var p_center: Vector2 = portrait.get_global_rect().get_center()
	var hov2 = await _hover(app, p_center)
	var hp2 := str(hov2.get_path()) if hov2 != null else ""
	check_true("portrait is hoverable again (%s)" % hp2, hp2.contains("StaffPortrait"))
	await _click(app, p_center)
	await process_frame
	await process_frame
	check_true("clicking the free portrait opens the staff room", app.staff_dock.card.visible)

	app.queue_free()
	await process_frame
	AppSettings.staff_enabled = old_staff
	print("IC STAFF OVERLAY  passes=%d  fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
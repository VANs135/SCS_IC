extends SceneTree

## Iron Curtain 特殊资产盒窗验收（2.3b · 批次74 重写）：
##  - 底栏「特殊资产盒」按钮只在带 2.3b 钩子（special_pending_for / special_module）的作品出现；
##  - 窗顶部一行是本方盒内剩余核 / 化标记数（7.5a：只用盒里还剩的标记）；
##  - 没有待选时算子栏平铺盒内可空降/登陆的算子图，顶栏不出现「入盒 / 地面增援」；
##  - 回合准备阶段到货 → 窗自动展开，只列这批算子图，点图多选（无选中按钮、无型号文字）；
##  - 点「入盒」→ 该批进 Special Assets Box（当回合可登陆）；点「地面增援」→ 转本回合末 5.3b；
##  - 没选就点按钮不出账；窗口隔离：只列本视角方的到货，对手方的批次不进本方窗；
##  - 待选未决不许过准备阶段（profile.phase_end_block 闸门）。
## 运行：godot --headless --path . --script tests/test_ic_options_ui.gd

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


## 模拟左键点击算子图格（走真实的 gui_input 通道）。
func _click(tile: Control) -> void:
	if tile == null:
		return
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	tile.gui_input.emit(ev)


## 清单里只有一个 GridContainer，算子图格是它的子格。
func _grid(app) -> GridContainer:
	if app.ic_opt_list == null or app.ic_opt_list.get_child_count() < 1:
		return null
	return app.ic_opt_list.get_child(0) as GridContainer


func _tiles(app) -> int:
	var g := _grid(app)
	return g.get_child_count() if g != null else 0


func _tile(app, i: int) -> Control:
	var g := _grid(app)
	if g == null or g.get_child_count() <= i:
		return null
	return g.get_child(i) as Control


## 算子图缩略有真图，不是空格子。
func _has_art(tile: Control) -> bool:
	if tile == null:
		return false
	for c in tile.get_children():
		if c is TextureRect and (c as TextureRect).texture != null:
			return true
	return false


## 顶栏计数行的文本拼串（核武 / 化武）。
func _count_text(app) -> String:
	var out: Array = []
	for c in app.ic_opt_count.get_children():
		if c is Label:
			out.append((c as Label).text)
	return " ".join(out)


func _init() -> void:
	call_deferred("_run")


func _boot(packed, work_id: String, scenario_id: String, game_mode: String = "SOLO"):
	var app = packed.instantiate()
	app.work_id = work_id
	if scenario_id != "":
		app.scenario_id = scenario_id
	app.game_mode = game_mode
	app.game_seed = 20261226
	root.add_child(app)
	await process_frame
	await process_frame
	await process_frame
	app._refresh()
	return app


## 让 10.5 进战争回合 2 并触发 2.3b 到货（双方各有一批），返回本方（10.5 先手 wp）视角的批数。
func _arrive_war_t2(app) -> void:
	var prof = app.state.profile
	prof.mode = "war"
	prof.war_turn = 2
	app.state.active_side = "wp"
	prof.on_turn_begin(app.state)
	app.ic_opt_sig = ""
	app._refresh()


func _run() -> void:
	var packed = load("res://main.tscn")
	var app = await _boot(packed, "iron-curtain", "10.5")

	var gs = app.state
	var prof = gs.profile if gs != null else null
	check_true("app: 10.5 loaded (IC profile with 2.3b hooks)",
		prof != null and prof.has_method("special_pending_for") and prof.has_method("special_module"))
	check_true("IC: bottom-bar '特殊资产盒' button is shown",
		app.ic_opt_btn != null and app.ic_opt_btn.visible)
	check("IC: tool button is renamed to 特殊资产盒", app.ic_opt_btn.text, "特殊资产盒")
	check_true("IC: Special Assets window starts hidden",
		app.ic_opt_window != null and not app.ic_opt_window.visible)
	check_true("IC: no 9.1 POMCUS switch row in the window anymore",
		not app.has_method("_ic_opt_toggle_pomcus") and app.get("ic_opt_pomcus_btn") == null)
	check_true("IC: no separate 勘误 S3 alternate-setup row anymore",
		not app.has_method("_ic_opt_toggle_alt_setup") and app.get("ic_opt_alt_btn") == null)

	# ---- 平时（无到货待选）：顶部计数 + 盒内算子图平铺，没有二选一按钮
	app.ic_opt_btn.pressed.emit()
	check_true("IC: clicking the tool button opens the window", app.ic_opt_window.visible)
	check("IC: window title carries the side name",
		app.ic_opt_title.text, "特殊资产盒 · %s" % gs.side_name(app._viewer_side()))
	check_true("top row shows the nuke count", _count_text(app).contains("核武"))
	check_true("top row shows the chemical count", _count_text(app).contains("化武"))
	check_true("top row carries marker art", app.ic_opt_count.get_child_count() >= 4)
	check("no pending at start → the two-way buttons stay hidden", app.ic_opt_actions.visible, false)
	check("the box grid lists every landing-capable counter in the Box",
		_tiles(app), prof.landing_module().pool_for("wp").size())
	check_true("box counters carry real art", _tiles(app) == 0 or _has_art(_tile(app, 0)))
	check_true("box counters do not spell out abilities",
		app.ic_opt_info.text == "" or not app.ic_opt_info.text.contains("可登陆"))

	# ---- 准备阶段到货：窗自动展开、只列这批算子、点图多选
	_arrive_war_t2(app)
	var pend: Array = prof.special_pending_for("wp")
	check_true("2.3b: war-T2 arrival queues a pending batch for the active side", not pend.is_empty())
	check_true("2.3b: the window opens itself when the batch arrives", app.ic_opt_window.visible)
	check_true("2.3b: the two-way buttons appear", app.ic_opt_actions.visible)
	var pend_units: Array = prof.special_pending_units("wp")
	check("2.3b: grid lists exactly this batch's counters", _tiles(app), pend_units.size())
	check_true("2.3b: info line names the arrival batch",
		app.ic_opt_info.text.contains("2.3b：本回合到货"))
	check("2.3b: both buttons disabled while nothing is picked", "%s/%s" % [
		app.ic_opt_box_btn.disabled, app.ic_opt_reg_btn.disabled], "true/true")
	var first_uid := str((pend_units[0] as Dictionary).get("unitId", ""))
	_click(_tile(app, 0))
	check("2.3b: clicking a counter picks it", bool(app.ic_opt_sel.get(first_uid, false)), true)
	check("2.3b: picking one enables both buttons", "%s/%s" % [
		app.ic_opt_box_btn.disabled, app.ic_opt_reg_btn.disabled], "false/false")
	check_true("2.3b: info line counts the picks",
		app.ic_opt_info.text.contains("已选 1 枚"))
	_click(_tile(app, 0))
	check("2.3b: clicking it again un-picks it", bool(app.ic_opt_sel.get(first_uid, false)), false)
	check("2.3b: buttons disable again", app.ic_opt_box_btn.disabled, true)

	# 空选点按钮：报原因、不出账
	var pending_before: int = prof.special_pending.size()
	app.ic_opt_box_btn.pressed.emit()
	check("2.3b: pressing 入盒 with nothing picked changes nothing",
		prof.special_pending.size(), pending_before)

	# ---- 入盒：这批选中的进 Special Assets Box
	_click(_tile(app, 0))
	app.ic_opt_box_btn.pressed.emit()
	var in_box := false
	for e in prof.landing_module().pool_for("wp"):
		if str(e.get("iid", "")) == first_uid:
			in_box = true
	check("2.3b 入盒: the picked counter lands in the Special Assets Box", in_box, true)
	var still := false
	for u in prof.special_pending_units("wp"):
		if str((u as Dictionary).get("unitId", "")) == first_uid:
			still = true
	check("2.3b 入盒: the picked counter leaves the waiting batch", still, false)
	check("2.3b 入盒: selection is cleared after the commit", app.ic_opt_sel.size(), 0)
	var grid_after: int = _tiles(app)
	var want_after: int = prof.special_pending_units("wp").size()
	if want_after == 0:
		want_after = prof.landing_module().pool_for("wp").size()
	check("2.3b 入盒: the grid switches to what is left (batch or Box)",
		grid_after, want_after)

	# ---- 地面增援：余下的整批转本回合末 5.3b
	var rest: Array = prof.special_pending_units("wp")
	if not rest.is_empty():
		for u in rest:
			for i in range(_tiles(app)):
				var t := _tile(app, i)
				if t != null and str(t.get_meta("uid", "")) == str(u.get("unitId", "")):
					_click(t)
		var due_before: int = gs.due_reinforcements.size()
		app.ic_opt_reg_btn.pressed.emit()
		check("2.3b 地面增援: a reinforcement batch is queued",
			gs.due_reinforcements.size(), due_before + 1)
		check("2.3b 地面增援: nothing is left waiting",
			prof.special_pending_units("wp").size(), 0)
		check("2.3b 地面增援: the window hands the view to the side still owing",
			app._viewer_side(), "nato")
		check_true("that side still gets the two-way buttons", app.ic_opt_actions.visible)

	# ---- 窗口隔离：对手方的到货不进本方窗
	check_true("isolation: the opponent side also has a waiting batch",
		not prof.special_pending_for("nato").is_empty())
	check("isolation: window lists own side only",
		app._ic_opt_pending(prof, "wp").size(), prof.special_pending_for("wp").size())
	app.state.active_side = "nato"
	app.ic_opt_sig = ""
	app._refresh_ic_opt_window()
	var grid_ids: Array = []
	for i in range(_tiles(app)):
		grid_ids.append(str(_tile(app, i).get_meta("uid", "")))
	var nato_ids: Array = []
	for u in prof.special_pending_units("nato"):
		nato_ids.append(str((u as Dictionary).get("unitId", "")))
	check_true("isolation: switching sides switches the window to that side's batch",
		grid_ids.size() == nato_ids.size())
	app.state.active_side = "wp"

	# ---- 闸门：待选未决不许过准备阶段（对手那批还没定，换到它的时段也不放行）
	gs.active_side = "nato"
	check_true("2.3b gate: phase end is blocked while a batch is waiting",
		str(prof.phase_end_block(gs)).begins_with("2.3b"))
	gs.active_side = "wp"

	# 收尾：把对手那批也定掉，窗口才回到常态（不再钉住），下面才验关窗与互斥
	var rest_ids: Array = []
	for u in prof.special_pending_units("nato"):
		rest_ids.append(str((u as Dictionary).get("unitId", "")))
	prof.resolve_special_pending(gs, "nato", rest_ids, "box")
	app.ic_opt_sig = ""
	app._refresh_ic_opt_window()

	# 关窗 / 与回合援军窗互斥
	app.ic_opt_btn.pressed.emit()
	check_true("IC: clicking the tool button again hides the window", not app.ic_opt_window.visible)
	app.track_window.visible = true
	app.ic_opt_btn.pressed.emit()
	check_true("overlap: opening the box window closes the track window", not app.track_window.visible)
	app._open_track_window(1, {"nato_units": ["IC5761"]})
	check_true("overlap: opening the track window closes the box window", not app.ic_opt_window.visible)
	app.track_window.visible = false

	# ---- 1945（10.1）：钩子仍在，盒里没有登陆算子也不崩
	root.remove_child(app)
	app.queue_free()
	await process_frame
	var app3 = await _boot(packed, "iron-curtain", "10.1")
	var prof3 = app3.state.profile
	check_true("1945: the box button still shown", app3.ic_opt_btn.visible)
	app3.ic_opt_btn.pressed.emit()
	check("1945: the window opens", app3.ic_opt_window.visible, true)
	check("1945: title still names the side", app3.ic_opt_title.text.begins_with("特殊资产盒 · "), true)
	check("1945: nothing to pick yet → no two-way buttons", app3.ic_opt_actions.visible, false)
	check_true("1945: top counts still render", _count_text(app3).contains("核武"))

	print("IC SPECIAL ASSETS BOX UI  pass=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)

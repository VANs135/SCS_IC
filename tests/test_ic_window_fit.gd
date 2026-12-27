extends SceneTree

## IC 浮窗按内容收紧（airbox / spec / landings / ic_opt / runup 五扇）：
##  - 内容少时窗高 = 内容高（不再固定 520 / 拉到屏底那一大块空白）
##  - 内容多时被视口剩余高封顶，多出的部分由清单滚动（和以前一样）
##  - 两种视口（896×414 设计视口 / 1200×620 宽视口）都不裁内容
## 运行：godot --headless --path . --script tests/test_ic_window_fit.gd

var fails := 0
var passes := 0
const V_DESIGN := Vector2(896, 414)
const V_BIG := Vector2(1200, 620)


func check_true(label: String, cond: bool) -> void:
	if cond:
		passes += 1
	else:
		fails += 1
		print("FAIL  %s" % label)


func _init() -> void:
	call_deferred("_run")


func _war_start(gs) -> void:
	gs.profile.mode = "war"
	gs.profile.war_turn = 1
	gs._begin_turn()


## 布局之后的内容实测高：PanelContainer 最小高（边框+边距+非滚动部分+间隔）+ 清单内容高。
func _content_need(win: PanelContainer) -> float:
	var need: float = win.get_combined_minimum_size().y
	for c in win.get_child(0).get_child(0).get_children():
		if c is ScrollContainer and c.get_child_count() > 0:
			need += (c.get_child(0) as Control).get_combined_minimum_size().y
	return need


func _cap_of(a, win: PanelContainer) -> float:
	var vh: float = a.size.y
	if win == a.ic_opt_window:
		return vh - 110.0
	return vh - win.position.y - 32.0


func _check_fit(tag: String, a, win: PanelContainer) -> void:
	await process_frame
	await process_frame
	var need: float = _content_need(win)
	var cap: float = _cap_of(a, win)
	var h: float = win.size.y
	print("FIT  %-24s h=%5.1f need=%5.1f cap=%5.1f" % [tag, h, need, cap])
	check_true("%s 窗高不裁内容 (h=%.0f need=%.0f cap=%.0f)" % [tag, h, need, cap],
		h + 1.5 >= minf(need, cap))
	check_true("%s 窗高不超内容 (h=%.0f need=%.0f)" % [tag, h, need], h <= need + 16.0)
	check_true("%s 窗在视口内 (bottom=%.0f vh=%.0f)" % [tag, win.position.y + h, a.size.y],
		not win.visible or win.position.y + h <= a.size.y + 0.5)


func _set_view(a, v: Vector2) -> void:
	a.size = v
	a.position = Vector2.ZERO
	a._refresh()


func _run() -> void:
	var packed = load("res://main.tscn")
	var a = packed.instantiate()
	a.work_id = "iron-curtain"
	a.scenario_id = "10.3"
	a.game_mode = "SOLO"
	a.game_seed = 20261225
	root.add_child(a)
	for i in range(3):
		await process_frame
	_set_view(a, V_DESIGN)
	var gs = a.state
	_war_start(gs)

	# ---- airWar 指派（名册长，被视口剩余高封顶）
	_set_view(a, V_DESIGN)
	await _check_fit("896 airWar/assign", a, a.airbox_window)
	# 批次52：名册按任务面分类分页（一页只列同类机），内容不再溢出，窗口按内容收紧且不超封顶。
	check_true("896 airWar/assign 不超视口剩余高 (h=%.0f)" % a.airbox_window.size.y,
		a.airbox_window.size.y <= 331.0)
	_set_view(a, V_BIG)
	await _check_fit("1200 airWar/assign", a, a.airbox_window)
	check_true("1200 airWar/assign 比旧固定高(536)矮 (h=%.0f)" % a.airbox_window.size.y,
		a.airbox_window.size.y < 520.0)

	# ---- ic_opt 窗（宽视口下按内容收）
	if not a.ic_opt_window.visible:
		a._ic_opt_toggle()
	await _check_fit("1200 ic_opt", a, a.ic_opt_window)
	check_true("1200 ic_opt 比旧上限(460)矮 (h=%.0f)" % a.ic_opt_window.size.y,
		a.ic_opt_window.size.y <= 452.0)
	a._ic_opt_toggle()
	await process_frame

	# ---- 空战走完（内容变少 → 窗跟着矮下来）
	a._airbox_confirm("wp")
	a._airbox_confirm("nato")
	a._airbox_resolve_superiority()
	a._airbox_potential_check()
	a._airbox_resolve_losses()
	a._refresh()
	await _check_fit("1200 airWar/done", a, a.airbox_window)
	# 批次47：名册行头加 26px 算子缩略图（行高 15→26），done 窗 323→443，仍比旧固定高 536 矮近 100。
	check_true("1200 airWar/done 比旧固定高(536)矮一大截 (h=%.0f)" % a.airbox_window.size.y,
		a.airbox_window.size.y < 470.0)

	# ---- 特种弹药窗
	_set_view(a, V_BIG)
	a._on_action("end")
	await _check_fit("1200 specialMunitions", a, a.spec_window)
	check_true("1200 specialMunitions 按内容收紧 (h=%.0f)" % a.spec_window.size.y,
		a.spec_window.size.y < 260.0)
	a._spec_release("chemical")
	a._spec_aim("chemical")
	a._refresh()
	await _check_fit("1200 spec aim on", a, a.spec_window)
	check_true("1200 spec aim on 按内容收紧 (h=%.0f)" % a.spec_window.size.y,
		a.spec_window.size.y < 280.0)
	a._spec_aim("chemical")
	a._spec_finish()
	a._refresh()
	await process_frame
	a._spec_finish()
	a._refresh()
	await process_frame
	a._on_action("end")

	# ---- 登陆窗
	_set_view(a, V_DESIGN)
	await _check_fit("896 landings", a, a.land_window)
	check_true("896 landings 不再拉满 330 (h=%.0f)" % a.land_window.size.y,
		a.land_window.size.y < 230.0)
	_set_view(a, V_BIG)
	await _check_fit("1200 landings", a, a.land_window)
	check_true("1200 landings 按内容收紧 (h=%.0f)" % a.land_window.size.y,
		a.land_window.size.y < 230.0)

	# ---- 地面打击（airbox 复用）
	a._on_action("end")
	_set_view(a, V_BIG)
	await _check_fit("1200 groundStrikes", a, a.airbox_window)
	a.queue_free()
	await process_frame

	# ---- Run-Up 窗（10.1 开局 Run-Up → 移动阶段才出）
	var a2 = packed.instantiate()
	a2.work_id = "iron-curtain"
	a2.scenario_id = "10.1"
	a2.game_mode = "SOLO"
	a2.game_seed = 20261225
	root.add_child(a2)
	for i in range(3):
		await process_frame
	a2.size = V_BIG
	a2.position = Vector2.ZERO
	var g2 = a2.state
	if g2.phase_key() == "reinforcement":
		g2.end_phase()
	a2._refresh()
	await process_frame
	await _check_fit("1200 runup", a2, a2.runup_window)
	check_true("1200 runup 按内容收紧 (h=%.0f)" % a2.runup_window.size.y, a2.runup_window.size.y < 210.0)
	# Run-Up 窗压窄（旧 398），且 Run-Up 阶段选堆叠时堆叠窗要让位（旧时两窗同落 (10,52)，被整块盖住）。
	check_true("1200 runup 窗宽压窄 (w=%.0f)" % a2.runup_window.size.x, a2.runup_window.size.x <= 300.0)
	var open_side := str(g2.active_side)
	var open_hx := ""
	for raw in g2.unit_state:
		var uid2 := str(raw)
		if uid2 == "" or str(g2.unit_state[uid2].get("hex", "")) == "":
			continue
		if g2.unit_side(uid2) == open_side and g2.is_alive(uid2):
			open_hx = str(g2.unit_state[uid2].get("hex", ""))
			break
	check_true("runup: 选堆叠前有可选格", open_hx != "")
	a2._on_hex_clicked(open_hx)
	await process_frame
	await process_frame
	await process_frame
	var rw := Rect2(a2.runup_window.position, a2.runup_window.size)
	var pw := Rect2(a2.panel.position, a2.panel.size)
	check_true("1200 runup: 堆叠窗可见", a2.panel.visible)
	check_true("1200 runup: 堆叠窗不压 Run-Up 窗 (panel=%s runup=%s)" % [str(pw), str(rw)],
		not rw.intersects(pw))
	check_true("1200 runup: 堆叠窗在视口内 (panel=%s vp=%s)" % [str(pw), str(a2.size)],
		pw.position.x >= 0.0 and pw.position.y >= 0.0 \
		and pw.position.x + pw.size.x <= a2.size.x + 0.5 \
		and pw.position.y + pw.size.y <= a2.size.y + 0.5)
	a2.size = V_DESIGN
	a2._refresh()
	await process_frame
	await process_frame
	await process_frame
	rw = Rect2(a2.runup_window.position, a2.runup_window.size)
	pw = Rect2(a2.panel.position, a2.panel.size)
	check_true("896 runup: 堆叠窗不压 Run-Up 窗 (panel=%s runup=%s)" % [str(pw), str(rw)],
		not rw.intersects(pw))
	check_true("896 runup: 堆叠窗在视口内 (panel=%s vp=%s)" % [str(pw), str(a2.size)],
		pw.position.x >= 0.0 and pw.position.y >= 0.0 \
		and pw.position.x + pw.size.x <= a2.size.x + 0.5 \
		and pw.position.y + pw.size.y <= a2.size.y + 0.5)
	a2.queue_free()
	await process_frame

	print("IC WINDOW FIT  passes=%d  fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
extends SceneTree

## Iron Curtain 批次 49 · 左下角原因信息框（四作式精简 UI 的配套反馈）：
##  - _why(text)：左下角短暂显示（2.6s 单发定时器），>42 字截断，空串忽略；
##    胜算条 odds_pill 可见时上移让位；
##  - _why_on_disabled / _on_disabled_btn_input：置灰按钮（保持 disabled）被左键或触摸时
##    在左下角说明原因，可反复改 meta 原因；右键、可用按钮不弹；
##  - 规则拒绝（_airbox_err / _spec_err）与 state.notice（_refresh 统一出口）走左下原因框，
##    不覆盖顶部 toast。
## 运行：godot --headless --path . --script tests/test_ic_why_box.gd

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


func _boot(packed, work_id: String, scenario_id: String):
	var app = packed.instantiate()
	app.work_id = work_id
	app.scenario_id = scenario_id
	app.game_mode = "SOLO"
	app.game_seed = 20261226
	root.add_child(app)
	await process_frame
	await process_frame
	await process_frame
	app._refresh()
	return app


func _run() -> void:
	var packed = load("res://main.tscn")
	var app = await _boot(packed, "iron-curtain", "10.5")
	check_true("app booted (IC 10.5)", app.state != null)

	# ---------- 部件 ----------
	check_true("why box built", app.why_box != null and app.why_label != null and app.why_timer != null)
	check("why box hidden initially", app.why_box.visible, false)
	check("why timer one-shot", app.why_timer.one_shot, true)
	check("why timer 2.6s", app.why_timer.wait_time, 2.6)
	check("why box ignores mouse", app.why_box.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	check_true("why box above panels", app.why_box.z_index >= 30)

	# ---------- _why：短句 + 位置 ----------
	app._why("现在不是本方操作时段")
	await process_frame
	check_true("_why shows box", app.why_box.visible)
	check("label text", app.why_label.text, "现在不是本方操作时段")
	var vh: float = app.size.y if app.size.y > 1.0 else app.get_viewport_rect().size.y
	check("why box x = 10 (left)", app.why_box.position.x, 10.0)
	check_true("why box sits near the bottom",
		app.why_box.position.y <= vh - 10.0 and app.why_box.position.y >= vh - 10.0 - 60.0)
	check("why timer running", app.why_timer.is_stopped(), false)

	# odds_pill 可见 → 上移让位
	app.odds_pill.visible = true
	app._why("带胜算条")
	await process_frame
	var y_with_pill: float = app.why_box.position.y
	app.odds_pill.visible = false
	app._why("带胜算条")
	await process_frame
	check_true("odds pill pushes why box up", y_with_pill < app.why_box.position.y)
	app.odds_pill.visible = false

	# ---------- 截断 ----------
	var long := "一二三四五六七八九十".repeat(6)
	app._why(long)
	check("truncated to 42 chars", app.why_label.text.length(), 42)
	check_true("truncated ends with ellipsis", app.why_label.text.ends_with("…"))

	# ---------- 空串忽略 ----------
	app.why_box.visible = false
	app._why("")
	check("empty text keeps box hidden", app.why_box.visible, false)

	# ---------- 到点隐藏 ----------
	app._why("到点隐藏")
	check_true("shown before timeout", app.why_box.visible)
	app.why_timer.timeout.emit()
	check("timeout hides box", app.why_box.visible, false)

	# ---------- 置灰按钮点击原因 ----------
	var b := Button.new()
	b.disabled = true
	app.add_child(b)
	var reason := "本年代没有 POMCUS 站点"
	app._why_on_disabled(b, reason)
	check_true("why meta stored", b.has_meta("why") and str(b.get_meta("why")) == reason)
	check_true("why hooked once", b.has_meta("why_hooked"))

	app.why_box.visible = false
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	app._on_disabled_btn_input(ev, b)
	check_true("disabled left click shows why", app.why_box.visible)
	check("disabled click text", app.why_label.text, reason)
	check("button stays disabled", b.disabled, true)

	# 右键不弹
	app.why_box.visible = false
	var ev_r := InputEventMouseButton.new()
	ev_r.button_index = MOUSE_BUTTON_RIGHT
	ev_r.pressed = true
	app._on_disabled_btn_input(ev_r, b)
	check("right click ignored", app.why_box.visible, false)

	# 可用按钮不弹
	b.disabled = false
	app._on_disabled_btn_input(ev, b)
	check("enabled button ignored", app.why_box.visible, false)
	b.disabled = true

	# 触摸
	app.why_box.visible = false
	var touch := InputEventScreenTouch.new()
	touch.pressed = true
	app._on_disabled_btn_input(touch, b)
	check_true("touch shows why", app.why_box.visible)

	# 常驻按钮改原因（不重复挂信号）
	app.why_box.visible = false
	app._why_on_disabled(b, "先掷续掷骰")
	app._on_disabled_btn_input(ev, b)
	check("meta reason updated", app.why_label.text, "先掷续掷骰")

	# 真正走 gui_input 信号（常驻连接生效）
	var hook_count := 0
	for c in b.gui_input.get_connections():
		if str(c.get("callable").get_method()) == "_on_disabled_btn_input":
			hook_count += 1
	check("gui_input hooked exactly once", hook_count, 1)
	app.why_box.visible = false
	b.gui_input.emit(ev)
	check_true("gui_input hook shows why", app.why_box.visible)
	check("gui_input hook text", app.why_label.text, "先掷续掷骰")

	# 真实输入通路：Viewport 本地坐标 push_input 打到置灰按钮 → 仍弹左下原因框
	app.visible = false
	var probe_host := Control.new()
	probe_host.position = Vector2.ZERO
	probe_host.size = Vector2(64, 64)
	root.add_child(probe_host)
	var pb := Button.new()
	pb.text = "P"
	pb.disabled = true
	pb.position = Vector2(4, 4)
	pb.size = Vector2(56, 30)
	probe_host.add_child(pb)
	app._why_on_disabled(pb, "真点击原因")
	await process_frame
	await process_frame
	app.why_box.visible = false
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.button_mask = MOUSE_BUTTON_MASK_LEFT
	press.position = Vector2(20, 15)
	root.push_input(press, true)
	await process_frame
	check_true("pushed click on disabled button shows why", app.why_box.visible)
	check("pushed click text", app.why_label.text, "真点击原因")
	check("pushed click leaves button disabled", pb.disabled, true)
	probe_host.queue_free()
	app.visible = true
	await process_frame

	# ---------- 规则拒绝走左下原因框，不覆盖顶部 toast ----------
	app._toast("前一条提示")
	app.why_box.visible = false
	app._airbox_err("side_locked")
	check_true("airbox err uses why box", app.why_box.visible)
	check("airbox err text", app.why_label.text, "本方已确认指派")
	check_true("airbox err does not replace toast",
		app.toast.visible and app.toast_label.text == "前一条提示")
	app.why_box.visible = false
	app._spec_err("entry_stripe")
	check_true("spec err uses why box", app.why_box.visible)
	check("spec err text", app.why_label.text, "东缘入场带格不可瞄准")
	app.why_box.visible = false
	app._airbox_err("role_or_weather")
	check("airbox role/weather text", app.why_label.text, "派不进这个盒：角色面不符，或浓雾只收全天候机")
	app.why_box.visible = false
	app._spec_err("not_released")
	check("spec not_released text", app.why_label.text, "先【释放】再【打击】")

	# ---------- state.notice 统一出口 ----------
	app.why_box.visible = false
	app.state.notice = "规则拒绝：测试"
	app._refresh()
	check_true("_refresh routes notice to why box", app.why_box.visible)
	check("notice text in why box", app.why_label.text, "规则拒绝：测试")
	check("notice consumed", app.state.notice, "")
	check_true("notice not routed to toast", app.toast_label.text != "规则拒绝：测试")

	# ---------- 联机/单机不可操作原因 ----------
	app.local_side = ""
	check("solo not-operable reason", app._not_operable_reason(), "现在不是本方操作时段")

	print("IC WHY BOX  passes=%d  fails=%d" % [passes, fails])
	quit(1 if fails > 0 else 0)
extends SceneTree

## 局内「设置」窗：表格按钮搬到底栏最左边（和图层开关一个形制）、底栏按钮靠右排，
## 右上 ≡ 菜单里「表格」换成「设置」，点了就在局内改设置（全屏 / 界面缩放 / 音乐音量 / 盘面填色 / 恢复默认），
## 改完即时生效并落 AppSettings（同一份 settings.cfg），窗是小浮窗、非模态、Esc 只收窗。
## 运行：godot --headless --path . --script tests/test_ic_game_settings.gd

var fails := 0
var passes := 0
var app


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


func _press_esc() -> void:
	var ev := InputEventAction.new()
	ev.action = "ui_cancel"
	ev.pressed = true
	app._unhandled_input(ev)


func _run() -> void:
	# 测试别动玩家真档：settings.cfg 指到临时文件，跑完还原内存里的值。
	var old_path := AppSettings.settings_path
	var old_full := AppSettings.fullscreen
	var old_scale := AppSettings.ui_scale
	var old_vol := AppSettings.bgm_volume
	var old_style := AppSettings.fill_style
	var old_staff := AppSettings.staff_enabled
	var tmp := "user://test_game_settings_settings.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp))
	AppSettings.settings_path = tmp
	# 参谋是测试中的可选功能：这测例按默认关（关=对局里不出现参谋入口）来验。
	AppSettings.staff_enabled = false

	app = load("res://main.tscn").instantiate()
	app.work_id = "iron-curtain"
	app.scenario_id = "10.1"
	app.game_mode = "SOLO"
	root.add_child(app)
	for i in 3:
		await process_frame
	app.size = Vector2(1280, 900)
	app.position = Vector2.ZERO
	app._refresh()
	await process_frame

	# ================= 1) 底栏：表格在最左，与图层开关同形制，整排靠右
	check_true("bar: 表格 button exists", app.table_btn != null)
	check("bar: 表格 text", app.table_btn.text, "表格")
	check("bar: same height as 控制区", app.table_btn.custom_minimum_size.y,
		app.toggle_zone.custom_minimum_size.y)
	check("bar: same font size", app.table_btn.get_theme_font_size("font_size"),
		app.toggle_zone.get_theme_font_size("font_size"))
	var bar := app.tool_bar.get_child(0) as BoxContainer
	check("bar: 表格 is first item", bar.get_child(0), app.table_btn)
	check("bar: 控制区 right after it", bar.get_child(1), app.toggle_zone)
	check("bar: right aligned", bar.alignment, BoxContainer.ALIGNMENT_END)
	# 底板宽度按内容收：右边缘贴屏幕右边，左边恰好多出一点余量（不是写死 362）。
	await process_frame
	var vp: Vector2 = app.size
	var bar_rect: Rect2 = app.tool_bar.get_global_rect()
	check_true("bar: right edge hugs screen", absf(bar_rect.end.x - (vp.x - 8.0)) < 2.0)
	check_true("bar: left edge pulled in by content",
		bar_rect.size.x < bar.get_combined_minimum_size().x + 12.0)
	# 点表格仍然开表格窗（搬了位置，行为不变）。
	app.table_btn.pressed.emit()
	await process_frame
	await process_frame
	check_true("bar: 表格 still opens tables", app.tables_window != null and app.tables_window.visible)
	app.tables_window.close()

	# ================= 2) 菜单：表格没了，换成设置
	check("menu: first item is 设置", app.menu_popup.get_item_text(0), "设置")
	check("menu: 设置 id", app.menu_popup.get_item_id(0), 3)
	check("menu: no 表格 left", str(app.menu_popup.get_item_text(0)).find("表格"), -1)
	check("menu: 操作说明 kept", app.menu_popup.get_item_text(1), "操作说明")
	check("menu: 回主菜单 kept", app.menu_popup.get_item_text(app.menu_popup.item_count - 1), "回主菜单")
	check_true("settings: window not built before open", app.game_settings_window == null)

	app._on_menu_id(3)
	await process_frame
	await process_frame
	var w = app.game_settings_window
	check_true("settings: window opens", w != null and w.visible)
	check("settings: backdrop passes clicks", w.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	check("settings: card takes clicks", w._card.mouse_filter, Control.MOUSE_FILTER_STOP)
	check("settings: rows", w.row_titles(),
		["全屏", "界面缩放", "音乐音量", "盘面填色", "参谋（测试中）"])
	check("settings: 全屏 button", w.fullscreen_button().text,
		"开" if AppSettings.fullscreen else "关")
	check("settings: three scale buttons", w._scale_buttons.size(), 3)
	check("settings: three fill buttons", w._fill_buttons.size(), 3)
	check("settings: fill labels", [w.fill_button("soft").text, w.fill_button("clear").text,
		w.fill_button("bold").text], ["柔和", "清晰", "浓显"])
	check_true("settings: volume slider present", w.volume_slider() != null)
	check_true("settings: reset button present", w.reset_button() != null)

	# 小窗：不占屏、贴右上角、没有整屏暗遮罩（要能一边改一边看盘面）。
	await process_frame
	await process_frame
	var wvp: Vector2 = w.get_viewport_rect().size
	check_true("compact: not full screen",
		w.card_size().x < wvp.x * 0.5 and w.card_size().y < wvp.y * 0.6)
	check_true("compact: docked to top right",
		absf(w.card_position().x + w.card_size().x - (wvp.x - 14.0)) < 2.0 and w.card_position().y < 80.0)
	var dims := 0
	for c in w.get_children():
		if c is ColorRect and c.size.x >= wvp.x * 0.9 and c.size.y >= wvp.y * 0.9:
			dims += 1
	check("compact: no background dim", dims, 0)

	# ================= 3) 改设置：即时生效 + 落盘
	# 盘面填色：选中态跟着走，board 立刻按新档画，cfg 里也写进去。
	app.board.fill_style = ""
	AppSettings.set_fill_style("clear")
	w._sync()
	var alpha_clear: float = app.board.fill_alpha(0.2)
	w.fill_button("bold").pressed.emit()
	await process_frame
	check("fill: bold applied", AppSettings.fill_style, "bold")
	check_true("fill: board alpha got denser", app.board.fill_alpha(0.2) > alpha_clear)
	check("fill: cfg written", _cfg_value("board", "fill_style"), "bold")
	check("fill: bold segment highlighted", w._fill_buttons["bold"].get_theme_color("font_color").is_equal_approx(
		Color(0.93, 0.96, 1.0)), true)
	check("fill: soft segment dimmed", w._fill_buttons["soft"].get_theme_color("font_color").is_equal_approx(
		Color(0.66, 0.75, 0.87)), true)
	w.fill_button("soft").pressed.emit()
	check("fill: soft applied", AppSettings.fill_style, "soft")

	# 界面缩放：三档与主菜单一致，选哪档就落哪档。
	w.scale_button(1.25).pressed.emit()
	check("scale: 125% applied", AppSettings.ui_scale, 1.25)
	check("scale: cfg written", _cfg_value("display", "ui_scale"), 1.25)
	w.scale_button(1.0).pressed.emit()
	check("scale: back to 100%", AppSettings.ui_scale, 1.0)
	# 换缩放会换掉整屏逻辑尺寸：窗要跟着重新贴回右上角，别跑到屏外。
	w.scale_button(1.5).pressed.emit()
	await process_frame
	await process_frame
	await process_frame
	var svp: Vector2 = w.get_viewport_rect().size
	check_true("scale: card re-docks after scale change",
		w.card_position().x >= 0.0
		and absf(w.card_position().x + w.card_size().x - (svp.x - 14.0)) < 3.0)
	w.scale_button(1.0).pressed.emit()

	# 音乐音量：进局后主菜单那份背景音乐照常在播，拖了要落盘（并即时刷到播放器，见 test_bgm.gd 第 6 节）。
	w.volume_slider().value = 35.0
	await process_frame
	check("volume: applied", AppSettings.bgm_volume, 35)
	check("volume: label follows", w._vol_label.text, "35%")
	check("volume: cfg written", _cfg_value("audio", "bgm_volume"), 35)

	# 全屏：按一下切一档，文案跟着翻，再按回来（headless 下窗口模式改不动，只看状态）。
	var before_full: bool = AppSettings.fullscreen
	w.fullscreen_button().pressed.emit()
	check("fullscreen: toggled", AppSettings.fullscreen, not before_full)
	check("fullscreen: label follows", w.fullscreen_button().text,
		"开" if AppSettings.fullscreen else "关")
	w.fullscreen_button().pressed.emit()
	check("fullscreen: toggled back", AppSettings.fullscreen, before_full)

	# 参谋（测试中）：默认关 → 对局里根本没有参谋入口；在设置里打开当场生效，cfg 落盘。
	check_true("staff: switch present", w.staff_button() != null)
	check("staff: default off", AppSettings.staff_enabled, false)
	check("staff: label off", w.staff_button().text, "关")
	check("staff: dock gated off", app._staff_dock_available(), false)
	w.staff_button().pressed.emit()
	await process_frame
	check("staff: switch on", AppSettings.staff_enabled, true)
	check("staff: label follows", w.staff_button().text, "开")
	check("staff: cfg written", _cfg_value("game", "staff_enabled"), true)
	check_true("staff: marked as under test", "测试中" in w.staff_button().tooltip_text)
	w.staff_button().pressed.emit()
	check("staff: switch back off", AppSettings.staff_enabled, false)
	check("staff: cfg written off", _cfg_value("game", "staff_enabled"), false)

	# 恢复默认：全屏关、缩放 100%、音量回默认、填色回清晰。
	w.fill_button("bold").pressed.emit()
	w.scale_button(1.5).pressed.emit()
	w.reset_button().pressed.emit()
	await process_frame
	check("reset: fill clear", AppSettings.fill_style, "clear")
	check("reset: scale 100%", AppSettings.ui_scale, 1.0)
	check("reset: volume default", AppSettings.bgm_volume, AppSettings.DEFAULT_BGM_VOLUME)
	check("reset: volume label", w._vol_label.text, "%d%%" % AppSettings.DEFAULT_BGM_VOLUME)
	check("reset: fullscreen off", AppSettings.fullscreen, false)
	check("reset: staff back off", AppSettings.staff_enabled, false)

	# ================= 4) 收窗：完成 / 关闭 / Esc，都不改这一局
	w.done_button().pressed.emit()
	check_true("close: 完成 closes", not w.visible)
	app._on_menu_id(3)
	await process_frame
	check_true("close: reopen", w.visible)
	_press_esc()
	check_true("close: Esc closes", not w.visible)
	check_true("close: game still running", app.state != null and not app.state.game_over)
	app._on_menu_id(3)
	await process_frame
	w._close_button.pressed.emit()
	check_true("close: 关闭 button closes", not w.visible)

	# ================= 5) 与表格窗互斥：同一角落只留一只
	app.table_btn.pressed.emit()
	await process_frame
	await process_frame
	app._on_menu_id(3)
	await process_frame
	check_true("mutex: settings open", w.visible)
	check_true("mutex: tables closed by settings", not app.tables_window.visible)
	app.table_btn.pressed.emit()
	await process_frame
	check_true("mutex: tables open again", app.tables_window.visible)
	check_true("mutex: settings closed by tables", not w.visible)
	app.tables_window.close()
	w.close()

	# 恢复玩家真档
	AppSettings.settings_path = old_path
	AppSettings.fullscreen = old_full
	AppSettings.ui_scale = old_scale
	AppSettings.bgm_volume = old_vol
	AppSettings.fill_style = old_style
	AppSettings.staff_enabled = old_staff

	print("TOTAL PASS=%d FAIL=%d" % [passes, fails])
	quit(1 if fails > 0 else 0)


func _cfg_value(section: String, key: String):
	var cfg := ConfigFile.new()
	if cfg.load(AppSettings.settings_path) != OK:
		return null
	return cfg.get_value(section, key, null)

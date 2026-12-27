extends SceneTree

## Iron Curtain 对局内 UI 合成器皮肤：与主菜单（home.gd）同一套深靛玻璃 +
## 青/品红霓虹描边与外发光，替换旧的暖米色/琥珀皮肤。
##  - _style()：圆角 >= 5 的按钮/面板带同色外发光；< 5 的小格子保持平涂；
##  - 顶栏/底栏/阶段芯片/天气卡/模式横幅/结算卡/堆叠窗/操作说明窗各自带霓虹光晕；
##  - 批次44：参谋室（气泡卡/按钮/输入框/立绘名牌）也从旧纸质便签换成同一套合成器皮肤；
##  - 盘面底色与网格线换成冷靛色，菜单图标默认色为冷白。
## 运行：godot --headless --path . --script tests/test_ic_ui_skin.gd

const Portrait = preload("res://scripts/ui/staff_portrait.gd")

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


func _rgb(c: Color) -> Array:
	return [c.r, c.g, c.b]


func _run() -> void:
	var app = load("res://main.tscn").instantiate()
	app.work_id = "iron-curtain"
	app.scenario_id = "10.1"
	app.game_mode = "SOLO"
	app.game_seed = 20261227
	root.add_child(app)
	for i in range(3):
		await process_frame

	var cyan := Color(0.52, 0.86, 1.0)
	# ---------- _style：圆角阈值与同色外发光
	var s5: StyleBoxFlat = app._style(Color(0.062, 0.078, 0.155), cyan, 5)
	check("style r5 glow size", s5.shadow_size, 4)
	check("style r5 glow rgb", _rgb(s5.shadow_color), _rgb(cyan))
	check_true("style r5 glow alpha", absf(s5.shadow_color.a - cyan.a * 0.45) < 0.001)
	check("style r4 flat (小格子不发光)", app._style(Color(0.062, 0.078, 0.155), cyan, 4).shadow_size, 0)
	check("style r8 glow size", app._style(Color(0.062, 0.078, 0.155), cyan, 8).shadow_size, 4)

	# ---------- 顶栏芯片 / 天气卡 / 底栏 / 结束阶段
	var top: StyleBoxFlat = app._top_style()
	check("top style glow", top.shadow_size, 4)
	check_true("top style cool border", top.border_color.b > top.border_color.r)
	check_true("top style indigo bg", top.bg_color.b > top.bg_color.r * 2.0)
	var chip_style: StyleBoxFlat = app.weather_chip.get_theme_stylebox("panel")
	check("weather chip glow", chip_style.shadow_size, 4)
	check_true("weather chip indigo bg", chip_style.bg_color.b > chip_style.bg_color.r * 2.0)
	check_true("weather chip cool border", chip_style.border_color.b > chip_style.border_color.r)
	var wstyle: StyleBoxFlat = app._weather_style()
	check("weather popup glow", wstyle.shadow_size, 4)
	var tool: StyleBoxFlat = app._tool_style()
	check("tool style glow", tool.shadow_size, 3)
	check_true("tool style indigo bg", tool.bg_color.b > tool.bg_color.r * 2.0)
	var end_style: StyleBoxFlat = app.end_button.get_theme_stylebox("normal")
	check("end button glow", end_style.shadow_size, 4)
	check_true("end button cool border", end_style.border_color.b > end_style.border_color.r)
	check_true("end button teal bg", end_style.bg_color.g > end_style.bg_color.r)

	# ---------- 横幅 / 结算卡 / 对话框
	var pb: StyleBoxFlat = app.phase_banner.get_theme_stylebox("panel")
	check("phase banner glow", pb.shadow_size, 5)
	check_true("phase banner cool border", pb.border_color.b > pb.border_color.r)
	var mb: StyleBoxFlat = app.mode_banner.get_theme_stylebox("panel")
	check("mode banner glow", mb.shadow_size, 4)
	check_true("mode banner magenta border", mb.border_color.r > mb.border_color.g)
	var rc: StyleBoxFlat = app.result_card.get_theme_stylebox("panel")
	check("result card glow size", rc.shadow_size, 10)
	check_true("result card cyan glow", rc.shadow_color.b > rc.shadow_color.r)
	var ds: StyleBoxFlat = app.dialog.get_theme_stylebox("panel")
	check("dialog glow", ds.shadow_size, 4)
	check_true("dialog indigo bg", ds.bg_color.b > ds.bg_color.r * 2.0)

	# ---------- 左侧堆叠窗
	var ap := ActionPanel.new()
	ap.setup(app.state)
	var aps: StyleBoxFlat = ap.get_theme_stylebox("panel")
	check("stack panel glow size", aps.shadow_size, 10)
	check_true("stack panel cyan glow", aps.shadow_color.b > aps.shadow_color.r)
	check("stack button glow", ap._style(ActionPanel.C_PANEL, ActionPanel.C_AMBER, 6).shadow_size, 4)
	check("stack small card flat", ap._style(ActionPanel.C_PANEL, ActionPanel.C_LINE, 4).shadow_size, 0)
	check("stack selected row glow", ap._row_style(true).shadow_size, 3)
	check("stack unselected row flat", ap._row_style(false).shadow_size, 0)
	ap.free()

	# ---------- 操作说明窗
	var gw = load("res://scripts/ui/guide_window.gd").new()
	root.add_child(gw)
	await process_frame
	var gs_card: StyleBoxFlat = gw._card.get_theme_stylebox("panel")
	check("guide card glow size", gs_card.shadow_size, 10)
	check_true("guide card cyan glow", gs_card.shadow_color.b > gs_card.shadow_color.r)
	check_true("guide card cool border", gs_card.border_color.b > gs_card.border_color.r)
	gw.queue_free()

	# ---------- 格号提示 / 盘面底色 / 菜单图标
	var ht = load("res://scripts/ui/hex_tip.gd").new()
	var hts: StyleBoxFlat = ht.get_theme_stylebox("panel")
	check("hex tip glow", hts.shadow_size, 4)
	check_true("hex tip cool glow", hts.shadow_color.b > hts.shadow_color.r)
	ht.free()
	check_true("board bg indigo", BoardView.BOARD_BG.b > BoardView.BOARD_BG.r)
	check_true("board grid cool", BoardView.GRID_COLOR.b > BoardView.GRID_COLOR.r)
	var mi := MenuIcon.new()
	check_true("menu icon cool white", mi.color.b > mi.color.r and mi.color.b > 0.9)
	mi.free()

	# ---------- 参谋室（批次44：旧暖米色纸质便签 → 同款深靛玻璃 + 霓虹描边/外发光）
	var sd = app.staff_dock
	check_true("staff dock exists", sd != null and sd.card != null)
	if sd != null and sd.card != null:
		var sb: StyleBoxFlat = sd.card._body
		check("staff bubble glow size", sb.shadow_size, 10)
		check_true("staff bubble cyan glow", sb.shadow_color.b > sb.shadow_color.r)
		check_true("staff bubble indigo bg", sb.bg_color.b > sb.bg_color.r * 2.0)
		check_true("staff bubble cool edge", sb.border_color.b > sb.border_color.r)
		var s_primary: StyleBoxFlat = sd._draft_button.get_theme_stylebox("normal")
		check("staff primary button glow", s_primary.shadow_size, 4)
		check_true("staff primary button cyan edge", s_primary.border_color.b > s_primary.border_color.r)
		check_true("staff primary button indigo bg", s_primary.bg_color.b > s_primary.bg_color.r * 2.0)
		var s_btn: StyleBoxFlat = sd._report.get_theme_stylebox("normal")
		check("staff button glow", s_btn.shadow_size, 4)
		check_true("staff button indigo bg", s_btn.bg_color.b > s_btn.bg_color.r * 2.0)
		check_true("staff button cool edge", s_btn.border_color.b > s_btn.border_color.r)
		var s_field: StyleBoxFlat = sd.input.get_theme_stylebox("normal")
		check("staff input glow", s_field.shadow_size, 4)
		check_true("staff input indigo bg", s_field.bg_color.b > s_field.bg_color.r * 2.0)
		var s_head: StyleBoxFlat = sd._form_pick.get_theme_stylebox("normal")
		check("staff pick glow", s_head.shadow_size, 4)
		check_true("staff portrait tag cyan", Portrait.BRASS.b > Portrait.BRASS.r and Portrait.BRASS.b > 0.9)

	app.queue_free()
	await process_frame
	print("IC UI SKIN  passes=%d  fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
extends SceneTree

## Iron Curtain 批次 31 · 3.2 天气在顶栏时间/天气芯片的显示与说明：
##  - Run-Up：芯片显示「Run-Up N · 紧张度 N · 天气 晴朗」，popup 注明不掷天气、按剧本初值；
##  - 战争回合：芯片显示「战争回合 N/10 · 天气 浓雾/晴朗」，随 on_turn_begin 掷骰变化；
##  - tooltip 一行给 3.2 当前天气效果；popup 行给 3.2 完整效果（Soup 只收 W 全天候机、不得空降；不影响地面/两栖/核化）。
## 运行：godot --headless --path . --script tests/test_ic_weather_ui.gd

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


func _live_children(n: Node) -> Array:
	var out: Array = []
	for c in n.get_children():
		if not c.is_queued_for_deletion():
			out.append(c)
	return out


func _popup_view(app) -> Dictionary:
	app._fill_weather()
	var kids := _live_children(app.weather_body)
	var title := ""
	var lines: Array = []
	for i in range(kids.size()):
		var c: Node = kids[i]
		if i == 0 and c is HBoxContainer:
			for hc in c.get_children():
				if hc is Label:
					title = (hc as Label).text
		elif c is Label:
			lines.append((c as Label).text)
	return {"title": title, "lines": lines}


func _run_logic() -> void:
	var gs = GameState.new()
	gs.load_work("iron-curtain", "10.3", 20261227)
	var prof = gs.profile
	# ---------- Run-Up 开局：按剧本初值 Fair，未掷天气
	check("runup weather label", prof.weather_label(), "晴朗")
	check("runup time label", prof.time_label(gs), "Run-Up 1 · 紧张度 0 · 天气 晴朗")
	check_true("runup tooltip 3.2 fair",
		str(prof.time_tooltip(gs)).begins_with("3.2 天气：晴朗 Fair"))
	var lines: Array = prof.time_lines(gs)
	check("runup lines count", lines.size(), 4)
	check("runup line weather", str(lines[0]), "3.2 天气：晴朗 Fair（全部空军可用，允许空降）")
	check_true("runup line no weather roll", str(lines[1]).contains("Run-Up 不掷天气"))
	check("runup line weather die", str(lines[2]), "每战争回合开始掷 1 骰：1–2 浓雾，3–6 晴朗")
	check("runup line no effect list", str(lines[3]), "不影响空中机动、两栖登陆、地面部队、战斗与核化打击")

	# ---------- 战争回合：on_turn_begin 掷天气 → 芯片文字跟着当前天气走
	prof.mode = "war"
	prof.war_turn = 1
	prof.on_turn_begin(gs)
	var rolled := str(prof.weather_state)
	check_true("war weather rolled fair/soup", rolled in ["Fair", "Soup"])
	var want_wx := "浓雾" if rolled == "Soup" else "晴朗"
	check("war weather label", prof.weather_label(), want_wx)
	check("war time label", prof.time_label(gs), "战争回合 1/10 · 天气 %s" % want_wx)

	prof.weather_state = "Soup"
	check("soup weather label", prof.weather_label(), "浓雾")
	check("soup time label", prof.time_label(gs), "战争回合 1/10 · 天气 浓雾")
	check("soup tooltip", prof.time_tooltip(gs),
		"3.2 天气：浓雾 Soup（仅带 W 的全天候飞机可用、不得空降）；点击查看影响")
	lines = prof.time_lines(gs)
	check("soup lines count", lines.size(), 3)
	check("soup line weather", str(lines[0]), "3.2 天气：浓雾 Soup（仅带 W 全天候机可用，不得空降）")
	check("soup line weather die", str(lines[1]), "每战争回合开始掷 1 骰：1–2 浓雾，3–6 晴朗")
	check("soup line no effect list", str(lines[2]), "不影响空中机动、两栖登陆、地面部队、战斗与核化打击")

	prof.weather_state = "Fair"
	check("fair war time label", prof.time_label(gs), "战争回合 1/10 · 天气 晴朗")
	check("fair war tooltip", prof.time_tooltip(gs),
		"3.2 天气：晴朗 Fair（全部空军可用、允许空降）；点击查看影响")
	lines = prof.time_lines(gs)
	check("fair war lines count", lines.size(), 3)
	check("fair war line weather", str(lines[0]), "3.2 天气：晴朗 Fair（全部空军可用，允许空降）")


func _run_ui() -> void:
	var packed = load("res://main.tscn")
	var app = packed.instantiate()
	app.work_id = "iron-curtain"
	app.scenario_id = "10.3"
	app.game_mode = "SOLO"
	app.game_seed = 20261227
	root.add_child(app)
	await process_frame
	await process_frame
	await process_frame

	var gs = app.state
	check_true("ui: 10.3 loaded", gs != null and gs.profile != null)
	if gs == null or gs.profile == null:
		app.queue_free()
		await process_frame
		return
	app._refresh()
	await process_frame
	check_true("ui: weather chip label visible", app.weather_label.visible)
	check("ui: runup chip text", app.weather_label.text, "Run-Up 1 · 紧张度 0 · 天气 晴朗")
	check_true("ui: runup chip tooltip 3.2", str(app.weather_chip.tooltip_text).begins_with("3.2 天气：晴朗 Fair"))
	var view := _popup_view(app)
	check("ui: runup popup title", str(view.get("title", "")), "第 1 回合 · Run-Up 1 · 紧张度 0 · 天气 晴朗")
	check("ui: runup popup has 4 lines", (view.get("lines", []) as Array).size(), 4)

	# 切到战争回合（Soup）：芯片与 popup 都换成 3.2 的 Soup 口径
	gs.profile.mode = "war"
	gs.profile.war_turn = 2
	gs.profile.weather_state = "Soup"
	app._refresh()
	await process_frame
	check("ui: war soup chip text", app.weather_label.text, "战争回合 2/10 · 天气 浓雾")
	check_true("ui: war soup chip tooltip", str(app.weather_chip.tooltip_text).begins_with("3.2 天气：浓雾 Soup"))
	view = _popup_view(app)
	check("ui: war soup popup title", str(view.get("title", "")), "第 1 回合 · 战争回合 2/10 · 天气 浓雾")
	check("ui: war soup popup has 3 lines", (view.get("lines", []) as Array).size(), 3)
	check("ui: war soup popup line 1", str((view.get("lines", []) as Array)[0]),
		"3.2 天气：浓雾 Soup（仅带 W 全天候机可用，不得空降）")

	app.queue_free()
	await process_frame


func _run() -> void:
	_run_logic()
	await _run_ui()
	print("IC WEATHER UI  passes=%d  fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
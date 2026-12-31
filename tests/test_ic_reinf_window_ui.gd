extends SceneTree

## Iron Curtain 5.3b 增援窗 UI 验收（逐格手动选格窗）：
##  - 开局停在增援阶段时增援窗自动显示；入场区页签用区名（D）；
##  - 选一枚算子 → 高亮它的 5.3b 入场池 → 点池内格落子 → 窗不自己关（等确认）；
##  - 点池外格被拒；落完一组选项仍在窗口里置灰可回手；
##  - 「确认」→ Run-Up 增援段结算、跳到移动阶段、窗收起；
##  - 「自动入场」→ 按 5.3b 池铺开并收窗（10.5 wp 第一批）；
##  - 无番号 5.3b 批同池并页：页签给通用名「增援」，不留空白。
## 运行：godot --headless --path . --script tests/test_ic_reinf_window_ui.gd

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


func _boot(packed, scenario_id: String):
	var app = packed.instantiate()
	app.work_id = "iron-curtain"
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
	# ---------- 10.3：wp 先手，增援窗在开局就打开
	var app = await _boot(packed, "10.3")
	var gs = app.state
	check("10.3 loaded with IC profile", gs != null and gs.profile != null, true)
	check("10.3 opens on wp", str(gs.active_side), "wp")
	check("10.3 opens in reinforcement", gs.phase_key(), "reinforcement")
	check_true("hold pending at open", gs.reinforcement_hold_pending)
	check_true("ui: reinforcement window visible at open", app.reinf_window.visible)
	check_true("ui: title names the reinforcement window", app.reinf_title.text.contains("增援"))
	check("ui: one entry-area tab (D)", app.reinf_tabs.get_child_count(), 1)
	if app.reinf_tabs.get_child_count() > 0:
		check("ui: tab reads the entry area D", (app.reinf_tabs.get_child(0) as Button).text, "D 区")
	check("ui: window lists the 2 wp counters", app.reinf_list.get_child_count() > 0, true)
	var idx := int(gs.reinforcement_choices[0].get("index", -1))
	check_true("window group has a due index", idx >= 0)

	# 选一枚 → 高亮它的 5.3b 入场池（Entry Area D 的 11 格）
	app._reinf_toggle_unit(idx, "IC5434")
	check("ui: selection recorded", app._reinf_sel, ["IC5434"])
	check("ui: highlight count = legal pool hexes", app._reinf_hexes.size(),
		gs.reinforcement_place_hexes(idx, ["IC5434"]).size())
	check_true("ui: pool has hexes highlighted", app._reinf_hexes.size() > 0)
	check_true("nothing placed yet", not gs.unit_state.has("IC5434"))

	# 点池外格 → 被拒（不发落子）
	check_true("ui: click outside the pool is swallowed", app._on_reinf_pick_hex("40.30"))
	check_true("ui: click outside the pool places nothing", not gs.unit_state.has("IC5434"))

	# 点高亮格 → 落子
	var hx0 := str(app._reinf_hexes[0])
	check_true("ui: click a highlighted hex places IC5434", app._on_reinf_pick_hex(hx0))
	check("ui: IC5434 lands on the clicked hex", str(gs.unit_state.get("IC5434", {}).get("hex", "")), hx0)
	check_true("ui: window stays open after placing (waits for 确认)", app.reinf_window.visible)
	check_true("ui: selection cleared after placing", app._reinf_sel.is_empty())

	# 第二枚落另一格
	app._reinf_toggle_unit(idx, "IC5432")
	check_true("ui: second unit has hexes highlighted", app._reinf_hexes.size() > 0)
	var hx1 := ""
	for h in app._reinf_hexes:
		if str(h) != hx0:
			hx1 = str(h)
			break
	check_true("ui: second unit picks a different hex", hx1 != "")
	check_true("ui: second unit placed", app._on_reinf_pick_hex(hx1))
	check("ui: IC5432 lands on its hex", str(gs.unit_state.get("IC5432", {}).get("hex", "")), hx1)
	check_true("ui: batch done but window still open", app.reinf_window.visible)
	check("ui: done batch shows 0 left in window", int(gs.reinforcement_groups_for("wp")[0].get("count", -1)), 0)

	# 确认 → 结算增援段、跳移动阶段、窗收起
	app._reinf_confirm()
	await process_frame
	check("ui: confirm → movement phase", gs.phase_key(), "movement")
	check_true("ui: hold cleared after confirm", not gs.reinforcement_hold_pending)
	check_true("ui: reinforcement window hidden after confirm", not app.reinf_window.visible)
	check("ui: still wp's turn in movement", str(gs.active_side), "wp")

	# 无番号 + 同池 5.3b 批：页签不留空、并成一页（nato 的两批同池，页签给中文国名全称）
	gs.active_side = "nato"
	gs.reinforcement_choices = gs.reinforcement_groups_for("nato")
	gs.reinforcement_hold_pending = true
	app._reinf_sig = ""
	app._refresh()
	check_true("ui: nato window shown", app.reinf_window.visible)
	check("nato: two same-pool 5.3b batches merge into one page", app.reinf_tabs.get_child_count(), 1)
	if app.reinf_tabs.get_child_count() > 0:
		var tab: Button = app.reinf_tabs.get_child(0)
		check("nato: 5.3b page tab reads the country in Chinese", tab.text, "荷兰")
		check_true("nato: page tooltip lists both groups", tab.tooltip_text.contains("2 组"))
	# 集群页签：军区集群按编制给中文全称、其余按国别；5.3a 点名了区的批次仍回到「区」页签
	var md_tab: Dictionary = gs.profile.reinforcement_cluster(gs,
		{"formation": "Carpathian MD Group", "units": []}, {"areas": []})
	check("ui: MD group tab label is the full cluster name", str(md_tab.get("label", "")),
		"喀尔巴阡军区集群")
	check("ui: MD group tab tip", str(md_tab.get("tip", "")), "喀尔巴阡军区集群")
	check("ui: MD groups get a stable rank before nations", int(md_tab.get("rank", 0)) < 300, true)
	var area_tab: Dictionary = gs.profile.reinforcement_cluster(gs,
		{"formation": "", "areas": ["D"], "units": [{"nation": "hu"}]}, {"areas": ["D"]})
	check("ui: 5.3a area batch keeps the area page (no cluster)", area_tab, {})
	var eg_tab: Dictionary = gs.profile.reinforcement_cluster(gs,
		{"formation": "", "units": [{"nation": "eg"}]}, {"areas": []})
	check("ui: nation cluster tab label", str(eg_tab.get("label", "")), "东德")
	root.remove_child(app)
	app.queue_free()
	await process_frame

	# ---------- 10.5：自动入场按 5.3b 池铺开并收窗
	var app2 = await _boot(packed, "10.5")
	var gs2 = app2.state
	check("10.5 opens on wp", str(gs2.active_side), "wp")
	check("10.5: one wp run-up batch in the window", gs2.reinforcement_choices.size(), 1)
	check_true("10.5: window visible", app2.reinf_window.visible)
	check_true("10.5: unit not placed yet", not gs2.unit_state.has("IC5481"))
	app2._reinf_auto_enter()
	await process_frame
	check("10.5: auto enter settles the run-up reinforcement → movement", gs2.phase_key(), "movement")
	check_true("10.5: IC5481 placed by auto enter", gs2.unit_state.has("IC5481"))
	check_true("10.5: placed in Entry Area C",
		gs2.entry_area_hexes("C").has(str(gs2.unit_state.get("IC5481", {}).get("hex", ""))))
	check_true("10.5: window hidden after auto enter", not app2.reinf_window.visible)
	root.remove_child(app2)
	app2.queue_free()
	await process_frame

	print("IC REINF WINDOW UI  passes=%d  fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
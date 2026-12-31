extends SceneTree

## Iron Curtain 批次 93 · 战斗结算/预判卡的 2d6 列要按印刷表画齐：
##  - combat_outcome_spans(index, modifier, full_column)：full_column = true 时整列 2..12
##    全出（2:1 列的「2 A2」不会被 DRM 裁掉），false 保留原来的裁段口径；
##  - _fill_crt(..., reach)：真掷不到的骰段仍在，但淡下去（Label modulate.a 低），
##    不是缺项；高亮按「2d6 + DRM」实际查表的那一段落（批次 105 修正：原来传原始骰点）。
## 运行：godot --headless --path . --script tests/test_ic_combat_card_column.gd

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


func _boot(packed):
	var app = packed.instantiate()
	app.work_id = "iron-curtain"
	app.scenario_id = "10.1"
	app.game_mode = "SOLO"
	app.game_seed = 20261230
	root.add_child(app)
	await process_frame
	await process_frame
	await process_frame
	app._refresh()
	return app


func _cell_text(grid: GridContainer, i: int) -> String:
	var p := grid.get_child(i) as PanelContainer
	if p == null or p.get_child_count() == 0:
		return ""
	return (p.get_child(0) as Label).text


func _cell_alpha(grid: GridContainer, i: int) -> float:
	var p := grid.get_child(i) as PanelContainer
	if p == null or p.get_child_count() == 0:
		return -1.0
	return (p.get_child(0) as Label).modulate.a


## 被点亮的那一段（上行骰段文字 + 下行结果）按列序拼出来，方便断言高亮落在哪一段。
func _hot_texts(grid: GridContainer) -> Array:
	var out: Array = []
	var n := grid.columns
	for i in n:
		var p := grid.get_child(i) as PanelContainer
		if p != null and bool(p.get_meta("hot", false)):
			out.append(_cell_text(grid, i))
			out.append(_cell_text(grid, n + i))
	return out


func _run() -> void:
	var packed = load("res://main.tscn")
	var app = await _boot(packed)
	check_true("app booted (IC 10.1)", app.state != null)
	var st = app.state
	check("1945 CRT is 2d6 grid", st.crt_is_odds_rows(), false)
	check("col index 3 is 2:1", st.column_name(3), "2:1")

	# 2:1 整列（无 DRM）：2 A2 / 3-5 A1 / 6 D1 / 7-9 D1r / 10-12 D2r
	var spans: Array = st.combat_outcome_spans(3, 0)
	check("2:1 spans count", spans.size(), 5)
	check("2:1 span 0 keeps A2 at die 2", spans[0], {"from": 2, "to": 2, "result": "A2"})
	check("2:1 span 1", spans[1], {"from": 3, "to": 5, "result": "A1"})
	check("2:1 span 4", spans[4], {"from": 10, "to": 12, "result": "D2r"})

	# DRM 裁段口径保留（给需要「只列能掷到的行」的调用方）
	var trimmed: Array = st.combat_outcome_spans(3, 2)
	check("DRM +2 trimmed starts at 4", trimmed[0], {"from": 4, "to": 5, "result": "A1"})

	# 卡片口径：整列全出，A2 段不丢
	var full: Array = st.combat_outcome_spans(3, 2, true)
	check("DRM +2 full column count", full.size(), 5)
	check("DRM +2 full column keeps A2", full[0], {"from": 2, "to": 2, "result": "A2"})

	# 结算卡：2:1 + DRM+2，原始骰 2 → 查表用 4 → A1；高亮必须落在「4」那一段。
	# （按原始骰点高亮会点亮 die 2 的 A2 段，卡上读到的战果就和实际结算不一致。）
	var d := {
		"attack": 8.0, "defense": 4.0, "odds": "2:1", "column": 3, "shift": 0,
		"roll": 2, "roll_modifier": 2, "result": "A1", "target": "17.8",
		"alternate": false, "ok": true,
	}
	app._show_combat_card("战斗", d)
	await process_frame
	var grid: GridContainer = app.result_crt_grid
	check_true("result card grid visible", grid.visible)
	check("result card grid columns", grid.columns, 5)
	check("result card cell 0 = die 2", _cell_text(grid, 0), "2")
	check("result card cell 5 = A2", _cell_text(grid, 5), "A2")
	check_true("unreachable die-2 span dimmed", _cell_alpha(grid, 0) < 0.5)
	check("reachable die-4 span not dimmed", _cell_alpha(grid, 1), 1.0)
	check("dice strip carries DRM", app.result_dice_sum.text, "+2 = 4")
	check("hot segment follows 2d6+DRM", _hot_texts(grid), ["3-5", "A1"])

	# 批次 105：照对局日志 45.16 那一战——1:1 + 地形左移、骰 5、DRM+2 → 查表骰 7 → D1（守方损失）。
	# 按原始骰点高亮会点亮「4-5 A1」，玩家读到 A1 却看到敌军减损，正是这次报的错卡。
	var d2 := {
		"attack": 12.0, "defense": 7.0, "odds": "2:1", "column": 2, "shift": -1,
		"roll": 5, "roll_modifier": 2, "result": "D1", "target": "45.16",
		"alternate": false, "ok": true,
	}
	app._show_combat_card("战斗", d2)
	await process_frame
	var g2: GridContainer = app.result_crt_grid
	check("batch105 odds caption keeps shift", app.result_odds_cap.text, "战力比 · 左移 1")
	check("batch105 odds column is 1:1", app.result_odds.text, "1:1")
	check("batch105 result text", app.result_result.text, "D1")
	check("batch105 hot segment is die 7", _hot_texts(g2), ["7", "D1"])
	check("batch105 die-5 cell is not hot", _cell_text(g2, 1), "4-5")
	check_true("batch105 die-5 cell not highlighted", not bool((g2.get_child(1) as PanelContainer).get_meta("hot", false)))

	# 预判卡：2:1 无 DRM，整列同样画齐
	app._cstage = "attack"
	app._assign_target = "17.8"
	app._assign_ids = ["IC4984"]
	app._combat_previews = {"17.8": {
		"attack": 8.0, "defense": 4.0, "odds": "2:1", "column": 3, "shift": 0,
		"rank": 1, "roll_modifier": 0, "auto": false, "alternate": false,
	}}
	app._preview_hex = "17.8"
	app._update_preview_card()
	await process_frame
	var pgrid: GridContainer = app.preview_crt_grid
	check("preview odds text", app.preview_odds.text, "2:1")
	check("preview grid columns", pgrid.columns, 5)
	check("preview cell 0 = die 2", _cell_text(pgrid, 0), "2")
	check("preview cell 5 = A2", _cell_text(pgrid, 5), "A2")
	check("preview no dim without DRM", _cell_alpha(pgrid, 0), 1.0)

	print("TOTAL PASS=%d FAIL=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)


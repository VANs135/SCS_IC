extends SceneTree

## 批次87：胜利点的控制标记（8.3 目标格归属）。
##  - 控制方一律取状态层 control（占住即控制、初设归属来自剧本 victory 的
##    initialOwner / initialControl），不按格内当下站着谁的算子推；
##  - 盘面在胜利格沿格边画一圈控制方色环（外白内色，board._draw_vp_control_rings），
##    画在算子之后、落在算子外的格边留白上，算子压住格心圆点也看得出这格归谁；
##  - 不占落格标记管线（hex_marker_icons 只给核/化用）：贴在格左下角会压住下一行算子；
##  - 「VP」显示开关关掉时色环一起收掉。
## 运行：godot --headless --path . --script tests/test_ic_vp_control_marker.gd

var fails := 0
var passes := 0


func check(label: String, got, want) -> void:
	if str(got) == str(want):
		passes += 1
	else:
		fails += 1
		print("FAIL  %s  got=%s want=%s" % [label, str(got), str(want)])


func check_true(label: String, cond: bool) -> void:
	if cond:
		passes += 1
	else:
		fails += 1
		print("FAIL  %s" % label)


func _init() -> void:
	call_deferred("_run")


func _vp_marker_icons(a) -> int:
	var n := 0
	for it in a.board.hex_marker_icons:
		if it is Dictionary and str(it.get("kind", "")) == "vp":
			n += 1
	return n


func _run() -> void:
	var a = load("res://main.tscn").instantiate()
	a.work_id = "iron-curtain"
	a.scenario_id = "10.1"
	a.game_mode = "SOLO"
	a.game_seed = 20261230
	root.add_child(a)
	for i in range(3):
		await process_frame
	a.size = Vector2(896, 414)
	a.position = Vector2.ZERO
	var gs = a.state
	a._refresh()
	await process_frame

	# ---------- 剧本 10.1：6 个城市点 11 格 + 8.2/8.2a 理由格 13 格 = 24 格
	var want_hexes: Array = a.board.vp_hexes()
	check("vp: scenario 10.1 lists 11 city points + 13 reason hexes", want_hexes.size(), 24)
	check_true("vp: hex list has Berlin 39.10", want_hexes.has("39.10"))
	check_true("vp: hex list has Dresden 30.9", want_hexes.has("30.9"))
	check_true("vp: hex list adds the Ruhr city Essen 35.31", want_hexes.has("35.31"))
	check_true("vp: hex list adds the port Esbjerg 58.22", want_hexes.has("58.22"))
	check_true("vp: hex list adds Bornholm 53.5", want_hexes.has("53.5"))
	check("vp: city-point table is not duplicated", want_hexes.count("39.10"), 1)

	# ---------- 归属：开局全归剧本声明的华约
	var sides: Dictionary = a.board.vp_control_sides()
	check("vp: every victory hex carries an owner", sides.size(), want_hexes.size())
	check("vp: Berlin starts under wp control", sides.get("39.10", ""), "wp")
	check("vp: control reads the state layer", gs.control_of("39.10"), "wp")
	check_true("vp: no hex falls back to neutral", not sides.values().has(""))
	# 1945 本按接触线分东西：线东归苏联，线西与丹麦等北欧归盟军（无驻军的理由格也照此出环）
	check("vp: 45-line splits Dresden to the Soviet side", sides.get("30.9", ""), "wp")
	check("vp: 45-line splits the Ruhr to the Allied side", sides.get("35.31", ""), "nato")
	check("vp: Esbjerg sits on the Allied side of the line", sides.get("58.22", ""), "nato")
	check("vp: Bornholm falls back to the Allied side", sides.get("53.5", ""), "nato")
	check("vp: Copenhagen falls back to the Allied side", sides.get("57.11", ""), "nato")

	# ---------- 8.3：只认 state.control，不按格内站着谁的算子推
	var unit_hex := ""
	for uid in gs.unit_defs:
		var at := str(gs.unit_state.get(str(uid), {}).get("hex", ""))
		if sides.has(at):
			unit_hex = at
			break
	check_true("vp: a victory hex is garrisoned in the setup", unit_hex != "")
	if unit_hex != "":
		var occupier := str(gs.unit_side(str(gs.hex_units(unit_hex)[0])))
		gs.set_control(unit_hex, "nato" if occupier == "wp" else "wp")
		a._refresh()
		await process_frame
		check("vp: owner flips with control, not with the garrison",
			a.board.vp_control_sides().get(unit_hex, ""), "nato" if occupier == "wp" else "wp")
		gs.set_control(unit_hex, occupier)
		a._refresh()
		await process_frame
		check("vp: handing it back restores the owner",
			a.board.vp_control_sides().get(unit_hex, ""), occupier)

	# ---------- 单格改判只影响该格
	gs.set_control("39.10", "nato")
	a._refresh()
	await process_frame
	var flipped: Dictionary = a.board.vp_control_sides()
	check("vp: flipped hex reads nato", flipped.get("39.10", ""), "nato")
	check("vp: other hexes keep their side", flipped.get("30.9", ""), "wp")
	check("vp: flip does not add or drop hexes", flipped.size(), want_hexes.size())

	# ---------- 控制色环用控制方色（北约蓝 / 华约红），空归属不着色
	check_true("vp: nato ring colour is blue",
		a.board._vp_color("nato").b > a.board._vp_color("nato").r)
	check_true("vp: wp ring colour is red",
		a.board._vp_color("wp").r > a.board._vp_color("wp").b)

	# ---------- 「VP」开关关掉：胜利格色环收掉（board.show_vp 跟随外壳）
	a.show_vp = false
	a._refresh()
	await process_frame
	check("vp: toggle off hides the rings", a.board.show_vp, false)
	a.show_vp = true
	a._refresh()
	await process_frame
	check("vp: toggle on brings them back", a.board.show_vp, true)

	# ---------- 胜利格不占落格标记清单（核/化专用），免得压住下一行算子
	check("vp: victory markers stay off hex_marker_icons", _vp_marker_icons(a), 0)

	# ---------- 不是城市点表的剧本（10.3 走 victoryReasons）：8.x 的目标格全标上
	# —— Berlin 触发四格（8.1）+ 8.2/8.2a 的胜利理由格（鲁尔三城、Bornholm、
	# Copenhagen、北纬 43 以北 8 个港口），归 4+3+1+1+8 = 17 格。
	a.queue_free()
	await process_frame
	var b = load("res://main.tscn").instantiate()
	b.work_id = "iron-curtain"
	b.scenario_id = "10.3"
	b.game_mode = "SOLO"
	b.game_seed = 20261230
	root.add_child(b)
	for i in range(3):
		await process_frame
	b.size = Vector2(896, 414)
	b.position = Vector2.ZERO
	b._refresh()
	await process_frame
	var trig: Array = b.board.vp_hexes()
	check("vp: victoryReasons marks every 8.x objective hex", trig.size(), 17)
	var must_have := ["39.10", "39.11", "38.9", "38.10",
		"35.31", "34.31", "35.29", "53.5", "57.11",
		"44.24", "47.24", "46.28", "58.22", "46.20", "50.19", "47.18", "47.26"]
	var lacking: Array = []
	for hx in must_have:
		if not trig.has(hx):
			lacking.append(hx)
	check("vp: 8.1 Berlin + 8.2 reasons all present", lacking, [])
	var trig_sides: Dictionary = b.board.vp_control_sides()
	check("vp: every objective hex gets a side", trig_sides.size(), 17)
	check("vp: Berlin hex 39.10 starts wp", trig_sides.get("39.10", ""), "wp")
	check("vp: Berlin hex 39.11 starts nato", trig_sides.get("39.11", ""), "nato")
	check("vp: Ruhr Essen counts nato", trig_sides.get("35.31", ""), "nato")
	check("vp: Bornholm falls back to its country side", trig_sides.get("53.5", ""), "nato")
	check("vp: Copenhagen falls back to its country side", trig_sides.get("57.11", ""), "nato")
	check("vp: Hamburg port hex reads nato", trig_sides.get("46.20", ""), "nato")
	check("vp: no objective hex is left unmarked", trig_sides.values().has(""), false)

	b.queue_free()
	await process_frame
	print("IC VP CONTROL MARKER  passes=%d  fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)

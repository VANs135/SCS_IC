extends SceneTree

## 批次87：胜利点的归属标记（8.x 目标格）。
##  - 目标格清单按剧本自己的胜利条件来：cityPoints 剧本（10.1/10.2/10.6/10.8）
##    只标剧本城市点表，不掺 8.2/8.2a 的冷战理由格；victoryReasons 剧本
##    （10.3/10.4/10.5/10.7）标 8.1 柏林四格 + 8.2/8.2a 的理由格。
##  - 归属按原文「占据」算（不用 control）：城市点看要拿分那方（victory.winner）
##    的算子是否在格内，另一端归另一方；理由格走 wp_held_hex，含 8.3 北约核爆
##    视同华约占领、8.3a 华约自爆须有单位幸存、8.3b 化武不参与。
##  - 盘面在胜利格沿格边画一圈色环（外白内色，board._draw_vp_control_rings），
##    画在算子之后，算子压住格心也看得出这格归谁；不占落格标记管线（核/化专用）。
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


func _first_unit(gs, side: String) -> String:
	for uid in gs.unit_defs:
		var u := str(uid)
		if gs.unit_side(u) == side and gs.is_on_map(u):
			return u
	return ""


func _teleport(gs, uid: String, hx: String) -> void:
	gs.unit_state[uid]["hex"] = hx


func _open(scenario_id: String) -> Object:
	var s = load("res://main.tscn").instantiate()
	s.work_id = "iron-curtain"
	s.scenario_id = scenario_id
	s.game_mode = "SOLO"
	s.game_seed = 20261230
	root.add_child(s)
	return s


func _run() -> void:
	# ================= 10.1（1945，城市点）：只标剧本自己的 11 个城市格
	var a = _open("10.1")
	for i in range(3):
		await process_frame
	a.size = Vector2(896, 414)
	a.position = Vector2.ZERO
	var gs = a.state
	a._refresh()
	await process_frame

	var want_hexes: Array = a.board.vp_hexes()
	check("vp: 10.1 marks only its own city points", want_hexes.size(), 11)
	check_true("vp: 10.1 has Berlin 39.10", want_hexes.has("39.10"))
	check_true("vp: 10.1 has Dresden 30.9", want_hexes.has("30.9"))
	# 冷战那套 8.2 理由格不能进 45 年剧本
	var cold_war_only := ["53.5", "57.11", "58.22", "46.28", "46.20", "50.19", "47.18", "47.26"]
	var leaked: Array = []
	for hx in cold_war_only:
		if want_hexes.has(hx):
			leaked.append(hx)
	check("vp: 10.1 has no Cold War sea-lane reason hexes", leaked, [])
	check("vp: 10.1 city table is not duplicated", want_hexes.count("39.10"), 1)

	# 开局：全部城市格在 WP 手里（剧本 winner 是西方盟军，所以要标 WP 红）
	var sides: Dictionary = a.board.vp_control_sides()
	check("vp: 10.1 every city hex carries a side", sides.size(), 11)
	check("vp: 10.1 Berlin starts wp", sides.get("39.10", ""), "wp")
	check("vp: 10.1 Dresden starts wp", sides.get("30.9", ""), "wp")
	check_true("vp: 10.1 no hex is left unmarked", not sides.values().has(""))

	# 归属看占据、不看 control：西方盟军算子进 Dresden → 蓝；把 control 改成 wp 也不变
	var nato_uid := _first_unit(gs, "nato")
	check_true("vp: 10.1 has an on-map Allied unit to move", nato_uid != "")
	for uid in gs.hex_units_side("30.9", "wp"):
		_teleport(gs, str(uid), "39.10")
	gs.set_control("30.9", "wp")
	_teleport(gs, nato_uid, "30.9")
	a._refresh()
	await process_frame
	var taken: Dictionary = a.board.vp_control_sides()
	check("vp: occupation flips the ring, not control", taken.get("30.9", ""), "nato")
	check("vp: other city hexes keep their side", taken.get("39.10", ""), "wp")
	check("vp: taking one hex adds no other hex", taken.size(), 11)
	# 双方都撤出（control 还停在 wp）→ 回到红
	_teleport(gs, nato_uid, "46.35")
	a._refresh()
	await process_frame
	check("vp: an empty city hex falls back to the scenario's initial owner",
		a.board.vp_control_sides().get("30.9", ""), "wp")

	# 色环取色（华约红 / 北约蓝）
	check_true("vp: nato ring colour is blue",
		a.board._vp_color("nato").b > a.board._vp_color("nato").r)
	check_true("vp: wp ring colour is red",
		a.board._vp_color("wp").r > a.board._vp_color("wp").b)

	# 「VP」开关
	a.show_vp = false
	a._refresh()
	await process_frame
	check("vp: toggle off hides the rings", a.board.show_vp, false)
	a.show_vp = true
	a._refresh()
	await process_frame
	check("vp: toggle on brings them back", a.board.show_vp, true)

	# 胜利格不占落格标记清单（核/化专用）
	check("vp: victory markers stay off hex_marker_icons", _vp_marker_icons(a), 0)
	a.queue_free()
	await process_frame

	# ================= 10.2（1945，城市点）：10 格，winner 是苏方 → 开局全蓝
	var b = _open("10.2")
	for i in range(3):
		await process_frame
	b.size = Vector2(896, 414)
	b.position = Vector2.ZERO
	b._refresh()
	await process_frame
	var b_hexes: Array = b.board.vp_hexes()
	check("vp: 10.2 marks its own 10 city points", b_hexes.size(), 10)
	check("vp: 10.2 adds no sea-lane reason hex", b_hexes.has("53.5"), false)
	check_true("vp: 10.2 keeps Essen as its own city point", b_hexes.has("35.31"))
	var b_sides: Dictionary = b.board.vp_control_sides()
	check("vp: 10.2 Ruhr Essen starts nato", b_sides.get("35.31", ""), "nato")
	check("vp: 10.2 Hamburg starts nato", b_sides.get("46.20", ""), "nato")
	b.queue_free()
	await process_frame

	# ================= 10.6（1983，城市点）：10 格，winner 是北约 → 开局全红
	var c = _open("10.6")
	for i in range(3):
		await process_frame
	c.size = Vector2(896, 414)
	c.position = Vector2.ZERO
	c._refresh()
	await process_frame
	var c_hexes: Array = c.board.vp_hexes()
	check("vp: 10.6 marks its own 10 city points", c_hexes.size(), 10)
	var c_sides: Dictionary = c.board.vp_control_sides()
	check("vp: 10.6 East Berlin starts wp", c_sides.get("39.10", ""), "wp")
	check("vp: 10.6 Rostock starts wp", c_sides.get("48.13", ""), "wp")
	c.queue_free()
	await process_frame

	# ================= 10.3（1962，8.2 理由制）：柏林四格 + 13 个理由格 = 17
	var d = _open("10.3")
	for i in range(3):
		await process_frame
	d.size = Vector2(896, 414)
	d.position = Vector2.ZERO
	var dgs = d.state
	d._refresh()
	await process_frame
	var trig: Array = d.board.vp_hexes()
	check("vp: 10.3 marks every 8.x objective hex", trig.size(), 17)
	var must_have := ["39.10", "39.11", "38.9", "38.10",
		"35.31", "34.31", "35.29", "53.5", "57.11",
		"44.24", "47.24", "46.28", "58.22", "46.20", "50.19", "47.18", "47.26"]
	var lacking: Array = []
	for hx in must_have:
		if not trig.has(hx):
			lacking.append(hx)
	check("vp: 8.1 Berlin + 8.2 reasons all present", lacking, [])
	var trig_sides: Dictionary = d.board.vp_control_sides()
	check("vp: 10.3 every objective hex gets a side", trig_sides.size(), 17)
	check("vp: Berlin 39.10 starts wp", trig_sides.get("39.10", ""), "wp")
	check("vp: Berlin 39.11 starts nato", trig_sides.get("39.11", ""), "nato")
	check("vp: Ruhr Essen reads nato", trig_sides.get("35.31", ""), "nato")
	check("vp: Hamburg port reads nato", trig_sides.get("46.20", ""), "nato")
	check_true("vp: no objective hex is left unmarked", not trig_sides.values().has(""))

	# ---- 8.3：北约核爆过的理由格视为华约占领（格内没有华约单位也标红）
	var empty_a := ""
	var empty_b := ""
	var reason_hexes: Array = d.state.profile.vp_extra_hexes(dgs)
	for hx in reason_hexes:
		if not dgs.hex_units_side(hx, "wp").is_empty():
			continue
		if empty_a == "":
			empty_a = hx
		elif empty_b == "":
			empty_b = hx
	check_true("vp: a reason hex is empty of WP units for the 8.3 check", empty_a != "")
	var mun = d.state.profile.munitions
	if empty_a != "":
		mun.nuke[empty_a] = {"by": "nato", "serial": 1, "nato": true}
		d._refresh()
		await process_frame
		check("vp: 8.3 NATO-nuked reason hex counts as wp",
			d.board.vp_control_sides().get(empty_a, ""), "wp")
		# ---- 8.3a：华约自己核爆、格内没有华约单位 → 不算华约占领
	if empty_b != "":
		mun.nuke[empty_b] = {"by": "wp", "serial": 2, "nato": false}
		d._refresh()
		await process_frame
		check("vp: 8.3a WP-nuked hex without a WP unit stays nato",
			d.board.vp_control_sides().get(empty_b, ""), "nato")
		var wp_uid := _first_unit(dgs, "wp")
		check_true("vp: 10.3 has an on-map WP unit", wp_uid != "")
		if wp_uid != "":
			_teleport(dgs, wp_uid, empty_b)
			d._refresh()
			await process_frame
			check("vp: 8.3a WP-nuked hex with a surviving WP unit reads wp",
				d.board.vp_control_sides().get(empty_b, ""), "wp")
			# ---- 8.3b：化武打击不改变归属
			mun.nuke.erase(empty_b)
			mun.chem[empty_b] = {"by": "wp", "serial": 3}
			_teleport(dgs, wp_uid, "39.10")
			d._refresh()
			await process_frame
			check("vp: 8.3b chem marker alone does not flip the ring",
				d.board.vp_control_sides().get(empty_b, ""), "nato")

	d.queue_free()
	await process_frame

	# ================= 其余剧本的格数口径（逐本对齐它自己的胜利条件）
	var expect := {"10.4": 17, "10.5": 17, "10.7": 17, "10.8": 10}
	for sid in expect:
		var e = _open(str(sid))
		for i in range(3):
			await process_frame
		e.size = Vector2(896, 414)
		e.position = Vector2.ZERO
		e._refresh()
		await process_frame
		var hexes: Array = e.board.vp_hexes()
		check("vp: scenario %s marks %d victory hexes" % [sid, int(expect[sid])],
			hexes.size(), int(expect[sid]))
		var esides: Dictionary = e.board.vp_control_sides()
		check("vp: scenario %s marks every hex it lists" % sid, esides.size(), hexes.size())
		check("vp: scenario %s Berlin 39.10 reads wp" % sid, esides.get("39.10", ""), "wp")
		if int(expect[sid]) == 17:
			check("vp: scenario %s Ruhr Essen reads nato" % sid, esides.get("35.31", ""), "nato")
			check("vp: scenario %s adds no city-point cities" % sid, hexes.has("32.13"), false)
		else:
			check("vp: scenario %s keeps its own Leipzig hex" % sid, hexes.has("32.13"), true)
			check("vp: scenario %s adds no sea-lane reason hex" % sid, hexes.has("53.5"), false)
		e.queue_free()
		await process_frame

	print("IC VP CONTROL MARKER  passes=%d  fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)


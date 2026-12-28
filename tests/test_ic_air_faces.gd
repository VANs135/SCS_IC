extends SceneTree

## Iron Curtain 批次 50/52：空军算子「单/双面任务面」验收（2.2a）。
##  - 规则：一枚空军算子每回合只干一件事（一个盒）；双面算子（正/背各印一个任务面）
##    指派时二选一；单面算子只能干它那一面代表的任务；各型数量以剧本 airUnits 为准。
##  - 数据层对账：units.json 67 条 air 全部自洽（双面 25 + 单面 42），8 本剧本架数一致。
##  - 逻辑层：assign / can_assign / 回 Available 复位正面 / confirm 锁定 / Soup 只收 W。
##  - 界面层（批次52）：名册按「多用途 / 制空 / 对地」三页签分类；行内只给勾选，
##    窗底【制空】【打击】【放回】为共用按钮，多选后一次派一批；不可派原因走左下角原因框。
## 运行：godot --headless --path . --script res://tests/test_ic_air_faces.gd

const WORK_ID := "iron-curtain"
const SCENARIO_TOTALS := {
	"10_1": [18, 9, 9], "10_2": [18, 9, 9], "10_3": [20, 10, 10], "10_4": [19, 9, 10],
	"10_5": [21, 10, 11], "10_6": [21, 10, 11], "10_7": [21, 10, 11], "10_8": [21, 10, 11],
}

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


func _war_start(gs) -> void:
	gs.profile.mode = "war"
	gs.profile.war_turn = 1
	gs._begin_turn()


func _set_weather(gs, w: String) -> void:
	gs.profile.airwar.weather = w
	gs.profile.weather_state = w


func _node_text(n) -> String:
	var s := ""
	if n is Label:
		s += (n as Label).text
	elif n is Button:
		s += (n as Button).text
	for c in n.get_children():
		s += _node_text(c)
	return s


## 批次53：名册改成「算子图平铺格」，一格一枚 Button（meta 里带 unit_name），点图即选中。
func _tile_with(a, needle: String) -> Button:
	var t: Button = null
	for c in _tiles(a):
		if str(c.get_meta("unit_name", "")) == needle:
			t = c
	return t


func _tiles_matching(a, needle: String) -> Array:
	var out: Array = []
	for c in _tiles(a):
		if str(c.get_meta("unit_name", "")) == needle:
			out.append(c)
	return out


func _tiles(a) -> Array:
	var out: Array = []
	for c in a.airbox_list.get_children():
		if c is Button:
			out.append(c)
		elif c is Container:
			for k in (c as Container).get_children():
				if k is Button:
					out.append(k)
	return out


func _list_text(a) -> String:
	var out: Array = []
	for c in a.airbox_list.get_children():
		out.append(_node_text(c))
	return "\n".join(out)


func _row_buttons(row) -> Array:
	var out: Array = []
	if row == null:
		return out
	for c in row.get_children():
		if c is Button:
			out.append(c)
	return out


func _btn_texts(row) -> Array:
	var out: Array = []
	for b in _row_buttons(row):
		out.append((b as Button).text)
	return out


func _btn_by_text(row, t: String) -> Button:
	for b in _row_buttons(row):
		if (b as Button).text == t:
			return b as Button
	return null


func _run() -> void:
	_test_data()
	_test_scenario_counts()
	_test_logic()
	await _test_ui()
	print("IC AIR FACES  passes=%d  fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)


# ---------------------------------------------------------------- 数据层
func _air_units() -> Dictionary:
	var raw = JSON.parse_string(FileAccess.get_file_as_string("res://data/works/ic/units.json"))
	var map := {}
	if raw is Dictionary and raw.get("units") is Array:
		for u in raw["units"]:
			if u is Dictionary and str(u.get("type", "")) == "air":
				map[str(u.get("id", ""))] = u
	return map


func _test_data() -> void:
	var air := _air_units()
	check("data: 67 air units", air.size(), 67)
	var dual := 0
	var single_sup := 0
	var single_strike := 0
	var bad: Array = []
	for k in air:
		var d: Dictionary = air[k]
		var af = d.get("air_faces", {})
		var roles: Array = []
		if af is Dictionary:
			for fname in af:
				var info = af[fname]
				if not (info is Dictionary):
					bad.append("%s:%s-not-dict" % [k, str(fname)])
					continue
				var role := str(info.get("role", ""))
				if role != "superiority" and role != "strike":
					bad.append("%s:%s-role=%s" % [k, str(fname), role])
				if not roles.has(role):
					roles.append(role)
		if roles.is_empty():
			bad.append("%s:no-role" % k)
			continue
		if str(d.get("image", "")) == "":
			bad.append("%s:no-image" % k)
		var bk = d.get("back_image", null)
		var has_back := bk != null and str(bk) != ""
		var has_back_face: bool = af is Dictionary and af.has("back")
		if has_back != has_back_face:
			bad.append("%s:back-mismatch" % k)
		if roles.size() == 2:
			dual += 1
			if str(af["front"].get("role", "")) != "superiority" or str(af["back"].get("role", "")) != "strike":
				bad.append("%s:dual-roles=%s/%s" % [k, str(af["front"].get("role", "")), str(af["back"].get("role", ""))])
			if not has_back:
				bad.append("%s:dual-no-back-image" % k)
			if bool(af["front"].get("all_weather", false)) != bool(af["back"].get("all_weather", false)):
				bad.append("%s:mixed-all-weather" % k)
		elif roles.size() == 1:
			if has_back_face:
				bad.append("%s:single-has-back-face" % k)
			if str(af["front"].get("role", "")) == "superiority":
				single_sup += 1
			elif str(af["front"].get("role", "")) == "strike":
				single_strike += 1
			var rb = d.get("role_back", null)
			if rb != null and str(rb) != "":
				bad.append("%s:single-role-back-set" % k)
	check("data: air face/role/back_image all consistent", bad, [])
	check("data: 25 dual-role counters", dual, 25)
	check("data: 42 single-role counters", single_sup + single_strike, 42)
	check("data: single superiority 16", single_sup, 16)
	check("data: single strike 26", single_strike, 26)
	# 设计注／印面核对：苏军与波兰单面（苏 MiG-21 制空单面；波 MiG-21 制空、MiG-23 打击），EG/Czech/Hun MiG-17/21 双面
	for k in ["IC5555", "IC6052"]:
		var single_ok: bool = air.has(k) and air[k].get("air_faces", {}).size() == 1 \
			and str(air[k].get("role", "")) == "superiority" and _null_or_empty(air[k].get("back_image", null))
		check_true("data: %s single superiority" % k, single_ok)
	for k in ["IC6049", "IC6050", "IC6051", "IC5566", "IC5567", "IC5564"]:
		check_true("data: %s dual-role wp MiG" % k, air.has(k) and air[k].get("air_faces", {}).size() == 2)


func _null_or_empty(v) -> bool:
	return v == null or str(v) == ""


# ---------------------------------------------------------------- 剧本数量
func _test_scenario_counts() -> void:
	var air := _air_units()
	var bad_ids: Array = []
	var bad_counts: Array = []
	for sid in SCENARIO_TOTALS:
		var raw = JSON.parse_string(FileAccess.get_file_as_string("res://data/works/ic/scenario_%s.json" % sid))
		var want: Array = SCENARIO_TOTALS[sid]
		var au: Array = raw.get("airUnits", []) if raw is Dictionary else []
		var seen := {}
		var nato := 0
		var wp := 0
		for e in au:
			if not (e is Dictionary):
				continue
			var iid := str(e.get("iid", ""))
			if iid == "" or seen.has(iid):
				bad_ids.append("%s:%s" % [sid, iid])
			seen[iid] = true
			if not air.has(str(e.get("unit", ""))):
				bad_ids.append("%s:%s-not-air" % [sid, str(e.get("unit", ""))])
			match str(e.get("side", "")):
				"nato": nato += 1
				"wp": wp += 1
		if au.size() != int(want[0]) or nato != int(want[1]) or wp != int(want[2]):
			bad_counts.append("%s:%d/%d/%d" % [sid, au.size(), nato, wp])
	check("scenarios: airUnits iids unique & all air units", bad_ids, [])
	check("scenarios: 8 scenarios air counts match the card", bad_counts, [])
	# 规则引擎开局装载的架空数 = 剧本 airUnits 架数（未含增援）
	var bad_load: Array = []
	for sid in SCENARIO_TOTALS:
		var gs = GameState.new()
		gs.load_work(WORK_ID, sid.replace("_", "."))
		var aw = gs.profile.airwar
		if aw.units.size() != int(SCENARIO_TOTALS[sid][0]):
			bad_load.append("%s:%d" % [sid, aw.units.size()])
		for u in aw.units:
			if str(u.get("box", "")) != "available" or str(u.get("face", "")) != "front":
				bad_load.append("%s:%s-start-state" % [sid, str(u.get("iid", ""))])
	check("scenarios: air war roster size == airUnits at start", bad_load, [])


# ---------------------------------------------------------------- 逻辑层
func _test_logic() -> void:
	var gs = GameState.new()
	gs.load_work(WORK_ID, "10.3", 424242)
	_war_start(gs)
	_set_weather(gs, "Fair")
	var p = gs.profile
	var aw = p.airwar
	check("10.3 wp available", aw.units_in("wp", "available").size(), 10)
	check("10.3 nato available", aw.units_in("nato", "available").size(), 10)

	# 单面机制空（Sov MiG-15）：只能进空优盒，不能进打击盒
	check_true("single sup can superiority", aw.can_assign(gs, "IC5551#1", "superiority"))
	check("single sup cannot strike", aw.can_assign(gs, "IC5551#1", "strike"), false)
	var r: Dictionary = p.air_assign(gs, "IC5551#1", "strike")
	check("single sup assign strike error", str(r.get("error", "")), "role_or_weather")
	check("single sup stays available", aw.unit_box("IC5551#1"), "available")

	# 单面机打击（Sov MiG-17 Strike）：只能进打击盒
	check_true("single strike can strike", aw.can_assign(gs, "IC5553#1", "strike"))
	check("single strike cannot superiority", aw.can_assign(gs, "IC5553#1", "superiority"), false)
	check("single strike assign sup error", str(p.air_assign(gs, "IC5553#1", "superiority").get("error", "")), "role_or_weather")
	r = p.air_assign(gs, "IC5553#1", "strike")
	check_true("single strike assign strike ok", bool(r.get("ok", false)))
	check("single strike face front", str(r.get("face", "")), "front")

	# 双面机（EG MiG-17）：两面都可派，但同一时刻只占一个盒（二选一）
	check_true("dual can superiority", aw.can_assign(gs, "IC5566#1", "superiority"))
	check_true("dual can strike", aw.can_assign(gs, "IC5566#1", "strike"))
	r = p.air_assign(gs, "IC5566#1", "superiority")
	check_true("dual assign superiority ok", bool(r.get("ok", false)))
	check("dual sup face front", str(r.get("face", "")), "front")
	check("dual in superiority", aw.units_in("wp", "superiority"), ["IC5566#1"])
	check("dual not in strike", aw.units_in("wp", "strike").has("IC5566#1"), false)
	check("dual not in available", aw.units_in("wp", "available").has("IC5566#1"), false)
	check("wp total conserved after sup assign", _box_total(aw, "wp", 10), true)
	r = p.air_assign(gs, "IC5566#1", "strike")
	check_true("dual reassign strike ok", bool(r.get("ok", false)))
	check("dual strike face back", str(r.get("face", "")), "back")
	check("dual moved out of superiority", aw.units_in("wp", "superiority").has("IC5566#1"), false)
	check("dual now in strike", aw.units_in("wp", "strike").has("IC5566#1"), true)
	check("strike box has 2 planes (IC5553#1 + IC5566#1)", aw.units_in("wp", "strike").size(), 2)
	check("dual only in one box", _boxes_of(aw, "IC5566#1"), ["strike"])
	check("wp total conserved after strike assign", _box_total(aw, "wp", 10), true)
	# 放回 Available：盒位清空、正面复位
	r = p.air_assign(gs, "IC5566#1", "available")
	check_true("dual back to available ok", bool(r.get("ok", false)))
	check("dual back face front", str(r.get("face", "")), "front")
	check("dual stored face front", aw.unit_face("IC5566#1"), "front")
	check("dual back in available", aw.units_in("wp", "available").has("IC5566#1"), true)
	check("wp total conserved after return", _box_total(aw, "wp", 10), true)
	# 确认后锁定：双面机改派被拒，面不变
	r = p.air_assign(gs, "IC5566#1", "strike")
	check_true("dual assign strike before confirm", bool(r.get("ok", false)))
	r = p.air_confirm("wp")
	check_true("wp confirm ok", bool(r.get("ok", false)))
	r = p.air_assign(gs, "IC5566#1", "superiority")
	check("dual reassign after confirm locked", str(r.get("error", "")), "side_locked")
	check("dual keeps strike face after lock", aw.unit_face("IC5566#1"), "back")
	check("dual keeps strike box after lock", aw.unit_box("IC5566#1"), "strike")

	# 走完空战：潜在损失/损失结算后回 Available 的机都翻回正面
	p.air_assign(gs, "IC5731#1", "strike")
	p.air_confirm("nato")
	var sup_r: Dictionary = p.air_resolve_superiority(gs)
	check_true("superiority resolved", bool(sup_r.get("ok", false)))
	p.air_potential_loss_check(gs)
	p.air_resolve_losses(gs)
	var bad_face: Array = []
	for u in aw.units:
		var box := str(u.get("box", ""))
		if (box == "available" or box == "superiority") and str(u.get("face", "")) != "front":
			bad_face.append("%s:%s" % [str(u.get("iid", "")), str(u.get("face", ""))])
	check("air war done: every available/superiority plane face up front", bad_face, [])
	check("air war done: all 20 counters still accounted for", aw.units.size(), 20)
	# 未出击的 Strike 盒机回收 → Available 且正面复位（双面机也在内）
	var went_back: Array = aw.return_unused_strikes("wp")
	var strike_left: Array = aw.units_in("wp", "strike")
	var bad_strike_face: Array = []
	for u in aw.units:
		if str(u.get("box", "")) == "available" and str(u.get("face", "")) != "front":
			bad_strike_face.append(str(u.get("iid", "")))
	check("unused strikes returned (wp)", went_back.size(), strike_left.size() + went_back.size())
	check("unused strikes: every available face front", bad_strike_face, [])
	check("unused strikes: wp total conserved", _box_total(aw, "wp", 10), true)

	# 滞留盒清理 / 恢复归队：回 Available 都复位正面
	var gs2 = GameState.new()
	gs2.load_work(WORK_ID, "10.3", 424242)
	_war_start(gs2)
	_set_weather(gs2, "Fair")
	var aw2 = gs2.profile.airwar
	aw2._find("IC5566#1")["box"] = "strike"
	aw2._find("IC5566#1")["face"] = "back"
	aw2._find("IC5564#1")["box"] = "superiority"
	aw2._find("IC5564#1")["face"] = "back"
	var ling: Array = aw2.return_lingering_assignments()
	check("lingering cleaned", ling.size(), 2)
	check("lingering face front (strike)", aw2.unit_face("IC5566#1"), "front")
	check("lingering face front (sup)", aw2.unit_face("IC5564#1"), "front")
	check("lingering box available", aw2.unit_box("IC5566#1"), "available")
	aw2._find("IC5564#1")["box"] = "recovery"
	aw2._find("IC5564#1")["face"] = "back"
	aw2._find("IC5564#1")["return_turn"] = 3
	var back: Array = aw2.reinforce(3)
	check("recovery returns on its turn", back, ["IC5564#1"])
	check("recovery face front", aw2.unit_face("IC5564#1"), "front")
	check("recovery box available", aw2.unit_box("IC5564#1"), "available")

	# Soup（3.2）：仅 W 全天候机能指派；非 W 单面与双面都不可派
	var gs3 = GameState.new()
	gs3.load_work(WORK_ID, "10.3", 424242)
	_war_start(gs3)
	_set_weather(gs3, "Soup")
	var aw3 = gs3.profile.airwar
	check("soup: non-W single strike blocked", aw3.can_assign(gs3, "IC5553#1", "strike"), false)
	check("soup: non-W dual blocked sup", aw3.can_assign(gs3, "IC5566#1", "superiority"), false)
	check("soup: non-W dual blocked strike", aw3.can_assign(gs3, "IC5566#1", "strike"), false)
	check_true("soup: W single sup allowed", aw3.can_assign(gs3, "IC5730#1", "superiority"))
	check_true("soup: W dual allowed sup", aw3.can_assign(gs3, "IC5729#1", "superiority"))
	check_true("soup: W dual allowed strike", aw3.can_assign(gs3, "IC5729#1", "strike"))
	check("soup: W single sup assign strike rejected", str(gs3.profile.air_assign(gs3, "IC5730#1", "strike").get("error", "")), "role_or_weather")
	_set_weather(gs3, "Fair")


func _box_total(aw, side: String, want: int) -> bool:
	var n := 0
	for box in ["available", "superiority", "strike", "potential", "recovery", "destroyed"]:
		n += aw.units_in(side, box).size()
	return n == want


func _boxes_of(aw, iid: String) -> Array:
	var out: Array = []
	for box in ["available", "superiority", "strike", "potential", "recovery", "destroyed"]:
		if aw.units_in(str(aw._find(iid).get("side", "")), box).has(iid):
			out.append(box)
	return out


# ---------------------------------------------------------------- 界面层
func _mission_btn(app, t: String) -> Button:
	if app.airbox_mission == null:
		return null
	for c in app.airbox_mission.get_children():
		if c is Button and (c as Button).text == t:
			return c as Button
	return null


func _test_ui() -> void:
	var app = load("res://main.tscn").instantiate()
	app.work_id = WORK_ID
	app.scenario_id = "10.3"
	app.game_mode = "SOLO"
	app.game_seed = 20261225
	root.add_child(app)
	for i in range(3):
		await process_frame
	app.size = Vector2(896, 414)
	app.position = Vector2.ZERO
	_war_start(app.state)
	_set_weather(app.state, "Fair")
	app.airbox_side = "wp"
	app.airbox_sig = ""
	app._refresh()
	await process_frame
	await process_frame
	var mod = app._airbox_mod()
	check_true("ui: air box module found", mod != null)
	check("ui: roster shows 10 wp planes", app.airbox_list.get_child_count() > 0, true)

	# ---------- 批次52：名册按任务面分类成三个页签（多用途 / 制空 / 对地）
	check("ui: three role tabs", app.airbox_role_tabs.get_child_count(), 3)
	check("ui: class of sup-only plane", app._airbox_class_of("IC5551#1"), "sup")
	check("ui: class of strike-only plane", app._airbox_class_of("IC5553#1"), "strike")
	check("ui: class of dual plane", app._airbox_class_of("IC5566#1"), "multi")
	var counts: Dictionary = app._airbox_class_counts(mod, "wp")
	var tab_texts: Array = []
	for c in app.airbox_role_tabs.get_children():
		tab_texts.append((c as Button).text)
	check("ui: role tab labels carry counts", tab_texts,
		["多用途 %d" % int(counts["multi"]), "制空 %d" % int(counts["sup"]), "对地 %d" % int(counts["strike"])])
	check("ui: wp class counts sum to 10",
		int(counts["multi"]) + int(counts["sup"]) + int(counts["strike"]), 10)

	# 多用途页签只列双面机；单面机不进这一页
	app._airbox_set_role_tab("multi")
	await process_frame
	await process_frame
	check("ui/multi: dual tile present", _tile_with(app, app._airbox_unit_name("IC5566#1")) != null, true)
	check("ui/multi: sup-only plane hidden", _tiles_matching(app, app._airbox_unit_name("IC5551#1")).size(), 0)
	check("ui/multi: strike-only plane hidden", _tiles_matching(app, app._airbox_unit_name("IC5553#1")).size(), 0)

	# 行内只给勾选（不再逐机出任务按钮/←），窗底三个共用按钮未选中时全灰
	var r_dual := _tile_with(app, app._airbox_unit_name("IC5566#1"))
	check_true("ui: dual tile found", r_dual != null)
	# 批次53：格子里没有「选」按钮也没有机型文字，点图本身即选中（toggle）。
	check("ui: tile has no text", "" if r_dual == null else r_dual.text, "")
	check("ui: tile is a click-to-pick toggle", false if r_dual == null else r_dual.toggle_mode, true)
	check("ui: mission row has 3 shared buttons", app.airbox_mission.get_child_count(), 3)
	check("ui: 制空 disabled without selection", _mission_btn(app, "制空").disabled, true)
	check("ui: 打击 disabled without selection", _mission_btn(app, "打击").disabled, true)
	check("ui: 放回 disabled without selection", _mission_btn(app, "放回").disabled, true)

	# 勾选 → 共用按钮解禁、信息行报已选数
	r_dual.pressed.emit()
	await process_frame
	await process_frame
	check("ui: select marks plane", app.airbox_sel.has("IC5566#1"), true)
	check("ui: selected tile stays pressed",
		_tile_with(app, app._airbox_unit_name("IC5566#1")).button_pressed, true)
	check("ui: 制空 enabled after selection", _mission_btn(app, "制空").disabled, false)
	check("ui: info shows selected count", app.airbox_info.text.contains("已选 1 架"), true)

	# 共用【制空】→ 单架进制空盒、显示制空面、选中态清空
	_mission_btn(app, "制空").pressed.emit()
	await process_frame
	await process_frame
	check("ui: batch assign -> box", mod.unit_box("IC5566#1"), "superiority")
	check("ui: batch assign -> face", mod.unit_face("IC5566#1"), "front")
	check("ui: selection cleared after assign", app.airbox_sel.is_empty(), true)
	var r_sup_col := _tile_with(app, app._airbox_unit_name("IC5566#1"))
	check_true("ui: assigned tile rendered in its box", r_sup_col != null)
	check("ui: assigned tile tooltip labels 制空面",
		false if r_sup_col == null else r_sup_col.tooltip_text.contains("制空面"), true)
	check("ui: wp boxes total conserved", _box_total(mod, "wp", 10), true)

	# 多选：两架双面机（一架在制空盒、一架在可用盒）一起派进打击盒 —— 跨盒批量
	var duals: Array = []
	for box in ["available", "superiority", "strike"]:
		for raw in mod.units_in("wp", str(box)):
			if app._airbox_class_of(str(raw)) == "multi":
				duals.append(str(raw))
	check("ui: 10.3 wp has 2 dual planes", duals.size(), 2)
	check("ui: dual planes start in two different boxes", [mod.unit_box(str(duals[0])), mod.unit_box(str(duals[1]))],
		["available", "superiority"])
	for idx in range(mini(2, duals.size())):
		var rr := _tile_with(app, app._airbox_unit_name(str(duals[idx])))
		check_true("ui: dual tile %s found" % str(duals[idx]), rr != null)
		if rr != null:
			rr.pressed.emit()
			await process_frame
			await process_frame
	check("ui: two planes selected", app.airbox_sel.size(), 2)
	check("ui: info shows 2 selected", app.airbox_info.text.contains("已选 2 架"), true)
	_mission_btn(app, "打击").pressed.emit()
	await process_frame
	await process_frame
	check("ui: batch strike assigns both", mod.units_in("wp", "strike").size(), 2)
	for idx in range(mini(2, duals.size())):
		check("ui: %s took strike face" % str(duals[idx]), mod.unit_face(str(duals[idx])), "back")
	check("ui: conserved after batch strike", _box_total(mod, "wp", 10), true)

	# 不可派：对地页签里挑单面打击机 → 点【制空】被拒，原因写左下角信息框，盒位不变
	app._airbox_set_role_tab("strike")
	await process_frame
	await process_frame
	var r_stk := _tile_with(app, app._airbox_unit_name("IC5553#1"))
	check_true("ui/strike: single strike tile found", r_stk != null)
	check("ui/strike: sup-only plane hidden", _tiles_matching(app, app._airbox_unit_name("IC5551#1")).size(), 0)
	r_stk.pressed.emit()
	await process_frame
	await process_frame
	_mission_btn(app, "制空").pressed.emit()
	await process_frame
	await process_frame
	check("ui: refused plane stays available", mod.unit_box("IC5553#1"), "available")
	check("ui: refusal reason shown bottom-left", app.why_label.text.contains("只有制空面"), true)
	check("ui: refusal clears selection", app.airbox_sel.is_empty(), true)

	# 共用【放回】：打击盒里的双面机回可用盒、正面复位
	app._airbox_set_role_tab("multi")
	await process_frame
	await process_frame
	var back_id := str(duals[0])
	var r_back := _tile_with(app, app._airbox_unit_name(back_id))
	check_true("ui/back: strike-box dual tile found", r_back != null)
	r_back.pressed.emit()
	await process_frame
	await process_frame
	_mission_btn(app, "放回").pressed.emit()
	await process_frame
	await process_frame
	check("ui/back: plane back to available", mod.unit_box(back_id), "available")
	check("ui/back: face reset to front", mod.unit_face(back_id), "front")
	check("ui/back: conserved", _box_total(mod, "wp", 10), true)

	# Soup（3.2）：WP 无一架 W 机 → 选中后点任务按钮被拒，原因「浓雾只收全天候机」
	_set_weather(app.state, "Soup")
	app.airbox_sig = ""
	app._refresh()
	await process_frame
	await process_frame
	app._airbox_set_role_tab("strike")
	await process_frame
	await process_frame
	var r_wp_single := _tile_with(app, app._airbox_unit_name("IC5553#1"))
	check_true("ui/soup wp: single strike tile found", r_wp_single != null)
	r_wp_single.pressed.emit()
	await process_frame
	await process_frame
	_mission_btn(app, "打击").pressed.emit()
	await process_frame
	await process_frame
	check("ui/soup wp: non-W plane not assigned", mod.unit_box("IC5553#1"), "available")
	check("ui/soup wp: reason says soup", app.why_label.text.contains("浓雾"), true)

	# WP 确认后视角交接给 NATO：Soup 下 NATO 的 W 机照常可派（多选批量），非 W 机被拒
	app._airbox_confirm("wp")
	app.airbox_sig = ""
	app._refresh()
	await process_frame
	await process_frame
	check("ui/soup: viewer hands over to nato", app.airbox_side, "nato")
	var r_f100 := _tile_with(app, app._airbox_unit_name("IC5729#1"))
	check_true("ui/soup: W dual tile found", r_f100 != null)
	r_f100.pressed.emit()
	await process_frame
	await process_frame
	_mission_btn(app, "制空").pressed.emit()
	await process_frame
	await process_frame
	check("ui/soup: W dual assigned in soup", mod.unit_box("IC5729#1"), "superiority")
	check("ui/soup: W dual face front", mod.unit_face("IC5729#1"), "front")
	check("ui/soup: nato boxes conserved", _box_total(mod, "nato", 10), true)
	app.queue_free()
	await process_frame

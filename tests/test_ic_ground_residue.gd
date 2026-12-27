extends SceneTree

## Iron Curtain 批次 51：核/化打击的「地面影响」动画与常驻残留验收。
##  - 写实残留贴图 scorch_ground / gas_haze 存在、768²、按六角格裁形；
##  - 残留画在地形层（board._draw 里、算子循环之前调 battle_fx.paint_ground_marks），
##    不再由 battle_fx._draw 自己画在特效层，不遮算子/叠数/格号；
##  - 动画收尾与常驻残留共用同一张贴图（_draw_nuke → scorch_ground、_draw_chem → gas_haze）；
##  - 实机走一遍核击 + 化击：动画期间该格交给动画，播完场景清空、常驻层接手且标记保留。
## 运行：godot --headless --path . --script res://tests/test_ic_ground_residue.gd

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


## 从 src 的 from 处开始找 needle，限定在本函数体（下一个顶层 \nfunc ）之内。
func _in_func(src: String, func_sig: String, needle: String) -> bool:
	var a := src.find(func_sig)
	if a < 0:
		return false
	var b := src.find("\nfunc ", a + func_sig.length())
	var body := src.substr(a, (b - a) if b > a else -1)
	return body.find(needle) >= 0


func _run() -> void:
	_test_assets_and_wiring()
	await _test_integration()
	print("IC GROUND RESIDUE  passes=%d  fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)


# ---------------------------------------------------------------- 贴图 + 接线
func _test_assets_and_wiring() -> void:
	for key in ["scorch_ground", "gas_haze"]:
		check_true("asset exists: %s.png" % key, ResourceLoader.exists("res://assets/fx/nuke/%s.png" % key))
	var fx = load("res://scripts/ui/battle_fx.gd").new()
	var st: Texture2D = fx._mark_tex("scorch_ground")
	var gt: Texture2D = fx._mark_tex("gas_haze")
	check_true("mark tex: scorch_ground resolves", st != null)
	check_true("mark tex: gas_haze resolves", gt != null)
	if st != null:
		check("mark tex: scorch 768 wide", st.get_width(), 768)
		check("mark tex: scorch 768 tall", st.get_height(), 768)
	if gt != null:
		check("mark tex: gas 768 wide", gt.get_width(), 768)
		check("mark tex: gas 768 tall", gt.get_height(), 768)
	check_true("mark tex: scorch and gas differ", st != gt)
	check_true("mark tex: cached instance reused", fx._mark_tex("scorch_ground") == st)
	check("mark tex: unknown key -> null", fx._mark_tex("no_such_mark"), null)
	fx.free()

	var fx_src := FileAccess.get_file_as_string("res://scripts/ui/battle_fx.gd")
	var board_src := FileAccess.get_file_as_string("res://scripts/ui/board.gd")
	check_true("wiring: paint_ground_marks(canvas: RID) exists", fx_src.find("func paint_ground_marks(canvas: RID)") >= 0)
	check_true("wiring: old _draw_munition_marks removed", fx_src.find("_draw_munition_marks") < 0)
	check_true("wiring: old _nuke_scar removed", fx_src.find("func _nuke_scar") < 0)
	check_true("wiring: battle_fx._draw no longer paints munition marks itself",
		not _in_func(fx_src, "func _draw() -> void:", "_draw_munition_marks"))
	check_true("wiring: paint_ground_marks reads nuke dict", _in_func(fx_src, "func paint_ground_marks(", "mun.nuke.keys()"))
	check_true("wiring: paint_ground_marks reads chem dict", _in_func(fx_src, "func paint_ground_marks(", "mun.chem.keys()"))
	check_true("wiring: nuke scar uses scorch_ground texture",
		_in_func(fx_src, "func _paint_nuke_scar(", '_mark_tex("scorch_ground")'))
	check_true("wiring: chem residue uses gas_haze texture",
		_in_func(fx_src, "func _paint_chem_residue(", '_mark_tex("gas_haze")'))
	# 动画收尾与常驻残留同一张贴图（交接不跳变）
	check_true("handoff: _draw_nuke grows scorch_ground", _in_func(fx_src, "func _draw_nuke(", '_mark_tex("scorch_ground")'))
	check_true("handoff: _draw_chem spreads gas_haze", _in_func(fx_src, "func _draw_chem(", '_mark_tex("gas_haze")'))
	# 残留画在地形层：board._draw 里在算子循环之前调用
	var idx_call := board_src.find("battle_fx.paint_ground_marks(get_canvas_item())")
	var idx_units := board_src.find("# Units: 一次遍历单位生成 hex -> ids 桶")
	check_true("wiring: board._draw calls paint_ground_marks", idx_call >= 0)
	check_true("wiring: paint_ground_marks called before the units loop",
		idx_call >= 0 and idx_units > idx_call)


# ---------------------------------------------------------------- 实机：核击 + 化击
func _run_air_to_spec(a) -> bool:
	var gs = a.state
	_war_start(gs)
	a._refresh()
	var mod = a._airbox_mod()
	if mod == null:
		return false
	var sup_iid := ""
	var strike_iid := ""
	for raw in mod.units_in("wp", "available"):
		if sup_iid == "" and mod.can_assign(gs, str(raw), "superiority"):
			sup_iid = str(raw)
		if strike_iid == "" and mod.can_assign(gs, str(raw), "strike"):
			strike_iid = str(raw)
	if sup_iid != "":
		a._airbox_assign(sup_iid, "superiority")
	if strike_iid != "":
		a._airbox_assign(strike_iid, "strike")
	a._airbox_confirm("wp")
	a._airbox_confirm("nato")
	a._airbox_resolve_superiority()
	a._airbox_potential_check()
	a._airbox_resolve_losses()
	a._refresh()
	await process_frame
	a._on_action("end")
	await process_frame
	a._refresh()
	await process_frame
	return a.spec_window.visible


func _test_integration() -> void:
	var a = load("res://main.tscn").instantiate()
	a.work_id = "iron-curtain"
	a.scenario_id = "10.3"
	a.game_mode = "SOLO"
	a.game_seed = 20261225
	root.add_child(a)
	for i in range(3):
		await process_frame
	a.size = Vector2(896, 414)
	a.position = Vector2.ZERO
	var gs = a.state
	check_true("integration: reached special munitions window", await _run_air_to_spec(a))
	var fx = a.board.battle_fx
	check_true("integration: board has battle_fx", fx != null)
	if fx == null:
		a.queue_free()
		await process_frame
		return
	var canvas: RID = a.board.get_canvas_item()
	# 没有标记时画常驻层也不报错
	fx.paint_ground_marks(canvas)

	var occupied := ""
	var empty := ""
	for k in gs.hexes:
		var hx := str(k)
		var hh: Dictionary = gs.hexes[hx]
		if not bool(hh.get("playable", false)):
			continue
		if hh.get("entry_letter") != null and str(hh.get("entry_letter")) != "":
			continue
		if occupied == "" and not gs.hex_units(hx).is_empty():
			occupied = hx
		elif empty == "" and gs.hex_units(hx).is_empty():
			empty = hx
		if occupied != "" and empty != "":
			break
	check_true("integration: target hexes found", occupied != "" and empty != "")

	# ---- 核击：落地动画挂在该格；动画期间该格在 busy 名单里（常驻层让位）
	a._spec_release("nuclear")
	a._spec_aim("nuclear")
	a._spec_hex_click(occupied)
	a._refresh()
	await process_frame
	check("nuke: one fx scene running", fx._scenes.size(), 1)
	var sc0: Dictionary = fx._scenes[0] if not fx._scenes.is_empty() else {}
	check("nuke: fx scene kind", str(sc0.get("kind", "")), "nuke")
	check("nuke: fx scene hex", str(sc0.get("hx", "")), occupied)
	check("nuke: scene duration from DUR table", float(sc0.get("dur", 0.0)), float(fx.DUR.get("nuke", 0.0)))
	check_true("nuke: module marks the hex", gs.profile.munitions.nuke.has(occupied))
	fx.paint_ground_marks(canvas)

	# ---- 化击：空格
	a._spec_release("chemical")
	a._spec_aim("chemical")
	a._spec_hex_click(empty)
	a._refresh()
	await process_frame
	check("chem: two fx scenes running", fx._scenes.size(), 2)
	var chem_hx := ""
	for s in fx._scenes:
		if str(s.get("kind", "")) == "chem":
			chem_hx = str(s.get("hx", ""))
	check("chem: fx scene hex", chem_hx, empty)
	check("chem: scene has spread/chem duration", float(fx.DUR.get("chem", 0.0)) > 0.0, true)
	check_true("chem: module marks the hex", gs.profile.munitions.chem.has(empty))
	fx.paint_ground_marks(canvas)

	# ---- 快进播完：场景清空，常驻层接手（标记仍在、盘面照常重绘）
	for i in 600:
		fx._process(1.0 / 30.0)
	check("done: all fx scenes finished", fx._scenes.size(), 0)
	check_true("done: nuke marker keeps the hex (7.5b)", gs.profile.munitions.nuke.has(occupied))
	check_true("done: chem marker keeps the hex until turn end (7.5c)", gs.profile.munitions.chem.has(empty))
	fx.paint_ground_marks(canvas)
	a.board.queue_redraw()
	await process_frame
	await process_frame
	check("done: board still shows both marker icons", a.board.hex_marker_icons.size(), 2)
	check_true("done: board still in tree", is_instance_valid(a.board) and a.board.is_inside_tree())

	# 回合末：Chem 标记按 7.5d 移除 → 常驻毒气随之消失（再画一层不报错）；Nuke 焦土仍在
	var prof = gs.profile
	var second := "wp" if str(prof._first_side()) == "nato" else "nato"
	prof.on_player_turn_end(gs, second)
	a._refresh()
	await process_frame
	fx.paint_ground_marks(canvas)
	a.board.queue_redraw()
	await process_frame
	check_true("turn end: chem dict cleared", prof.munitions.chem.is_empty())
	check_true("turn end: nuke marker remains", prof.munitions.nuke.has(occupied))
	check("turn end: board keeps only the nuke icon", a.board.hex_marker_icons.size(), 1)

	a.queue_free()
	await process_frame
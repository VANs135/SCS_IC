extends SceneTree

## 批次48：7.5 核/化标记落格提示（盘面算子图）与按规则保留/移除。
##  - 7.5b：核打击后在打击格摆 Nuke 标记（IC-4-F_347 蘑菇云），永久留场、永不撤；
##  - 7.5c/7.5d：化武打击后在打击格摆 Chem 标记（IC-4-F_289 化学符号），
##    战争回合末（NATO 崩溃检定后）由 munitions.remove_chem() 清掉，盘面随之消失；
##  - 盘面标记清单由外壳 _refresh() 从模块 nuke/chem 推给 board.hex_marker_icons；
##  - hex_marker_rect()：贴在格左下角，同格多枚向上叠排，小缩放钳到最小 12px。
## 运行：godot --headless --path . --script tests/test_ic_board_markers.gd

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


func _icon(a, hx: String, kind: String) -> Dictionary:
	for it in a.board.hex_marker_icons:
		if it is Dictionary and str(it.get("hex", "")) == hx and str(it.get("kind", "")) == kind:
			return it
	return {}


func _run() -> void:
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
	_war_start(gs)
	a._refresh()
	var mod = a._airbox_mod()
	check_true("air module ready", mod != null)
	var wp_av: Array = mod.units_in("wp", "available")
	var sup_iid := ""
	var strike_iid := ""
	for raw in wp_av:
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
	check_true("spec window visible", a.spec_window.visible)

	# ---------- 打击前：盘面没有核/化标记
	check("pre: no board markers before any strike", a.board.hex_marker_icons.size(), 0)

	var nuke_tex: Texture2D = a._spec_marker_tex("nuke")
	var chem_tex: Texture2D = a._spec_marker_tex("chem")
	check_true("marker textures resolved", nuke_tex != null and chem_tex != null)
	check_true("nuke and chem marker textures differ", nuke_tex != chem_tex)

	# ---------- 选一个有空守军的可玩格（核击）和一个空格（化击）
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
	check_true("target hexes found", occupied != "" and empty != "")

	# ---------- 7.5b 核打击：打击格摆 Nuke 标记算子图
	a._spec_release("nuclear")
	a._spec_aim("nuclear")
	a._spec_hex_click(occupied)
	a._refresh()
	await process_frame
	check("nuke: one board marker icon", a.board.hex_marker_icons.size(), 1)
	var ni := _icon(a, occupied, "nuke")
	check_true("nuke: icon placed on the struck hex", not ni.is_empty())
	check("nuke: icon uses the IC-4-F_347 mushroom-cloud counter",
		ni.get("texture", null), nuke_tex)
	check_true("nuke: module nuke dict records the hex", gs.profile.munitions.nuke.has(occupied))
	check_true("nuke: burn residue / nuke marker does not touch chem dict",
		not gs.profile.munitions.chem.has(occupied))
	# 7.5b：标记外框按投放方上色（北约蓝 / 华约红），盘面标记清单要带 side
	var striker := str(gs.profile.munitions.cur_side())
	check("nuke: board marker carries the striking side", ni.get("side", ""), striker)
	check_true("nuke: side colour is nato blue",
		a.board.marker_side_color("nato").b > a.board.marker_side_color("nato").r)
	check_true("nuke: side colour is wp red",
		a.board.marker_side_color("wp").r > a.board.marker_side_color("wp").b)
	check("nuke: unknown side draws no frame", a.board.marker_side_color("").a, 0.0)

	# ---------- 7.5c 化武打击：打击格摆 Chem 标记算子图
	a._spec_release("chemical")
	a._spec_aim("chemical")
	a._spec_hex_click(empty)
	a._refresh()
	await process_frame
	check("chem: board now carries two marker icons", a.board.hex_marker_icons.size(), 2)
	var ci := _icon(a, empty, "chem")
	check_true("chem: icon placed on the struck hex", not ci.is_empty())
	check("chem: icon uses the IC-4-F_289 chemical-symbol counter",
		ci.get("texture", null), chem_tex)
	check_true("chem: module chem dict records the hex", gs.profile.munitions.chem.has(empty))

	# ---------- 盘面矩形：格左下角、向上叠排、最小 12px
	var r0: Rect2 = a.board.hex_marker_rect(Vector2(100.0, 200.0), 50.0, 0)
	var r1: Rect2 = a.board.hex_marker_rect(Vector2(100.0, 200.0), 50.0, 1)
	check_true("rect: sits left of the hex centre", r0.end.x < 100.0)
	check_true("rect: sits below the hex centre", r0.position.y > 200.0)
	check("rect: scales with hex radius", r0.size.x, 28.0)
	check_true("rect: second marker stacks above the first", r1.end.y <= r0.position.y + 0.01)
	check_true("rect: second marker shares the same column", absf(r1.position.x - r0.position.x) < 0.01)
	var rs: Rect2 = a.board.hex_marker_rect(Vector2.ZERO, 12.0, 0)
	check("rect: clamps to 12px at small zoom", rs.size.x, 12.0)

	# ---------- 7.5d 战争回合末：Chem 标记移除、Nuke 永久保留
	var prof = gs.profile
	var second := "wp" if str(prof._first_side()) == "nato" else "nato"
	prof.on_player_turn_end(gs, second)
	a._refresh()
	await process_frame
	check_true("turn end: chem dict cleared", prof.munitions.chem.is_empty())
	check_true("turn end: nuke dict keeps the hex", prof.munitions.nuke.has(occupied))
	check("turn end: board drops the chem icon, keeps the nuke icon", a.board.hex_marker_icons.size(), 1)
	check_true("turn end: chem icon gone from board", _icon(a, empty, "chem").is_empty())
	var ni2 := _icon(a, occupied, "nuke")
	check_true("turn end: nuke icon still on the struck hex", not ni2.is_empty())
	check("turn end: nuke icon still the mushroom-cloud counter", ni2.get("texture", null), nuke_tex)

	# ---------- 7.5e 同格同时有 Nuke + Chem：两枚图标都留在同一格
	prof.munitions.chem[occupied] = {"by": "nato", "serial": 99}
	a._refresh()
	await process_frame
	check("both: hex carries both nuke and chem icons", a.board.hex_marker_icons.size(), 2)
	check_true("both: nuke icon present", not _icon(a, occupied, "nuke").is_empty())
	check_true("both: chem icon present", not _icon(a, occupied, "chem").is_empty())

	a.queue_free()
	await process_frame
	print("IC BOARD MARKERS  passes=%d  fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
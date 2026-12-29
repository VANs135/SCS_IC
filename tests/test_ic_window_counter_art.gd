extends SceneTree

## 批次47：IC 三扇浮窗（空战 airbox / 特种弹药 spec / 登陆 land）用算子图片显示信息，不再纯文字：
##  - 空战名册：每行头有算子缩略图（TextureRect）；Available/Potential/Recovery 显示正面 image，
##    Superiority/Strike 盒按该机当前面显示（制空=正面、打击=背面 back_image）
##  - 特种弹药窗：库存行（核/化两枚）与已落标记行带标记算子图
##    （markers.json pieces：nuke → IC-4-F_347、chem → IC-4-F_289）
##  - 登陆窗：每个盒内单位行带该单位算子图（_counter_texture）
## 运行：godot --headless --path . --script tests/test_ic_window_counter_art.gd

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


func _node_text(n) -> String:
	var s := ""
	if n is Label:
		s += (n as Label).text
	elif n is Button:
		s += (n as Button).text
	for c in n.get_children():
		s += _node_text(c)
	return s


## 节点树里所有非空贴图（按出现顺序）。
func _textures_in(n: Node, out: Array) -> void:
	if n is TextureRect and (n as TextureRect).texture != null:
		out.append((n as TextureRect).texture)
	# 批次53：空战名册改成「算子图平铺格」，算子图挂在 Button.icon 上。
	if n is Button and (n as Button).icon != null:
		out.append((n as Button).icon)
	for c in n.get_children():
		_textures_in(c, out)


## 批次53：名册平铺格（Button，meta 带 iid/box/unit_name），按机名找那一格。
func _airbox_tile_with(a, needle: String) -> Button:
	for c in a.airbox_list.get_children():
		if c is Button and str((c as Button).get_meta("unit_name", "")) == needle:
			return c as Button
		if c is Container:
			for k in (c as Container).get_children():
				if k is Button and str((k as Button).get_meta("unit_name", "")) == needle:
					return k as Button
	return null


## 名册格上画的那张算子图。
func _tile_thumb(t: Node) -> Texture2D:
	if t is Button:
		return (t as Button).icon
	return null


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
	await process_frame
	var mod = a._airbox_mod()
	check_true("air: air box module found", mod != null)

	# ---------- 贴图库：10.3 全体华约空军正/背面图都取得到，双面机正≠背
	var wp_av: Array = mod.units_in("wp", "available")
	check("air: 10.3 wp has 10 planes", wp_av.size(), 10)
	var bad: Array = []
	for raw in wp_av:
		var iid := str(raw)
		var front: Texture2D = a._airbox_unit_tex(iid, "front")
		var d: Dictionary = gs.unit_def(iid.get_slice("#", 0))
		if front == null:
			bad.append(iid + ":front")
		var bk = d.get("back_image", null)
		if bk != null and str(bk) != "":
			var back: Texture2D = a._airbox_unit_tex(iid, "back")
			if back == null or back == front:
				bad.append(iid + ":back")
	check("air: all wp plane front/back counter textures resolved", bad, [])

	# ---------- 空战指派阶段：名册按任务面分页，三页合计每机一张正面缩略图
	var avail_tex: Array = []
	for cls in ["multi", "sup", "strike"]:
		a._airbox_set_role_tab(str(cls))
		_textures_in(a.airbox_list, avail_tex)
	check("air/assign: one thumbnail per plane in the roster", avail_tex.size(), wp_av.size())
	a._airbox_set_role_tab(a._airbox_class_of(str(wp_av[0])))
	check("air/assign: first tile shows the plane's front counter",
		_tile_thumb(_airbox_tile_with(a, a._airbox_unit_name(str(wp_av[0])))), a._airbox_unit_tex(str(wp_av[0]), "front"))

	# ---------- 双面机（EG MiG-17 / Czech MiG-17）：派进 Strike 盒显示打击面（背面），派进空优盒显示制空面（正面）
	var dual_strike := ""
	var dual_sup := ""
	for raw in wp_av:
		var iid := str(raw)
		var d: Dictionary = gs.unit_def(iid.get_slice("#", 0))
		var af = d.get("air_faces", {})
		if not (af is Dictionary) or not af.has("back") or str(d.get("back_image", "")) == "":
			continue
		if dual_strike == "" and mod.can_assign(gs, iid, "strike"):
			dual_strike = iid
		elif dual_sup == "" and mod.can_assign(gs, iid, "superiority"):
			dual_sup = iid
	check_true("air/assign: 10.3 wp has two two-faced planes", dual_strike != "" and dual_sup != "")
	if dual_strike != "" and dual_sup != "":
		a._airbox_assign(dual_strike, "strike")
		a._airbox_assign(dual_sup, "superiority")
		await process_frame
		await process_frame
		a._airbox_set_role_tab("multi")
		var r_strike := _airbox_tile_with(a, a._airbox_unit_name(dual_strike))
		var r_sup := _airbox_tile_with(a, a._airbox_unit_name(dual_sup))
		check_true("air/assign: strike-box row found", r_strike != null)
		check_true("air/assign: superiority-box row found", r_sup != null)
		if r_strike != null:
			check("air/assign: strike box shows the strike (back) face",
				_tile_thumb(r_strike), a._airbox_unit_tex(dual_strike, "back"))
			check_true("air/assign: back face differs from front face",
				_tile_thumb(r_strike) != a._airbox_unit_tex(dual_strike, "front"))
		if r_sup != null:
			check("air/assign: superiority box shows the superiority (front) face",
				_tile_thumb(r_sup), a._airbox_unit_tex(dual_sup, "front"))
		# 放回 Available 的行头仍回到正面图
		a._airbox_assign(dual_strike, "available")
		await process_frame
		await process_frame
		var r_back_av := _airbox_tile_with(a, a._airbox_unit_name(dual_strike))
		check_true("air/assign: returned plane tile found in Available", r_back_av != null)
		if r_back_av != null:
			check("air/assign: Available tile shows the front face again",
				_tile_thumb(r_back_av), a._airbox_unit_tex(dual_strike, "front"))

	# ---------- 空战走完：五盒名册每机一张图（含 Destroyed 盒的暗色小图）
	a._airbox_confirm("wp")
	a._airbox_confirm("nato")
	a._airbox_resolve_superiority()
	a._airbox_potential_check()
	a._airbox_resolve_losses()
	a._refresh()
	await process_frame
	a._airbox_show_side("wp")
	await process_frame
	var done_tex: Array = []
	for cls in ["multi", "sup", "strike"]:
		a._airbox_set_role_tab(str(cls))
		_textures_in(a.airbox_list, done_tex)
	check("air/done: every plane in the five boxes still has a thumbnail", done_tex.size(), wp_av.size())
	var null_thumbs := 0
	for t in done_tex:
		if t == null:
			null_thumbs += 1
	check("air/done: no empty thumbnail", null_thumbs, 0)

	# ---------- 特种弹药窗：库存行两枚标记图 + 已落 Chem 标记行一枚
	a._on_action("end")
	await process_frame
	a._refresh()
	await process_frame
	check("spec: window visible", a.spec_window.visible, true)
	var nuke_tex: Texture2D = a._spec_marker_tex("nuke")
	var chem_tex: Texture2D = a._spec_marker_tex("chem")
	check_true("spec: nuke marker texture resolved", nuke_tex != null)
	check_true("spec: chem marker texture resolved", chem_tex != null)
	check_true("spec: nuke and chem marker textures differ", nuke_tex != chem_tex)
	var spec_tex: Array = []
	_textures_in(a.spec_list, spec_tex)
	check("spec: inventory row draws both marker counters", spec_tex.size(), 2)
	check("spec: inventory row uses the nuke marker image", spec_tex[0] if spec_tex.size() > 0 else null, nuke_tex)
	check("spec: inventory row uses the chem marker image", spec_tex[1] if spec_tex.size() > 1 else null, chem_tex)
	a._spec_release("chemical")
	a._spec_aim("chemical")
	var aim_hex := ""
	for k in gs.hexes:
		var hh: Dictionary = gs.hexes[str(k)]
		if bool(hh.get("playable", false)) and (hh.get("entry_letter") == null or str(hh.get("entry_letter")) == "") \
				and gs.hex_units(str(k)).is_empty():
			aim_hex = str(k)
			break
	check_true("spec: aim hex found", aim_hex != "")
	a._spec_hex_click(aim_hex)
	a._refresh()
	await process_frame
	var spec_tex2: Array = []
	_textures_in(a.spec_list, spec_tex2)
	check("spec: placed chem marker row adds its counter image", spec_tex2.size(), 3)
	check("spec: placed chem marker row uses the chem marker image",
		spec_tex2[2] if spec_tex2.size() > 2 else null, chem_tex)
	var spec_text := ""
	_textures_in(a.spec_list, [])
	spec_text = _node_text(a.spec_list)
	check_true("spec: placed marker row still names the hex",
		spec_text.contains(aim_hex) and spec_text.contains("回合末移除"))
	a._spec_aim("chemical")
	a._refresh()
	await process_frame

	# 收尾特种弹药阶段 → 登陆窗
	a._spec_finish()
	a._refresh()
	await process_frame
	a._spec_finish()
	a._refresh()
	await process_frame
	a._on_action("end")
	await process_frame
	a._refresh()
	await process_frame
	check("land: window visible", a.land_window.visible, true)
	var lmod = gs.profile.landing_module()
	var pool: Array = lmod.pool_for(str(gs.active_side))
	check_true("land: wp pool has landing units", not pool.is_empty())
	var land_tex: Array = []
	_textures_in(a.land_list, land_tex)
	check("land: one counter image per landing unit", land_tex.size(), pool.size())
	var land_bad := 0
	for i in range(pool.size()):
		var liid := str(pool[i].get("iid", ""))
		var want: Texture2D = a._counter_texture(liid)
		if i >= land_tex.size() or land_tex[i] == null or want == null or land_tex[i] != want:
			land_bad += 1
	check("land: each row shows that unit's own counter image", land_bad, 0)
	# 选中后该行图/按钮同口径高亮：行里仍保留按钮（直接子节点），图不吞点击
	var row0: Node = a.land_list.get_child(0)
	var has_btn := false
	for c in row0.get_children():
		if c is Button:
			has_btn = true
	check_true("land: row keeps its action button next to the image", has_btn)

	# ---------- 地面打击：Strike 盒的「出击」行 = 算子图 + 按钮
	a._on_action("end")
	await process_frame
	a._refresh()
	await process_frame
	check("ground: airbox window visible", a.airbox_window.visible, true)
	var gs_iid := ""
	for raw in mod.units:
		var u: Dictionary = raw
		var uid := str(u.get("iid", ""))
		if str(u.get("side", "")) != str(gs.active_side):
			continue
		var d2: Dictionary = gs.unit_def(uid.get_slice("#", 0))
		var af2 = d2.get("air_faces", {})
		if af2 is Dictionary and af2.has("back") and str(af2["back"].get("role", "")) == "strike":
			gs_iid = uid
			break
	if gs_iid != "":
		var uu: Dictionary = mod._find(gs_iid)
		uu["box"] = "strike"
		uu["face"] = "back"
		a._airbox_show_side(str(gs.active_side))
		a._airbox_set_role_tab(a._airbox_class_of(gs_iid))
		a._refresh()
		await process_frame
		await process_frame
		# 批次53：Strike 盒的格自己就是「出击」按钮（点图出击），不再额外出一枚文字按钮。
		var r_go := _airbox_tile_with(a, a._airbox_unit_name(gs_iid))
		check_true("ground: strike-box tile found", r_go != null)
		if r_go != null:
			check("ground: strike tile is clickable for 出击", r_go.disabled, false)
			check("ground: 出击 tile shows the strike (back) face image", _tile_thumb(r_go), a._airbox_unit_tex(gs_iid, "back"))
	else:
		check_true("ground: a two-faced strike plane exists in 10.3", false)

	a.queue_free()
	await process_frame
	print("IC WINDOW COUNTER ART  passes=%d  fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
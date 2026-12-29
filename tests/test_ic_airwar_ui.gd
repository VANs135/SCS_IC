extends SceneTree

## Iron Curtain 批次 1 · 1.10 阶段与界面验收：
##  - 1.4 阶段序列（先手方开头挂 Air War；增援挪到回合末；10.3 先手 wp）
##  - Run-Up 两段（reinforcement → movement，R3）
##  - airWar 未走完 / 空袭未收尾时 end_phase 被拦
##  - app.gd 盒式空战窗口：初始即在 airWar、五盒名册、逐步按钮（指派 → 确认 → 掷空优 →
##    潜在损失检定 → 损失结算）→ 结束空战后进 groundStrikes
##  - 7.4 地面打击：Strike 盒点机 → 盘面点高亮格 → 结算；未开火取消；可续击 / x2 确认分支
## 运行：godot --headless --path . --script tests/test_ic_airwar_ui.gd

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


## 6.0 / 1.2a：1962+ 剧本也从 Run-Up 开局；本套验 7.0 战争回合的阶段序与界面，先切 war 重开回合一。
func _war_start(gs) -> void:
	gs.profile.mode = "war"
	gs.profile.war_turn = 1
	gs._begin_turn()


func _can_strike_now(gs, mod, iid: String) -> bool:
	## 与 airwar.strike_start 的前置条件同口径：本方行动方、在 Strike 盒、当前面是打击面、天气允许。
	var u: Dictionary = mod._find(iid)
	if u.is_empty():
		return false
	if str(u.get("side", "")) != str(gs.active_side) or str(u.get("box", "")) != "strike":
		return false
	var info: Dictionary = mod.face_info(gs, iid, str(u.get("face", "front")))
	if str(info.get("role", "")) != "strike":
		return false
	if str(mod.weather) == "Soup" and not bool(info.get("all_weather", false)):
		return false
	return true


func _find_striker_state(gs, mod) -> String:
	## 找到一枚能出击的机（优先全天候，Soup 也能飞）。返回 iid 或 ""。
	var prefer := ""
	for raw in mod.striker_ids(str(gs.active_side)):
		var iid := str(raw)
		if not _can_strike_now(gs, mod, iid):
			continue
		var info: Dictionary = mod.face_info(gs, iid, str(mod._find(iid).get("face", "front")))
		if bool(info.get("all_weather", false)):
			return iid
		if prefer == "":
			prefer = iid
	return prefer


func _node_text(n) -> String:
	var s := ""
	if n is Label:
		s += (n as Label).text
	elif n is Button:
		s += (n as Button).text
	for c in n.get_children():
		s += _node_text(c)
	return s


## 空战窗名册的可见文字（含子行的按钮/标签），用来验「封存」时不会漏机名。
func _list_text(app) -> String:
	var out: Array = []
	for c in app.airbox_list.get_children():
		out.append(_node_text(c))
	return "\n".join(out)


## 批次53：名册是算子图平铺格，机名在格的 meta / tooltip 里（不再有文字行）。
func _tile_named(app, needle: String) -> Button:
	for c in app.airbox_list.get_children():
		if c is Button and str((c as Button).get_meta("unit_name", "")) == needle:
			return c as Button
		if c is Container:
			for k in (c as Container).get_children():
				if k is Button and str((k as Button).get_meta("unit_name", "")) == needle:
					return k as Button
	return null


func _run() -> void:
	await _run_logic()
	await _run_ui()
	print("IC AIRWAR UI  passes=%d  fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)


func _run_logic() -> void:
	# ---------- 10.3（1962 战争，先手 wp）——剧本按 6.0 从 Run-Up 开局，这里切到战争回合
	var gs = GameState.new()
	gs.load_work("iron-curtain", "10.3", 424242)
	_war_start(gs)
	check("10.3 active side is wp", gs.active_side, "wp")
	check("10.3 wp order", gs.profile.phase_order("wp"),
		["airWar", "specialMunitions", "landings", "groundStrikes", "movement", "combat", "exploitation", "reinforcement"])
	check("10.3 nato order", gs.profile.phase_order("nato"),
		["landings", "groundStrikes", "movement", "combat", "exploitation", "reinforcement"])
	check("10.3 opens in airWar", gs.phase_key(), "airWar")
	check("10.3 airWar label", gs.phase_name(), "空战")
	check("groundStrikes label", gs.profile.phase_label("groundStrikes"), "地面打击")
	# 空战四步未走完：不能结束 airWar
	gs.notice = ""
	gs.end_phase()
	check("airWar blocked before done", gs.phase_key(), "airWar")
	check_true("block notice set", gs.notice != "")
	check("10.3 war turn starts at 1", gs.profile.war_turn, 1)
	check("10.3 weather rolled on turn begin", str(gs.profile.airwar.weather) in ["Fair", "Soup"], true)

	# ---------- 修复回归：增援排在玩家回合最后一段时，_auto_skip_reinforcement 不许跳回 seq[1]
	var g3 = GameState.new()
	g3.load_work("iron-curtain", "10.3", 424242)
	_war_start(g3)
	g3.phase = GameState.Phase.REINFORCEMENT
	check("10.3 reinforcement is the last phase", g3.profile.phase_order("wp").back(), "reinforcement")
	g3._auto_skip_reinforcement()
	check("auto-skip keeps last-phase reinforcement", g3.phase_key(), "reinforcement")

	# ---------- 修复回归：10.7 北约 Special Assets Box 的化学武器标记 5 枚（原文 12 核 + 5 化）
	var g7 = GameState.new()
	g7.load_work("iron-curtain", "10.7", 424242)
	var sm: Dictionary = g7.scenario.get("specialMarkers", {})
	check("10.7 nato nuclear markers", int(sm.get("nato", {}).get("nuclear", 0)), 12)
	check("10.7 nato chemical markers", int(sm.get("nato", {}).get("chemical", 0)), 5)
	check("10.7 wp nuclear markers", int(sm.get("wp", {}).get("nuclear", 0)), 18)
	check("10.7 wp chemical markers", int(sm.get("wp", {}).get("chemical", 0)), 10)

	# ---------- 10.1（1945 Run-Up）：只有两段，顺序 reinforcement → movement
	var g1 = GameState.new()
	g1.load_work("iron-curtain", "10.1", 424242)
	check("10.1 runup order", g1.profile.phase_order("wp"), ["reinforcement", "movement"])
	check("10.1 runup only two phase ids enabled",
		[g1.profile.phase_enabled(g1, "wp", "reinforcement"), g1.profile.phase_enabled(g1, "wp", "movement"),
			g1.profile.phase_enabled(g1, "wp", "airWar"), g1.profile.phase_enabled(g1, "wp", "groundStrikes"),
			g1.profile.phase_enabled(g1, "wp", "combat")], [true, true, false, false, false])
	check_true("10.1 runup opens inside the two-phase set",
		g1.phase_key() == "reinforcement" or g1.phase_key() == "movement")
	var runup_turn := int(g1.turn)
	var runup_first := str(g1.active_side)
	if g1.phase_key() == "reinforcement":
		g1.end_phase()
	check("10.1 runup next is movement", g1.phase_key(), "movement")
	g1.end_phase()
	check("10.1 runup hands over to the other side", g1.active_side != runup_first, true)
	check("10.1 runup turn not advanced yet", int(g1.turn), runup_turn)
	check_true("10.1 runup second side opens in two-phase set",
		g1.phase_key() == "reinforcement" or g1.phase_key() == "movement")
	if g1.phase_key() == "reinforcement":
		g1.end_phase()
	check("10.1 runup second side is movement", g1.phase_key(), "movement")
	g1.end_phase()
	check("10.1 runup advances the turn after both sides", int(g1.turn), runup_turn + 1)


func _run_ui() -> void:
	var packed = load("res://main.tscn")
	var app = packed.instantiate()
	app.work_id = "iron-curtain"
	app.scenario_id = "10.3"
	app.game_mode = "SOLO"
	app.game_seed = 20261225
	root.add_child(app)
	await process_frame
	await process_frame
	await process_frame

	var gs = app.state
	_war_start(gs)
	app._refresh()
	await process_frame
	var mod = app._airbox_mod()
	check_true("app: IC scenario loaded", gs != null and gs.profile != null and gs.profile.work_id == "iron-curtain")
	check_true("app: air box module found", mod != null)
	check("app: opens in airWar", gs.phase_key(), "airWar")
	check("app: air box window visible", app.airbox_window.visible, true)
	check("app: phase chip shows both sides", app.phase_chip_label.text.contains("空战（双方）"), true)
	check("app: end button names air war", app.end_button.text, "结束空战  →")
	# 批次43 窗口隔离：7.3b 秘密指派期名册只给本视角方（SOLO 先给行动方 wp）一页。
	check("app: secret assign shows only the viewed side tab", app.airbox_tabs.get_child_count(), 1)
	check_true("app: five boxes drawn", app.airbox_list.get_child_count() > 5)
	check_true("app: actions row has confirm for viewed side", app.airbox_actions.get_child_count() == 1)
	# 当前查看方默认 = 行动方 wp
	check("app: default viewed side", app.airbox_side, "wp")
	# 修复回归（P1）：窗口必须落在设计视口（896×414）以内，不能伸到屏外
	app.size = Vector2(896, 414)
	app.position = Vector2.ZERO
	app._airbox_fit()
	var win_rect: Rect2 = app.airbox_window.get_global_rect()
	check_true("layout: window inside 896x414 design viewport",
		win_rect.position.y + win_rect.size.y <= 414.0 and win_rect.position.x + win_rect.size.x <= 896.0)
	check_true("layout: window tall enough to show the roster", win_rect.size.y >= 190.0)
	app.size = Vector2(896, 896)
	app.position = Vector2.ZERO
	app._airbox_fit()

	# 联机回归（P2）：对手页签不显示确认按钮；直接调用也不能误确认本方/代确认对手
	app.net_guest = {}
	app.local_side = "wp"
	app.airbox_side = "nato"
	app._fill_airbox_window(mod)
	check("net: opponent tab has no confirm button", app.airbox_actions.get_child_count(), 0)
	app._airbox_confirm("nato")
	check("net: confirm guard keeps own side unconfirmed", bool(mod.assigned.get("wp", false)), false)
	check("net: confirm guard keeps opponent unconfirmed", bool(mod.assigned.get("nato", false)), false)
	app.local_side = "nato"
	app._fill_airbox_window(mod)
	check("net: own tab keeps confirm button", app.airbox_actions.get_child_count(), 1)
	app.net_guest = null
	app.local_side = ""
	app.airbox_side = "wp"
	app._refresh()
	await process_frame

	# ---------- 7.3b 指派（UI 回调）
	var wp_av: Array = mod.units_in("wp", "available")
	var sup_iid := ""
	var strike_iid := ""
	for raw in wp_av:
		if sup_iid == "" and mod.can_assign(gs, str(raw), "superiority"):
			sup_iid = str(raw)
		if strike_iid == "" and mod.can_assign(gs, str(raw), "strike"):
			strike_iid = str(raw)
	check_true("assign: wp has a superiority-capable plane", sup_iid != "")
	app._airbox_assign(sup_iid, "superiority")
	check("assign: plane moved to superiority box", mod.unit_box(sup_iid), "superiority")
	# 角色不符 / 越权（nato 的机在 wp 的指派窗里不能动 → 其实 assign 不分窗，只按机主）
	check_true("assign: window rebuilt", app.airbox_sig != "")
	# 确认 wp 指派 → 锁定
	app._airbox_confirm("wp")
	check("confirm: wp locked", bool(mod.assigned.get("wp", false)), true)
	var before_box: String = str(mod.unit_box(sup_iid))
	app._airbox_assign(sup_iid, "available")
	check("confirm: locked side cannot reassign", mod.unit_box(sup_iid), before_box)
	check("confirm: stage still assign until both", str(mod.stage), "assign")
	# 7.3b 保密：wp 已确认、nato 还没 → wp 名册已封存；SOLO 确认后视角自动交接给 nato。
	check("seal: wp sealed while nato pending", app._airbox_sealed("wp", mod), true)
	check("seal: nato not sealed", app._airbox_sealed("nato", mod), false)
	check("handover: SOLO confirm passes the window to the other side", app.airbox_side, "nato")
	check("handover: one tab (nato only) during secret assign", app.airbox_tabs.get_child_count(), 1)
	check_true("handover: nato sees own roster, not the sealed wp one",
		_list_text(app).contains(app._airbox_unit_name(sup_iid)) == false)
	# SOLO 里不能代确认还没轮到的/已封存的对方：先切回 wp 视角试确认 nato 应被拦。
	app._airbox_confirm("wp")
	check("handover: own confirm not double-applied", bool(mod.assigned.get("nato", false)), false)
	# PVE（玩家 wp / AI nato）：wp 已确认在等 AI → 窗停在本方封存页，不揭晓盒内分布。
	app.game_mode = "PVE"
	app.player_side = "wp"
	app.ai_side = "nato"
	app._refresh()
	var sealed_text: String = _list_text(app)
	check_true("seal: list says 封存", sealed_text.contains("指派已封存"))
	check_true("seal: sealed list hides plane names", not sealed_text.contains(app._airbox_unit_name(sup_iid)))
	check("seal: PVE tab marks the sealed side", _node_text(app.airbox_tabs.get_child(0)).contains("封存"), true)
	app._airbox_confirm("nato")
	check("seal: PVE cannot confirm the AI side", bool(mod.assigned.get("nato", false)), false)
	app.game_mode = "SOLO"
	app._refresh()
	app._airbox_show_side("wp")
	check("seal: secret assign refuses switching to the other side", app.airbox_side, "nato")
	app._airbox_confirm("nato")
	check("confirm: both sides → superiority stage", str(mod.stage), "superiority")
	check("seal: nothing sealed once both confirmed", app._airbox_sealed("wp", mod), false)
	app._refresh()
	check("reveal: both tabs back after both confirmed", app.airbox_tabs.get_child_count(), 2)
	app._airbox_show_side("wp")
	# 批次52：名册按任务面分类分页，揭晓时要翻到该机所在的那一页。
	app._airbox_set_role_tab(app._airbox_class_of(sup_iid))
	check_true("seal: names revealed after both confirm", _tile_named(app, app._airbox_unit_name(sup_iid)) != null)
	app._airbox_show_side("nato")
	check("confirm: actions row shows roll button", app.airbox_actions.get_child_count(), 1)

	# 联机 UI 同单机：非行动席保留同一控件但置灰，直接调用也不生效
	app.net_guest = {}
	app.local_side = "nato"
	app._fill_airbox_window(mod)
	check("net: non-active airbox keeps roll button", app.airbox_actions.get_child_count(), 1)
	check("net: non-active roll button disabled",
		(app.airbox_actions.get_child(0) as Button).disabled, true)
	app._airbox_resolve_superiority()
	check("net: non-active roll call no-op", str(mod.stage), "superiority")
	app.local_side = "wp"
	app._fill_airbox_window(mod)
	check("net: active roll button enabled",
		(app.airbox_actions.get_child(0) as Button).disabled, false)
	app.net_guest = null
	app.local_side = ""
	app._refresh()
	await process_frame

	# nato 也可指派（切到 nato 视图，指派失败的角色会被拦）
	app._airbox_show_side("nato")
	check("tab: viewed side switched", app.airbox_side, "nato")
	check("tab: actions now disabled-confirm for locked nato", app.airbox_actions.get_child_count(), 1)

	# ---------- 7.3d 掷空优 → 7.3e 潜在损失检定 → 损失结算
	app._airbox_resolve_superiority()
	check("superiority: stage → losses", str(mod.stage), "losses")
	check_true("superiority: level recorded", str(mod.last_superiority.get("level", "")) != "")
	check("superiority: actions row shows potential-check button", app.airbox_actions.get_child_count(), 1)
	app._airbox_potential_check()
	check("potential: stage → resolve", str(mod.stage), "resolve")
	check("potential: actions row shows losses button", app.airbox_actions.get_child_count(), 1)
	app._airbox_resolve_losses()
	check("losses: stage → done", str(mod.stage), "done")
	check("done: no action buttons left", app.airbox_actions.get_child_count(), 0)

	# ---------- 结束空战 → 特种弹药（1.4：空战后、地面打击前）→ Ground Strikes
	app._on_action("end")
	check("end: airWar → specialMunitions", gs.phase_key(), "specialMunitions")
	check("end: still wp to move", gs.active_side, "wp")
	await process_frame
	app._refresh()
	check("special: spec window visible", app.spec_window.visible, true)
	check("special: airbox window hidden", app.airbox_window.visible, false)
	var smod = gs.profile.special_module()
	check("special: wp slot current", str(smod.cur_side()), "wp")
	check("special: wp/ nato marker inventory drawn", app.spec_window.visible, true)
	# 联机 UI 同单机：当前时段属于 wp；nato 席位看到同一套按钮但全部置灰、点击无效
	app.net_guest = {}
	app.local_side = "nato"
	app._fill_spec_window(smod)
	# 7.5 窗只有两枚「释放 ⇄ 打击」共位按钮（核/化各一），完成按钮单独一行
	check("net spec: 2 shared slots", app.spec_actions.get_child_count(), 2)
	check("net spec: release label before unlock",
		(app.spec_actions.get_child(0) as Button).text, "释放核武")
	var spec_all_disabled := true
	for c in app.spec_actions.get_children():
		if c is Button and not (c as Button).disabled:
			spec_all_disabled = false
	check("net spec: non-current slot buttons all disabled", spec_all_disabled, true)
	app._spec_release("chemical")
	app._spec_aim("chemical")
	app._spec_finish()
	check("net spec: non-current release no-op", smod.is_released("wp", "chemical"), false)
	check("net spec: non-current aim no-op", app.spec_aim_kind, "")
	check("net spec: non-current finish no-op", str(smod.cur_side()), "wp")
	app.local_side = "wp"
	app._fill_spec_window(smod)
	check("net spec: current slot release enabled",
		(app.spec_actions.get_child(0) as Button).disabled, false)
	app.net_guest = null
	app.local_side = ""
	app._refresh()
	await process_frame
	# 释放化武 → 瞄准 → 点盘面空格落标记
	app._spec_release("chemical")
	check("special: wp chem released", smod.is_released("wp", "chemical"), true)
	# 7.5a：解锁后同一格换成打击按钮（不再另起一枚、也不留「已释放化武」死按钮）
	check("special: chem slot morphs to strike",
		(app.spec_actions.get_child(1) as Button).text, "化武打击")
	check("special: chem slot strike enabled",
		(app.spec_actions.get_child(1) as Button).disabled, false)
	app._spec_aim("chemical")
	check("special: aim on", app.spec_aim_kind, "chemical")
	check("special: chem slot morphs to cancel",
		(app.spec_actions.get_child(1) as Button).text, "取消化武打击")
	var aim_hex := ""
	for k in gs.hexes:
		var hh: Dictionary = gs.hexes[str(k)]
		if bool(hh.get("playable", false)) and (hh.get("entry_letter") == null or str(hh.get("entry_letter")) == "") \
				and gs.hex_units(str(k)).is_empty():
			aim_hex = str(k)
			break
	check_true("special: aim hex found", aim_hex != "")
	check("special: aim click consumed", app._spec_hex_click(aim_hex), true)
	check("special: chem marker placed", smod.chem.has(aim_hex), true)
	check("special: wp chem left 6", int(smod.left["wp"]["chemical"]), 6)
	app._spec_aim("chemical")
	check("special: aim toggled off", app.spec_aim_kind, "")
	# 非瞄准状态下点格不消费
	check("special: click not consumed without aim", app._spec_hex_click(aim_hex), false)
	# 东缘入场带格不可瞄准（规则层 / 窗口错误提示）
	var stripe_hex := ""
	for k in gs.hexes:
		var el = gs.hexes[str(k)].get("entry_letter")
		if el != null and str(el) != "":
			stripe_hex = str(k)
			break
	check_true("special: stripe hex found", stripe_hex != "")
	app._spec_aim("chemical")
	check("special: stripe click swallowed", app._spec_hex_click(stripe_hex), true)
	check("special: stripe strike placed nothing", smod.chem.has(stripe_hex), false)
	check("special: wp chem left still 6", int(smod.left["wp"]["chemical"]), 6)
	app._spec_aim("chemical")
	check_true("special: wp finish", bool(gs.profile.special_finish_side(gs, "wp").get("ok", false)))
	check("special: cur nato", str(smod.cur_side()), "nato")
	app._refresh()
	check("special: nato slot buttons redrawn", app.spec_actions.get_child_count() >= 2, true)
	gs.notice = ""
	gs.end_phase()
	check("special: end blocked until nato slot done", gs.phase_key(), "specialMunitions")
	check_true("special: block notice set", gs.notice != "")
	gs.notice = ""
	app._spec_finish()
	check("special: stage done after nato finish", str(smod.stage), "done")
	await process_frame
	app._refresh()
	check("special: spec window hidden when done", app.spec_window.visible, false)
	app._on_action("end")
	check("end: specialMunitions → landings", gs.phase_key(), "landings")
	await process_frame
	app._refresh()
	check("landings: land window visible", app.land_window.visible, true)
	check("landings: airbox window hidden", app.airbox_window.visible, false)
	# 联机 UI 同单机：行动方 wp 的登陆窗，nato 席位按钮置灰且选择/点格不生效
	var lmod = gs.profile.landing_module()
	var land_pool: Array = lmod.pool_for("wp")
	check_true("landings: wp pool has landing units", not land_pool.is_empty())
	app.net_guest = {}
	app.local_side = "nato"
	app.land_sig = ""
	app._refresh_land_window()
	var land_btn_count := 0
	var land_btns_disabled := true
	for row in app.land_list.get_children():
		for c in row.get_children():
			if c is Button:
				land_btn_count += 1
				if not (c as Button).disabled:
					land_btns_disabled = false
	check_true("net land: wp landing buttons drawn", land_btn_count > 0)
	check("net land: non-active landing buttons disabled", land_btns_disabled, true)
	var land_iid := str(land_pool[0].get("iid", ""))
	var land_kind := "air" if bool(land_pool[0].get("air", false)) else "amp"
	app._land_pick(land_iid, land_kind)
	check("net land: non-active pick rejected", app.land_pick_iid, "")
	app.land_pick_iid = land_iid
	app.land_pick_kind = land_kind
	check("net land: non-active hex click passes through", app._land_hex_click("__nope__"), false)
	check("net land: non-active click keeps pick", app.land_pick_iid, land_iid)
	app.local_side = "wp"
	app.land_sig = ""
	app._refresh_land_window()
	var active_land_btn_ok := false
	for row in app.land_list.get_children():
		for c in row.get_children():
			if c is Button and not (c as Button).disabled:
				active_land_btn_ok = true
	check("net land: active landing buttons enabled", active_land_btn_ok, true)
	# 成功回执才清掉待落选择（失败时保留）
	app._net_last_ic_sig = ""
	app._net_consume_ic({"lastIc": {"seq": 987654, "side": "wp", "op": "landing_do",
		"payload": {"iid": land_iid, "hex": "__x__", "kind": land_kind},
		"result": {"ok": true, "name": "X"}}})
	check("net land: success receipt clears pick", app.land_pick_iid, "")
	app.net_guest = null
	app.local_side = ""
	app._refresh()
	await process_frame
	app._on_action("end")
	check("end: landings → groundStrikes", gs.phase_key(), "groundStrikes")
	check("end: still wp to move", gs.active_side, "wp")
	check("tab: follows the active side when the phase changes", app.airbox_side, gs.active_side)
	await process_frame
	check("ground: window stays visible", app.airbox_window.visible, true)
	check_true("ground: info shows strike prompt", app.airbox_info.text.contains("高亮敌格"))

	# 天气兜底：Soup 只收全天候机；若这一局掷出 Soup 且 wp 没有全天候打击机，则把天气改回 Fair 再测
	if str(mod.weather) == "Soup" and _find_striker_state(gs, mod) == "":
		mod.weather = "Fair"
		app.airbox_sig = ""
		app._refresh()
	# 若损失结算把 wp 的 Strike 盒清空了，补一枚进 Strike 盒只为把 7.4 界面流程走通
	if mod.striker_ids("wp").is_empty():
		for raw in mod.units_in("wp", "available"):
			var af = gs.unit_def(str(raw).get_slice("#", 0)).get("air_faces", {})
			if af is Dictionary and af.has("front") and str(af["front"].get("role", "")) == "strike":
				var u: Dictionary = mod._find(str(raw))
				u["box"] = "strike"
				u["face"] = "front"
				break
		app.airbox_sig = ""
		app._refresh()
	var striker := _find_striker_state(gs, mod)
	check_true("ground: wp has a striker in Strike box", striker != "")

	# ---------- 7.4 出击 → 取消未开火（飞机留在 Strike 盒）
	app._airbox_strike_start(striker)
	check_true("strike: active after start", mod.strike_active())
	check("strike: nothing struck yet", str(mod.strike.get("hex", "")), "")
	check_true("strike: actions show cancel", app.airbox_actions.get_child_count() == 1)
	app._airbox_strike_cancel()
	check_true("strike: cancel clears active strike", not mod.strike_active())
	check("strike: cancel keeps plane in Strike box", mod.unit_box(striker), "strike")

	# 空袭进行中不能结束 Ground Strikes
	app._airbox_strike_start(striker)
	check_true("strike: restart ok", mod.strike_active())
	# 联机 UI 同单机：非行动席的空袭中按钮置灰，盘面点击不归它消费
	app.net_guest = {}
	app.local_side = "nato"
	app._fill_airbox_window(mod)
	check("net strike: non-active keeps cancel button", app.airbox_actions.get_child_count(), 1)
	check("net strike: non-active cancel disabled",
		(app.airbox_actions.get_child(0) as Button).disabled, true)
	check("net strike: non-active map click not consumed", app._airbox_strike_click("__nope__"), false)
	app._airbox_strike_cancel()
	check_true("net strike: non-active cancel no-op", mod.strike_active())
	app.local_side = "wp"
	app._fill_airbox_window(mod)
	check("net strike: active cancel enabled",
		(app.airbox_actions.get_child(0) as Button).disabled, false)
	app.net_guest = null
	app.local_side = ""
	app._refresh()
	await process_frame
	gs.notice = ""
	gs.end_phase()
	check("strike: phase end blocked while strike active", gs.phase_key(), "groundStrikes")
	check_true("strike: block notice set", gs.notice != "")
	gs.notice = ""

	# ---------- 点盘面高亮敌格（7.4 结算）
	var targets: Array = mod.strike_targets(gs)
	check_true("strike: targets non-empty", targets.size() > 0)
	check_true("strike: highlight drawn", app.board.highlights.has(str(targets[0])))
	# 非目标格：吞掉点击并提示
	var before_hex := str(mod.strike.get("hex", ""))
	check("strike: non-target click swallowed", app._airbox_strike_click("__nope__"), true)
	check("strike: non-target leaves strike untouched", str(mod.strike.get("hex", "")), before_hex)
	var hx := str(targets[0])
	check("strike: target click swallowed", app._airbox_strike_click(hx), true)
	check_true("strike: hex 0 struck", str(mod.strike.get("hex", "")) == hx or not mod.strike_active())
	# 7.4 第 3–4 步：命中后必须续击高亮的相邻未打敌格（没有「提前停」按钮）；
	# 无可续格时规则层自动收尾（x2 第一击 → await_second，否则回 Available）。
	var steps := 0
	while mod.strike_active() and not bool(mod.strike.get("await_second", false)) and steps < 30:
		steps += 1
		var cur := str(mod.strike.get("hex", ""))
		var nxt: Array = mod.strike_targets(gs)
		check_true("strike: continue targets non-empty while active", nxt.size() > 0)
		check_true("strike: continue targets exclude struck hex", not nxt.has(cur))
		for t in nxt:
			check("strike: continue target adjacent", HexGrid.distance(cur, str(t)), 1)
		check("strike: old hex click swallowed", app._airbox_strike_click(cur), true)
		check("strike: old hex not re-struck", str(mod.strike.get("hex", "")), cur)
		check("strike: continue click swallowed", app._airbox_strike_click(str(nxt[0])), true)
	if mod.strike_active() and bool(mod.strike.get("await_second", false)):
		# x2 第一击结束：确认或放弃
		check_true("strike: actions show x2 confirm pair", app.airbox_actions.get_child_count() == 2)
		app._airbox_strike_finish()
		check_true("strike: x2 declined → plane back to available", mod.unit_box(striker) == "available")
	check_true("strike: run ended by the rules (no voluntary stop)", not mod.strike_active())
	check_true("strike: finished plane left the Strike box", mod.unit_box(striker) != "strike")

	# ---------- 7.4a 第二击前潜损失败 → 结果卡（不再只留一条 toast）
	# 直接构造 await_second 态（只验失败分支的呈现）：空优第 4 档时 wp 潜损失值 10，
	# 单次通过概率 6/36，循环几次必中一次失败。
	var seal_ok := false
	mod.sup_idx = 4
	for attempt in range(8):
		mod.strike = {"iid": sup_iid, "side": "wp", "await_second": true, "run": 2,
			"hex": "", "visited": {}, "can_continue": false, "last": []}
		app.result_card.visible = false
		app._airbox_strike_second()
		if mod.strike.is_empty() and app.result_card.visible:
			seal_ok = true
			break
	check_true("x2: pending second strike failure shows a result card", seal_ok)
	check_true("x2: card names the second strike", app.result_title.text.contains("第二击"))

	# ---------- 阶段不再被拦（空袭收尾后）
	gs.end_phase()
	check("ground: end → movement", gs.phase_key(), "movement")

	# ---------- PVE：AI 那一方的特种弹药时段自动收尾（10.3 先手 wp 是玩家，nato 是 AI）。
	# 阶段归先手方，AI 回合不会覆盖它，若不自动收尾人类玩家得替 AI 点【完成】才能过闸门。
	var app2 = packed.instantiate()
	app2.work_id = "iron-curtain"
	app2.scenario_id = "10.3"
	app2.game_mode = "PVE"
	app2.player_side = "wp"
	app2.game_seed = 20261225
	root.add_child(app2)
	await process_frame
	await process_frame
	var gs2 = app2.state
	check("pve: ai side is nato", app2.ai_side, "nato")
	_war_start(gs2)
	gs2.phase = GameState.Phase.SPECIAL_MUNITIONS
	app2._refresh()
	await process_frame
	await process_frame
	var smod2 = gs2.profile.special_module()
	check("pve: human slot stays open", str(smod2.cur_side()), "wp")
	check("pve: ai slot not finished yet", bool(smod2.done.get("nato", false)), false)
	gs2.profile.special_finish_side(gs2, "wp")
	app2._refresh()
	await process_frame
	await process_frame
	await process_frame
	check("pve: ai slot auto-finished", bool(smod2.done.get("nato", false)), true)
	check("pve: stage done without human clicking", str(smod2.stage), "done")
	app2.queue_free()
	await process_frame

	# ---------- 批次72：PVE 里 AI 是空战后手方（10.3 玩家 wp 先手、AI nato 后手）。
	# 玩家确认后 AI 必须自己把 nato 那一半名册封存，不然 assigned 缺一半、空战推不动。
	var app4 = packed.instantiate()
	app4.work_id = "iron-curtain"
	app4.scenario_id = "10.3"
	app4.game_mode = "PVE"
	app4.player_side = "wp"
	app4.game_seed = 20261225
	root.add_child(app4)
	await process_frame
	await process_frame
	var gs4 = app4.state
	_war_start(gs4)
	app4._refresh()
	await process_frame
	var mod4 = app4._airbox_mod()
	check("airesp: phase is airWar", gs4.phase_key(), "airWar")
	check("airesp: active side is the human", gs4.active_side, "wp")
	check("airesp: ai_side nato", app4.ai_side, "nato")
	check("airesp: nothing pending before the human confirms", app4._ai_air_responder_pending(), false)
	var nato_assignable := 0
	for raw in mod4.units_in("nato", "available"):
		var iid := str(raw)
		if mod4.can_assign(gs4, iid, "superiority") or mod4.can_assign(gs4, iid, "strike"):
			nato_assignable += 1
	# 玩家把自己的机全派进盒并确认
	for raw in mod4.units_in("wp", "available"):
		var iid := str(raw)
		for box in ["superiority", "strike"]:
			if mod4.can_assign(gs4, iid, box):
				mod4.assign(gs4, iid, box)
				break
	app4._airbox_confirm("wp")
	check("airesp: ai sealed its half", bool(mod4.assigned.get("nato", false)), true)
	check("airesp: ai flew every nato plane into a box",
		mod4.units_in("nato", "superiority").size() + mod4.units_in("nato", "strike").size(), nato_assignable)
	check("airesp: both confirmed → superiority", str(mod4.stage), "superiority")
	check("airesp: nothing left pending", app4._ai_air_responder_pending(), false)
	app4._refresh()
	await process_frame
	check("airesp: human gets the roll button", app4.airbox_actions.get_child_count(), 1)
	app4.queue_free()
	await process_frame

	# ---------- 空战结果窗（7.3d/e）：制空 → 潜损检定 → 空损结算跑完要摊开整段结果
	var app3 = packed.instantiate()
	app3.work_id = "iron-curtain"
	app3.scenario_id = "10.3"
	app3.game_mode = "SOLO"
	app3.game_seed = 20261225
	root.add_child(app3)
	await process_frame
	await process_frame
	var gs3 = app3.state
	_war_start(gs3)
	app3._refresh()
	await process_frame
	var mod3 = app3._airbox_mod()
	check_true("airres: module found", mod3 != null)
	# 直接把两方的机摆进盒，跳过分派环节，只验结果窗。
	var put := {"nato": 3, "wp": 2}
	for raw in mod3.units:
		var u: Dictionary = raw
		var side := str(u.get("side", ""))
		if int(put.get(side, 0)) <= 0:
			continue
		if not mod3.can_assign(gs3, str(u.get("iid", "")), "superiority"):
			continue
		mod3.assign(gs3, str(u.get("iid", "")), "superiority")
		put[side] = int(put.get(side, 0)) - 1
	mod3.stage = mod3.STAGE_SUPERIORITY
	app3._airbox_resolve_superiority()
	check_true("airres: superiority recorded", not (mod3.last_superiority as Dictionary).is_empty())
	app3._airbox_potential_check()
	var checks3: Array = mod3.last_check
	check_true("airres: loss checks recorded", checks3.size() > 0)
	check_true("airres: every check carries a threshold",
		checks3.all(func(c): return int(c.get("value", 0)) > 0))
	app3._airbox_resolve_losses()
	await process_frame
	check("airres: window visible after the chain", app3.airres_window.visible, true)
	check_true("airres: title names the turn",
		app3.airres_title.text.contains("空战结果") and app3.airres_title.text.contains("回合"))
	var text := ""
	for c in app3.airres_list.get_children():
		text += _node_text(c)
	check_true("airres: shows the superiority roll", text.contains("制空战") and text.contains("2d6"))
	check_true("airres: shows the level in Chinese", text.contains("空优等级"))
	check_true("airres: shows the loss sections", text.contains("潜损检定") and text.contains("损失结算"))
	check_true("airres: groups the checks by result",
		text.contains("通过 · 留在原盒") or text.contains("进潜在损失盒"))
	var thumbs := 0
	for c in app3.airres_list.get_children():
		if c is GridContainer:
			thumbs += c.get_child_count()
	check_true("airres: lists counters instead of per-unit text", thumbs > 0)
	check_true("airres: no per-unit dice lines", not text.contains("2d6 7"))
	check_true("airres: shows post-battle boxes", text.contains("战后各盒"))
	check_true("airres: names the level not the raw English only",
		not text.contains("空优等级：NATO Control"))
	# 离开空战阶段：结果窗跟着收起
	gs3.phase = GameState.Phase.MOVEMENT
	app3._refresh()
	await process_frame
	check("airres: window hides outside the air phase", app3.airres_window.visible, false)
	app3.queue_free()
	await process_frame

	app.queue_free()
	await process_frame
extends SceneTree

## Iron Curtain 联机协议/裁判/视图镜像回归。
## 覆盖：net gate 开放、ic_action 命令白名单与席位校验、空战 7.3b 指派保密视图、
## 空战四步、特种弹药释放/打击/收尾、登陆、地面打击、Run-Up 结束、2.3b 选项、
## workState 镜像到客机、联机 PVE 的 AI 空战驱动。

const Proto = preload("res://scripts/net/protocol.gd")
const MatchSession = preload("res://scripts/net/match_session.gd")
const ViewMirror = preload("res://scripts/net/view_mirror.gd")
const NetCaps = preload("res://scripts/net/net_caps.gd")

var passes := 0
var fails := 0
var _cmd_n := 0


func check(label: String, got, want) -> void:
	if got == want:
		passes += 1
		print("PASS  ", label)
	else:
		fails += 1
		print("FAIL  ", label, "  got=", got, " want=", want)


func check_true(label: String, cond: bool) -> void:
	check(label, cond, true)


func _send(sess, seat: String, kind: String, payload: Dictionary) -> Dictionary:
	_cmd_n += 1
	var msg: Dictionary = Proto.make_command(seat, "cmd-%06d" % _cmd_n, int(sess.seq),
		kind, payload)
	return sess.submit(msg)


func _ic(sess, seat: String, op: String, fields: Dictionary = {}) -> Dictionary:
	var p := fields.duplicate(true)
	p["op"] = op
	return _send(sess, seat, "ic_action", p)


func _seat_of(sess, side: String) -> String:
	return sess.side_seat(side)


func _war_state(scenario: String = "10.3", seed_value: int = 20261227) -> GameState:
	var gs := GameState.new()
	if not gs.load_work("iron-curtain", scenario, seed_value):
		return null
	# 直接摆到战争第 1 回合的空战阶段（跳过开战增援决策；本测试只测 IC 专规联机）。
	gs.setup_active = false
	gs.finish_reinforcement_decisions()
	gs.profile.mode = "war"
	gs.profile.war_turn = 1
	gs.profile.weather_state = "Fair"
	var aw = gs.profile.air_war_module()
	aw.weather = "Fair"
	aw.begin_turn(1)
	gs.profile.special_module().begin_turn(1, bool(gs.profile.aggressor_nato()))
	gs.profile.landing_module().begin_turn(1)
	gs.phase = GameState.Phase.AIR_WAR
	gs.active_side = str(gs.profile._first_side())
	return gs


func _run() -> void:
	# 1) gate
	var gate: Dictionary = NetCaps.scenario_gate("iron-curtain", "10.1")
	check("gate: iron-curtain open", bool(gate.get("ok", false)), true)

	var gs := _war_state()
	check_true("state loaded", gs != null)
	if gs == null:
		_finish()
		return
	var sess = MatchSession.new()
	var sr: Dictionary = sess.setup_new(gs, {"a": "nato", "b": "wp"})
	check("session setup_new ok", bool(sr.get("ok", false)), true)

	# 2) workState 镜像与初始空战状态
	var v0: Dictionary = sess.view_for("a")
	var ws0: Dictionary = (v0.get("work", {}) as Dictionary).get("workState", {})
	check_true("view carries workState", not ws0.is_empty())
	check("view workState mode", str(ws0.get("mode", "")), "war")
	var mod = gs.profile.air_war_module()
	check("air war begins in assign stage", str(mod.stage), "assign")

	# 3) 空战指派：只能派本方飞机
	var nato_iid := ""
	var nato_box := ""
	for iid in mod.units_in("nato", "available"):
		if bool(mod.can_assign(gs, str(iid), "strike")):
			nato_iid = str(iid)
			nato_box = "strike"
			break
		if bool(mod.can_assign(gs, str(iid), "superiority")):
			nato_iid = str(iid)
			nato_box = "superiority"
			break
	check_true("found assignable NATO aircraft", nato_iid != "")
	var r_assign: Dictionary = _ic(sess, "a", "air_assign", {"iid": nato_iid, "box": nato_box})
	if not bool(r_assign.get("ok", false)):
		print("DEBUG air_assign ", r_assign)
	check("air_assign accepted for own side", bool(r_assign.get("ok", false)), true)
	check("aircraft moved to box", str(mod.unit_box(nato_iid)), nato_box)
	# 7.3b 保密：指派期内 lastIc 不能绕过 workState 把对手的 iid/box 泄露给另一方。
	var va_assign: Dictionary = sess.view_for("a")
	var vb_assign: Dictionary = sess.view_for("b")
	check("actor view keeps own air_assign lastIc",
		str((va_assign.get("lastIc", {}) as Dictionary).get("op", "")), "air_assign")
	check("opponent view redacts secret air_assign lastIc",
		(vb_assign.get("lastIc", {}) as Dictionary).is_empty(), true)
	check("opponent view lastIc does not leak aircraft id",
		str(vb_assign.get("lastIc", {})).contains(nato_iid), false)
	var wp_strike_iid := ""
	for iid in mod.units_in("wp", "available"):
		if bool(mod.can_assign(gs, str(iid), "strike")):
			wp_strike_iid = str(iid)
			break
	check_true("found assignable WP strike aircraft", wp_strike_iid != "")
	if wp_strike_iid != "":
		check("WP air_assign strike accepted",
			bool(_ic(sess, "b", "air_assign", {"iid": wp_strike_iid, "box": "strike"}).get("ok", false)), true)
	var r_wrong: Dictionary = _ic(sess, "b", "air_assign", {"iid": nato_iid, "box": "available"})
	check("air_assign rejected for opponent seat", bool(r_wrong.get("ok", true)), false)

	# 4) 7.3b 保密：双方确认前对手飞机盒位被抹掉并封存
	var va: Dictionary = sess.view_for("a")
	var vb: Dictionary = sess.view_for("b")
	var sealed_b: Dictionary = vb.get("icAirSealed", {})
	var sealed_a: Dictionary = va.get("icAirSealed", {})
	check("masked view (WP seat) seals NATO", bool(sealed_b.get("nato", false)), true)
	check("masked view (NATO seat) seals WP", bool(sealed_a.get("wp", false)), true)
	var masked_nato_box := ""
	for raw in ((((vb.get("work", {}) as Dictionary).get("workState", {}) as Dictionary).get("airwar", {}) as Dictionary).get("units", []) as Array):
		if str((raw as Dictionary).get("iid", "")) == nato_iid:
			masked_nato_box = str((raw as Dictionary).get("box", ""))
			break
	check("opponent assignment hidden from WP seat", masked_nato_box, "available")

	# 5) 双方确认 → 进入空优，全部揭晓
	check("NATO confirm ok", bool(_ic(sess, "a", "air_confirm").get("ok", false)), true)
	check("WP still sees NATO sealed", bool((sess.view_for("b").get("icAirSealed", {}) as Dictionary).get("nato", false)), true)
	check("opponent view redacts confirm during secret assign",
		(sess.view_for("b").get("lastIc", {}) as Dictionary).is_empty(), true)
	check("WP confirm ok", bool(_ic(sess, "b", "air_confirm").get("ok", false)), true)
	check("stage -> superiority", str(mod.stage), "superiority")
	check("seal lifted after both confirmed", (sess.view_for("b").get("icAirSealed", {}) as Dictionary).is_empty(), true)

	# 6) 空优/潜在损失/损失结算：仅行动方（先手）可掷
	var active_side := str(gs.active_side)
	var act_seat := _seat_of(sess, active_side)
	var non_act_seat := "b" if act_seat == "a" else "a"
	check("non-active seat cannot roll air superiority",
		bool(_ic(sess, non_act_seat, "air_superiority").get("ok", true)), false)
	check("air superiority ok", bool(_ic(sess, act_seat, "air_superiority").get("ok", false)), true)
	check("stage -> losses", str(mod.stage), "losses")
	check("potential loss check ok", bool(_ic(sess, act_seat, "air_potential").get("ok", false)), true)
	check("stage -> resolve", str(mod.stage), "resolve")
	check("loss resolution ok", bool(_ic(sess, act_seat, "air_losses").get("ok", false)), true)
	check("stage -> done", str(mod.stage), "done")

	# 7) 结束空战 → 特种弹药（按顺序由当前时段的席位操作）
	check("end air war phase", bool(_send(sess, act_seat, "end_phase", {}).get("ok", false)), true)
	check("phase -> specialMunitions", int(gs.phase), int(GameState.Phase.SPECIAL_MUNITIONS))
	var mm = gs.profile.special_module()
	var cur_side := str(mm.cur_side())
	var cur_seat := _seat_of(sess, cur_side)
	var other_seat := "b" if cur_seat == "a" else "a"
	check("wrong seat rejected on special release",
		bool(_ic(sess, other_seat, "spec_release", {"kind": "nuclear"}).get("ok", true)), false)
	var kind := "nuclear" if int(mm.left[cur_side]["nuclear"]) > 0 else "chemical"
	check("spec_release ok", bool(_ic(sess, cur_seat, "spec_release", {"kind": kind}).get("ok", false)), true)
	check_true("release recorded", bool(mm.released[cur_side][kind]))
	var target_hx := ""
	for raw in gs.hexes.keys():
		var hx := str(raw)
		if not bool(mm.is_forbidden_target(gs, hx)):
			target_hx = hx
			break
	var left_before := int(mm.left[cur_side][kind])
	check_true("marker left has stock before strike", left_before > 0)
	var r_strike: Dictionary = _ic(sess, cur_seat, "spec_strike", {"kind": kind, "hex": target_hx})
	if not bool(r_strike.get("ok", false)):
		print("DEBUG spec_strike kind=", kind, " hx=", target_hx, " ", r_strike)
	check("spec_strike ok", bool(r_strike.get("ok", false)), true)
	check("marker left decreases", int(mm.left[cur_side][kind]), left_before - 1)
	check_true("lastIc carries spec result", str((sess.view_for(cur_seat).get("lastIc", {}) as Dictionary).get("op", "")) == "spec_strike")
	# 双方收尾
	for _i in 2:
		if str(mm.stage) != "active":
			break
		var cs := str(mm.cur_side())
		check("spec finish ok for " + cs, bool(_ic(sess, _seat_of(sess, cs), "spec_finish").get("ok", false)), true)
	check("munitions done", str(mm.stage), "done")
	check("end special phase", bool(_send(sess, act_seat, "end_phase", {}).get("ok", false)), true)
	check("phase -> landings", int(gs.phase), int(GameState.Phase.LANDINGS))

	# 8) 登陆阶段：有合法目标则落一枚，然后结束阶段
	var land_side := str(gs.active_side)
	var land_seat := _seat_of(sess, land_side)
	var landed_ok := false
	for raw in gs.profile.landing_pool(land_side):
		var e: Dictionary = raw
		var iid := str(e.get("iid", ""))
		for kind2 in ["amp", "air"]:
			if (kind2 == "amp" and not bool(e.get("amp", false))) or (kind2 == "air" and not bool(e.get("air", false))):
				continue
			var hs: Array = gs.profile.landing_eligible(gs, land_side, iid, kind2)
			if hs.is_empty():
				continue
			var rl: Dictionary = _ic(sess, land_seat, "landing_do", {"iid": iid, "hex": str(hs[0]), "kind": kind2})
			check("landing_do ok", bool(rl.get("ok", false)), true)
			check_true("landed unit on map", gs.unit_state.has(iid))
			landed_ok = true
			break
		if landed_ok:
			break
	check("end landings phase", bool(_send(sess, land_seat, "end_phase", {}).get("ok", false)), true)
	check("phase -> groundStrikes", int(gs.phase), int(GameState.Phase.GROUND_STRIKES))

	# 9) 地面打击：行动方 Strike 盒有可出击飞机则走 start（无目标则取消）
	var strike_iid := ""
	if active_side == "wp" and wp_strike_iid != "":
		strike_iid = wp_strike_iid
	elif active_side == "nato" and nato_box == "strike":
		strike_iid = nato_iid
	if strike_iid != "" and str(mod.unit_box(strike_iid)) == "strike":
		var rs: Dictionary = _ic(sess, land_seat, "air_strike_start", {"iid": strike_iid})
		check("air_strike_start ok", bool(rs.get("ok", false)), true)
		if bool(rs.get("ok", false)):
			var targets: Array = mod.strike_targets(gs)
			if targets.is_empty():
				check("air_strike_cancel ok", bool(_ic(sess, land_seat, "air_strike_cancel").get("ok", false)), true)
			else:
				var rh: Dictionary = _ic(sess, land_seat, "air_strike_hex", {"hex": str(targets[0])})
				check("air_strike_hex ok", bool(rh.get("ok", false)), true)
	check("end ground strikes phase", bool(_send(sess, land_seat, "end_phase", {}).get("ok", false)), true)

	# 10) 2.3b 选项：只能由候选所属方切换
	var cands: Array = gs.profile.special_candidates()
	if not cands.is_empty():
		var c0: Dictionary = cands[0]
		var cside := str(c0.get("side", ""))
		var cseat := _seat_of(sess, cside)
		var oseat := "b" if cseat == "a" else "a"
		var uid := str(c0.get("unitId", ""))
		var ro: Dictionary = _ic(sess, oseat, "opt_special", {"uid": uid, "choice": "regular"})
		check("opt_special rejected for opponent seat", bool(ro.get("ok", true)), false)
		var rn: Dictionary = _ic(sess, cseat, "opt_special", {"uid": uid, "choice": "regular"})
		check("opt_special accepted for owner side", bool(rn.get("ok", false)), true)
		check("special choice recorded", gs.profile.special_choice_of(uid), "regular")
		# 9.1 POMCUS：只有北约能切；10.1 不适用时拒绝
		if bool(gs.profile.pomcus_available()):
			check("opt_pomcus rejected for WP seat",
				bool(_ic(sess, "b", "opt_pomcus").get("ok", true)), false)
			var rp: Dictionary = _ic(sess, "a", "opt_pomcus")
			check("opt_pomcus ok for NATO", bool(rp.get("ok", false)), true)
			check("pomcus flag toggled", bool(gs.profile.pomcus_enabled), true)
		else:
			check("opt_pomcus rejected when unavailable",
				bool(_ic(sess, "a", "opt_pomcus").get("ok", true)), false)

	# 11) 视图镜像到客机 GameState
	var guest := _war_state()
	check_true("guest state loaded", guest != null)
	if guest != null:
		var srcv: Dictionary = sess.view_for("b")
		ViewMirror.apply(guest, srcv)
		var gws: Dictionary = guest.profile.capture_work_state()
		check("mirror: guest mode synchronized", str(gws.get("mode", "")), str(gs.profile.mode))
		check("mirror: guest airwar stage synchronized", str((gws.get("airwar", {}) as Dictionary).get("stage", "")), str(mod.stage))
		check("mirror: guest munitions synchronized", str((gws.get("munitions", {}) as Dictionary).get("stage", "")), str(gs.profile.munitions.stage))
		check("mirror: guest landed pool synchronized",
			(guest.profile.landing_pool(land_side)).size(), gs.profile.landing_pool(land_side).size())

	# 12) Run-Up：结束增援阶段后宣布 Run-Up 移动结束（服务端推进阶段）
	var gs2 := GameState.new()
	check_true("runup scenario loads", gs2.load_work("iron-curtain", "10.1", 42))
	gs2.finish_reinforcement_decisions()
	gs2.finish_reinforcement_decisions()
	var sess2 = MatchSession.new()
	var sr2: Dictionary = sess2.setup_new(gs2, {"a": "nato", "b": "wp"})
	check("runup session ok", bool(sr2.get("ok", false)), true)
	var rs0 := str(gs2.active_side)
	var rs0_seat := _seat_of(sess2, rs0)
	check("runup ready in movement", gs2.phase_key(), "movement")
	var rre: Dictionary = _ic(sess2, rs0_seat, "runup_end")
	if not bool(rre.get("ok", false)):
		print("DEBUG runup_end ", rre)
	check("runup_end accepted", bool(rre.get("ok", false)), true)
	check_true("runup_end advanced phase/turn",
		gs2.phase_key() != "movement" or str(gs2.active_side) != rs0)

	# 13) 联机 PVE：AI 方（WP）在空战阶段自动指派并确认
	var gs3 := _war_state("10.1", 777)
	var sess3 = MatchSession.new()
	var sr3: Dictionary = sess3.setup_new(gs3, {"a": "nato"}, null, "iron-curtain", "10.1", {"wp": "veteran"})
	check("pve session ok", bool(sr3.get("ok", false)), true)
	var beat: Dictionary = sess3.pump_ai_beat()
	check("pve beat acted", bool(beat.get("acted", false)), true)
	check("pve AI confirmed WP assignment", bool(gs3.profile.air_war_module().assigned.get("wp", false)), true)

	# 14) 联机 PVE Run-Up：AI 开堆后只推一拍应继续移动，不能每走一步就抢先掷续掷骰
	var gs4 := GameState.new()
	check_true("pve runup scenario loads", gs4.load_work("iron-curtain", "10.1", 1234))
	gs4.finish_reinforcement_decisions()
	gs4.finish_reinforcement_decisions()
	check("pve runup starts in movement", gs4.phase_key(), "movement")
	var ai_runup_side := str(gs4.active_side)
	var human_side := str(gs4.other_side(ai_runup_side))
	var sess4 = MatchSession.new()
	var sr4: Dictionary = sess4.setup_new(gs4, {"a": human_side}, null, "iron-curtain", "10.1",
		{ai_runup_side: "recruit"})
	check("pve runup session ok", bool(sr4.get("ok", false)), true)
	var rumod = gs4.profile.runup_module()
	var open_hx := ""
	var open_uid := ""
	for raw_uid in gs4.unit_state.keys():
		var uid := str(raw_uid)
		if gs4.unit_side(uid) != ai_runup_side or not gs4.is_alive(uid):
			continue
		var hx := str(gs4.unit_state[uid].get("hex", ""))
		if hx == "":
			continue
		for raw_h in gs4.reachable(uid).keys():
			var h := str(raw_h)
			if h == hx or gs4.is_exit_hex(h) or gs4.stack_room_at(h, ai_runup_side) <= 0:
				continue
			open_hx = hx
			open_uid = uid
			break
		if open_uid != "":
			break
	check_true("pve runup found a movable AI stack", open_uid != "")
	if open_uid != "":
		rumod.open_stack(gs4, open_hx)
		var hex_before := str(gs4.unit_state[open_uid].get("hex", ""))
		var rolls_before: int = (rumod.rolls as Array).size()
		var beat_mv: Dictionary = sess4.pump_ai_beat()
		check_true("pve runup AI beat acted", bool(beat_mv.get("acted", false)))
		check("pve runup beat moved without premature roll",
			(rumod.rolls as Array).size(), rolls_before)
		var moved_any := false
		for raw_m in rumod.stack_units.keys():
			var muid := str(raw_m)
			if str(gs4.unit_state.get(muid, {}).get("hex", "")) != hex_before:
				moved_any = true
				break
		check_true("pve runup generic AI moved the open stack", moved_any)
		check("pve runup stack stays open for continuation", str(rumod.open_hex), open_hx)

	_finish()


func _finish() -> void:
	print("IC NET  pass=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)


func _init() -> void:
	call_deferred("_run")
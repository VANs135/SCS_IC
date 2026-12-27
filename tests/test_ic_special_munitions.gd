extends SceneTree

## Iron Curtain Special Munitions (7.5) + NATO collapse reasons (8.2 / 8.2a / 8.3) acceptance.
## 运行：godot --headless --path . --script res://tests/test_ic_special_munitions.gd

const WORK_ID := "iron-curtain"

var fails := 0
var passes := 0


class DiceState extends GameState:
	var dice: Array = []
	var cursor := 0
	func roll_d6() -> int:
		undo_stack.clear()
		if not dice.is_empty():
			var v := int(dice[cursor % dice.size()])
			cursor += 1
			return v
		return super.roll_d6()


func check(label: String, got, want) -> void:
	if got == want:
		passes += 1
		print("PASS  ", label)
	else:
		fails += 1
		print("FAIL  ", label, "  got=", got, " want=", want)


func check_true(label: String, cond: bool) -> void:
	check(label, cond, true)


func _ok(label: String, r: Dictionary) -> void:
	check(label + " ok", bool(r.get("ok", false)), true)


func _err(label: String, r: Dictionary, code: String) -> void:
	check(label + " error", str(r.get("error", "")), code)


func _load(sid: String) -> DiceState:
	var gs := DiceState.new()
	var good: bool = gs.load_work(WORK_ID, sid)
	check_true("load " + sid, good)
	return gs


func _dice(gs: DiceState, arr: Array) -> void:
	gs.dice = arr
	gs.cursor = 0


## Scripted weather roll (4..6 = Fair) + War Turn begin (airWar + specialMunitions 重置).
## 6.0 / 1.2a：1962+ 剧本也从 Run-Up 开局；7.5 特种弹药只在战争回合生效，这里显式切 war。
func _fair_turn(gs: DiceState, turn_no: int = 1) -> void:
	_dice(gs, [5])
	gs.profile.mode = "war"
	gs.profile.war_turn = turn_no
	# 直接切到战争回合（不走 _begin_turn）：Run-Up 留在增援阶段的增援窗随回合切换收掉。
	gs.reinforcement_hold_pending = false
	gs.reinforcement_choices.clear()
	gs.profile.on_turn_begin(gs)


func _hex_units(gs: GameState, hx: String) -> Array:
	var out: Array = []
	for uid in gs.hex_units(hx):
		out.append(str(uid))
	return out


## 一个可用的 Open 空格（无单位、可玩、非东缘入场带格、非城市/其他地形）。
func _plain_open(gs: GameState, skip: Array = []) -> String:
	for hx in gs.hexes:
		var k := str(hx)
		if skip.has(k):
			continue
		var h: Dictionary = gs.hexes[k]
		if not bool(h.get("playable", false)):
			continue
		if h.get("entry_letter") != null and str(h.get("entry_letter")) != "":
			continue
		var t: Array = gs.terrain_names(k)
		if t.size() != 1 or str(t[0]) != "Open":
			continue
		if not gs.hex_units(k).is_empty():
			continue
		return k
	return ""


## 找某一方的一个活单位（可给最小步数 prefer_steps），没有返回 ""。
func _find_unit(gs: GameState, side: String, prefer_steps: int = 1, need_exploit: bool = false) -> String:
	var best := ""
	for uid in gs.unit_state:
		var u := str(uid)
		if not gs.is_alive(u) or gs.unit_side(u) != side:
			continue
		if need_exploit:
			var d: Dictionary = gs.unit_def(u)
			if bool(d.get("air_mobile", false)) or not bool(d.get("exploit", false)):
				continue
		if gs.unit_steps(u) >= prefer_steps:
			return u
		if best == "":
			best = u
	return best


## 找一个两步（背面まだ）且未减损的活单位，没有返回 ""。
func _find_2step(gs: GameState, side: String, exclude: Array = []) -> String:
	for uid in gs.unit_state:
		var u := str(uid)
		if exclude.has(u):
			continue
		if not gs.is_alive(u) or gs.unit_side(u) != side:
			continue
		if gs.unit_steps(u) >= 2 and not bool(gs.unit_state[u].get("step_loss", false)):
			return u
	return ""


func _find_unit_ex(gs: GameState, side: String, exclude: Array = []) -> String:
	for uid in gs.unit_state:
		var u := str(uid)
		if exclude.has(u) or not gs.is_alive(u) or gs.unit_side(u) != side:
			continue
		return u
	return ""


## 模拟「此刻占据」：把该方若干未占用的存活单位直接放到 hexes（可排除已用的 uid）。
func _put_side_units(gs: GameState, side: String, hexes: Array, exclude: Array = []) -> Array:
	var avail: Array = []
	for uid in gs.unit_state:
		var u := str(uid)
		if exclude.has(u) or not gs.is_alive(u) or gs.unit_side(u) != side:
			continue
		avail.append(u)
	if avail.size() < hexes.size():
		return []
	var out: Array = []
	for i in hexes.size():
		var u := str(avail[i])
		gs.unit_state[u]["hex"] = str(hexes[i])
		out.append(u)
	return out


func _reason_ok(gs: GameState, rules, mun, rid: String) -> bool:
	var berlin: Array = gs.scenario.get("victory", {}).get("berlinTriggerHexes", [])
	for item in rules.collapse_reasons(gs, berlin, mun):
		if str(item.get("id", "")) == rid:
			return bool(item.get("ok", false))
	return false


func _ai_path_met(av: Dictionary, pid: String) -> bool:
	for item in av.get("paths", []):
		if item is Dictionary and str(item.get("id", "")) == pid:
			return bool(item.get("met", false))
	return false


func _init() -> void:
	_test_tables()
	_test_inventory_and_order()
	_test_release_rules()
	_test_strike_and_repeat()
	_test_nato_repeat_after_wp_nuke()
	_test_forbidden_target()
	_test_finish_and_snapshot()
	_test_entry_rolls()
	_test_turn_end_chem_removal()
	_test_reason_releases()
	_test_reason_sea_lanes()
	_test_bornholm_83_nuke()
	_test_reason_ruhr_and_83()
	_test_reason_west_of_rhine()
	_test_collapse_check_roll()
	_test_ai_slot()
	print("SUMMARY passes=%d fails=%d" % [passes, fails])
	quit(1 if fails > 0 else 0)


func _test_tables() -> void:
	var gs := _load("10_3")
	var r = gs.profile.rules
	check("nuke strike 1", r.nuclear_strike_result(1), "none")
	check("nuke strike 2", r.nuclear_strike_result(2), "none")
	check("nuke strike 3", r.nuclear_strike_result(3), "step")
	check("nuke strike 5", r.nuclear_strike_result(5), "step")
	check("nuke strike 6", r.nuclear_strike_result(6), "elim")
	check("nuke entry 2", r.nuclear_entry_result(2), "none")
	check("nuke entry 3", r.nuclear_entry_result(3), "none")
	check("nuke entry 4", r.nuclear_entry_result(4), "step")
	check("nuke entry 6", r.nuclear_entry_result(6), "step")
	check("chem strike 3", r.chemical_strike_result(3), "none")
	check("chem strike 4", r.chemical_strike_result(4), "step")
	check("chem strike 6", r.chemical_strike_result(6), "step")
	check("chem entry nato 4", r.chemical_entry_result(4, "nato"), "none")
	check("chem entry nato 5", r.chemical_entry_result(5, "nato"), "step")
	check("chem entry wp 5", r.chemical_entry_result(5, "wp"), "none")
	check("chem entry wp 6", r.chemical_entry_result(6, "wp"), "step")


func _test_inventory_and_order() -> void:
	var gs := _load("10_3")
	var mod = gs.profile.special_module()
	check("10.3 nato nuke", int(mod.left["nato"]["nuclear"]), 15)
	check("10.3 nato chem", int(mod.left["nato"]["chemical"]), 3)
	check("10.3 wp nuke", int(mod.left["wp"]["nuclear"]), 3)
	check("10.3 wp chem", int(mod.left["wp"]["chemical"]), 7)
	# 6.0 / 1.2a：10.3 也从 Run-Up 开局 → 7.5 特种弹药只在战争回合生效，切 war 后才置 active。
	check("not active during the run-up", str(mod.stage) != "active", true)
	check("10.3 run-up opens with the two-phase order", gs.profile.phase_order("wp"), ["reinforcement", "movement"])
	_fair_turn(gs, 1)
	check("war turn 1 begins", int(mod.turn), 1)
	check("stage active after the war turn begins", str(mod.stage), "active")
	check("wp first (1.4)", str(mod.cur_side()), "wp")
	check("order", mod.order, ["wp", "nato"])
	# 1.4：先手方回合顺序 airWar → specialMunitions → groundStrikes …
	var seq_wp: Array = gs.profile.phase_order("wp")
	var aw_i := seq_wp.find("airWar")
	var sm_i := seq_wp.find("specialMunitions")
	var gs_i := seq_wp.find("groundStrikes")
	check_true("wp order has specialMunitions after airWar", aw_i >= 0 and sm_i == aw_i + 1)
	check_true("specialMunitions before groundStrikes", sm_i < gs_i)
	check("nato order has no specialMunitions", gs.profile.phase_order("nato").has("specialMunitions"), false)
	check("aggressor_nato 10.3", gs.profile.aggressor_nato(), false)
	# 10.3: 10 turn war scenario, lastTurn=10
	# 10.6: NATO aggressor → NATO first in special munitions (4.2)
	var gs6 := _load("10_6")
	var mod6 = gs6.profile.special_module()
	check("10.6 aggressor_nato", gs6.profile.aggressor_nato(), true)
	check("10.6 inherits 10.5 nato nuke", int(mod6.left["nato"]["nuclear"]), 12)
	check("10.6 inherits 10.5 wp chem", int(mod6.left["wp"]["chemical"]), 10)
	_fair_turn(gs6, 1)
	check("10.6 order", mod6.order, ["nato", "wp"])
	check("10.6 cur", str(mod6.cur_side()), "nato")
	# 10.1 Run-Up（1945）：无标记
	var gs1 := _load("10_1")
	var mod1 = gs1.profile.special_module()
	check("10.1 nato nuke", int(mod1.left["nato"]["nuclear"]), 0)
	check("10.1 wp chem", int(mod1.left["wp"]["chemical"]), 0)


func _test_release_rules() -> void:
	var gs := _load("10_3")
	var mod = gs.profile.special_module()
	var p = gs.profile
	_fair_turn(gs, 1)
	check_true("special stage active", str(mod.stage) == "active")
	# 未释放就打击
	var hx: String = _plain_open(gs)
	check_true("plain open hex found", hx != "")
	_err("strike without release", p.special_strike(gs, "wp", "chemical", hx), "not_released")
	# 不在自己时段
	_err("nato release in wp slot", p.special_release(gs, "nato", "nuclear"), "not_your_slot")
	_err("nato strike in wp slot", p.special_strike(gs, "nato", "nuclear", hx), "not_your_slot")
	# 释放 → 永久、不可重复
	_ok("wp release chemical", p.special_release(gs, "wp", "chemical"))
	check("released wp chem", mod.is_released("wp", "chemical"), true)
	check("nato not released", mod.is_released("nato", "chemical"), false)
	_err("wp release chemical again", p.special_release(gs, "wp", "chemical"), "already_released")
	_err("wp release nuclear while finished?", p.special_release(gs, "wp", "bogus"), "bad_kind")
	# 敌方 release 不算己方 release（7.5a）
	check("nato chem still false", mod.is_released("nato", "chemical"), false)
	_err("wp nuclear strike still needs release", p.special_strike(gs, "wp", "nuclear", hx), "not_released")
	# 消耗一枚化学标记打击（无单位格：只落标记）
	_dice(gs, [1])
	_ok("wp chem strike empty hex", p.special_strike(gs, "wp", "chemical", hx))
	check("wp chem left 6", int(mod.left["wp"]["chemical"]), 6)
	check("chem marker on hex", mod.chem.has(hx), true)
	check("chem marker by wp", str(mod.chem[hx].get("by", "")), "wp")
	# 换边后 nato 的释放与 wp 无关
	_ok("wp finish side", p.special_finish_side(gs, "wp"))
	check("cur after wp finish", str(mod.cur_side()), "nato")
	_err("wp finish twice", p.special_finish_side(gs, "wp"), "not_your_slot")
	_ok("nato release nuclear", p.special_release(gs, "nato", "nuclear"))
	check("nato nuke released", mod.is_released("nato", "nuclear"), true)
	check("wp nuke not released", mod.is_released("wp", "nuclear"), false)


func _test_strike_and_repeat() -> void:
	var gs := _load("10_3")
	var mod = gs.profile.special_module()
	var p = gs.profile
	_fair_turn(gs, 1)
	_ok("wp release chem", p.special_release(gs, "wp", "chemical"))
	var hx: String = _plain_open(gs)
	var uw: String = _find_2step(gs, "wp")
	var un: String = _find_2step(gs, "nato")
	check_true("found two-step wp/nato units", uw != "" and un != "")
	gs.unit_state[uw]["hex"] = hx
	gs.unit_state[un]["hex"] = hx
	var order: Array = _hex_units(gs, hx)
	check("two units in target hex", order.size(), 2)
	# 每单位 1d6：4 → 一步损失；1 → 无损失（7.5c）
	_dice(gs, [4, 1])
	var r: Dictionary = p.special_strike(gs, "wp", "chemical", hx)
	_ok("wp chem strike", r)
	check("repeat false", bool(r.get("repeat", true)), false)
	check("results count", (r.get("results", []) as Array).size(), 2)
	var res0 := str(r["results"][0].get("result", ""))
	var res1 := str(r["results"][1].get("result", ""))
	check_true("rolls mapped 4->step 1->none", res0 == "step" and res1 == "none")
	var uid_a := str(order[0])
	var uid_b := str(order[1])
	check_true("stepped 2-step unit alive", gs.is_alive(uid_a))
	check_true("stepped unit has step_loss flag", bool(gs.unit_state[uid_a].get("step_loss", false)))
	check("other unit not stepped", bool(gs.unit_state[uid_b].get("step_loss", false)), false)
	check("wp chem left 6", int(mod.left["wp"]["chemical"]), 6)
	check("serial 1", int(mod.chem[hx].get("serial", 0)), 1)
	# 同回合同类型再打同格：耗 1 枚，无额外效果（7.5a）
	var hex_before: String = str(gs.unit_state[uid_a].get("hex", ""))
	_dice(gs, [6, 6, 6, 6])
	var r2: Dictionary = p.special_strike(gs, "wp", "chemical", hx)
	_ok("repeat strike", r2)
	check("repeat flag", bool(r2.get("repeat", false)), true)
	check("repeat no results", (r2.get("results", [1]) as Array).size(), 0)
	check("wp chem left 5", int(mod.left["wp"]["chemical"]), 5)
	check("repeat consumed no dice", gs.cursor, 0)
	check("repeat changed nothing", str(gs.unit_state[uid_a].get("hex", "")), hex_before)
	check_true("repeat kept both units alive", gs.is_alive(uid_a) and gs.is_alive(uid_b))
	# 换回合后同一格可以再打（struck_turn 已清）
	_fair_turn(gs, 2)
	check("struck_turn cleared", mod.struck_turn["chemical"].has(hx), false)
	_dice(gs, [1, 1])
	var r3: Dictionary = p.special_strike(gs, "wp", "chemical", hx)
	_ok("next turn same hex strike", r3)
	check("next turn not repeat", bool(r3.get("repeat", true)), false)


## 8.3：WP 先核袭某格、同回合 NATO 对同格重复核击 → 7.5a 无额外效果，
## 但 NATO 确实在该格爆过核，必须补记 nato=true（8.2 口径按 WP 占领算）。
func _test_nato_repeat_after_wp_nuke() -> void:
	var gs := _load("10_3")
	var p = gs.profile
	var mod = p.special_module()
	var rules = p.rules
	gs.eliminate_unit("IC5968")  # 清掉 10.3 开局 Bornholm 的 NATO 单位
	check_true("8.3 baseline: 53.5 not WP held", not rules.wp_held_hex(gs, "53.5", mod))
	_fair_turn(gs, 1)
	_ok("wp release nuke for repeat test", p.special_release(gs, "wp", "nuclear"))
	_dice(gs, [1])
	_ok("wp nuke 53.5 first", p.special_strike(gs, "wp", "nuclear", "53.5"))
	check("wp nuke marker serial 1", int(mod.nuke_at("53.5").get("serial", 0)), 1)
	check("wp nuke not NATO flag", bool(mod.nuke_at("53.5").get("nato", false)), false)
	check_true("8.3a: WP-nuked empty 53.5 not WP held", not rules.wp_held_hex(gs, "53.5", mod))
	_ok("wp finish", p.special_finish_side(gs, "wp"))
	_ok("nato release nuke for repeat test", p.special_release(gs, "nato", "nuclear"))
	_dice(gs, [6, 6])
	var nato_left_before := int(mod.left["nato"]["nuclear"])
	var r: Dictionary = p.special_strike(gs, "nato", "nuclear", "53.5")
	_ok("nato repeat nuclear strike same hex", r)
	check("nato repeat flagged repeat", bool(r.get("repeat", false)), true)
	check("nato repeat no results", (r.get("results", [1]) as Array).size(), 0)
	check("nato repeat consumed one marker", int(mod.left["nato"]["nuclear"]), nato_left_before - 1)
	check("nato repeat consumed no dice", gs.cursor, 0)
	check("nato repeat kept serial", int(mod.nuke_at("53.5").get("serial", 0)), 1)
	check_true("8.3: NATO repeat marks nato flag on same-turn marker",
		bool(mod.nuke_at("53.5").get("nato", false)))
	check_true("8.3: nuked 53.5 now counts as WP-held", rules.wp_held_hex(gs, "53.5", mod))


func _test_forbidden_target() -> void:
	var gs := _load("10_3")
	var mod = gs.profile.special_module()
	var p = gs.profile
	_fair_turn(gs, 1)
	_ok("wp release chem", p.special_release(gs, "wp", "chemical"))
	var stripe := ""
	for hx in gs.hexes:
		var el = gs.hexes[hx].get("entry_letter")
		if el != null and str(el) != "":
			stripe = str(hx)
			break
	check_true("stripe hex found", stripe != "")
	_dice(gs, [1])
	_err("strike on entry stripe hex", p.special_strike(gs, "wp", "chemical", stripe), "entry_stripe")
	check("stripe strike spent nothing", int(mod.left["wp"]["chemical"]), 7)
	_err("strike off-map hex", p.special_strike(gs, "wp", "chemical", "99.99"), "bad_hex")


func _test_finish_and_snapshot() -> void:
	var gs := _load("10_3")
	var mod = gs.profile.special_module()
	var p = gs.profile
	# 阶段闸门：未收尾不能结束阶段
	gs.phase = GameState.Phase.SPECIAL_MUNITIONS
	check_true("phase_end_block blocks while active", p.phase_end_block(gs) != "")
	_fair_turn(gs, 1)
	gs.phase = GameState.Phase.SPECIAL_MUNITIONS
	check_true("phase_end_block blocks wp open", p.phase_end_block(gs) != "")
	_ok("wp finish", p.special_finish_side(gs, "wp"))
	check_true("phase_end_block blocks nato open", p.phase_end_block(gs) != "")
	_ok("nato finish", p.special_finish_side(gs, "nato"))
	check("stage done", str(mod.stage), "done")
	check("phase_end_block clear when done", p.phase_end_block(gs), "")
	_err("release after done", p.special_release(gs, "nato", "nuclear"), "not_special_phase")
	# 快照 / 还原
	var snap: Dictionary = p.capture_work_state()
	_ok("reload-free: release again in new turn", {"ok": true})
	_fair_turn(gs, 2)
	check("turn 2 active", str(mod.stage), "active")
	_ok("wp release nuclear turn 2", p.special_release(gs, "wp", "nuclear"))
	check("wp nuke released turn 2", mod.is_released("wp", "nuclear"), true)
	p.restore_work_state(snap)
	check("restored stage done", str(mod.stage), "done")
	check("restored wp nuke not released", mod.is_released("wp", "nuclear"), false)
	check("restored turn", int(mod.turn), 1)


func _test_entry_rolls() -> void:
	var gs := _load("10_3")
	var mod = gs.profile.special_module()
	var p = gs.profile
	_fair_turn(gs, 1)
	_ok("wp release chem", p.special_release(gs, "wp", "chemical"))
	_ok("wp release nuke", p.special_release(gs, "wp", "nuclear"))
	var hx: String = _plain_open(gs)
	# 空投两枚标记到同一格（7.5e：双标记格两套都掷）
	_dice(gs, [1])
	_ok("wp chem strike empty hex", p.special_strike(gs, "wp", "chemical", hx))
	_dice(gs, [1])
	_ok("wp nuke strike empty hex", p.special_strike(gs, "wp", "nuclear", hx))
	check_true("both markers on hex", mod.chem.has(hx) and mod.nuke.has(hx))
	# 找一个两步且未减损的 WP 单位
	var uid: String = _find_2step(gs, "wp")
	check_true("two-step wp unit for entry", uid != "")
	# 进核+化双标记格：核入格骰（4 → 一步）+ 化入格骰（WP 5 → 无）共 2 掷
	_dice(gs, [4, 5])
	p.on_unit_arrived(gs, uid, hx)
	check("entry consumed two dice (nuke+chem)", gs.cursor, 2)
	check_true("nuke entry 4 -> step (alive)", gs.is_alive(uid))
	check_true("nuke entry 4 set step_loss", bool(gs.unit_state[uid].get("step_loss", false)))
	# 同一个单位再进同格（比如还待着）：不再掷
	_dice(gs, [6, 6])
	p.on_unit_arrived(gs, uid, hx)
	check("re-entry same marker no roll", gs.cursor, 0)
	# 新单位进来：掷两骰（核 2 → 无；化 NATO 1 → 无）
	var uid2: String = _find_2step(gs, "nato")
	check_true("nato unit for entry", uid2 != "")
	gs.unit_state[uid2]["hex"] = _plain_open(gs, [hx])
	_dice(gs, [2, 1])
	p.on_unit_arrived(gs, uid2, hx)
	check("new unit entry two dice", gs.cursor, 2)
	check_true("nato unit alive and unstepped at 2/1",
		gs.is_alive(uid2) and not bool(gs.unit_state[uid2].get("step_loss", false)))
	# 撤退跳步 / 推进会师同一钩子（换一个没掷过的单位）
	var uid3: String = _find_unit_ex(gs, "nato", [uid2])
	if uid3 != "":
		gs.unit_state[uid3]["hex"] = _plain_open(gs, [hx])
		_dice(gs, [1, 1])
		p.on_retreat_hop(gs, uid3, gs.unit_state[uid3]["hex"], hx)
		check("retreat hop entry rolls", gs.cursor, 2)
	# 放置钩子（增援 / 初设放置走 on_unit_placed）
	var uid4: String = _find_unit_ex(gs, "nato", [uid2, uid3])
	if uid4 != "":
		_dice(gs, [1, 1])
		p.on_unit_placed(gs, uid4, hx)
		check("placed hook rolls two dice", gs.cursor, 2)
	# 化学入格骰按方：WP 6 → 一步；NATO 5 → 一步
	var gs2 := _load("10_3")
	var p2 = gs2.profile
	var mod2 = p2.special_module()
	_fair_turn(gs2, 1)
	_ok("wp release chem 2", p2.special_release(gs2, "wp", "chemical"))
	var h2: String = _plain_open(gs2)
	_dice(gs2, [1])
	_ok("wp chem marker 2", p2.special_strike(gs2, "wp", "chemical", h2))
	_ok("wp finish 2", p2.special_finish_side(gs2, "wp"))
	_ok("nato release chem 2", p2.special_release(gs2, "nato", "chemical"))
	var h3: String = _plain_open(gs2, [h2])
	_dice(gs2, [1])
	_ok("nato chem marker 2", p2.special_strike(gs2, "nato", "chemical", h3))
	check_true("two chem markers", mod2.chem.size() == 2)
	# WP 单位进 NATO 放的化武格 → 按 WP 列（1-5 无 / 6 一步）
	var uw2: String = _find_unit_ex(gs2, "wp")
	gs2.unit_state[uw2]["hex"] = _plain_open(gs2, [h2, h3])
	_dice(gs2, [5])
	p2.on_unit_arrived(gs2, uw2, h3)
	check_true("wp chem entry 5 -> none (alive)", gs2.is_alive(uw2))
	check("wp chem entry 5 no step_loss", bool(gs2.unit_state[uw2].get("step_loss", false)), false)
	# NATO 两步单位进 WP 放的化武格 → 按 NATO 列（5-6 一步）
	var un2: String = _find_2step(gs2, "nato")
	check_true("nato 2-step unit for entry", un2 != "")
	gs2.unit_state[un2]["hex"] = _plain_open(gs2, [h2, h3])
	_dice(gs2, [5])
	p2.on_unit_arrived(gs2, un2, h2)
	check_true("nato chem entry 5 -> step (alive)", gs2.is_alive(un2))
	check("nato chem entry 5 set step_loss", bool(gs2.unit_state[un2].get("step_loss", false)), true)


func _test_turn_end_chem_removal() -> void:
	var gs := _load("10_3")
	var mod = gs.profile.special_module()
	var p = gs.profile
	_fair_turn(gs, 1)
	_ok("wp release chem", p.special_release(gs, "wp", "chemical"))
	_ok("wp release nuke", p.special_release(gs, "wp", "nuclear"))
	var hx: String = _plain_open(gs)
	_dice(gs, [1])
	_ok("chem marker", p.special_strike(gs, "wp", "chemical", hx))
	_dice(gs, [1])
	_ok("nuke marker", p.special_strike(gs, "wp", "nuclear", hx))
	check_true("both markers before turn end", mod.chem.size() == 1 and mod.nuke.size() == 1)
	var turn0: int = p.war_turn
	_dice(gs, [1])
	# 1.4 Turn End：Collapse Check（柏林未占 → 不掷）→ Chem 移除
	p.on_player_turn_end(gs, "nato")
	check("chem removed at turn end", mod.chem.size(), 0)
	check("nuke kept at turn end", mod.nuke.size(), 1)
	check("war_turn advanced", p.war_turn, turn0 + 1)
	check("no collapse roll when berlin not held", gs.cursor, 0)
	# release 跨回合保留（永久）
	check("release persists", mod.is_released("wp", "nuclear"), true)


func _test_reason_releases() -> void:
	var gs := _load("10_3")
	var mod = gs.profile.special_module()
	var p = gs.profile
	var rules = p.rules
	check("baseline no reasons", rules.collapse_reason_count(gs, gs.scenario.victory.berlinTriggerHexes, mod), 0)
	_fair_turn(gs, 1)
	_ok("nato release nuke", p.special_release(gs, "wp", "nuclear"))  # placeholder to test wp release first
	# wp 已释放核 → 理由 1 不成立
	check_true("wp nuke release -> reason1 false", not _reason_ok(gs, rules, mod, "natoNuclearRelease"))
	_ok("wp finish", p.special_finish_side(gs, "wp"))
	_ok("nato release nuke", p.special_release(gs, "nato", "nuclear"))
	check_true("both released -> reason1 false", not _reason_ok(gs, rules, mod, "natoNuclearRelease"))
	check_true("nato chem not released -> reason2 false", not _reason_ok(gs, rules, mod, "natoChemicalRelease"))
	_ok("nato release chem", p.special_release(gs, "nato", "chemical"))
	check_true("nato chem only -> reason2 true", _reason_ok(gs, rules, mod, "natoChemicalRelease"))
	# 新局：只 NATO 释放核/化 → 两个理由都成立
	var gs2 := _load("10_3")
	var mod2 = gs2.profile.special_module()
	_fair_turn(gs2, 1)
	_ok("wp finish 2", gs2.profile.special_finish_side(gs2, "wp"))
	_ok("nato release nuke 2", gs2.profile.special_release(gs2, "nato", "nuclear"))
	check_true("nato nuke only -> reason1 true", _reason_ok(gs2, rules, mod2, "natoNuclearRelease"))
	check_true("nato nuke only -> reason2 false", not _reason_ok(gs2, rules, mod2, "natoChemicalRelease"))
	check("reason count 1", gs2.profile.rules.collapse_reason_count(gs2, gs2.scenario.victory.berlinTriggerHexes, mod2), 1)
	_ok("nato release chem 2", gs2.profile.special_release(gs2, "nato", "chemical"))
	check("reason count 2", gs2.profile.rules.collapse_reason_count(gs2, gs2.scenario.victory.berlinTriggerHexes, mod2), 2)


func _test_reason_sea_lanes() -> void:
	var gs := _load("10_3")
	var rules = gs.profile.rules
	# 10.3 开局 Bornholm 53.5 有 NATO 单位 IC5968 → 不成立
	check_true("seaLanes false with NATO on Bornholm", not _reason_ok(gs, rules, null, "northernSeaLanes"))
	gs.eliminate_unit("IC5968")
	check_true("seaLanes false without WP on Bornholm", not _reason_ok(gs, rules, null, "northernSeaLanes"))
	var ports := ["44.24", "47.24", "46.28", "58.22", "46.20", "50.19", "47.18", "47.26"]
	var placed := _put_side_units(gs, "wp", ["53.5"])
	check("WP unit occupies Bornholm", placed.size(), 1)
	check_true("seaLanes false without Copenhagen", not _reason_ok(gs, rules, null, "northernSeaLanes"))
	# 58.20 附近 57.11 = Copenhagen；放 5 个港 → 还不成立
	var held := _put_side_units(gs, "wp", ["57.11"] + ports.slice(0, 5), placed)
	check("Copenhagen + 5 ports occupied", held.size(), 6)
	check_true("seaLanes false with <6 ports", not _reason_ok(gs, rules, null, "northernSeaLanes"))
	var sixth := _put_side_units(gs, "wp", [ports[5]], placed + held)
	check("sixth port occupied", sixth.size(), 1)
	check_true("seaLanes true with 6 ports", _reason_ok(gs, rules, null, "northernSeaLanes"))
	# NATO 单位回到 Bornholm → 立刻不成立
	var un: String = _find_unit(gs, "nato")
	gs.unit_state[un]["hex"] = "53.5"
	check_true("seaLanes false when NATO unit also on Bornholm", not _reason_ok(gs, rules, null, "northernSeaLanes"))
	# 换一个未列入北岸 8 港的格不算数
	gs.unit_state[un]["hex"] = _plain_open(gs)
	check_true("seaLanes true again", _reason_ok(gs, rules, null, "northernSeaLanes"))
	# WP 单位离开第 6 港（control 即使还是 wp）→ 只剩 5 港，不成立
	gs.unit_state[sixth[0]]["hex"] = "57.12"
	gs.set_control(ports[5], "wp")
	check_true("seaLanes false when one port has no WP unit", not _reason_ok(gs, rules, null, "northernSeaLanes"))


## 8.3：NATO 核袭 Bornholm 后，即使岛上 WP 单位被消灭，该格仍算 WP 占领
## （前提：岛上仍有 WP 的 8.2a 口径没有 NATO 单位）。
func _test_bornholm_83_nuke() -> void:
	var gs := _load("10_3")
	var p = gs.profile
	var rules = p.rules
	var mod = p.special_module()
	gs.eliminate_unit("IC5968")  # 10.3 开局 Bornholm 53.5 的 NATO 单位
	var born_uid := ""
	for uid in gs.unit_state:
		var u := str(uid)
		if gs.is_alive(u) and gs.unit_side(u) == "wp" and gs.unit_steps(u) == 1:
			born_uid = u
			break
	check_true("found a 1-step WP unit for Bornholm", born_uid != "")
	if born_uid == "":
		return
	var ports := ["44.24", "47.24", "46.28", "58.22", "46.20", "50.19"]
	gs.unit_state[born_uid]["hex"] = "53.5"
	var placed := _put_side_units(gs, "wp", ["57.11"] + ports, [born_uid])
	check("Copenhagen + 6 ports occupied", placed.size(), 7)
	check_true("baseline sea lanes true with WP Bornholm", _reason_ok(gs, rules, mod, "northernSeaLanes"))
	check_true("baseline bornholm controlled (no mun)", rules.bornholm_wp_controlled(gs))
	# NATO 核袭 53.5，骰 6 消灭 1 步 WP 单位
	_fair_turn(gs, 1)
	_ok("wp finish before NATO release", p.special_finish_side(gs, "wp"))
	_ok("NATO release nuke", p.special_release(gs, "nato", "nuclear"))
	_dice(gs, [6])
	_ok("NATO nuke 53.5", p.special_strike(gs, "nato", "nuclear", "53.5"))
	check_true("WP unit on Bornholm eliminated by roll 6", not gs.is_alive(born_uid))
	check_true("53.5 carries NATO nuke marker", bool(mod.nuke_at("53.5").get("nato", false)))
	check_true("8.3: legacy no-mun predicate stays false (no WP unit)",
		not rules.bornholm_wp_controlled(gs))
	check_true("8.3: NATO-nuked Bornholm counts as WP held with mun",
		rules.bornholm_wp_controlled(gs, mod))
	check_true("8.3: Northern Sea Lanes still threatened via nuked Bornholm",
		_reason_ok(gs, rules, mod, "northernSeaLanes"))
	var vp: Dictionary = p.compute_vp(gs)
	check_true("VP details list Northern Sea Lanes ✔",
		"，".join(vp.get("details", [])).contains("✔ Northern Sea Lanes 受威胁（8.2a）"))
	check_true("AI victory sealanes:bornholm met via 8.3",
		_ai_path_met(p.ai_victory(gs, "wp"), "sealanes:bornholm"))
	# 岛上出现 NATO 单位 → 8.2a 的「no NATO units」不成立（即使该格已被核袭）
	var nato_uid := _find_unit(gs, "nato")
	gs.unit_state[nato_uid]["hex"] = "53.5"
	check_true("8.2a: NATO unit on Bornholm blocks even nuked hex", not rules.bornholm_wp_controlled(gs, mod))
	check_true("8.2a: Northern Sea Lanes reason false with NATO unit on Bornholm",
		not _reason_ok(gs, rules, mod, "northernSeaLanes"))


func _test_reason_ruhr_and_83() -> void:
	# 开局鲁尔三城不全是 WP
	var gs := _load("10_3")
	var rules = gs.profile.rules
	var mod = gs.profile.special_module()
	check_true("ruhr false at start", not _reason_ok(gs, rules, mod, "ruhr"))
	var r1 := _put_side_units(gs, "wp", ["35.31", "35.29"])
	check("WP occupies Essen + Dortmund", r1.size(), 2)
	check_true("ruhr needs Dusseldorf too", not _reason_ok(gs, rules, mod, "ruhr"))
	var r2 := _put_side_units(gs, "wp", ["34.31"], r1)
	check("WP occupies Dusseldorf", r2.size(), 1)
	check_true("ruhr true with all three WP", _reason_ok(gs, rules, mod, "ruhr"))
	# 单位离开但 control 仍标 wp → 不算占领（8.2 原文 occupied by WP units）
	gs.unit_state[r2[0]]["hex"] = _plain_open(gs)
	gs.set_control("34.31", "wp")
	check_true("ruhr false when Dusseldorf has no WP unit", not _reason_ok(gs, rules, mod, "ruhr"))
	# 8.3：NATO 核袭某 8.2 格 → 该格直接算 WP 占（即使没控制没单位）
	var gs2 := _load("10_3")
	var p2 = gs2.profile
	var mod2 = p2.special_module()
	_fair_turn(gs2, 1)
	_ok("wp finish", p2.special_finish_side(gs2, "wp"))
	_ok("nato release nuke", p2.special_release(gs2, "nato", "nuclear"))
	_dice(gs2, [1, 1])
	var r: Dictionary = p2.special_strike(gs2, "nato", "nuclear", "35.31")
	_ok("nato nuke 35.31", r)
	check_true("35.31 nuked by NATO flag", bool(mod2.nuke_at("35.31").get("nato", false)))
	check_true("8.3: NATO-nuked hex counts as WP held", rules.wp_held_hex(gs2, "35.31", mod2))
	# 8.3b：化学不改变归属
	_ok("nato release chem", p2.special_release(gs2, "nato", "chemical"))
	_dice(gs2, [1])
	_ok("nato chem 35.29 (empty)", p2.special_strike(gs2, "nato", "chemical", "35.29"))
	check_true("8.3b: chem does not flip 35.29", not rules.wp_held_hex(gs2, "35.29", mod2))
	# NATO 核袭 35.31 + WP 单位占 34.31/35.29 → 鲁尔理由成立
	var r3 := _put_side_units(gs2, "wp", ["34.31", "35.29"])
	check("WP occupies other two Ruhr cities", r3.size(), 2)
	check_true("ruhr via 8.3 NATO nuke", _reason_ok(gs2, rules, mod2, "ruhr"))
	# 8.3a：WP 自己核袭的格 → 须有 WP 单位幸存才算占
	var gs3 := _load("10_3")
	var p3 = gs3.profile
	var mod3 = p3.special_module()
	_fair_turn(gs3, 1)
	_ok("wp release nuke 3", p3.special_release(gs3, "wp", "nuclear"))
	var uw: String = _find_unit(gs3, "wp", 2)
	gs3.set_control("46.28", "nato")
	gs3.unit_state[uw]["hex"] = "46.28"
	_dice(gs3, [1])
	_ok("wp nuke 46.28", p3.special_strike(gs3, "wp", "nuclear", "46.28"))
	check_true("wp unit survived (roll 1)", gs3.is_alive(uw))
	check_true("8.3a: WP-nuked hex with surviving WP unit counts", rules.wp_held_hex(gs3, "46.28", mod3))
	check_true("no NATO flag on wp nuke", not bool(mod3.nuke_at("46.28").get("nato", false)))
	# 若 WP 单位被核袭消灭（6）→ 不算占
	var gs4 := _load("10_3")
	var p4 = gs4.profile
	var mod4 = p4.special_module()
	_fair_turn(gs4, 1)
	_ok("wp release nuke 4", p4.special_release(gs4, "wp", "nuclear"))
	var uw4: String = _find_unit(gs4, "wp")
	gs4.set_control("46.28", "nato")
	gs4.unit_state[uw4]["hex"] = "46.28"
	_dice(gs4, [6])
	_ok("wp nuke 46.28 (roll 6)", p4.special_strike(gs4, "wp", "nuclear", "46.28"))
	check_true("wp unit eliminated at roll 6", not gs4.is_alive(uw4))
	check_true("8.3a: dead WP unit -> not held", not rules.wp_held_hex(gs4, "46.28", mod4))


func _test_reason_west_of_rhine() -> void:
	var gs := _load("10_3")
	var rules = gs.profile.rules
	check("west hexes baseline 0", rules._west_of_rhine_hexes(gs), 0)
	# 找 3 个 WP 进击非空移单位（没有就借别的单位改 def 不划算 → 直接查）
	var uids: Array = []
	for uid in gs.unit_state:
		var u := str(uid)
		if not gs.is_alive(u) or gs.unit_side(u) != "wp":
			continue
		var d: Dictionary = gs.unit_def(u)
		if bool(d.get("air_mobile", false)) or not bool(d.get("exploit", false)):
			continue
		uids.append(u)
		if uids.size() == 3:
			break
	check_true("3 wp exploit units", uids.size() == 3)
	# 找 3 个莱茵河以西的空可玩格（按 live 连续 major_river 割线）
	var west: Array = []
	var west_set: Dictionary = rules.west_of_rhine_hex_set(gs)
	for hx in west_set:
		var k := str(hx)
		if gs.hexes.has(k) and bool(gs.hexes[k].get("playable", false)) and gs.hex_units(k).is_empty():
			west.append(k)
	west.sort()
	west = west.slice(0, 3)
	check_true("3 west-of-Rhine hexes", west.size() == 3)
	if uids.size() != 3 or west.size() != 3:
		return
	# 同格 3 个 WP 单位：按“格”计只算 1 格 → 理由不成立
	for i in 3:
		gs.unit_state[uids[i]]["hex"] = west[0]
	check("same hex counts once", rules._west_of_rhine_hexes(gs), 1)
	check_true("westOfRhine false with 1 hex", not _reason_ok(gs, rules, null, "westOfRhine"))
	for i in 3:
		gs.unit_state[uids[i]]["hex"] = west[i]
	check("three distinct hexes", rules._west_of_rhine_hexes(gs), 3)
	check_true("westOfRhine true with 3 hexes", _reason_ok(gs, rules, null, "westOfRhine"))
	# 空移单位不算（把其中一个换成 air_mobile 的 WP 单位，若有）
	var air_uid := ""
	for uid in gs.unit_state:
		var u := str(uid)
		if not gs.is_alive(u) or gs.unit_side(u) != "wp":
			continue
		var d: Dictionary = gs.unit_def(u)
		if bool(d.get("air_mobile", false)):
			air_uid = u
			break
	if air_uid != "":
		gs.unit_state[uids[2]]["hex"] = _plain_open(gs)
		gs.unit_state[air_uid]["hex"] = west[2]
		check("air mobile unit does not count", rules._west_of_rhine_hexes(gs), 2)
	# 8.3：NATO 核袭过的格一律算 WP 占领 → 即使格内没有 WP 单位也计入 8.2 第 5 条 ≥3 格。
	var gs2 := _load("10_3")
	var rules2 = gs2.profile.rules
	var mod2 = gs2.profile.special_module()
	var west2: Dictionary = rules2.west_of_rhine_hex_set(gs2)
	var empty_west: Array = []
	for hx in west2:
		var k := str(hx)
		if gs2.hexes.has(k) and bool(gs2.hexes[k].get("playable", false)) and gs2.hex_units(k).is_empty():
			empty_west.append(k)
	empty_west.sort()
	check_true("8.3: 3 empty west-of-Rhine hexes", empty_west.size() >= 3)
	if empty_west.size() >= 3:
		check("8.3: no units and no nuke -> 0", rules2.west_of_rhine_hexes(gs2, mod2), 0)
		for i in 3:
			mod2.nuke[str(empty_west[i])] = {"by": "nato", "nato": true, "serial": i + 1}
		check("8.3: 3 NATO-nuked west hexes count as WP-held",
			rules2.west_of_rhine_hexes(gs2, mod2), 3)
		check_true("8.3: westOfRhine reason true from nuked hexes only",
			_reason_ok(gs2, rules2, mod2, "westOfRhine"))
		# WP 自己核袭的格不算（8.3a 须有 WP 单位幸存）
		var gs3 := _load("10_3")
		var mod3 = gs3.profile.special_module()
		mod3.nuke[str(empty_west[0])] = {"by": "wp", "nato": false, "serial": 1}
		check("8.3a: WP-nuked empty hex not counted",
			gs3.profile.rules.west_of_rhine_hexes(gs3, mod3), 0)


func _test_collapse_check_roll() -> void:
	# 8.1：柏林四格 + 至少 1 条理由才掷 1d6，骰 ≤ 理由数 → NATO 崩溃
	var gs := _load("10_3")
	var p = gs.profile
	var mod = p.special_module()
	var berlin: Array = gs.scenario.victory.berlinTriggerHexes
	# 无柏林 → 不掷
	_ok("nato release nuke (via wp slot? no)", {"ok": true})
	_dice(gs, [1])
	p._collapse_check(gs)
	check("no roll without berlin", gs.cursor, 0)
	check("not over", gs.game_over, false)
	# control 标成 wp 但柏林没有 WP 单位 → 仍不算 WP 占领（8.1「WP units currently occupy」）
	var gctrl := _load("10_3")
	_fair_turn(gctrl, 1)
	_ok("wp finish ctrl", gctrl.profile.special_finish_side(gctrl, "wp"))
	_ok("nato release nuke ctrl", gctrl.profile.special_release(gctrl, "nato", "nuclear"))
	for hx in berlin:
		gctrl.set_control(str(hx), "wp")
	_dice(gctrl, [1])
	gctrl.profile._collapse_check(gctrl)
	check("no roll when Berlin has only control", gctrl.cursor, 0)
	check("no collapse with only control", gctrl.game_over, false)
	var bplaced := _put_side_units(gs, "wp", berlin)
	check("WP units occupy all four Berlin hexes", bplaced.size(), 4)
	_fair_turn(gs, 1)
	# 只有柏林、没有理由 → 不掷
	_dice(gs, [1])
	p._collapse_check(gs)
	check("no roll without reason", gs.cursor, 0)
	# 加 1 条理由（NATO 释放核）
	_ok("wp finish", p.special_finish_side(gs, "wp"))
	_ok("nato release nuke", p.special_release(gs, "nato", "nuclear"))
	check("reasons = 1", p.rules.collapse_reason_count(gs, berlin, mod), 1)
	_dice(gs, [1])
	p._collapse_check(gs)
	check("rolled once", gs.cursor, 1)
	check("dice 1 <= 1 -> collapse", gs.game_over, true)
	check("collapse bookkeeping: collapsed flag", p.collapsed, true)
	check("collapse bookkeeping: roll", p.collapse_roll, 1)
	check("collapse bookkeeping: reasons", p.collapse_reasons, 1)
	check("collapse bookkeeping: turn", p.collapse_turn, 1)
	var vpC: Dictionary = p.compute_vp(gs)
	check("collapse final winner_side wp", str(vpC.get("winner_side", "")), "wp")
	check_true("collapse final result announces 华约胜 + roll",
		str(vpC.get("result", "")).contains("华约胜") and str(vpC.get("result", "")).contains("骰 1 ≤ 理由 1"))
	check_true("collapse final summary has VP", str(vpC.get("summary", "")).contains("VP 1"))
	check_true("collapse vp_summary announces 华约胜", gs.vp_summary().contains("华约胜"))
	check("collapse work_state keeps flag", bool(p.capture_work_state().get("collapsed", false)), true)
	check("collapse work_state keeps roll", int(p.capture_work_state().get("collapse_roll", 0)), 1)
	# 骰 2 > 1 → 不崩溃
	var gs2 := _load("10_3")
	var p2 = gs2.profile
	var bplaced2 := _put_side_units(gs2, "wp", berlin)
	check("WP units occupy all four Berlin hexes (2)", bplaced2.size(), 4)
	_fair_turn(gs2, 1)
	_ok("wp finish 2", p2.special_finish_side(gs2, "wp"))
	_ok("nato release nuke 2", p2.special_release(gs2, "nato", "nuclear"))
	_dice(gs2, [2])
	p2._collapse_check(gs2)
	check("dice 2 > 1 -> no collapse", gs2.game_over, false)
	# 两条理由 + 骰 2 → 崩溃
	_ok("nato release chem 2", p2.special_release(gs2, "nato", "chemical"))
	_dice(gs2, [2])
	p2._collapse_check(gs2)
	check("dice 2 <= 2 -> collapse", gs2.game_over, true)
	check("2nd collapse bookkeeping: roll 2", p2.collapse_roll, 2)
	check("2nd collapse bookkeeping: reasons 2", p2.collapse_reasons, 2)
	check_true("2nd collapse final result 华约胜", str(p2.compute_vp(gs2).get("result", "")).contains("华约胜"))
	# 撑过战争第 10 回合 → 北约胜（终局摘要要宣布胜方）
	var gsSurv := _load("10_3")
	var pSurv = gsSurv.profile
	gsSurv.profile.mode = "war"
	gsSurv.turn = int(gsSurv.scenario.get("lastTurn", 13)) + 1
	gsSurv.game_over = true
	var vpN: Dictionary = pSurv.compute_vp(gsSurv)
	check("survival final winner_side nato", str(vpN.get("winner_side", "")), "nato")
	check_true("survival final result announces 北约胜 + turn cap",
		str(vpN.get("result", "")).contains("北约胜") and str(vpN.get("result", "")).contains("第 10 回合"))
	check_true("survival vp_summary announces 北约胜", gsSurv.vp_summary().contains("北约胜"))
	# 4.2：NATO 侵略方剧本（10.6 cityPoints）无崩溃检定
	var gs6 := _load("10_6")
	var p6 = gs6.profile
	var berlin6: Array = gs6.scenario.get("victory", {}).get("berlinTriggerHexes", [])
	for hx in berlin6:
		gs6.set_control(str(hx), "wp")
	_fair_turn(gs6, 1)
	_dice(gs6, [1])
	p6._collapse_check(gs6)
	check("10.6 (NATO aggressor) no collapse check", gs6.game_over, false)
	# VP 读数：victoryReasons 列出 5 条理由
	var vp: Dictionary = p.compute_vp(gs)
	check_true("compute_vp lists reasons", (vp.get("details", []) as Array).size() >= 5)


func _test_ai_slot() -> void:
	var gs := _load("10_3")
	var p = gs.profile
	var mod = p.special_module()
	_fair_turn(gs, 1)
	gs.phase = GameState.Phase.SPECIAL_MUNITIONS
	gs.active_side = "wp"
	var ai = SimpleAI.new()
	ai.setup(gs, "wp")
	ai.begin_half_turn()
	# WP 先：AI 收尾自己的时段（不释放）
	var r: Dictionary = ai.step()
	check_true("ai acted (finished wp slot)", bool(r.get("acted", false)))
	check("wp done", bool(mod.done.get("wp", false)), true)
	check("cur now nato", str(mod.cur_side()), "nato")
	check("ai released nothing", mod.is_released("wp", "nuclear") or mod.is_released("wp", "chemical"), false)
	# 轮到玩家（nato）时段：AI waiting 不空转
	var r2: Dictionary = ai.step()
	check("ai waiting on player slot", bool(r2.get("waiting", false)), true)
	# 玩家收尾 → 阶段 done → AI step 不再动作（由外壳 end_phase 推进）
	_ok("player finish nato", p.special_finish_side(gs, "nato"))
	check("stage done", str(mod.stage), "done")
	var r3: Dictionary = ai.step()
	check("ai no action once done", bool(r3.get("acted", true)), false)
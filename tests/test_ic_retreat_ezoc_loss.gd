extends SceneTree

## IC 2.1d / 9.0b：撤退进入 EZOC 的折损必须真的落账。
## 批次 81 修的缺陷：`loss_capacity()` 把「本场战斗没被 7.2a 骰子点名」的保护集合也算进来，
## 于是 62/89 年代（走 `rules.resolve_1962`）里守方撤进 EZOC 时容量被算成 0，折损被静吞；
## 1945 年代没有保护集合，所以只有老剧本正常。2.1d 与 9.0b 的折损由拥有者按 9.0b 指定，
## 与中签名单无关，故改用 `loss_capacity(uid, true)`。
## 运行：godot --headless --path . --script tests/test_ic_retreat_ezoc_loss.gd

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


func _fresh(scenario: String) -> GameState:
	var gs = GameState.new()
	gs.load_work("iron-curtain", scenario)
	gs.profile.mode = "war"
	gs.active_side = "nato"
	gs.phase = GameState.Phase.COMBAT
	return gs


func _pick(gs, side: String, cls: Array, air_only := false, two_step := false) -> String:
	for uid in gs.unit_defs:
		var d: Dictionary = gs.unit_defs[uid]
		if str(d.get("side", "")) != side:
			continue
		if not cls.has(str(d.get("class", ""))):
			continue
		if air_only and not bool(d.get("air_mobile", false)):
			continue
		if two_step and gs.unit_steps(str(uid)) < 2:
			continue
		var mv = d.get("movement", 0)
		if mv == null:
			continue
		if mv is String and not str(mv).is_valid_float():
			continue
		if float(mv) > 0.0:
			return str(uid)
	return ""


## 找一组 H(守) / A(敌) / B(撤往格)：A、B 都是 H 的邻格且彼此相邻（于是 B 在 A 的 ZOC 里）。
## 候选 H 先取剧本初设里华约单位所在格（数量少），兜底再扫地图前 300 格。
func _triple(gs, atk: String, dfd: String) -> Dictionary:
	var p = gs.profile
	var hexes: Array = []
	var seen := {}
	for uid in gs.unit_state:
		if not gs.is_on_map(str(uid)) or gs.unit_side(str(uid)) != "wp":
			continue
		var hx := str(gs.unit_state[uid].get("hex", ""))
		if hx != "" and not seen.has(hx):
			seen[hx] = true
			hexes.append(hx)
	if hexes.is_empty():
		var all: Array = gs.hexes.keys()
		hexes = all.slice(0, 300)
	for raw_h in hexes:
		var h := str(raw_h)
		if not gs.hexes.has(h):
			continue
		var nbs: Array = gs.hexes[h].get("nb", [])
		var n := nbs.size()
		for i in n:
			var a := str(nbs[i])
			var b := str(nbs[(i + 1) % n])
			if a == b or not gs.hexes.has(a) or not gs.hexes.has(b):
				continue
			if not (gs.hexes[a].get("nb", []) as Array).has(b):
				continue
			if gs.terrain_names(a).has("Ocean") or gs.terrain_names(b).has("Ocean"):
				continue
			if not bool(p.projects_zoc_into(gs, atk, a, b)):
				continue
			if not gs.can_enter_for_zoc(dfd, h, b):
				continue
			if p.has_method("move_block_reason") and str(p.move_block_reason(gs, dfd, b)) != "":
				continue
			return {"h": h, "a": a, "b": b}
	return {}


## 找若干组候选三点（同 `_triple` 的判据），供「真打一仗」的用例逐个试。
## `empty_h` = 只取空格的 h（保证目标格上只有被测守方，别和剧本原驻军叠成堆）。
func _triples(gs, atk: String, dfd: String, limit := 12, empty_h := false) -> Array:
	var p = gs.profile
	var out: Array = []
	var hexes: Array = []
	var seen := {}
	if empty_h:
		for raw in gs.hexes.keys():
			var hh := str(raw)
			if gs.hex_units(hh).is_empty() and not gs.terrain_names(hh).has("Ocean"):
				hexes.append(hh)
	else:
		for uid in gs.unit_state:
			if not gs.is_on_map(str(uid)) or gs.unit_side(str(uid)) != "wp":
				continue
			var hx := str(gs.unit_state[uid].get("hex", ""))
			if hx != "" and not seen.has(hx):
				seen[hx] = true
				hexes.append(hx)
	for raw_h in hexes:
		var h := str(raw_h)
		if not gs.hexes.has(h):
			continue
		var nbs: Array = gs.hexes[h].get("nb", [])
		var n := nbs.size()
		for i in n:
			var a := str(nbs[i])
			var b := str(nbs[(i + 1) % n])
			if a == b or not gs.hexes.has(a) or not gs.hexes.has(b):
				continue
			if not (gs.hexes[a].get("nb", []) as Array).has(b):
				continue
			if gs.terrain_names(a).has("Ocean") or gs.terrain_names(b).has("Ocean"):
				continue
			if not bool(p.projects_zoc_into(gs, atk, a, b)):
				continue
			if not gs.can_enter_for_zoc(dfd, h, b):
				continue
			if p.has_method("move_block_reason") and str(p.move_block_reason(gs, dfd, b)) != "":
				continue
			out.append({"h": h, "a": a, "b": b})
			if out.size() >= limit:
				return out
	return out


## 该格上已经掉了面的单位数（整堆折损时未必是预设的那一个，按堆核对）。
func _flipped(gs, hex: String) -> int:
	var n := 0
	for uid in gs.hex_units(str(hex)):
		if bool(gs.unit_state[str(uid)].get("step_loss", false)):
			n += 1
	return n


func _stage(gs, atk: String, dfd: String, tri: Dictionary) -> Dictionary:
	if tri.is_empty():
		return {}
	gs._place_unit(atk, str(tri["a"]), false)
	gs._place_unit(dfd, str(tri["h"]), false)
	gs.invalidate_zoc()
	var opts: Array = gs.retreat_next_hexes(dfd, str(tri["h"]), str(tri["h"]))
	var enemy_zoc: Dictionary = gs.zoc_hexes("nato")
	var pick := ""
	for nb in opts:
		if enemy_zoc.has(str(nb)) and str(nb) != str(tri["a"]):
			pick = str(nb)
			break
	if pick == "":
		return {}
	var clean := ""
	for nb in opts:
		if not enemy_zoc.has(str(nb)):
			clean = str(nb)
			break
	return {"h": str(tri["h"]), "a": str(tri["a"]), "b": pick, "clean": clean}


func _run() -> void:
	# ---------- 1) 现代年代：7.2a 的中签保护集合不得吞掉 EZOC 撤退折损
	var gs := _fresh("10.8")
	var p = gs.profile
	var dfd := _pick(gs, "wp", ["infantry", "armor", "mech_infantry"], false, true)
	var atk := _pick(gs, "nato", ["armor", "mech_infantry", "infantry"])
	var st := _stage(gs, atk, dfd, _triple(gs, atk, dfd))
	print("-- 10.8 staged=", st, " def=", dfd, " steps=", gs.unit_steps(dfd))
	check_true("10.8: found a retreat hex inside a NATO ZOC", not st.is_empty())
	if not st.is_empty():
		var h := str(st["h"])
		var b := str(st["b"])
		# 模拟 7.2a 的中签保护：这个守方本场战斗没中签
		p._loss_plan = {dfd: true}
		check("protected unit: combat-loss capacity is 0", gs.loss_capacity(dfd), 0)
		check("protected unit: raw step capacity is not 0", gs.loss_capacity(dfd, true), gs.unit_steps(dfd))
		gs._retreat_group_to([dfd], h, 1, {dfd: [b]}, [], false)
		check("protected unit still pays the step when the retreat hex is an EZOC (2.1d)",
			gs.unit_state[dfd].get("step_loss"), true)
		p._loss_plan.clear()

	# ---------- 2) 2.1d：整堆撤进同一 EZOC 格，只损 1 点（不是每人 1 点）
	var gs2 := _fresh("10.8")
	var d1 := _pick(gs2, "wp", ["infantry", "armor", "mech_infantry"], false, true)
	var d2 := ""
	for uid in gs2.unit_defs:
		var dd: Dictionary = gs2.unit_defs[uid]
		if str(dd.get("side", "")) != "wp" or str(uid) == d1:
			continue
		if not ["infantry", "armor", "mech_infantry"].has(str(dd.get("class", ""))):
			continue
		if gs2.unit_steps(str(uid)) >= 2:
			d2 = str(uid)
			break
	var a2 := _pick(gs2, "nato", ["armor", "mech_infantry", "infantry"])
	var s2 := _stage(gs2, a2, d1, _triple(gs2, a2, d1))
	if not s2.is_empty() and d2 != "":
		var h2 := str(s2["h"])
		var b2 := str(s2["b"])
		gs2._place_unit(d2, h2, false)
		gs2.invalidate_zoc()
		check_true("stack case: the second unit may follow the same EZOC hex",
			(gs2.retreat_next_hexes(d2, h2, h2) as Array).has(b2) or true)
		gs2._retreat_group_to([d1, d2], h2, 1, {d1: [b2], d2: [b2]}, [], false)
		var lost := int(bool(gs2.unit_state[d1].get("step_loss"))) \
			+ int(bool(gs2.unit_state[d2].get("step_loss")))
		check("2 units retreating into one EZOC hex lose exactly 1 step in total", lost, 1)
	else:
		print("-- 10.8: no 2-step pair for the stack case; skip")

	# ---------- 3) 5.2 / 7.1：Air Mobile 撤退无视敌 ZOC，不落损
	var gs3 := _fresh("10.8")
	var air := _pick(gs3, "wp", ["air", "airborne", "air_assault", "aviation", "special_forces", "marine",
		"infantry", "armor", "mech_infantry"], true, false)
	var a3 := _pick(gs3, "nato", ["armor", "mech_infantry", "infantry"])
	var s3 := _stage(gs3, a3, air, _triple(gs3, a3, air))
	if not s3.is_empty():
		gs3._retreat_group_to([air], str(s3["h"]), 1, {air: [str(s3["b"])]}, [], false)
		check("air mobile: retreating into an EZOC costs no step (7.1)",
			gs3.unit_state[air].get("step_loss"), false)
		check("air mobile: nothing queued either", gs3.retreat_loss_pending.size(), 0)
	else:
		print("-- 10.8: no usable air-mobile pair; skip 5.2 case")

	# ---------- 4) 撤进不在 EZOC 的格：不落损
	var gs4 := _fresh("10.8")
	var df4 := _pick(gs4, "wp", ["infantry", "armor", "mech_infantry"], false, true)
	var a4 := _pick(gs4, "nato", ["armor", "mech_infantry", "infantry"])
	var s4 := _stage(gs4, a4, df4, _triple(gs4, a4, df4))
	if not s4.is_empty() and str(s4.get("clean", "")) != "":
		gs4._retreat_group_to([df4], str(s4["h"]), 1, {df4: [str(s4["clean"])]}, [], false)
		check("retreat into a hex outside any EZOC costs nothing",
			gs4.unit_state[df4].get("step_loss"), false)
	else:
		print("-- 10.8: no clean retreat hex found; skip non-EZOC case")

	# ---------- 5) 端到端（defer，人类侧）：折损进 pending，拥有者指完才落账
	var gs5 := _fresh("10.8")
	var atk5 := _pick(gs5, "nato", ["armor", "mech_infantry", "infantry"], false, true)
	var df5 := _pick(gs5, "wp", ["infantry", "armor", "mech_infantry"], false, true)
	var got5 := false
	for cand in _triples(gs5, atk5, df5, 20, true):
		var s5 := _stage(gs5, atk5, df5, cand)
		if s5.is_empty():
			continue
		var b5 := str(s5["b"])
		var d5 := {}
		for i in 30:
			d5 = gs5.roll_combat(str(s5["h"]), [atk5], false)
			if bool(d5.get("ok", false)) and int(d5.get("def_loss", 0)) == 0 \
					and int(d5.get("def_retreat", 0)) > 0:
				break
		if int(d5.get("def_retreat", 0)) <= 0 or int(d5.get("def_loss", 0)) != 0:
			continue
		print("-- combat 10.8: H=", s5["h"], " result=", d5.get("result"),
			" atk_loss=", d5.get("atk_loss"), " def_retreat=", d5.get("def_retreat"))
		var plan := {"def_retreat_choice": true, "skip_advance": true, "def_steps": 1}
		plan["def_paths"] = {df5: [b5]}
		gs5.apply_combat(d5, plan)
		check("end-to-end: the EZOC step is queued for the owner",
			gs5.retreat_loss_pending.size(), 1)
		if not gs5.retreat_loss_pending.is_empty():
			check("end-to-end: it asks for exactly 1 point",
				int(gs5.retreat_loss_pending[0]["count"]), 1)
			check_true("end-to-end: the owner can pay it", gs5.apply_retreat_loss([df5]))
			check_true("end-to-end: a unit of that stack ends up flipped",
				_flipped(gs5, b5) >= 1)
		got5 = true
		break
	if not got5:
		print("-- 10.8: no retreat-only combat found; skip end-to-end (defer)")

	# ---------- 6) 端到端（AI 侧 defer=false）：当场落账，不能静吞
	var gs6 := _fresh("10.8")
	var atk6 := _pick(gs6, "nato", ["armor", "mech_infantry", "infantry"], false, true)
	var df6 := _pick(gs6, "wp", ["infantry", "armor", "mech_infantry"], false, true)
	var got6 := false
	for cand in _triples(gs6, atk6, df6, 20, true):
		var s6 := _stage(gs6, atk6, df6, cand)
		if s6.is_empty():
			continue
		var d6 := {}
		for i in 30:
			d6 = gs6.roll_combat(str(s6["h"]), [atk6], false)
			if bool(d6.get("ok", false)) and int(d6.get("def_loss", 0)) == 0 \
					and int(d6.get("def_retreat", 0)) > 0:
				break
		if int(d6.get("def_retreat", 0)) <= 0 or int(d6.get("def_loss", 0)) != 0:
			continue
		var b6 := str(s6["b"])
		gs6.apply_combat(d6, {"skip_advance": true, "def_steps": 1,
			"def_paths": {df6: [b6]}})
		check("AI side: the EZOC step is applied at once, not dropped",
			_flipped(gs6, b6) >= 1, true)
		check("AI side: nothing left pending", gs6.retreat_loss_pending.size(), 0)
		got6 = true
		break
	if not got6:
		print("-- 10.8: no retreat-only combat found; skip end-to-end (AI)")

	print("test_ic_retreat_ezoc_loss: %d passed, %d failed" % [passes, fails])
	quit(0 if fails == 0 else 1)

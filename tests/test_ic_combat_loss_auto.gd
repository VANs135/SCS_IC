extends SceneTree

## IC 7.2a：1962 三骰程序的战损由骰子点名，不摆“指派损失”窗；1945（通规 8.0）仍要选，
## 且攻方多堆时要圈出当前能承担这一步损失的攻击堆。
##   A. 1962：被点名单位直接吃损，未点名单位不动，指派窗不开。
##   B. 1945：开指派窗，盘面高亮只落在印刷攻击力最高的那几枚所在格。
##   C. 联机口径：裁判下发的 forced 名单走同一条自动落账出口。
##   D. 联机裁判校验：forced 名单按数组原序（未必战力降序）提交也必须被接受；
##      同一份载荷在无 forced 的年代（通规 8.0）仍按“最强先吃”被拒。
##   E. AI / 非本席侧代打：1962 按点名落账（哪怕点名者不是战力最高者）；
##      1945 仍按 8.0a 最强先吃 —— 两个年代行为必须分开。
## 运行：godot --headless --path . --script tests/test_ic_combat_loss_auto.gd

const Flow = preload("res://scripts/core/decision_flow.gd")

var fails := 0
var passes := 0
var app = null


func check(label: String, got, want) -> void:
	if str(got) == str(want):
		passes += 1
		print("PASS  ", label)
	else:
		fails += 1
		print("FAIL  ", label, "  got=", str(got), " want=", str(want))


func check_true(label: String, cond: bool) -> void:
	check(label, cond, true)


func _init() -> void:
	call_deferred("_run")


func _side_units(side: String) -> Array:
	var out: Array = []
	for uid in app.state.unit_state.keys():
		var id := str(uid)
		if app.state.is_alive(id) and app.state.unit_side(id) == side:
			out.append(id)
	return out


func _any_hex() -> String:
	for hx in app.state.hexes.keys():
		return str(hx)
	return ""


func _run() -> void:
	app = load("res://main.tscn").instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	check("shell loaded", app.state != null, true)
	if app.state == null:
		print("IC COMBAT LOSS AUTO fails=%d" % fails)
		quit(1)
		return
	# 战损保护名单是战斗作用域的；测试里先清空，避免继承上一场。
	app.state.profile._loss_plan.clear()

	var nato: Array = _side_units("nato")
	var wp: Array = _side_units("wp")
	check_true("nato units exist", nato.size() >= 2)
	check_true("wp units exist", wp.size() >= 2)
	if nato.size() < 2 or wp.size() < 2:
		print("IC COMBAT LOSS AUTO fails=%d" % fails)
		quit(1)
		return

	# ---------------------------------------------------------------- A. 1962 自动落账
	var d_hx := str(app.state.unit_state[nato[0]]["hex"])
	app.state.unit_state[nato[0]]["hex"] = d_hx
	app.state.unit_state[nato[1]]["hex"] = d_hx
	var kept := str(nato[0])
	var hit := str(nato[1])
	var d1962 := {
		"ok": true, "target": d_hx, "overrun": false,
		"attacker_ids": [], "defender_ids": [kept, hit],
		"atk_loss": 0, "atk_retreat": 0, "def_loss": 1, "def_retreat": 0,
		"result": "A0D1",
		"ic_protect": {kept: true},
	}
	app._reset_choice_context()
	app._cd = d1962
	app._cside = "nato"
	app._cprefix = "def"
	app._csides = ["nato"]
	app._csidx = 0
	app._open_loss()
	check_true("1962 点名减损已落账", bool(d1962.get("def_losses_applied", false)))
	check("1962 未点名单位未被吃", app.state.is_alive(kept) \
		and not bool(app.state.unit_state[kept].get("step_loss", false)), true)
	check("1962 点名单位已吃损", (not app.state.is_alive(hit)) \
		or bool(app.state.unit_state[hit].get("step_loss", false)), true)
	check("1962 不开指派窗", app.choice_card.visible, false)
	check_true("1962 窗阶段不是收损", str(app._cstage) != "loss")

	# ---------------------------------------------------------------- B. 1945 指派 + 攻击堆高亮
	app.state.profile._loss_plan.clear()
	var a1 := str(wp[0])
	var a2 := str(wp[1])
	var hx1 := str(app.state.unit_state[a1]["hex"])
	var hx2 := _any_hex()
	if hx2 == hx1:
		hx2 = str(app.state.hexes.keys()[-1])
	app.state.unit_state[a1]["hex"] = hx1
	app.state.unit_state[a2]["hex"] = hx2
	var best_atk := maxi(int(app.state.printed_attack(a1)), int(app.state.printed_attack(a2)))
	var want_hl: Array = []
	for uid in [a1, a2]:
		if int(app.state.printed_attack(uid)) == best_atk:
			var h := str(app.state.unit_state[uid]["hex"])
			if not want_hl.has(h):
				want_hl.append(h)
	var d1945 := {
		"ok": true, "target": d_hx, "overrun": false,
		"attacker_ids": [a1, a2], "defender_ids": [],
		"atk_loss": 1, "atk_retreat": 0, "def_loss": 0, "def_retreat": 0,
		"result": "A1",
	}
	app._reset_choice_context()
	app._cd = d1945
	app._cside = "wp"
	app._cprefix = "atk"
	app._csides = ["wp"]
	app._csidx = 1
	app._open_loss()
	check("1945 仍开指派窗", app.choice_card.visible, true)
	check_true("1945 窗标题是攻方损失", str(app.choice_title.text).contains("攻方"))
	check("1945 高亮受损攻击堆", app.board.choice_hexes, want_hl)
	check_true("1945 未落账（等玩家点）", not bool(d1945.get("atk_losses_applied", false)))

	# ---------------------------------------------------------------- C. 联机 forced 名单同口径
	app.state.profile._loss_plan.clear()
	var c_kept := str(nato[0])
	var c_hit := str(nato[1])
	app.state.unit_state[c_kept]["hex"] = d_hx
	app.state.unit_state[c_hit]["hex"] = d_hx
	if not app.state.is_alive(c_hit):
		c_hit = str(nato[2]) if nato.size() > 2 else c_hit
	app.state.unit_state[c_hit]["hex"] = d_hx
	var d_net := {
		"kind": "combat_loss", "owner": "nato", "stage": "def",
		"options": {
			"units": [{"uid": c_kept}, {"uid": c_hit}],
			"loss": 1, "retreat": 0, "target": d_hx,
			"forced": [c_hit],
		},
	}
	app._prepare_net_choice(d_net)
	app._open_loss()
	check_true("联机 forced 已落账", bool(app._cd.get("def_losses_applied", false)))
	check("联机 forced 只吃点名单位", (not app.state.is_alive(c_hit)) \
		or bool(app.state.unit_state[c_hit].get("step_loss", false)), true)
	check("联机 forced 保护另一枚", app.state.is_alive(c_kept) \
		and not bool(app.state.unit_state[c_kept].get("step_loss", false)), true)

	# ---------------------------------------------------------------- D. 裁判校验：forced 原序也接受
	app.state.profile._loss_plan.clear()
	var dpair := _pair_by_defense([])
	check_true("找到防御不同的两枚守军", dpair.size() == 2)
	if dpair.size() == 2:
		var lo := str(dpair[0])
		var hi := str(dpair[1])
		var hx3 := str(app.state.unit_state[lo]["hex"])
		app.state.unit_state[hi]["hex"] = hx3
		var d62 := {
			"ok": true, "target": hx3, "overrun": false,
			"attacker_ids": [], "defender_ids": [lo, hi],
			"atk_loss": 0, "atk_retreat": 0, "def_loss": 2, "def_retreat": 0,
			"result": "D2", "ic_protect": {"__none__": true},
		}
		var dec62: Dictionary = Flow._loss_decision(app.state, d62, "def")
		var forced62: Array = (dec62.get("options", {}) as Dictionary).get("forced", [])
		check("1962 forced 原序", forced62, [lo, hi])
		check("1962 首点合法者只有高防御那枚",
			app.state.loss_candidates([lo, hi], "defense", {}), [hi])
		var combat62 := {"d": d62, "plan": {}}
		var r_ok: Dictionary = Flow.apply_answer(app.state, combat62, dec62,
			{"units": [lo, hi], "steps": 0})
		check("裁判接受 forced 原序（不再套 8.0a）", bool(r_ok.get("ok", false)), true)
		check("落账后两枚各损一步", _took_loss(lo) and _took_loss(hi), true)

		# 同一份载荷在无 forced 的年代（通规 8.0）仍必须按“最强先吃”被拒。
		# 上一段已经把那两枚打掉一步，这里换一对没用过的算子。
		var dpair2 := _pair_by_defense([lo, hi])
		check_true("另找到一对可用守军", dpair2.size() == 2)
		if dpair2.size() == 2:
			var lo2 := str(dpair2[0])
			var hi2 := str(dpair2[1])
			var hx4 := str(app.state.unit_state[lo2]["hex"])
			app.state.unit_state[hi2]["hex"] = hx4
			var d45b := {
				"ok": true, "target": hx4, "overrun": false,
				"attacker_ids": [], "defender_ids": [lo2, hi2],
				"atk_loss": 0, "atk_retreat": 0, "def_loss": 2, "def_retreat": 0,
				"result": "D2",
			}
			var dec45b: Dictionary = Flow._loss_decision(app.state, d45b, "def")
			check("1945 forced 为空", (dec45b.get("options", {}) as Dictionary).get("forced", []), [])
			var combat45b := {"d": d45b, "plan": {}}
			var r_bad: Dictionary = Flow.apply_answer(app.state, combat45b, dec45b,
				{"units": [lo2, hi2], "steps": 0})
			check("1945 原序仍被 8.0a 拒绝", bool(r_bad.get("ok", true)), false)
			var r_good: Dictionary = Flow.apply_answer(app.state, combat45b, dec45b,
				{"units": [hi2, lo2], "steps": 0})
			check("1945 按最强先吃才通过", bool(r_good.get("ok", false)), true)
			check("1945 落账后两枚各损一步", _took_loss(lo2) and _took_loss(hi2), true)

	# ------------------------------------------- E. AI / 非本席代打：两个年代分开
	# 用 local_side 标出本席（联机与单机都按它判“这一侧是否需要玩家自己点”），
	# 不设 ai_side，避免顺手把 AI 走子跑起来。
	app.local_side = "wp"
	app.state.profile._loss_plan.clear()
	var epair := _pair_by_defense([])
	check_true("找到 E 段的一对守军", epair.size() == 2)
	if epair.size() == 2:
		var e_lo := str(epair[0])
		var e_hi := str(epair[1])
		var hx5 := str(app.state.unit_state[e_lo]["hex"])
		app.state.unit_state[e_hi]["hex"] = hx5
		var d_e62 := {
			"ok": true, "target": hx5, "overrun": false,
			"attacker_ids": [], "defender_ids": [e_lo, e_hi],
			"atk_loss": 0, "atk_retreat": 0, "def_loss": 1, "def_retreat": 0,
			"result": "D1", "ic_protect": {e_hi: true},
		}
		app._reset_choice_context()
		app._cd = d_e62
		app._cside = "nato"
		app._cprefix = "def"
		app._csides = ["nato"]
		app._csidx = 0
		check("E 段确认代打侧（PVE 对手）", app._is_human_side("nato"), false)
		app._begin_choice_side()
		check("1962 代打：点名者吃损", _took_loss(e_lo), true)
		check("1962 代打：非点名的高防御者不动",
			app.state.is_alive(e_hi) and not bool(app.state.unit_state[e_hi].get("step_loss", false)), true)
		check_true("1962 代打：已落账记号", bool(d_e62.get("def_losses_applied", false)))

		# 1945 相同局面（无 ic_protect → 无点名名单）：仍按 8.0a 由最强守军先吃。
		var fpair := _pair_by_defense([])
		check_true("找到 F 段的一对守军", fpair.size() == 2)
		if fpair.size() == 2:
			var f_lo := str(fpair[0])
			var f_hi := str(fpair[1])
			var hx6 := str(app.state.unit_state[f_lo]["hex"])
			app.state.unit_state[f_hi]["hex"] = hx6
			var d_e45 := {
				"ok": true, "target": hx6, "overrun": false,
				"attacker_ids": [], "defender_ids": [f_lo, f_hi],
				"atk_loss": 0, "atk_retreat": 0, "def_loss": 1, "def_retreat": 0,
				"result": "D1",
			}
			app._reset_choice_context()
			app._cd = d_e45
			app._cside = "nato"
			app._cprefix = "def"
			app._csides = ["nato"]
			app._csidx = 0
			app._begin_choice_side()
			check("1945 代打：8.0a 最强守军先吃", _took_loss(f_hi), true)
			check("1945 代打：弱防御者不动",
				app.state.is_alive(f_lo) and not bool(app.state.unit_state[f_lo].get("step_loss", false)), true)

	print("IC COMBAT LOSS AUTO  passes=%d  fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)


## 取两枚同一方、印刷防御不同的活算子；返回 [低防御, 高防御]。
## 只取完好（未吃过步损）且可减损的，避免复用前一段已经打残的算子。
func _pair_by_defense(skip: Array) -> Array:
	var by_side := {}
	for uid in app.state.unit_state.keys():
		var id := str(uid)
		if skip.has(id):
			continue
		if not app.state.is_alive(id) or int(app.state.loss_capacity(id)) <= 0:
			continue
		if bool(app.state.unit_state[id].get("step_loss", false)):
			continue
		var side: String = str(app.state.unit_side(id))
		if not by_side.has(side):
			by_side[side] = []
		(by_side[side] as Array).append(id)
	for side in by_side:
		var ids: Array = by_side[side]
		for a in ids:
			for b in ids:
				if a == b:
					continue
				if int(app.state.printed_defense(a)) < int(app.state.printed_defense(b)):
					return [str(a), str(b)]
	return []


func _took_loss(uid: String) -> bool:
	return (not app.state.is_alive(uid)) \
		or bool(app.state.unit_state[uid].get("step_loss", false))


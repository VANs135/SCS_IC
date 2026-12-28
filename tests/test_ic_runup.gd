extends SceneTree

## Iron Curtain Run Up (6.0–6.3 / 4.3e / R3) acceptance: run-up params from the
## scenario data, double MA, stack-by-stack movement + continuation die, no ZOC,
## assembly of reduced units (6.2a), the Iron Curtain border block (6.0c), and the
## transition to the shooting war (6.2b / 6.3).
## 运行：godot --headless --path . --script tests/test_ic_runup.gd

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


func _load(sid: String, dice: Array = []) -> DiceState:
	var gs := DiceState.new()
	gs.dice = dice.duplicate()
	var good: bool = gs.load_work(WORK_ID, sid)
	check_true("load " + sid, good)
	return gs


## 进入当前方的移动阶段（Run-Up 里 phase_order 是增援→移动）。
func _into_movement(gs: GameState) -> void:
	gs.phase = GameState.Phase.MOVEMENT
	gs.begin_phase()


func _first_own_hex(gs: GameState, side: String) -> String:
	for raw in gs.unit_state:
		var uid := str(raw)
		if gs.unit_side(uid) != side or not gs.is_alive(uid):
			continue
		var hx := str(gs.unit_state[uid].get("hex", ""))
		if hx != "" and gs.movement_block_reason(uid) == "":
			return hx
	return ""


func _own_ids_at(gs: GameState, hx: String, side: String) -> Array:
	var out: Array = []
	for raw in gs.hex_units(hx):
		var uid := str(raw)
		if gs.unit_side(uid) == side and gs.is_alive(uid):
			out.append(uid)
	return out


## 找一个能真的落到别的格的单位 + 落点。
func _movable(gs: GameState, side: String) -> Array:
	for raw in gs.unit_state:
		var uid := str(raw)
		if gs.unit_side(uid) != side or not gs.is_alive(uid):
			continue
		if gs.movement_block_reason(uid) != "":
			continue
		var start := str(gs.unit_state[uid].get("hex", ""))
		if start == "":
			continue
		var field: Dictionary = gs.walk_field(uid)
		var reach: Dictionary = field.get("dist", {})
		var best := ""
		for h in reach:
			var hx := str(h)
			if hx != start and gs.hexes.has(hx):
				best = hx
				break
		if best != "":
			return [uid, start, best]
	return []


func _side_uid(gs: GameState, side: String) -> String:
	for raw in gs.unit_state:
		var uid := str(raw)
		if gs.unit_side(uid) == side and gs.is_alive(uid):
			return uid
	return ""


## 找一条带该格边 token 的相邻格边 [a, b]（a 字面序在前；只认双向边 token 一致的边）。
func _edge_pair_with(gs: GameState, token: String) -> Array:
	for raw in gs.hexes:
		var a := str(raw)
		for nb in gs.hexes[a].get("nb", []):
			var b := str(nb)
			if b == "" or not gs.hexes.has(b) or a > b:
				continue
			var toks := gs.edge_kind(a, b).to_lower().split("+")
			if toks.has(token):
				return [a, b]
	return []


# ---------------------------------------------------------------- 数据 / 参数
func _test_params() -> void:
	var a := _load("10.1")
	var mod = a.profile.runup_module()
	check_true("10.1 opens in run-up", str(a.profile.get("mode")) == "runup")
	check("10.1 nato double MA", bool(mod.double_ma("nato")), true)
	check("10.1 wp normal MA", bool(mod.double_ma("wp")), false)
	check("10.1 nato ends on 1", mod.ends_on("nato"), [1])
	check("10.1 tension starts at 0", int(a.profile.tension), 0)
	check("10.1 run-up turn 1", int(a.profile.runup_turn), 1)
	var b := _load("10.2")
	var modb = b.profile.runup_module()
	check("10.2 nato ends on 1-3", modb.ends_on("nato"), [1, 2, 3])
	check("10.2 wp ends on 1", modb.ends_on("wp"), [1])
	check("10.2 no double MA", bool(modb.double_ma("nato")), false)
	var c := _load("10.3")
	# 6.0 / 1.2a：所有剧本（含 1962+）都从 Run-Up 开局，差异只在剧本 runUp 数据。
	check("10.3 also opens in run-up", str(c.profile.get("mode")), "runup")
	var p3: Dictionary = c.profile.runup_module().params
	check("10.3 run-up has no per-side option", [p3.has("nato"), p3.has("wp")], [false, false])
	check("10.3 curtain class = Iron Curtain (3.1d-2)", str(p3.get("curtainClass", "")), "iron_curtain")
	check_true("10.3 curtainEdges come from map border_class", (p3.get("curtainEdges", []) as Array).size() > 0)
	check("10.3 run-up has the same two-phase order", c.profile.phase_order("wp"), ["reinforcement", "movement"])
	check("10.3 opens in a run-up phase", c.profile.phase_enabled(c, "wp", c.phase_key()), true)
	check_true("10.3 nominal last turn = run-up base 3 + 10 war turns", int(c.scenario.get("lastTurn", 0)) == 13)
	# R3：Run-Up 回合序是增援在前、移动在后。
	var seq: Array = a.profile.phase_order("nato")
	check("run-up order reinforcement first", [str(seq[0]), str(seq[1])], ["reinforcement", "movement"])


## 6.2b / 6.3：1962+ 剧本的 "Run Up N" 增援不再与战争回合 N 撞号。
func _test_reinf_turns() -> void:
	for sid in ["10.3", "10.4", "10.7"]:
		var g := _load(sid)
		var max_ru := 0
		var min_war := 999
		for batch in g.scenario.get("reinforcements", []):
			var period := str(batch.get("period", "war"))
			var tn := int(batch.get("turn", 0))
			if period == "runup":
				max_ru = maxi(max_ru, tn)
			else:
				min_war = mini(min_war, tn)
		check_true("%s has run-up batches" % sid, max_ru > 0)
		check_true("%s war batches start after the run-up turns" % sid, min_war > max_ru)
		var runup_batches_ok := true
		var war_batches_ok := true
		for batch in g.scenario.get("reinforcements", []):
			var period := str(batch.get("period", "war"))
			var tn := int(batch.get("turn", 0))
			if period == "runup" and tn != int(batch.get("periodTurn", 0)):
				runup_batches_ok = false
			if period == "war" and tn != max_ru + int(batch.get("periodTurn", 0)):
				war_batches_ok = false
		check_true("%s run-up batch turn = its Run Up N" % sid, runup_batches_ok)
		check_true("%s war batch turn = run-up base + its war turn N" % sid, war_batches_ok)
		check_true("%s lastTurn = run-up base + 10" % sid, int(g.scenario.get("lastTurn", 0)) == max_ru + 10)


# ---------------------------------------------------------------- 4.3e 双倍 MA
func _test_double_ma() -> void:
	var a := _load("10.1")
	var hx := _first_own_hex(a, "nato")
	check_true("10.1 nato unit on map", hx != "")
	var uid := ""
	for raw in _own_ids_at(a, hx, "nato"):
		uid = str(raw)
		break
	var base := float(a.unit_def(uid).get("movement", 0))
	check("10.1 nato MA doubled", a.effective_ma(uid), base * 2.0)
	var wp_hx := _first_own_hex(a, "wp")
	var wuid := ""
	for raw in _own_ids_at(a, wp_hx, "wp"):
		wuid = str(raw)
		break
	if wuid != "":
		check("10.1 soviet MA not doubled", a.effective_ma(wuid), float(a.unit_def(wuid).get("movement", 0)))
	var b := _load("10.2")
	var bhx := _first_own_hex(b, "nato")
	var buid := ""
	for raw in _own_ids_at(b, bhx, "nato"):
		buid = str(raw)
		break
	check_true("10.2 nato unit on map", buid != "")
	check("10.2 normal MA", b.effective_ma(buid), float(b.unit_def(buid).get("movement", 0)))


# ---------------------------------------------------------------- 6.0d 没有 ZOC
func _test_no_zoc() -> void:
	var a := _load("10.1")
	var zoc_seen := false
	for raw in a.unit_state:
		var uid := str(raw)
		if a.unit_side(uid) != "nato" or not a.is_alive(uid):
			continue
		var hx := str(a.unit_state[uid].get("hex", ""))
		for nb in a.hexes.get(hx, {}).get("nb", []):
			for other in a.hex_units(str(nb)):
				if a.unit_side(str(other)) == "wp":
					zoc_seen = true
					check("6.0d no ZOC on the Run-Up map", a.has_zoc(uid), false)
					break
			if zoc_seen:
				break
		if zoc_seen:
			break
	check_true("found an adjacent enemy pair", zoc_seen)
	check_true("6.0d suppresses all ZOC in run-up", bool(a.profile.suppresses_all_zoc(a)))
	a.profile.mode = "war"
	check("war keeps normal ZOC", bool(a.profile.suppresses_all_zoc(a)), false)


## 批次43（6.0e/f）：玩家点「停下」（结束移动）= finish_move 记满 MP；停下后才轮到掷续掷骰。
func _stop(state) -> void:
	var mod = state.profile.runup_module()
	if mod == null:
		return
	state.finish_move(mod.stack_units.keys())


# ---------------------------------------------------------------- 6.0e 逐堆移动
func _test_stack_gating() -> void:
	var a := _load("10.1")
	_into_movement(a)
	var mod = a.profile.runup_module()
	var pick := _movable(a, "nato")
	check_true("a nato unit can move in the Run-Up", not pick.is_empty())
	if pick.is_empty():
		return
	var uid := str(pick[0])
	var start := str(pick[1])
	var dest := str(pick[2])
	check("6.0e first stack is open", a.movement_block_reason(uid), "")
	check_true("move lands", a.move_unit(uid, dest))
	check("the moved stack is now open", str(mod.open_hex), start)
	check_true("the moved unit keeps its stack key", str(mod.stack_of(a, uid)) == start)
	check("6.0g the same stack may move again", a.movement_block_reason(uid), "")
	# 别的堆必须等这堆掷完续掷骰。
	var other := ""
	for raw in a.unit_state:
		var o := str(raw)
		if a.unit_side(o) != "nato" or not a.is_alive(o) or o == uid:
			continue
		if str(mod.stack_of(a, o)) != start:
			other = o
			break
	if other != "":
		check("6.0e another stack is blocked", a.movement_block_reason(other), "runup_other_stack")
	# 没掷骰之前不许结束移动阶段。
	if has_method("_phase_end_block_of"):
		pass
	var block := str(a.profile.phase_end_block(a))
	check_true("6.0f cannot end the phase before the roll", block.contains("6.0f"))
	check_true("6.0f the block message no longer offers declare-done as a bypass",
		not block.contains("宣布结束"))


## review P1-3 用例①：同一堆的成员离开起格后还能继续走（6.0e: split up as desired）。
func _test_stack_followup() -> void:
	var a := _load("10.1")
	_into_movement(a)
	var mod = a.profile.runup_module()
	var uid := ""
	var start := ""
	var dest1 := ""
	for raw in a.unit_state:
		var u := str(raw)
		if a.unit_side(u) != "nato" or not a.is_alive(u):
			continue
		if a.movement_block_reason(u) != "":
			continue
		var hx := str(a.unit_state[u].get("hex", ""))
		if hx == "":
			continue
		var f: Dictionary = a.walk_field(u)
		var d: Dictionary = f.get("dist", {})
		var best := ""
		var best_c := 1e9
		for h in d:
			if str(h) == hx or not a.hexes.has(str(h)):
				continue
			var c := float(d[h])
			if c < best_c:
				best_c = c
				best = str(h)
		if best == "" or best_c >= a.effective_ma(u):
			continue
		uid = u
		start = hx
		dest1 = best
		break
	check_true("found a mover with MA to spare", uid != "")
	if uid == "":
		return
	check_true("first step lands", a.move_unit(uid, dest1))
	check("stack open at the origin", str(mod.open_hex), start)
	check_true("6.0e the same stack member is not treated as another stack",
		str(a.movement_block_reason(uid)) != "runup_other_stack")
	check_true("stack key stays the origin hex", str(mod.stack_of(a, uid)) == start)
	if a.movement_block_reason(uid) == "":
		var f2: Dictionary = a.walk_field(uid)
		var d2: Dictionary = f2.get("dist", {})
		var dest2 := ""
		for h in d2:
			if str(h) != dest1 and str(h) != start and a.hexes.has(str(h)):
				dest2 = str(h)
				break
		check_true("second step reachable", dest2 != "")
		if dest2 != "":
			check_true("6.0e same stack member moves on", a.move_unit(uid, dest2))
			check("still the same open stack", str(mod.open_hex), start)
			check("still not another stack", str(mod.stack_of(a, uid)), start)


## review P1-3 用例②：A 堆移进 B 所在格 → 续掷骰（继续）→ 选该格让 B 走一步 → A 不被锁。
func _test_merge_after_roll() -> void:
	var a := _load("10.1", [5])
	_into_movement(a)
	var mod = a.profile.runup_module()
	var ua := "IC4960"
	var ub := "IC5025"
	check_true("units for the merge case exist", a.unit_state.has(ua) and a.unit_state.has(ub))
	if not (a.unit_state.has(ua) and a.unit_state.has(ub)):
		return
	a.unit_state[ua]["hex"] = "8.13"
	a.unit_state[ub]["hex"] = "10.13"
	check_true("A moves into B's hex", a.move_unit(ua, "10.13"))
	check("batch43: rolling before the stack stops is refused",
		bool(a.profile.runup_finish_stack(a).get("ok", true)), false)
	_stop(a)
	var r: Dictionary = a.profile.runup_finish_stack(a)
	check("roll 5 keeps the phase going", bool(r.get("ended", false)), false)
	var f: Dictionary = a.walk_field(ub)
	var d: Dictionary = f.get("dist", {})
	var zb := ""
	for h in d:
		if str(h) != "10.13" and a.hexes.has(str(h)):
			zb = str(h)
			break
	check_true("B has a step out of 10.13", zb != "")
	if zb == "":
		return
	check_true("B moves", a.move_unit(ub, zb))
	check("stack open at the merged hex", str(mod.open_hex), "10.13")
	check("6.0e A is part of the stack chosen at 10.13", str(mod.stack_of(a, ua)), "10.13")
	check_true("A is not locked as another stack",
		str(a.movement_block_reason(ua)) != "runup_other_stack")


## review P1-4：「宣布结束」不能在还没掷续掷骰时绕过 6.0f。
func _test_declare_gate() -> void:
	var a := _load("10.1", [5])
	_into_movement(a)
	var mod = a.profile.runup_module()
	var pick := _movable(a, "nato")
	check_true("a movable nato unit exists", not pick.is_empty())
	if pick.is_empty():
		return
	check_true("move lands", a.move_unit(str(pick[0]), str(pick[2])))
	check_true("stack is open after the move", str(mod.open_hex) != "")
	var d1: Dictionary = a.profile.runup_declare_done(a)
	check("6.0f cannot declare done while a stack is mid-move", bool(d1.get("ok", true)), false)
	check_true("declare refusal comes with a 6.0f reason", str(d1.get("reason", "")).contains("6.0f"))
	check("declare did not end the phase", bool(mod.done), false)
	# 整备后欠掷骰期间同样不许宣布结束
	var b := _load("10.1", [5])
	_into_movement(b)
	var hx := _first_own_hex(b, "nato")
	var ids := _own_ids_at(b, hx, "nato")
	b.unit_state[str(ids[0])]["step_loss"] = true
	check_true("assemble ok", bool(b.profile.runup_assemble(b, hx).get("ok", false)))
	var d2: Dictionary = b.profile.runup_declare_done(b)
	check("6.0f cannot declare done while the roll is owed", bool(d2.get("ok", true)), false)
	check_true("6.0f phase_end_block no longer offers declare as a bypass",
		not str(b.profile.phase_end_block(b)).contains("宣布结束"))
	# 掷完骰且未结束（骰 5）：这时才可以宣布结束
	var rb: Dictionary = b.profile.runup_finish_stack(b)
	check("roll 5 continues", bool(rb.get("ended", false)), false)
	var d3: Dictionary = b.profile.runup_declare_done(b)
	check("6.0f declare allowed after the roll", bool(d3.get("ok", false)), true)
	check("declare marks the phase done", bool(b.profile.runup_module().done), true)
	var d4: Dictionary = b.profile.runup_declare_done(b)
	check("declare twice is refused", bool(d4.get("ok", true)), false)


## review P1-5：6.0g 一回合可多次移动 —— 续掷骰继续后这一堆重新拿满 MA。
func _test_again_full_ma() -> void:
	var a := _load("10.1", [5])
	_into_movement(a)
	var mod = a.profile.runup_module()
	var pick := _movable(a, "nato")
	check_true("a movable nato unit exists", not pick.is_empty())
	if pick.is_empty():
		return
	var uid := str(pick[0])
	check_true("move lands", a.move_unit(uid, str(pick[2])))
	a.unit_state[uid]["mp_spent"] = a.effective_ma(uid)
	check("spent MA blocks the next step", a.movement_block_reason(uid), "mp_spent")
	var r: Dictionary = a.profile.runup_finish_stack(a)
	check("roll 5 continues the phase", bool(r.get("ended", false)), false)
	check("6.0g the stack has full MA again", float(a.unit_state[uid]["mp_spent"]), 0.0)
	check("6.0g the same stack can be picked again", a.movement_block_reason(uid), "")
	var f: Dictionary = a.walk_field(uid)
	check_true("6.0g it really has a fresh reach", not (f.get("dist", {}) as Dictionary).is_empty())
	check("the phase stays open", bool(mod.done), false)


## review P3-1 / P3-2：阶段已结束的文案与移动阶段守卫。
func _test_done_and_phase_guards() -> void:
	var a := _load("10.1", [1])
	_into_movement(a)
	var pick := _movable(a, "nato")
	if not pick.is_empty():
		a.move_unit(str(pick[0]), str(pick[2]))
		_stop(a)
	var r: Dictionary = a.profile.runup_finish_stack(a)
	check("roll 1 ends the phase", bool(r.get("ended", false)), true)
	var hx := _first_own_hex(a, "nato")
	var ids := _own_ids_at(a, hx, "nato")
	if not ids.is_empty():
		a.unit_state[str(ids[0])]["step_loss"] = true
		var asm: Dictionary = a.profile.runup_assemble(a, hx)
		check("assemble on a done phase is refused", bool(asm.get("ok", true)), false)
		check_true("6.2a refusal says the phase is already over", str(asm.get("reason", "")).contains("已结束"))
	check("finish on a done phase is refused", bool(a.profile.runup_finish_stack(a).get("ok", true)), false)
	var b := _load("10.1")
	b.phase = GameState.Phase.REINFORCEMENT
	var bx := _first_own_hex(b, "nato")
	var bids := _own_ids_at(b, bx, "nato")
	if not bids.is_empty():
		b.unit_state[str(bids[0])]["step_loss"] = true
	var bad: Dictionary = b.profile.runup_assemble(b, bx)
	check("6.2a assemble out of the Movement Phase is refused", bool(bad.get("ok", true)), false)
	check_true("assemble refusal names the phase", str(bad.get("reason", "")).contains("移动阶段"))


# ---------------------------------------------------------------- 6.0f 续掷骰
func _test_continuation() -> void:
	var a := _load("10.1", [1])
	_into_movement(a)
	var mod = a.profile.runup_module()
	var pick := _movable(a, "nato")
	if pick.is_empty():
		check_true("needed a movable unit", false)
		return
	a.move_unit(str(pick[0]), str(pick[2]))
	_stop(a)
	var r: Dictionary = a.profile.runup_finish_stack(a)
	check_true("roll returns", bool(r.get("ok", false)))
	check("6.0f roll 1 ends the phase", bool(r.get("ended", false)), true)
	check_true("phase marked done", bool(mod.done))
	check("6.0f nothing moves after the roll of 1", a.movement_block_reason(str(pick[0])), "runup_done")
	var b := _load("10.2", [2])
	# 10.2 先手是 WP（苏军续掷骰仍是骰 1 结束），西盟的 1–3 要在西盟自己的回合看。
	check("10.2 first side is wp", str(b.active_side), "wp")
	_into_movement(b)
	var pickb := _movable(b, "wp")
	if not pickb.is_empty():
		b.move_unit(str(pickb[0]), str(pickb[2]))
		_stop(b)
		var rb: Dictionary = b.profile.runup_finish_stack(b)
		check("10.2 soviet roll 2 continues", bool(rb.get("ended", false)), false)
	# 换成西盟回合：骰 2 落在 1–3 里，直接结束本方移动阶段。
	var b2 := _load("10.2", [2])
	b2.active_side = "nato"
	_into_movement(b2)
	var pickn := _movable(b2, "nato")
	check_true("a nato unit can move in 10.2", not pickn.is_empty())
	if not pickn.is_empty():
		b2.move_unit(str(pickn[0]), str(pickn[2]))
		_stop(b2)
		var rn: Dictionary = b2.profile.runup_finish_stack(b2)
		check("4.3e 10.2 nato ends on a roll of 2", bool(rn.get("ended", false)), true)
	var c := _load("10.2", [4])
	c.active_side = "nato"
	_into_movement(c)
	var pickc := _movable(c, "nato")
	if not pickc.is_empty():
		c.move_unit(str(pickc[0]), str(pickc[2]))
		_stop(c)
		var rc: Dictionary = c.profile.runup_finish_stack(c)
		check("4.3e 10.2 nato rolls 4 and continues", bool(rc.get("ended", false)), false)
		check_true("the phase stays open", not bool(c.profile.runup_module().done))


## 批次43（6.0e/f）：单位没停下（没点停下、也没走完 MP）时不得掷续掷骰；停下后放行；
## 非移动阶段（增援段）直接拒绝，避免先掷骰后落增援。
func _test_unstopped_mover_guard() -> void:
	var a := _load("10.1", [5])
	_into_movement(a)
	var mod = a.profile.runup_module()
	var pick := _movable(a, "nato")
	check_true("guard: a movable nato unit exists", not pick.is_empty())
	if pick.is_empty():
		return
	var uid := str(pick[0])
	check("guard: no unfinished mover before any move", mod.unfinished_movers(a).size(), 0)
	check_true("guard: move lands", a.move_unit(uid, str(pick[2])))
	check("guard: the partial mover is pending", mod.unfinished_movers(a).has(uid), true)
	var r: Dictionary = a.profile.runup_finish_stack(a)
	check("guard: roll refused while the mover is not stopped", bool(r.get("ok", true)), false)
	check_true("guard: refusal explains how to stop", str(r.get("reason", "")).contains("还在移动"))
	check("guard: refused roll leaves the stack open", str(mod.open_hex), str(pick[1]))
	check("guard: refused roll consumes no roll", (mod.rolls as Array).size(), 0)
	check("guard: refused roll does not mark done", bool(mod.done), false)
	a.finish_move([uid])
	check("guard: no pending mover after stop", mod.unfinished_movers(a).size(), 0)
	var r2: Dictionary = a.profile.runup_finish_stack(a)
	check("guard: roll allowed after the stop", bool(r2.get("ok", false)), true)
	# 增援段不得掷续掷骰。
	var b := _load("10.1", [5])
	check("guard: 10.1 opens in reinforcement", b.phase_key(), "reinforcement")
	var rb: Dictionary = b.profile.runup_finish_stack(b)
	check("guard: roll refused outside the movement phase", bool(rb.get("ok", true)), false)
	check_true("guard: refusal names the phase", str(rb.get("reason", "")).contains("移动阶段"))
	check("guard: no roll consumed in reinforcement", (b.profile.runup_module().rolls as Array).size(), 0)


# ---------------------------------------------------------------- 6.2a 整备
func _test_assembly() -> void:
	var a := _load("10.1", [5])
	_into_movement(a)
	var mod = a.profile.runup_module()
	# 找一枚本方单位造一个减损堆（10.1 初始设置里减损单位不一定在场上）。
	var hx := _first_own_hex(a, "nato")
	var ids := _own_ids_at(a, hx, "nato")
	check_true("a nato stack exists", not ids.is_empty())
	if ids.is_empty():
		return
	var uid := str(ids[0])
	a.unit_state[uid]["step_loss"] = true
	var r: Dictionary = a.profile.runup_assemble(a, hx)
	check_true("6.2a assembly succeeds", bool(r.get("ok", false)))
	check("assembly flips to full strength", a.is_step_lost(uid), false)
	check_true("6.2a assembly owes the continuation roll", bool(mod.pending_roll))
	var other := ""
	for raw in a.unit_state:
		var o := str(raw)
		if a.unit_side(o) == "nato" and a.is_alive(o) and str(a.unit_state[o].get("hex", "")) != hx:
			other = o
			break
	if other != "":
		check("other stacks wait for the roll", a.movement_block_reason(other), "runup_roll")
	check_true("the phase cannot end while the roll is owed",
		str(a.profile.phase_end_block(a)).contains("6.0f"))
	var rolled: Dictionary = a.profile.runup_finish_stack(a)
	check_true("assembly roll returns", bool(rolled.get("ok", false)))
	check("assembly roll clears pending", bool(mod.pending_roll), false)


# ---------------------------------------------------------------- 6.0c 铁幕格边
func _test_curtain() -> void:
	# 数据：导入按 live border_class 落格边 token（border_iron_curtain / border_loc_1945），
	# 剧本 runUp.curtainEdges 照 3.1d-2 取：1945 两本 = 1945 接触线，其余 = 铁幕。
	var a := _load("10.1")
	var p1: Dictionary = a.profile.runup_module().params
	check("10.1 curtain class = 1945 Line of Contact (3.1d-2)", str(p1.get("curtainClass", "")), "loc_1945")
	var edges1: Array = p1.get("curtainEdges", [])
	check_true("10.1 carries the 1945 contact-line edges", edges1.size() > 0)
	var c := _load("10.3")
	var p3: Dictionary = c.profile.runup_module().params
	check("10.3 curtain class = Iron Curtain (3.1d-2)", str(p3.get("curtainClass", "")), "iron_curtain")
	var edges3: Array = p3.get("curtainEdges", [])
	check_true("10.3 carries the Iron Curtain edges", edges3.size() > 0)
	var nato1 := _side_uid(a, "nato")
	var nato3 := _side_uid(c, "nato")
	var wp3 := _side_uid(c, "wp")
	check_true("both sides have units on the map", nato1 != "" and nato3 != "" and wp3 != "")
	if edges1.is_empty() or edges3.is_empty() or nato1 == "" or nato3 == "" or wp3 == "":
		return
	var e3 := str(edges3[0]).split("|")
	var x3 := str(e3[0])
	var y3 := str(e3[1])
	check_true("6.0c 10.3 blocks NATO crossing the Iron Curtain", not bool(c.profile.move_step_allowed(c, nato3, x3, y3)))
	check_true("6.0c 10.3 blocks the reverse crossing", not bool(c.profile.move_step_allowed(c, nato3, y3, x3)))
	check_true("6.0c 10.3 blocks WP crossing the Iron Curtain too", not bool(c.profile.move_step_allowed(c, wp3, x3, y3)))
	# 3.1d-2：1945 年代铁幕尚未成形，挡路的是 1945 接触线；铁幕边在 10.1 不是格挡。
	check("10.1: an Iron Curtain edge does not block in 1945", bool(a.profile.move_step_allowed(a, nato1, x3, y3)), true)
	check("10.1: nor for the Soviets", bool(a.profile.move_step_allowed(a, wp3, x3, y3)), true)
	var e1 := str(edges1[0]).split("|")
	var x1 := str(e1[0])
	var y1 := str(e1[1])
	check_true("6.0c 10.1 blocks the 1945 Line of Contact", not bool(a.profile.move_step_allowed(a, nato1, x1, y1)))
	check_true("6.0c 10.1 blocks the contact line for the Soviets too", not bool(a.profile.move_step_allowed(a, wp3, x1, y1)))
	# 反过来：1962+ 脚本里 1945 接触线既不是铁幕也不是国界。
	check("10.3: a 1945 contact-line edge is no longer a block", bool(c.profile.move_step_allowed(c, nato3, x1, y1)), true)
	# 开战即解除（3.1d-2 "cannot be crossed until the first War Turn"）。
	c.profile.mode = "war"
	check("6.0c ends with the War Outbreak Turn", bool(c.profile.move_step_allowed(c, nato3, x3, y3)), true)
	c.profile.mode = "runup"
	# 旧存档兼容：剧本没带 curtainEdges 时不拦（不臆造边界）。
	var old: Array = (c.scenario["runUp"]["curtainEdges"] as Array).duplicate()
	c.scenario["runUp"]["curtainEdges"] = []
	c.profile.runup_module().setup(c)
	check("an old save without curtainEdges does not block WP",
		bool(c.profile.move_step_allowed(c, wp3, x3, y3)), true)
	check("without curtainEdges NATO is still bound by 3.1f (country border)",
		bool(c.profile.move_step_allowed(c, nato3, x3, y3)), false)
	c.scenario["runUp"]["curtainEdges"] = old
	c.profile.runup_module().setup(c)
	check("restoring curtainEdges blocks WP again",
		bool(c.profile.move_step_allowed(c, wp3, x3, y3)), false)
	# 水面格边（湖/河/海）不印刺网、也测不到线墨：库侧已把这类格边的界线类别一起标好，程序照类别取表。
	check_true("a water edge on the curtain joins the Iron Curtain set",
		(edges3 as Array).has("47.17|48.17"))
	check_true("the curtain lake edge carries the token on both hexes",
		str(c.edge_kind("47.17", "48.17")).contains("border_iron_curtain")
		and str(c.edge_kind("48.17", "47.17")).contains("border_iron_curtain"))
	check_true("a water edge on the 1945 line is in that table, not the Iron Curtain one",
		(edges1 as Array).has("45.16|46.15") and not (edges3 as Array).has("45.16|46.15"))
	check_true("the 1945 table stays off the inner-German lake",
		not (edges1 as Array).has("47.17|48.17"))


# ---------------------------------------------------------------- 3.1f Run-Up 国界
func _test_national_borders() -> void:
	var c := _load("10.3")
	var edge := _edge_pair_with(c, "border_national")
	check("map carries national-border edges", edge.size(), 2)
	if edge.size() != 2:
		return
	var ex := str(edge[0])
	var ey := str(edge[1])
	var nato := _side_uid(c, "nato")
	var wp := _side_uid(c, "wp")
	# 3.1f Post 1945：Run-Up 里北约不能越过任何国界。
	check("3.1f 1962: NATO cannot cross a national border in the Run-Up",
		bool(c.profile.move_step_allowed(c, nato, ex, ey)), false)
	check("3.1f applies in both directions", bool(c.profile.move_step_allowed(c, nato, ey, ex)), false)
	# 3.1f 第一句：只限 NATO，NEVER to the WP player。
	check("3.1f never binds the WP player", bool(c.profile.move_step_allowed(c, wp, ex, ey)), true)
	# 1945 两本：西方盟军不必理会西欧友邦国界（3.1f 1945 / 4.3c）。
	var a := _load("10.1")
	var nato1 := _side_uid(a, "nato")
	check("3.1f 1945: the Western Allies may cross friendly borders",
		bool(a.profile.move_step_allowed(a, nato1, ex, ey)), true)
	# 开战即解除（"instantly ends on the War Outbreak Turn"）。
	c.profile.mode = "war"
	check("3.1f ends on the War Outbreak Turn", bool(c.profile.move_step_allowed(c, nato, ex, ey)), true)
	c.profile.mode = "runup"
	# 3.1d-2 的 1945 接触线（border_loc_1945）在 1962+ 一般不是国界；但跨周（两侧异国，
	# 如奥捷/两德边界上的 5 条 loc_1945 边）仍按国界拦北约。
	var old := _edge_pair_with(c, "border_loc_1945")
	check("map carries 1945 contact-line edges", old.size(), 2)
	if old.size() == 2:
		check("the 1945 contact line is not a national border in 1962",
			bool(c.profile.move_step_allowed(c, nato, str(old[0]), str(old[1]))), true)
	check("3.1f 1962: cross-country loc_1945 edge still blocks NATO",
		bool(c.profile.move_step_allowed(c, nato, "26.13", "27.13")), false)
	check("3.1f 1962: WP may cross cross-country loc_1945 edge",
		bool(c.profile.move_step_allowed(c, wp, "26.13", "27.13")), true)
	# 3.1f 判据是国别（country_assign 校准后的国境线），不是格边有没有 border token：
	# 55.24（Denmark）↔ 54.23/54.24（West Germany）live 格边没有 border token，仍是国界。
	check("3.1f fixture: 55.24-54.23 carries no border token", c.edge_kind("55.24", "54.23"), "")
	check("3.1f fixture: 55.24 is Denmark", c.profile._country_of(c, "55.24"), "Denmark")
	check("3.1f fixture: 54.23 is West Germany", c.profile._country_of(c, "54.23"), "West Germany")
	check("3.1f 1962: NATO cannot cross 55.24 -> 54.23 without a border token",
		bool(c.profile.move_step_allowed(c, nato, "55.24", "54.23")), false)
	check("3.1f 1962: NATO cannot cross 54.23 -> 55.24 (reverse)",
		bool(c.profile.move_step_allowed(c, nato, "54.23", "55.24")), false)
	check("3.1f 1962: NATO cannot cross 55.24 -> 54.24 either",
		bool(c.profile.move_step_allowed(c, nato, "55.24", "54.24")), false)
	check("3.1f 1962: WP is never bound by the national border",
		bool(c.profile.move_step_allowed(c, wp, "55.24", "54.23")), true)
	check("3.1f control: NATO may cross an internal West German clear edge",
		bool(c.profile.move_step_allowed(c, nato, "17.16", "17.17")), true)
	check("3.1f 1945: Western Allies ignore the Denmark-West Germany border",
		bool(a.profile.move_step_allowed(a, nato1, "55.24", "54.23")), true)
	# 奥地利—南斯拉夫同样是国境线（3.1f 战后拦北约；1945 西方盟军不受限）。
	check_true("the Austria-Yugoslavia border carries a national token",
		str(c.edge_kind("3.9", "4.9")).contains("border_national"))
	check("3.1f 1962: NATO cannot cross the Austria-Yugoslavia border",
		bool(c.profile.move_step_allowed(c, nato, "3.9", "4.9")), false)
	check("3.1f 1962: WP is never bound at the Austria-Yugoslavia border",
		bool(c.profile.move_step_allowed(c, wp, "3.9", "4.9")), true)
	check("3.1f 1945: Western Allies may cross the Austria-Yugoslavia border",
		bool(a.profile.move_step_allowed(a, nato1, "3.9", "4.9")), true)


# ---------------------------------------------------------------- 4.3d 三对白路
func _test_autobahn_breaks() -> void:
	# 4.3d：10.1 & 10.2 里三对格边的白主路连续（地图库把这三对边当铁幕无路，靠剧本数据补）。
	var a := _load("10.1")
	var breaks: Array = a.scenario.get("autobahnBreaks", [])
	check("4.3d 10.1 lists the three autobahn break pairs", breaks.size(), 3)
	for raw in breaks:
		var pr := str(raw).split("|")
		var adj: bool = pr.size() == 2 and a.hexes.has(pr[0]) and a.hexes.has(pr[1]) \
			and (a.hexes[pr[0]].get("nb", []) as Array).has(pr[1])
		check_true("4.3d %s is an adjacent hex pair" % str(raw), adj)
		if not adj:
			continue
		check("4.3d 10.1 white primary road across %s" % str(raw), a.profile._road_cost_for_edge(a, pr[0], pr[1]), 0.5)
		check("4.3d 10.1 reverse direction too (%s)" % str(raw), a.profile._road_cost_for_edge(a, pr[1], pr[0]), 0.5)
	var b := _load("10.2")
	var breaks2: Array = b.scenario.get("autobahnBreaks", [])
	check("4.3d 10.2 lists the three autobahn break pairs", breaks2.size(), 3)
	if not breaks2.is_empty():
		var br := str(breaks2[0]).split("|")
		check("4.3d 10.2 white primary road too", b.profile._road_cost_for_edge(b, br[0], br[1]), 0.5)
	# 1962 起没有这条规则：地图库原样（铁幕格边、无路）。
	var c := _load("10.3")
	check("4.3d 10.3 carries no autobahn breaks", c.scenario.get("autobahnBreaks", []), [])
	if not breaks.is_empty():
		var p3 := str(breaks[0]).split("|")
		check("4.3d 10.3: the same edge is no road", c.profile._road_cost_for_edge(c, p3[0], p3[1]), -1.0)
		# 整条步进代价：10.1 走这三对边按白主路 0.5（+可能的 ZOC）；10.3 不可走。
		var uid_leg := ""
		for raw in a.unit_state:
			var u := str(raw)
			if a.unit_side(u) == "nato" and a.is_alive(u) and not bool(a.unit_def(u).get("air_mobile", false)):
				uid_leg = u
				break
		var zoc_add := 0.0
		if a.is_enemy_zoc(p3[1], "nato"):
			zoc_add = float(a.series.zoc_mp_cost())
		check("4.3d 10.1 step cost uses the white primary road",
			a.profile.movement_step_cost(a, uid_leg, p3[0], p3[1]), 0.5 + zoc_add)
		check_true("4.3d 10.3 pays hex terrain, not the white road",
			float(c.profile.movement_step_cost(c, _side_uid(c, "nato"), p3[0], p3[1])) > 0.5)
	# 对照：10.1 里不在名单上的无路铁幕边仍是 -1（不是凡铁幕边都补白路）。
	var ctl := ""
	for raw in c.profile.runup_module().params.get("curtainEdges", []):
		if breaks.has(str(raw)):
			continue
		var p4 := str(raw).split("|")
		var ek := c.edge_kind(p4[0], p4[1]).to_lower()
		if ek.find("road") < 0 and ek.find("rail") < 0:
			ctl = str(raw)
			break
	check_true("10.3 has a plain curtain edge for control", ctl != "")
	if ctl != "":
		var p5 := ctl.split("|")
		check("4.3d 10.1: a plain curtain edge stays off-road",
			a.profile._road_cost_for_edge(a, p5[0], p5[1]), -1.0)


# ---------------------------------------------------------------- 6.2b / 6.3 开战
func _test_outbreak() -> void:
	var a := _load("10.1", [6])
	var prof = a.profile
	var hold_before := 0
	var runup_before := 0
	for batch in a.scenario.get("reinforcements", []):
		if prof.reinforcement_batch_hold(a, batch):
			hold_before += 1
		elif str(batch.get("period", "")) == "runup":
			runup_before += 1
	check("6.2b war batches are held during the run-up", hold_before, 7)
	check("run-up batches are not held", runup_before, 7)
	# 6.1：紧张度 4 掷 6 → 5 档 → 立刻开战（跳过 Run-Up 回合末）。
	prof.tension = 4
	var epoch := int(a.turn)
	prof.on_player_turn_end(a, "nato")
	check("6.1 no tension roll after the first player turn", int(prof.tension), 4)
	prof.on_player_turn_end(a, "wp")
	check("6.1 tension hits level 5", int(prof.tension), 5)
	check("6.3 switches to the war mode", str(prof.get("mode")), "war")
	check("6.3 turn marker reset to War Turn 1", int(prof.war_turn), 1)
	check("6.1 the run-up turn marker does not advance", int(prof.runup_turn), 1)
	check("war batches are no longer held", prof.reinforcement_batch_hold(a, {"period": "war"}), false)
	# 6.2b：剩余的 Run-Up 增援已经落地；战争增援按 6.3 重排到开战之后。
	var on_map := 0
	for batch in a.scenario.get("reinforcements", []):
		if str(batch.get("period", "")) != "runup":
			continue
		for u in batch.get("units", []):
			if a.unit_state.has(str(u.get("unitId", ""))):
				on_map += 1
	check_true("6.2b run-up reinforcements were placed", on_map > 0)
	var war_turns: Array = []
	for batch in a.due_reinforcements:
		if str(batch.get("period", "")) == "war":
			war_turns.append(int(batch.get("turn", 0)))
	if not war_turns.is_empty():
		war_turns.sort()
		check_true("6.3 war batches start after the outbreak turn",
			int(war_turns[0]) > epoch)
	check_true("6.3 the scenario runs 10 war turns from the outbreak",
		int(a.scenario.get("lastTurn", 0)) >= epoch + 10)
	# review：末回合 = 开战时刻 + 10 个战争回合（不是只顺延不收回）。
	check("6.3 10.1 lastTurn = epoch + 10 war turns", int(a.scenario.get("lastTurn", 0)), epoch + 10)
	check_true("6.3 lastTurn is pulled back below the nominal 15", int(a.scenario.get("lastTurn", 0)) < 15)
	var d := _load("10.4", [6])
	d.profile.tension = 4
	var ep := int(d.turn)
	var lt_nominal := int(d.scenario.get("lastTurn", 0))
	var runup_air_want := 0
	for ra in d.scenario.get("airReinforcements", []):
		if ra is Dictionary and str(ra.get("period", "")) == "runup":
			runup_air_want += 1
	var pre: Dictionary = d.profile.capture_work_state()
	d.profile.on_player_turn_end(d, str(d.profile._second_side()))
	check("10.4 outbreak switches to war", str(d.profile.get("mode")), "war")
	check("6.3 10.4 lastTurn = epoch + 10 (nominal was 17)", int(d.scenario.get("lastTurn", 0)), ep + 10)
	# 6.2b：开战时尚未到期的 Run-Up 空军（10.4 第 2/6 回合共 5 架）也要立即进 Available Box。
	var arrived_air := 0
	for u in d.profile.airwar.units:
		if str(u.get("iid", "")).contains("#A"):
			arrived_air += 1
	check("6.2b all remaining Run-Up air reinforcements arrived at outbreak",
		arrived_air, runup_air_want)
	var log_has_groups := false
	for ln in d.all_log_lines:
		if str(ln).contains("空军/特种资产补发 2 组"):
			log_has_groups = true
	check_true("6.2b outbreak log counts only non-empty Run-Up arrival groups (2)",
		log_has_groups)
	d.profile.restore_work_state(pre)
	check("work state restore brings lastTurn back", int(d.scenario.get("lastTurn", 0)), lt_nominal)
	var arrived_after_undo := 0
	for u in d.profile.airwar.units:
		if str(u.get("iid", "")).contains("#A"):
			arrived_after_undo += 1
	check("6.3 outbreak undo removes flushed Run-Up air reinforcements", arrived_after_undo, 0)


## 1.2a：Run-Up 回合数可变、战争回合固定 10 —— Run-Up 拖过名义长度时不能被末回合判定提前终局。
func _test_runup_extends_last_turn() -> void:
	var a := _load("10.3", [1, 1])
	var prof = a.profile
	check("10.3 nominal lastTurn = 13 (3 run-up + 10 war)", int(a.scenario.get("lastTurn", 0)), 13)
	check("10.3 opens in Run-Up", str(prof.get("mode")), "runup")
	var second := str(prof._second_side())
	# 把回合推到名义末回合 13（紧张度 0 档掷 1 → 不变），从这儿走真正的 end_phase → _end_player_turn。
	a.turn = 13
	prof.runup_turn = 13
	prof.tension = 0
	var seq: Array = a.phase_sequence(second)
	a.active_side = second
	a.phase = int(seq[seq.size() - 1])
	a.begin_phase()
	a.end_phase()
	check("1.2a run-up round 13 is not the end of the game", bool(a.game_over), false)
	check("1.2a the turn advances to 14 in run-up", int(a.turn), 14)
	check("1.2a still in run-up after the tension roll", str(prof.get("mode")), "runup")
	check("1.2a tension roll 1 at level 0 keeps tension", int(prof.tension), 0)
	check("1.2a lastTurn moved with the run-up (13 + 1 + 10)", int(a.scenario.get("lastTurn", 0)), 24)


# ---------------------------------------------------------------- 6.0c 无战斗 / 无突袭
func _test_runup_no_overrun() -> void:
	var a := _load("10.1")
	_into_movement(a)
	var uid := ""
	for raw in a.unit_state:
		var u := str(raw)
		if a.unit_side(u) == "nato" and a.is_alive(u) \
				and bool(a.unit_def(u).get("exploit", false)):
			uid = u
			break
	check_true("10.1 has a NATO exploit unit", uid != "")
	if uid == "":
		return
	check("6.0c Run-Up forbids Overrun", bool(a.profile.unit_overrun_allowed(a, uid)), false)
	check("6.0c Run-Up yields no Overrun targets", a.overrun_targets_for(uid), [])
	a.profile.mode = "war"
	check("war restores Overrun permission", bool(a.profile.unit_overrun_allowed(a, uid)), true)


# ---------------------------------------------------------------- 快照
func _test_snapshot() -> void:
	var a := _load("10.1", [5])
	_into_movement(a)
	var mod = a.profile.runup_module()
	var pick := _movable(a, "nato")
	if not pick.is_empty():
		a.move_unit(str(pick[0]), str(pick[2]))
	var before: Dictionary = a.profile.capture_work_state()
	var open_before := str(mod.open_hex)
	var members_before: Dictionary = (mod.stack_units as Dictionary).duplicate()
	check_true("snapshot carries the open stack members", not members_before.is_empty())
	mod.begin_phase(a)
	check("begin phase clears the open stack", str(mod.open_hex), "")
	check("begin phase clears the stack members", mod.stack_units.size(), 0)
	a.profile.restore_work_state(before)
	check("snapshot restores the open stack", str(mod.open_hex), open_before)
	check("snapshot restores the open stack members", mod.stack_units, members_before)


## PVE：简单 AI 在 Run-Up 移动阶段也只能逐堆走 + 掷续掷骰（不是内置 AI 对打回归）。
func _test_ai_runup() -> void:
	var a := _load("10.1", [5, 6, 4, 3, 2, 1])
	_into_movement(a)
	var mod = a.profile.runup_module()
	var ai = SimpleAI.new()
	ai.setup(a, "nato")
	ai.begin_half_turn()
	var acted := 0
	for i in range(80):
		var r: Dictionary = ai.step()
		if bool(r.get("acted", false)):
			acted += 1
		if bool(mod.done):
			break
	check_true("AI acts in the run-up movement phase", acted > 0)
	check_true("AI rolls the continuation die", (mod.rolls as Array).size() > 0)
	# AI 不许自己把整方一次走完：阶段结束时一定只剩「还没开堆」或「已结束」。
	check_true("AI leaves no half-open stack behind",
		str(mod.open_hex) == "" or bool(mod.pending_roll) or bool(mod.done))
	if bool(mod.done):
		var blocked_all := true
		for raw in a.unit_state:
			var u := str(raw)
			if a.unit_side(u) != "nato" or not a.is_alive(u):
				continue
			if str(a.movement_block_reason(u)) != "runup_done":
				blocked_all = false
		check_true("a done phase blocks every stack", blocked_all)


# ------------------------------------------------- 6.0c 印面线取表（含重合段）
## 库一条格边只能存一个 border_class，但印面上同一段可以两条线都画：北段易北河
## 42.15|42.16 / 42.16|43.16 / 43.16|43.17 被归成接触线却有刺网墨；43.17|44.16 被归成
## 铁幕却也有亮红接触线。导入按「本线墨量 ≥ 10」把重合段补回各自那条线（不按国别推阵营、
## 不按水类过滤，故铁幕表里保留那 3 条 sealine 格边）。这里核的就是「按线来」的结果。
func _test_curtain_line_sets() -> void:
	var c := _load("10.3")
	var p3: Dictionary = c.profile.runup_module().params
	var edges3: Array = p3.get("curtainEdges", [])
	check("10.3 curtain keeps the printed Iron Curtain edges (border_classes)", edges3.size(), 153)
	check("10.3 records the coincident segments", (p3.get("curtainOverlap", []) as Array),
		["15.8|16.8", "42.15|42.16", "42.16|43.16", "43.16|43.17"])
	var wp := _side_uid(c, "wp")
	var nato := _side_uid(c, "nato")
	check_true("10.3 has units of both sides", wp != "" and nato != "")
	# 重合段（归成接触线，但印面有刺网）：战后照样拦。15.8|16.8 是林茨—布拉格一线
	# 奥捷边上的重合段（刺网带与亮红接触线同压一格边），它隔离着维也纳。
	for g in ["15.8|16.8", "42.15|42.16", "42.16|43.16", "43.16|43.17"]:
		var kv := str(g)
		var pr: PackedStringArray = kv.split("|")
		check("6.0c 1962: %s is on the printed Iron Curtain" % kv,
			bool(c.profile.runup_module().crosses_curtain(c, str(pr[0]), str(pr[1]))), true)
		check("6.0c 1962: WP cannot step across %s" % kv,
			bool(c.profile.move_step_allowed(c, wp, str(pr[0]), str(pr[1]))), false)
		check("6.0c 1962: nor the other way across %s" % kv,
			bool(c.profile.move_step_allowed(c, wp, str(pr[1]), str(pr[0]))), false)
		check("6.0c 1962: NATO cannot cross %s either" % kv,
			bool(c.profile.move_step_allowed(c, nato, str(pr[1]), str(pr[0]))), false)
	# 只在接触线上、没有刺网墨的段在战后不挡（26.13|27.13 捷克斯洛伐克—东德）。
	check("6.0c 1962: a contact-line-only edge is walkable",
		bool(c.profile.move_step_allowed(c, wp, "26.13", "27.13")), true)
	# 印面没画刺网的国界（南斯拉夫—意大利/奥地利）不因「跨阵营」被封。
	for g in [["1.14", "1.15"], ["2.13", "2.14"], ["3.14", "3.15"], ["4.4", "5.5"], ["3.11", "4.11"]]:
		check("6.0c leaves the Yugoslav-Italian/Austrian border open at %s|%s" % [g[0], g[1]],
			bool(c.profile.move_step_allowed(c, wp, str(g[0]), str(g[1]))), true)
	# 开战即解除（3.1d-2 "not until the first War Turn"）。
	c.profile.mode = "war"
	check("6.0c curtain guard ends with the War Outbreak Turn",
		bool(c.profile.move_step_allowed(c, wp, "42.15", "42.16")), true)
	c.profile.mode = "runup"
	# 1945 两本按接触线判：铁幕线在 43.17|44.16 与接触线重合，故进本表；纯铁幕段（46.16|46.17）不拦。
	var a45 := _load("10.1")
	var p1: Dictionary = a45.profile.runup_module().params
	var edges1: Array = p1.get("curtainEdges", [])
	check("10.1 curtain keeps the printed contact-line edges (border_classes)", edges1.size(), 106)
	check("10.1 records the multi-line segments", (p1.get("curtainOverlap", []) as Array),
		["15.8|16.8", "2.10|3.10", "2.9|3.10", "26.13|27.13", "3.10|3.9",
			"42.15|42.16", "42.16|43.16", "43.16|43.17", "43.17|44.16"])
	var wp45 := _side_uid(a45, "wp")
	var nato45 := _side_uid(a45, "nato")
	check("1945 blocks the contact segment shared with the Iron Curtain",
		bool(a45.profile.move_step_allowed(a45, wp45, "43.17", "44.16")), false)
	check("1945 blocks it for the Western Allies too",
		bool(a45.profile.move_step_allowed(a45, nato45, "44.16", "43.17")), false)
	check("1945 does not block an Iron-Curtain-only edge (46.16|46.17)",
		bool(a45.profile.move_step_allowed(a45, wp45, "46.16", "46.17")), true)


## 数据级回归网：战后各本的格挡表 = 铁幕类 ∪ 重合段，且不漏「接触线类但印面有刺网」的段；
## 也不允许表里混进 national 类的普通国界（那是 3.1f 的活，不是 6.0c）。
func _test_curtain_line_sweep() -> void:
	for sid in ["10.3", "10.4", "10.5", "10.6", "10.7", "10.8"]:
		var gs := _load(sid)
		var p: Dictionary = gs.profile.runup_module().params
		var edges: Array = p.get("curtainEdges", [])
		var leaked: Array = []
		var wp := _side_uid(gs, "wp")
		for g in edges:
			var kv := str(g)
			var pr := kv.split("|")
			if pr.size() != 2:
				continue
			var kind := str(gs.edge_kind(str(pr[0]), str(pr[1]))).to_lower()
			if kind.contains("border_national") and not kind.contains("border_iron_curtain") \
					and not kind.contains("border_loc_1945"):
				leaked.append(kv)
			if wp != "" and bool(gs.profile.move_step_allowed(gs, wp, str(pr[0]), str(pr[1]))):
				leaked.append("step:" + kv)
		check("%s: curtain table carries no plain national border / no legal WP step" % sid, leaked, [])


func _init() -> void:
	_test_params()
	_test_reinf_turns()
	_test_double_ma()
	_test_no_zoc()
	_test_stack_gating()
	_test_stack_followup()
	_test_merge_after_roll()
	_test_declare_gate()
	_test_again_full_ma()
	_test_done_and_phase_guards()
	_test_continuation()
	_test_unstopped_mover_guard()
	_test_assembly()
	_test_curtain()
	_test_curtain_line_sets()
	_test_curtain_line_sweep()
	_test_national_borders()
	_test_autobahn_breaks()
	_test_outbreak()
	_test_runup_extends_last_turn()
	_test_runup_no_overrun()
	_test_snapshot()
	_test_ai_runup()
	print("IC RUNUP  pass=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)

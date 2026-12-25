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
	check("10.3 is a war scenario", str(c.profile.get("mode")), "war")
	check("10.3 run-up params empty", c.profile.runup_module().params, {})
	# R3：Run-Up 回合序是增援在前、移动在后。
	var seq: Array = a.profile.phase_order("nato")
	check("run-up order reinforcement first", [str(seq[0]), str(seq[1])], ["reinforcement", "movement"])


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
		var rn: Dictionary = b2.profile.runup_finish_stack(b2)
		check("4.3e 10.2 nato ends on a roll of 2", bool(rn.get("ended", false)), true)
	var c := _load("10.2", [4])
	c.active_side = "nato"
	_into_movement(c)
	var pickc := _movable(c, "nato")
	if not pickc.is_empty():
		c.move_unit(str(pickc[0]), str(pickc[2]))
		var rc: Dictionary = c.profile.runup_finish_stack(c)
		check("4.3e 10.2 nato rolls 4 and continues", bool(rc.get("ended", false)), false)
		check_true("the phase stays open", not bool(c.profile.runup_module().done))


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


# ---------------------------------------------------------------- 6.0c 铁幕国界
func _test_curtain() -> void:
	var a := _load("10.1")
	var mod = a.profile.runup_module()
	check("no curtain data in the pack yet", bool(mod.has_curtain_data()), false)
	var pick := _movable(a, "nato")
	check_true("a step exists", not pick.is_empty())
	if pick.is_empty():
		return
	var uid := str(pick[0])
	var start := str(pick[1])
	var dest := str(pick[2])
	check_true("without data a step is allowed", bool(a.profile.move_step_allowed(a, uid, start, dest)))
	# 剧本数据给出铁幕格边之后就必须挡住（数据入库即生效，不用改代码）。
	a.scenario["runUp"]["curtainEdges"] = ["%s|%s" % [start, dest]]
	mod.setup(a)
	check("curtain data loads", bool(mod.has_curtain_data()), true)
	check("6.0c blocks crossing the Iron Curtain", bool(a.profile.move_step_allowed(a, uid, start, dest)), false)
	check_true("the reverse crossing is blocked too", not bool(a.profile.move_step_allowed(a, uid, dest, start)))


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
	# 6.1：张力 4 掷 6 → 5 档 → 立刻开战（跳过 Run-Up 回合末）。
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
	mod.begin_phase(a)
	check("begin phase clears the open stack", str(mod.open_hex), "")
	a.profile.restore_work_state(before)
	check("snapshot restores the open stack", str(mod.open_hex), open_before)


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


func _init() -> void:
	_test_params()
	_test_double_ma()
	_test_no_zoc()
	_test_stack_gating()
	_test_continuation()
	_test_assembly()
	_test_curtain()
	_test_outbreak()
	_test_snapshot()
	_test_ai_runup()
	print("IC RUNUP  pass=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)

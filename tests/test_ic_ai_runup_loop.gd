extends SceneTree

## 批次 70 回归：Run-Up（6.0e / 6.0f / 6.0g）里 AI 反复调度同一枚单位、在两三个格
## 之间原地打转的循环。症状（修复前，10.3 北约）：IC5712 在 22.28 ↔ 23.28 之间来回走，
## IC5740 在 34.31 → 35.31 → 35.32 → 34.31 三格里绕，阶段只能靠掷出 1 收尾。
## 断言：① 每一方的 Run-Up 都在有限步内收尾；② 同一枚不再回到走过的格（不打转）；
## ③ 确实发生了位移（不是靠「原地不动」蒙过去）。
## 运行：godot --headless --path . --script res://tests/test_ic_ai_runup_loop.gd

const WORK_ID := "iron-curtain"
const SIDS := ["10.3", "10.4", "10.5"]
const SEED := 20261226
const STEP_CAP := 400

var fails := 0
var passes := 0


func check(label: String, got, want) -> void:
	if got == want:
		passes += 1
		print("PASS  ", label)
	else:
		fails += 1
		print("FAIL  ", label, "  got=", got, " want=", want)


func check_true(label: String, cond: bool) -> void:
	check(label, cond, true)


func _positions(gs: GameState, side: String) -> Dictionary:
	var out := {}
	for raw in gs.unit_state:
		var uid := str(raw)
		if gs.unit_side(uid) != side or not gs.is_alive(uid):
			continue
		out[uid] = str(gs.unit_state[uid].get("hex", ""))
	return out


## 打一方的 Run-Up：返回 [步数, 位移次数, 是否回到走过的格, 同格最多到访次数]。
func _drive_runup(gs: GameState, side: String) -> Array:
	var ai := TacticalAI.new("veteran")
	ai.setup(gs, side)
	ai.begin_half_turn()
	var before := _positions(gs, side)
	var trail := {}
	var moves := 0
	var back_to_visited := false
	var worst := 0
	var steps := 0
	while steps < STEP_CAP:
		var r: Dictionary = ai.step()
		steps += 1
		var after := _positions(gs, side)
		for uid in after:
			var a := str(before.get(uid, ""))
			var b := str(after[uid])
			if a == "" or b == "" or a == b:
				continue
			moves += 1
			var seen: Dictionary = trail.get(uid, {})
			if seen.has(b):
				back_to_visited = true
				worst = maxi(worst, int(seen[b]) + 1)
			seen[b] = int(seen.get(b, 0)) + 1
			if not seen.has(a):
				seen[a] = 1
			trail[uid] = seen
		before = after
		if not bool(r.get("acted", false)):
			break
	return [steps, moves, back_to_visited, worst]


func _run_side(sid: String) -> void:
	var gs := GameState.new()
	var good: bool = gs.load_work(WORK_ID, sid, SEED)
	check_true("%s load" % sid, good)
	var p = gs.profile
	if str(p.mode) != "runup":
		print("SKIP  %s 没有 Run-Up（mode=%s）" % [sid, str(p.mode)])
		return
	# Run-Up 回合里空战等前置阶段先由状态机推进，落到移动阶段再打 AI
	var guard := 0
	while guard < 20 and str(p.mode) == "runup" and gs.phase != GameState.Phase.MOVEMENT:
		guard += 1
		gs.end_phase()
	# 一个回合里双方各有一次 Run-Up 移动阶段；最多看 4 个阶段够覆盖。
	for phase_i in 4:
		if str(p.mode) != "runup" or gs.game_over:
			break
		if gs.phase != GameState.Phase.MOVEMENT:
			gs.end_phase()
			var g2 := 0
			while g2 < 20 and str(p.mode) == "runup" and gs.phase != GameState.Phase.MOVEMENT:
				g2 += 1
				gs.end_phase()
		if gs.phase != GameState.Phase.MOVEMENT or str(p.mode) != "runup":
			break
		var side := str(gs.active_side)
		var res := _drive_runup(gs, side)
		print("INFO  %s 第%d个阶段 %s：步数=%d 位移=%d 回访=%s 最大重复=%d done=%s" % [
			sid, phase_i + 1, side, int(res[0]), int(res[1]), str(res[2]), int(res[3]),
			str(p.runup_module().done)])
		check_true("%s %s Run-Up 有限步收尾（%d 步）" % [sid, side, int(res[0])],
			int(res[0]) < STEP_CAP)
		check_true("%s %s Run-Up 有实际位移（%d 次）" % [sid, side, int(res[1])],
			int(res[1]) > 0)
		check_true("%s %s Run-Up 无原地打转" % [sid, side], not bool(res[2]))
		if int(res[0]) >= STEP_CAP:
			break
		gs.end_phase()


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	for sid in SIDS:
		_run_side(str(sid))
	print("IC AI RUNUP LOOP  pass=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)

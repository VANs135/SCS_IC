extends SceneTree

## 铁幕 AI 批处理回归：pump_ai_batch 在时间预算内连走多步，只产出一次消息，
## 状态/序号与落盘一致；无错误、不停表。
const SessionScript = preload("res://scripts/net/match_session.gd")

var pass_n := 0
var fail_n := 0


func _init() -> void:
	call_deferred("_run")


func check(label: String, got, want) -> void:
	if got == want:
		pass_n += 1
		print("PASS  ", label)
	else:
		fail_n += 1
		print("FAIL  ", label, "  got=", str(got), " want=", str(want))


func _run() -> void:
	var gs := GameState.new()
	check("载入铁幕 10.1", gs.load_work("iron-curtain", "10.1", 4242), true)
	gs.finish_reinforcement_decisions()
	gs.finish_reinforcement_decisions()
	var ai_side := str(gs.active_side)
	var human_side := str(gs.other_side(ai_side))
	var s = SessionScript.new()
	var sr: Dictionary = s.setup_new(gs, {"a": human_side}, null,
		"iron-curtain", "10.1", {ai_side: "recruit"})
	check("PVE 会话建立", bool(sr.get("ok", false)), true)
	var seq0 := int(s.seq)
	var any_steps := 0
	var batches := 0
	for i in 6:
		if str(gs.active_side) != ai_side or bool(gs.game_over):
			break
		var r: Dictionary = s.pump_ai_batch(6, 32)
		if not bool(r.get("ok", false)):
			print("  DEBUG batch err ", r)
			fail_n += 1
			break
		if not bool(r.get("acted", false)):
			break
		batches += 1
		var steps := int(r.get("steps", 0))
		any_steps += steps
		check("第 %d 批产生一条提交" % batches,
			(r.get("messages", {}) as Dictionary).has("a"), true)
		check("第 %d 批整批只推进一次序号" % batches,
			int(s.seq), seq0 + batches)
		check("第 %d 批消息为对象" % batches,
			(r.get("messages", {}) as Dictionary).get("a", {}) is Dictionary, true)
	check("AI 批处理有实际步进", any_steps > 0, true)
	check("AI 批处理产生提交", batches > 0, true)
	print("\nIC AI BATCH  pass=%d fail=%d steps=%d batches=%d" % [
		pass_n, fail_n, any_steps, batches])
	quit(0 if fail_n == 0 else 1)

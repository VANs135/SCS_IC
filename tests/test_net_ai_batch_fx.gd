extends SceneTree

## 联机 PVE AI 批处理特效回归：批内多拍产生的 fx_event 必须合并到批末同一条
## committed 的 fx 列表里下发给客机，不能被每拍清空或最后的等待拍清成空。

const SessionScript = preload("res://scripts/net/match_session.gd")

var pass_n := 0
var fail_n := 0


class FakeAi:
	extends RefCounted
	var st: GameState = null
	var n := 0
	var pending_move: Dictionary = {}
	var pending_combat: Dictionary = {}

	func begin_half_turn() -> void:
		pass

	func step() -> Dictionary:
		n += 1
		if n <= 3:
			st.fx_event.emit("move", {"uid": "probe_%d" % n,
				"path": ["1.1", "1.2"], "group": ["probe_%d" % n], "step": 0.05})
			return {"acted": true}
		return {"waiting": true}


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
	var st := GameState.new()
	st.load_work("iron-curtain", "10.3", 20261228)
	st.setup_active = false
	st.finish_reinforcement_decisions()
	st.phase = GameState.Phase.MOVEMENT
	st.turn = 1
	st.active_side = "nato"
	var s = SessionScript.new()
	var sr: Dictionary = s.setup_new(st, {"b": "wp"}, null,
		"iron-curtain", "10.3", {"nato": "normal"})
	check("AI 批处理会话建立", bool(sr.get("ok", false)), true)
	var fake := FakeAi.new()
	fake.st = st
	s._ai["nato"] = fake
	var r: Dictionary = s.pump_ai_batch(2000, 10)
	check("AI 批处理执行 3 拍", int(r.get("steps", -1)), 3)
	var msgs: Dictionary = r.get("messages", {})
	var msg: Dictionary = msgs.get("b", {})
	var fx: Array = msg.get("fx", [])
	check("AI 批处理 fx 合并下发条数", fx.size(), 3)
	var uids: Array = []
	for raw in fx:
		if raw is Dictionary:
			uids.append(str((raw.get("payload", {}) as Dictionary).get("uid", "")))
	check("AI 批处理 fx 保持拍序", uids, ["probe_1", "probe_2", "probe_3"])
	print("\nAI BATCH FX  PASS=%d  FAIL=%d" % [pass_n, fail_n])
	quit(0 if fail_n == 0 else 1)

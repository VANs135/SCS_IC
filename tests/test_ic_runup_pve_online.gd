extends SceneTree

## 联机 PVE 铁幕 Run-Up：玩家执华约宣布结束调度后，北约 AI 必须在有限拍内
## 完成自己的调度并把行动权交回华约，不能一步步把房主主线程卡死。

const Session = preload("res://scripts/net/match_session.gd")
const Proto = preload("res://scripts/net/protocol.gd")

var fails := 0
var _cmd := 0


func check(label: String, got, want) -> void:
	if got == want:
		print("PASS  ", label)
	else:
		fails += 1
		print("FAIL  ", label, "  got=", str(got), " want=", str(want))


func _init() -> void:
	call_deferred("_run")


func _send(sess, seat: String, kind: String, payload: Dictionary) -> Dictionary:
	_cmd += 1
	return sess.submit(Proto.make_command(seat, "rpve-%06d" % _cmd, int(sess.seq), kind, payload))


func _run() -> void:
	for sid in ["10.4", "10.5", "10.7"]:
		var gs := GameState.new()
		gs.load_work("iron-curtain", sid, 20261226)
		gs.finish_reinforcement_decisions()
		gs.finish_reinforcement_decisions()
		var sess = Session.new()
		var sr: Dictionary = sess.setup_new(gs, {"a": "wp"}, null, "iron-curtain", sid, {"nato": "veteran"})
		check(sid + " 联机 PVE 会话建立", bool(sr.get("ok", false)), true)
		var r: Dictionary = _send(sess, "a", "ic_action", {"op": "runup_end"})
		check(sid + " 华约宣布调度结束", bool(r.get("ok", false)), true)
		check(sid + " 行动权交给北约 AI", str(gs.active_side), "nato")
		var beats := 0
		var steps := 0
		var err := ""
		var stalled := false
		var max_beat_ms := 0
		while beats < 40 and str(gs.active_side) == "nato" and str(gs.profile.mode) == "runup" and not gs.game_over:
			var t0 := Time.get_ticks_msec()
			var b: Dictionary = sess.pump_ai_batch(12, 64)
			max_beat_ms = maxi(max_beat_ms, Time.get_ticks_msec() - t0)
			beats += 1
			if not bool(b.get("ok", false)):
				err = str(b.get("detail", ""))
				stalled = true
				break
			if not bool(b.get("acted", false)):
				break
			steps += int(b.get("steps", 1))
		check(sid + " 北约 AI 调度在有限拍内完成", str(gs.active_side), "wp")
		check(sid + " 未报 AI 停表", stalled, false)
		check(sid + " 无错误详情", err, "")
		check(sid + " 有实际调度动作", steps > 0, true)
		check(sid + " 拍数受控", beats <= 40, true)
		check(sid + " 进入下一回合华约增援", str(gs.phase_key()), "reinforcement")
		check(sid + " 回合推进到第 2 回合", int(gs.turn), 2)
		print("INFO  ", sid, " beats=", beats, " steps=", steps, " max_beat_ms=", max_beat_ms)
	print("IC RUNUP PVE ONLINE  pass=", fails == 0, " fails=", fails)
	quit(0 if fails == 0 else 1)

extends SceneTree

## 铁幕联机 PVE 2.3b 回归：
## 人类席在 AI 回合开头拿到特殊资产到货待选时，必须能通过联机命令
## special_batch 提交「入盒 / 地面增援」；否则人类无法点掉 2.3b 闸门，
## AI 停在 phase_end_block 上，整局卡死。协议白名单与载荷字段也要放行。

const Proto = preload("res://scripts/net/protocol.gd")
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
	check("铁幕 10.5 载入", gs.load_work("iron-curtain", "10.5", 20261226), true)
	gs.setup_active = false
	gs.finish_reinforcement_decisions()
	var prof = gs.profile
	prof.mode = "war"
	prof.war_turn = 2
	gs.active_side = "wp"
	prof.on_turn_begin(gs)
	gs.phase = GameState.Phase.AIR_WAR
	check("2.3b 人类侧出现到货待选", prof.special_pending_for("nato").is_empty(), false)

	var session = SessionScript.new()
	var sr: Dictionary = session.setup_new(gs, {"a": "nato"}, null,
		"iron-curtain", "10.5", {"wp": "recruit"})
	check("联机 PVE 开局", bool(sr.get("ok", false)), true)
	check("AI 侧待选已由裁判默认落账", prof.special_pending_for("wp").is_empty(), true)
	check("人类侧待选保留", prof.special_pending_for("nato").is_empty(), false)

	var uids: Array = []
	for u in prof.special_pending_units("nato"):
		uids.append(str((u as Dictionary).get("unitId", "")))
	check("能取到人类待选算子", uids.is_empty(), false)
	var payload := {"op": "special_batch", "uids": uids, "choice": "box"}
	check("协议放行 special_batch", bool(Proto.validate_payload("ic_action", payload).get("ok", false)), true)
	var msg: Dictionary = Proto.make_command("a", Proto.new_command_id(), int(session.seq),
		"ic_action", payload)
	var r: Dictionary = session.submit(msg)
	check("人类提交 2.3b 批次被接受", bool(r.get("ok", false)), true)
	check("人类待选被清空", prof.special_pending_for("nato").is_empty(), true)
	check("phase_end_block 不再被 2.3b 拦", str(prof.phase_end_block(gs)).contains("2.3b"), false)
	outcome()


func outcome() -> void:
	print("IC NET SPECIAL BATCH  PASS=%d  FAIL=%d" % [pass_n, fail_n])
	quit(0 if fail_n == 0 else 1)

extends SceneTree

## 铁幕联机 PVE 战损容量回归（8.0c）：
## AI 战损选择与 Flow 裁判同口径按容量封顶，避免超容战果让 AI 停表。

const SessionScript = preload("res://scripts/net/match_session.gd")
const Flow = preload("res://scripts/core/decision_flow.gd")

var pass_n := 0
var fail_n := 0


class FakeState:
	extends RefCounted

	func is_alive(uid: String) -> bool:
		return uid == "U1"

	func loss_capacity(uid: String) -> int:
		return 1 if uid == "U1" else 0

	func loss_candidates(ids: Array, _kind: String, assigned: Dictionary) -> Array:
		var out: Array = []
		for raw in ids:
			var uid := str(raw)
			if is_alive(uid) and int(assigned.get(uid, 0)) < loss_capacity(uid):
				out.append(uid)
		return out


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
	var session = SessionScript.new()
	session.state = FakeState.new()
	session.combat = {"d": {"defender_ids": ["U1"]}}
	var options := {
		"loss": 2, "retreat": 0, "capacity": 1,
		"units": [{"uid": "U1", "capacity": 1}],
	}
	var choice: Dictionary = session._ai_combat_loss_choice({"stage": "def"}, options)
	check("AI 战损选择不失败", bool(choice.get("_fail", false)), false)
	check("AI 按容量只吃 1 点", (choice.get("units", []) as Array).size(), 1)
	# 7.2a 点名名单仍优先生效。
	var forced_choice: Dictionary = session._ai_combat_loss_choice({"stage": "def"},
		{"loss": 1, "retreat": 0, "capacity": 1, "forced": ["U1"],
			"units": [{"uid": "U1", "capacity": 1}]})
	check("点名战损直接按名单", forced_choice.get("units", []), ["U1"])
	print("IC PVE COMBAT LOSS CAP  PASS=%d  FAIL=%d" % [pass_n, fail_n])
	quit(0 if fail_n == 0 else 1)

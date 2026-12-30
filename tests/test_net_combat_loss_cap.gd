extends SceneTree

## 铁幕联机战损容量回归（8.0c）：
## D3r2 打 2 步守军时结果要 3 点损失 + 退 2 格；守方最多只能吃 2 点，
## 超出承受能力的 1 点按 8.0c 忽略。客机按容量点 2 下确认后，裁判必须接受，
## 不能因为 units.size()==2 != loss+retreat-steps==3 而拒绝。
##
## 运行：godot --headless --path . --script tests/test_net_combat_loss_cap.gd

const Flow = preload("res://scripts/core/decision_flow.gd")

var pass_n := 0
var fail_n := 0


class FakeState:
	extends RefCounted
	var alive := true
	var applied_stage := ""

	func is_alive(_uid: String) -> bool:
		return alive

	func loss_capacity(_uid: String) -> int:
		return 2 if alive else 0

	func loss_candidates(ids: Array, _kind: String, assigned: Dictionary) -> Array:
		var out: Array = []
		for uid in ids:
			if int(assigned.get(str(uid), 0)) < loss_capacity(str(uid)):
				out.append(str(uid))
		return out

	func apply_combat_side(_d: Dictionary, stage: String, _plan: Dictionary) -> void:
		applied_stage = stage
		alive = false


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
	var st := FakeState.new()
	var d := {
		"ok": true, "target": "A.10.7",
		"defender_ids": ["C030"], "attacker_ids": [],
		"def_loss": 3, "def_retreat": 2,
		"atk_loss": 0, "atk_retreat": 0, "overrun": false,
	}
	var combat := {"d": d, "stage": Flow.ST_DEF_LOSS, "plan": {}}
	var decision := {
		"kind": Flow.K_COMBAT_LOSS,
		"stage": "def",
		"owner": "axis",
		"options": {
			"loss": 3, "retreat": 2, "capacity": 2,
			"units": [{"uid": "C030", "name": "C030", "capacity": 2}],
		},
	}
	var choice := {"units": ["C030", "C030"], "steps": 2}
	var r: Dictionary = Flow.apply_answer(st, combat, decision, choice)
	check("8.0c 超容损失被接受", bool(r.get("ok", false)), true)
	check("守方按容量吃满 2 点", st.applied_stage, "def")
	check("战斗离开守方损失阶段", str(combat.get("stage", "")), Flow.ST_DEF_RETREAT)

	print("COMBAT LOSS CAP  PASS=%d  FAIL=%d" % [pass_n, fail_n])
	quit(0 if fail_n == 0 else 1)

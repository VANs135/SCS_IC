class_name NetCaps
extends RefCounted

## 联机作品能力表。
##
## SCS_IC 只带 Iron Curtain 一本。铁幕专规动作（Run-Up / 空战 / 特种弹药 / 登陆 / 选项）
## 已接入裁判命令（`ic_action`）并通过 `workState` 视图镜像下发到客机。


## 返回 {ok, reason}。reason 直接给大厅/等待室显示，不写内部错误码。
static func scenario_gate(work_id: String, _scenario_id: String) -> Dictionary:
	if work_id == "iron-curtain":
		return {"ok": true, "reason": ""}
	return {"ok": false, "reason": "该作品未开放联机"}


static func work_has_open_scenario(work_id: String, scenarios: Array) -> bool:
	for raw in scenarios:
		if not raw is Dictionary:
			continue
		var s: Dictionary = raw
		if not bool(s.get("playable", false)):
			continue
		if bool(scenario_gate(work_id, str(s.get("id", ""))).get("ok", false)):
			return true
	return false
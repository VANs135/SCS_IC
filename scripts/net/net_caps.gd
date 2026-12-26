class_name NetCaps
extends RefCounted

## 联机作品能力表。
##
## SCS_IC 只带 Iron Curtain 一本：没有空投规划 / 历史空降那套联机流程。
## 铁幕专规的 Run-Up / 空战 / 核化武 / 登陆 / 选项等动作尚未接入裁判命令协议，
## 联机下客户端会直接改本地 state 导致不同步；在协议补齐前关闭联机入口，仅保留单机。

const IC_NET_CLOSED_REASON := "铁幕专规动作（Run-Up/空战/核化武/登陆/选项）尚未接入联机裁判命令，当前仅支持单机。"


## 返回 {ok, reason}。reason 直接给大厅/等待室显示，不写内部错误码。
static func scenario_gate(work_id: String, _scenario_id: String) -> Dictionary:
	if work_id == "iron-curtain":
		return {"ok": false, "reason": IC_NET_CLOSED_REASON}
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
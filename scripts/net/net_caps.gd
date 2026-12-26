class_name NetCaps
extends RefCounted

## 联机作品能力表。
##
## SCS_IC 只带 Iron Curtain 一本：IC 没有空投规划 / 历史空降那套联机流程，
## air_mode 恒为空；剧本门禁也不再按作品过滤（旧四作 5.1–5.12 的门禁已随作品一起移走）。
## 下面两个 AIR_* 常量只是壳层旧分支里的恒假比较值，air_mode 永不返回它们。

const AIR_NONE := ""
const AIR_FJ_PLANNING := "fj_planning"
const AIR_INS_HISTORICAL := "ins_historical"


static func air_mode(_work_id: String) -> String:
	return AIR_NONE


## 返回 {ok, reason}。reason 直接给大厅/等待室显示，不写内部错误码。
static func scenario_gate(_work_id: String, _scenario_id: String) -> Dictionary:
	return {"ok": true, "reason": ""}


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
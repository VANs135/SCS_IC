extends SceneTree

## Iron Curtain 10.1 / 10.2 / 10.6 / 10.8 cityPoints victory acceptance:
## 原文 “win by occupying 6 of 11 / 10 city hexes (each city hex counts as one point)
## at the end of the scenario” → 按实际单位逐格计，不按 control，不要求同一城市全占。
## 运行：godot --headless --path . --script res://tests/test_ic_citypoints.gd

const WORK_ID := "iron-curtain"
const SIDS := ["10.1", "10.2", "10.6", "10.8"]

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


func _load(sid: String) -> GameState:
	var gs := GameState.new()
	var good: bool = gs.load_work(WORK_ID, sid)
	check_true("load " + sid, good)
	return gs


func _put_units(gs: GameState, side: String, hexes: Array) -> int:
	var avail: Array = []
	for uid in gs.unit_state:
		var u := str(uid)
		if gs.is_alive(u) and gs.unit_side(u) == side:
			avail.append(u)
	if avail.size() < hexes.size():
		return -1
	for i in hexes.size():
		gs.unit_state[str(avail[i])]["hex"] = str(hexes[i])
	return hexes.size()


func _winner_side(sid: String) -> String:
	return "wp" if sid == "10.2" else "nato"


func _all_city_hexes(gs: GameState) -> Array:
	var out: Array = []
	for loc in gs.scenario.get("victory", {}).get("locations", []):
		for hx in loc.get("hexes", []):
			out.append(str(hx))
	return out


func _test_baseline_and_control_only() -> void:
	for sid in SIDS:
		var gs := _load(sid)
		var v0: Dictionary = gs.profile.compute_vp(gs)
		check(sid + " baseline vp 0", int(v0.get("vp", -1)), 0)
		check(sid + " live readout has no final result before game over", v0.has("result"), false)
		check(sid + " live readout has no final summary before game over", v0.has("summary"), false)
		# 只改 control、不放单位 → 不算「occupying」
		for hx in _all_city_hexes(gs):
			gs.set_control(str(hx), _winner_side(sid))
		var v1: Dictionary = gs.profile.compute_vp(gs)
		check(sid + " control only does not count as occupying", int(v1.get("vp", -1)), 0)


func _test_101_partial_berlin() -> void:
	var gs := _load("10.1")
	# 柏林只占 3/4 格（38.10 空）→ 逐格计 3 分，不再要求整座城市全占。
	var n := _put_units(gs, "nato", ["39.10", "39.11", "38.9", "30.9", "24.7", "37.1"])
	check("10.1 placed 6 NATO units", n, 6)
	var v: Dictionary = gs.profile.compute_vp(gs)
	check("10.1 partial Berlin + 3 other hexes = 6", int(v.get("vp", -1)), 6)
	var details: Array = v.get("details", [])
	check_true("10.1 detail Berlin +3", details.has("Berlin +3"))
	check_true("10.1 detail Dresden +1", details.has("Dresden +1"))
	check_true("10.1 detail Prague +1", details.has("Prague +1"))
	check_true("10.1 detail Poznań +1", details.has("Poznań +1"))
	check("10.1 need 6", int(v.get("need", 0)), 6)
	check("10.1 of 11", int(v.get("of", 0)), 11)
	# 柏林全占 4 + 另外 2 格 = 6
	var gs2 := _load("10.1")
	_put_units(gs2, "nato", ["39.10", "39.11", "38.9", "38.10", "12.3", "13.3"])
	var v2: Dictionary = gs2.profile.compute_vp(gs2)
	check("10.1 full Berlin (4) + Vienna (2) = 6", int(v2.get("vp", -1)), 6)
	# 跨城的单格也只算自己那一格：柏林 2 + 布拉格 1 + 维也纳 1 + 3 个单格 = 7
	var gs3 := _load("10.1")
	_put_units(gs3, "nato", ["39.10", "39.11", "24.7", "12.3", "30.9", "37.1", "34.7"])
	var v3: Dictionary = gs3.profile.compute_vp(gs3)
	check("10.1 seven individual hexes = 7", int(v3.get("vp", -1)), 7)


func _test_102_soviets_occupy() -> void:
	var gs := _load("10.2")
	# 苏军在 Hamburg 两格 + Hannover + Essen + Düsseldorf + Dortmund = 6
	var n := _put_units(gs, "wp", ["46.19", "46.20", "39.22", "35.31", "34.31", "35.29"])
	check("10.2 placed 6 WP units", n, 6)
	var v: Dictionary = gs.profile.compute_vp(gs)
	check("10.2 WP occupying 6 city hexes = 6", int(v.get("vp", -1)), 6)
	var details: Array = v.get("details", [])
	check_true("10.2 detail Hamburg +2", details.has("Hamburg +2"))
	# 换成 NATO 单位占这些格（winner=Soviets）→ 不算苏军分
	var gs2 := _load("10.2")
	_put_units(gs2, "nato", ["46.19", "46.20", "39.22", "35.31", "34.31", "35.29"])
	var v2: Dictionary = gs2.profile.compute_vp(gs2)
	check("10.2 NATO units do not count for Soviets", int(v2.get("vp", -1)), 0)


func _test_106_108_nato() -> void:
	for sid in ["10.6", "10.8"]:
		var gs := _load(sid)
		# East Berlin 1 格 + Leipzig 2 格 + Dresden + Rostock + Prague 1 格 = 6
		var n := _put_units(gs, "nato", ["39.10", "32.13", "32.14", "30.9", "48.13", "24.7"])
		check(sid + " placed 6 NATO units", n, 6)
		var v: Dictionary = gs.profile.compute_vp(gs)
		check(sid + " NATO occupying 6 city hexes = 6", int(v.get("vp", -1)), 6)
		var details: Array = v.get("details", [])
		check_true(sid + " detail Leipzig +2", details.has("Leipzig +2"))
		check_true(sid + " detail East Berlin +1 (partial)", details.has("East Berlin +1"))
		# WP 占着不算 NATO 的 occupying
		var gs2 := _load(sid)
		_put_units(gs2, "wp", ["39.10", "32.13", "32.14", "30.9", "48.13", "24.7"])
		var v2: Dictionary = gs2.profile.compute_vp(gs2)
		check(sid + " WP units do not count for NATO", int(v2.get("vp", -1)), 0)


func _test_final_verdicts() -> void:
	# 10.1：NATO 占满 6/11 → 北约胜，终局摘要给出占格、达标线与胜方
	var gs := _load("10.1")
	check("10.1 live vp_summary says 进行中", gs.vp_summary(), "进行中")
	_put_units(gs, "nato", ["39.10", "39.11", "38.9", "38.10", "12.3", "13.3"])
	gs.game_over = true
	var v: Dictionary = gs.profile.compute_vp(gs)
	check("10.1 final winner_side nato", str(v.get("winner_side", "")), "nato")
	check_true("10.1 result announces 北约胜", str(v.get("result", "")).contains("北约胜"))
	check_true("10.1 result shows 6/11 and need 6",
		str(v.get("result", "")).contains("6/11") and str(v.get("result", "")).contains("需 6"))
	check_true("10.1 summary shows VP 6", str(v.get("summary", "")).contains("VP 6"))
	var s1: String = gs.vp_summary()
	check_true("10.1 vp_summary announces winner + 6/11", s1.contains("北约胜") and s1.contains("6/11"))
	check_true("10.1 vp_summary keeps details", s1.contains("Berlin +4"))
	# 10.1：只占 5/11 → 未达标，华约胜
	var gs2 := _load("10.1")
	_put_units(gs2, "nato", ["39.10", "39.11", "38.9", "38.10", "12.3"])
	gs2.game_over = true
	var v2: Dictionary = gs2.profile.compute_vp(gs2)
	check("10.1 below need: winner_side wp", str(v2.get("winner_side", "")), "wp")
	check_true("10.1 below need: 华约胜 with 5/11",
		str(v2.get("result", "")).contains("华约胜")
		and str(v2.get("result", "")).contains("5/11")
		and str(v2.get("result", "")).contains("需 6"))
	check_true("10.1 below need: vp_summary announces 华约胜", gs2.vp_summary().contains("华约胜"))
	# 10.2：苏军占 6/10 → 华约胜；只占 5/10 → 北约胜
	var gs3 := _load("10.2")
	_put_units(gs3, "wp", ["46.19", "46.20", "39.22", "35.31", "34.31", "35.29"])
	gs3.game_over = true
	var v3: Dictionary = gs3.profile.compute_vp(gs3)
	check("10.2 final winner_side wp", str(v3.get("winner_side", "")), "wp")
	check_true("10.2 result announces 华约胜 + 6/10",
		str(v3.get("result", "")).contains("华约胜") and str(v3.get("result", "")).contains("6/10"))
	var gs4 := _load("10.2")
	_put_units(gs4, "wp", ["46.19", "46.20", "39.22", "35.31", "34.31"])
	gs4.game_over = true
	var v4: Dictionary = gs4.profile.compute_vp(gs4)
	check("10.2 below need: winner_side nato", str(v4.get("winner_side", "")), "nato")
	check_true("10.2 below need: 北约胜 + 华约 5/10",
		str(v4.get("result", "")).contains("北约胜") and str(v4.get("result", "")).contains("华约")
		and str(v4.get("result", "")).contains("5/10"))
	# 10.6 / 10.8：NATO 6/10 → 北约胜；未达标 → 华约胜
	for sid in ["10.6", "10.8"]:
		var g := _load(sid)
		_put_units(g, "nato", ["39.10", "32.13", "32.14", "30.9", "48.13", "24.7"])
		g.game_over = true
		var vg: Dictionary = g.profile.compute_vp(g)
		check(sid + " final winner_side nato", str(vg.get("winner_side", "")), "nato")
		check_true(sid + " result announces 北约胜 + 6/10",
			str(vg.get("result", "")).contains("北约胜") and str(vg.get("result", "")).contains("6/10"))
		var g0 := _load(sid)
		g0.game_over = true
		var v0g: Dictionary = g0.profile.compute_vp(g0)
		check(sid + " 0/10 winner_side wp", str(v0g.get("winner_side", "")), "wp")
		check_true(sid + " 0/10 result announces 华约胜 + 0/10",
			str(v0g.get("result", "")).contains("华约胜") and str(v0g.get("result", "")).contains("0/10"))


func _init() -> void:
	_test_baseline_and_control_only()
	_test_101_partial_berlin()
	_test_102_soviets_occupy()
	_test_106_108_nato()
	_test_final_verdicts()
	print("SUMMARY passes=%d fails=%d" % [passes, fails])
	quit(1 if fails > 0 else 0)
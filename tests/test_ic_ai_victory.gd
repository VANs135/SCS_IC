extends SceneTree

## Iron Curtain AI 判胜（ai_victory）/ 简报（ai_brief）/ 战役计划层（AiCampaignPlanner）回归：
## - 10.1 / 10.2 / 10.6 / 10.8 cityPoints：实际单位占格逐格计数、胜方达标计划、守方否定计划；
## - 10.3 / 10.4 / 10.5 / 10.7 victoryReasons：柏林四格触发 + 8.2 五条理由（8.2a 海道、鲁尔、河西）、
##   WP 崩溃检定资格与 NATO 存活计划；
## - 简报目标格覆盖与规划器主计划/目标权重。
## 运行：godot --headless --path . --script res://tests/test_ic_ai_victory.gd

const WORK_ID := "iron-curtain"
const Planner = preload("res://scripts/ai/ai_campaign_planner.gd")
const CITY_SIDS := ["10.1", "10.2", "10.6", "10.8"]
const REASON_SIDS := ["10.3", "10.4", "10.5", "10.7"]
const BERLIN := ["39.10", "39.11", "38.9", "38.10"]
const RUHR := ["35.31", "34.31", "35.29"]
const PORTS := ["44.24", "47.24", "46.28", "58.22", "46.20", "50.19", "47.18", "47.26"]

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


func _put_west_units(gs: GameState, hexes: Array) -> int:
	# 8.2 第 5 条只计非空移、可进击的 WP 单位；测试必须挑满足条件的单位。
	var avail: Array = []
	for uid in gs.unit_state:
		var u := str(uid)
		if not gs.is_alive(u) or gs.unit_side(u) != "wp":
			continue
		var d: Dictionary = gs.unit_def(u)
		if bool(d.get("air_mobile", false)) or not bool(d.get("exploit", false)):
			continue
		avail.append(u)
	if avail.size() < hexes.size():
		return -1
	for i in hexes.size():
		gs.unit_state[str(avail[i])]["hex"] = str(hexes[i])
	return hexes.size()


func _evac_side(gs: GameState, side: String, hexes: Array) -> void:
	var blocked := {}
	for hx in hexes:
		blocked[str(hx)] = true
	for uid in gs.unit_state:
		var u := str(uid)
		if not gs.is_alive(u) or gs.unit_side(u) != side:
			continue
		if blocked.has(str(gs.unit_state[u].get("hex", ""))):
			gs.unit_state[u]["hex"] = "1.2"


func _winner_side(sid: String) -> String:
	return "wp" if sid == "10.2" else "nato"


func _all_city_hexes(gs: GameState) -> Array:
	var out: Array = []
	for loc in gs.scenario.get("victory", {}).get("locations", []):
		for hx in loc.get("hexes", []):
			out.append(str(hx))
	return out


func _path(v: Dictionary, pid: String) -> Dictionary:
	for p in v.get("paths", []):
		if p is Dictionary and str(p.get("id", "")) == pid:
			return p
	return {}


func _plan(v: Dictionary, pid: String) -> Dictionary:
	for p in v.get("win_plans", []):
		if p is Dictionary and str(p.get("id", "")) == pid:
			return p
	return {}


func _planner(gs: GameState, side: String) -> AiCampaignPlanner:
	var pl = Planner.new()
	pl.setup(gs, side, "veteran")
	return pl


func _has_target(targets: Array, hx: String) -> bool:
	for t in targets:
		if t is Dictionary and str(t.get("hex", "")) == hx:
			return true
	return false


func _test_city_meta() -> void:
	for sid in CITY_SIDS:
		var gs := _load(sid)
		var want := _winner_side(sid)
		var v: Dictionary = gs.profile.ai_victory(gs, want)
		var enemy := "wp" if want == "nato" else "nato"
		var ve: Dictionary = gs.profile.ai_victory(gs, enemy)
		check(sid + " victory type", str(v.get("victoryType", "")), "cityPoints")
		check(sid + " winner_side", str(v.get("winner_side", "")), want)
		check(sid + " paths = all city hexes", (v.get("paths", []) as Array).size(), _all_city_hexes(gs).size())
		check(sid + " baseline count 0", int(v.get("vp", -1)), 0)
		check(sid + " winner score 0", int(v.get("score", -1)), 0)
		check(sid + " enemy score 0", int(ve.get("score", -1)), 0)
		check_true(sid + " win plan city_points owner winner", str(_plan(v, "city_points").get("owner", "")) == want)
		check_true(sid + " win plan deny owner enemy", str(_plan(v, "deny_city_points").get("owner", "")) == enemy)
		check(sid + " win plan need", int(_plan(v, "city_points").get("count", -1)), int(gs.scenario["victory"].get("need", -1)))
		var bands: Array = v.get("bands", [])
		check(sid + " winner bands 2", bands.size(), 2)
		check(sid + " winner baseline band top min", int((bands[0] as Dictionary).get("max", -1)),
			int(gs.scenario["victory"].get("need", 1)) - 1)
		# 每格路径不得是 2 格（SimpleAI 会把 2 格 path 当成整格桥守军规则）。
		var bad2 := 0
		for p in v.get("paths", []):
			if (p.get("hexes", []) as Array).size() == 2:
				bad2 += 1
		check(sid + " no 2-hex paths", bad2, 0)


func _test_city_planner_and_occupation() -> void:
	for sid in CITY_SIDS:
		var winner := _winner_side(sid)
		var enemy := "wp" if winner == "nato" else "nato"
		var gs := _load(sid)
		var pl_w := _planner(gs, winner)
		check(sid + " winner baseline primary", str(pl_w.primary.get("id", "")), "city_points")
		check(sid + " winner baseline primary unmet", bool(pl_w.primary.get("met", true)), false)
		check_true(sid + " winner baseline goals has all city hexes",
			_all_city_hexes(gs).all(func(h): return pl_w.goal_weights().has(str(h))))
		var pl_e := _planner(gs, enemy)
		check(sid + " enemy baseline primary", str(pl_e.primary.get("id", "")), "deny_city_points")
		# 守方否定计划在胜方尚未达标时成立（met=true），表示“目前守住了”。
		check(sid + " enemy baseline deny holds", bool(pl_e.primary.get("met", false)), true)
		# 胜利方用实际单位占 6 格 → 达标；守方否定计划未达成。
		var hexes: Array = _all_city_hexes(gs).slice(0, int(gs.scenario["victory"].get("need", 6)))
		check(sid + " placed 6 winner units", _put_units(gs, winner, hexes), 6)
		var v: Dictionary = gs.profile.ai_victory(gs, winner)
		check(sid + " count 6", int(v.get("vp", -1)), 6)
		check(sid + " score 6", int(v.get("score", -1)), 6)
		var ve: Dictionary = gs.profile.ai_victory(gs, enemy)
		check(sid + " enemy score -6", int(ve.get("score", -1)), -6)
		var eb: Array = ve.get("bands", [])
		check(sid + " enemy top band opponent win", int((eb[0] as Dictionary).get("max", 999)),
			-int(gs.scenario["victory"].get("need", 6)))
		var pl_w2 := _planner(gs, winner)
		check(sid + " winner primary met", bool(pl_w2.primary.get("met", false)), true)
		check(sid + " winner count got", int(pl_w2.primary.get("_count_got", -1)), 6)
		var pl_e2 := _planner(gs, enemy)
		check(sid + " enemy primary still unmet", bool(pl_e2.primary.get("met", true)), false)
		var gw: Dictionary = pl_e2.goal_weights()
		check_true(sid + " defender has occupied city hex as goal", hexes.any(func(h): return gw.has(str(h))))
		# 只改 control 不放单位不算 occupying：判胜计数不变。
		var gs2 := _load(sid)
		for hx in _all_city_hexes(gs2).slice(0, 6):
			gs2.set_control(str(hx), winner)
		check(sid + " control only count 0", int(gs2.profile.ai_victory(gs2, winner).get("vp", -1)), 0)


func _test_reason_baseline() -> void:
	for sid in REASON_SIDS:
		var gs := _load(sid)
		var wp: Dictionary = gs.profile.ai_victory(gs, "wp")
		var nato: Dictionary = gs.profile.ai_victory(gs, "nato")
		check(sid + " type", str(wp.get("victoryType", "")), "victoryReasons")
		check(sid + " war_turns 10", int(wp.get("war_turns", 0)), 10)
		check(sid + " baseline reasons 0", int(wp.get("reasons_count", -1)), 0)
		check(sid + " baseline collapse_ready false", bool(wp.get("collapse_ready", true)), false)
		check(sid + " 5 reason paths", wp.get("paths", []).filter(func(p): return str(p.get("id", "")).begins_with("reason:") and str(p.get("id", "")) != "reason:any_reason").size(), 5)
		check_true(sid + " has any_reason path", not _path(wp, "any_reason").is_empty())
		check_true(sid + " has berlin_trigger path", not _path(wp, "berlin_trigger").is_empty())
		check_true(sid + " wp plan owner wp", str(_plan(wp, "wp_collapse").get("owner", "")) == "wp")
		check_true(sid + " nato plan owner nato", str(_plan(nato, "nato_survive").get("owner", "")) == "nato")
		check_true(sid + " nato score is -progress", int(nato.get("score", 0)) == -int(wp.get("score", 0)))
		# 规划器：WP 主计划 wp_collapse（未达成），NATO 主计划 nato_survive（当前已挡住=达成）。
		var pl_w := _planner(gs, "wp")
		check(sid + " wp primary", str(pl_w.primary.get("id", "")), "wp_collapse")
		check(sid + " wp primary unmet", bool(pl_w.primary.get("met", true)), false)
		var gw: Dictionary = pl_w.goal_weights()
		var gh: Dictionary = pl_w.hold_weights()
		# 初设可能已有 WP 单位在柏林某格：已占格入 hold，未占格入 goal。
		check_true(sid + " wp goals/holds has Berlin 4",
			BERLIN.all(func(h): return gw.has(h) or gh.has(h)))
		check_true(sid + " wp goals has Ruhr 3", RUHR.all(func(h): return gw.has(h)))
		check_true(sid + " wp goals has Copenhagen", gw.has("57.11"))
		check_true(sid + " wp goals has Bornholm", gw.has("53.5"))
		check_true(sid + " wp goals has ports", PORTS.any(func(h): return gw.has(h)))
		var pl_n := _planner(gs, "nato")
		check(sid + " nato primary", str(pl_n.primary.get("id", "")), "nato_survive")
		check(sid + " nato primary met when WP not ready", bool(pl_n.primary.get("met", false)), true)
		var gn: Dictionary = pl_n.goal_weights()
		check_true(sid + " nato goals has Berlin", BERLIN.any(func(h): return gn.has(h)))
		check_true(sid + " nato goals has Ruhr", RUHR.any(func(h): return gn.has(h)))


func _test_ruhr_and_berlin() -> void:
	for sid in REASON_SIDS:
		var gs := _load(sid)
		# 柏林 4 + 鲁尔 3 = 7 个 WP 单位。
		_evac_side(gs, "wp", BERLIN + RUHR)
		check(sid + " placed 7 WP", _put_units(gs, "wp", BERLIN + RUHR), 7)
		var v: Dictionary = gs.profile.ai_victory(gs, "wp")
		check(sid + " berlin all 4", bool(_path(v, "berlin_trigger").get("met", false)), true)
		check(sid + " ruhr reason true", bool(_path(v, "reason:ruhr").get("met", false)), true)
		check(sid + " collapse_ready true", bool(v.get("collapse_ready", false)), true)
		check_true(sid + " reasons_count >= 1", int(v.get("reasons_count", 0)) >= 1)
		check_true(sid + " score >= 3", int(v.get("score", 0)) >= 3)
		var pl_w := _planner(gs, "wp")
		check(sid + " wp primary met after Berlin+Ruhr", bool(pl_w.primary.get("met", false)), true)
		var pl_n := _planner(gs, "nato")
		check(sid + " nato survival unmet when WP ready", bool(pl_n.primary.get("met", true)), false)
		var gn: Dictionary = pl_n.goal_weights()
		check_true(sid + " nato must contest occupied Berlin", BERLIN.any(func(h): return gn.has(h)))
		# 只占柏林 3/4 不够触发，且不算任何理由。
		var gs2 := _load(sid)
		_evac_side(gs2, "wp", BERLIN)
		_put_units(gs2, "wp", ["39.10", "39.11", "38.9"])
		var v2: Dictionary = gs2.profile.ai_victory(gs2, "wp")
		check(sid + " partial Berlin trigger false", bool(_path(v2, "berlin_trigger").get("met", false)), false)
		check(sid + " partial Berlin collapse_ready false", bool(v2.get("collapse_ready", true)), false)
		check_true(sid + " partial Berlin score <= 1", int(v2.get("score", 9)) <= 1)


func _test_sea_lanes_and_west_rhine() -> void:
	var gs := _load("10.3")
	_evac_side(gs, "nato", ["53.5"])
	_evac_side(gs, "wp", ["53.5", "57.11"] + PORTS.slice(0, 6))
	var sea_hexes: Array = ["53.5", "57.11", "44.24", "47.24", "46.28", "58.22", "50.19", "47.18"]
	check("sea lanes placed 8 WP", _put_units(gs, "wp", sea_hexes), 8)
	var v: Dictionary = gs.profile.ai_victory(gs, "wp")
	check("bornholm path met", bool(_path(v, "sealanes:bornholm").get("met", false)), true)
	check("copenhagen path met", bool(_path(v, "sealanes:copenhagen").get("met", false)), true)
	check("ports path met", bool(_path(v, "sealanes:ports").get("met", false)), true)
	check("sea lanes reason met", bool(_path(v, "reason:sea_lanes").get("met", false)), true)
	check_true("sea lanes => any_reason", bool(_path(v, "any_reason").get("met", false)))
	# 只有 5 港不够。
	var gs5 := _load("10.3")
	_evac_side(gs5, "nato", ["53.5"])
	_evac_side(gs5, "wp", ["53.5", "57.11"] + PORTS.slice(0, 5))
	_put_units(gs5, "wp", ["53.5", "57.11", "44.24", "47.24", "46.28", "58.22", "50.19"])
	var v5: Dictionary = gs5.profile.ai_victory(gs5, "wp")
	check("5 ports path unmet", bool(_path(v5, "sealanes:ports").get("met", true)), false)
	check("5 ports reason unmet", bool(_path(v5, "reason:sea_lanes").get("met", true)), false)
	# 哥本哈根无 WP → 不成立。
	var gs6 := _load("10.3")
	_evac_side(gs6, "nato", ["53.5"])
	_evac_side(gs6, "wp", ["53.5"] + PORTS.slice(0, 6))
	_put_units(gs6, "wp", ["53.5", "44.24", "47.24", "46.28", "58.22", "50.19", "47.18"])
	var v6: Dictionary = gs6.profile.ai_victory(gs6, "wp")
	check("no Copenhagen -> reason unmet", bool(_path(v6, "reason:sea_lanes").get("met", true)), false)

	# 河西 ≥3 格：取 AI 目标带（连续 major_river 割线西岸临河带）前 3 格，放非空移可进击 WP 单位。
	var gw := _load("10.3")
	var base: Dictionary = gw.profile.ai_victory(gw, "wp")
	var west_hexes: Array = _path(base, "reason:westOfRhine").get("hexes", [])
	check_true("west target band non-empty", west_hexes.size() >= 3)
	var neutral := 0
	for hx in west_hexes:
		var c := str(gw.hexes[str(hx)].get("country", ""))
		if c == "Switzerland" or c == "Sweden":
			neutral += 1
	check("west target band excludes neutrals", neutral, 0)
	var pick3: Array = west_hexes.slice(0, 3)
	check("placed 3 west units", _put_west_units(gw, pick3), 3)
	var vw: Dictionary = gw.profile.ai_victory(gw, "wp")
	check("west of Rhine reason met", bool(_path(vw, "reason:westOfRhine").get("met", false)), true)
	check("west of Rhine count 3", int(gw.profile.rules.west_of_rhine_hexes(gw)), 3)
	check_true("west of Rhine reason => any_reason", bool(_path(vw, "any_reason").get("met", false)))


func _test_brief_and_ai_evaluator_contract() -> void:
	var gs := _load("10.1")
	var brief: Dictionary = gs.profile.ai_brief(gs, "nato")
	check("10.1 brief source", str(brief.get("source", "")), "ic")
	check("10.1 brief targets = 11", (brief.get("targets", []) as Array).size(), 11)
	check_true("10.1 brief has Berlin 39.10", _has_target(brief.get("targets", []), "39.10"))
	check_true("10.1 brief has Vienna 12.3", _has_target(brief.get("targets", []), "12.3"))
	check_true("10.1 brief plan city_points", (brief.get("plans", []) as Array).any(func(p): return str(p.get("id", "")) == "city_points"))
	var gs3 := _load("10.3")
	var b3: Dictionary = gs3.profile.ai_brief(gs3, "wp")
	check("10.3 brief source", str(b3.get("source", "")), "ic")
	check_true("10.3 brief has Berlin hexes", BERLIN.all(func(h): return _has_target(b3.get("targets", []), h)))
	check_true("10.3 brief has Ruhr hexes", RUHR.all(func(h): return _has_target(b3.get("targets", []), h)))
	check_true("10.3 brief has Bornholm", _has_target(b3.get("targets", []), "53.5"))
	check_true("10.3 brief has Copenhagen", _has_target(b3.get("targets", []), "57.11"))
	check_true("10.3 brief has ports", PORTS.all(func(h): return _has_target(b3.get("targets", []), h)))
	check_true("10.3 brief has west band targets", (b3.get("targets", []) as Array).size() > 20)
	check_true("10.3 brief plan wp_collapse", (b3.get("plans", []) as Array).any(func(p): return str(p.get("id", "")) == "wp_collapse"))
	check_true("10.3 brief notes mention 8.1", (b3.get("notes", []) as Array).any(func(s): return str(s).contains("8.1")))
	# NATO 视角也应拿到相同目标格用于防守（brief targets 不是只给进攻方）。
	var b3n: Dictionary = gs3.profile.ai_brief(gs3, "nato")
	check_true("10.3 NATO brief has Berlin", BERLIN.all(func(h): return _has_target(b3n.get("targets", []), h)))
	check_true("10.3 NATO brief plan nato_survive", (b3n.get("plans", []) as Array).any(func(p): return str(p.get("id", "")) == "nato_survive"))


func _init() -> void:
	print("== IC AI victory/brief tests ==")
	_test_city_meta()
	_test_city_planner_and_occupation()
	_test_reason_baseline()
	_test_ruhr_and_berlin()
	_test_sea_lanes_and_west_rhine()
	_test_brief_and_ai_evaluator_contract()
	print("== RESULT PASS=%d FAIL=%d ==" % [passes, fails])
	quit(1 if fails > 0 else 0)
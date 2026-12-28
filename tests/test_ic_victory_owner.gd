extends SceneTree

## Iron Curtain 开局胜利格归属验收（批次 54）：
##  - 8 本剧本所有胜利格（10.x 城市点表 + 8.x 柏林触发格）开局必须有明确归属，不留空；
##  - 10.1（1945 第一本）柏林四格、维也纳、德累斯顿、布拉格、波兹南、科特布斯 = 华约（苏联占领区）；
##  - 10.2（1945）全部胜利格 = 北约（西德城市）；
##  - 10.3/10.4/10.5/10.7（8.x）柏林东半 = 华约、西半 = 北约；
##  - 10.6/10.8（1983/1989）全部胜利格 = 华约（东德/波兰/捷克斯洛伐克）；
##  - 初设单位占住的胜利格，归属不得与该单位方相反。
## 运行：godot --headless --path . --script res://tests/test_ic_victory_owner.gd

const WORK_ID := "iron-curtain"

var fails := 0
var passes := 0


func check(label: String, got, want) -> void:
	if str(got) == str(want):
		passes += 1
		print("PASS  ", label)
	else:
		fails += 1
		print("FAIL  ", label, "  got=", str(got), " want=", str(want))


func check_true(label: String, cond: bool) -> void:
	check(label, cond, true)


func _load(sid: String) -> GameState:
	var gs := GameState.new()
	var good: bool = gs.load_work(WORK_ID, sid)
	check_true("load " + sid, good)
	return gs


## 胜利块里被引用的全部格（城市点表 + 柏林触发格）。
func _victory_hexes(gs: GameState) -> Array:
	var v: Dictionary = gs.scenario.get("victory", {})
	var out: Array = []
	for loc in v.get("locations", []):
		if loc is Dictionary:
			for hx in loc.get("hexes", []):
				if not out.has(str(hx)):
					out.append(str(hx))
	for hx2 in v.get("berlinTriggerHexes", []):
		if not out.has(str(hx2)):
			out.append(str(hx2))
	return out


func _test_1945_west_first() -> void:
	# 10.1：华约占着全部 6 个城市点。柏林四格在 1945 年代全属苏联占领区（3.1e）。
	var gs := _load("10.1")
	for hx in ["39.10", "39.11", "38.9", "38.10"]:
		check("10.1 Berlin %s = wp" % hx, gs.control_of(hx), "wp")
	for hx2 in ["12.3", "13.3"]:
		check("10.1 Vienna %s = wp（苏占区，初设无苏联单位也不能空）" % hx2, gs.control_of(hx2), "wp")
	for loc in gs.scenario["victory"]["locations"]:
		var name := str(loc.get("name", ""))
		var owner := str(loc.get("initialOwner", ""))
		check("10.1 loc %s initialOwner=wp" % name, owner, "wp")
		for hx3 in loc.get("hexes", []):
			check("10.1 loc %s hex %s control=wp" % [name, str(hx3)], gs.control_of(str(hx3)), "wp")


func _test_1945_east_first() -> void:
	# 10.2：北约只守西德城市，华约是进攻方。
	var gs := _load("10.2")
	for loc in gs.scenario["victory"]["locations"]:
		var name := str(loc.get("name", ""))
		check("10.2 loc %s initialOwner=nato" % name, str(loc.get("initialOwner", "")), "nato")
		for hx in loc.get("hexes", []):
			check("10.2 %s %s control=nato" % [name, str(hx)], gs.control_of(str(hx)), "nato")


func _test_berlin_split_scenarios() -> void:
	# 8.x 四本：柏林触发格——东半是华约首都，西柏林是北约城市（3.1e 之后年代）。
	for sid in ["10.3", "10.4", "10.5", "10.7"]:
		var gs := _load(sid)
		for hx in ["39.10", "38.9"]:
			check("%s East Berlin %s = wp" % [sid, hx], gs.control_of(hx), "wp")
		for hx2 in ["39.11", "38.10"]:
			check("%s West Berlin %s = nato" % [sid, hx2], gs.control_of(hx2), "nato")


func _test_1980s_nato_attack() -> void:
	# 10.6 / 10.8：北约打东德/波兰/捷克斯洛伐克，目标城市开局全在华约手里。
	for sid in ["10.6", "10.8"]:
		var gs := _load(sid)
		for loc in gs.scenario["victory"]["locations"]:
			var name := str(loc.get("name", ""))
			check("%s loc %s initialOwner=wp" % [sid, name], str(loc.get("initialOwner", "")), "wp")
			for hx in loc.get("hexes", []):
				check("%s %s %s control=wp" % [sid, name, str(hx)], gs.control_of(str(hx)), "wp")


func _test_no_empty_and_no_contradiction() -> void:
	# 任何剧本都不许留空归属（空归属盘面会按第一方兜底涂色），也不许与初设单位相反。
	for sid in ["10.1", "10.2", "10.3", "10.4", "10.5", "10.6", "10.7", "10.8"]:
		var gs := _load(sid)
		var empty: Array = []
		var conflict: Array = []
		for hx in _victory_hexes(gs):
			var c := gs.control_of(hx)
			if c == "":
				empty.append(hx)
			for uid in gs.hex_units(hx):
				if str(gs.unit_side(str(uid))) != c:
					conflict.append("%s:%s" % [hx, str(gs.unit_side(str(uid)))])
		check("%s 胜利格无空归属 %s" % [sid, ",".join(empty)], empty.size(), 0)
		check("%s 归属不与初设单位相冲突 %s" % [sid, ",".join(conflict)], conflict.size(), 0)
		var ctl: Dictionary = gs.scenario["victory"].get("initialControl", {})
		check("%s initialControl 覆盖全部胜利格" % sid,
			ctl.size() >= _victory_hexes(gs).size(), true)


func _test_owner_survives_display_path() -> void:
	# 盘面植被：胜利格不落空归属 => board 不走「按第一方兜底」分支（那条会把苏联格涂蓝）。
	var gs := _load("10.1")
	var fallback_hits: Array = []
	for hx in _victory_hexes(gs):
		if str(gs.control_of(hx)) == "":
			fallback_hits.append(hx)
	check("10.1 无格会落到 board 的第一方兜底 %s" % ",".join(fallback_hits),
		fallback_hits.size(), 0)
	var east := 0
	for hx2 in _victory_hexes(gs):
		if str(gs.control_of(hx2)) == "wp":
			east += 1
	check("10.1 全部 11 个胜利格都是华约色", east, 11)


func _init() -> void:
	_test_1945_west_first()
	_test_1945_east_first()
	_test_berlin_split_scenarios()
	_test_1980s_nato_attack()
	_test_no_empty_and_no_contradiction()
	_test_owner_survives_display_path()
	print("TOTAL  %d  PASS %d  FAIL %d" % [passes + fails, passes, fails])
	quit(0 if fails == 0 else 1)

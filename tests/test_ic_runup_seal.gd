extends SceneTree

## Iron Curtain Run-Up 越海封锁：6.0c 挡的是铁幕这条界线，它在波罗的海北端收在海岸上；
## Air Mobile 按 5.2 无视地形/格边花费，若照字面飞越 sea_line 格边与 Ocean 格，就能从
## 东德海岸的缺口飞进西德、或飞越波罗的海落进丹麦 —— 等于绕过铁幕。Run-Up 期间禁掉：
##  - 无桥/无渡口/无道路的 sea_line 格边；
##  - Prohibited（Ocean）格的飞越；
##  - 有实际跨水结构的格边（桥/渡口/道路）照常可过；
##  - 开战（mode=war）恢复 5.2 原样（可飞越水面）。
## 运行：godot --headless --path . --script tests/test_ic_runup_seal.gd

var fails := 0
var passes := 0


func check(label: String, got, want) -> void:
	if str(got) == str(want):
		passes += 1
		print("PASS  ", label)
	else:
		fails += 1
		print("FAIL  %s  got=%s want=%s" % [label, str(got), str(want)])


func check_true(label: String, cond: bool) -> void:
	check(label, cond, true)


func _fresh(scenario: String) -> GameState:
	var gs = GameState.new()
	gs.load_work("iron-curtain", scenario)
	gs.profile.mode = "runup"
	gs.active_side = "wp"
	gs.phase = GameState.Phase.MOVEMENT
	return gs


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var gs := _fresh("10.5")
	var p = gs.profile
	var air := "IC5525"
	gs._place_unit(air, "48.15", false)
	print("-- 48.15 neighbours --")
	for nb in gs.hexes["48.15"].get("nb", []):
		print("   ", nb, " edge=", gs.edge_kind("48.15", str(nb)),
			"  ctry=", p._country_of(gs, str(nb)), "  terr=", gs.terrain_names(str(nb)))
	# 1) 缺口：东德海岸到西德的 sea_line 格边，Run-Up 里 Air Mobile 不许过。
	check("runup: air mobile cannot cross the plain sea_line gap 48.15|49.16",
		bool(p.move_step_allowed(gs, air, "48.15", "49.16")), false)
	check("runup: nor 48.16|49.16", bool(p.move_step_allowed(gs, air, "48.16", "49.16")), false)
	check("runup: nor 48.16|49.17", bool(p.move_step_allowed(gs, air, "48.16", "49.17")), false)
	# 2) 波罗的海航线：不许踩 Ocean 格（49.15 / 50.15 是海格，不能停也不能飞越）。
	check("runup: air mobile cannot hop into an Ocean hex", bool(p.move_step_allowed(gs, air, "48.15", "49.15")), false)
	# 3) 整片走法场：到不了西德，更到不了丹麦。
	var dist: Dictionary = gs._walk_field(air).get("dist", {})
	var leaks := []
	for hx in ["49.16", "49.17", "51.14", "51.15", "51.16", "52.13", "52.17", "53.12", "55.16"]:
		if dist.has(hx):
			leaks.append(hx)
	check("runup: the sea route to West Germany / Denmark is closed", leaks, [])
	# 4) 同一条缺口，地面单位本来就走不过（费 INF），规则没放宽也没变更。
	check("runup: a ground unit is still unable to cross the gap by land rules",
		str(p.move_step_allowed(gs, _ground_wp(gs), "48.15", "49.16")), "true")
	# 5) 有桥 / 渡口 / 道路的跨水格边照常可过（不是把整条海岸都封死）。
	var ferry_ok := bool(p.move_step_allowed(gs, air, "56.15", "56.16"))
	var road_ok := bool(p.move_step_allowed(gs, air, "38.11", "38.12"))
	print("   ferry 56.15|56.16 = ", gs.edge_kind("56.15", "56.16"),
		"  road 38.11|38.12 = ", gs.edge_kind("38.11", "38.12"))
	check("runup: a sea_line+ferry edge stays crossable", ferry_ok, true)
	check("runup: a sea_line+road edge stays crossable", road_ok, true)
	# 6) 内陆走法不受影响：48.13 一带照常能走到同国相邻格。
	var inland := "IC5525"
	gs._place_unit(inland, "48.13", false)
	var d2: Dictionary = gs._walk_field(inland).get("dist", {})
	check_true("runup: inland air mobile movement still works (%d hexes)" % d2.size(), d2.size() > 5)
	check_true("runup: ...but it still cannot reach West Germany", not d2.has("49.16") and not d2.has("48.17"))
	# 7) 开战即恢复 5.2：Air Mobile 可以飞越水面。
	gs._place_unit(air, "48.15", false)
	p.mode = "war"
	check("war: air mobile may cross the sea line again",
		bool(p.move_step_allowed(gs, air, "48.15", "49.16")), true)
	check("war: and may fly over an Ocean hex", bool(p.move_step_allowed(gs, air, "48.15", "49.15")), true)
	# 8) 1945 两本同口径（挡的是 1945 接触线，海面缺口一样封）。
	var a := _fresh("10.1")
	var pa = a.profile
	a._place_unit("IC5525", "48.15", false)
	check("runup 1945: the same coastal gap is closed", bool(pa.move_step_allowed(a, "IC5525", "48.15", "49.16")), false)

	print("test_ic_runup_seal: %d passed, %d failed" % [passes, fails])
	quit(0 if fails == 0 else 1)


func _ground_wp(gs) -> String:
	for uid in gs.unit_defs:
		var d: Dictionary = gs.unit_defs[uid]
		if str(d.get("side", "")) != "wp":
			continue
		if bool(d.get("air_mobile", false)):
			continue
		if str(d.get("class", "")) in ["infantry", "armor"]:
			return str(uid)
	return ""

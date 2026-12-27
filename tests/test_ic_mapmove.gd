extends SceneTree

## Iron Curtain 批次 17：3.1i 丹麦渡口、3.1g 瑞士/瑞典禁入、2.1e 0 MA、
## 3.1e 西柏林/1945 柏林、3.1h 沿路自动桥、3.1j Elbe-Seitenkanal 年代门禁。
## 运行：godot --headless --path . --script tests/test_ic_mapmove.gd

const WORK_ID := "iron-curtain"
const IcTablesScript = preload("res://scripts/works/ic/tables.gd")

var fails := 0


func check(label: String, got, want) -> void:
	if got == want:
		print("PASS  ", label)
	else:
		fails += 1
		print("FAIL  ", label, "  got=", got, " want=", want)


func check_true(label: String, cond: bool) -> void:
	if cond:
		print("PASS  ", label)
	else:
		fails += 1
		print("FAIL  ", label)


func _fresh(scenario: String = "10.4") -> GameState:
	var gs = GameState.new()
	gs.load_work(WORK_ID, scenario)
	return gs


func _sandbox(gs) -> void:
	for uid in gs.unit_state:
		gs.unit_state[uid]["hex"] = "__reserve__"
	gs.invalidate_zoc()


func _test_ferry() -> void:
	var gs = _fresh("10.4")
	var p = gs.profile
	p.mode = "war"
	_sandbox(gs)
	check_true("3.1i ferry capacity not blocked by generic 0",
		p.ferry_capacity_per_turn() >= 4)
	check_true("3.1i ferry crossing is not generic end-movement",
		not p.ferry_crossing_ends_movement())
	check_true("3.1i map edge 56.15-56.16 is ferry",
		gs.edge_kind("56.15", "56.16").contains("ferry"))
	check("3.1i edge cost = +3 MP", p.edge_cost("ferry", "Fair"), 3.0)
	check_true("3.1i ferry requires full 3 MP (no one-hex credit)",
		p.step_requires_full_cost(gs, "IC4962", "56.15", "56.16"))
	check_true("3.1i ordinary edge does not require full cost",
		not p.step_requires_full_cost(gs, "IC4962", "56.14", "56.15"))
	gs._place_unit("IC4962", "56.15", false)
	check("3.1i movement step cost = 3 MP",
		p.movement_step_cost(gs, "IC4962", "56.15", "56.16"), 3.0)
	gs.active_side = "nato"
	gs.phase = gs.Phase.MOVEMENT
	gs.invalidate_zoc()
	var moved: bool = gs.move_unit("IC4962", "56.16")
	check_true("3.1i ferry is passable", moved)
	check("3.1i lands far bank", str(gs.unit_state["IC4962"]["hex"]), "56.16")
	check("3.1i crossing charges 3 MP", float(gs.unit_state["IC4962"]["mp_spent"]), 3.0)
	# ZOC never extends across the ferry.
	_sandbox(gs)
	gs._place_unit("IC4962", "56.15", false)
	gs._place_unit("IC5069", "56.16", false)  # WP
	gs.invalidate_zoc()
	check_true("3.1i ZOC does not cross ferry (WP at far bank)",
		not gs.zoc_hexes("wp").has("56.15"))
	check_true("3.1i projects_zoc_into blocks ferry edge",
		not p.projects_zoc_into(gs, "IC5069", "56.16", "56.15"))


func _test_neutral_countries() -> void:
	var gs = _fresh("10.4")
	var p = gs.profile
	p.mode = "war"
	_sandbox(gs)
	var se := ""
	for k in gs.hexes:
		var hx := str(k)
		if p._country_of(gs, hx) == "Sweden" and bool(gs.hexes[hx].get("playable", true)):
			se = hx
			break
	check("3.1g map has Sweden test hex", se != "", true)
	check("3.1g 9.26 is Switzerland", p._country_of(gs, "9.26"), "Switzerland")
	check_true("3.1g Switzerland forbidden", p._is_forbidden_country(gs, "9.26"))
	check_true("3.1g Sweden forbidden", se != "" and p._is_forbidden_country(gs, se))
	gs._place_unit("IC4962", "9.25", false)  # Austria (b26 国界：9.25 属奥地利)
	check_true("3.1g move_step_allowed blocks Switzerland",
		not p.move_step_allowed(gs, "IC4962", "9.25", "9.26"))
	check_true("3.1g move_block_reason reports Switzerland",
		p.move_block_reason(gs, "IC4962", "9.26") != "")
	check_true("3.1g move_step_allowed blocks Sweden",
		se != "" and not p.move_step_allowed(gs, "IC4962", "9.25", se))
	check_true("3.1g attack target Switzerland forbidden",
		not p.attack_entry_allowed(gs, "IC4962", "9.25", "9.26"))
	check_true("3.1g overrun target Switzerland forbidden",
		not p.overrun_entry_allowed(gs, "IC4962", "9.25", "9.26"))
	check_true("3.1g attack target Sweden forbidden",
		se != "" and not p.attack_entry_allowed(gs, "IC4962", "9.25", se))
	check("3.1g no Switzerland entry-pool cities",
		p._ic_city_hexes(gs, "nato", "Switzerland").size(), 0)
	check("3.1g no Sweden entry-pool cities",
		p._ic_city_hexes(gs, "nato", "Sweden").size(), 0)
	# Forced retreat into neutral removes the unit; a legal non-neutral retreat wins.
	check_true("3.1g forced neutral retreat eliminates unit",
		p.retreat_eliminates_unit(gs, "IC4962", "9.25", ["9.26"]))
	var other := ""
	for raw in gs._nb_list.get("9.25", []):
		var nb := str(raw)
		if nb == "9.26" or p._is_forbidden_country(gs, nb) or gs.is_enclosed_hex(nb):
			continue
		if gs.can_enter_for_zoc("IC4962", "9.25", nb) \
				and p.move_block_reason(gs, "IC4962", nb) == "" \
				and gs.enemy_units_at(nb, "nato").is_empty():
			other = nb
			break
	if other != "":
		check_true("3.1g legal non-neutral retreat is not eliminated",
			not p.retreat_eliminates_unit(gs, "IC4962", "9.25", ["9.26", other]))
	else:
		print("SKIP  3.1g non-neutral neighbor check (none free)")


func _test_west_berlin() -> void:
	var gs = _fresh("10.4")
	var p = gs.profile
	p.mode = "war"
	_sandbox(gs)
	check("3.1e 38.10 is West Berlin", p._country_of(gs, "38.10"), "West Berlin")
	check("3.1e 39.10 is East Germany", p._country_of(gs, "39.10"), "East Germany")
	gs._place_unit("IC4962", "38.10", false)  # NATO
	gs._place_unit("IC5069", "39.10", false)  # WP
	check_true("3.1e NATO West Berlin exit to East Germany blocked",
		not p.move_step_allowed(gs, "IC4962", "38.10", "39.10"))
	check_true("3.1e move_block_reason blocks West Berlin exit",
		p.move_block_reason(gs, "IC4962", "39.10") != "")
	check_true("3.1e West Berlin units do not project ZOC into East Germany",
		not p.projects_zoc_into(gs, "IC4962", "38.10", "39.10"))
	check_true("3.1e NATO cannot overrun out of West Berlin",
		not p.overrun_entry_allowed(gs, "IC4962", "38.10", "39.10"))
	check_true("3.1e WP units may exit West Berlin (rule binds NATO)",
		p.move_step_allowed(gs, "IC5069", "38.10", "39.10")
		and p.move_block_reason(gs, "IC5069", "39.10") == "")
	# 1945 scenarios: all Berlin is Soviet territory, no West Berlin.
	var gs45 = _fresh("10.1")
	var p45 = gs45.profile
	p45.mode = "war"
	_sandbox(gs45)
	check("3.1e 1945 38.10 country is East Germany",
		p45._country_of(gs45, "38.10"), "East Germany")
	gs45._place_unit("IC4962", "38.10", false)
	check_true("3.1e 1945 no West Berlin exit restriction",
		p45.move_step_allowed(gs45, "IC4962", "38.10", "39.10")
		and p45.move_block_reason(gs45, "IC4962", "39.10") == "")


func _test_zero_ma() -> void:
	var gs = _fresh("10.4")
	var p = gs.profile
	p.mode = "war"
	_sandbox(gs)
	gs._place_unit("IC5574", "38.10", false)  # US Berlin Inf Bde, 0 MA
	gs._place_unit("IC4962", "38.10", false)  # normal armor
	check("2.1e unit IC5574 has 0 MA", gs.printed_movement("IC5574"), 0)
	check("2.1e 0 MA alone never retreats",
		p.retreating_units(gs, ["IC5574"]).size(), 0)
	var mixed: Array = gs.combat_retreat_units(["IC5574", "IC4962"])
	check("2.1e mixed stack only normal unit retreats", mixed, ["IC4962"])
	check_true("2.1e 0 MA cannot be selected for retreat movement",
		not p.can_retreat_unit(gs, "IC5574"))
	check("2.1e 0 MA retreat_next_hexes empty",
		gs.retreat_next_hexes("IC5574", "38.10").size(), 0)
	check("2.1e 0 MA cannot move",
		gs.move_path("IC5574", "39.10").size(), 0)
	check("2.1e 0 MA never No-Retreat-shift? no, terrain is separate: normal unit still mobile",
		p.can_retreat_unit(gs, "IC4962"), true)
	# 2.1e / 7.2d：0 MA 守军永远 No Retreat —— 连撤退骰都不掷（1 攻方骰 + 1 守方骰 = 2 掷）。
	var gs2 = _fresh("10.4")
	var p2 = gs2.profile
	p2.mode = "war"
	_sandbox(gs2)
	gs2._place_unit("IC5574", "39.34", false)  # 0 MA lone defender (Open, clear edges)
	gs2._place_unit("IC5069", "39.35", false)  # WP attacker from clear S edge
	var before_state: int = gs2.rng.state
	var d2: Dictionary = p2.rules.resolve_1962(gs2, "39.34", ["IC5069"], false, 1962)
	check_true("2.1e lone 0 MA defender is flagged No Retreat", bool(d2.get("ic_no_retreat", false)))
	check("2.1e lone 0 MA defender does not retreat", int(d2.get("def_retreat", -1)), 0)
	var probe := RandomNumberGenerator.new()
	probe.state = before_state
	probe.randi_range(1, 6)  # attacker stack roll
	probe.randi_range(1, 6)  # defender unit roll
	check("2.1e lone 0 MA defender consumes no retreat die", gs2.rng.state, probe.state)
	# 混堆（0 MA + 普通装甲）仍按普通单位掷一次撤退骰（1 攻 + 2 守 + 1 撤退 = 4 掷）。
	var gs3 = _fresh("10.4")
	var p3 = gs3.profile
	p3.mode = "war"
	_sandbox(gs3)
	gs3._place_unit("IC5574", "39.34", false)
	gs3._place_unit("IC4962", "39.34", false)
	gs3._place_unit("IC5069", "39.35", false)
	var before3: int = gs3.rng.state
	p3.rules.resolve_1962(gs3, "39.34", ["IC5069"], false, 1962)
	var probe3 := RandomNumberGenerator.new()
	probe3.state = before3
	for i in 4:
		probe3.randi_range(1, 6)
	check("2.1e mixed 0 MA + mobile stack still rolls retreat die", gs3.rng.state, probe3.state)


func _test_road_bridges() -> void:
	var gs = _fresh("10.4")
	var p = gs.profile
	p.mode = "war"
	_sandbox(gs)
	check_true("3.1h road_white+river is automatic bridge",
		IcTablesScript.is_road_bridge_edge("river+road_white"))
	check_true("3.1h road_yellow+major_river is automatic bridge",
		IcTablesScript.is_road_bridge_edge("major_river+road_yellow"))
	check_true("3.1h railroad+river is NOT automatic bridge",
		not IcTablesScript.is_road_bridge_edge("river+railroad"))
	check("3.1h river+road edge cost 0", p.edge_cost("river+road_white", "Fair"), 0.0)
	check("P legend footnote[3]: sea_line+road crossable, edge cost 0",
		p.edge_cost("sea_line+road_yellow", "Fair"), 0.0)
	check("P legend: major_river+road crossable, edge cost 0",
		p.edge_cost("major_river+road_yellow", "Fair"), 0.0)
	check("P legend: major_river+railroad crossable, edge cost 0",
		p.edge_cost("major_river+railroad", "Fair"), 0.0)
	check("TEC footnote[1]: bridge token negates hexside cost",
		p.edge_cost("major_river+bridge", "Fair"), 0.0)
	check("P legend: pure major_river prohibited", p.edge_cost("major_river", "Fair"), IcTablesScript.IMPASSABLE)
	check("P legend: pure sea_line prohibited", p.edge_cost("sea_line", "Fair"), IcTablesScript.IMPASSABLE)
	check("3.1h unbridged river still +1", p.edge_cost("river", "Fair"), 1.0)
	check("3.1h river+railroad is not a Road bridge, still +1",
		p.edge_cost("river+railroad", "Fair"), 1.0)
	check("3.1a major_river+road keeps Major River combat terrain",
		IcTablesScript.hexside_combat_terrain("major_river+road_yellow"), "Major River")
	check("3.1a sea_line+road keeps Sea Line combat terrain",
		IcTablesScript.hexside_combat_terrain("sea_line+road_yellow"), "Sea Line")
	check("3.1a bridge token cancels Major River terrain",
		IcTablesScript.hexside_combat_terrain("major_river+bridge"), "")
	# 38.11 S <-> 38.12 N: sea_line+road_yellow; the Road makes it crossable at road cost.
	gs._place_unit("IC4962", "38.11", false)
	check_true("3.1a 38.11-38.12 is sea_line+road",
		gs.edge_kind("38.11", "38.12").contains("sea_line") \
		and gs.edge_kind("38.11", "38.12").contains("road_yellow"))
	check("P legend footnote[3]: 38.11->38.12 step cost = road cost 0.5",
		p.movement_step_cost(gs, "IC4962", "38.11", "38.12"), 0.5)
	gs._place_unit("IC4962", "39.21", false)
	check_true("3.1h 39.21-39.22 has road_white+river",
		gs.edge_kind("39.21", "39.22").contains("road_white")
		and gs.edge_kind("39.21", "39.22").contains("river"))
	var step = p.movement_step_cost(gs, "IC4962", "39.21", "39.22")
	check_true("3.1h road bridge step uses road cost only", float(step) < 1.0 and float(step) >= 0.0)
	check("3.1h bridged river gives no hexside combat terrain",
		p.hexside_combat_terrain(gs, "39.22", ["IC4962"]), "")


func _test_canal() -> void:
	# 3.1j 常量与地图数据同步：9 条黄色运河边都必须在 map.json 中成对存在且是 river。
	var sync_gs = _fresh("10.4")
	var ce: Array = sync_gs.profile.ELBE_SEITENKANAL_EDGES
	check("3.1j Elbe-Seitenkanal constant has 9 edges", ce.size(), 9)
	var ce_uniq := {}
	for raw in ce:
		var pk := str(raw)
		ce_uniq[pk] = true
		var parts := pk.split("|")
		var ok: bool = parts.size() == 2 and sync_gs.hexes.has(parts[0]) and sync_gs.hexes.has(parts[1]) \
			and (sync_gs.hexes[parts[0]].get("nb", []) as Array).has(parts[1]) \
			and str(sync_gs.edge_kind(parts[0], parts[1])).contains("river")
		check_true("3.1j canal edge in map data: %s" % pk, ok)
	check("3.1j Elbe-Seitenkanal constant keys unique", ce_uniq.size(), 9)
	for sc in ["10.1", "10.2", "10.3"]:
		var gs = _fresh(sc)
		var p = gs.profile
		var ek: String = str(p._effective_edge_kind(gs, "39.19", "40.18"))
		check_true("3.1j %s canal edge has no river effect" % sc,
			not ek.contains("river") and not ek.contains("canal"))
		check_true("3.1j %s reverse direction also suppressed" % sc,
			not p._effective_edge_kind(gs, "40.18", "39.19").contains("river"))
		if gs.edge_kind("41.18", "41.19").contains("river"):
			check_true("3.1j %s border river at 41.18-41.19 stays" % sc,
				p._effective_edge_kind(gs, "41.18", "41.19").contains("river"))
	for sc in ["10.4", "10.5", "10.7"]:
		var gs = _fresh(sc)
		var p = gs.profile
		check_true("3.1j %s canal edge is river" % sc,
			p._effective_edge_kind(gs, "39.19", "40.18").contains("river"))
	# Combat/hexside effects follow the same year switch.
	var early = _fresh("10.1")
	var ep = early.profile
	ep.mode = "war"
	_sandbox(early)
	early._place_unit("IC4962", "39.19", false)
	early._place_unit("IC5069", "40.18", false)
	check("3.1j 1945 canal gives no hexside combat terrain",
		ep.hexside_combat_terrain(early, "40.18", ["IC4962"]), "")
	check("3.1j 1945 canal gives no combat shift",
		ep.combat_shift_for(early, ["IC4962"], "40.18"), 0)
	var late = _fresh("10.4")
	var lp = late.profile
	lp.mode = "war"
	_sandbox(late)
	late._place_unit("IC4962", "39.19", false)
	late._place_unit("IC5069", "40.18", false)
	check("3.1j 1975 canal gives River/Canal hexside terrain",
		lp.hexside_combat_terrain(late, "40.18", ["IC4962"]), "River/Canal")
	check("3.1j 1975 canal gives one down shift",
		lp.combat_shift_for(late, ["IC4962"], "40.18"), 1)


func _init() -> void:
	_test_ferry()
	_test_neutral_countries()
	_test_west_berlin()
	_test_zero_ma()
	_test_road_bridges()
	_test_canal()
	print("IC MAPMOVE  fails=%d" % fails)
	quit(1 if fails > 0 else 0)
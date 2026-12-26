extends SceneTree

## Iron Curtain 批次 16：3.1a / 7.2b 格边战斗地形、3.1c / 7.2d No Retreat、
## 5.2 Air Mobile（停格/飞越/撤退/穿越核化格）、5.2a Air Mobile Overrun。
## 运行：godot --headless --path . --script tests/test_ic_hexside_airmobile.gd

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


func _fresh(scenario: String = "10.3") -> GameState:
	var gs = GameState.new()
	gs.load_work(WORK_ID, scenario)
	return gs


func _empty_playable(gs, skip: Array = []) -> String:
	for k in gs.hexes:
		var hx := str(k)
		var h: Dictionary = gs.hexes[hx]
		if skip.has(hx) or not bool(h.get("on_map", true)) or not bool(h.get("playable", true)):
			continue
		var ts: Array = h.get("terrains", [])
		if ts.has("Ocean"):
			continue
		if gs.hex_units(hx).is_empty():
			return hx
	return ""


## Evacuate any setup units from the test hexes so assertions are not polluted.
func _clear(gs, hexes: Array, dump: String) -> void:
	for hx in hexes:
		for uid in gs.hex_units(str(hx)):
			if not gs.unit_state.has(uid):
				continue
			gs.unit_state[uid]["hex"] = dump


func _wp_ids(gs, n: int) -> Array:
	var out: Array = []
	for uid in gs.unit_defs:
		var d: Dictionary = gs.unit_defs[uid]
		if str(d.get("side", "")) != "wp":
			continue
		if str(d.get("class", "")) not in ["infantry", "armor"]:
			continue
		out.append(str(uid))
		if out.size() >= n:
			break
	return out


func _test_hexside_1962() -> void:
	var gs = _fresh("10.3")
	var p = gs.profile
	var dump := _empty_playable(gs, ["50.22", "51.22", "51.23"])
	_clear(gs, ["50.22", "51.22", "51.23"], dump)
	gs._place_unit("IC4962", "50.22", false)  # NATO armor
	gs._place_unit("IC5069", "51.23", false)  # WP defender
	check_true("3.1a major_river edge recognized", gs.edge_kind("50.22", "51.23").contains("major_river"))
	check_true("3.1a attack across major_river allowed for regular unit",
		p.attack_entry_allowed(gs, "IC4962", "50.22", "51.23"))
	check_true("3.1a can_attack_from across major_river", gs.can_attack_from("IC4962", "51.23"))
	check("3.1a single stack across major_river -> Major River",
		p.hexside_combat_terrain(gs, "51.23", ["IC4962"]), "Major River")
	check("7.2b hexside terrain shifts 1962 down once", p.combat_shift_for(gs, ["IC4962"], "51.23"), 1)
	check_true("3.1c major_river hexside is No Retreat", p.combat_no_retreat(gs, "51.23", ["IC4962"]))
	var d: Dictionary = gs.profile.rules.resolve_1962(gs, "51.23", ["IC4962"], false, 1962)
	check("7.2b resolve shift = 1", int(d.get("shift", -1)), 1)
	check_true("7.2d resolve no retreat", bool(d.get("ic_no_retreat", false)))

	# Mixed: one stack across major river + one from clear edge → hexside does not apply.
	gs._place_unit("IC4959", "51.22", false)  # clear edge into 51.23
	check_true("3.1a clear edge", gs.edge_kind("51.22", "51.23") == "")
	check("3.1a mixed attackers -> no hexside terrain",
		p.hexside_combat_terrain(gs, "51.23", ["IC4962", "IC4959"]), "")
	check("7.2b mixed attackers no shift", p.combat_shift_for(gs, ["IC4962", "IC4959"], "51.23"), 0)
	var mixed: Dictionary = p.rules.resolve_1962(gs, "51.23", ["IC4962", "IC4959"], false, 1962)
	check("7.2b mixed resolve shift 0", int(mixed.get("shift", -1)), 0)
	check_true("7.2b mixed resolve no no-retreat", not bool(mixed.get("ic_no_retreat", false)))

	# Sea line: attack allowed across with Sea Line terrain + No Retreat.
	var gs2 = _fresh("10.3")
	var dump2 := _empty_playable(gs2, ["62.17", "61.17"])
	_clear(gs2, ["62.17", "61.17"], dump2)
	gs2._place_unit("IC4962", "62.17", false)
	gs2._place_unit("IC5069", "61.17", false)
	check_true("3.1a sea_line edge", gs2.edge_kind("62.17", "61.17").contains("sea_line"))
	check_true("3.1a attack across sea_line allowed", gs2.can_attack_from("IC4962", "61.17"))
	check("3.1a sea_line terrain", p.hexside_combat_terrain(gs2, "61.17", ["IC4962"]), "Sea Line")
	check("7.2b sea_line shift 1", p.combat_shift_for(gs2, ["IC4962"], "61.17"), 1)
	check_true("3.1c sea_line No Retreat", p.combat_no_retreat(gs2, "61.17", ["IC4962"]))
	var ds: Dictionary = p.rules.resolve_1962(gs2, "61.17", ["IC4962"], false, 1962)
	check("7.2b sea_line resolve shift 1", int(ds.get("shift", -1)), 1)
	check_true("7.2d sea_line resolve no retreat", bool(ds.get("ic_no_retreat", false)))

	# In-hex terrain + hexside terrain both true: only ONE down shift (7.2b).
	var gs3 = _fresh("10.3")
	var dump3 := _empty_playable(gs3, ["61.17", "61.18"])
	_clear(gs3, ["61.17", "61.18"], dump3)
	gs3._place_unit("IC4962", "61.17", false)
	gs3._place_unit("IC5069", "61.18", false)
	check_true("7.2b target has in-hex City defender terrain", gs3.defender_shift("61.18") == 1)
	check_true("7.2b in-hex + sea_line both present", gs3.edge_kind("61.17", "61.18").contains("sea_line"))
	check("7.2b combat_shift_for avoids doubling", p.combat_shift_for(gs3, ["IC4962"], "61.18"), 0)
	var dd: Dictionary = p.rules.resolve_1962(gs3, "61.18", ["IC4962"], false, 1962)
	check("7.2b in-hex + hexside resolve shift 1 only", int(dd.get("shift", -1)), 1)
	check_true("7.2b in-hex + hexside No Retreat from sea_line", bool(dd.get("ic_no_retreat", false)))

	# Air Mobile participating negates hexside terrain (even with regular units).
	var gs4 = _fresh("10.3")
	var dump4 := _empty_playable(gs4, ["50.22", "51.23"])
	_clear(gs4, ["50.22", "51.23"], dump4)
	gs4._place_unit("IC5585", "50.22", false)  # air mobile
	gs4._place_unit("IC4962", "50.22", false)  # regular armor in same stack
	gs4._place_unit("IC5069", "51.23", false)
	check("3.1a air mobile negates hexside terrain (alone)",
		p.hexside_combat_terrain(gs4, "51.23", ["IC5585"]), "")
	check("3.1a air mobile negates hexside terrain (mixed with regular)",
		p.hexside_combat_terrain(gs4, "51.23", ["IC5585", "IC4962"]), "")
	check("3.1a air mobile negates hexside shift", p.combat_shift_for(gs4, ["IC5585", "IC4962"], "51.23"), 0)
	var da: Dictionary = p.rules.resolve_1962(gs4, "51.23", ["IC5585", "IC4962"], false, 1962)
	check("7.2b air mobile attack across major river shift 0", int(da.get("shift", -1)), 0)
	check_true("7.2d air mobile negates hexside No Retreat", not bool(da.get("ic_no_retreat", false)))

	# TEC 1945 p50 Key[1]（1962-1989 表沿用）：全部攻方各自跨到「某一种」格边地形即生效，
	# 所跨类型可以不同（有人跨 Major River、有人跨 River/Canal）。
	var gs6 = _fresh("10.3")
	var dump6 := _empty_playable(gs6, ["47.8", "46.9", "47.9"])
	_clear(gs6, ["47.8", "46.9", "47.9"], dump6)
	gs6._place_unit("IC4962", "47.8", false)  # across Major River
	gs6._place_unit("IC4959", "46.9", false)  # across River/Canal
	gs6._place_unit("IC5069", "47.9", false)  # WP defender
	check_true("3.1a mixed-type: N edge is major_river", gs6.edge_kind("47.8", "47.9").contains("major_river"))
	check_true("3.1a mixed-type: SE edge is river",
		gs6.edge_kind("46.9", "47.9").contains("river"))
	check_true("3.1a mixed-type: both attacks allowed",
		p.attack_entry_allowed(gs6, "IC4962", "47.8", "47.9") \
		and p.attack_entry_allowed(gs6, "IC4959", "46.9", "47.9"))
	check("3.1a mixed-type hexside set",
		p.hexside_combat_terrains(gs6, "47.9", ["IC4962", "IC4959"]), ["Major River", "River/Canal"])
	check("3.1a mixed-type display string",
		p.hexside_combat_terrain(gs6, "47.9", ["IC4962", "IC4959"]), "Major River + River/Canal")
	check("7.2b mixed-type shifts 1962 down once",
		p.combat_shift_for(gs6, ["IC4962", "IC4959"], "47.9"), 1)
	check_true("3.1c mixed-type keeps Major River No Retreat",
		p.combat_no_retreat(gs6, "47.9", ["IC4962", "IC4959"]))
	var dmx: Dictionary = p.rules.resolve_1962(gs6, "47.9", ["IC4962", "IC4959"], false, 1962)
	check("7.2b mixed-type resolve shift 1", int(dmx.get("shift", -1)), 1)
	check_true("7.2d mixed-type resolve no retreat", bool(dmx.get("ic_no_retreat", false)))
	# Mixed-type with one attacker across a clear edge still cancels everything.
	var gs7 = _fresh("10.3")
	var dump7 := _empty_playable(gs7, ["47.8", "47.10", "47.9"])
	_clear(gs7, ["47.8", "47.10", "47.9"], dump7)
	gs7._place_unit("IC4962", "47.8", false)   # across Major River
	gs7._place_unit("IC4959", "47.10", false)  # S edge: no hexside terrain
	gs7._place_unit("IC5069", "47.9", false)
	check_true("3.1a clear S edge into 47.9", gs7.edge_kind("47.10", "47.9") == "")
	check("3.1a hexside + clear edge -> no terrain",
		p.hexside_combat_terrains(gs7, "47.9", ["IC4962", "IC4959"]), [])
	check("7.2b hexside + clear edge no shift",
		p.combat_shift_for(gs7, ["IC4962", "IC4959"], "47.9"), 0)

	# Bridge cancels hexside terrain; ferry forbidden; Ocean target forbidden.
	check("3.1a bridge cancels Major River", IcTablesScript.hexside_combat_terrain("major_river+bridge"), "")
	check("3.1a bridge cancels sea_line", IcTablesScript.hexside_combat_terrain("sea_line+bridge"), "")
	check("3.1h road+river automatic bridge cancels hexside terrain",
		IcTablesScript.hexside_combat_terrain("major_river+road_yellow"), "")
	check("3.1h railroad is not a Road bridge",
		IcTablesScript.hexside_combat_terrain("major_river+railroad"), "Major River")
	check_true("3.1a ferry attack forbidden", not p.can_attack_across_edge("ferry", "Fair"))
	check_true("3.1a major_river attack edge allowed", p.can_attack_across_edge("major_river", "Fair"))
	check_true("3.1a sea_line attack edge allowed", p.can_attack_across_edge("sea_line", "Fair"))
	var gs5 = _fresh("10.3")
	var dump5 := _empty_playable(gs5, ["62.15", "62.14"])
	_clear(gs5, ["62.15"], dump5)
	gs5._place_unit("IC4962", "62.15", false)
	check_true("3.1a Ocean target forbidden",
		not p.attack_entry_allowed(gs5, "IC4962", "62.15", "62.14"))


func _test_hexside_1945() -> void:
	var gs = _fresh("10.1")
	var p = gs.profile
	check_true("1945 scenario era is early", p.era() <= p.era_split())
	var dump := _empty_playable(gs, ["50.22", "51.23"])
	_clear(gs, ["50.22", "51.23"], dump)
	gs._place_unit("IC4962", "50.22", false)
	gs._place_unit("IC5069", "51.23", false)
	check("4.3a early hexside shift left", p.combat_shift_for(gs, ["IC4962"], "51.23"), -1)
	check_true("4.3a early hexside No Retreat", p.combat_no_retreat(gs, "51.23", ["IC4962"]))
	var d: Dictionary = gs.roll_combat("51.23", ["IC4962"], false)
	check("4.3a early roll_combat total shift -1", int(d.get("shift", 0)), -1)
	# In-hex terrain + hexside only one left shift.
	var dump2 := _empty_playable(gs, ["61.17", "61.18"])
	_clear(gs, ["61.17", "61.18"], dump2)
	gs._place_unit("IC4962", "61.17", false)
	gs._place_unit("IC5069", "61.18", false)
	check("4.3a in-hex shift -1", gs.defender_shift("61.18"), -1)
	check("4.3a in-hex suppresses hexside extra", p.combat_shift_for(gs, ["IC4962"], "61.18"), 0)
	var d2: Dictionary = gs.roll_combat("61.18", ["IC4962"], false)
	check("4.3a in-hex + hexside total shift -1 only", int(d2.get("shift", 0)), -1)


func _test_air_mobile_movement_and_retreat() -> void:
	var gs = _fresh("10.3")
	var p = gs.profile
	var dump := _empty_playable(gs, ["62.15", "62.16", "62.17"])
	_clear(gs, ["62.15", "62.16", "62.17"], dump)
	check_true("5.2 air mobile ignores terrain", p.movement_ignores_terrain(gs, "IC5585"))
	check_true("5.2 regular unit does not ignore terrain", not p.movement_ignores_terrain(gs, "IC4959"))
	# Ocean 62.14 is Prohibited: regular cannot enter; Air Mobile flies over but cannot stop.
	gs._place_unit("IC5585", "62.15", false)
	gs._place_unit("IC4959", "62.15", false)
	check("5.2 air mobile Ocean step cost 1", gs.step_cost("IC5585", "62.15", "62.14"), 1.0)
	check_true("TEM P Ocean impassable for regular armor", gs.step_cost("IC4959", "62.15", "62.14") >= 1.0e8)
	check_true("5.2 air mobile cannot stop in Prohibited hex", p.move_block_reason(gs, "IC5585", "62.14") != "")
	check_true("5.2 air mobile can_enter_for_zoc over Ocean (fly-over)",
		gs.can_enter_for_zoc("IC5585", "62.15", "62.14"))
	check_true("5.2 regular cannot enter Ocean", not gs.can_enter_for_zoc("IC4959", "62.15", "62.14"))
	# Enemy hex: cannot stop, but can fly over through it.
	gs._place_unit("IC5585", "62.15", false)
	gs._place_unit("IC5069", "62.16", false)  # WP in middle hex
	check_true("5.2 air mobile cannot stop in enemy hex", p.move_block_reason(gs, "IC5585", "62.16") != "")
	check_true("5.2 regular armor cannot stop in enemy hex (none)",
		p.move_block_reason(gs, "IC4959", "62.16") == "")
	check_true("5.2 path step through enemy hex is passable for air mobile",
		gs.path_steps_passable("IC5585", ["62.15", "62.16", "62.17"]))
	var reach: Dictionary = gs.reachable("IC5585")
	check_true("5.2 enemy hex not a stop destination", not reach.has("62.16"))
	check_true("5.2 air mobile can fly over enemy hex to 62.17", reach.has("62.17"))
	# 5.2b / 7.5d: passing through a Nuke-marked hex triggers entry roll.
	var gs2 = _fresh("10.3")
	var dump2 := _empty_playable(gs2, ["62.15", "62.16", "62.17"])
	_clear(gs2, ["62.15", "62.16", "62.17"], dump2)
	gs2.active_side = "nato"
	gs2.phase = gs2.Phase.MOVEMENT
	gs2._place_unit("IC5705", "62.15", false)  # air assault (air_mobile, 2 steps)
	gs2._place_unit("IC5069", "62.16", false)
	gs2.invalidate_zoc()
	gs2.profile.munitions.nuke["62.16"] = {"by": "wp", "nato": false, "serial": 1}
	gs2.rng.seed = 7
	var moved: bool = gs2.move_unit("IC5705", "62.17")
	check_true("5.2b air mobile move over enemy/marked hex", moved)
	check_true("5.2b reached far side", str(gs2.unit_state.get("IC5705", {}).get("hex", "")) == "62.17")
	check_true("7.5d entry roll fired for intermediate marked hex",
		gs2.profile.munitions.rolled.has("IC5705|nuclear|1"))
	# 5.2/7.1 retreat: ignores EZOC (no 9.1d step loss).
	# Clear-edge triangle: E=62.18, A=61.18, B=61.19 (B adjacent A and in E's ZOC).
	var gs3 = _fresh("10.3")
	gs3.profile.mode = "war"
	var dump3 := _empty_playable(gs3, ["61.18", "61.19", "62.18"])
	_clear(gs3, ["61.18", "61.19", "62.18"], dump3)
	gs3._place_unit("IC5585", "61.18", false)
	gs3._place_unit("IC5069", "62.18", false)
	gs3.invalidate_zoc()
	check_true("5.2 retreat_ignores_enemy hook for air mobile", p.retreat_ignores_enemy(gs3, "IC5585"))
	check_true("retreat destination 61.19 is in enemy ZOC", gs3.is_enemy_zoc("61.19", "nato"))
	gs3.retreat_group(["IC5585"], "61.18", 1, "defense", {"IC5585": ["61.19"]})
	check("5.2/7.1 air mobile retreats to hostile hex", str(gs3.unit_state["IC5585"].get("hex", "")), "61.19")
	check_true("5.2/7.1 no 9.1d step loss on air mobile retreat",
		not bool(gs3.unit_state["IC5585"].get("step_loss", false)))
	# Control: regular armor retreating into the same ZOC hex loses a step (9.1d).
	var gs4 = _fresh("10.3")
	gs4.profile.mode = "war"
	var dump4 := _empty_playable(gs4, ["61.18", "61.19", "62.18"])
	_clear(gs4, ["61.18", "61.19", "62.18"], dump4)
	gs4._place_unit("IC4962", "61.18", false)
	gs4._place_unit("IC5069", "62.18", false)
	gs4.invalidate_zoc()
	check_true("control: armor retreat destination in enemy ZOC", gs4.is_enemy_zoc("61.19", "nato"))
	gs4.retreat_group(["IC4962"], "61.18", 1, "defense", {"IC4962": ["61.19"]})
	check("control: armor retreats", str(gs4.unit_state["IC4962"].get("hex", "")), "61.19")
	check_true("control: regular unit suffers 9.1d step loss",
		bool(gs4.unit_state["IC4962"].get("step_loss", false)))


func _test_air_mobile_overrun() -> void:
	var gs = _fresh("10.3")
	var p = gs.profile
	gs.active_side = "nato"
	gs.phase = gs.Phase.MOVEMENT
	var dump := _empty_playable(gs, ["50.22", "51.23"])
	_clear(gs, ["50.22", "51.23"], dump)
	gs._place_unit("IC5585", "50.22", false)
	gs._place_unit("IC5069", "51.23", false)
	gs.unit_state["IC5585"]["start_in_ezoc"] = false
	gs.unit_state["IC5585"]["mp_spent"] = 0.0
	check_true("5.2a air mobile overrun allowed", gs._unit_overrun_allowed("IC5585"))
	check_true("5.2a air mobile overrun across major_river entry allowed",
		p.overrun_entry_allowed(gs, "IC5585", "50.22", "51.23"))
	check_true("5.2a air mobile overrun targets includes major_river defender",
		gs.overrun_targets_for("IC5585").has("51.23"))
	check_true("5.2a overrun special entry cost 1", p.overrun_special_entry(gs, "IC5585", "51.23") == 1.0)

	# Regular armor can attack across major_river but cannot overrun across it.
	var gs2 = _fresh("10.3")
	gs2.active_side = "nato"
	gs2.phase = gs2.Phase.MOVEMENT
	var dump2 := _empty_playable(gs2, ["50.22", "51.23"])
	_clear(gs2, ["50.22", "51.23"], dump2)
	gs2._place_unit("IC4962", "50.22", false)
	gs2._place_unit("IC5069", "51.23", false)
	gs2.unit_state["IC4962"]["start_in_ezoc"] = false
	gs2.unit_state["IC4962"]["mp_spent"] = 0.0
	check_true("5.2a regular can attack across major_river", gs2.can_attack_from("IC4962", "51.23"))
	check_true("5.2a regular cannot overrun across major_river",
		not gs2.profile.overrun_entry_allowed(gs2, "IC4962", "50.22", "51.23"))
	check_true("5.2a regular overrun target excluded",
		not gs2.overrun_targets_for("IC4962").has("51.23"))

	# Cannot launch from a Prohibited (Ocean) hex.
	var gs3 = _fresh("10.3")
	gs3.active_side = "nato"
	gs3.phase = gs3.Phase.MOVEMENT
	var dump3 := _empty_playable(gs3, ["62.14", "62.15"])
	_clear(gs3, ["62.14", "62.15"], dump3)
	gs3._place_unit("IC5585", "62.14", false)  # Ocean hex
	gs3._place_unit("IC5069", "62.15", false)
	gs3.unit_state["IC5585"]["start_in_ezoc"] = false
	gs3.unit_state["IC5585"]["mp_spent"] = 0.0
	check_true("5.2a cannot launch overrun from Prohibited hex",
		p.overrun_unit_block_reason(gs3, "IC5585", "62.15") != "")
	check_true("5.2a prohibited-origin overrun target excluded",
		not gs3.overrun_targets_for("IC5585").has("62.15"))
	check_true("5.2a cannot overrun into Prohibited target hex",
		not p.overrun_entry_allowed(gs3, "IC5585", "62.15", "62.14"))

	# Cannot overrun from enemy-occupied hex into another enemy-occupied hex.
	var gs4 = _fresh("10.3")
	gs4.active_side = "nato"
	gs4.phase = gs4.Phase.MOVEMENT
	var dump4 := _empty_playable(gs4, ["50.22", "51.23"])
	_clear(gs4, ["50.22", "51.23"], dump4)
	gs4._place_unit("IC5585", "50.22", false)
	var wp2 := _wp_ids(gs4, 2)
	gs4._place_unit(str(wp2[1]), "50.22", false)  # WP enemy occupying origin too
	gs4._place_unit(str(wp2[0]), "51.23", false)
	gs4.unit_state["IC5585"]["start_in_ezoc"] = false
	gs4.unit_state["IC5585"]["mp_spent"] = 0.0
	check_true("5.2a enemy-occupied origin -> enemy-occupied target blocked",
		p.overrun_unit_block_reason(gs4, "IC5585", "51.23") != "")
	check_true("5.2a blocked origin overrun not listed",
		not gs4.overrun_targets_for("IC5585").has("51.23"))

	# Air Mobile can overrun as a stack with non-Air Mobile units (target stack >1).
	var gs5 = _fresh("10.3")
	gs5.active_side = "nato"
	gs5.phase = gs5.Phase.MOVEMENT
	var dump5 := _empty_playable(gs5, ["62.15", "62.16"])
	_clear(gs5, ["62.15", "62.16"], dump5)
	gs5._place_unit("IC5585", "62.16", false)  # air mobile
	gs5._place_unit("IC4962", "62.16", false)  # armor
	var wp_ids := _wp_ids(gs5, 2)
	gs5._place_unit(str(wp_ids[0]), "62.15", false)
	gs5._place_unit(str(wp_ids[1]), "62.15", false)
	gs5.unit_state["IC5585"]["start_in_ezoc"] = false
	gs5.unit_state["IC4962"]["start_in_ezoc"] = false
	gs5.unit_state["IC5585"]["mp_spent"] = 0.0
	gs5.unit_state["IC4962"]["mp_spent"] = 0.0
	var atk: Array = gs5.overrun_attackers("IC4962", "62.15")
	check_true("5.2a mixed stack includes air mobile", atk.has("IC5585"))
	check_true("5.2a mixed stack includes armor", atk.has("IC4962"))


func _init() -> void:
	_test_hexside_1962()
	_test_hexside_1945()
	_test_air_mobile_movement_and_retreat()
	_test_air_mobile_overrun()
	print("IC HEXSIDE AIRMOBILE  fails=%d" % fails)
	quit(0 if fails == 0 else 1)
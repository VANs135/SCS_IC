extends SceneTree

## Iron Curtain work acceptance: data pack loads for every scenario, era-aware
## tables/geometry survive the trip, stacking/supply/VP hooks answer, the tension
## track advances, and the 1962 three-roll CRT resolver returns a valid detail.
## 运行：godot --headless --path . --script tests/test_ic_work.gd

const WORK_ID := "iron-curtain"
const HexGridScript = preload("res://scripts/core/hexgrid.gd")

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


func _init() -> void:
	var ids := ["10.1", "10.2", "10.3", "10.4", "10.5", "10.6", "10.7", "10.8"]
	for sid in ids:
		var gs = GameState.new()
		check_true("load " + sid, gs.load_work(WORK_ID, sid))
	var gs = GameState.new()
	gs.load_work(WORK_ID, "10.3")
	var p = gs.profile
	check("work_id", p.work_id, WORK_ID)
	check("sides", p.side_ids(), ["nato", "wp"])
	check("stacking", p.stacking_limit(), 2)
	check("era 10.3", p.era(), 1962)
	# 6.0 / 1.2a：所有剧本从 Run-Up 开局（含 1962+）。
	check("mode 10.3", p.mode, "runup")
	check("normalize 39.10", p.normalize_hex("39.10", gs.hexes), "39.10")
	check("normalize 8.13", p.normalize_hex("8.13", gs.hexes), "8.13")
	# 地图库由用户持续修订：格数跟 work.json 的 mapHexCount 对账，不写死某一版数字。
	var wj = JSON.parse_string(FileAccess.get_file_as_string("res://data/works/ic/work.json"))
	check("map hex_count", gs.hexes.size(), int((wj as Dictionary).get("mapHexCount", -1)))
	# 导入器收口：work.json 元数据必须来自 works-ic 源（不再写死旧版本/旧备注）。
	var dv := str((wj as Dictionary).get("dataVersion", ""))
	check_true("work dataVersion from source (%s)" % dv, dv != "" and dv != "2026-12-26-ic-batch6-map")
	check("work status from source", str((wj as Dictionary).get("status", "")), "four-layers-ready")
	check_true("work dataAudit round >= 3", int(((wj as Dictionary).get("dataAudit") as Dictionary).get("round", 0)) >= 3)
	# S3 备选初设与勘误透传（10.5 / 10.6）。
	for sid_alt in ["10.5", "10.6"]:
		var sd_alt: Dictionary = JSON.parse_string(
			FileAccess.get_file_as_string("res://data/works/ic/scenario_%s.json" % sid_alt.replace(".", "_")))
		var alt: Array = sd_alt.get("alternateSetup", [])
		check("%s alternateSetup kept" % sid_alt, alt.size(), 1)
		if alt.size() == 1:
			check("%s alt unit" % sid_alt, str((alt[0] as Dictionary).get("unit", "")), "IC5660")
			check("%s alt hex" % sid_alt, str((alt[0] as Dictionary).get("hex", "")), "27.28")
			var ae0: Dictionary = alt[0]
			check("%s alt A/D/M match IC5660 4-4-8" % sid_alt,
				[int(ae0.get("a", 0)), int(ae0.get("d", 0)), int(ae0.get("m", 0))], [4, 4, 8])
			check_true("%s alt raw keeps errata 5-5-9" % sid_alt,
				str(ae0.get("raw", "")).contains("5-5-9"))
		check_true("%s alternateSetupNote kept" % sid_alt,
			str(sd_alt.get("alternateSetupNote", "")).contains("S3"))
		check_true("%s errata fields kept" % sid_alt,
			sd_alt.has("errataApplied") and sd_alt.get("errataApplied") is Array)
	var rj = JSON.parse_string(FileAccess.get_file_as_string("res://data/works/ic/rules.json"))
	if rj is Dictionary:
		var es3 := {}
		var elist = (rj as Dictionary).get("errata", [])
		if elist is Array:
			for raw in elist:
				if raw is Dictionary and str((raw as Dictionary).get("id", "")) == "S3":
					es3 = raw
					break
		check("S3 errata layer = 10.5 & 10.6", str(es3.get("layer", "")), "L3 作品/剧本 10.5 与 10.6")
		check("S3 errata affected clauses", es3.get("affected_clause_ids", []), ["IC-10.5", "IC-10.6"])
	# geometry: a known neighbour pair must be distance 1 (pointy-top cube)
	var k0 := "39.10"
	var nb0: String = str(gs.hexes[k0]["nb"][0])
	if nb0 != "":
		check("pointy distance 1", HexGridScript.distance(k0, nb0), 1)
	# TEM movement values
	check("TEM Open mech", p.terrain_mp(gs.tec, "Open", "clear", true), 1.0)
	check("TEM Mountain mech", p.terrain_mp(gs.tec, "Mountain", "clear", true), 5.0)
	check("TEM Mountain leg", p.terrain_mp(gs.tec, "Mountain", "clear", false), 2.0)
	check("TEM Rough mech", p.terrain_mp(gs.tec, "Rough", "clear", true), 2.0)
	check("road Highway", p.road_mp(gs.tec, "Highway", "clear", true), 0.5)
	# 3.1b 多地形：map 的 terrains 是集合（live terrains_present + 聚落），有效地形取集合里 MP 最高者。
	var multi := 0
	var max_set := 0
	var mtn_open := ""
	for k in gs.hexes:
		var ts: Array = gs.hexes[k].get("terrains", [])
		if ts.size() > 1:
			multi += 1
		max_set = maxi(max_set, ts.size())
		if mtn_open == "" and ts.has("Mountain") and ts.has("Open"):
			mtn_open = str(k)
	check_true("map carries multi-terrain sets (%d multi, max %d)" % [multi, max_set], multi > 0)
	if mtn_open != "":
		check("3.1b multi-terrain takes the highest MP (%s)" % mtn_open,
			gs.terrain_mp(mtn_open), p.terrain_mp(gs.tec, "Mountain", "clear", false))
	var tdb: Dictionary = gs.map.get("meta", {}).get("terrain_db", {})
	check_true("terrain_db registered in map meta", not tdb.is_empty())
	var bp: Dictionary = tdb.get("border_pairs", {})
	check_true("border pairs registered (iron_curtain/national/loc_1945)",
		int(bp.get("iron_curtain", 0)) > 0 and int(bp.get("national", 0)) > 0 and int(bp.get("loc_1945", 0)) > 0)
	# stacking exemption: air units do not count
	check_true("air exempt stacking", not p.counts_for_stacking({"class": "air"}))
	check_true("armor counts stacking", p.counts_for_stacking({"class": "armor"}))
	# supply: IC treats units as supplied (no lingering SCS trace)
	check("supply_rules_ready", p.supply_rules_ready("wp"), false)
	check_true("wp supply sources non-empty", not p.supply_sources(gs.hexes, "wp").is_empty())
	# VP readout structure
	var vp: Dictionary = p.compute_vp(gs)
	check_true("vp has details", vp.has("details"))
	# tension track: level 0, roll 4-6 -> +1 ; roll 1-3 -> no change
	check("tension 0 roll 5", p.rules.tension_next(0, 5), 1)
	check("tension 0 roll 2", p.rules.tension_next(0, 2), 0)
	check("tension 2 roll 6", p.rules.tension_next(2, 6), 4)
	# air superiority index from modified roll
	check("airsup roll 7 contested", p.rules.air_sup_index(7), 2)
	check("airsup roll 2 wp", p.rules.air_sup_index(2), 0)
	# 1945 scenario opens in run-up
	var g45 = GameState.new()
	g45.load_work(WORK_ID, "10.1")
	check("era 10.1", g45.profile.era(), 1945)
	check("mode 10.1", g45.profile.mode, "runup")
	check("1945 work resolver empty", g45.profile.roll_combat_work(g45, "39.10", [], false), {})
	# 1962 three-roll resolver: construct an adjacent attack and verify detail shape
	var atk := ""
	var def := ""
	for uid in gs.unit_state:
		var d: Dictionary = gs.unit_def(uid)
		if str(d.get("side", "")) == "wp" and atk == "":
			atk = str(uid)
		if str(d.get("side", "")) == "nato" and def == "":
			def = str(uid)
	if atk != "" and def != "":
		var dhx: String = str(gs.unit_state[def]["hex"])
		var ahx: String = str(gs.hexes[dhx]["nb"][0])
		if ahx != "" and gs.hexes.has(ahx):
			gs.unit_state[atk]["hex"] = ahx
			var detail: Dictionary = p.roll_combat_work(gs, dhx, [atk], false)
			check_true("1962 resolver ok", bool(detail.get("ok", false)))
			check_true("1962 has atk_loss", detail.has("atk_loss"))
			check_true("1962 has def_loss", detail.has("def_loss"))
			check_true("1962 has def_retreat", detail.has("def_retreat"))
			check_true("1962 has protect plan", detail.has("ic_protect"))
	# 参谋军情：MOVEMENT / EXPLOITATION 阶段（_phase_advice 未覆盖）也要出文字，不能读已删的 operations。
	var DeskScript = preload("res://scripts/ai/ai_command_desk.gd")
	var desk = DeskScript.new()
	g45.reinforcement_hold_pending = false
	var own_unit := ""
	for uid in g45.unit_state:
		if g45.is_on_map(uid) and g45.unit_side(uid) == g45.active_side:
			own_unit = str(uid)
			break
	for ph in [GameState.Phase.MOVEMENT, GameState.Phase.EXPLOITATION]:
		g45.phase = ph
		check("desk report %d idle" % ph, desk.report(g45, ""),
			"司令，我在听。您可以先点选一支部队，再告诉我目的地。")
		if own_unit != "":
			var own_line: String = desk.report(g45, own_unit)
			check_true("desk report %d own unit" % ph, own_line.begins_with("司令，") and own_line.find("现在位于") > 0)
	print("IC WORK  fails=%d" % fails)
	quit(0 if fails == 0 else 1)
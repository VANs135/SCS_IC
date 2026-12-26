class_name IcRules
extends RefCounted

## Iron Curtain special-rule data + adjudication helpers.
## Loads the work's printed clauses/charts (data layer) and answers work-specific
## questions: era, tension track, air superiority track, road year, NATO collapse
## reasons, early-era abbreviated-supply CRT DRM, and the 1962 three-roll CRT procedure.
## No rule value is invented; everything traces to data/works/ic/*.json.

var rules_data: Dictionary = {}
var profile_data: Dictionary = {}
var tracks: Dictionary = {}
var roads: Dictionary = {}
var nuclear: Dictionary = {}
var chemical: Dictionary = {}
var air_loss: Dictionary = {}
var crt45: Dictionary = {}
var crt62: Dictionary = {}
var tec45: Dictionary = {}
var tec62: Dictionary = {}
var era_split := 0


func _read(dir: String, fn: String) -> Dictionary:
	var f := FileAccess.open(dir + fn, FileAccess.READ)
	if f == null:
		return {}
	var p = JSON.parse_string(f.get_as_text())
	return p if p is Dictionary else {}


func load_all(dir: String) -> void:
	rules_data = _read(dir, "rules.json")
	profile_data = _read(dir, "profile.json")
	tracks = _read(dir, "tracks.json")
	roads = _read(dir, "roads.json")
	nuclear = _read(dir, "nuclear.json")
	chemical = _read(dir, "chemical.json")
	air_loss = _read(dir, "air_loss.json")
	crt45 = _read(dir, "crt_1945.json")
	crt62 = _read(dir, "crt_1962.json")
	tec45 = _read(dir, "tec_combat_1945.json")
	tec62 = _read(dir, "tec_combat_1962_1989.json")
	era_split = int(profile_data.get("eraSplit", 0))


static func era_of(scenario: Dictionary) -> int:
	return int(scenario.get("era", 1962))


func combat_tec(era: int) -> Dictionary:
	return tec45 if era <= era_split else tec62


# ---------------------------------------------------------------- tension track
## Roll one die at end of a Run-Up turn under the current level; return new level.
func tension_next(level: int, roll: int) -> int:
	for lv in tracks.get("tension", {}).get("levels", []):
		if int(lv.get("level", -1)) == level:
			if _in_range(lv.get("plus2"), roll):
				return mini(level + 2, 5)
			if _in_range(lv.get("plus1"), roll):
				return mini(level + 1, 5)
			return level
	return level


## Air Superiority track: 2d6 + DRM -> level index 0..4.
func air_sup_index(modified_roll: int) -> int:
	var levels: Array = tracks.get("airSuperiority", {}).get("levels", [])
	for i in levels.size():
		if _in_range(levels[i].get("range"), modified_roll):
			return i
	return 2


func air_sup_level(idx: int) -> Dictionary:
	var levels: Array = tracks.get("airSuperiority", {}).get("levels", [])
	return levels[idx] if idx >= 0 and idx < levels.size() else {}


## 7.3e: this side's Potential Loss Value at the air superiority level idx.
func potential_loss_value(idx: int, side: String) -> int:
	var pl = air_sup_level(idx).get("potentialLoss", {})
	return int(pl.get(side, 0)) if pl is Dictionary else 0


## 7.6b: classes this side may air drop at Air Superiority Level idx (airDrop row).
func airdrop_classes(idx: int, side: String) -> Array:
	var ad = air_sup_level(idx).get("airDrop", {})
	if not (ad is Dictionary):
		return []
	var arr = ad.get(side, [])
	return arr if arr is Array else []


## 3.2 weather table: 1-2 Soup, 3-6 Fair.
func weather_for(roll: int) -> String:
	for row in tracks.get("weather", {}).get("table", []):
		if _in_range(row.get("roll"), roll):
			return str(row.get("weather", "Fair"))
	return "Fair"


## 7.3e Loss Resolution Table (air_loss.json): destroyed / recovery / no_effect.
func air_loss_result(roll: int) -> String:
	for row in air_loss.get("rows", []):
		if _in_range(row.get("roll"), roll):
			var r := str(row.get("result", "")).to_lower()
			if r.contains("destroy"):
				return "destroyed"
			if r.contains("recovery"):
				return "recovery"
			return "no_effect"
	return "no_effect"


## 7.4: TEC Air Strike Success Value of the target hex's in-hex terrain.
func airstrike_success(era: int, terrain_names: Array) -> int:
	return IcTables.airstrike_success(combat_tec(era), terrain_names)


# ---------------------------------------------------------------- special munitions tables (7.5b / 7.5c)
## 7.5b / 7.5d: Nuclear Weapons Table — initial strike 1-2 none / 3-5 step / 6 elim;
## entry 1-3 none / 4-6 step. Values read from nuclear.json.
func nuclear_strike_result(roll: int) -> String:
	return _munitions_table_result(nuclear, "strike", roll)


func nuclear_entry_result(roll: int) -> String:
	return _munitions_table_result(nuclear, "entry", roll)


## 7.5c: Chemical Weapons Table — strike 1-3 none / 4-6 step; entry by side.
func chemical_strike_result(roll: int) -> String:
	return _munitions_table_result(chemical, "strike", roll)


func chemical_entry_result(roll: int, side: String) -> String:
	return _munitions_table_result(chemical, "entry_nato" if side == "nato" else "entry_wp", roll)


func _munitions_table_result(src: Dictionary, col: String, roll: int) -> String:
	for row in src.get("rows", []):
		if _in_range(row.get("one_die"), roll):
			var v := str(row.get(col, "-")).strip_edges().to_lower()
			if v.begins_with("elim"):
				return "elim"
			if v.begins_with("step"):
				return "step"
			return "none"
	return "none"


static func _in_range(spec, roll: int) -> bool:
	if spec == null:
		return false
	var s := str(spec).strip_edges().to_lower()
	if s == "" or s == "-":
		return false
	if s.contains("or less"):
		return roll <= int(s.split(" ")[0])
	if s.contains("or more"):
		return roll >= int(s.split(" ")[0])
	if s.contains("-"):
		var p := s.split("-")
		return roll >= int(p[0]) and roll <= int(p[1])
	if s.is_valid_int():
		return roll == int(s)
	return false


# ---------------------------------------------------------------- road year
func road_primary_colors(era: int) -> Array:
	var years: Dictionary = roads.get("years", {})
	var ykey := str(era)
	if not years.has(ykey):
		var best := -1
		for y in years:
			var yi := int(y)
			if yi <= era and yi > best:
				best = yi
		ykey = str(best) if best > 0 else _min_year()
	return years.get(ykey, {}).get("primary", ["White"])


func _min_year() -> String:
	var best := -1
	for y in roads.get("years", {}):
		var yi := int(y)
		if best < 0 or yi < best:
			best = yi
	return str(best) if best > 0 else "0"


# ---------------------------------------------------------------- early-era supply DRM
## Abbreviated early-era supply (4.3h): effects limited to CRT DRMs.
## defender_oos + attacker stacks oos (None/Some/All/Any) -> drm.
func drm_1945(defender_oos: bool, attacker_oos: String) -> int:
	for row in crt45.get("drm", []):
		var d_oos := str(row.get("defender_oos", "")) == "Yes"
		if d_oos != defender_oos:
			continue
		var a := str(row.get("attacker_stacks_oos", ""))
		if a == attacker_oos or (a == "Any" and attacker_oos != "None"):
			return int(str(row.get("drm", "+0")).replace("+", ""))
	return 0


# ---------------------------------------------------------------- collapse reasons
# 8.2 的五个 Victory Reasons：战略 3 项（核释放 / 化释放 / Northern Sea Lanes）
# + 地理 2 项（鲁尔三城 / 莱茵河以西 ≥3 格）。战略项与 8.3 核袭占格要看特种弹药
# 状态（mun = IcMunitions 模块；传 null 时战略项按“未获得”算、8.3 不生效）。
const RUHR_HEXES := ["35.31", "34.31", "35.29"]
const BORNHOLM_HEXES := ["53.5"]
const COPENHAGEN_HEX := "57.11"
const NORTH_SEA_PORTS := ["44.24", "47.24", "46.28", "58.22", "48.20", "50.19", "47.18", "47.26"]
const NORTH_SEA_PORTS_NEEDED := 6
const WEST_RHINE_HEXES_NEEDED := 3
const COLLAPSE_REASON_IDS := ["natoNuclearRelease", "natoChemicalRelease",
	"northernSeaLanes", "ruhr", "westOfRhine"]


## 8.1 / 8.2 原文「WP units currently occupy」：只看此刻格内有没有存活的 WP 单位，
## 不看 control（control 记的是最后一次进入该格的阵营，单位离开后仍会保留）。
func wp_occupies_hex(state, hx: String) -> bool:
	return not state.hex_units_side(hx, "wp").is_empty()


## 8.3 / 8.3a / 8.3b：某格在 8.2 理由里算不算「WP 占领」。
func wp_held_hex(state, hx: String, mun = null) -> bool:
	if mun != null:
		var nk: Dictionary = mun.nuke_at(hx)
		if not nk.is_empty():
			# 8.3：NATO 核袭过的格直接算 WP 占领（不需要幸存单位）。
			if bool(nk.get("nato", false)):
				return true
			# 8.3a：WP 自己核袭的格，须有 WP 单位此刻幸存于该格才算占领。
			return not state.hex_units_side(hx, "wp").is_empty()
		# 8.3b：化学打击不改变归属，Chem 标记不参与判定。
	return wp_occupies_hex(state, hx)


## 8.2 逐条理由（id / 中文标签 / 是否成立），崩溃检定、VP 读数与测试共用。
func collapse_reasons(state, _berlin_hexes: Array, mun = null) -> Array:
	var out: Array = []
	var nato_n: bool = mun != null and mun.is_released("nato", "nuclear")
	var wp_n: bool = mun != null and mun.is_released("wp", "nuclear")
	out.append({"id": "natoNuclearRelease", "label": "NATO 核释放而华约未核释放",
		"ok": nato_n and not wp_n})
	var nato_c: bool = mun != null and mun.is_released("nato", "chemical")
	var wp_c: bool = mun != null and mun.is_released("wp", "chemical")
	out.append({"id": "natoChemicalRelease", "label": "NATO 化释放而华约未化释放",
		"ok": nato_c and not wp_c})
	out.append({"id": "northernSeaLanes", "label": "Northern Sea Lanes 受威胁（8.2a）",
		"ok": _sea_lanes_threatened(state, mun)})
	var ruhr_ok := true
	for hx in RUHR_HEXES:
		if not wp_held_hex(state, str(hx), mun):
			ruhr_ok = false
	out.append({"id": "ruhr", "label": "埃森 + 杜塞尔多夫 + 多特蒙德 全为 WP 占领", "ok": ruhr_ok})
	out.append({"id": "westOfRhine", "label": "莱茵河以西 ≥3 格被 WP 非空移进击单位占据",
		"ok": _west_of_rhine_hexes(state) >= WEST_RHINE_HEXES_NEEDED})
	return out


func collapse_reason_count(state, berlin_hexes: Array, mun = null) -> int:
	var n := 0
	for r in collapse_reasons(state, berlin_hexes, mun):
		if bool(r.get("ok", false)):
			n += 1
	return n


## 8.2a Bornholm 岛（53.5）：岛上无 NATO 单位、至少 1 个 WP 单位。
func bornholm_wp_controlled(state) -> bool:
	var has_wp := false
	var has_nato := false
	for hx in BORNHOLM_HEXES:
		if not state.hex_units_side(str(hx), "wp").is_empty():
			has_wp = true
		if not state.hex_units_side(str(hx), "nato").is_empty():
			has_nato = true
	return has_wp and not has_nato


## 8.2a WP 占据的北岸 8 港（含 8.3 核袭占格），返回满足条件的格键列表。
func sea_lane_ports_held(state, mun = null) -> Array:
	var out: Array = []
	for hx in NORTH_SEA_PORTS:
		if wp_held_hex(state, str(hx), mun):
			out.append(str(hx))
	return out


## 8.2a Northern Sea Lanes Threatened：Bornholm 岛在 WP 手 + Copenhagen（57.11）
## 被 WP 占 + 北岸 8 港占任意 6 个。
func _sea_lanes_threatened(state, mun) -> bool:
	if not bornholm_wp_controlled(state):
		return false
	if not wp_held_hex(state, COPENHAGEN_HEX, mun):
		return false
	return sea_lane_ports_held(state, mun).size() >= NORTH_SEA_PORTS_NEEDED


func west_of_rhine_hexes(state) -> int:
	return _west_of_rhine_hexes(state)


## 8.2 第 5 条：非空移、可进击的 WP 单位所占的莱茵河以西「格」数（按格计，不按单位计）。
func _west_of_rhine_hexes(state) -> int:
	var seen := {}
	for uid in state.unit_state:
		if bool((state.unit_state[uid] as Dictionary).get("eliminated", false)):
			continue
		var d: Dictionary = state.unit_def(uid)
		if str(d.get("side", "")) != "wp":
			continue
		if bool(d.get("air_mobile", false)) or not bool(d.get("exploit", false)):
			continue
		var hx: String = str((state.unit_state[uid] as Dictionary).get("hex", ""))
		if hx == "" or seen.has(hx):
			continue
		if _west_of_rhine(hx, state):
			seen[hx] = true
	return seen.size()


## 莱茵河走向近似（已知精度限制，地图库河网补全后再收紧）：
## 现图 major_river 格边在过河口/运河处不连续（例如 37.32–36.31 仅标
## `river`，North Sea 口部也无 major_river），按 major_river 割不出单连通
## 西岸，因此暂按 B 列带近似（B 列自东向西编号：B=1 东缘、B=35 西缘 →
## B ≥ 30 算西岸）。误差：鲁尔三城中 B=31 的 Essen/Düsseldorf 等东岸格会被
## 判成“河西”，待地图库河网补全后再按实际莱茵河格边收紧。
func _west_of_rhine(hx: String, state) -> bool:
	if not state.hexes.has(hx):
		return false
	var h: Dictionary = state.hexes[hx]
	var b := int(h.get("B", 99))
	return b >= 30


# ---------------------------------------------------------------- 1962 CRT
## Three-roll procedure (crt_1962.json procedure):
##  1. attacker rolls once per attacking STACK; only that stack's top unit suffers.
##  2. defender rolls once per UNIT in the target hex.
##  3. one retreat roll per combat (cancelled by No-Retreat terrain).
## Returns the engine combat detail dict + a forced-loss protection plan.
func resolve_1962(state, target_hx: String, attacker_ids: Array, is_overrun: bool,
		era: int) -> Dictionary:
	var strengths: Dictionary = state._combat_strengths(target_hx, attacker_ids, is_overrun)
	var atk := float(strengths.attack)
	var def := float(strengths.defense)
	var tec := combat_tec(era)
	var tnames: Array = state.terrain_names(target_hx)
	# 3.1a / 7.2b：格边战斗地形（全部攻击堆跨同一类格边；攻击方含 Air Mobile 则抵消）。
	var hs_terrain := ""
	if state.profile != null and state.profile.has_method("hexside_combat_terrain"):
		hs_terrain = str(state.profile.hexside_combat_terrain(state, target_hx, attacker_ids))
	var def_terrain: bool = IcTables.defender_terrain(tec, tnames) \
		or (hs_terrain != "" and IcTables.defender_terrain(tec, [hs_terrain]))
	var no_retreat: bool = IcTables.no_retreat_terrain(tec, tnames) \
		or (hs_terrain != "" and IcTables.no_retreat_terrain(tec, [hs_terrain]))
	var rows: Array = crt62.get("rows", [])
	# 7.2「odds determined normally using the SCS rules」：取整与列位交给通规 attack_column
	# （读 state.crt = 1962-1989 表；"1:1 (Shift Only)" 行不参与基列匹配）。
	var base: Dictionary = state.attack_column(atk, def)
	var pidx := int(base.get("index", -1))
	if pidx < 0:
		pidx = rows.size() - 1
	if def_terrain:
		pidx = mini(pidx + 1, rows.size() - 1)
	var row: Dictionary = rows[pidx] if pidx >= 0 and pidx < rows.size() else {}
	# attacker per-stack
	var stacks := {}
	for uid in attacker_ids:
		var hx: String = str(state.unit_state[uid]["hex"])
		if not stacks.has(hx):
			stacks[hx] = []
		stacks[hx].append(uid)
	var atk_failed := {}
	var atk_protect := {}
	for hx in stacks:
		var group: Array = stacks[hx]
		# 7.2a + 5.1c：每攻击堆只掷一次，损失由该堆实际参战的最强攻击力堆顶承担；
		# 同值堆顶由拥有者自选（GameState.stack_top）。
		var top: String = state.stack_top(group)
		var r: int = state.roll_d6()
		if _loss_hit(str(row.get("attacker_loss", "-")), r, state):
			atk_failed[top] = true
		for uid in group:
			if not atk_failed.has(uid):
				atk_protect[uid] = true
	# defender per-unit
	var def_ids: Array = state.hex_units(target_hx)
	var def_failed := {}
	var def_protect := {}
	for uid in def_ids:
		var r: int = state.roll_d6()
		if _loss_hit(str(row.get("defender_loss", "-")), r, state):
			def_failed[uid] = true
		else:
			def_protect[uid] = true
	# retreat roll
	var def_retreat := 0
	if not no_retreat:
		var rr: int = state.roll_d6()
		if _in_range(row.get("retreat_3hex"), rr):
			def_retreat = 3
		elif _in_range(row.get("retreat_2hex"), rr):
			def_retreat = 2
		elif _in_range(row.get("retreat_1hex"), rr):
			def_retreat = 1
		elif _in_range(row.get("retreat_none"), rr):
			def_retreat = 0
	if def_retreat > 0 and state.combat_retreat_units(def_ids).is_empty():
		def_retreat = 0
	var protect := {}
	for k in atk_protect:
		protect[k] = true
	for k in def_protect:
		protect[k] = true
	return {
		"ok": true, "attack": atk, "defense": def,
		"odds": str(row.get("odds", "")), "column": pidx,
		"shift": 1 if def_terrain else 0, "roll": 0, "roll_modifier": 0,
		"result": "A%dD%d%s" % [atk_failed.size(), def_failed.size(),
				("r%d" % def_retreat) if def_retreat > 0 else ""],
		"target": target_hx, "overrun": is_overrun, "alternate": false,
		"attacker_ids": attacker_ids.duplicate(), "defender_ids": def_ids,
		"atk_loss": atk_failed.size(), "atk_retreat": 0,
		"def_loss": def_failed.size(), "def_retreat": def_retreat,
		"ic_protect": protect, "ic_no_retreat": no_retreat,
	}


## Loss range test. "(1-3)" = roll a 1, then reroll; loss if reroll in 1-3.
func _loss_hit(spec: String, roll: int, state) -> bool:
	var s := spec.strip_edges()
	if s == "" or s == "-":
		return false
	if s.begins_with("(") and s.ends_with(")"):
		if roll != 1:
			return false
		var inner := s.substr(1, s.length() - 2)
		return _in_range(inner, state.roll_d6())
	return _in_range(s, roll)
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
var _west_rhine_cache: Dictionary = {}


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
# 8.2a 原文印 Hamburg (48.20) 是规则书排印笔误（非 OCR）：live 印面 48.20 在 Stör 河、无锚标且 port=0；
# Hamburg 港锚标在 46.20，同书 10.2 亦记 Hamburg (46.19, 46.20)。按地图印面港标取 46.20。
const NORTH_SEA_PORTS := ["44.24", "47.24", "46.28", "58.22", "46.20", "50.19", "47.18", "47.26"]
const NORTH_SEA_PORTS_NEEDED := 6
const WEST_RHINE_HEXES_NEEDED := 3
# 8.2 第 5 条：莱茵河西岸按 live `major_river` 连续干流割线判定。
# 干流连通分量锚点 33.31（Düsseldorf 西侧河格边），西岸种子取比利时/卢森堡；
# 只走可玩且属于允许五国的格，不跨 major_river 格边。
# 37.32–36.31 只有 `river` 是对的（那是支流，不属干流，不进割线）；北部入海口
# 也可能是别的水网格边，干流割线到 38.35/39.35 已把西岸封住，不需要补到海边。
# 割线/种子不可用，或西岸填充越过干流摸到东岸锚点格（割线没封住）时返回空集，
# 不再退回 B>=30 宽带近似（那条近似会把鲁尔等东岸格也算成西岸）。
const RHINE_ANCHOR_HEX := "33.31"
const RHINE_WEST_SEEDS := ["28.35", "25.35", "26.35"]
const RHINE_WEST_COUNTRIES := ["France", "Luxembourg", "Belgium", "Netherlands", "West Germany"]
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
		"ok": _west_of_rhine_hexes(state, mun) >= WEST_RHINE_HEXES_NEEDED})
	return out


func collapse_reason_count(state, berlin_hexes: Array, mun = null) -> int:
	var n := 0
	for r in collapse_reasons(state, berlin_hexes, mun):
		if bool(r.get("ok", false)):
			n += 1
	return n


## 主胜利条件（8.0 / 8.1 / 8.2 / 8.2a / 8.3）：victoryReasons 剧本不单独印胜利条件文本，
## 由这里按原文口径写成中文。剧本页简报（WorkCatalog.victoryText）与对局胜利窗
## （VictoryDetails）同源取用，免得两处文案对不上。
func main_victory_text(v: Dictionary) -> String:
	var berlin_txt := _hex_list_text(v.get("berlinTriggerHexes", []), "柏林四格")
	var war_turns := int(v.get("warTurns", 10))
	var lines: Array = []
	lines.append("华约胜：占满柏林四格（%s）并取得至少 1 条胜利理由，之后每回合结束掷 1 骰，骰点 ≤ 当前胜利理由数 → 北约崩溃（8.1 / 8.2）。" % berlin_txt)
	lines.append("北约胜：战争第 %d 回合结束北约仍未崩溃（8.0）。" % war_turns)
	lines.append("胜利理由（8.2）：① 北约释放核武器而华约未释放；② 北约释放化学武器而华约未释放；③ 北方海上航道受威胁（8.2a）；④ 华约占埃森、杜塞尔多夫、多特蒙德三格；⑤ 至少 3 个非空中机动、可进击的华约单位位于莱茵河以西。")
	lines.append("8.3：北约核爆过的格视为华约占领；华约自己核爆的格须有华约单位幸存才算（8.3a）。")
	return "\n".join(lines)


## 对局胜利窗逐条列出的主胜利条件（比剧本页简报更细，8.2a 给出全部格号）。
func main_victory_lines(v: Dictionary) -> Array:
	var berlin_txt := _hex_list_text(v.get("berlinTriggerHexes", []), "柏林四格")
	var war_turns := int(v.get("warTurns", 10))
	var ruhr := _hex_list_array(RUHR_HEXES)
	var born := _hex_list_text(BORNHOLM_HEXES, "博恩霍姆岛")
	var ports := _hex_list_text(NORTH_SEA_PORTS, "")
	var lines: Array = []
	lines.append("主胜利条件（8.0；本剧本不另印胜利条件文本）。")
	lines.append("华约胜：占据柏林全部四格（%s）并取得至少 1 条胜利理由后，每回合结束掷 1 骰，骰点 ≤ 当前胜利理由数 → 北约崩溃（8.1 柏林触发 / 8.2 崩溃检定）。" % berlin_txt)
	lines.append("北约胜：撑到战争第 %d 回合结束北约仍未崩溃（8.0）。" % war_turns)
	lines.append("胜利理由（8.2 / 8.2a，共 5 条）：")
	lines.append("① 北约释放核武器而华约未释放。")
	lines.append("② 北约释放化学武器而华约未释放。")
	lines.append("③ 北方海上航道受威胁（8.2a）：华约占博恩霍姆岛（%s）、哥本哈根（%s），并占 43.xx 以北 8 港中的 %d 个（%s）。" % [
		born, COPENHAGEN_HEX, NORTH_SEA_PORTS_NEEDED, ports])
	lines.append("④ 华约占埃森（%s）、杜塞尔多夫（%s）、多特蒙德（%s）。" % [
		str(ruhr[0]), str(ruhr[1]), str(ruhr[2])])
	lines.append("⑤ 至少 3 个非空中机动、可进击的华约单位位于莱茵河以西。")
	lines.append("8.3：北约核爆过的格视为华约占领；华约自己核爆的格须有华约单位幸存才算（8.3a）；化学打击不改变归属（8.3b）。")
	return lines


func _hex_list_array(raw) -> Array:
	var out: Array = []
	if raw is Array:
		for hx in raw:
			out.append(str(hx))
	return out


func _hex_list_text(raw, fallback: String) -> String:
	var arr := _hex_list_array(raw)
	if arr.is_empty():
		return fallback
	return " / ".join(PackedStringArray(arr))


## 8.2a Bornholm 岛（53.5）：岛上无 NATO 单位，且至少一格算 WP 占领（8.3 核袭占格）；
## WP 核袭格（8.3a）仍须有 WP 单位幸存，化学不改变归属（8.3b）。
func bornholm_wp_controlled(state, mun = null) -> bool:
	for hx in BORNHOLM_HEXES:
		if not state.hex_units_side(str(hx), "nato").is_empty():
			return false
	for hx in BORNHOLM_HEXES:
		if wp_held_hex(state, str(hx), mun):
			return true
	return false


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
	if not bornholm_wp_controlled(state, mun):
		return false
	if not wp_held_hex(state, COPENHAGEN_HEX, mun):
		return false
	return sea_lane_ports_held(state, mun).size() >= NORTH_SEA_PORTS_NEEDED


func west_of_rhine_hexes(state, mun = null) -> int:
	return _west_of_rhine_hexes(state, mun)


## 8.2 第 5 条：非空移、可进击的 WP 单位所占的莱茵河以西「格」数（按格计，不按单位计）。
## 8.3：被 NATO 核袭过的格一律算 WP 占领（「for all 8.2 purposes」），因此这些格
## 即使此刻格内没有 WP 单位也计入本条的 ≥3 格门槛（不受「非空移进击」限制）。
func _west_of_rhine_hexes(state, mun = null) -> int:
	var west: Dictionary = west_of_rhine_hex_set(state)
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
		if west.has(hx):
			seen[hx] = true
	if mun != null:
		for raw_hx in mun.nuke.keys():
			var hx := str(raw_hx)
			if seen.has(hx) or not west.has(hx):
				continue
			var nk: Dictionary = mun.nuke_at(hx)
			if bool(nk.get("nato", false)):
				seen[hx] = true
	return seen.size()


func _rhine_pair_key(a: String, b: String) -> String:
	return (a + "|" + b) if a < b else (b + "|" + a)


## 莱茵河干流割线：取 33.31 所在 `major_river` 连通分量的全部格边。
## 河上浮桥/道路仍带 major_river token，因此割线不会被桥断开。
func _rhine_major_cut_edges(state) -> Dictionary:
	var adj: Dictionary = {}
	var seen_edges: Dictionary = {}
	for raw in state.hexes:
		var a := str(raw)
		var h: Dictionary = state.hexes[raw]
		for raw_nb in h.get("nb", []):
			var b := str(raw_nb)
			if b == "" or not state.hexes.has(b):
				continue
			var pk := _rhine_pair_key(a, b)
			if seen_edges.has(pk):
				continue
			if not state.edge_kind(a, b).to_lower().contains("major_river"):
				continue
			seen_edges[pk] = true
			if not adj.has(a):
				adj[a] = []
			if not adj.has(b):
				adj[b] = []
			adj[a].append(b)
			adj[b].append(a)
	if not adj.has(RHINE_ANCHOR_HEX):
		return {}
	var comp := {RHINE_ANCHOR_HEX: true}
	var queue: Array = [RHINE_ANCHOR_HEX]
	while not queue.is_empty():
		var u := str(queue.pop_back())
		for raw_v in adj.get(u, []):
			var v := str(raw_v)
			if not comp.has(v):
				comp[v] = true
				queue.append(v)
	var cut := {}
	for raw_u in comp:
		var u := str(raw_u)
		for raw_v in adj.get(u, []):
			var v := str(raw_v)
			if comp.has(v):
				cut[_rhine_pair_key(u, v)] = true
	return cut


## 按连续 `major_river` 干流割线从左岸种子洪水填充；只走可玩且属于
## France/Luxembourg/Belgium/Netherlands/West Germany 的格。
## 割线/种子不可用，或西岸填到东岸锚点格（割线没封住）时返回空集。
func _compute_west_of_rhine(state) -> Dictionary:
	var cut := _rhine_major_cut_edges(state)
	if cut.is_empty():
		return {}
	var allowed := {}
	for c in RHINE_WEST_COUNTRIES:
		allowed[str(c)] = true
	var west := {}
	var queue: Array = []
	for raw_seed in RHINE_WEST_SEEDS:
		var s := str(raw_seed)
		if not state.hexes.has(s):
			continue
		var hs: Dictionary = state.hexes[s]
		if not bool(hs.get("playable", false)) or not allowed.has(str(hs.get("country", ""))):
			continue
		if not west.has(s):
			west[s] = true
			queue.append(s)
	if queue.is_empty():
		return {}
	while not queue.is_empty():
		var u := str(queue.pop_back())
		var hu: Dictionary = state.hexes[u]
		for raw_v in hu.get("nb", []):
			var v := str(raw_v)
			if v == "" or west.has(v) or not state.hexes.has(v):
				continue
			var hv: Dictionary = state.hexes[v]
			if not bool(hv.get("playable", false)):
				continue
			if not allowed.has(str(hv.get("country", ""))):
				continue
			if cut.has(_rhine_pair_key(u, v)):
				continue
			west[v] = true
			queue.append(v)
	# 割线封闭自检：西岸填充若摸到东岸锚点 33.31，说明干流 token 没封住西岸。
	if west.size() < 2 or west.has(RHINE_ANCHOR_HEX):
		return {}
	return west


## 8.2 第 5 条「莱茵河以西」格集合（含 Switzerland/Sweden 之外的西岸五国可玩格）。
## 结果按 state 实例缓存（以 hexes 数量作轻量失效判据）。
func west_of_rhine_hex_set(state) -> Dictionary:
	if state == null:
		return {}
	var sid: int = int(state.get_instance_id())
	var n: int = int(state.hexes.size())
	var c: Dictionary = _west_rhine_cache.get(sid, {})
	if not c.is_empty() and int(c.get("hexes_n", -1)) == n:
		return c.get("set", {})
	var result: Dictionary = _compute_west_of_rhine(state)
	_west_rhine_cache[sid] = {"hexes_n": n, "set": result}
	return result


func _west_of_rhine(hx: String, state) -> bool:
	return west_of_rhine_hex_set(state).has(hx)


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
	# 3.1a / 7.2b：格边战斗地形（全部攻方各自跨到某一种格边地形即生效，类型可不同；
	# 攻击方含 Air Mobile 则抵消）。
	var hs_terrains: Array = []
	if state.profile != null and state.profile.has_method("hexside_combat_terrains"):
		hs_terrains = state.profile.hexside_combat_terrains(state, target_hx, attacker_ids)
	var def_terrain: bool = IcTables.defender_terrain(tec, tnames) \
		or IcTables.defender_terrain(tec, hs_terrains)
	var no_retreat: bool = IcTables.no_retreat_terrain(tec, tnames) \
		or IcTables.no_retreat_terrain(tec, hs_terrains)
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
	# retreat roll（7.2d / 2.1e：No Retreat 地形或守军全是 0 MA 时不掷撤退骰；
	# 0 MA 单位永远 No Retreat，混堆里只有可动单位按撤退结果退）
	var def_retreat := 0
	var zero_ma_guard: bool = state.combat_retreat_units(def_ids).is_empty()
	if not no_retreat and not zero_ma_guard:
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
		"ic_protect": protect, "ic_no_retreat": no_retreat or zero_ma_guard,
		# 7.2a：骰子点名的名单（攻方=中签堆的参战堆顶，守方=中签单位）。
		# 拥有者在这几条上没有换人余地，落账时按这份名单直接算，不再让玩家指派。
		"ic_named_atk": atk_failed.keys(), "ic_named_def": def_failed.keys(),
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
class_name IcTables
extends RefCounted

## Iron Curtain table getters. TEM is a single movement chart; combat TEC and
## CRT are era-keyed (early postwar era vs 1962-1989). Values come from
## data/works/ic/*.json; nothing is invented here. The era boundary is data
## (eraSplit), never a year literal in this layer.

const IMPASSABLE := 1.0e9


static func _num(raw: String) -> float:
	var s := str(raw).strip_edges()
	if s == "" or s == "-" or s == "ot":
		return -1.0
	if s.contains("/"):
		var p := s.split("/")
		return float(p[0]) / float(p[1])
	if s.begins_with("+"):
		return float(s.substr(1))
	if s.is_valid_float():
		return float(s)
	return -1.0


static func tem_row(tem: Dictionary, terrain: String) -> Dictionary:
	for r in tem.get("rows", []):
		if str(r.get("terrain", "")) == terrain:
			return r
	return {}


## TEM movement cost for a terrain (mech vs leg column). Road/river rows are
## hexside effects handled elsewhere; here we answer in-hex terrain only.
## "P" is Prohibited: regular ground movement may not enter at all (Air Mobile
## flies over it but may not stop there, handled by profile.move_block_reason).
static func terrain_mp(tem: Dictionary, terrain: String, motorized: bool) -> float:
	var r := tem_row(tem, terrain)
	if r.is_empty():
		return 1.0
	var col := "mp_mech" if motorized else "mp_leg"
	var raw := str(r.get(col, r.get("mp_mech", "1"))).strip_edges()
	if raw.to_upper() == "P":
		return IMPASSABLE
	var v := _num(raw)
	return v if v >= 0.0 else 1.0


static func terrain_prohibited(tem: Dictionary, terrain: String) -> bool:
	var r := tem_row(tem, terrain)
	if r.is_empty():
		return false
	return str(r.get("mp_mech", "")).strip_edges().to_upper() == "P" \
		or str(r.get("mp_leg", "")).strip_edges().to_upper() == "P"


static func any_terrain_prohibited(tem: Dictionary, terrain_names: Array) -> bool:
	for t in terrain_names:
		if terrain_prohibited(tem, str(t)):
			return true
	return false


## 3.1h：沿路桥梁始终存在（不依赖道路是否升级，也不要求边上另印 bridge token）。
## 只认 Road（road* token）；有 river / major_river 即按桥取消该格边的水障碍。
static func edge_tokens(kind: String) -> Array:
	var out: Array = []
	for raw in str(kind).to_lower().split("+"):
		var t := str(raw).strip_edges()
		if t != "":
			out.append(t)
	return out


static func is_road_bridge_edge(kind: String) -> bool:
	var toks := edge_tokens(kind)
	if toks.has("bridge"):
		return true
	var has_road := false
	for t in toks:
		if str(t).begins_with("road"):
			has_road = true
			break
	if not has_road:
		return false
	return toks.has("river") or toks.has("major_river")


## 3.1a / 7.2b / TEM: the combat Terrain row for a hexside token string.
## A bridge (including 3.1h road+river automatic bridge) cancels river /
## major-river / sea-line hexside terrain. Ferry is listed in the TEC as Attack
## Not Allowed Across (not defender terrain); its row still answers the
## No-Retreat check as false. Heavy hexside tokens win if combined.
static func hexside_combat_terrain(kind: String) -> String:
	var k := str(kind).to_lower()
	if k == "":
		return ""
	if is_road_bridge_edge(k):
		return ""
	if k.contains("bridge"):
		return ""
	if k.contains("ferry"):
		return "Ferry (hex 56.15)"
	if k.contains("sea_line"):
		return "Sea Line"
	if k.contains("major_river"):
		return "Major River"
	if k.contains("river"):
		return "River/Canal"
	return ""


static func _combat_row(tec: Dictionary, terrain: String) -> Dictionary:
	for r in tec.get("rows", []):
		if str(r.get("terrain", "")) == terrain:
			return r
	return {}


## Defender Terrain applies if ANY in-hex terrain marks defender_terrain Yes.
static func defender_terrain(tec: Dictionary, terrain_names: Array) -> bool:
	for t in terrain_names:
		var r := _combat_row(tec, str(t))
		if str(r.get("defender_terrain", "-")).begins_with("Yes"):
			return true
	return false


static func no_retreat_terrain(tec: Dictionary, terrain_names: Array) -> bool:
	for t in terrain_names:
		var r := _combat_row(tec, str(t))
		if str(r.get("no_retreat", "-")).begins_with("Yes"):
			return true
	return false


## 7.4 / 3.1b(c): target-hex Air Strike Success Value. If more than one value
## applies in a hex, use the one most difficult to score a hit (the highest).
## 0 = no listed in-hex value applies (the hex is not strikeable; see airwar).
static func airstrike_success(tec: Dictionary, terrain_names: Array) -> int:
	var best := 0
	for t in terrain_names:
		var r := _combat_row(tec, str(t))
		var raw := str(r.get("airstrike_success", "-")).strip_edges()
		if raw == "" or raw == "-" or not raw.is_valid_int():
			continue
		best = maxi(best, int(raw))
	return best


## Early-era CRT: defender terrain shifts one column LEFT (toward lower odds).
## Engine columns run low->high odds, so left = -1. Applied once per combat.
static func combat_shift_left(tec: Dictionary, terrain_names: Array) -> int:
	return -1 if defender_terrain(tec, terrain_names) else 0


static func _min_year(roads: Dictionary) -> String:
	var best := -1
	for y in roads.get("years", {}):
		var yi := int(y)
		if best < 0 or yi < best:
			best = yi
	return str(best) if best > 0 else "0"


## Road MP by kind + era. kind from road_kind: Highway(white)/Road(gray|yellow)/
## Railroad. roads.json year table decides which colors are Primary that year.
static func road_mp(kind: String, era: int, roads: Dictionary) -> float:
	var mp: Dictionary = roads.get("mp", {})
	var primary := _num(str(mp.get("primary", "1/2")))
	var secondary := _num(str(mp.get("secondary", "1")))
	if kind == "Railroad" or kind == "Highway":
		return primary
	var years: Dictionary = roads.get("years", {})
	var ykey := str(era)
	if not years.has(ykey):
		var best := -1
		for y in years:
			var yi := int(y)
			if yi <= era and yi > best:
				best = yi
		ykey = str(best) if best > 0 else _min_year(roads)
	var prim: Array = years.get(ykey, {}).get("primary", [])
	if "Grey" in prim or "Yellow" in prim:
		return primary
	return secondary


## Pick the era CRT table from the crt.json container.
static func crt_for_era(crt: Dictionary, era: int, era_split: int) -> Dictionary:
	if era <= era_split:
		return crt.get("y1945", {})
	return crt.get("y1962_1989", {})


static func combat_tec_for_era(dir_read: Callable, era: int, era_split: int) -> Dictionary:
	if era <= era_split:
		return dir_read.call("tec_combat_1945.json")
	return dir_read.call("tec_combat_1962_1989.json")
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


static func edge_tokens(kind: String) -> Array:
	var out: Array = []
	for raw in str(kind).to_lower().split("+"):
		var t := str(raw).strip_edges()
		if t != "":
			out.append(t)
	return out


## Road token (road_white / road_gray / road_yellow ...); "railroad" does not start with "road".
static func _has_road_token(toks: Array) -> bool:
	for t in toks:
		if str(t).begins_with("road"):
			return true
	return false


static func has_road_token(kind: String) -> bool:
	return _has_road_token(edge_tokens(kind))


## P legend (TEM): Major River / Sea Line may be crossed by a Road or RR (footnote [3]:
## Sea Line attack is only allowed when the hexside can be crossed by a Road or RR).
static func has_road_or_rail_token(kind: String) -> bool:
	var toks := edge_tokens(kind)
	return _has_road_token(toks) or toks.has("railroad")


## 3.1b Exception + 3.1h: units moving along a Road have whatever bridge they need, so a
## Road over River/Canal cancels the +1; Road/RR/Ferry tokens also open the P hexsides
## (crossing only). Bridge glyphs are the Secondary Road Bridge feature itself.
static func is_road_bridge_edge(kind: String) -> bool:
	var toks := edge_tokens(kind)
	if toks.has("bridge"):
		return true
	if not _has_road_token(toks):
		return false
	return toks.has("river") or toks.has("major_river") or toks.has("sea_line")


## TEC MP Costs column. Secondary Road Bridge negates hexside costs (footnote [1]);
## Ferry is +3; P hexsides are passable only via a Road/RR (or a Bridge); River/Canal is
## +1 unless a Road bridges it (railroad alone is not a Road bridge). None of the
## road/railroad bridges count as a Secondary Road Bridge for Overrun (footnote [1]).
static func hexside_mp_cost(kind: String) -> float:
	var toks := edge_tokens(kind)
	if toks.is_empty():
		return 0.0
	if toks.has("bridge"):
		return 0.0
	if toks.has("ferry"):
		return 3.0
	if toks.has("sea_line") or toks.has("major_river"):
		if _has_road_token(toks) or toks.has("railroad"):
			return 0.0
		return IMPASSABLE
	if toks.has("river"):
		return 0.0 if _has_road_token(toks) else 1.0
	return 0.0


## 3.1a / 7.2b / TEM: the combat Terrain row for a hexside token string.
## - Secondary Road Bridge (printed bridge token): Defender Terrain "-", No Retreat "-".
## - Ferry: Attack Not Allowed Across (no defender terrain).
## - Major River / Sea Line: P hexsides STILL provide Terrain (Yes[2]/Yes[2,3]) and No
##   Retreat Yes when attacked across via a Road/RR (P legend), so road/rail tokens do
##   not cancel them; only the Bridge feature (row "-") or Air Mobile (3.1a) does.
## - River/Canal: road crossing has its needed bridge (3.1b) and loses the hexside terrain;
##   a bare river or railroad-only crossing keeps River/Canal Yes[2].
static func hexside_combat_terrain(kind: String) -> String:
	var toks := edge_tokens(kind)
	if toks.is_empty():
		return ""
	if toks.has("bridge"):
		return ""
	if toks.has("ferry"):
		return "Ferry (hex 56.15)"
	if toks.has("sea_line"):
		return "Sea Line"
	if toks.has("major_river"):
		return "Major River"
	if toks.has("river"):
		return "" if _has_road_token(toks) else "River/Canal"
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
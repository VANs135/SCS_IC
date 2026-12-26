extends RefCounted

## 地名取自当前作品地图。
var _state: GameState
var _places := {}


func _index(s: GameState) -> void:
	if _state == s:
		return
	_state = s
	_places.clear()
	for h in s.hexes:
		var cell: Dictionary = s.hexes[h]
		var raw = cell.get("city_name", cell.get("name", ""))
		if not raw is String or raw.strip_edges() == "" or not cell.get("on_map",true) or not cell.get("playable",true) or s.is_exit_hex(h):
			continue
		var key: String = raw.strip_edges().to_lower()
		if not _places.has(key):
			_places[key] = {"name":raw.strip_edges(), "hexes":[], "site":{}}
		_places[key].hexes.append(h)


static func _inside(s: GameState, h: String) -> bool:
	return s.hexes.has(h) and (not s.profile.has_method("in_play_area") or s.profile.in_play_area(h))


static func _multiple_areas(points: Array) -> bool:
	if points.size() < 2:
		return false
	var seen := [points[0]]
	var i := 0
	while i < seen.size():
		for h in points:
			if not seen.has(h) and HexGrid.distance(seen[i],h) <= 2:
				seen.append(h)
		i += 1
	return seen.size() != points.size()


func parse(s: GameState, line: String, coordinate: String) -> Dictionary:
	_index(s)
	var text := line.to_lower().replace("’","'")
	var matches := []
	for key in _places:
		if not key in text:
			continue
		# Son、Ede 等短名不能命中其他英文地名的一部分。
		var pos := text.find(key)
		var end := pos + str(key).length()
		if (pos > 0 and text[pos-1] >= "a" and text[pos-1] <= "z") or (end < text.length() and text[end] >= "a" and text[end] <= "z"):
			continue
		matches.append(key)
	var names := matches.filter(func(k): return not matches.any(func(other):return other != k and k in other))
	if names.size() > 1:
		return {"error":"请指定一个主目标，我将据此安排行军。"}
	var capture := _any(line, ["夺取","拿下","控制","占领","攻占","夺回","收复","夺下","攻取","夺占","抢占","进占"]) and not "控制区" in line
	var defend := _any(line, ["接防","守住","守备","防守","固守","驻守"])
	var verb := "夺取" if capture else ("驻守" if defend else "抵达")
	var points := []
	var site := {}
	var name := ""
	if not names.is_empty():
		var row: Dictionary = _places[names[0]]
		points = row.hexes.filter(func(h):return _inside(s, h))
		if points.is_empty():
			return {"error":"%s 不在当前作战范围内，请另指目标。" % row.name}
		name = row.name
		site = row.site
		if coordinate != "" and coordinate not in points:
			return {"error":"地名与坐标不符，请核对目的地。"}
		if "桥" in line and site.is_empty():
			return {"error":"请指定桥头坐标，以免把整座城当作桥梁目标。"}
	if coordinate != "":
		points = [coordinate]
		name = coordinate.replace("_Top.","").replace("_Bot.","")
		site = {}
	elif points.is_empty():
		if capture or _any(line, ["前往","抵达","赶往","开往","进驻","到达","开进","进占","向着","去往","攻向","赶到"]) \
				or ("向" in line and "推进" in line and not "向前推进" in line) \
				or (defend and line not in ["接防","守住","守备","防守","固守","驻守","接防要地","兼顾北撤与接防"] and not "北撤" in line):
			return {"error":"我没能确认这个地点。请用地图原名或指定一处坐标。"}
		return {}
	elif _multiple_areas(points) and site.is_empty():
		return {"error":"地图上有多处 %s，请用坐标指明其中一处。" % name}
	elif capture and site.is_empty() and s.profile.has_method("vp_map_hexes"):
		var vp: Array = s.profile.vp_map_hexes(s)
		var important := points.filter(func(h):return h in vp)
		if not important.is_empty():
			points = important
	return {"name": name, "verb":verb, "points":points, "site":site, "side":s.active_side, "ids":[], "cautious":false}


static func _any(line: String, words: Array) -> bool:
	return words.any(func(w):return w in line)


## 命令里写明的执行期限（「本回合」= 1，「N 个回合」= N）；没写返回 0。
static func duration_of(line: String) -> int:
	if RegEx.create_from_string("(本|这|当前|这个|这一|仅一|仅1)(个)?回合").search(line):
		return 1
	var hit := RegEx.create_from_string("([0-9]{1,2}|一|两|二|三|四|五|六|七|八|九|十)(个)?回合").search(line)
	if hit == null:
		return 0
	var count := hit.get_string(1).replace("两","二")
	return maxi(1,int(count) if count.is_valid_int() else "一二三四五六七八九十".find(count)+1)


static func title(m: Dictionary) -> String:
	return m.verb + " " + m.name


static func pending(s: GameState, m: Dictionary) -> Array:
	var points: Array = m.points
	if m.verb != "夺取":
		for uid in m.ids:
			if s.is_on_map(uid) and s.unit_side(uid) == m.side and s.unit_state[uid].hex in points:
				return []
		return points
	return points.filter(func(h):return s.control_of(h) != m.side or not s.enemy_units_at(h,m.side).is_empty())


static func report(s: GameState, m: Dictionary) -> String:
	var todo := pending(s,m)
	var heading := title(m)
	if todo.is_empty():
		return "司令，%s 的任务已完成。" % heading
	if not m.ids.any(func(u):return s.is_on_map(u)):
		return "司令，%s 的部队已不在战区，需要重新指定兵力。" % heading
	for h in todo:
		if not s.enemy_units_at(h,m.side).is_empty() and m.ids.any(func(u):return s.is_on_map(u) and HexGrid.distance(s.unit_state[u].hex,h)<=1):
			return "司令，部队已在 %s 接敌，尚未完成任务，请指示是否交战。" % m.name
	if m.verb == "夺取":
		return "司令，正执行%s的命令，尚有 %d 处要点未控制。" % [heading,todo.size()]
	return "司令，部队正奉命前往 %s。抵达后向您报告。" % m.name

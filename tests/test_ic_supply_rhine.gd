extends SceneTree

## Iron Curtain 批次 18/24：4.3h 1945 补给源（西缘/东缘）与友军抵消 EZOC；
## 8.2 莱茵河以西按 live 连续 major_river 干流割线判定。
## 运行：godot --headless --path . --script tests/test_ic_supply_rhine.gd

const WORK_ID := "iron-curtain"
const HexGridScript = preload("res://scripts/core/hexgrid.gd")

var fails := 0


class FakeSupplyState:
	var hexes: Dictionary = {}
	var zoc: Dictionary = {}
	var friendly: Dictionary = {}
	var enemy: Dictionary = {}
	var blocked_edges: Dictionary = {}

	func is_enemy_zoc(hx: String, _side: String) -> bool:
		return bool(zoc.get(hx, false))

	func hex_units_side(hx: String, _side: String) -> Array:
		return friendly.get(hx, [])

	func enemy_units_at(hx: String, _side: String) -> Array:
		return enemy.get(hx, [])

	func can_enter_for_zoc(_uid: String, from_hx: String, to_hx: String,
			_side_override: String = "", _respect: bool = true) -> bool:
		if blocked_edges.has(from_hx + "|" + to_hx):
			return false
		return hexes.has(to_hx)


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


func _fresh(scenario: String) -> GameState:
	var gs = GameState.new()
	gs.load_work(WORK_ID, scenario)
	return gs


func _test_supply_sources() -> void:
	for sc in ["10.1", "10.2"]:
		var gs = _fresh(sc)
		var p = gs.profile
		var nato_want: Array = []
		var wp_want: Array = []
		for k in gs.hexes:
			var hx := str(k)
			var h: Dictionary = gs.hexes[hx]
			if not bool(h.get("playable", false)):
				continue
			if int(h.get("B", 0)) == 35:
				nato_want.append(hx)
			# WP 东缘：B<=1 的边列 + 东邻（nb[0]）不在图上（live 00 半格列入库后，
			# 偶数行 B=0 是边缘，偶数行 B=1 不再是边缘）。
			if int(h.get("B", 0)) <= 1:
				var wnb: Array = h.get("nb", [])
				var east := str(wnb[0]) if wnb.size() == 6 else ""
				if east == "" or not gs.hexes.has(east):
					wp_want.append(hx)
		var nato: Array = p.supply_sources(gs.hexes, "nato")
		var wp: Array = p.supply_sources(gs.hexes, "wp")
		check("4.3h %s NATO sources = west map edge (B=35)" % sc,
			nato.size(), nato_want.size())
		check("4.3h %s WP sources = east map edge (B<=1 column, no east neighbour)" % sc,
			wp.size(), wp_want.size())
		var nato_ok := true
		for hx in nato:
			if int((gs.hexes[hx] as Dictionary).get("B", 0)) != 35:
				nato_ok = false
		check_true("4.3h %s NATO sources contain only B=35" % sc, nato_ok)
		var wp_ok := true
		for hx in wp:
			var wh: Dictionary = gs.hexes[hx]
			var wnb2: Array = wh.get("nb", [])
			var east2 := str(wnb2[0]) if wnb2.size() == 6 else ""
			if int(wh.get("B", 0)) > 1 or (east2 != "" and gs.hexes.has(east2)):
				wp_ok = false
		check_true("4.3h %s WP sources are all on the east map edge" % sc, wp_ok)
		check_true("4.3h %s 00-column 30.0 Wrocław is a WP supply source" % sc, wp.has("30.0"))
		check_true("4.3h %s even-row B=1 interior hex 42.1 is not a WP source" % sc, not wp.has("42.1"))
		check_true("4.3h %s odd-row B=1 edge hex 41.1 is a WP source" % sc, wp.has("41.1"))
		# 4.3h 补给源 = 友方地图边缘格，不是 Entry Area 红带：入场区沿「01 列」画，
		# 偶数行在 00 列入库后 01 列退居内陆（不再算补给源），其东邻的 00 列格才是边缘补给源。
		var ent_odd_total := 0
		var ent_odd_in := 0
		var ent_even_total := 0
		var ent_even_with00 := 0
		var ent_even_hit := 0
		var ent_even_00_ok := 0
		var ent_even_solo_ok := 0
		for letter in p.entry_areas:
			var area: Dictionary = p.entry_areas[letter]
			if str(area.get("side", "")) != "wp":
				continue
			for hx in area.get("hexes", []):
				var eh := str(hx)
				var row := int(eh.split(".")[0])
				if row % 2 == 1:
					ent_odd_total += 1
					if wp.has(eh):
						ent_odd_in += 1
				else:
					ent_even_total += 1
					var e0 := "%d.0" % row
					if gs.hexes.has(e0):
						# 有 00 列的偶数行：01 列退居内陆，边缘补给源是 00 列
						ent_even_with00 += 1
						if wp.has(eh):
							ent_even_hit += 1
						if wp.has(e0):
							ent_even_00_ok += 1
					else:
						# 没 00 列（第 1–3 行图幅被图表框截断）：该行 01 列本身就是东缘
						if wp.has(eh):
							ent_even_solo_ok += 1
		check_true("4.3h %s WP entry areas have both odd and even rows" % sc,
			ent_odd_total > 0 and ent_even_total > 0)
		check("4.3h %s every odd-row WP entry-area hex is a WP supply source" % sc,
			ent_odd_in, ent_odd_total)
		check("4.3h %s even-row entry hexes (01 col) are interior, not WP sources" % sc,
			ent_even_hit, 0)
		check("4.3h %s every even-row entry band hex has its 00-column edge escort as WP source" % sc,
			ent_even_00_ok, ent_even_with00)
		check("4.3h %s even rows without a 00 column keep their 01 hex as WP source" % sc,
			ent_even_solo_ok, ent_even_total - ent_even_with00)


func _line_fake(edge_b: int) -> Dictionary:
	var start := "10.10"
	var nbs: Array = HexGridScript.neighbors(start)
	var mid := str(nbs[0])
	var end := ""
	for raw in HexGridScript.neighbors(mid):
		var nb := str(raw)
		if nb != start and nb != "":
			end = nb
			break
	var f = FakeSupplyState.new()
	f.hexes = {
		start: {"B": 10, "playable": true},
		mid: {"B": 20, "playable": true},
		end: {"B": edge_b, "playable": true},
	}
	return {"state": f, "start": start, "mid": mid, "end": end}


func _test_trace_friendly_negates_ezoc() -> void:
	var gs = _fresh("10.1")
	var p = gs.profile
	for spec in [["nato", 35], ["wp", 1]]:
		var side := str(spec[0])
		var line := _line_fake(int(spec[1]))
		var f = line["state"]
		var start := str(line["start"])
		var mid := str(line["mid"])
		# Mid is in EZOC and has no friendly unit -> blocks the only trace.
		f.zoc[mid] = true
		check_true("4.3h %s enemy ZOC blocks trace" % side, p._trace_oos(f, start, side))
		# A friendly unit in that same hex negates the EZOC.
		f.friendly[mid] = ["FRIENDLY"]
		check_true("4.3h %s friendly unit negates EZOC on trace" % side,
			not p._trace_oos(f, start, side))
		# Sanity: with no EZOC the trace is also open.
		f.zoc[mid] = false
		f.friendly.erase(mid)
		check_true("4.3h %s clear trace is supplied" % side, not p._trace_oos(f, start, side))
		# 4.3h: enemy-occupied hexes block the trace even with no EZOC.
		f.enemy[mid] = ["ENEMY"]
		check_true("4.3h %s enemy-occupied mid hex blocks trace" % side,
			p._trace_oos(f, start, side))
		f.enemy.erase(mid)
		check_true("4.3h %s clear again after enemy removed" % side,
			not p._trace_oos(f, start, side))
		# A supply-source hex occupied by the enemy cannot feed the trace.
		var end := str(line["end"])
		f.enemy[end] = ["ENEMY"]
		check_true("4.3h %s enemy-occupied source hex is not a supply source" % side,
			p._trace_oos(f, start, side))
		f.enemy.erase(end)
		# EZOC on the source hex itself also blocks (friendly unit there negates it).
		f.zoc[end] = true
		check_true("4.3h %s EZOC on source hex blocks trace" % side,
			p._trace_oos(f, start, side))
		f.friendly[end] = ["FRIENDLY"]
		check_true("4.3h %s friendly unit negates EZOC on source hex" % side,
			not p._trace_oos(f, start, side))
		f.friendly.erase(end)
		f.zoc[end] = false
		# Hexside/terrain passability on the trace is checked too.
		f.blocked_edges[end + "|" + mid] = true
		check_true("4.3h %s impassable edge blocks trace" % side,
			p._trace_oos(f, start, side))
		f.blocked_edges.erase(end + "|" + mid)
		check_true("4.3h %s trace restored when edge opens" % side,
			not p._trace_oos(f, start, side))


func _test_west_of_rhine_from_continuous_major_river() -> void:
	var gs = _fresh("10.4")
	var p = gs.profile
	var rules = p.rules
	# 8.2 第 5 条：live major_river 干流连续，按河格边割出西岸集合（B>=30 旧近似已撤）。
	var west: Dictionary = rules.west_of_rhine_hex_set(gs)
	check("8.2 west-of-Rhine set = 146 hexes", west.size(), 146)
	check_true("8.2 west-of-Rhine: Netherlands 35.35 is west", west.has("35.35"))
	check_true("8.2 west-of-Rhine: Bonn 30.31 is west", west.has("30.31"))
	check_true("8.2 west-of-Rhine: Strasbourg 18.30 is west", west.has("18.30"))
	check_true("8.2 west-of-Rhine: Mainz 26.28 is west", west.has("26.28"))
	check_true("8.2 west-of-Rhine: Luxembourg 25.35 is west", west.has("25.35"))
	check_true("8.2 west-of-Rhine: Mannheim 23.27 is east bank",
		not rules._west_of_rhine("23.27", gs))
	check_true("8.2 west-of-Rhine: Essen 35.31 is east bank",
		not rules._west_of_rhine("35.31", gs))
	check_true("8.2 west-of-Rhine: Dortmund 35.29 is east bank",
		not rules._west_of_rhine("35.29", gs))
	check_true("8.2 west-of-Rhine: Cologne 32.31 is east bank",
		not rules._west_of_rhine("32.31", gs))
	check_true("8.2 west-of-Rhine: Düsseldorf 33.31 is east bank (anchor)",
		not rules._west_of_rhine("33.31", gs))
	check_true("8.2 west-of-Rhine: Düsseldorf 34.31 is east bank",
		not rules._west_of_rhine("34.31", gs))
	# 干流连续：33.31–33.32 与 36.31–36.32–37.32 都是 major_river；
	# 37.32–36.31 只有 river 是对的（支流，不属干流链，不进割线）。
	check_true("8.2 Rhine continuation 33.31-33.32 is major_river",
		gs.edge_kind("33.31", "33.32").contains("major_river"))
	check_true("8.2 Rhine continuation 36.31-36.32 is major_river",
		gs.edge_kind("36.31", "36.32").contains("major_river"))
	check_true("8.2 Rhine continuation 36.32-37.32 is major_river",
		gs.edge_kind("36.32", "37.32").contains("major_river"))
	check_true("8.2 37.32-36.31 is a river tributary, not part of the main stem",
		not gs.edge_kind("37.32", "36.31").contains("major_river") \
			and gs.edge_kind("37.32", "36.31").contains("river"))
	check_true("8.2 tributary 37.32/36.31 both on the east bank (not west)",
		not west.has("37.32") and not west.has("36.31"))
	# 割线封闭自检：西岸到「同属允许五国的可玩非西岸格」的对外边界全是水体格边
	# （major_river 系；这一带含北部三角洲，入海口不一定标 major_river）。
	var allowed: Array = ["France", "Luxembourg", "Belgium", "Netherlands", "West Germany"]
	var land_boundary: Array = []
	for raw_hx in west:
		var hx := str(raw_hx)
		for raw_nb in gs.hexes[hx].get("nb", []):
			var nb := str(raw_nb)
			if nb == "" or west.has(nb) or not gs.hexes.has(nb):
				continue
			var hn: Dictionary = gs.hexes[nb]
			if not bool(hn.get("playable", false)):
				continue
			if not allowed.has(str(hn.get("country", ""))):
				continue
			var kind := gs.edge_kind(hx, nb).to_lower()
			if kind.contains("river") or kind.contains("canal") or kind.contains("sea_line"):
				continue
			land_boundary.append("%s-%s" % [hx, nb])
	check("8.2 west-of-Rhine wall has no land boundary leak",
		land_boundary.size(), 0)
	# 收紧：割线（major_river）缺失时返回空集，不再退回 B>=30 宽带近似（259 格）。
	var gs2 = _fresh("10.4")
	for raw_hex in gs2.hexes.keys():
		var sides: Dictionary = gs2.hexes[raw_hex].get("hexsides", {})
		for side_key in sides.keys():
			var v := str(sides[side_key])
			if v.contains("major_river"):
				sides[side_key] = v.replace("major_river", "")
	check("8.2 no major_river cut -> empty west set (no B>=30 band)",
		gs2.profile.rules.west_of_rhine_hex_set(gs2).size(), 0)
	# 割线还在但封不住北端（把 38.35–39.35 这一段干流抹掉，两侧 hexsides 一起抹）→
	# 西岸会一路灌进东岸（模拟实测 736 格且含锚点 33.31）→ 封闭自检拦下，返回空集。
	var gs3 = _fresh("10.4")
	for raw_hex in gs3.hexes.keys():
		if str(raw_hex) != "38.35" and str(raw_hex) != "39.35":
			continue
		var sides3: Dictionary = gs3.hexes[raw_hex].get("hexsides", {})
		for side_key in sides3.keys():
			var v3 := str(sides3[side_key])
			if v3.contains("major_river"):
				sides3[side_key] = v3.replace("major_river", "")
	check("8.2 broken wall (north end) -> empty west set",
		gs3.profile.rules.west_of_rhine_hex_set(gs3).size(), 0)


func _init() -> void:
	_test_supply_sources()
	_test_trace_friendly_negates_ezoc()
	_test_west_of_rhine_from_continuous_major_river()
	print("IC SUPPLY RHINE  fails=%d" % fails)
	quit(1 if fails > 0 else 0)
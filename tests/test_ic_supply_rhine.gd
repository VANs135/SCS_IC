extends SceneTree

## Iron Curtain 批次 18：4.3h 1945 补给源（西缘/东缘）与友军抵消 EZOC；
## 8.2 莱茵河以西已知近似边界记录。
## 运行：godot --headless --path . --script tests/test_ic_supply_rhine.gd

const WORK_ID := "iron-curtain"
const HexGridScript = preload("res://scripts/core/hexgrid.gd")

var fails := 0


class FakeSupplyState:
	var hexes: Dictionary = {}
	var zoc: Dictionary = {}
	var friendly: Dictionary = {}

	func is_enemy_zoc(hx: String, _side: String) -> bool:
		return bool(zoc.get(hx, false))

	func hex_units_side(hx: String, _side: String) -> Array:
		return friendly.get(hx, [])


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
			if int(h.get("B", 0)) == 1:
				wp_want.append(hx)
		var nato: Array = p.supply_sources(gs.hexes, "nato")
		var wp: Array = p.supply_sources(gs.hexes, "wp")
		check("4.3h %s NATO sources = west map edge (B=35)" % sc,
			nato.size(), nato_want.size())
		check("4.3h %s WP sources = east map edge (B=1)" % sc,
			wp.size(), wp_want.size())
		var nato_ok := true
		for hx in nato:
			if int((gs.hexes[hx] as Dictionary).get("B", 0)) != 35:
				nato_ok = false
		check_true("4.3h %s NATO sources contain only B=35" % sc, nato_ok)
		var wp_ok := true
		for hx in wp:
			if int((gs.hexes[hx] as Dictionary).get("B", 0)) != 1:
				wp_ok = false
		check_true("4.3h %s WP sources contain only B=1" % sc, wp_ok)
		# WP east-edge set equals Entry Areas A-D on the current map snapshot.
		var ent := {}
		for letter in p.entry_areas:
			var area: Dictionary = p.entry_areas[letter]
			if str(area.get("side", "")) == "wp":
				for hx in area.get("hexes", []):
					ent[str(hx)] = true
		var same := true
		for hx in wp:
			if not ent.has(hx):
				same = false
		for hx in ent:
			if not wp.has(hx):
				same = false
		check_true("4.3h %s WP supply edge matches WP entry areas" % sc, same)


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


func _test_west_of_rhine_documented_limit() -> void:
	var gs = _fresh("10.4")
	var p = gs.profile
	var rules = p.rules
	# Current snapshot major_river is discontinuous, so B>=30 remains the documented
	# approximation; keep the known cases pinned until the map river net is closed.
	check("8.2 west-of-Rhine approximation: B=35 west", rules._west_of_rhine("35.35", gs), true)
	check("8.2 west-of-Rhine approximation: B=31 still in band", rules._west_of_rhine("35.31", gs), true)
	check("8.2 west-of-Rhine approximation: B=29 outside band", rules._west_of_rhine("35.29", gs), false)
	check_true("8.2 map snapshot major_river gap 37.32-36.31 documented",
		not gs.edge_kind("37.32", "36.31").contains("major_river"))


func _init() -> void:
	_test_supply_sources()
	_test_trace_friendly_negates_ezoc()
	_test_west_of_rhine_documented_limit()
	print("IC SUPPLY RHINE  fails=%d" % fails)
	quit(1 if fails > 0 else 0)
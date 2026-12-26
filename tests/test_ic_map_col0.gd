extends SceneTree

## Iron Curtain 00 列（B=0 东页边半格，hex_id N.0）落位验收：
## 用户补齐 00 列后（地图 2017 格）30.0（Wrocław）落位 → 10.1/10.2 初设 30.0 上那枚 WP 单位
## 与 10.6/10.8 的 Wrocław 1 VP 位生效；8 本剧本 hexNotInMap 与 map meta.known_gaps 都清空。
## 运行：godot --headless --path . --script tests/test_ic_map_col0.gd

const WORK_ID := "iron-curtain"
const COL0_PLAYABLE := ["4.0", "6.0", "8.0", "10.0", "12.0", "14.0", "16.0", "18.0", "20.0", "22.0", "24.0",
	"26.0", "28.0", "30.0", "32.0", "34.0", "36.0", "38.0", "40.0", "42.0", "44.0", "46.0", "48.0"]
const COL0_OCEAN := ["50.0", "52.0", "54.0"]
const SIDS := ["10.1", "10.2", "10.3", "10.4", "10.5", "10.6", "10.7", "10.8"]

var fails := 0
var passes := 0


func check(label: String, got, want) -> void:
	if str(got) == str(want):
		passes += 1
		print("PASS  ", label)
	else:
		fails += 1
		print("FAIL  ", label, "  got=", str(got), " want=", str(want))


func check_true(label: String, cond: bool) -> void:
	check(label, cond, true)


func _init() -> void:
	var map = JSON.parse_string(FileAccess.get_file_as_string("res://data/works/ic/map.json"))
	check_true("map.json parses", map is Dictionary)
	var hexes: Dictionary = map.get("hexes", {})
	var meta: Dictionary = map.get("meta", {})
	check("map hex_count == meta", hexes.size(), int(meta.get("hex_count", -1)))

	# --- 国别补齐（批次 24）：所有可玩格有国别；确认修正的格与地名导入
	var no_country := 0
	var no_city_name := 0
	var bad_city_name := 0
	var settle_n := 0
	for raw in hexes:
		var h0: Dictionary = hexes[raw]
		if bool(h0.get("playable", false)) and str(h0.get("country", "")) == "":
			no_country += 1
		if h0.get("settle") != null:
			settle_n += 1
			var cn = h0.get("city_name")
			if not (cn is String) or str(cn).strip_edges() == "":
				no_city_name += 1
			elif str(cn) == "City" or str(cn) == "MajorCity" or str(cn) == "Major City":
				bad_city_name += 1
	check("可玩格缺国别 = 0", no_country, 0)
	check("聚落格数 = 118", settle_n, 118)
	check("聚落格缺市名 = 0", no_city_name, 0)
	check("聚落格 city_name 不是聚落级别串", bad_city_name, 0)
	check("49.9 Rügen -> East Germany", hexes["49.9"]["country"], "East Germany")
	check("47.17 -> East Germany", hexes["47.17"]["country"], "East Germany")
	check("54.19 -> Denmark", hexes["54.19"]["country"], "Denmark")
	check("13.31 Upper Rhine east -> West Germany", hexes["13.31"]["country"], "West Germany")
	check("57.10 Malmö -> Sweden", hexes["57.10"]["country"], "Sweden")
	check("48.16 Wismar Bay -> East Germany", hexes["48.16"]["country"], "East Germany")
	check("56.10 Øresund -> Sweden", hexes["56.10"]["country"], "Sweden")
	check("47.26 city_name Wilhelmshaven", hexes["47.26"]["city_name"], "Wilhelmshaven")
	check("46.20 city_name Hamburg", hexes["46.20"]["city_name"], "Hamburg")
	check("46.20 Hamburg port=1", int(hexes["46.20"].get("port", 0)), 1)
	check("48.20 no port (8.2a 原文 48.20 是排印笔误)", int(hexes["48.20"].get("port", 0)), 0)

	# --- 00 列 26 格：23 个可玩格有国别、3 个 Ocean 不可玩
	var miss := 0
	for k in COL0_PLAYABLE:
		var h: Dictionary = hexes.get(k, {})
		if h.is_empty() or not bool(h.get("playable", false)) or str(h.get("country", "")) == "":
			miss += 1
	check("00 列 23 个可玩格全在且标了国别", miss, 0)
	for k in COL0_OCEAN:
		var h2: Dictionary = hexes.get(k, {})
		check_true(k + " 是 Ocean 不可玩", not h2.is_empty() and not bool(h2.get("playable", true))
			and str(h2.get("country", "")) == "")
	check("00 列 Hungary", hexes["4.0"]["country"], "Hungary")
	check("00 列 10.0 Hungary", hexes["10.0"]["country"], "Hungary")
	check("00 列 12.0 Czechoslovakia", hexes["12.0"]["country"], "Czechoslovakia")
	check("00 列 24.0 Czechoslovakia", hexes["24.0"]["country"], "Czechoslovakia")
	check("00 列 30.0 Poland", hexes["30.0"]["country"], "Poland")
	check("00 列 48.0 Poland", hexes["48.0"]["country"], "Poland")
	# 30.0 = Wrocław（City 聚落）
	check("30.0 settle City", hexes["30.0"]["settle"], "City")
	check_true("30.0 terrains 含 City", (hexes["30.0"]["terrains"] as Array).has("City"))
	for n in ["30.1", "29.1", "31.1"]:
		check_true("30.0 nb 含 " + n, (hexes["30.0"]["nb"] as Array).has(n))
	# 00 列上的国界/铁幕格边（从新格自己那侧看）
	check_true("10.0 有 border_iron_curtain 边", (hexes["10.0"].get("hexsides", {}) as Dictionary).values().has("border_iron_curtain"))
	check_true("12.0 有 border_iron_curtain 边", (hexes["12.0"].get("hexsides", {}) as Dictionary).values().has("border_iron_curtain"))
	check_true("24.0 有 border_national 边", (hexes["24.0"].get("hexsides", {}) as Dictionary).values().has("border_national"))
	check_true("10.0 有 sea_line 边（Lake Neusiedl）", (hexes["10.0"].get("hexsides", {}) as Dictionary).values().has("sea_line"))

	# --- 8 本剧本：引用格全在图内（hexNotInMap 全空），map meta.known_gaps 空
	check("map known_gaps 空", JSON.stringify(meta.get("known_gaps", [])), "[]")
	for sid in SIDS:
		var sc = JSON.parse_string(FileAccess.get_file_as_string("res://data/works/ic/scenario_%s.json" % sid.replace(".", "_")))
		check_true(sid + " parses", sc is Dictionary)
		check(sid + " hexNotInMap 空", JSON.stringify(sc.get("hexNotInMap", [])), "[]")
	var sc3 = JSON.parse_string(FileAccess.get_file_as_string("res://data/works/ic/scenario_10_3.json"))
	var ce: Array = sc3.get("runUp", {}).get("curtainEdges", [])
	for pk in ["10.0|11.1", "11.1|12.0", "12.0|12.1"]:
		check_true("10.3 runUp.curtainEdges 含 " + pk, ce.has(pk))

	# --- 10.6 / 10.8：Wrocław 1 VP 格 30.0 在图内可进；NATO 控制 30.0 时该 VP 位生效 +1
	for sid in ["10.6", "10.8"]:
		var gs = GameState.new()
		check_true("load " + sid, gs.load_work(WORK_ID, sid))
		check_true(sid + " 图含 30.0", gs.hexes.has("30.0"))
		check_true(sid + " 30.0 可进（playable）", bool(gs.hexes.get("30.0", {}).get("playable", false)))
		check(sid + " 30.0 country", str(gs.hexes.get("30.0", {}).get("country", "")), "Poland")
		var locs: Array = gs.scenario.get("victory", {}).get("locations", [])
		var wroc := {}
		for L in locs:
			if str(L.get("name", "")) == "Wrocław":
				wroc = L
		check(sid + " Wrocław hexes", JSON.stringify(wroc.get("hexes", [])), '["30.0"]')
		check(sid + " Wrocław vp", int(wroc.get("vp", 0)), 1)
		var vp0: Dictionary = gs.profile.compute_vp(gs)
		check_true(sid + " compute_vp 不出错", vp0.has("vp"))
		# 10.x 按实际「occupying」：把一枚不在胜利格上的 NATO 单位移进 30.0。
		var counted := {}
		for L in locs:
			for hx in (L.get("hexes", []) as Array):
				counted[str(hx)] = true
		var mover := ""
		for uid in gs.unit_state:
			var u := str(uid)
			if gs.is_alive(u) and gs.unit_side(u) == "nato" \
					and not counted.has(str(gs.unit_state[u].get("hex", ""))):
				mover = u
				break
		check_true(sid + " 找到可移入 30.0 的 NATO 单位", mover != "")
		if mover != "":
			gs.unit_state[mover]["hex"] = "30.0"
		var vp1: Dictionary = gs.profile.compute_vp(gs)
		check(sid + " 占 30.0 后 Wrocław VP +1", int(vp1.get("vp", -1)), int(vp0.get("vp", 0)) + 1)
		check_true(sid + " VP 明细含 Wrocław +1", (vp1.get("details", []) as Array).has("Wrocław +1"))

	# --- 10.1 / 10.2：初设 30.0 上那枚 WP 单位（IC5158）落位
	for sid in ["10.1", "10.2"]:
		var gs2 = GameState.new()
		check_true("load " + sid, gs2.load_work(WORK_ID, sid))
		check_true(sid + " 图含 30.0", gs2.hexes.has("30.0"))
		check_true(sid + " 初设 IC5158 已落位", gs2.unit_state.has("IC5158"))
		if gs2.unit_state.has("IC5158"):
			check(sid + " IC5158 hex", str(gs2.unit_state["IC5158"].get("hex", "")), "30.0")
			check(sid + " IC5158 side", gs2.unit_side("IC5158"), "wp")

	print("IC MAP COL0  passes=%d  fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
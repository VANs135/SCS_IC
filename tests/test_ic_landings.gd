extends SceneTree

## Iron Curtain Landings (7.6 / 2.3b) acceptance: Special Assets Box pool, Air Drops
## (7.6b), Amphibious Landings (7.6c), the never-return rule (7.6d) and Nuke/Chem
## entry rolls on landing (7.6e).
## 运行：godot --headless --path . --run res://tests/test_ic_landings.gd（--script 亦可）

const WORK_ID := "iron-curtain"

var fails := 0
var passes := 0


class DiceState extends GameState:
	var dice: Array = []
	var cursor := 0
	func roll_d6() -> int:
		undo_stack.clear()
		if not dice.is_empty():
			var v := int(dice[cursor % dice.size()])
			cursor += 1
			return v
		return super.roll_d6()


func check(label: String, got, want) -> void:
	if got == want:
		passes += 1
		print("PASS  ", label)
	else:
		fails += 1
		print("FAIL  ", label, "  got=", got, " want=", want)


func check_true(label: String, cond: bool) -> void:
	check(label, cond, true)


func _load(sid: String) -> DiceState:
	var gs := DiceState.new()
	var good: bool = gs.load_work(WORK_ID, sid)
	check_true("load " + sid, good)
	return gs


func _err_has(label: String, r: Dictionary, needle: String) -> void:
	var e := str(r.get("error", ""))
	check(label, e.contains(needle), true)


func _settle(h: Dictionary) -> String:
	var v = h.get("settle")
	if v == null:
		return "None"
	var s := str(v)
	return "None" if s == "" or s == "<null>" else s


func _plain(h: Dictionary) -> bool:
	if not bool(h.get("playable", false)):
		return false
	if str(h.get("natural", "")) != "Open":
		return false
	if h.get("entry_letter") != null and str(h.get("entry_letter")) != "":
		return false
	if _settle(h) != "None":
		return false
	return true


func _no_enemy(gs: GameState, hx: String, side: String) -> bool:
	for uid in gs.hex_units(hx):
		if gs.unit_side(str(uid)) != side:
			return false
	return true


# ---------------------------------------------------------------- pool / setup
func _test_pool() -> void:
	var gs := _load("10.3")
	var mod = gs.profile.landing_module()
	check_true("10.3 has a landings module", mod != null)
	var nato: Array = mod.pool_for("nato")
	var wp: Array = mod.pool_for("wp")
	check("10.3 nato box size", nato.size(), 2)
	# 勘误 S2：10.3 Special Assets 的 22 旅（IC5853 WG 22/1Geb Mtn Bde）归 NATO，且非空降/陆战/突击队，不入登陆池；
	# WP 池原误绑的 IC5231（Czech 22 AB Bde）撤出，剩 3 枚。
	check("10.3 wp box size", wp.size(), 3)
	var by_iid := {}
	for e in nato + wp:
		by_iid[str(e.get("iid", ""))] = e
	check("airborne IC5672 air only", [bool(by_iid["IC5672"]["air"]), bool(by_iid["IC5672"]["amp"])], [true, false])
	check("marine IC5549 amp only", [bool(by_iid["IC5549"]["air"]), bool(by_iid["IC5549"]["amp"])], [false, true])
	check_true("IC5672 name kept", str(by_iid["IC5672"]["name"]).contains("1/504"))
	# 2.3b：盒内单位不在图上、也不在增援表里（因而未被 _place_unit 注册）
	check("box units are not on the map", gs.unit_state.has("IC5672"), false)
	# 10.4 的突击队：两种登陆都能干
	var g4 := _load("10.4")
	var sf := {}
	for e in g4.profile.landing_pool("nato"):
		sf[str(e.get("iid", ""))] = e
	check("commando IC5573 both kinds", [bool(sf["IC5573"]["air"]), bool(sf["IC5573"]["amp"])], [true, true])
	# 10.1（1945 Run-Up）：盒里只有空降师，且 Run-Up 没有登陆阶段
	var g1 := _load("10.1")
	check("10.1 box holds only airborne", g1.profile.landing_pool("nato").size(), 3)
	check("10.1 runup has no landings phase", g1.profile.phase_order("wp").has("landings"), false)
	# 阶段顺序：登陆在 Ground Strikes 之前（1.4）；1962 剧本也按 6.0 从 Run-Up 开局，这里看战争回合的序。
	var gw := _load("10.3")
	gw.profile.mode = "war"
	var seq: Array = gw.profile.phase_order("wp")
	check_true("landings before groundStrikes (wp)", seq.find("landings") >= 0
		and seq.find("landings") + 1 == seq.find("groundStrikes"))
	var seqn: Array = gw.profile.phase_order("nato")
	check("nato turn opens with landings", str(seqn[0]), "landings")
	check("landings label", gw.profile.phase_label("landings"), "登陆")


# ---------------------------------------------------------------- 7.6d + basics
func _test_one_landing() -> void:
	var gs := _load("10.3")
	var mod = gs.profile.landing_module()
	# 找一个海滨空地（陆战队 IC5549 只能两栖）
	var hx := ""
	for k in gs.hexes:
		var kk := str(k)
		var h: Dictionary = gs.hexes[kk]
		if not bool(h.get("playable", false)):
			continue
		if _settle(h) != "None":
			continue
		if not _no_enemy(gs, kk, "wp"):
			continue
		if gs.hex_units(kk).size() >= 2:
			continue
		if gs.profile.landing_module().is_coastal(gs, kk):
			hx = kk
			break
	check_true("found a coastal hex", hx != "")
	var r: Dictionary = gs.profile.landing_do(gs, "wp", "IC5549", hx, "amp")
	check_true("marine amphibious landing ok", bool(r.get("ok", false)))
	check("landed unit is on the map", gs.hex_units(hx).has("IC5549"), true)
	check("pool shrinks by one", mod.pool_for("wp").size(), 2)
	check("landed flag set", bool(mod.landed.get("IC5549", false)), true)
	check("beach landed recorded", mod.beach_landed.has("IC5549"), true)
	# 7.6d：落地即永久失去登陆能力（不在盒里，也不能再登陆）
	var r2: Dictionary = gs.profile.landing_do(gs, "wp", "IC5549", hx, "amp")
	check_true("7.6d: cannot land twice", not bool(r2.get("ok", false)))
	_err_has("7.6d message", r2, "永久失去登陆能力")
	# 7.6d 反面：盒内单位若先以普通增援上了地图（未出池），也不能再登陆，避免重复落子
	var gb := _load("10.3")
	var modb = gb.profile.landing_module()
	var hb := ""
	for k in gb.hexes:
		var kk := str(k)
		if _settle(gb.hexes[kk]) != "None" or not _no_enemy(gb, kk, "nato") \
				or not gb.hex_units(kk).is_empty():
			continue
		hb = kk
		break
	check_true("found a hex for the 7.6d reinforcement case", hb != "")
	gb._place_unit("IC5672", hb, false)
	check("box still holds the unit (simulated reinforcement)", modb.find("nato", "IC5672").is_empty(), false)
	var r3: Dictionary = gb.profile.landing_can(gb, "nato", "IC5672", hb, "air")
	check_true("7.6d: an on-map unit cannot land", not bool(r3.get("ok", false)))
	_err_has("7.6d on-map message", r3, "已经在地图上")


## 7.6a / 7.6c 与兵种限制：用干净棋局验（先头用例已经改动过池子与盘面）。
func _test_negative_rules() -> void:
	var gs := _load("10.3")
	var mod = gs.profile.landing_module()
	# 7.6a：不能落入含敌单位格
	var enemy_hx := ""
	for uid in gs.unit_state:
		if gs.unit_side(str(uid)) == "nato" and gs.is_alive(str(uid)):
			enemy_hx = str(gs.unit_state[str(uid)]["hex"])
			break
	check_true("found an enemy-occupied hex", enemy_hx != "")
	var r3: Dictionary = gs.profile.landing_do(gs, "wp", "IC5505", enemy_hx, "air")
	check_true("7.6a: no landing into an enemy hex", not bool(r3.get("ok", false)))
	_err_has("7.6a message", r3, "敌军")
	# 7.6c：内陆格不能两栖
	var inland := ""
	for k in gs.hexes:
		var h: Dictionary = gs.hexes[str(k)]
		if not bool(h.get("playable", false)):
			continue
		if _settle(h) != "None":
			continue
		if _no_enemy(gs, str(k), "wp") and gs.hex_units(str(k)).is_empty() \
				and not mod.is_coastal(gs, str(k)):
			inland = str(k)
			break
	check_true("found an inland hex", inland != "")
	_err_has("7.6c inland rejected", gs.profile.landing_can(gs, "wp", "IC5549", inland, "amp"), "沿海")
	# 陆战队不能空降 / 空降师不能两栖
	_err_has("marine cannot air drop", gs.profile.landing_can(gs, "wp", "IC5549", inland, "air"), "Airborne")
	_err_has("airborne cannot go amphibious",
		gs.profile.landing_can(gs, "wp", "IC5505", inland, "amp"), "Marine")


# ---------------------------------------------------------------- 7.6b air drop
func _airdrop_hex(gs: GameState, side: String, maxd: int = 3) -> String:
	for k in gs.hexes:
		var kk := str(k)
		var h: Dictionary = gs.hexes[kk]
		if not _plain(h):
			continue
		if not gs.hex_units(kk).is_empty():
			continue
		if not _no_enemy(gs, kk, side):
			continue
		for uid in gs.unit_state:
			var u := str(uid)
			if gs.unit_side(u) != side or not gs.is_alive(u):
				continue
			var ux := str(gs.unit_state[u]["hex"])
			if ux == "" or ux == kk:
				continue
			if HexGrid.distance(ux, kk) <= maxd:
				return kk
	return ""


func _test_airdrop_rules() -> void:
	var gs := _load("10.3")
	# 空优默认 Entirely Contested（idx 2）：NATO 只能空投 Commando，Airborne 不许
	check("default air superiority index", int(gs.profile.air_sup_idx), 2)
	# 天气在 load 时随机掷过，这里先钉死 Fair（Soup 的单测放在后面）
	gs.profile.weather_state = "Fair"
	var hx := _airdrop_hex(gs, "nato")
	check_true("found an air drop hex near a friendly", hx != "")
	_err_has("7.6b: airborne blocked at this air level",
		gs.profile.landing_can(gs, "nato", "IC5672", hx, "air"), "空优")
	# NATO Control（idx 3）→ 允许 airborne
	gs.profile.air_sup_idx = 3
	check_true("7.6b: airborne allowed at NATO Control",
		bool(gs.profile.landing_can(gs, "nato", "IC5672", hx, "air").get("ok", false)))
	# 7.6b 天气：Soup 不能空降
	gs.profile.weather_state = "Soup"
	_err_has("7.6b: Soup bans air drop", gs.profile.landing_can(gs, "nato", "IC5672", hx, "air"), "Soup")
	gs.profile.weather_state = "Fair"
	# 7.6b 3 格锚点：远处空地（>3 格无友军）不能空降
	var far := ""
	for k in gs.hexes:
		var kk := str(k)
		if not _plain(gs.hexes[kk]) or not gs.hex_units(kk).is_empty():
			continue
		var nearest := 99
		for uid in gs.unit_state:
			var u := str(uid)
			if gs.unit_side(u) != "nato" or not gs.is_alive(u):
				continue
			var ux := str(gs.unit_state[u]["hex"])
			if ux == "":
				continue
			nearest = mini(nearest, HexGrid.distance(ux, kk))
		if nearest > 3:
			far = kk
			break
	check_true("found a hex more than 3 hexes from any NATO unit", far != "")
	_err_has("7.6b: 3-hex anchor required",
		gs.profile.landing_can(gs, "nato", "IC5672", far, "air"), "3 格内")
	# 7.6b 地形：City / Mountain 不许（Commando 例外）——用 10.5 的突击队验例外
	var g5 := _load("10.5")
	g5.profile.air_sup_idx = 2  # Entirely Contested: nato 允许 commando
	g5.profile.weather_state = "Fair"
	var city := ""
	for k in g5.hexes:
		var kk := str(k)
		var h: Dictionary = g5.hexes[kk]
		if not bool(h.get("playable", false)):
			continue
		if _settle(h) == "None" and str(h.get("natural", "")) != "Mountain":
			continue
		if not g5.hex_units(kk).is_empty():
			continue
		if not _no_enemy(g5, kk, "nato"):
			continue
		var near := false
		for uid in g5.unit_state:
			var u := str(uid)
			if g5.unit_side(u) != "nato" or not g5.is_alive(u):
				continue
			var ux := str(g5.unit_state[u]["hex"])
			if ux != "" and HexGrid.distance(ux, kk) <= 3:
				near = true
				break
		if near:
			city = kk
			break
	check_true("found a City/Mountain hex within 3 of a NATO unit", city != "")
	var cc: Dictionary = g5.profile.landing_can(g5, "nato", "IC5573", city, "air")
	check_true("7.6b: Commando may drop into City/Mountain", bool(cc.get("ok", false)))
	# 同格换空中兵（10.3 的 NATO 伞兵）必须被地形挡
	var g6 := _load("10.3")
	g6.profile.air_sup_idx = 3
	g6.profile.weather_state = "Fair"
	var air_unit := "IC5672"
	var terr_err := ""
	for k in g6.hexes:
		var kk := str(k)
		var h: Dictionary = g6.hexes[kk]
		if not bool(h.get("playable", false)):
			continue
		if _settle(h) == "None" and str(h.get("natural", "")) != "Mountain":
			continue
		if not g6.hex_units(kk).is_empty() or not _no_enemy(g6, kk, "nato"):
			continue
		var near := false
		for uid in g6.unit_state:
			var u := str(uid)
			if g6.unit_side(u) != "nato" or not g6.is_alive(u):
				continue
			var ux := str(g6.unit_state[u]["hex"])
			if ux != "" and HexGrid.distance(ux, kk) <= 3:
				near = true
				break
		if not near:
			continue
		var rr: Dictionary = g6.profile.landing_can(g6, "nato", air_unit, kk, "air")
		if not bool(rr.get("ok", false)) and str(rr.get("error", "")).contains("Major City") \
				or str(rr.get("error", "")).contains("Mountain"):
			terr_err = str(rr.get("error", ""))
			break
	check_true("7.6b: airborne blocked by City/Mountain", terr_err != "")
	# 刚空降而来的单位不能当锚点：把落点 3 格内的北约单位全标成刚空降
	var g7 := _load("10.3")
	g7.profile.air_sup_idx = 3
	g7.profile.weather_state = "Fair"
	var h7 := _airdrop_hex(g7, "nato")
	check_true("anchor hex found for the air-drop-anchor test", h7 != "")
	var mod7 = g7.profile.landing_module()
	for uid in g7.unit_state:
		var u := str(uid)
		if g7.unit_side(u) == "nato" and g7.is_alive(u):
			var ux := str(g7.unit_state[u]["hex"])
			if ux != "" and HexGrid.distance(ux, h7) <= 3:
				mod7.air_dropped[u] = true
	_err_has("7.6b: an air-dropped unit is not an anchor",
		g7.profile.landing_can(g7, "nato", "IC5672", h7, "air"), "3 格内")


# ---------------------------------------------------------------- 7.6c amphibious
func _test_amphibious_rules() -> void:
	var gs := _load("10.3")
	var mod = gs.profile.landing_module()
	# 城市沿海格：无友军占 + 非 Commando → 拒绝
	var city_coast := ""
	var open_coast := ""
	for k in gs.hexes:
		var kk := str(k)
		var h: Dictionary = gs.hexes[kk]
		if not bool(h.get("playable", false)) or not mod.is_coastal(gs, kk):
			continue
		if not gs.hex_units(kk).is_empty() or not _no_enemy(gs, kk, "wp"):
			continue
		var settle := _settle(h)
		if (settle == "City" or settle == "Major City") and city_coast == "":
			city_coast = kk
		if settle == "None" and open_coast == "":
			open_coast = kk
	check_true("found a city coastal hex", city_coast != "")
	check_true("found an open coastal hex", open_coast != "")
	if city_coast != "":
		_err_has("7.6c: city coast needs friend or commando",
			gs.profile.landing_can(gs, "wp", "IC5549", city_coast, "amp"), "Commando")
	# 同一格放一个友军 → 允许
	gs._place_unit("IC5505", city_coast, false)
	mod.pool["wp"].erase(mod.find("wp", "IC5505"))
	check_true("7.6c: friendly-occupied city coast allowed",
		bool(gs.profile.landing_can(gs, "wp", "IC5549", city_coast, "amp").get("ok", false)))
	# 堆叠满（2 个计堆叠单位）→ 拒绝
	if open_coast != "":
		var moved := 0
		for uid in gs.unit_state:
			if moved >= 2:
				break
			var u := str(uid)
			if gs.unit_side(u) != "wp" or not gs.is_alive(u):
				continue
			if gs.hex_units(str(gs.unit_state[u]["hex"])).size() != 1:
				continue
			gs.unit_state[u]["hex"] = open_coast
			moved += 1
		check("two WP units stacked on the beach", gs.hex_units(open_coast).size(), 2)
		_err_has("7.6a: stacking limit applies",
			gs.profile.landing_can(gs, "wp", "IC5549", open_coast, "amp"), "堆叠")


# ---------------------------------------------------------------- 7.6e + snapshot
func _test_entry_rolls_and_snapshot() -> void:
	var gs := _load("10.3")
	var mod = gs.profile.landing_module()
	var mun = gs.profile.munitions
	var hx := ""
	for k in gs.hexes:
		var kk := str(k)
		var h: Dictionary = gs.hexes[kk]
		if not bool(h.get("playable", false)):
			continue
		if _settle(h) != "None":
			continue
		if not gs.hex_units(kk).is_empty() or not _no_enemy(gs, kk, "wp"):
			continue
		if mod.is_coastal(gs, kk):
			hx = kk
			break
	check_true("coastal hex for the 7.6e test", hx != "")
	# 放一枚敌投的 Chem 标记（7.5e 会在回合末清，这里直接摆）
	mun.chem[hx] = {"by": "nato", "serial": 1}
	gs.dice = [1]
	gs.cursor = 0
	var r: Dictionary = gs.profile.landing_do(gs, "wp", "IC5549", hx, "amp")
	check_true("7.6e: Chem marker does not preclude landing", bool(r.get("ok", false)))
	check("unit sits on the marked hex", gs.hex_units(hx).has("IC5549"), true)
	check_true("7.5d entry roll recorded on landing", mun.rolled.size() > 0)
	check("7.5d roll 1 → no step loss", bool(gs.unit_state["IC5549"].get("step_loss", false)), false)
	# 快照 / 还原
	var snap: Dictionary = gs.profile.capture_work_state()
	var pool_n: int = mod.pool_for("wp").size()
	var gs2 := _load("10.3")
	gs2.profile.restore_work_state(snap)
	check("snapshot keeps the pool size", gs2.profile.landing_module().pool_for("wp").size(), pool_n)
	check("snapshot keeps the landed flag", bool(gs2.profile.landing_module().landed.get("IC5549", false)), true)
	check("snapshot keeps beach_landed", gs2.profile.landing_module().beach_landed.has("IC5549"), true)


# ---------------------------------------------------------------- 7.6c 海岸格字段
## live 地图库 311_coastal.py 口径：陆格且邻 Ocean，或 行≥42 且邻 sea_line。
## 引擎 is_coastal 优先读 map 的 coastal 字段，字段缺失时才退回「六邻有 Ocean」。
func _test_coastal_field() -> void:
	var gs := _load("10.3")
	var mod = gs.profile.landing_module()
	var meta: Dictionary = gs.map.get("meta", {})
	var flagged := 0
	var ones := 0
	var mismatch := 0
	for k in gs.hexes:
		var h: Dictionary = gs.hexes[k]
		if not h.has("coastal"):
			continue
		flagged += 1
		var want := int(h.get("coastal", 0)) != 0
		if want:
			ones += 1
		if bool(mod.is_coastal(gs, str(k))) != want:
			mismatch += 1
	check("every hex carries the coastal field", flagged, gs.hexes.size())
	check("7.6c is_coastal follows the coastal field", mismatch, 0)
	check("meta coastal_hexes agrees with the hex field", int(meta.get("coastal_hexes", -1)), ones)
	check_true("map has coastal hexes", ones > 0)
	# 行≥42 贴 sea_line 的岸格（六邻无 Ocean）：旧推算法会漏，现在照 coastal 字段认。
	# live 库 313_clear_coastal.py 把这类格清空（用户改为自标）后数据里可能没有现成的；
	# 此时借一个六邻无 Ocean 的普通陆格临时打 coastal 标记，仍验同一口径。
	var sea_only := ""
	for k in gs.hexes:
		var h: Dictionary = gs.hexes[k]
		if int(h.get("coastal", 0)) != 1:
			continue
		var has_ocean := false
		for nb in h.get("nb", []):
			var nk := str(nb)
			if nk != "" and gs.hexes.has(nk) and str(gs.hexes[nk].get("natural", "")) == "Ocean":
				has_ocean = true
				break
		if not has_ocean:
			sea_only = str(k)
			break
	if sea_only == "":
		for k in gs.hexes:
			var h2: Dictionary = gs.hexes[k]
			if int(h2.get("coastal", 0)) != 0:
				continue
			var has_ocean2 := false
			for nb in h2.get("nb", []):
				var nk2 := str(nb)
				if nk2 != "" and gs.hexes.has(nk2) and str(gs.hexes[nk2].get("natural", "")) == "Ocean":
					has_ocean2 = true
					break
			if not has_ocean2:
				sea_only = str(k)
				h2["coastal"] = 1
				break
	check_true("there is a coastal hex with no Ocean neighbour (sea-line beach)", sea_only != "")
	if sea_only != "":
		check("7.6c sea-line beach is coastal via the data field", bool(mod.is_coastal(gs, sea_only)), true)
		gs.hexes[sea_only].erase("coastal")
		check("without the field is_coastal falls back to the Ocean-neighbour rule",
			bool(mod.is_coastal(gs, sea_only)), false)
		gs.hexes[sea_only]["coastal"] = 1


## 7.6a / 5.1a：登陆落格校验与地面堆叠同口径（Attack Helicopter 额外位、Commando 不计）。
func _test_stacking_51a() -> void:
	var gs := _load("10.3")
	var mod = gs.profile.landing_module()
	var hx := ""
	for k in gs.hexes:
		var kk := str(k)
		var h: Dictionary = gs.hexes[kk]
		if not bool(h.get("playable", false)) or _settle(h) != "None":
			continue
		if not gs.hex_units(kk).is_empty() or not _no_enemy(gs, kk, "nato"):
			continue
		if mod.is_coastal(gs, kk):
			hx = kk
			break
	check_true("51a: found an empty coastal hex", hx != "")
	if hx == "":
		return
	# 两枚普通 NATO 单位（非 Commando、非 Attack Helicopter）占满 2 个堆叠位
	var regs: Array = []
	for uid in gs.unit_state:
		var u := str(uid)
		if not gs.is_alive(u) or gs.unit_side(u) != "nato":
			continue
		var d: Dictionary = gs.unit_def(u)
		if str(d.get("class", "")) == "special_forces":
			continue
		if str(d.get("class", "")) == "aviation" and bool(d.get("air_mobile", false)):
			continue
		regs.append(u)
		if regs.size() == 2:
			break
	check("51a: found two ordinary NATO units", regs.size(), 2)
	if regs.size() != 2:
		return
	for u in regs:
		gs.unit_state[u]["hex"] = hx
	check("51a: two ordinary units on beach", gs.hex_units(hx).size(), 2)
	# 普通登陆部队作为第 3 枚 → 堆叠校验拒绝（_stack_ok 与 can_land 共用）
	gs.profile.weather_state = "Fair"
	gs.profile.air_sup_idx = 3
	check("51a: third ordinary landing unit refused", bool(mod._stack_ok(gs, "nato", hx, "IC5549")), false)
	# Attack Helicopter 占额外位 → 可与 2 枚普通单位同格（第 3 个堆叠位）
	check("51a: Attack Helicopter fits as extra slot", bool(gs._stack_fits_with_unit(hx, "nato", "IC5585")), true)
	check("51a: ordinary third unit refused on 2 regular", bool(gs._stack_fits_with_unit(hx, "nato", "IC5549")), false)
	gs._place_unit("IC5585", hx, false)
	check("51a: helo on map in stack", gs.hex_units(hx).size(), 3)
	check_true("51a: another ordinary unit refused with 2+1 stack", not bool(gs._stack_fits_with_unit(hx, "nato", "IC5549")))
	check_true("51a: another helo overcaps 2+1", not bool(gs._stack_fits_with_unit(hx, "nato", "IC5596")))
	# Commando 不计堆叠：10.4 的 IC5573 可落到已有 2 枚普通单位的滩头
	var g4 := _load("10.4")
	var mod4 = g4.profile.landing_module()
	var hx4 := ""
	for k in g4.hexes:
		var kk := str(k)
		var h: Dictionary = g4.hexes[kk]
		if not bool(h.get("playable", false)) or _settle(h) != "None":
			continue
		if not g4.hex_units(kk).is_empty() or not _no_enemy(g4, kk, "nato"):
			continue
		if mod4.is_coastal(g4, kk):
			hx4 = kk
			break
	check_true("51a: found an empty coastal hex (10.4)", hx4 != "")
	if hx4 == "":
		return
	var regs4: Array = []
	for uid in g4.unit_state:
		var u := str(uid)
		if not g4.is_alive(u) or g4.unit_side(u) != "nato":
			continue
		var d: Dictionary = g4.unit_def(u)
		if str(d.get("class", "")) == "special_forces":
			continue
		if str(d.get("class", "")) == "aviation" and bool(d.get("air_mobile", false)):
			continue
		regs4.append(u)
		if regs4.size() == 2:
			break
	check("51a: found two ordinary NATO units (10.4)", regs4.size(), 2)
	for u in regs4:
		g4.unit_state[u]["hex"] = hx4
	g4.profile.weather_state = "Fair"
	g4.profile.air_sup_idx = 3
	var r_cmd: Dictionary = g4.profile.landing_can(g4, "nato", "IC5573", hx4, "amp")
	check_true("51a: Commando lands on a full stack (ignored for stacking)", bool(r_cmd.get("ok", false)))


## 3.1g：登陆（空降/两栖）同样受中立法禁入约束，不能落瑞士或瑞典。
func _test_neutral_forbidden_31g() -> void:
	var gs := _load("10.3")
	var mod = gs.profile.landing_module()
	# 瑞典 56.10 是沿海 Open 空地（无城、无敌军）：若只看 7.6c 本可两栖登陆
	check_true("56.10 is coastal, open and empty in Sweden",
		mod.is_coastal(gs, "56.10") and _settle(gs.hexes["56.10"]) == "None"
		and gs.hex_units("56.10").is_empty())
	var r: Dictionary = gs.profile.landing_can(gs, "wp", "IC5549", "56.10", "amp")
	check_true("3.1g: amphibious landing into Sweden refused", not bool(r.get("ok", false)))
	_err_has("3.1g amphibious message", r, "3.1g")
	var pool_n: int = mod.pool_for("wp").size()
	var rdo: Dictionary = gs.profile.landing_do(gs, "wp", "IC5549", "56.10", "amp")
	check_true("3.1g: landing_do refused", not bool(rdo.get("ok", false)))
	_err_has("3.1g landing_do message", rdo, "3.1g")
	check("3.1g: refused landing leaves unit in box", mod.pool_for("wp").size(), pool_n)
	check("3.1g: refused landing leaves hex empty", gs.hex_units("56.10").is_empty(), true)
	# 瑞典空降：把北约锚点放到 57.10（3 格内），目标 56.10 仍是 3.1g 先拦
	gs.profile.air_sup_idx = 3
	gs.profile.weather_state = "Fair"
	var anchor := ""
	for uid in gs.unit_state:
		var u := str(uid)
		if gs.unit_side(u) == "nato" and gs.is_alive(u):
			anchor = u
			break
	check_true("found NATO anchor", anchor != "")
	if anchor != "":
		gs.unit_state[anchor]["hex"] = "57.10"
	var r2: Dictionary = gs.profile.landing_can(gs, "nato", "IC5672", "56.10", "air")
	check_true("3.1g: air drop into Sweden refused", not bool(r2.get("ok", false)))
	_err_has("3.1g air drop message", r2, "3.1g")
	# 瑞士 9.26：空降同样先被 3.1g 拦下
	var r3: Dictionary = gs.profile.landing_can(gs, "nato", "IC5672", "9.26", "air")
	check_true("3.1g: air drop into Switzerland refused", not bool(r3.get("ok", false)))
	_err_has("3.1g Switzerland message", r3, "3.1g")
	# eligible_hexes 是同一把尺：中立法格不进高亮/候选
	var elig: Array = mod.eligible_hexes(gs, "wp", "IC5549", "amp", {"weather": "Fair", "sup_idx": 3})
	check("3.1g: eligible amphibious hexes exclude Sweden 56.10", elig.has("56.10"), false)


func _init() -> void:
	_test_pool()
	_test_one_landing()
	_test_negative_rules()
	_test_neutral_forbidden_31g()
	_test_airdrop_rules()
	_test_amphibious_rules()
	_test_coastal_field()
	_test_stacking_51a()
	_test_entry_rolls_and_snapshot()
	print("SUMMARY passes=%d fails=%d" % [passes, fails])
	quit(1 if fails > 0 else 0)


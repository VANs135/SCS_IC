extends SceneTree

## Iron Curtain 入场类别 acceptance（批次 5）：
##   5.3a  印面点名 location（hex / Entry Area X / "hex or Port"）→ 照印面
##   5.3b  没点名：WP 东德→东德城市；WP 其余→东缘 Entry Area（MD Group 与其余同池，
##         整组落哪个区由玩家挑）；
##         NATO US/CA→POMCUS；UK→Port；WG→西德城市；其余→本国任意格；
##         脚注 *：最后进入该格的是敌军时不能用作增援入场
##   5.3c  空军增援 → Available Box（不进地面批）
##   2.3b  OOA 列 Special Assets 的登陆单位：默认进 Special Assets Box；
##         预设 "regular" → 回合末普通增援（5.3b）且永久失去登陆能力
## 运行：godot --headless --path . --script tests/test_ic_entry.gd

const WORK_ID := "iron-curtain"
const ENTRY_AREAS := ["A", "B", "C", "D"]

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


func _load(sid: String, dice: Array = []) -> DiceState:
	var gs := DiceState.new()
	gs.dice = dice.duplicate()
	var good: bool = gs.load_work(WORK_ID, sid)
	check_true("load " + sid, good)
	return gs


func _area_of(gs: GameState, hx: String) -> String:
	for letter in ENTRY_AREAS:
		if gs.entry_area_hexes(letter).has(hx):
			return letter
	return ""


func _ground_ids(gs: GameState) -> Array:
	var out: Array = []
	for batch in gs.scenario.get("reinforcements", []):
		for u in batch.get("units", []):
			out.append(str(u.get("unitId", "")))
	return out


## 地图库 live 的 POMCUS 格数（印面符号在改动，测试不写死数字）。
func _pomcus_total(gs: GameState) -> int:
	var n := 0
	for hx in gs.hexes:
		if int(gs.hexes[hx].get("pomcus", 0) or 0) == 1:
			n += 1
	return n


# ---------------------------------------------------------------- 5.3a / 5.3b / 5.3c 数据形态
func _test_data_streams() -> void:
	var a := _load("10.3")
	var ids := _ground_ids(a)
	check("5.3c air unit IC6009 is not in ground reinforcements", ids.has("IC6009"), false)
	check("5.3c air unit IC5554 is not in ground reinforcements", ids.has("IC5554"), false)
	var air_found := {}
	for x in a.scenario.get("airReinforcements", []):
		if str(x.get("unit", "")) == "IC6009":
			air_found = x
	check("5.3c IC6009 is an air reinforcement for war turn 2", int(air_found.get("periodTurn", 0)), 2)
	check("... side nato", str(air_found.get("side", "")), "nato")
	check("... period war", str(air_found.get("period", "")), "war")
	var saw_area_d := false
	var saw_unspec := false
	var area_d_ok := true
	var unspec_ok := true
	for batch in a.scenario.get("reinforcements", []):
		var areas: Array = batch.get("areas", []) if batch.get("areas") is Array else []
		var hxs: Array = batch.get("hexes", []) if batch.get("hexes") is Array else []
		if str(batch.get("location", "")) == "Entry Area D":
			saw_area_d = true
			if areas != ["D"] or not hxs.is_empty():
				area_d_ok = false
		if not batch.has("location"):
			saw_unspec = true
			if not areas.is_empty() or not hxs.is_empty():
				unspec_ok = false
	check_true("10.3 has Entry Area D batches", saw_area_d)
	check_true("5.3a Entry Area D batch → areas=[D], no hexes", area_d_ok)
	check_true("10.3 has 5.3b (unspecified) batches", saw_unspec)
	check_true("5.3b batches carry neither areas nor hexes", unspec_ok)
	# 2.3b：Special Assets 候选单独成流，不在普通地面批里
	var sp: Array = a.scenario.get("specialReinforcements", [])
	check("10.3 has 2 special batches (nato + wp, war turn 2)", sp.size(), 2)
	var nato_sp := {}
	var wp_sp := {}
	for batch in sp:
		if str(batch.get("side", "")) == "nato":
			nato_sp = batch
		else:
			wp_sp = batch
	check("10.3 nato special batch has 11 units (22 SAS + 101 Abn 5 bn + 82 Abn 5 bn)",
		(nato_sp.get("units", []) as Array).size(), 11)
	var nato_sp_ids: Array = []
	for u in nato_sp.get("units", []):
		nato_sp_ids.append(str(u.get("unitId", "")))
	var nato_sp_expect := ["IC5576", "IC5700", "IC5701", "IC5702", "IC5703", "IC5704",
		"IC5691", "IC5692", "IC5693", "IC5694", "IC5695"]
	check("10.3 nato special batch expands every multi-labelled battalion", nato_sp_ids, nato_sp_expect)
	check("10.3 wp special batch is the 103 Gd AB Div (IC5507)",
		str(((wp_sp.get("units", []) as Array)[0] as Dictionary).get("unitId", "")), "IC5507")
	var leak := 0
	for batch in sp:
		for u in batch.get("units", []):
			if ids.has(str(u.get("unitId", ""))):
				leak += 1
	check("no special-asset unit leaks into the ground batches", leak, 0)
	# 地面多番号行按番号逐个展开（10.3 1962 war T4 1 US Inf Div：1/5、2/26、1/28 三营都在）
	var inf1 := {}
	for batch in a.scenario.get("reinforcements", []):
		if str(batch.get("side", "")) == "nato" and str(batch.get("period", "")) == "war" \
				and int(batch.get("periodTurn", 0)) == 4 and str(batch.get("formation", "")) == "1 US Inf Div":
			inf1 = batch
	var inf1_ids: Array = []
	for u in inf1.get("units", []):
		inf1_ids.append(str(u.get("unitId", "")))
	check("5.3 multi-label ground row expands to every battalion (1 US Inf Div T4)", inf1_ids,
		["IC5621", "IC5624", "IC5625"])
	# OOA count=2 的空军行按架数入流（10.3 war T3 nato F-84F ×2）
	var f84 := 0
	for x in a.scenario.get("airReinforcements", []):
		if str(x.get("unit", "")) == "IC5728" and str(x.get("period", "")) == "war" \
				and int(x.get("periodTurn", 0)) == 3 and str(x.get("side", "")) == "nato":
			f84 += 1
	check("5.3c air row with count=2 yields 2 arrivals (IC5728, war T3 nato)", f84, 2)
	# 5.3a "33.35 or Port"（1945）
	var b := _load("10.1")
	var orport := {}
	for batch in b.scenario.get("reinforcements", []):
		if str(batch.get("location", "")) == "33.35 or Port":
			orport = batch
	check_true("10.1 has the 33.35 or Port batch", not orport.is_empty())
	var hx: Array = orport.get("hexes", [])
	check_true("... names 33.35", hx.has("33.35"))
	var ports := 0
	var all_ports := true
	for k in b.hexes:
		if int(b.hexes[k].get("port", 0) or 0) != 1:
			continue
		ports += 1
		if not hx.has(str(k)):
			all_ports = false
	check_true("... plus every Port hex (%d)" % ports, ports > 0 and all_ports)
	# map.json 带入 country（5.3b 用）；国别 2.0 校准：柏林 38.10/39.11 = West Berlin，38.11/39.10 = East Germany
	check("map hexes carry country (West Germany)", str(a.hexes["23.27"].get("country", "")), "West Germany")
	check("... East Germany", str(a.hexes["38.11"].get("country", "")), "East Germany")
	check("... West Berlin (3.1e)", str(a.hexes["38.10"].get("country", "")), "West Berlin")


# ---------------------------------------------------------------- 5.3b 类目池
func _test_categories() -> void:
	var a := _load("10.3")
	var prof = a.profile
	# NATO US → POMCUS
	var us: Array = prof._entry_category_hexes(a, "nato", "us")
	check("5.3b US pool = every POMCUS hex on the map", us.size(), _pomcus_total(a))
	var all_pom := true
	for hx in us:
		if int(a.hexes[hx].get("pomcus", 0) or 0) != 1:
			all_pom = false
	check_true("5.3b US pool only holds POMCUS hexes", all_pom)
	# CA → 同 US
	var ca: Array = prof._entry_category_hexes(a, "nato", "ca")
	check("5.3b CA pool = POMCUS too", ca, us)
	# UK → Port
	var uk: Array = prof._entry_category_hexes(a, "nato", "uk")
	check_true("5.3b UK pool non-empty (%d)" % uk.size(), uk.size() > 0)
	var all_port := true
	for hx in uk:
		if int(a.hexes[hx].get("port", 0) or 0) != 1:
			all_port = false
	check_true("5.3b UK pool only holds Port hexes", all_port)
	# WG → West German City / Major City
	var wg: Array = prof._entry_category_hexes(a, "nato", "wg")
	check_true("5.3b WG pool non-empty (%d)" % wg.size(), wg.size() > 0)
	var wg_ok := true
	for hx in wg:
		var h: Dictionary = a.hexes[hx]
		var st := str(h.get("settle", "")) if h.get("settle") != null else ""
		if str(h.get("country", "")) != "West Germany" or st == "":
			wg_ok = false
	check_true("5.3b WG pool only West German City/Major City hexes", wg_ok)
	# 其余 NATO → 本国任意格
	var nl: Array = prof._entry_category_hexes(a, "nato", "nl")
	check_true("5.3b NL pool non-empty (%d)" % nl.size(), nl.size() > 0)
	var nl_ok := true
	for hx in nl:
		if str(a.hexes[hx].get("country", "")) != "Netherlands":
			nl_ok = false
	check_true("5.3b NL pool = hexes inside the Netherlands", nl_ok)
	var au: Array = prof._entry_category_hexes(a, "nato", "au")
	var au_ok := au.size() > 0
	for hx in au:
		if str(a.hexes[hx].get("country", "")) != "Austria":
			au_ok = false
	check_true("5.3b AT (au) pool = hexes inside Austria (%d)" % au.size(), au_ok)
	# be：本国 = Belgium —— 池必须正好是地图数据里 country==Belgium 的格
	var be: Array = prof._entry_category_hexes(a, "nato", "be")
	var be_expect: Array = []
	for k in a.hexes:
		var hk: Dictionary = a.hexes[str(k)]
		if str(hk.get("country", "")) == "Belgium" and bool(hk.get("playable", true)):
			if a.control_of(str(k)) == "" or a.control_of(str(k)) == "nato":
				be_expect.append(str(k))
	check("5.3b BE pool = every Belgium hex in map data (gap: 0 until the map DB labels Belgium)", be, be_expect)
	# WP 东德 → 东德 City / Major City
	var eg: Array = prof._entry_category_hexes(a, "wp", "eg")
	check_true("5.3b EG pool non-empty (%d)" % eg.size(), eg.size() > 0)
	var eg_ok := true
	for hx in eg:
		var h2: Dictionary = a.hexes[hx]
		var st2 := str(h2.get("settle", "")) if h2.get("settle") != null else ""
		if str(h2.get("country", "")) != "East Germany" or st2 == "":
			eg_ok = false
	check_true("5.3b EG pool only East German City/Major City hexes", eg_ok)
	# WP 其余 → 任意东缘 Entry Area
	var su: Array = prof._entry_category_hexes(a, "wp", "su")
	var area_all := {}
	for letter in ENTRY_AREAS:
		for hx in a.entry_area_hexes(letter):
			area_all[str(hx)] = true
	check_true("5.3b SU pool non-empty (%d)" % su.size(), su.size() > 0)
	var su_ok := true
	for hx in su:
		if not area_all.has(str(hx)):
			su_ok = false
	check_true("5.3b SU pool = the WP entry areas only (A-D)", su_ok)
	# POMCUS 点按印面 POMCUS 符号定，不按国别/聚落：Emmen 43.30 在荷兰境内也照算
	check_true("5.3b POMCUS pool is defined by the POMCUS symbol, not by country (43.30 Emmen)",
		us.has("43.30"))


# ---------------------------------------------------------------- 5.3b 脚注 *（control）
func _test_footnote() -> void:
	var a := _load("10.3")
	var prof = a.profile
	var us: Array = prof._entry_category_hexes(a, "nato", "us")
	check_true("US pool non-empty", us.size() > 0)
	var hx0 := str(us[0])
	var before := us.size()
	a.control[hx0] = "wp"  # 敌军最后进入过这格
	var us2: Array = prof._entry_category_hexes(a, "nato", "us")
	check("footnote *: enemy-was-last hex drops out of the pool", us2.has(hx0), false)
	check("footnote *: pool shrinks by exactly one", us2.size(), before - 1)
	a.control[hx0] = "nato"
	check_true("footnote *: friendly-was-last hex is usable again",
		prof._entry_category_hexes(a, "nato", "us").has(hx0))
	a.control.erase(hx0)
	check_true("footnote *: a never-entered hex is not restricted",
		prof._entry_category_hexes(a, "nato", "us").has(hx0))


# ---------------------------------------------------------------- 5.3b 落子：按类目入场
func _test_place_categories() -> void:
	# US 没点名的批次 → 落 POMCUS 格
	var a := _load("10.3")
	var picked := {}
	for batch in a.scenario.get("reinforcements", []):
		if str(batch.get("side", "")) != "nato" or str(batch.get("period", "")) != "war":
			continue
		if batch.has("areas") or batch.has("hexes") or str(batch.get("formation", "")) == "":
			continue
		for u in batch.get("units", []):
			if str(u.get("nation", "")) == "us":
				picked = batch
				break
		if not picked.is_empty():
			break
	check_true("found an unspecified US war batch", not picked.is_empty())
	var r: Dictionary = a._place_batch(picked, "nato")
	check("US 5.3b batch placed in full", int(r.get("placed", 0)),
		(picked.get("units", []) as Array).size())
	var ok := true
	for uid in (r.get("landed", []) as Array):
		var hx := str(a.unit_state[uid]["hex"])
		if int(a.hexes[hx].get("pomcus", 0) or 0) != 1:
			ok = false
	check_true("5.3b US units arrive on POMCUS hexes", ok)
	# WP 的 MD Group → 与其余苏军同一入场池：四个东缘区全开，整组落哪个区由玩家自己挑
	var c := _load("10.3")
	var md := {}
	for batch in c.scenario.get("reinforcements", []):
		if str(batch.get("side", "")) == "wp" \
				and str(batch.get("formation", "")).ends_with("MD Group"):
			md = batch
			break
	check_true("found an MD Group batch", not md.is_empty())
	var md_pool: Dictionary = c.batch_unit_pools("wp", md, c._batch_base_pool(md))
	var pool0: Array = []
	for uid in md_pool:
		if not (md_pool[uid] as Array).is_empty():
			pool0 = md_pool[uid]
			break
	var union := {}
	for letter in ENTRY_AREAS:
		for hx in c.entry_area_hexes(letter):
			union[str(hx)] = true
	check("5.3b MD Group pool = every eastern entry area hex", pool0.size(), union.size())
	var areas_hit := {}
	for hx in pool0:
		areas_hit[_area_of(c, str(hx))] = true
	check("MD Group pool spans all four entry areas", areas_hit.size(), ENTRY_AREAS.size())
	var r2: Dictionary = c._place_batch(md, "wp")
	check("MD group placed in full", int(r2.get("placed", 0)),
		(md.get("units", []) as Array).size())
	# 程序替玩家铺（自动入场 / AI）时仍守 5.3b「整组同一个区」；玩家手动铺才由玩家自己挑区。
	var area_one := ""
	var one_area := true
	for uid in (r2.get("landed", []) as Array):
		var letter := _area_of(c, str(c.unit_state[uid]["hex"]))
		if letter == "":
			one_area = false
			break
		if area_one == "":
			area_one = letter
		elif area_one != letter:
			one_area = false
			break
	check_true("5.3b MD Group lands inside an eastern entry area", one_area)
	check("auto-placed MD group keeps one single entry area", one_area, true)
	var auto_pool: Array = c.profile.reinforcement_auto_area(c, "wp", md, pool0)
	check_true("auto area narrows the pool to a single entry area",
		not auto_pool.is_empty() and auto_pool.size() < pool0.size())
	var narrow_areas := {}
	for hx in auto_pool:
		narrow_areas[_area_of(c, str(hx))] = true
	check("auto area names exactly one entry area", narrow_areas.size(), 1)
	check("other sides get no narrowing",
		c.profile.reinforcement_auto_area(c, "nato", md, pool0), [])
	# 玩家手动铺：第一枚落格就把整组锁进那个区，其余各枚不许换区
	var m := _load("10.3")
	var mbi := -1
	for i in range(m.due_reinforcements.size()):
		if str(m.due_reinforcements[i].get("formation", "")).ends_with("MD Group"):
			mbi = i
			break
	check_true("MD batch is due at open", mbi >= 0)
	var m_units: Array = m.due_reinforcements[mbi].get("units", [])
	var uid_first := str(m_units[0].get("unitId", ""))
	var uid_next := str(m_units[1].get("unitId", ""))
	var first_hexes: Array = m.reinforcement_place_hexes(mbi, [uid_first])
	check_true("open pool before the first placement", first_hexes.size() > 4)
	var b_hex := ""
	var a_hex := ""
	for hx in first_hexes:
		if b_hex == "" and _area_of(m, str(hx)) == "B":
			b_hex = str(hx)
		if a_hex == "" and _area_of(m, str(hx)) == "A":
			a_hex = str(hx)
	check_true("area B has a legal hex", b_hex != "")
	check_true("area A has a legal hex", a_hex != "")
	var pr: Dictionary = m.place_reinforcement_units(mbi, b_hex, [uid_first])
	check_true("first MD unit lands in area B", bool(pr.get("ok", false)))
	check("the batch records its entry area", str(m.due_reinforcements[mbi].get("entry_area", "")), "B")
	var after: Array = m.reinforcement_place_hexes(mbi, [uid_next])
	var still_b := not after.is_empty()
	for hx in after:
		if _area_of(m, str(hx)) != "B":
			still_b = false
			break
	check_true("remaining MD units are locked to area B", still_b)
	var chk_area: Dictionary = m.can_place_reinforcement(mbi, a_hex, uid_next)
	check("cross-area placement is refused", bool(chk_area.get("ok", true)), false)
	check_true("refusal is explained", str(chk_area.get("reason", "")) != "")
	var pr2: Dictionary = m.place_reinforcement_units(mbi, a_hex, [uid_next])
	check("cross-area placement puts nothing down", int(pr2.get("placed", 0)), 0)
	# 回手：把落了的那一枚收回手里，整组等于还没入场，区应当重新开放
	var un: Dictionary = m.unplace_reinforcement_unit(mbi, uid_first)
	check_true("placed MD unit can be taken back", bool(un.get("ok", false)))
	check("no entered unit means no locked entry area",
		str(m.due_reinforcements[mbi].get("entry_area", "")), "")
	var reopened: Array = m.reinforcement_place_hexes(mbi, [uid_first])
	check("after taking it back the whole pool reopens", reopened.size(), first_hexes.size())
	check_true("the player may now pick area A",
		bool(m.can_place_reinforcement(mbi, a_hex, uid_first).get("ok", false)))
	# 同回合另一支 MD Group（10.3 T6：白俄罗斯、喀尔巴阡两个 MD Group）同样不锁区
	var md_by_turn := {}
	for batch in c.scenario.get("reinforcements", []):
		if str(batch.get("side", "")) == "wp" \
				and str(batch.get("formation", "")).ends_with("MD Group"):
			var kt := int(batch.get("turn", 0))
			if not md_by_turn.has(kt):
				md_by_turn[kt] = []
			md_by_turn[kt].append(batch)
	var md2 := {}
	for kt2 in md_by_turn:
		if (md_by_turn[kt2] as Array).size() >= 2:
			md2 = (md_by_turn[kt2] as Array)[1]
			break
	check_true("found a second MD Group due the same turn", not md2.is_empty())
	var md2_pool: Dictionary = c.batch_unit_pools("wp", md2, c._batch_base_pool(md2))
	var pool2: Array = []
	for uid2 in md2_pool:
		if not (md2_pool[uid2] as Array).is_empty():
			pool2 = md2_pool[uid2]
			break
	check("second MD Group pool is just as open", pool2.size(), pool0.size())
	var r3: Dictionary = c._place_batch(md2, "wp")
	check("second MD group also placed in full", int(r3.get("placed", 0)),
		(md2.get("units", []) as Array).size())
	# 5.3a：印面点名 Entry Area D 的批次照印面走
	var d := _load("10.3")
	var db := {}
	for batch in d.scenario.get("reinforcements", []):
		if str(batch.get("location", "")) == "Entry Area D" and str(batch.get("period", "")) == "war":
			db = batch
			break
	check_true("found an Entry Area D war batch", not db.is_empty())
	var r4: Dictionary = d._place_batch(db, "wp")
	check_true("Entry Area D batch placed", int(r4.get("placed", 0)) > 0)
	var d_ok := true
	for uid in (r4.get("landed", []) as Array):
		if _area_of(d, str(d.unit_state[uid]["hex"])) != "D":
			d_ok = false
	check_true("5.3a specified batch lands inside area D (5.3b not applied)", d_ok)
	# 5.3b EG → 东德城市
	var e := _load("10.3")
	var eg_batch := {}
	for batch in e.scenario.get("reinforcements", []):
		for u in batch.get("units", []):
			if str(u.get("nation", "")) == "eg" and not batch.has("areas") and not batch.has("hexes"):
				eg_batch = batch
	check_true("found an unspecified EG batch", not eg_batch.is_empty())
	var r5: Dictionary = e._place_batch(eg_batch, "wp")
	check_true("EG 5.3b batch placed", int(r5.get("placed", 0)) > 0)
	var eg_ok := true
	for uid in (r5.get("landed", []) as Array):
		var h5: Dictionary = e.hexes[str(e.unit_state[uid]["hex"])]
		if str(h5.get("country", "")) != "East Germany":
			eg_ok = false
	check_true("5.3b East German units arrive on East German city hexes", eg_ok)


# ---------------------------------------------------------------- 5.3c 空军 → Available Box
func _test_air_arrivals() -> void:
	var a := _load("10.3", [3, 3])
	var prof = a.profile
	prof.mode = "war"
	prof.war_turn = 2
	var before: int = prof.airwar.units.size()
	prof.on_turn_begin(a)
	var added: Array = []
	var avail := 0
	for u in prof.airwar.units:
		var iid := str(u.get("iid", ""))
		if iid.begins_with("IC6009#A") or iid.begins_with("IC6010#A") or iid.begins_with("IC6017#A"):
			added.append(iid)
			if str(u.get("box", "")) == str(prof.airwar.BOX_AVAILABLE) \
					and str(u.get("side", "")) == "nato":
				avail += 1
	check("5.3c 3 NATO air reinforcements arrive on war turn 2", added.size(), 3)
	check("5.3c they arrive in the Available Box", avail, 3)
	check("5.3c air unit count grows by 3", prof.airwar.units.size(), before + 3)
	# WP 的空军增援在战争回合 3（MiG-19 / IL-28）
	prof.war_turn = 3
	prof.on_turn_begin(a)
	var wp_air := 0
	var wp_avail := 0
	for u in prof.airwar.units:
		var iid2 := str(u.get("iid", ""))
		if iid2.begins_with("IC5554#A") or iid2.begins_with("IC5550#A"):
			wp_air += 1
			if str(u.get("box", "")) == str(prof.airwar.BOX_AVAILABLE) and str(u.get("side", "")) == "wp":
				wp_avail += 1
	check("5.3c 2 WP air reinforcements arrive on war turn 3", wp_air, 2)
	check("5.3c WP air arrivals are in the Available Box", wp_avail, 2)
	var f84_ok := 0
	for u in prof.airwar.units:
		var iid4 := str(u.get("iid", ""))
		if iid4.begins_with("IC5728#A") and str(u.get("side", "")) == "nato" \
				and str(u.get("box", "")) == str(prof.airwar.BOX_AVAILABLE):
			f84_ok += 1
	check("5.3c count=2 air row brings both airframes (IC5728 → #A1, #A2)", f84_ok, 2)
	# 5.3c 也不会把同一架飞机在一个回合重复发两遍
	prof.on_turn_begin(a)  # war_turn 仍是 3
	var again := 0
	for u in prof.airwar.units:
		var iid3 := str(u.get("iid", ""))
		if iid3.begins_with("IC5554#A") or iid3.begins_with("IC5550#A"):
			again += 1
	check("5.3c a turn's air arrivals are not duplicated", again, 2)


# ---------------------------------------------------------------- 2.3b Special Assets 二选一
## 2.3b：回合准备阶段到货先挂待选，玩家（或代打的 AI）选「入盒」才进 Special Assets Box。
func _test_special_default_box() -> void:
	var a := _load("10.3", [3, 3])
	var prof = a.profile
	var box_before: Array = []
	for e in prof.landings.pool_for("wp"):
		box_before.append(str(e.get("iid", "")))
	prof.mode = "war"
	prof.war_turn = 2
	prof.on_turn_begin(a)
	var wp_wait: Array = []
	for u in prof.special_pending_units("wp"):
		wp_wait.append(str((u as Dictionary).get("unitId", "")))
	check_true("2.3b: 103 Gd AB Div (IC5507) waits for the Box / reinforcement choice",
		wp_wait.has("IC5507"))
	var nato_wait: Array = []
	for u in prof.special_pending_units("nato"):
		nato_wait.append(str((u as Dictionary).get("unitId", "")))
	check_true("2.3b: NATO's UK 22 SAS is waiting for the choice", nato_wait.has("IC5576"))
	check_true("2.3b: NATO's US airborne units are waiting for the choice",
		nato_wait.has("IC5691") or nato_wait.has("IC5700"))
	var box_after_wait: Array = []
	for e in prof.landings.pool_for("wp"):
		box_after_wait.append(str(e.get("iid", "")))
	check("2.3b: a waiting unit does not slip into the Box before the choice",
		box_after_wait.has("IC5507"), false)
	check("2.3b: the Box keeps only what was already in it (setup)",
		box_after_wait.size(), box_before.size())
	# 玩家（这里是代打的默认选择）挑「入盒」→ 这批进 Special Assets Box
	var r: Dictionary = prof.resolve_special_pending(a, "wp", wp_wait, "box")
	check("2.3b: box choice resolves the WP batch", int(r.get("count", 0)), wp_wait.size())
	var nato_ids: Array = []
	nato_ids = nato_wait.duplicate()
	prof.resolve_special_pending(a, "nato", nato_ids, "box")
	var wp_box: Array = []
	for e in prof.landings.pool_for("wp"):
		wp_box.append(str(e.get("iid", "")))
	check_true("2.3b box: 103 Gd AB Div lands in the WP Special Assets Box", wp_box.has("IC5507"))
	var nato_box: Array = []
	for e in prof.landings.pool_for("nato"):
		nato_box.append(str(e.get("iid", "")))
	check_true("2.3b box: NATO box gets the UK 22 SAS", nato_box.has("IC5576"))
	check_true("2.3b box: NATO box gets the US airborne units",
		nato_box.has("IC5691") or nato_box.has("IC5700"))
	check("2.3b box units are NOT on the map", a.unit_state.has("IC5507"), false)
	var kinds: Dictionary = prof.landings.kinds_of(a, "IC5507")
	check("2.3b boxed airborne keeps its air-drop kind", bool(kinds.get("air", false)), true)
	check("2.3b: no batch is left waiting after the choice",
		prof.special_pending.size(), 0)
	# 下一个战争回合不会重复入盒
	var n_before: int = prof.landings.pool_for("wp").size()
	prof.war_turn = 3
	prof.on_turn_begin(a)
	check("2.3b no duplicate box arrival on the next war turn",
		prof.landings.pool_for("wp").size(), n_before)


func _test_special_regular_choice() -> void:
	var a := _load("10.3", [3, 3])
	var prof = a.profile
	var arrived_before := 0
	for c in prof.special_candidates():
		if bool(c.get("arrived", false)):
			arrived_before += 1
	check("2.3b candidates: nobody arrived before the first turn begins", arrived_before, 0)
	prof.mode = "war"
	prof.war_turn = 2
	prof.on_turn_begin(a)
	# 2.3b：到货先挂成待选批次，等本回合准备阶段玩家拍板（进盒 / 地面增援）。
	var pend: Array = prof.special_pending_for("wp")
	check_true("2.3b arrival queues a pending batch", not pend.is_empty())
	var in_pending := false
	for u in prof.special_pending_units("wp"):
		if str(u.get("unitId", "")) == "IC5507":
			in_pending = true
	check("2.3b pending batch carries IC5507", in_pending, true)
	var box_early := false
	for e in prof.landings.pool_for("wp"):
		if str(e.get("iid", "")) == "IC5507":
			box_early = true
	check("2.3b pending batch is NOT in the Box before the choice", box_early, false)
	check_true("2.3b pending blocks the phase end until decided",
		str(prof.phase_end_block(a)).begins_with("2.3b"))
	var r0: Dictionary = prof.resolve_special_pending(a, "wp", ["IC5507"], "regular")
	check("2.3b resolve accepts the regular choice", bool(r0.get("ok", false)), true)
	var in_box := false
	for e in prof.landings.pool_for("wp"):
		if str(e.get("iid", "")) == "IC5507":
			in_box = true
	check("2.3b regular choice: NOT in the Special Assets Box", in_box, false)
	check("2.3b regular choice recorded for the log", prof.special_choice_of("IC5507"), "regular")
	var arrived_wp := false
	var not_arrived := 0
	var total_c := 0
	for c in prof.special_candidates():
		total_c += 1
		if str(c.get("side", "")) == "wp" and int(c.get("periodTurn", 0)) == 2 \
				and bool(c.get("arrived", false)):
			arrived_wp = true
		if not bool(c.get("arrived", true)):
			not_arrived += 1
	check_true("2.3b candidates: 10.3 has war-T2 candidates", total_c > 0)
	check("2.3b candidates mark the processed war-T2 batches as arrived", arrived_wp, true)
	# 10.5 有 T2–T5 多批：跑过 war T2 后，后面的批次仍未到达
	var d := _load("10.5")
	var pd = d.profile
	pd.mode = "war"
	pd.war_turn = 2
	pd.on_turn_begin(d)
	var t2_arrived := 0
	var t2_total := 0
	var t3_unarrived := 0
	var t3_total := 0
	for c in pd.special_candidates():
		var pt := int(c.get("periodTurn", 0))
		if pt == 2:
			t2_total += 1
			if bool(c.get("arrived", false)):
				t2_arrived += 1
		elif pt == 3:
			t3_total += 1
			if not bool(c.get("arrived", true)):
				t3_unarrived += 1
	check_true("2.3b candidates: 10.5 has war-T2 and war-T3 batches", t2_total > 0 and t3_total > 0)
	check("2.3b candidates (10.5): war-T2 batches arrived", t2_arrived, t2_total)
	check("2.3b candidates (10.5): war-T3 batches stay un-arrived", t3_unarrived, t3_total)
	var queued := {}
	for b in a.due_reinforcements:
		for u in b.get("units", []):
			if str(u.get("unitId", "")) == "IC5507":
				queued = b
	check_true("2.3b regular choice: queued as a ground reinforcement batch", not queued.is_empty())
	if not queued.is_empty():
		check("2.3b regular batch is due at the END of this turn",
			int(queued.get("turn", 0)), int(a.turn))
		check("2.3b regular batch keeps nation for 5.3b",
			str(((queued.get("units", []) as Array)[0] as Dictionary).get("nation", "")), "su")
		check_true("2.3b regular batch has no specified location (5.3b applies)",
			not queued.has("areas") and not queued.has("hexes"))
	var r: Dictionary = a._place_batch(queued, "wp")
	check("2.3b regular-choice unit placed", int(r.get("placed", 0)), 1)
	var hx := str(a.unit_state.get("IC5507", {}).get("hex", ""))
	check_true("2.3b regular-choice arrives via 5.3b eastern entry area (%s)" % hx,
		hx != "" and _area_of(a, hx) != "")
	var can: Dictionary = prof.landing_can(a, "wp", "IC5507", hx, "air")
	check("7.6d: after arriving as a regular reinforcement it can never land",
		bool(can.get("ok", true)), false)
	# 待选队列本身必须进 work state 快照（否则恢复后闸门与窗口都对不上）
	var d2 := _load("10.3", [3, 3])
	var p2 = d2.profile
	p2.mode = "war"
	p2.war_turn = 2
	p2.on_turn_begin(d2)
	var pre: Dictionary = p2.capture_work_state()
	check_true("2.3b pending is captured in the work state",
		(pre as Dictionary).get("special_pending", []).size() > 0)
	p2.resolve_special_pending(d2, "wp", ["IC5507"], "box")
	p2.restore_work_state(pre)
	var back := false
	for u in p2.special_pending_units("wp"):
		if str(u.get("unitId", "")) == "IC5507":
			back = true
	check("2.3b pending survives the work-state snapshot", back, true)


# ---------------------------------------------------------------- Run-Up：空军 / 2.3b 增援
func _test_runup_arrivals() -> void:
	var d := _load("10.4")
	var pd = d.profile
	check("10.4 opens in run-up", str(pd.get("mode")), "runup")
	pd.runup_turn = 2
	pd.on_phase_begin(d, "nato", "reinforcement")
	var got := 0
	for u in pd.airwar.units:
		var iid := str(u.get("iid", ""))
		if (iid.begins_with("IC5725#A") or iid.begins_with("IC6004#A")) \
				and str(u.get("box", "")) == str(pd.airwar.BOX_AVAILABLE):
			got += 1
	check("1.3 Run-Up 2: both NATO air reinforcements reach the Available Box", got, 2)
	# 同一回合再进一次不会重复发
	pd.on_phase_begin(d, "nato", "reinforcement")
	var got2 := 0
	for u in pd.airwar.units:
		var iid2 := str(u.get("iid", ""))
		if iid2.begins_with("IC5725#A") or iid2.begins_with("IC6004#A"):
			got2 += 1
	check("Run-Up air arrivals are not duplicated", got2, 2)


# ---------------------------------------------------------------- 到达当回合不运作（结构性）
func _test_arrival_timing_shape() -> void:
	var a := _load("10.3")
	var prof = a.profile
	prof.mode = "war"
	# 1.4：战争回合的普通增援在玩家回合末的 Reinforcements 阶段到场（后面没有该方阶段）→ 当回合不运作。
	var wp_seq: Array = prof.phase_order("wp")
	var nato_seq: Array = prof.phase_order("nato")
	check("war: WP turn ends with Reinforcements", str(wp_seq[wp_seq.size() - 1]), "reinforcement")
	check("war: NATO turn ends with Reinforcements", str(nato_seq[nato_seq.size() - 1]), "reinforcement")
	# R3：Run-Up 的增援在 Movement 之前到位（可当回合用）。
	prof.mode = "runup"
	check("run-up: reinforcements precede movement", prof.phase_order("wp"), ["reinforcement", "movement"])


# ---------------------------------------------------------------- 9.1 Historical POMCUS（可选）
func _test_pomcus_option() -> void:
	var a := _load("10.3")
	var prof = a.profile
	check("9.1 option is off by default", prof.pomcus_enabled, false)
	var eras: Dictionary = prof.pomcus.get("eras", {})
	check_true("pomcus.json has entries for 1962/1975/1983/1989",
		eras.has("1962") and eras.has("1975") and eras.has("1983") and eras.has("1989"))
	check("9.1: no 1945 entries (no POMCUS sites in 1945)", eras.has("1945"), false)
	check("9.1 available for a 1962-era scenario", prof.pomcus_available(), true)
	check("9.1 not available for a 1945 scenario (no POMCUS sites)",
		_load("10.1").profile.pomcus_available(), false)
	# 1962 Turn 3: 4 US Inf Div (IC5654) → Kaiserslautern 23.30
	var batch := {}
	for b in a.scenario.get("reinforcements", []):
		if str(b.get("side", "")) == "nato" and str(b.get("period", "")) == "war" \
				and int(b.get("periodTurn", 0)) == 3 and str(b.get("formation", "")) == "4 US Inf Div":
			batch = b
	check_true("found 1962 war turn 3 '4 US Inf Div' batch", not batch.is_empty())
	var u0: Dictionary = (batch.get("units", []) as Array)[0]
	var off_pool: Array = prof.reinforcement_unit_pool(a, "nato", u0, batch, [], {})
	check("9.1 off: US unit uses the 5.3b POMCUS pool", off_pool.size(), _pomcus_total(a))
	prof.set_pomcus_enabled(true)
	var on_pool: Array = prof.reinforcement_unit_pool(a, "nato", u0, batch, [], {})
	check("9.1 on: IC5654 is pinned to Kaiserslautern (23.30)", on_pool, ["23.30"])
	var r: Dictionary = a._place_batch(batch, "nato")
	check("9.1 on: batch placed", int(r.get("placed", 0)), (batch.get("units", []) as Array).size())
	check("9.1 on: IC5654 lands in 23.30", str(a.unit_state.get("IC5654", {}).get("hex", "")), "23.30")
	# 未列入 9.1 的美军单位（101 US Abn Div，10.4）仍走 5.3b
	var d := _load("10.4")
	var pd = d.profile
	pd.set_pomcus_enabled(true)
	var unlisted := {}
	for b in d.scenario.get("reinforcements", []):
		if str(b.get("side", "")) == "nato" and str(b.get("period", "")) == "war" \
				and str(b.get("formation", "")) == "101 US Abn Div":
			unlisted = b
	check_true("found the 1975 unlisted 101 US Abn Div batch", not unlisted.is_empty())
	var u1: Dictionary = (unlisted.get("units", []) as Array)[0]
	check("9.1 on: unlisted units still use 5.3b (POMCUS pool)",
		pd.reinforcement_unit_pool(d, "nato", u1, unlisted, [], {}).size(), _pomcus_total(d))
	# 1975 Turn 4: 2 US Arm Div 6-4-8 Arm Bde (1) = IC5600 → Mönchengladbach 34.32
	# （IC5579 是 1 Cav Div 1 旅，走 Turn 5 Maastricht 33.35，见下条）
	check("9.1 on (1975): IC5600 → Mönchengladbach 34.32",
		str(pd._pomcus_hexes().get("IC5600", "")), "34.32")
	check("9.1 on (1975): IC5579 (1 Cav Div 1) → Maastricht 33.35",
		str(pd._pomcus_hexes().get("IC5579", "")), "33.35")
	# 1989（10.7）：印面 Turn 9 的两枚按 OOA war 回合 8 对齐
	var c := _load("10.7")
	var pc = c.profile
	pc.set_pomcus_enabled(true)
	check("9.1 on (1989): IC5584 (1 Cav Div 155) → Maastricht 33.35",
		str(pc._pomcus_hexes().get("IC5584", "")), "33.35")
	check("9.1 on (1989): IC5667 (5 Inf Div 256) → Emmen 43.30",
		str(pc._pomcus_hexes().get("IC5667", "")), "43.30")
	var gaps: Array = prof.pomcus.get("gaps", [])
	check_true("9.1 data registers the 1983 Turn 7 Lahr gap",
		gaps.size() > 0 and str((gaps[0] as Dictionary).get("era", "")) == "1983")
	# 开关进 work state 快照
	var snap: Dictionary = prof.capture_work_state()
	prof.set_pomcus_enabled(false)
	prof.restore_work_state(snap)
	check("9.1 toggle survives the work-state snapshot", prof.pomcus_enabled, true)


# ---------------------------------------------------------------- 同一 profile 开新局：批次 5 运行态清零
func _test_scenario_start_reset() -> void:
	var a := _load("10.3")
	var prof = a.profile
	prof.set_pomcus_enabled(true)
	prof.special_choice["IC5507"] = "regular"
	prof.special_arrived.append("IC5507")
	prof.arrival_done["war|3|nato"] = true
	prof.on_scenario_start(a)
	check("on_scenario_start clears the 9.1 toggle", prof.pomcus_enabled, false)
	check("on_scenario_start clears 2.3b choices", prof.special_choice.size(), 0)
	check("on_scenario_start clears special_arrived", prof.special_arrived.size(), 0)
	check("on_scenario_start clears arrival_done", prof.arrival_done.size(), 0)


# ---------------------------------------------------------------- 单番号行映射修正（印面 194 / 197）
func _test_single_label_fix() -> void:
	# 10.5/10.6（1983）：war T5 的 194/197 → IC5709 / IC5710（印面 7-5-9 装甲旅 / 4-4-8 机步旅）
	var a := _load("10.5")
	var ids := _ground_ids(a)
	check_true("10.5 war T5 carries 194 via IC5709", ids.has("IC5709"))
	check_true("10.5 war T5 carries 197 via IC5710", ids.has("IC5710"))
	check("10.5 no longer references IC5593 (194 was mis-bound)", ids.has("IC5593"), false)
	check("10.5 no longer references IC5667 (197 was mis-bound)", ids.has("IC5667"), false)
	var t5 := {}
	for b in a.scenario.get("reinforcements", []):
		if str(b.get("side", "")) == "nato" and int(b.get("periodTurn", 0)) == 5 \
				and str(b.get("formation", "")) == "":
			t5 = b
	var t5_ids: Array = []
	for u in t5.get("units", []):
		t5_ids.append(str(u.get("unitId", "")))
	check_true("10.5 war T5 batch holds both 194 and 197", t5_ids.has("IC5709") and t5_ids.has("IC5710"))
	a.profile.set_pomcus_enabled(true)
	check("9.1 on (1983): IC5709 (194) → Pirmasens 22.30",
		str(a.profile._pomcus_hexes().get("IC5709", "")), "22.30")
	check("9.1 on (1983): IC5710 (197) → Pirmasens 22.30",
		str(a.profile._pomcus_hexes().get("IC5710", "")), "22.30")
	# 10.7/10.8（1989）同两行同样改绑；256 那行仍归 5 US Inf Div 的 IC5667
	var c := _load("10.7")
	var cids := _ground_ids(c)
	check_true("10.7 war T5 carries 194 via IC5709", cids.has("IC5709"))
	check_true("10.7 war T5 carries 197 via IC5710", cids.has("IC5710"))
	# 1989 4 师 2 旅（7-5-9）本来就是 IC5662，属正常引用；194 的错绑由 IC5709 承担
	check_true("10.7 4 US Inf Div 2 Bde (7-5-9) = IC5662", cids.has("IC5662"))
	check("10.7 no longer references IC5580 (197 was mis-bound)", cids.has("IC5580"), false)
	var b256 := {}
	for b in c.scenario.get("reinforcements", []):
		if str(b.get("side", "")) == "nato" and int(b.get("periodTurn", 0)) == 8 \
				and str(b.get("formation", "")) == "5 US Inf Div":
			b256 = b
	var ids256: Array = []
	for u in b256.get("units", []):
		ids256.append(str(u.get("unitId", "")))
	check("10.7 war T8 5 US Inf Div keeps the 256 brigade on IC5667", ids256, ["IC5667"])
	c.profile.set_pomcus_enabled(true)
	check("9.1 on (1989): IC5709 → Pirmasens 22.30",
		str(c.profile._pomcus_hexes().get("IC5709", "")), "22.30")
	check("9.1 on (1989): IC5710 → Pirmasens 22.30",
		str(c.profile._pomcus_hexes().get("IC5710", "")), "22.30")
	check("9.1 on (1989): IC5667 (256) still → Emmen 43.30",
		str(c.profile._pomcus_hexes().get("IC5667", "")), "43.30")


func _init() -> void:
	_test_data_streams()
	_test_categories()
	_test_footnote()
	_test_place_categories()
	_test_air_arrivals()
	_test_special_default_box()
	_test_special_regular_choice()
	_test_runup_arrivals()
	_test_arrival_timing_shape()
	_test_pomcus_option()
	_test_single_label_fix()
	_test_scenario_start_reset()
	print("IC ENTRY  pass=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
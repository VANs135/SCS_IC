extends SceneTree

## IC 补给迹线缓存验收（批次53-A）：
##  - 4.3h 的「算出补给状态」必须与逐格 BFS 原口径完全等价（含 EZOC 抵消、格边可入、
##    敌方占格阻挡、源格过滤），缓存只允许提速，不允许改口径；
##  - 天气变化（边口径 epoch）与状态变化（state_revision）都要重算，不许沿用旧结果；
##  - 缓存命中后逐格查询要足够快（1945 剧本 2017 格），否则进攻预览会卡。
## 运行：godot --headless --path . --script tests/test_ic_supply_trace_cache.gd

const WORK_ID := "iron-curtain"
const SCEN := "10.1"
const HexGridScript = preload("res://scripts/core/hexgrid.gd")

var fails := 0
var passes := 0


func check(label: String, got, want) -> void:
	if str(got) == str(want):
		passes += 1
	else:
		fails += 1
		print("FAIL  ", label, "  got=", str(got), "  want=", str(want))


func check_true(label: String, cond: bool) -> void:
	check(label, cond, true)


## 独立参考实现：直接照 4.3h 原文逐格 BFS，只用 state 的公开口径，不复用 profile 的缓存。
func _brute_reach(state, prof, side: String) -> Dictionary:
	var reach := {}
	var q: Array = []
	for raw in prof.supply_sources(state.hexes, side):
		var s := str(raw)
		if not state.hexes.has(s) or reach.has(s):
			continue
		if not state.enemy_units_at(s, side).is_empty():
			continue
		if state.is_enemy_zoc(s, side) and state.hex_units_side(s, side).is_empty():
			continue
		reach[s] = true
		q.append(s)
	var head := 0
	while head < q.size():
		var cur := str(q[head])
		head += 1
		for nb in HexGridScript.neighbors(cur):
			var nk := str(nb)
			if nk == "" or reach.has(nk) or not state.hexes.has(nk):
				continue
			if not state.enemy_units_at(nk, side).is_empty():
				continue
			if state.is_enemy_zoc(nk, side) and state.hex_units_side(nk, side).is_empty():
				continue
			if not state.can_enter_for_zoc("", cur, nk, side):
				continue
			reach[nk] = true
			q.append(nk)
	return reach


func _cmp_all(label: String, state, prof, side: String) -> void:
	var ref := _brute_reach(state, prof, side)
	var bad := 0
	var oos := 0
	for raw in state.hexes.keys():
		var hx := str(raw)
		var want := not ref.has(hx)
		if bool(prof._trace_oos(state, hx, side)) != want:
			bad += 1
		if want:
			oos += 1
	check(label + " 全格与参考不一致数（" + side + "）", bad, 0)
	check_true(label + " 参考里通补格数 > 0（" + side + "，断补 " + str(oos) + " 格）", ref.size() > 0)


func _initialize() -> void:
	var gs := GameState.new()
	var ok: bool = gs.load_work(WORK_ID, SCEN)
	check_true("载入剧本 " + SCEN, ok)
	var prof = gs.profile

	# 1) 冷缓存：与独立参考逐格一致。
	var t0 := Time.get_ticks_usec()
	_cmp_all("冷启动", gs, prof, "nato")
	_cmp_all("冷启动", gs, prof, "wp")
	var cold_ms := (Time.get_ticks_usec() - t0) / 1000.0

	# 2) 热缓存：再逐格比一遍，并且要明显更快（同口径）。
	t0 = Time.get_ticks_usec()
	_cmp_all("热缓存", gs, prof, "nato")
	_cmp_all("热缓存", gs, prof, "wp")
	var warm_ms := (Time.get_ticks_usec() - t0) / 1000.0
	check_true("热缓存比对不慢于冷启动（cold=%.1fms warm=%.1fms）" % [cold_ms, warm_ms],
		warm_ms <= cold_ms)

	# 3) 常用查询要够快：逐格查 200 次（模拟进攻预览反复取格状态）。
	t0 = Time.get_ticks_usec()
	var keys: Array = gs.hexes.keys()
	for i in mini(200, keys.size()):
		prof._trace_oos(gs, str(keys[i]), "nato")
	var per_ms := (Time.get_ticks_usec() - t0) / 1000.0
	check_true("200 次缓存命中 < 60ms（实测 %.1fms）" % per_ms, per_ms < 60.0)

	# 4) 天气变化：边口径 epoch 变，结果必须仍与参考一致。
	var old_weather: String = str(gs.weather)
	gs.weather = "soup" if old_weather != "soup" else "clear"
	_cmp_all("天气切换后", gs, prof, "nato")
	_cmp_all("天气切换后", gs, prof, "wp")
	gs.weather = old_weather
	_cmp_all("天气复原后", gs, prof, "nato")

	# 5) 状态变化：消灭一个敌方单位后必须重算（不许沿用旧可达集合）。
	var victim := ""
	for uid in gs.unit_state:
		if gs.unit_side(str(uid)) == "wp" and gs.is_alive(uid):
			victim = str(uid)
			break
	check_true("找到可由 wp 侧单位做状态变化的样本", victim != "")
	if victim != "":
		var rev_before: int = gs.state_revision
		gs.eliminate_unit(victim)
		check_true("消灭单位后 state_revision 自增", gs.state_revision > rev_before)
		_cmp_all("状态变化后", gs, prof, "wp")

	# 6) 20 次「状态变化 + 查询」的整轮开销：1945 剧本原先约 4.7s，缓存后应远低于此。
	t0 = Time.get_ticks_usec()
	for i in 20:
		gs.state_revision += 1
		prof._trace_oos(gs, "10.20", "nato")
	var bump_ms := (Time.get_ticks_usec() - t0) / 1000.0
	check_true("20 次状态变化重算 < 1200ms（实测 %.1fms）" % bump_ms, bump_ms < 1200.0)

	# 7) 1.2d：初期纪元的场次才按 4.3h 算迹线；冷战各场次根本不用补给规则，
	#    supply_map 必须直接给空表（AI 侧按全通补处理），不许白跑整图 BFS。
	check_true("初期纪元剧本 %s 开迹线" % SCEN, prof.uses_supply_trace("nato"))
	var cold := GameState.new()
	check_true("载入冷战剧本 10.5", cold.load_work(WORK_ID, "10.5"))
	check("10.5 不用补给迹线", cold.profile.uses_supply_trace("nato"), false)
	t0 = Time.get_ticks_usec()
	var cold_map: Dictionary = cold.supply_map("nato")
	var cold_map_ms := (Time.get_ticks_usec() - t0) / 1000.0
	check("10.5 supply_map 为空表", cold_map.size(), 0)
	check_true("10.5 supply_map 不跑全图 BFS（%.1fms < 20ms）" % cold_map_ms, cold_map_ms < 20.0)
	var cold_map_wp: Dictionary = cold.supply_map("wp")
	check("10.5 wp 侧同样空表", cold_map_wp.size(), 0)

	print("TOTAL ", passes + fails, "  PASS ", passes, "  FAIL ", fails)
	quit(0 if fails == 0 else 1)

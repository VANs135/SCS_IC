extends SceneTree

## 批次 86：AI 侧阶段末超堆叠必须由 AI 自己派（SCS 4.0a）。
## 缺陷：`_ai_turn` 里结束阶段撞上超堆叠时，`end_phase()` 按 4.0a 停在原地等拥有者选，
## AI 循环看到「阶段没变」就 break 交回玩家，而选择窗口是给拥有者的 —— AI 那一侧
## 的待选既没人答、也没法过阶段，整局卡住。
## 运行：godot --headless --path . --script tests/test_ic_ai_overstack.gd

var fails := 0
var passes := 0


func check(label: String, got, want) -> void:
	if str(got) == str(want):
		passes += 1
		print("PASS  ", label)
	else:
		fails += 1
		print("FAIL  %s  got=%s want=%s" % [label, str(got), str(want)])


func check_true(label: String, cond: bool) -> void:
	check(label, cond, true)


func _init() -> void:
	call_deferred("_run")


func _settle(n := 6) -> void:
	for i in n:
		await process_frame


func _ground(uid: String, defs: Dictionary) -> bool:
	return ["infantry", "armor", "mech_infantry", "mountain", "cavalry", "airborne"] \
		.has(str(defs[uid].get("class", "")))


## 在 `hx` 摆一整套本方地面单位，并把 `reinforced` 清掉（入场区里的增援按 5.1b 不占堆叠位）。
func _stack_ground(a, hx: String, count: int) -> Array:
	var st = a.state
	var side: String = a.ai_side
	var picked: Array = []
	for u in st.unit_state:
		var uid := str(u)
		if picked.size() >= count:
			break
		if not st.is_on_map(uid) or st.unit_side(uid) != side:
			continue
		if not _ground(uid, st.unit_defs):
			continue
		picked.append(uid)
	if picked.size() < count:
		return []
	for i in picked.size():
		st._place_unit(str(picked[i]), hx, false)
		st.unit_state[str(picked[i])]["reinforced"] = false
	st.invalidate_zoc()
	return picked


## 找一格空格：普通地形（堆叠上限 2）、不是全格桥、两侧都没有单位。
func _pick_hex(a, need_slots := 2) -> Array:
	var st = a.state
	var side: String = a.ai_side
	for hx in st.hexes.keys():
		var h := str(hx)
		if st.hex_units(h).size() > 0:
			continue
		if st.terrain_names(h).has("Ocean"):
			continue
		if st.is_full_hex_bridge(h):
			continue
		if st._stack_limit_at(h, side) != need_slots:
			continue
		return [h, []]
	return []


func _run() -> void:
	var a = load("res://main.tscn").instantiate()
	a.work_id = "iron-curtain"
	a.scenario_id = "10.1"
	a.game_mode = "PVE"
	a.player_side = "wp"
	a.game_seed = 1945
	root.add_child(a)
	await _settle(10)
	check_true("盘面已装配", a.state != null)
	if a.state == null:
		quit(1)
		return
	var st = a.state
	var found := _pick_hex(a)
	check_true("找到一格本方地面堆叠", not found.is_empty())
	if found.is_empty():
		quit(1)
		return
	var hx := str(found[0])
	# 堆到超限：limit 2（IC 5.1）→ 再塞 3 个地面单位必然超
	var ids: Array = _stack_ground(a, hx, 3)
	check_true("凑齐 3 个地面单位", ids.size() == 3)
	if ids.size() < 3:
		quit(1)
		return
	var before: Array = st.hex_units_side(hx, a.ai_side)
	check("3 个地面单位塞进去后超堆叠", st._stack_fits_ids(before, a.ai_side, hx), false)
	var excess_before: int = st._stack_excess(st._stacking_units(before), a.ai_side, hx)
	check_true("超了至少 1 个位", excess_before >= 1)

	# ---------- 1) 触发条件：end_phase 按 4.0a 停在原地，把待选留给拥有者
	st.active_side = a.ai_side
	st.phase = GameState.Phase.MOVEMENT
	var phase_before := int(st.phase)
	st.end_phase()
	check("AI 侧超堆叠被登记待选", st.overstack_pending.size(), 1)
	check("阶段停住等拥有者选（这就是原来卡死的地方）", int(st.phase), phase_before)
	check_true("待选属于 AI 侧", st.has_overstack_pending(a.ai_side))

	# ---------- 2) AI 自己派：清完再收，阶段能过
	a._ai_end_phase()
	check("AI 清完自己的超堆叠", st.overstack_pending.size(), 0)
	check_true("剩余堆叠合法", st._stack_fits_ids(st.hex_units_side(hx, a.ai_side), a.ai_side, hx))
	var alive: int = st.hex_units_side(hx, a.ai_side).size()
	check("只消灭超额的个数", alive, before.size() - excess_before)
	var gone := ""
	for uid in ids:
		if not st.is_alive(str(uid)):
			gone = str(uid)
	check_true("消灭的确实是这一堆里的一个", gone != "")
	# 4.0a 由拥有者挑；AI 的托管口径是「攻击力最弱的一枚」
	if gone != "":
		var weak := true
		for uid in ids:
			if str(uid) == gone:
				continue
			if st.printed_attack(str(uid)) < st.printed_attack(gone):
				weak = false
		check_true("AI 消灭的是攻击力最弱的那一枚", weak)
	check_true("阶段已经过去（不再停在同一段）",
		int(st.phase) != phase_before or str(st.active_side) != a.ai_side)

	# ---------- 3) 5.1a 额外位：不能把唯一占额外位的直升机挑掉
	var a2 = load("res://main.tscn").instantiate()
	a2.work_id = "iron-curtain"
	a2.scenario_id = "10.7"
	a2.game_mode = "PVE"
	a2.player_side = "wp"
	a2.game_seed = 1989
	root.add_child(a2)
	await _settle(10)
	var st2 = a2.state
	var helo := ""
	for u in st2.unit_state:
		var uid := str(u)
		if st2.unit_side(uid) != a2.ai_side:
			continue
		if st2.is_on_map(uid) and st2._stack_units_kind(uid) == "extra":
			helo = uid
			break
	check_true("找到一架可占额外位的直升机", helo != "")
	if helo != "":
		var f2 := _pick_hex(a2)
		var hx2 := str(f2[0]) if not f2.is_empty() else ""
		if hx2 == "":
			hx2 = str(st2.unit_state[helo]["hex"])
		# 3 个地面 + 1 架直升机：regular 4，extra 1，上限 2+1=3 → 超 1
		var three: Array = _stack_ground(a2, hx2, 3)
		st2._place_unit(helo, hx2, false)
		st2.unit_state[helo]["reinforced"] = false
		st2.invalidate_zoc()
		var before2: Array = st2.hex_units_side(hx2, a2.ai_side)
		check_true("3 地面 + 1 直升机超堆叠",
			not st2._stack_fits_ids(before2, a2.ai_side, hx2))
		var excess2: int = st2._stack_excess(st2._stacking_units(before2), a2.ai_side, hx2)
		st2.active_side = a2.ai_side
		st2.phase = GameState.Phase.MOVEMENT
		st2.end_phase()
		check("登记待选", st2.overstack_pending.size(), 1)
		a2._ai_end_phase()
		check("清完待选", st2.overstack_pending.size(), 0)
		check_true("唯一占额外位的直升机没被挑掉（5.1a）", st2.is_alive(helo))
		check_true("剩余堆叠合法（含额外位）",
			st2._stack_fits_ids(st2.hex_units_side(hx2, a2.ai_side), a2.ai_side, hx2))
		check("只消灭超额的个数（含直升机）",
			st2.hex_units_side(hx2, a2.ai_side).size(), before2.size() - excess2)
		if three.size() == 3:
			var dead_ground := 0
			for uid in three:
				if not st2.is_alive(str(uid)):
					dead_ground += 1
			check("被消灭的是地面单位", dead_ground, excess2)

	# ---------- 4) 原语：_ai_clear_overstack 返回真、待选清空
	var st3 = a2.state
	var f3 := _pick_hex(a2)
	if not f3.is_empty():
		var hx3 := str(f3[0])
		_stack_ground(a2, hx3, 3)
		st3.active_side = a2.ai_side
		st3.phase = GameState.Phase.MOVEMENT
		st3.end_phase()
		if st3.has_overstack_pending(a2.ai_side):
			check_true("_ai_clear_overstack 能解开本方待选", a2._ai_clear_overstack())
			check("解开后待选为空", st3.overstack_pending.size(), 0)
	a.queue_free()
	a2.queue_free()
	await _settle(2)

	print("IC AI OVERSTACK  passes=%d  fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)

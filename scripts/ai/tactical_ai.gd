class_name TacticalAI
extends SimpleAI

## P2/P4 决策脑：老兵 / 王牌（新兵仍直接用 SimpleAI 基线）。
##
## 与 SimpleAI 共用全部规则入口与动作流程（step 分派、增援/空中/炮击/移动/战斗/
## 突袭的合法命令都落到同一个 GameState 公开接口），只在“选哪一个”的地方换成
## AiEvaluator 的评分；不改规则、不掷额外骰子、不消耗 state.rng。
##
## 老兵（veteran）：目标价值 + 补给风险 + 威胁图 + 步数价值；炮击/空袭按价值与
## 守备强度排序，战斗/突袭按 CRT 期望值挑目标；不失误（无随机次优）。
## 王牌（ace）：在老兵评分上做有限前瞻——移动候选取老兵分前 K 格，再叠加
## “走到该格后下一战斗阶段可打出的最佳相邻攻击收益”（2 拍）；并守住本方
## 控制中的高价值目标（预备队/留后手）。单决策设时间上限（ACE_DECISION_BUDGET_MS），
## 超预算立刻降级为老兵评分（ace_fallbacks 计数）。

const AiEvaluatorScript = preload("res://scripts/ai/ai_evaluator.gd")
const CombatOrder = preload("res://scripts/ai/ai_combat_order.gd")
const Fire = preload("res://scripts/ai/ai_fire_support.gd")
var _fire := {}
var staff_reserved := []

const COMBAT_MIN_COL := 2          # 与 SimpleAI 一致：至少 1:1 列
const OVERRUN_MIN_COL := 4         # 与 SimpleAI 一致：突袭门槛
const ACE_DECISION_BUDGET_MS := 140
const ACE_LOOKAHEAD_TOP_K := 8
const ACE_LOOKAHEAD_WEIGHT := 1.0
const ACE_OBJECTIVE_BONUS := 0.8
const ACE_RESERVE_BONUS := 0.35
const COMBAT_OBJECTIVE_WEIGHT := 0.5
const OVERRUN_OBJECTIVE_WEIGHT := 0.5
## 向当前目标格推进的主项：每近 1 格 +8；同距离的落点再由评估器按
## 补给/威胁/目标价值/堆叠细分（与 SimpleAI 的“最小距离”方向一致，不跑偏）。
const GOAL_STEP_WEIGHT := 8.0

var difficulty := "veteran"
var evaluator = null
## 王牌档因预算/测试开关降级到老兵评分的次数（只读观测用）。
var ace_fallbacks := 0
## 测试用：强制王牌前瞻走“超预算降级”，不依赖真实耗时。
var force_budget_fallback := false

var _ace_t0_ms := 0
var _ace_hit := false
## 行走场缓存。过去按 state.state_revision 整体失效：每走一步就把全队 Dijkstra
## 全部重建（1989 大图 158 枚、单枚 20–40 ms，整方一阶段几十秒，表现为卡死）。
## 现在逐单位记指纹：一步移动只作废被移动的那一枚，其余单位的可达格没变。
var _field_cache: Dictionary = {}
var _field_stamp: Dictionary = {}
var _field_env := ""
var _field_phase := -1
var _field_turn := -999999
var _moved_this_step := false
var _last_moved := ""
var _occ: Dictionary = {}
var _ov_cache: Dictionary = {}
var _ov_key_cache: Dictionary = {}
## 本阶段每枚单位上一步的出发格：目标是等权的相邻格时，不许原地折返
## （10.3 Run-Up 里同一枚在 22.28/23.28 之间来回走的死循环）。
var _prev_hex: Dictionary = {}
## 本阶段每枚单位走过的格（uid → {hex: true}）：同一枚不许再被派回走过的格，
## 否则「最近的空格目标」在链式目标上会绕成 A→B→C→A 的循环。
var _visited: Dictionary = {}


func _init(p_difficulty: String = "veteran") -> void:
	difficulty = p_difficulty


func _planning_level() -> String:
	return difficulty


func setup(p_state: GameState, p_side: String) -> void:
	super.setup(p_state, p_side)
	evaluator = AiEvaluatorScript.new()
	evaluator.setup(p_state, p_side, difficulty)
	if planner != null:
		evaluator.set_planner(planner)


func set_difficulty(p_difficulty: String) -> void:
	difficulty = p_difficulty
	if planner != null:
		planner.difficulty = p_difficulty
		planner.invalidate()
	if evaluator != null:
		evaluator.difficulty = p_difficulty


func begin_half_turn() -> void:
	super.begin_half_turn()
	_fire.clear()
	_field_cache.clear()
	_field_stamp.clear()
	_field_env = ""
	_field_phase = -1
	_field_turn = -999999
	_moved_this_step = false
	_last_moved = ""
	_occ.clear()
	_ov_cache.clear()
	_ov_key_cache.clear()
	_prev_hex.clear()
	_visited.clear()
	ace_fallbacks = 0
	if planner != null:
		planner.invalidate()
	if evaluator != null:
		evaluator.invalidate()


func refresh_plan() -> void:
	super.refresh_plan()
	if evaluator != null:
		evaluator.invalidate()


func step() -> Dictionary:
	_ace_t0_ms = Time.get_ticks_msec()
	_ace_hit = false
	_moved_this_step = false
	_last_moved = ""
	# 环境指纹（敌方落点/状态、天气、渡口用量、工兵作业）每步算一次：
	# 我方自己的移动不在其中，所以一步移动不会牵连别的单位的行走场。
	_field_env = _field_env_now()
	_build_occ()
	var r: Dictionary = super.step()
	if bool(r.get("acted", false)) and evaluator != null:
		# 一步动作后状态/控制区/ZOC 都会变，下一次决策重新评估。
		evaluator.invalidate()
		if _moved_this_step and _last_moved != "":
			_field_cache.erase(_last_moved)
			_field_stamp.erase(_last_moved)
		elif bool(r.get("runup_roll", false)):
			# 6.0f 的续掷骰只是把这一堆记满脚程再换下一堆，盘面走法场没变化；
			# 整表作废会让 1989 剧本 Run-Up 每掷一次骰就重算 80 枚的走法（300 ms+）。
			pass
		else:
			# 炮击/空袭/战斗/突袭/增援等会改敌军或在盘面新增单位：整表作废最稳。
			_field_cache.clear()
			_field_stamp.clear()
	return r


func _field_env_now() -> String:
	var parts: Array = [str(state.phase), str(state.turn), str(state.weather)]
	for id in state.unit_state:
		var st: Dictionary = state.unit_state[id]
		if not bool(state.is_alive(id)) or state.unit_side(id) == side:
			continue
		var hx := str(st.get("hex", ""))
		if hx == "":
			continue
		parts.append("%s@%s%s%s" % [str(id), hx, "D" if bool(st.get("dg", false)) else "",
			"O" if bool(st.get("oos", false)) else ""])
	for key in state.ferry_crossings:
		parts.append("f%s=%d" % [str(key), int(state.ferry_crossings[key])])
	parts.append("w%d" % state.engineer_works.size())
	return "|".join(parts)


## 本步的占格索引（hex → 在场单位 id）：突袭候选要按格内编组判断，
## 每步建一次 O(单位数)，比逐格回扫整张单位表便宜得多。
func _build_occ() -> void:
	_occ = {}
	for id in state.unit_state:
		var u := str(id)
		if not state.is_alive(u):
			continue
		var hx := str(state.unit_state[u].get("hex", ""))
		if hx == "":
			continue
		if _occ.has(hx):
			(_occ[hx] as Array).append(u)
		else:
			_occ[hx] = [u]


## 该格有没有本方单位（用本步的占格索引，别再回扫整张单位表）。
func _ally_at(hx: String) -> bool:
	if hx == "" or not _occ.has(hx):
		return false
	for raw in _occ[hx]:
		if state.unit_side(str(raw)) == side:
			return true
	return false


func _occ_sig(hx: String) -> String:
	if hx == "" or not _occ.has(hx):
		return "-"
	var ids: Array = (_occ[hx] as Array).duplicate()
	ids.sort()
	return ",".join(ids)


## 突袭候选逐单位缓存：`overrun_targets_for` 要对每格边跑作品层的攻击/突袭准入，
## 1989 大图全员扫一遍 60–100 ms，而它只随本格/邻格占位、自身脚程、突袭锁定变化。
func _overrun_options(uid: String) -> Array:
	if _occ.is_empty():
		_build_occ()
	var st: Dictionary = state.unit_state.get(uid, {})
	var hx := str(st.get("hex", ""))
	var parts: Array = [str(state.phase), str(state.turn), str(state.weather), hx,
		"%.2f" % float(st.get("mp_spent", 0.0)), str(state.overrun_units.size()),
		_occ_sig(hx)]
	for nb in HexGrid.neighbors(hx):
		parts.append(_occ_sig(str(nb)))
	var key := "|".join(parts)
	if _ov_cache.has(uid) and str(_ov_key_cache.get(uid, "")) == key:
		return _ov_cache[uid]
	var opts: Array = super._overrun_options(uid)
	_ov_cache[uid] = opts
	_ov_key_cache[uid] = key
	return opts


func _ace_budget_hit() -> bool:
	if difficulty != "ace":
		return false
	if _ace_hit:
		return true
	if force_budget_fallback:
		_ace_hit = true
		ace_fallbacks += 1
		return true
	if Time.get_ticks_msec() - _ace_t0_ms > ACE_DECISION_BUDGET_MS:
		_ace_hit = true
		ace_fallbacks += 1
		return true
	return false


func _walk_cached(uid: String) -> Dictionary:
	if state.phase != _field_phase or state.turn != _field_turn:
		_field_cache.clear()
		_field_stamp.clear()
		_field_phase = state.phase
		_field_turn = state.turn
		_prev_hex.clear()
		_visited.clear()
	if _field_env == "":
		_field_env = _field_env_now()
	var st: Dictionary = state.unit_state.get(uid, {})
	var key := "%s|%s|%.2f|%s" % [_field_env, str(st.get("hex", "")),
		float(st.get("mp_spent", 0.0)), str(st.get("entry_turn", ""))]
	if _field_cache.has(uid) and str(_field_stamp.get(uid, "")) == key:
		return _field_cache[uid]
	var f: Dictionary = state.walk_field(uid)
	_field_cache[uid] = f
	_field_stamp[uid] = key
	return f


func _apply_move(uid: String, pick: String, reach: Dictionary, field: Dictionary) -> bool:
	var origin := str(state.unit_state.get(uid, {}).get("hex", ""))
	var ok: bool = super._apply_move(uid, pick, reach, field)
	if ok:
		_moved_this_step = true
		_last_moved = uid
		if origin != "":
			_prev_hex[uid] = origin
			var seen: Dictionary = _visited.get(uid, {})
			seen[origin] = true
			seen[pick] = true
			_visited[uid] = seen
	return ok


# ------------------------------------------------------------------ 移动
func _step_reinforcement() -> Dictionary:
	if not unit_scope.is_empty():
		return {}
	if not state.reinforcement_hold_pending:
		return {}
	evaluator.ensure()
	# 新方案：有代价的增援先过判胜档位，扣分掉档就放弃并记账。
	for g in state.reinforcement_groups_for(side):
		if not bool(g.get("optional", false)) or int(g.get("vpCost", 0)) <= 0:
			continue
		if int(g.get("entered", 0)) != 0:
			continue
		var idx := int(g.get("index", -1))
		if idx < 0:
			continue
		var decision: Dictionary = evaluator.optional_reinforcement_decision(g)
		if not bool(decision.get("accept", true)):
			if state.resolve_reinforcement(idx, "decline"):
				log_lines.append("放弃增援 %s：%s" % [str(g.get("formation", "")), str(decision.get("reason", ""))])
				if _reinforcement_all_placed():
					state.finish_reinforcement_decisions()
				return {"acted": true}
	return super._step_reinforcement()


func _move_targets() -> Array:
	if evaluator == null:
		return super._move_targets()
	evaluator.ensure()
	# 判胜对照层：行军目标只取战役目标/胜利路径（不再把散兵当最近目标）；
	# 没有战役目标时才退回“追最近的敌人”。
	var targets: Array = evaluator.goal_hexes("")
	if targets.is_empty():
		targets = super._move_targets()
	return targets


## 按目标权重/距离挑该单位要去的具体目标格，而不是只看几何最近。
func _best_goal(uid: String, start: String, targets: Array) -> String:
	var best := ""
	var best_score := -INF
	var best_d := 9999
	for t in targets:
		var h := str(t)
		var sc: float = evaluator.goal_priority(uid, start, h)
		if sc <= -1e20:
			continue
		var d := HexGrid.distance(start, h)
		if sc > best_score + 1e-9 or (absf(sc - best_score) <= 1e-9 and d < best_d):
			best_score = sc
			best_d = d
			best = h
	return best


## Run-Up 的移动落点目标：只在本步可达的目标格里挑，价值相近时尽量走远，
## 避免沿胜利路径一格一停。返回 "" = 沿用普通 `_best_goal` 结果。
func _runup_far_goal(uid: String, start: String, targets: Array, reach: Dictionary) -> String:
	var best := ""
	var best_score := -INF
	var best_d := -1
	for raw in targets:
		var h := str(raw)
		if h == start or not reach.has(h):
			continue
		if state.is_exit_hex(h) and not evaluator.unit_may_exit(uid):
			continue
		var w := maxf(0.01, evaluator.target_weight(h))
		# 用走法场里的 MP 花费而不是格距：优先把本步脚程走满，减少同一枚反复调度。
		var cost := float(reach.get(h, 0.0))
		var sc := w * (1.0 + cost)
		if sc > best_score + 1e-9 or (absf(sc - best_score) <= 1e-9 and cost > float(best_d)):
			best_score = sc
			best_d = int(cost * 100.0)
			best = h
	return best


func _step_move() -> bool:
	evaluator.ensure()
	var targets: Array = _move_targets()
	if _queue_phase != state.phase:
		_build_queue(targets)
	var scoped := not unit_scope.is_empty()
	var occupied := {}
	for id in state.unit_state:
		if state.unit_side(id) == side and state.is_alive(id):
			var pos := str(state.unit_state[id].get("hex", ""))
			if pos != "":
				occupied[pos] = int(occupied.get(pos, 0)) + 1
	while _queue_idx < _queue.size():
		var uid := str(_queue[_queue_idx])
		_queue_idx += 1
		if not state.is_alive(uid) or state.unit_side(uid) != side or state.is_exited(uid):
			continue
		if not is_in_scope(uid):
			continue
		var start := str(state.unit_state[uid].get("hex", ""))
		if start == "":
			continue
		# 先取走法场：没有可达格（已停下 / 0 脚程 / 规则禁动）就跳过，不再算目标权重
		# 与逐格评分。整堆连续调度时同一批堆员会被每一步重扫到，这些空转曾占单拍大半。
		var field := _walk_cached(uid)
		var reach: Dictionary = field.get("dist", {})
		if reach.is_empty():
			continue
		var disperse: bool = int(occupied.get(start, 0)) > 1 and state.stack_room_at(start, side, [uid]) == 0
		if uid in staff_reserved and not disperse:
			continue
		var may_exit: bool = evaluator.unit_may_exit(uid)
		var unit_targets: Array = evaluator.goal_hexes(uid)
		if unit_targets.is_empty():
			unit_targets = targets.filter(func(h):
				if not state.is_exit_hex(str(h)):
					return true
				return may_exit and str(state.exit_rule.get("side", "")) in ["", side])
		# 目标去重：本格、上一步的出发格、已有友军驻守的目标格都不再当目标——
		# 只要还有别的目标可选。否则同一枚会在等权的相邻目标格里原地横跳
		# （10.3 Run-Up 那道「反复调度一个单位」的死循环），或一进目标格就停住。
		if not unit_targets.is_empty():
			var prev := str(_prev_hex.get(uid, ""))
			var seen: Dictionary = _visited.get(uid, {})
			var fresh: Array = []
			for raw_t in unit_targets:
				var th := str(raw_t)
				if th == start or th == prev or seen.has(th):
					continue
				# occupied 是本步现数的友军占格；Run-Up 整堆连续调度时 _occ 会滞后，
				# 若用 _ally_at 会把刚被上一枚走掉的空格重复当目标，造成叠堆。
				if not state.is_exit_hex(th) and int(occupied.get(th, 0)) > 0:
					continue
				fresh.append(th)
			if not fresh.is_empty():
				unit_targets = fresh
		var goal := _best_goal(uid, start, unit_targets) if not unit_targets.is_empty() else ""
		if goal == "" and not disperse:
			continue
		var goal_d := HexGrid.distance(start, goal) if goal != "" else 0
		var unit: Dictionary = state.unit_state[uid]
		var leave_entry: bool = state.phase == GameState.Phase.MOVEMENT and goal_d > 1 \
			and int(unit.get("entry_turn", -1)) == state.turn and not unit.get("road_marched", false)
		# 断补单位允许往任意可达格挪回补给网（补给风险是老兵评分器的一等项）。
		var escape_oos: bool = bool(unit.get("oos", false)) and evaluator.supply_known() \
			and not evaluator.in_supply(start, uid)
		# 战役计划层预留：已达成目标的守备单位留在原地（超堆叠疏散/断补回网例外）。
		if not scoped and planner != null and planner.is_reserved(uid) and not disperse and not escape_oos:
			continue
		# 整桥/跨格桥判控制要求“跨过整座桥”：途径带 route 的
		# 未达成胜利路径时，踩在桥面上就向另一端穿过去，而不是停在桥中。
		if not disperse and not escape_oos and evaluator != null:
			var cross_goal := ""
			for p in evaluator.victory.get("paths", []):
				if not (p is Dictionary) or str(p.get("side", "")) != side \
						or bool(p.get("met", false)) or not (p.get("route") is Array):
					continue
				var route: Array = p.get("route", [])
				if route.size() < 2:
					continue
				var ridx := route.find(start)
				if ridx < 0:
					continue
				if state.profile != null and state.profile.has_method("ai_cross_goal"):
					cross_goal = str(state.profile.ai_cross_goal(state, uid, route))
				elif ridx == 0:
					cross_goal = str(route[route.size() - 1])
				elif ridx == route.size() - 1 or ridx > 0:
					cross_goal = str(route[0])
				break
			if cross_goal != "" and state.hexes.has(cross_goal):
				goal = cross_goal
				goal_d = HexGrid.distance(start, goal)
		# Run-Up 逐堆调度：胜利路径上的每一格都是目标，原来挑最近格会让同一枚
		# 一格一顿地爬完整张图（在线 PVE 每格一拍广播，观感就是北约 AI 卡死）。
		# Run-Up 内改挑“本步脚程内够得着的高权目标、同级取最远”，一次走到位。
		if _runup_module() != null and not unit_targets.is_empty():
			var far_goal := _runup_far_goal(uid, start, unit_targets, reach)
			if far_goal != "":
				# 目标已从可达目标里按价值+脚程挑好，直接走这一格：不再逐个可达格
				# 算 move_score/前瞻（整堆调度时这一圈能把主线程顶到秒级）。
				if _apply_move(uid, far_goal, reach, field):
					return true
				continue
		var start_pull: float = evaluator.target_pull_for(uid, start)
		var start_tw: float = evaluator.target_weight(start)
		var open_any: bool = disperse or escape_oos
		var cands: Array = []
		for hx in reach:
			var h := str(hx)
			if h == start or not state.hexes.has(h):
				continue
			var is_exit_hit: bool = state.is_exit_hex(h)
			# 出图格只给符合出图任务的本方单位；其余人当作不可落脚格。
			if is_exit_hit and not may_exit:
				continue
			# 不许原地折返（除非那一格正是当前目标）：目标表里有等权相邻格时，
			# 同一枚单位会在两格之间来回走一路，表现为「反复调度一个单位」的死循环。
			if not open_any and not is_exit_hit and h != goal \
					and str(_prev_hex.get(uid, "")) == h:
				continue
			var d := HexGrid.distance(h, goal) if goal != "" else 0
			if not is_exit_hit:
				if not open_any:
					if goal == "":
						continue
					if d > goal_d or (d == goal_d and not leave_entry):
						continue
			# 可经过满堆叠，不可停在满堆叠。格内有友军才需要查该格的特殊上限。
			var stack := int(occupied.get(h, 0))
			if stack > 0 and state.stack_room_at(h, side) <= 0:
				continue
			var cost := float(reach[hx])
			var sc: float = evaluator.move_score(uid, start, h, stack, leave_entry, start_pull, start_tw)
			if goal != "" and not disperse:
				sc += float(goal_d - d) * GOAL_STEP_WEIGHT
			if escape_oos and evaluator.in_supply(h, uid):
				sc += 3.0
			cands.append({"hx": h, "score": sc, "cost": cost})
		if cands.is_empty():
			continue
		cands.sort_custom(func(a, b):
			var sa := float(a["score"])
			var sb := float(b["score"])
			if absf(sa - sb) > 1e-9:
				return sa > sb
			if float(a["cost"]) != float(b["cost"]):
				return float(a["cost"]) < float(b["cost"])
			return str(a["hx"]) < str(b["hx"]))
		var pick := ""
		var pick_score := -INF
		var top_n := mini(cands.size(), ACE_LOOKAHEAD_TOP_K) if difficulty == "ace" else 1
		for i in top_n:
			var c: Dictionary = cands[i]
			var h := str(c["hx"])
			var sc := float(c["score"])
			if difficulty == "ace" and not _ace_budget_hit():
				# 2 拍前瞻：下一步走到这里后能打到的最优相邻目标。
				sc += evaluator.attack_potential_at(uid, h) * ACE_LOOKAHEAD_WEIGHT
				# 预备队：王牌不在本方控制的目标上随便抽走守备（留后手）。
				if start_tw > 0.0 and state.control_of(start) != state.other_side(side) \
						and evaluator.target_weight(h) <= 0.0:
					sc -= start_tw * ACE_RESERVE_BONUS
			if sc > pick_score:
				pick_score = sc
				pick = h
		if pick == "":
			continue
		# 不为了挪位而白走一步：留在原地更好就不动（超堆叠疏散/离开入场区/回补给除外）。
		if not disperse and not escape_oos and not leave_entry:
			var stay: float = evaluator.move_score(uid, start, start, int(occupied.get(start, 0)) - 1,
				false, start_pull, start_tw)
			if pick_score <= stay + 0.05:
				continue
		if _apply_move(uid, pick, reach, field):
			return true
		# 规则层拒绝时，记录该起落在本阶段不再重试同一候选会重复撞墙；
		# 直接把这一枚从队列跳过即可，下一次 step 会换下一枚。
	return false


# ------------------------------------------------------------------ 炮击 / 空袭
func _prepare_fire() -> void:
	var intent := {}
	var reserved := _combat_reserved()
	if planner != null:
		planner.ensure()
		reserved.append_array(planner.reserves.keys())
	_fire = Fire.prepare(state,side,intent,reserved,unit_scope)


func _build_plan() -> void:
	evaluator.ensure()
	_prepare_fire()
	_plan = []
	_plan_phase = state.phase
	for raw_hx in state.enemy_hex_set(side):
		var h := str(raw_hx)
		if not state.hexes.has(h) or not bool(state.hexes[h].get("on_map", true)):
			continue
		var foes: Array = state.visible_defenders(h, side)
		if foes.is_empty():
			continue
		var d := state.estimated_defense(h)
		var sc: float = d + evaluator.target_weight(h) * 3.0 \
			+ evaluator.stack_value(foes) * 0.4 \
			+ evaluator.blocker_score(h) * 2.5
		sc += Fire.bonus(_fire,h)
		_plan.append({"hx": h, "d": sc})
	_plan.sort_custom(func(a, b):
		if float(a["d"]) != float(b["d"]):
			return float(a["d"]) > float(b["d"])
		return str(a["hx"]) < str(b["hx"]))


## 炮击目标随每发后的 DG/消灭重排：先压乱未 DG 的拦路堆叠，再补刀。
func _step_barrage() -> bool:
	_plan_phase = -1
	return super._step_barrage()


func _air_hex_score(h: String) -> float:
	var foes: Array = state.visible_defenders(h, side)
	var ground: Array = []
	for raw in foes:
		var u := str(raw)
		if state.unit_class(u) in ["ship", "leader", "marker"]:
			continue
		ground.append(u)
	if ground.is_empty():
		return -INF
	evaluator.ensure()
	# 对己方胜利路径/关键目标构成直接威胁的敌军格优先压制：桥头/接近路守军。
	var near := 9999
	for path in evaluator.victory.get("paths", []):
		if not (path is Dictionary) or str(path.get("side", "")) != side:
			continue
		for ph in path.get("hexes", []):
			var p := str(ph)
			if not state.hexes.has(p):
				continue
			var d := HexGrid.distance(h, p)
			if d < near:
				near = d
	var sv := 0.0
	for raw in ground:
		var u := str(raw)
		var uv: float = float(evaluator.unit_value(u))
		if state.unit_class(u) == "engineer" and near > 1:
			uv *= 0.5
		sv += uv
	# 空中弹幕按格内可压制单位价值与数量取分，不用地形防御倍率，
	# 避免工兵/城市守军的地形加成压过真正的桥头战斗堆叠。
	var sc: float = sv + evaluator.target_weight(h) * 2.0
	# 紧邻己方胜利路径/桥头的敌军堆叠按自身价值加权：大堆叠直接威胁桥头；
	# 单个弱守军（如桥面上的单车）加分有限，不抢高价值堆叠的架次。
	if near <= 1:
		sc += minf(8.0, sv * 0.35)
	elif near <= 4:
		sc += float(5 - near) * 0.8
	# 已 DG/已损失步的堆叠是补刀目标，空中弹幕收尾价值更高。
	var dg_n := 0
	var red_n := 0
	for raw in ground:
		var u := str(raw)
		var st: Dictionary = state.unit_state.get(u, {})
		if bool(st.get("dg", false)):
			dg_n += 1
		if state.is_step_lost(u):
			red_n += 1
	sc += float(dg_n) * 0.4 + float(red_n) * 0.25
	# 卡住我方入场/补给通道的敌军先炸：断补前先压制或清掉拦路单位。
	sc += evaluator.blocker_score(h) * 2.0 + Fire.bonus(_fire,h)
	return sc


func _step_air() -> bool:
	if state.air_remaining(side) <= 0:
		return false
	_prepare_fire()
	var targets: Array = state.air_targets(side)
	if targets.is_empty():
		return false
	var scored: Array = []
	for t in targets:
		var h := str(t)
		var key := "air:" + h
		if _tried.has(key):
			continue
		scored.append({"hx": h, "score": _air_hex_score(h)})
	if scored.is_empty():
		return false
	scored.sort_custom(func(a, b):
		if float(a["score"]) != float(b["score"]):
			return float(a["score"]) > float(b["score"])
		return str(a["hx"]) < str(b["hx"]))
	var hx := str(scored[0]["hx"])
	_tried["air:" + hx] = true
	var d: Dictionary = state.resolve_air_strike(side, hx)
	if bool(d.get("ok", false)):
		counts["air"] += 1
		log_lines.append("空袭 %s" % hx)
		return true
	return false


func _air_target_hex() -> String:
	evaluator.ensure()
	_prepare_fire()
	var best := ""
	var best_score := -INF
	for hx in state.hexes:
		var h := str(hx)
		if state.enemy_units_at(h, side).is_empty():
			continue
		var sc := _air_hex_score(h)
		if sc > best_score:
			best_score = sc
			best = h
	return best


# ------------------------------------------------------------------ 增援落点
## 多格入口：用目标拉力 + 行军营（远离敌军且接公路）挑能容纳整组的入场格。
func _deploy_group(index: int) -> bool:
	var entries := state.reinforcement_entry_hexes(index)
	if entries.size() < 2:
		return false
	var ids: Array = state.due_reinforcements[index]["units"].map(func(u): return str(u["unitId"]))
	if ids.any(func(uid): return state.unit_state.has(uid) or not state.unit_defs.has(uid)):
		return false
	evaluator.ensure()
	var enemies: Array = state.enemy_hex_set(side).keys()
	if ids.is_empty():
		return false
	var sites := []
	var options := {}
	for hx in entries:
		var room := state.stack_room_at(hx,side)
		if not state.profile.in_play_area(hx) or room<=0:
			continue
		var legal := ids.filter(func(uid):return state.can_place_reinforcement(index,hx,uid).get("ok",false))
		if legal.is_empty():
			continue
		for uid in legal:
			options[uid] = int(options.get(uid,0))+1
		var sc: float = evaluator.target_pull(str(hx)) * 5.0 + evaluator.target_weight(str(hx)) * 2.0
		sc -= float(state.stack_count(hx, side)) * 1.5
		var radius := state.profile.road_march_enemy_distance()
		if radius > 0:
			var near_enemy := false
			for e in enemies:
				var ehx := str(e)
				if HexGrid.distance(hx, ehx) <= radius:
					near_enemy = true
					break
			if near_enemy:
				sc -= 2.0
			else:
				for nb in HexGrid.neighbors(hx):
					if state.road_kind(hx, nb) in ["Road", "Track"]:
						sc += 2.0
						break
		sites.append({"hex":hx,"score":sc,"room":room,"legal":legal})
	if sites.is_empty():
		return false
	sites.sort_custom(func(a,b):return a.score>b.score)
	# 能整组入场时保持编制。否则先放入口选择最少的单位，每批落子后重读余量。
	for site in sites:
		if site.room>=ids.size() and site.legal.size()==ids.size():
			return state.place_reinforcement_units(index,site.hex,ids).get("ok",false)
	var priority := options.keys()
	priority.sort_custom(func(a,b):return options[a]<options[b])
	for site in sites:
		if priority[0] not in site.legal:
			continue
		var group := priority.filter(func(u):return u in site.legal).slice(0,site.room)
		return state.place_reinforcement_units(index,site.hex,group).get("ok",false)
	return false


# ------------------------------------------------------------------ 战斗 / 突袭
func _combat_reserved() -> Array:
	return staff_reserved.duplicate()


func combat_choice() -> Dictionary:
	evaluator.ensure()
	var held := _combat_reserved()
	var options := []
	for hx in state.enemy_hex_set(side):
		var h := str(hx)
		if _tried.has("combat:" + h):
			continue
		var ids: Array = _scope_ids(state.attackers_for(h, side)).filter(func(u):return u not in held)
		if ids.is_empty():
			continue
		var p: Dictionary = state.forecast_combat(h, ids)
		if p.is_empty():
			continue
		var available := ids.duplicate()
		var rank := int(p.get("rank", -1))
		if rank < COMBAT_MIN_COL:
			continue
		var tw_c: float = evaluator.target_weight(h)
		var blk: float = evaluator.blocker_score(h)
		var is_blocker: bool = blk > 0.5
		# 非目标格的低 odds 进攻只会白送步数：1:1 列在低骰仍是 A2，
		# 目标格（桥头/胜利路径/拦路敌）才允许 1:1 强攻，其余至少 2:1。
		if tw_c <= 0.0 and not is_blocker and rank < 3:
			continue
		var ex: Dictionary = evaluator.combat_expected(h, ids)
		var sc := 0.0
		if ex.is_empty():
			sc = float(rank) + tw_c * COMBAT_OBJECTIVE_WEIGHT + blk * 0.9
		else:
			var ev := float(ex.get("ev", 0.0))
			if tw_c <= 0.0 and not is_blocker and ev <= 0.0:
				continue
			sc = ev + tw_c * COMBAT_OBJECTIVE_WEIGHT + blk * 0.9
			if difficulty == "ace":
				if ev <= 0.0:
					# 王牌不做负期望的进攻。
					continue
				sc += tw_c * ACE_OBJECTIVE_BONUS
		options.append({"h": h, "ids": ids, "score": sc, "ex": ex, "weight": tw_c,
			"modifier": p.get("roll_modifier", 0), "available":available})
	return CombatOrder.new().choose(state, side, evaluator, options, _choose_advance_units,
		_ace_budget_hit if difficulty == "ace" else Callable())


func _step_combat() -> bool:
	var choice := combat_choice()
	if choice.is_empty():
		return false
	var best := str(choice.h)
	var best_ids: Array = choice.ids
	_tried["combat:" + best] = true
	# 宣攻后按实际防御补兵，保留另一战预定的部队。
	var held := _combat_reserved()
	held.append_array(choice.get("follow_ids",[]))
	best_ids = _declared_force(best,best_ids,held)
	var d: Dictionary = state.roll_combat(best, best_ids) if defer_moves \
		else _resolve_ai_combat(best, best_ids)
	if bool(d.get("ok", false)):
		if defer_moves:
			pending_combat = d
		counts["combat"] += 1
		if choice.has("follow"):
			log_lines.append("战斗顺序 %s → %s，预计撤退折损变化 %+.2f 步，留给后战 %d 枚" % [
				best, choice.follow, choice.extra_steps, choice.reserved_attackers])
		log_lines.append("战斗 %s %s" % [best, str(d.get("result", ""))])
		return true
	return false


func _step_overrun() -> bool:
	evaluator.ensure()
	var held := _combat_reserved()
	var best_uid := ""
	var best_hex := ""
	var best_score := -INF
	for uid in state.unit_state:
		var u := str(uid)
		if state.unit_side(u) != side or not state.is_alive(u):
			continue
		if not is_in_scope(u) or u in held:
			continue
		var opts: Array = _overrun_options(u)
		for hx in opts:
			var h := str(hx)
			var key := "ov:%s:%s" % [u, h]
			if _tried.has(key):
				continue
			var force := state.overrun_attackers(u,h)
			if force.is_empty() or force.any(func(x):return not is_in_scope(x) or x in held):
				continue
			var p: Dictionary = state.forecast_combat(h, force, true)
			if p.is_empty():
				continue
			var rank := int(p.get("rank", -1))
			if rank < OVERRUN_MIN_COL:
				continue
			var ex: Dictionary = evaluator.combat_expected(h, force, true)
			var sc := 0.0
			if ex.is_empty():
				sc = float(rank)
			else:
				sc = float(ex.get("ev", 0.0))
				if difficulty == "ace" and sc <= 0.0:
					continue
			sc += evaluator.target_weight(h) * OVERRUN_OBJECTIVE_WEIGHT
			# 按当前可见压制状态重排，不能把火力计划当作命中结果。
			if state.visible_defenders(h,side).any(func(v):return state.is_dg(v)):
				sc += 1.0
			sc += evaluator.blocker_score(h) * 0.6
			if difficulty == "ace":
				sc += evaluator.target_weight(h) * ACE_OBJECTIVE_BONUS
			if sc > best_score:
				best_score = sc
				best_uid = u
				best_hex = h
	if best_uid == "":
		return false
	_tried["ov:%s:%s" % [best_uid, best_hex]] = true
	var d: Dictionary = state.resolve_overrun(best_uid, best_hex, defer_moves)
	if bool(d.get("ok", false)):
		if defer_moves:
			pending_combat = d
		counts["overrun"] += 1
		log_lines.append("突袭 %s" % best_hex)
		return true
	return false

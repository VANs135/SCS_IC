class_name SimpleAI
extends RefCounted

## A deliberately small PVE opponent. It only calls the same GameState methods
## the player's clicks reach — pick a gun and fire, walk one hex, attack, overrun,
## call an air strike — while dice, supply, DG/OOS, stacking and VP stay in the
## rules layer. Anything it cannot decide simply ends the phase.

const AiCampaignPlannerScript = preload("res://scripts/ai/ai_campaign_planner.gd")

var state: GameState
## 侧别由外壳 setup() 传入，这里不预置任何作品 id。
var side := ""
var rng := RandomNumberGenerator.new()
## 战役计划层：三档 AI 共用（新兵也按计划目标/预留守备行动）。
var planner = null

## What the half-turn actually did, for the one-line report.
var counts := {"barrage": 0, "air": 0, "reinforcement": 0, "combat": 0, "overrun": 0, "move": 0}
var log_lines: Array[String] = []

var _plan: Array = []
var _plan_phase := -1
var _queue: Array = []
var _queue_idx := 0
var _queue_phase := -1
var _tried := {}
var _land_key := ""
var _land_tried: Dictionary = {}
## 1.6e：已声明的目标要先把本格声明炮兵打完，不能因中途重排目标把已声明炮兵留空。
var _barrage_lock := ""

## 有棋盘时由外壳播算子移动动画：AI 只交出这一步的起落，执行完再继续。
var defer_moves := false
var _runup_fast := false
var last_move_uid := ""
## Run-Up 整堆调度每拍最多走几枚、且每拍最多占用主线程多少毫秒。
## 一拍里连算多枚时单拍会叠到 0.4–0.6 s（单枚 `_step_move` 就要 60–190 ms）；
## 首枚无论如何都走，之后超出预算就把剩下的堆员留给下一拍。
const RUNUP_MOVE_UNITS_PER_BEAT := 4
const RUNUP_BEAT_BUDGET_MS := 24
var pending_move: Dictionary = {}
var pending_combat: Dictionary = {}
## 编制级 AI：非空时只操作这些单位；空字典 = 原有的整方 AI。
var unit_scope: Dictionary = {}


func set_unit_scope(ids: Array) -> void:
	unit_scope.clear()
	for raw in ids:
		var uid := str(raw)
		if uid != "":
			unit_scope[uid] = true


func is_in_scope(uid: String) -> bool:
	return unit_scope.is_empty() or unit_scope.has(str(uid))


func _scope_ids(ids: Array) -> Array:
	if unit_scope.is_empty():
		return ids.duplicate()
	var out: Array = []
	for raw in ids:
		var uid := str(raw)
		if unit_scope.has(uid):
			out.append(uid)
	return out


## 外部（玩家/另一支编制 AI）改变了盘面：保留防重复的尝试记录，只丢弃
## 旧的移动队列与评分缓存，让下一步按新局面重排。
func refresh_plan() -> void:
	_plan.clear()
	_plan_phase = -1
	_queue.clear()
	_queue_idx = 0
	_queue_phase = -1
	if planner != null:
		planner.invalidate()


func setup(p_state: GameState, p_side: String) -> void:
	state = p_state
	side = p_side
	rng.seed = 19410726
	planner = AiCampaignPlannerScript.new()
	planner.setup(state, side, _planning_level())


func _planning_level() -> String:
	return "recruit"


## 多候选减损：先避免整支近卫被消灭，再按已减损、低防御、低攻击、低移动排序。
## 同值按候选原序，保证可重复。这里只决定“哪一枚吃这一步”，不碰规则结算。
func choose_step_loss(candidates: Array) -> String:
	var best := ""
	if planner != null:
		planner.ensure()
	var best_red := 0
	var best_def := 0
	var best_atk := 0
	var best_move := 0
	for i in candidates.size():
		var uid := str(candidates[i])
		if not state.is_alive(uid):
			continue
		var red := 1 if state.is_step_lost(uid) else 0
		var def := state.printed_defense(uid)
		var atk := state.printed_attack(uid)
		var mov := state.printed_movement(uid)
		var better: bool = best == "" or red > best_red \
			or (red == best_red and def < best_def) \
			or (red == best_red and def == best_def and atk < best_atk) \
			or (red == best_red and def == best_def and atk == best_atk and mov < best_move)
		if better:
			best = uid
			best_red = red
			best_def = def
			best_atk = atk
			best_move = mov
	return best


func begin_half_turn() -> void:
	counts = {"barrage": 0, "air": 0, "reinforcement": 0, "combat": 0, "overrun": 0, "move": 0}
	log_lines.clear()
	_plan.clear()
	_plan_phase = -1
	_queue.clear()
	_queue_idx = 0
	_queue_phase = -1
	_tried.clear()
	_barrage_lock = ""
	pending_move = {}
	pending_combat = {}


## One atomic decision. "acted" means the caller should refresh and call again;
## false means this phase has nothing left, so the caller ends it.
func step() -> Dictionary:
	if state == null or state.game_over:
		return {"acted": false}
	# 7.3b：空战指派挂在先手方的半回合里，但后手方（AI）也必须自己封存名册。
	# 此时 active_side 仍是先手方，所以这一段单独放行「我方还没确认的指派」。
	if state.active_side != side:
		if not _acting_as_air_responder():
			return {"acted": false}
		return _step_air_war()
	# 2.3b：本方准备阶段到货的特殊资产先定去向 —— AI 没有二选一窗口，
	# 按默认「入盒」（规则两种去向都合法，进盒保留当回合登陆能力）。
	if _step_special_pending():
		return {"acted": true}
	# 1.4：双方的空降/登陆算子去向没定完之前，空军指派这一段先不开席 ——
	# 交回玩家去窗里定（end_phase 会被 2.3b 闸门拦住并给出提示）。
	if state.phase == GameState.Phase.AIR_WAR and not _air_reinforcements_done():
		return {"acted": false}
	var scoped := not unit_scope.is_empty()
	if not defer_moves and not scoped:
		var bridge := state.bridge_pending()
		if not bridge.is_empty():
			var result := state.resolve_bridge_decision(str(bridge["id"]), true)
			return {"acted": bool(result.get("ok", false))}
	var ph := state.phase
	# 没有独立增援阶段的作品，增援窗在移动阶段开头打开（1.0）；此时也要先落增援，
	# 否则 AI 会直接结束移动阶段，由 end_phase() 兜底放入，增援当回合再也动不了。
	if ph == GameState.Phase.REINFORCEMENT or state.reinforcement_hold_pending:
		if scoped:
			return {"acted": false}
		var reinf := _step_reinforcement()
		if not reinf.is_empty():
			return reinf
	if ph == GameState.Phase.PRE_BARRAGE or ph == GameState.Phase.BARRAGE:
		if not scoped:
			if _step_air():
				return {"acted": true}
		if _step_barrage():
			return {"acted": true}
		return {"acted": false}
	if ph == GameState.Phase.AIR_WAR:
		if scoped:
			return {"acted": false}
		return _step_air_war()
	if ph == GameState.Phase.GROUND_STRIKES:
		if scoped:
			return {"acted": false}
		return _step_ground_strike()
	if ph == GameState.Phase.SPECIAL_MUNITIONS:
		if scoped:
			return {"acted": false}
		return _step_special_munitions()
	if ph == GameState.Phase.LANDINGS:
		if scoped:
			return {"acted": false}
		return _step_landings()
	if ph == GameState.Phase.MOVEMENT and _runup_module() != null:
		# 6.0e：Run-Up 只能逐堆移动并掷续掷骰，不能按整方自由走。
		return _step_runup()
	if ph == GameState.Phase.ROAD_MARCH:
		# 只走道路行军的合法范围，普通移动阶段另排一次队。
		return {"acted": _step_move()}
	if ph == GameState.Phase.MOVEMENT or ph == GameState.Phase.EXPLOITATION:
		return {"acted": _step_overrun() or _step_move()}
	if ph == GameState.Phase.COMBAT:
		if _step_combat():
			return {"acted": true}
		return {"acted": false}
	return {"acted": false}


## 2.3b：把本方还没定去向的特殊资产批次按「入盒」落掉（AI 无窗口，规则允许两种去向）。
func _step_special_pending() -> bool:
	if state.profile == null or not state.profile.has_method("special_pending_for"):
		return false
	var units: Array = state.profile.special_pending_units(side)
	if units.is_empty():
		return false
	var uids: Array = []
	for u in units:
		uids.append(str((u as Dictionary).get("unitId", "")))
	var r: Dictionary = state.profile.resolve_special_pending(state, side, uids, "box")
	return bool(r.get("ok", false))


## 1.4：双方（含玩家）的 2.3b 到货去向都定完了吗 —— 空军指派窗要等这个。
func _air_reinforcements_done() -> bool:
	if state.profile == null or not state.profile.has_method("special_pending_for"):
		return true
	var sides: Array = state.profile.side_ids() if state.profile.has_method("side_ids") else []
	for sd in sides:
		if not (state.profile.special_pending_for(str(sd)) as Array).is_empty():
			return false
	return true


## 7.3b：我是空战的后手方，且我方名册还没封存 —— 全流程里唯一允许 AI 在
## 对方半回合内出手的动作就是这一件事（指派 + 确认），做完立刻停手。
func _acting_as_air_responder() -> bool:
	if state == null or state.phase != GameState.Phase.AIR_WAR:
		return false
	var mod = _ai_air_module()
	if mod == null or str(mod.stage) != "assign":
		return false
	return not bool(mod.assigned.get(side, false))


func report() -> String:
	var parts: Array[String] = []
	for key in ["barrage", "air", "landing", "reinforcement", "combat", "overrun", "move"]:
		if int(counts.get(key, 0)) > 0:
			parts.append("%s %d" % [_label(key), int(counts[key])])
	return " · ".join(parts)


func _label(key: String) -> String:
	match key:
		"barrage": return "炮击"
		"air": return "空袭"
		"landing": return "登陆"
		"reinforcement": return "增援"
		"combat": return "战斗"
		"overrun": return "突袭"
		"move": return "移动"
	return key


# ------------------------------------------------------------------ 盒式空战 / 地面打击 (7.3 / 7.4)
## 作品层登记了 `air_war_module()` 才走这些分支（L1 不写作品名）。
func _ai_air_module():
	if state == null or state.profile == null:
		return null
	if not state.profile.has_method("air_war_active") or not bool(state.profile.air_war_active()):
		return null
	if not state.profile.has_method("air_war_module"):
		return null
	return state.profile.air_war_module()


# ------------------------------------------------------------------ 登陆 (7.6)
## 作品层登记了 `landing_module()` 才走这个分支（L1 不写作品名）。
func _ai_landing_module():
	if state == null or state.profile == null:
		return null
	if state.phase != GameState.Phase.LANDINGS:
		return null
	if not state.profile.has_method("landing_module"):
		return null
	return state.profile.landing_module()


## 作品层登记了 `runup_module()` 且当前处在 Run-Up 才走这个分支（L1 不写作品名）。
func _runup_module():
	if state == null or state.profile == null:
		return null
	if not state.profile.has_method("runup_module"):
		return null
	if str(state.profile.get("mode")) != "runup":
		return null
	return state.profile.runup_module()


## 6.0e / 6.2a / 6.0f：Run-Up 移动阶段 = 逐堆移动 + 每堆掷一次续掷骰。
## 先做整备（把减损堆翻满员，最值钱），再选一堆走一步；一堆走不动了就掷骰，
## 骰子结束阶段由 profile 记账；没有可动的堆就宣布结束。
func _step_runup() -> Dictionary:
	var mod = _runup_module()
	if mod == null or bool(mod.done):
		return {"acted": false}
	# 6.0f：这一堆还没掷续掷骰，先把骰子掷了再谈别的。
	if bool(mod.pending_roll):
		var rolled: Dictionary = state.profile.runup_finish_stack(state)
		return {"acted": bool(rolled.get("ok", false)), "runup_roll": true}
	var open_hx := str(mod.open_hex)
	if open_hx != "":
		# 6.0e：这一堆还能走就继续走；走不动了就掷续掷骰（6.0f）。
		if _runup_move_stack(mod, open_hx):
			counts["runup"] = int(counts.get("runup", 0)) + 1
			return {"acted": true}
		# 6.0f：玩家要先点「停下」（finish_move 记满 MP）才轮得到续掷骰；AI 同口径，
		# 走不动了这一堆先记满 MA，再掷（否则规则层按「还在移动」拒绝）。
		var stop_ids: Array = _runup_stack_ids(mod, open_hx)
		if not stop_ids.is_empty() and state.has_method("finish_move"):
			state.finish_move(stop_ids)
		var done_roll: Dictionary = state.profile.runup_finish_stack(state)
		return {"acted": bool(done_roll.get("ok", false)), "runup_roll": true}
	var asm := _runup_assembly_hex(mod)
	if asm != "":
		var a: Dictionary = state.profile.runup_assemble(state, asm)
		if bool(a.get("ok", false)):
			counts["runup"] = int(counts.get("runup", 0)) + 1
			log_lines.append("整备 %s：%d 个减损单位翻回满员" % [asm, (a.get("flipped", []) as Array).size()])
			return {"acted": true, "runup_assembly": asm}
	for hx in _runup_candidate_stacks():
		if _runup_move_stack(mod, str(hx)):
			counts["runup"] = int(counts.get("runup", 0)) + 1
			return {"acted": true}
	# 没有任何能动的堆（都动完 / 都走不动）：宣布结束本阶段。
	state.profile.runup_declare_done(state)
	return {"acted": false}


## 只在这一堆的成员范围内走一步；返回是否真的动了。
## 联机 PVE 一次 step 只提交一拍：这里在本堆脚程内连续走完本堆所有还能走的单位，
## 避免每走一小步就快照/广播一次，把整方 Run-Up 拖成几十秒的假卡死。
func _runup_move_stack(mod, hx: String) -> bool:
	var ids := _runup_stack_ids(mod, hx)
	if ids.is_empty():
		return false
	# 已经在本次/本阶段停下（MP 记满）或被规则禁动的堆员不进候选：`_rb` 判定与
	# `move_unit` 的入口检查同口径，有缓存。不过滤的话每一步重扫队列都会先撞上
	# 一串走不动的堆员，逐个算目标权重（单拍 0.4–0.5 s 的卡顿来源）。
	var pending: Array = []
	for raw in ids:
		if _rb(str(raw)) == "":
			pending.append(raw)
	if pending.is_empty():
		return false
	var keep: Dictionary = unit_scope.duplicate()
	var saved_defer := defer_moves
	defer_moves = false
	_runup_fast = true
	var t_beat := Time.get_ticks_msec()
	var moved_any := false
	# 每一枚本堆单位只走一次（走到本步选定的最远可达目标）；同堆单位全部动过后
	# 由 6.0f 停下并进入续掷骰。每拍最多 RUNUP_MOVE_UNITS_PER_BEAT 枚、且超过
	# RUNUP_BEAT_BUDGET_MS 就收手，避免单拍把盘面顶住；已走的先记为停下，不重复算。
	var limit := mini(pending.size(), RUNUP_MOVE_UNITS_PER_BEAT)
	var moved_n := 0
	var capped := false
	for i in limit:
		set_unit_scope(pending)
		_queue_phase = -1
		last_move_uid = ""
		if not _step_move():
			break
		moved_any = true
		moved_n += 1
		if last_move_uid == "":
			break
		pending.erase(last_move_uid)
		if state.has_method("finish_move"):
			state.finish_move([last_move_uid])
		if pending.is_empty():
			break
		if Time.get_ticks_msec() - t_beat >= RUNUP_BEAT_BUDGET_MS:
			capped = true
			break
	if not capped and not pending.is_empty() and moved_n >= limit:
		capped = true
	_runup_fast = false
	defer_moves = saved_defer
	set_unit_scope(keep.keys())
	_queue_phase = -1
	if moved_any and not capped and state.has_method("finish_move"):
		state.finish_move(ids)
	return moved_any


## 一个 Run-Up 堆的成员：已经开过堆的单位按原格归堆（6.0g），其余的按现格。
## Run-Up 的「这枚能不能动」判定缓存。`movement_block_reason` 单次约 2 ms，
## 1989 剧本 158 枚逐枚扫一遍就是 0.3 s，而 Run-Up 每走一堆都要重建候选，
## 一个半回合几十步全花在这上面。指纹含脚程/所在格/状态/回合/阶段/天气，
## 自己走一步只让这一枚失配，其余仍是命中。
var _rb_cache: Dictionary = {}


func _rb(uid: String) -> String:
	var st: Dictionary = state.unit_state.get(uid, {})
	var key := "%s|%.2f|%s|%d|%d|%s|%s|%s|%s" % [uid,
		float(st.get("mp_spent", 0.0)), str(st.get("hex", "")), int(state.turn), int(state.phase),
		str(st.get("dg", false)), str(st.get("oos", false)), str(st.get("step_loss", false)),
		str(state.weather)]
	if _rb_cache.has(key):
		return str(_rb_cache[key])
	if _rb_cache.size() > 4000:
		_rb_cache.clear()
	var r := str(state.movement_block_reason(uid))
	_rb_cache[key] = r
	return r


func _runup_stack_ids(mod, hx: String) -> Array:
	var out: Array = []
	if state == null or hx == "":
		return out
	for raw in state.unit_state:
		var uid := str(raw)
		if state.unit_side(uid) != side or not state.is_alive(uid):
			continue
		if str(mod.stack_of(state, uid)) == hx:
			out.append(uid)
	return out


## 6.2a：一个还能动、且有减损单位的本方格（离目标最近的先整备）。
func _runup_assembly_hex(mod) -> String:
	var targets := _move_targets()
	var hexes: Array = []
	for raw in state.unit_state:
		var uid := str(raw)
		if state.unit_side(uid) != side or not state.is_alive(uid) or not state.is_step_lost(uid):
			continue
		var hx := str(state.unit_state[uid].get("hex", ""))
		if hx == "" or hexes.has(hx):
			continue
		if _rb(uid) != "":
			continue
		if str(mod.open_hex) != "" and str(mod.open_hex) != hx:
			continue
		hexes.append(hx)
	if hexes.is_empty():
		return ""
	hexes.sort_custom(func(a, b):
		return float(HexGrid.distance(str(a), _nearest(str(a), targets))) \
			< float(HexGrid.distance(str(b), _nearest(str(b), targets))))
	return str(hexes[0])


## 候选堆：能动的本方格，按离目标距离升序（同距取堆更大），逐堆尝试。
func _runup_candidate_stacks() -> Array:
	var targets := _move_targets()
	var scored: Array = []
	var done := {}
	for raw in state.unit_state:
		var uid := str(raw)
		if state.unit_side(uid) != side or not state.is_alive(uid):
			continue
		var hx := str(state.unit_state[uid].get("hex", ""))
		if hx == "" or done.has(hx):
			continue
		if _rb(uid) != "":
			continue
		done[hx] = true
		var d := 0.0
		if not targets.is_empty():
			var goal := _nearest(hx, targets)
			d = float(HexGrid.distance(hx, goal)) if goal != "" else 0.0
		scored.append({"hex": hx, "d": d, "n": state.hex_units(hx).size()})
	if scored.is_empty():
		return []
	scored.sort_custom(func(a, b):
		if a["d"] != b["d"]:
			return float(a["d"]) < float(b["d"])
		if a["n"] != b["n"]:
			return int(a["n"]) > int(b["n"])
		return str(a["hex"]) < str(b["hex"]))
	var out: Array = []
	for row in scored:
		out.append(str(row["hex"]))
	return out


## 7.6：简单 AI 每次落地一个盒内单位（先两栖——不受天气/空优限制，再空降），
## 落点取「离最近友军最近」的合法格；没得落就结束阶段（登陆是可选的）。
func _step_landings() -> Dictionary:
	var mod = _ai_landing_module()
	if mod == null:
		return {"acted": false}
	var key := "%d|%s|%s" % [int(state.turn), side, state.phase_key()]
	if key != _land_key:
		_land_key = key
		_land_tried = {}
	for e in mod.pool_for(side):
		var iid := str(e.get("iid", ""))
		if _land_tried.has(iid):
			continue
		var kinds: Array = []
		if bool(e.get("amp", false)):
			kinds.append("amp")
		if bool(e.get("air", false)):
			kinds.append("air")
		for kind in kinds:
			var hexes: Array = state.profile.landing_eligible(state, side, iid, kind)
			if hexes.is_empty():
				continue
			var hx := _pick_landing_hex(hexes)
			var r: Dictionary = state.profile.landing_do(state, side, iid, hx, kind)
			if bool(r.get("ok", false)):
				counts["landing"] = int(counts.get("landing", 0)) + 1
				log_lines.append("登陆 %s → %s（%s）" % [state.unit_name(iid), hx,
					"空降" if kind == "air" else "两栖"])
				return {"acted": true}
		_land_tried[iid] = true
	return {"acted": false}


## 落点：离最近友军最近的那格（聚集兵力），并列取先出现的。
func _pick_landing_hex(hexes: Array) -> String:
	var best := str(hexes[0])
	var best_d := 999
	for hx in hexes:
		var k := str(hx)
		var d := 999
		for uid in state.unit_state:
			var us: Dictionary = state.unit_state[str(uid)]
			if bool(us.get("eliminated", false)):
				continue
			var ux := str(us.get("hex", ""))
			if ux == "" or ux == k:
				continue
			var dd := HexGrid.distance(ux, k)
			if dd < d:
				d = dd
		if d < best_d:
			best_d = d
			best = k
	return best


# ------------------------------------------------------------------ 特种弹药 (7.5)
## 作品层登记了 `special_module()` 才走这个分支（L1 不写作品名）。
func _ai_special_module():
	if state == null or state.profile == null:
		return null
	if state.phase != GameState.Phase.SPECIAL_MUNITIONS:
		return null
	if not state.profile.has_method("special_module"):
		return null
	return state.profile.special_module()


## 7.5：简单 AI 不主动宣布释放核/化武（释放即白送对方 8.2 崩溃理由），
## 轮到自己时段就收尾；对方时段返回 waiting，让玩家在窗口里自己操作。
func _step_special_munitions() -> Dictionary:
	var mod = _ai_special_module()
	if mod == null:
		return {"acted": false}
	if str(mod.stage) != "active":
		return {"acted": false}
	if str(mod.cur_side()) != side:
		return {"waiting": true}
	var r: Dictionary = state.profile.special_finish_side(state, side)
	return {"acted": bool(r.get("ok", false))}


## 7.3b：把本方 Available 盒里所有能派的机全部落盒，然后确认本侧名册。
## 先手方与后手方共用这一份口径（单机 PVE 的补指派、联机裁判代打都走这里），
## 免得两条路径给出不同的盒内分布。返回落盒的架数。
func assign_air_side() -> int:
	var mod = _ai_air_module()
	if mod == null or str(mod.stage) != "assign":
		return 0
	if bool(mod.assigned.get(side, false)):
		return 0
	var placed := 0
	for raw in mod.units_in(side, "available"):
		var iid := str(raw)
		for box in ["superiority", "strike"]:
			if not bool(mod.can_assign(state, iid, box)):
				continue
			var ar: Dictionary = state.profile.air_assign(state, iid, box)
			if bool(ar.get("ok", false)):
				placed += 1
			break
	state.profile.air_confirm(side)
	return placed


## 7.3 空战：一次一步 —— 我方指派并确认 → 等对方确认 → 掷空优 → 潜在损失检定 → 损失结算。
## 对方（玩家）在空战窗里自己指派/确认；没确认前返回 waiting，让外壳逐帧等而不空转。
func _step_air_war() -> Dictionary:
	var mod = _ai_air_module()
	if mod == null:
		return {"acted": false}
	var stage := str(mod.stage)
	if stage == "assign":
		if not bool(mod.assigned.get(side, false)):
			var placed := assign_air_side()
			if bool(mod.assigned.get(side, false)):
				counts["air"] = int(counts.get("air", 0)) + placed
				log_lines.append("空战：指派 %d 架并确认" % placed)
			return {"acted": true}
		if not bool(mod.assigned.get(state.other_side(side), false)):
			return {"waiting": true}
		stage = str(mod.stage)
	if stage == "superiority":
		var r: Dictionary = state.profile.air_resolve_superiority(state)
		if bool(r.get("ok", false)):
			log_lines.append("空战：空优 %s" % str(r.get("detail", {}).get("level", "")))
			return {"acted": true}
		return {"acted": false}
	if stage == "losses":
		var checks: Array = state.profile.air_potential_loss_check(state)
		log_lines.append("空战：潜在损失检定 %d 架" % checks.size())
		return {"acted": true}
	if stage == "resolve":
		var out: Array = state.profile.air_resolve_losses(state)
		log_lines.append("空战：损失结算 %d 架" % out.size())
		return {"acted": true}
	return {"acted": false}


## 7.4 地面打击：Strike 盒的机起飞 → 每步挑敌格（本格敌单位多、空袭成功值低的优先）→
## 无可续格由规则层自动收尾；x2 待确认时按潜在损失值决定打不打第二击（≤7 才试）。
func _step_ground_strike() -> Dictionary:
	var mod = _ai_air_module()
	if mod == null:
		return {"acted": false}
	if bool(mod.strike_active()):
		var st: Dictionary = mod.strike
		if bool(st.get("await_second", false)):
			var pl := 99
			if state.profile.has_method("air_potential_loss_value"):
				pl = int(state.profile.air_potential_loss_value(side))
			if pl <= 7:
				var sr: Dictionary = state.profile.air_strike_second(state)
				log_lines.append("空战：x2 第二击检定%s" % ("通过" if bool(sr.get("passed", false)) else "失败"))
				return {"acted": true}
			state.profile.air_strike_finish(state)
			return {"acted": true}
		var hx := _ai_air_strike_pick(mod)
		if hx == "":
			state.profile.air_strike_finish(state)
			return {"acted": true}
		var hr: Dictionary = state.profile.air_strike_hex(state, hx)
		if bool(hr.get("ok", false)):
			counts["air"] = int(counts.get("air", 0)) + int(hr.get("hits", 0))
			log_lines.append("空战：空袭 %s 命中 %d" % [hx, int(hr.get("hits", 0))])
			return {"acted": true}
		return {"acted": false}
	for raw in mod.striker_ids(side):
		var iid := str(raw)
		if not _ai_strike_ready(mod, iid):
			continue
		var rs: Dictionary = state.profile.air_strike_start(state, iid)
		if bool(rs.get("ok", false)):
			log_lines.append("空战：%s 出击" % iid)
			return {"acted": true}
	return {"acted": false}


func _ai_strike_ready(mod, iid: String) -> bool:
	var face := str(mod.unit_face(iid))
	if str(mod.face_role(state, iid, face)) != "strike":
		return false
	if str(mod.weather) == "Soup" and not bool(mod.face_all_weather(state, iid, face)):
		return false
	return true


func _ai_air_strike_pick(mod) -> String:
	var best := ""
	var best_score := -1.0
	var has_val: bool = state.profile.has_method("air_strike_value")
	for raw in mod.strike_targets(state):
		var hx := str(raw)
		var need: int = int(state.profile.air_strike_value(state, hx)) if has_val else 4
		if need <= 0:
			continue
		var n := state.enemy_units_at(hx, side).size()
		var score := float(n) * 10.0 - float(need) * 0.1
		if score > best_score:
			best_score = score
			best = hx
	return best


# ------------------------------------------------------------------ reinforcement
## 多格入口先挑能容纳本组、接近前线的格。单格和需要拆分的批次仍由规则层分配。
func _deploy_group(index: int) -> bool:
	var entries := state.reinforcement_entry_hexes(index)
	if entries.size() < 2:
		return false
	var ids: Array = state.due_reinforcements[index]["units"].map(func(u): return str(u["unitId"]))
	if ids.any(func(uid): return state.unit_state.has(uid) or not state.unit_defs.has(uid)):
		return false
	var targets := _move_targets()
	var enemies := state.enemy_hex_set(side)
	var best := ""
	var best_score := INF
	for hx in entries:
		if not state.profile.in_play_area(hx) or state.stack_room_at(hx, side) < ids.size():
			continue
		if not ids.all(func(uid): return state.can_place_reinforcement(index, hx, uid).get("ok", false)):
			continue
		var d := HexGrid.distance(hx, _nearest(hx, targets)) if not targets.is_empty() else 0
		var score := d + state.stack_count(hx, side)
		# 距敌过近会失去道路行军资格。优先能从公路直接开出的入口。
		var radius := state.profile.road_march_enemy_distance()
		if radius > 0:
			if not enemies.is_empty() and d <= radius:
				score += radius + 1
			else:
				for nb in HexGrid.neighbors(hx):
					if state.road_kind(hx, nb) in ["Road", "Track"]:
						score -= 2
						break
		if score < best_score:
			best = hx
			best_score = score
	return best != "" and bool(state.place_reinforcement_units(index, best, ids).get("ok", false))


func _step_reinforcement() -> Dictionary:
	if not unit_scope.is_empty():
		return {}
	if not state.reinforcement_hold_pending:
		return {}
	var choices: Array = state.reinforcement_choices_for(side)
	if not choices.is_empty():
		var idx := int(choices[0].get("index", -1))
		var before := state.reinforcement_seq
		if idx >= 0 and (_deploy_group(idx) or state.resolve_reinforcement(idx, "enter")):
			if state.reinforcement_seq != before:
				_reinf_note(int(state.last_reinforcement.get("count", 1)))
				if _reinforcement_all_placed():
					state.finish_reinforcement_decisions()
				return {"acted": true}
		# resolve_reinforcement 在无处落子时也可能返回 true，不能反复处理同一组。
	else:
		# 没有可平移方向（例如 5.12 只打 E 幅，邻区都在图外）时，仍然让 AI
		# 按战场态势挑入场格，而不是交给 core 按印刷顺序塞进第一格。
		var grps: Array = state.reinforcement_groups_for(side)
		for g in grps:
			var gi := int(g.get("index", -1))
			if gi < 0:
				continue
			var seq0 := state.reinforcement_seq
			if _deploy_group(gi):
				if state.reinforcement_seq != seq0:
					_reinf_note(int(state.last_reinforcement.get("count", 1)))
					# 最后一组落完就收窗；否则 PVE 会多停一步才进下一阶段。
					if _reinforcement_all_placed():
						state.finish_reinforcement_decisions()
					return {"acted": true}
	var seq := int(state.reinforcement_seq)
	var placed := int(state.finish_reinforcement_decisions())
	if state.reinforcement_seq != seq or placed > 0:
		_reinf_note(placed)
		return {"acted": true}
	# 入场区被占满时 core 会把这批留到下回合；此时仍要放行阶段，
	# 否则 AI 会卡在增援窗里反复重试。
	return {"acted": true}


## 所有到场组都已摆完、只剩置灰贴图时，AI 不必等下一步再按确认。
func _reinforcement_all_placed() -> bool:
	for g in state.reinforcement_groups_for(side):
		if int(g.get("count", 0)) > 0:
			return false
	return true


func _reinf_note(n: int) -> void:
	counts["reinforcement"] += 1
	log_lines.append("增援 %d" % maxi(1, n))


func _step_air() -> bool:
	if state.air_remaining(side) <= 0:
		return false
	var targets: Array = state.air_targets(side)
	if targets.is_empty():
		return false
	targets.sort_custom(func(a, b):
		return state.estimated_defense(str(a)) > state.estimated_defense(str(b)))
	var hx := str(targets[0])
	var key := "air:" + hx
	if _tried.has(key):
		return false
	_tried[key] = true
	var d: Dictionary = state.resolve_air_strike(side, hx)
	if bool(d.get("ok", false)):
		counts["air"] += 1
		log_lines.append("空袭 %s" % hx)
		return true
	return false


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
	var sv := 0.0
	for raw in ground:
		var u := str(raw)
		var v := float(state.printed_attack(u)) + float(state.printed_defense(u)) * 0.9
		if state.unit_class(u) == "engineer":
			v *= 0.5
		sv += v
	return sv


func _air_target_hex() -> String:
	var best := ""
	var best_score := -INF
	for hx in state.hexes:
		var h := str(hx)
		var sc := _air_hex_score(h)
		if sc > best_score:
			best_score = sc
			best = h
	return best


## Targets worth shelling, strongest defence first; each step re-reads the legal
## gun list so per-turn, per-target and per-work caps come from the rules.
func _build_plan() -> void:
	_plan = []
	_plan_phase = state.phase
	for hx in state.hexes:
		var h := str(hx)
		if not bool(state.hexes[hx].get("on_map", true)):
			continue
		if state.enemy_units_at(h, side).is_empty():
			continue
		_plan.append({"hx": h, "d": state.estimated_defense(h)})
	_plan.sort_custom(func(a, b): return float(a["d"]) > float(b["d"]))


func _step_barrage() -> bool:
	_refresh_barrage_lock()
	if _plan_phase != state.phase:
		_build_plan()
	if _barrage_lock != "":
		for i in _plan.size():
			if str(_plan[i].get("hx", "")) == _barrage_lock:
				var locked: Dictionary = _plan[i]
				_plan.remove_at(i)
				_plan.push_front(locked)
				break
	var scoped := not unit_scope.is_empty()
	for item in _plan:
		var hx := str(item["hx"])
		if state.enemy_units_at(hx, side).is_empty():
			continue
		var guns: Array = _scope_ids(state.barrage_units_for_target(hx, side))
		if scoped:
			# 玩家已为这一格点名的炮兵不归编制 AI 调度，整格留给玩家。
			var declared_other: Array = state.barrage_declared(hx)
			if not declared_other.is_empty() \
					and declared_other.any(func(raw): return not is_in_scope(str(raw))):
				continue
		if not guns.is_empty():
			# 1.6e：一格的所有炮击要先全部交齐再结算，AI 也走同一道门。
			var can_fire := true
			if state.profile.barrage_declaration_required():
				var declared: Array = state.barrage_declared(hx)
				if not declared.has(str(guns[0])):
					var cap := int(state.profile.barrage_max_per_target())
					var take: Array = guns.slice(0, cap) if cap > 0 else guns.duplicate()
					state.declare_barrage(hx, take)
					if not state.barrage_declared(hx).has(str(guns[0])):
						can_fire = false
			if can_fire:
				var d: Dictionary = state.resolve_barrage(str(guns[0]), hx)
				if bool(d.get("ok", false)):
					_ai_finish_barrage_result(d)
					if state.profile.barrage_declaration_required():
						_barrage_lock = hx
					counts["barrage"] += 1
					log_lines.append("炮击 %s" % hx)
					return true
		if scoped:
			continue
		# 离图炮兵：盘上没炮时也要会用；能打该格的炮台按规则层列出的为准。
		var off_guns: Array = state.offmap_units_for_target(hx, side)
		if not off_guns.is_empty():
			var off_d: Dictionary = state.offmap_fire(str(off_guns[0]), hx)
			if bool(off_d.get("ok", false)):
				_ai_finish_barrage_result(off_d)
				counts["barrage"] += 1
				log_lines.append("离图炮击 %s" % hx)
				return true
	return false


func _refresh_barrage_lock() -> void:
	if _barrage_lock == "":
		return
	if not state.profile.barrage_declaration_required() \
			or state.enemy_units_at(_barrage_lock, side).is_empty():
		_barrage_lock = ""
		return
	var declared: Array = state.barrage_declared(_barrage_lock)
	var guns: Array = state.barrage_units_for_target(_barrage_lock, side)
	var pending := false
	for raw_uid in guns:
		if declared.has(str(raw_uid)):
			pending = true
			break
	if not pending:
		_barrage_lock = ""


## AI 无界面路径遇到同格多候选减损时立即按 choose_step_loss 选掉，
## 否则炮击/离图炮击会把 pending 留在盘面上，下一步什么也做不了。
func _ai_finish_barrage_result(d: Dictionary) -> void:
	var kill: Dictionary = d.get("kill", {}) if d.get("kill", {}) is Dictionary else {}
	var kc: Dictionary = kill.get("choice", {}) if kill.get("choice", {}) is Dictionary else {}
	if not kc.is_empty():
		_ai_finish_loss_pending(kc)
	var sc: Dictionary = d.get("step_choice", {}) if d.get("step_choice", {}) is Dictionary else {}
	if not sc.is_empty():
		_ai_finish_loss_pending(sc)


func _ai_finish_loss_pending(pending: Dictionary) -> void:
	var cands: Array = pending.get("candidates", [])
	if cands.is_empty():
		return
	var pick := choose_step_loss(cands)
	if pick == "":
		pick = str(cands[0])
	state.finish_step_loss(pending, pick)


# ------------------------------------------------------------------ movement
func _move_targets() -> Array:
	if planner != null:
		planner.ensure()
		var pg: Dictionary = planner.goal_weights()
		var ph: Dictionary = planner.hold_weights()
		if not pg.is_empty() or not ph.is_empty():
			var plan_targets: Array = []
			var keys: Array = pg.keys()
			keys.sort_custom(func(a, b):
				var wa := float(pg.get(a, 0.0))
				var wb := float(pg.get(b, 0.0))
				if wa != wb:
					return wa > wb
				return str(a) < str(b))
			for k in keys:
				if state.hexes.has(str(k)):
					plan_targets.append(str(k))
			for k in ph:
				if state.hexes.has(str(k)) and not plan_targets.has(str(k)):
					plan_targets.append(str(k))
			if not plan_targets.is_empty():
				return plan_targets
	var enemies := state.enemy_hex_set(side).keys()
	if not enemies.is_empty():
		return enemies
	# 暂无敌军在场时，向剧本中的控制目标集结。
	if state.profile.has_method("vp_map_hexes"):
		return state.profile.vp_map_hexes(state)
	var targets: Array = []
	var victory = state.scenario.get("victory", {})
	if victory is Dictionary:
		for loc in victory.get("locations", []):
			if loc is Dictionary and not loc.get("entryOnly", false):
				for hx in loc.get("hexes", []):
					if state.hexes.has(hx):
						targets.append(hx)
	return targets


func _nearest(from_hx: String, havens: Array, _uid := "") -> String:
	var best := ""
	var best_d := 999.0
	for hx in havens:
		var d := float(HexGrid.distance(from_hx, str(hx)))
		if d < best_d:
			best_d = d
			best = str(hx)
	return best


## 道路行军先让前车开走。普通移动优先疏散超限格，行动力低的先选附近落点。
func _build_queue(targets: Array) -> void:
	_queue = []
	_queue_idx = 0
	_queue_phase = state.phase
	if planner != null:
		planner.ensure()
	var scoped := not unit_scope.is_empty()
	var rows: Array = []
	for uid in state.unit_state:
		var u := str(uid)
		if state.unit_side(u) != side or not state.is_alive(u):
			continue
		if not is_in_scope(u):
			continue
		var hx := str(state.unit_state[uid].get("hex", ""))
		if hx == "":
			continue
		var d: float = HexGrid.distance(hx, _nearest(hx, targets)) if not targets.is_empty() else 0
		var crowded := state.phase != GameState.Phase.ROAD_MARCH and state.stack_room_at(hx, side, [u]) == 0
		# 预留单位守已达成目标；超堆叠疏散时解除。编制级 AI 不做全方预留，
		# 避免兄弟编制的任务/守备把本编制单位锁在原地。
		if not scoped and planner != null and planner.is_reserved(u) and not crowded:
			continue
		rows.append({"uid": u, "d": d, "crowded": crowded, "ma": state.effective_ma(u)})
	rows.sort_custom(func(a, b):
		if a.crowded != b.crowded:
			return a.crowded
		if a.crowded and a.ma != b.ma:
			return a.ma < b.ma
		return a.d < b.d)
	for r in rows:
		_queue.append(str(r["uid"]))


func _apply_move(uid: String, pick: String, reach: Dictionary, field: Dictionary) -> bool:
	if pick == "":
		return false
	if defer_moves:
		pending_move = {"uid": uid, "to": pick}
	else:
		var path: Array = []
		if _runup_fast:
			path = state.path_from(field, pick) if not field.is_empty() else state.move_path(uid, pick)
		if not state.move_unit(uid, pick, reach, field):
			return false
		last_move_uid = uid
		if _runup_fast and path.size() >= 2:
			state.fx_event.emit("move", {"uid": uid, "path": path,
				"group": [uid], "step": 0.045})
	counts["move"] += 1
	return true


func _step_move() -> bool:
	var targets := _move_targets()
	if _queue_phase != state.phase:
		_build_queue(targets)
	var scoped := not unit_scope.is_empty()
	# 同一步只扫描一次友军位置。每次动画落子后重新取值，不跨步缓存。
	var occupied := {}
	for id in state.unit_state:
		if state.unit_side(id) == side and state.is_alive(id):
			var pos: String = state.unit_state[id].hex
			occupied[pos] = int(occupied.get(pos, 0)) + 1
	while _queue_idx < _queue.size():
		var uid := str(_queue[_queue_idx])
		_queue_idx += 1
		if not state.is_alive(uid) or state.unit_side(uid) != side:
			continue
		if not is_in_scope(uid):
			continue
		var start := str(state.unit_state[uid].get("hex", ""))
		if start == "":
			continue
		var disperse := int(occupied.get(start, 0)) > 1 and state.stack_room_at(start, side, [uid]) == 0
		if not scoped and planner != null and planner.is_reserved(uid) and not disperse:
			continue
		var goal := _nearest(start, targets, uid)
		if goal == "" and not disperse:
			continue
		var goal_d := HexGrid.distance(start, goal) if goal != "" else 0
		var unit: Dictionary = state.unit_state[uid]
		var leave_entry: bool = state.phase == GameState.Phase.MOVEMENT and goal_d > 1 \
			and int(unit.get("entry_turn", -1)) == state.turn and not unit.get("road_marched", false)
		var field := state.walk_field(uid)
		var reach: Dictionary = field.get("dist", {})
		var pick := ""
		var pick_d := 9999
		var pick_stack := 0
		var pick_cost := INF
		for hx in reach:
			var h := str(hx)
			if h == start:
				continue
			# 虚拟出口也可能在另一方的搜索范围内，不能把它当作普通落脚格。
			if state.is_exit_hex(h) and str(state.exit_rule.get("side", "")) not in ["", side]:
				continue
			var d := HexGrid.distance(h, goal) if goal != "" else 0
			if d > pick_d or (not disperse and (d > goal_d or (d == goal_d and not leave_entry))):
				continue
			# 可经过满堆叠，不可停在满堆叠。格内有友军才需要查该格的特殊上限。
			var stack := int(occupied.get(h, 0))
			if stack > 0 and state.stack_room_at(h, side) <= 0:
				continue
			var cost := float(reach[hx])
			if d < pick_d or stack < pick_stack or (stack == pick_stack and cost < pick_cost):
				pick = h
				pick_d = d
				pick_stack = stack
				pick_cost = cost
		if _apply_move(uid, pick, reach, field):
			return true
	return false


## 调用时目标已经宣布，不能根据真实防御取消或改攻别处。
## 只向已投入方向增派能改善战斗列的本部兵力。
func _declared_force(h: String, chosen: Array, reserved: Array = []) -> Array:
	if state.enemy_units_at(h,side).size() < 2:
		return chosen
	var available := _scope_ids(state.attackers_for(h,side)).filter(func(u):return u not in reserved)
	if available.size() <= chosen.size():
		return chosen
	var before := state.preview_combat(h,chosen)
	var full := state.preview_combat(h,available)
	if full.is_empty() or before.is_empty() or int(full.get("rank", -1)) <= int(before.get("rank", -1)):
		return chosen
	for u in available.duplicate():
		if u in chosen:
			continue
		var rest := available.duplicate()
		rest.erase(u)
		var p := state.preview_combat(h,rest)
		if not p.is_empty() and int(p.get("rank", -1)) >= int(full.get("rank", -1)) and p.roll_modifier >= full.roll_modifier:
			available = rest
	return available


func _step_combat() -> bool:
	var best := ""
	var best_rank := 1
	var best_ids: Array = []
	for hx in state.enemy_hex_set(side):
		var h := str(hx)
		if _tried.has("combat:" + h):
			continue
		var ids: Array = _scope_ids(state.attackers_for(h, side))
		if ids.is_empty():
			continue
		var p: Dictionary = state.forecast_combat(h, ids)
		if p.is_empty():
			continue
		var rank := int(p.get("rank", -1))
		if rank < 2:
			continue
		if rank > best_rank:
			best = h
			best_rank = rank
			best_ids = ids
	if best == "":
		return false
	_tried["combat:" + best] = true
	best_ids = _declared_force(best,best_ids)
	var d: Dictionary = state.roll_combat(best, best_ids) if defer_moves \
		else _resolve_ai_combat(best, best_ids)
	if bool(d.get("ok", false)):
		if defer_moves:
			pending_combat = d
		counts["combat"] += 1
		log_lines.append("战斗 %s %s" % [best, str(d.get("result", ""))])
		return true
	return false


func _resolve_ai_combat(target_hx: String, attacker_ids: Array, is_overrun: bool = false) -> Dictionary:
	var d: Dictionary = state.roll_combat(target_hx, attacker_ids, is_overrun)
	if not bool(d.get("ok", false)):
		return d
	state.apply_combat(d, {"skip_advance": true})
	if state.retreat_path_pending.is_empty() and state.retreat_loss_pending.is_empty():
		state.finish_combat_advance(d, _choose_advance_units(target_hx, attacker_ids))
	return d


## 战后推进不把关键目标格上的最后一个守军抽空：桥对岸被占/空出后会被敌方
## 反向占格并悬置桥的归属。优先留一个守军，其他攻击单位照常推进。
func choose_advance_units(target_hx: String, attacker_ids: Array) -> Array:
	return _choose_advance_units(target_hx, attacker_ids)


func _choose_advance_units(target_hx: String, attacker_ids: Array) -> Array:
	var candidates: Array = []
	for raw in attacker_ids:
		var u := str(raw)
		if state.is_alive(u) and state.regular_combat_unit(u):
			candidates.append(u)
	if candidates.is_empty():
		return []
	var guard: Dictionary = {}
	var victory: Dictionary = {}
	if state.profile != null and state.profile.has_method("ai_victory"):
		victory = state.profile.ai_victory(state, side)
	for path in victory.get("paths", []):
		if not (path is Dictionary) or str(path.get("side", "")) != side:
			continue
		var hs: Array = path.get("hexes", [])
		# 4.0a 整格桥（两格）两端都要有守军，否则对岸被占会悬置归属。
		if hs.size() == 2:
			for hx in hs:
				guard[str(hx)] = true
		# 已达成的目标在未达成目标清空后转为守备目标，别把最后一个守军抽走。
		if bool(path.get("met", false)):
			for hx in hs:
				guard[str(hx)] = true
	if planner != null:
		planner.ensure()
		# 战役计划层：已达成且需守备的目标格不抽空最后守军；预留单位不推进。
		for hx in planner.hold_weights():
			if state.hexes.has(str(hx)):
				guard[str(hx)] = true
		for hx in planner.reserved_hexes():
			guard[str(hx)] = true
	if guard.is_empty():
		return candidates
	var by_origin: Dictionary = {}
	for u in candidates:
		var o := str(state.unit_state[u]["hex"])
		by_origin.get_or_add(o, []).append(u)
	var keep: Dictionary = {}
	var kept_origins: Dictionary = {}
	# 从守备格向非守备格进攻（如桥头出击桥外侧敌人）时整堆不推进：
	# 守桥堆叠一旦被抽薄，对方下一手就能反扑占桥并悬置整桥归属。
	if not guard.has(target_hx):
		for o in by_origin:
			if guard.has(str(o)):
				kept_origins[str(o)] = true
				for uid in by_origin[o]:
					keep[str(uid)] = true
	for o in by_origin:
		if kept_origins.has(str(o)):
			continue
		if not guard.has(str(o)):
			continue
		var here := 0
		for uid in state.hex_units(str(o)):
			if state.unit_side(uid) == side and state.is_alive(uid):
				here += 1
		if here <= (by_origin[o] as Array).size():
			var keep_uid := str((by_origin[o] as Array)[0])
			var best_def := -INF
			for raw in by_origin[o]:
				var dv := state.effective_defense(str(raw))
				if dv > best_def:
					best_def = dv
					keep_uid = str(raw)
			keep[keep_uid] = true
	var out: Array = []
	for u in candidates:
		if not keep.has(str(u)):
			out.append(str(u))
	return out


## Overrun only when the defender is clearly weaker: it is a manual decision the
## AI is allowed to skip.
func _overrun_options(uid: String) -> Array:
	var options := state.overrun_targets_for(uid)
	if options.is_empty() or planner == null or not unit_scope.is_empty():
		return options
	planner.ensure()
	if planner.is_reserved(uid):
		return []
	return options


func _step_overrun() -> bool:
	for uid in state.unit_state:
		var u := str(uid)
		if state.unit_side(u) != side or not state.is_alive(u):
			continue
		if not is_in_scope(u):
			continue
		for hx in _overrun_options(u):
			var h := str(hx)
			var key := "ov:%s:%s" % [u, h]
			if _tried.has(key):
				continue
			var force := state.overrun_attackers(u,h)
			if force.is_empty() or force.any(func(id):return not is_in_scope(id)):
				continue
			var p: Dictionary = state.forecast_combat(h, force, true)
			if p.is_empty() or int(p.get("rank", -1)) < 4:
				continue
			_tried[key] = true
			var d: Dictionary = state.resolve_overrun(u, h, defer_moves)
			if bool(d.get("ok", false)):
				if defer_moves:
					pending_combat = d
				counts["overrun"] += 1
				log_lines.append("突袭 %s" % h)
				return true
	return false

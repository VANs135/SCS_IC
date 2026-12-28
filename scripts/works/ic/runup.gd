extends RefCounted

## Iron Curtain (SCS #23) Run Up (6.0–6.3) state machine.
##
## 6.0e: during a Run Up Movement Phase units move stack by stack. A "stack" is the
## set of units residing in one hex at the moment the player starts moving it; once
## moving they may move together or split up, and only ONE continuation roll is made
## when the units that began in that stack are done (6.0f: roll 1 = phase over, else
## the player may move the same or any other friendly stack, or declare he is finished).
## 6.2a: flipping a stack's Reduced units to Full Strength counts as that stack's move
## and also requires the continuation roll.
## 6.0g: units may move several times in one Run Up turn — each new pick of a stack is
## a fresh move with full MA (the members get their movement back on a non-ending roll).
##
## Scenario shape (data, 4.3e): `scenario.runUp[side] = {"doubleMa": true,
## "continuationEndsOn": [1,2,3]}`. Absent side = normal Run Up (ends on a roll of 1).

## Continuation roll value that ends the Movement Phase when the data says nothing (6.0f).
const DEFAULT_ENDS_ON := [1]

var rules: IcRules = null
var params: Dictionary = {}
## Origin hex of the stack being moved right now; "" = no stack open.
var open_hex := ""
## A stack was moved / assembled and still owes its continuation roll (6.0f).
var pending_roll := false
## The player's Movement Phase is over (a roll ended it, or the player declared it).
var done := false
## {uid: true} — 6.0e "stack": the friendly units that sat in `open_hex` the moment
## the player opened it. Only these units may move until the stack's roll is made.
var stack_units: Dictionary = {}
## {uid: true} for units that already moved this phase (panel tally only, 6.0g).
var openings: Dictionary = {}
## Log of this turn's continuation rolls: [{turn, side, roll, ended}]
var rolls: Array = []
## Hexes assembled this phase (6.2a), informational.
var assembled: Array = []
## 6.0c：构成本年代格挡线的格边（剧本数据 `runUp.curtainEdges`，元素 "a|b" 或 {a,b}）。
## 导入按年代取印面线（3.1d-2）：早年代剧本 = "Line of Contact"（loc_1945），其余 = Iron Curtain；
## 两条线在印面重合的格边（库只能存一个 border_class）由导入按另一条线的墨量补回本表，
## 形如 `runUp.curtainOverlap` 另存一份便于核对。
## 为空 = 该剧本没带边界数据（旧存档），此时不拦越界。
var curtain: Dictionary = {}


func setup(state) -> void:
	params = {}
	open_hex = ""
	pending_roll = false
	done = false
	stack_units = {}
	openings = {}
	rolls = []
	assembled = []
	curtain = {}
	if state == null:
		return
	var raw = state.scenario.get("runUp", {})
	params = (raw as Dictionary).duplicate(true) if raw is Dictionary else {}
	_load_curtain()


func _edge_key(a: String, b: String) -> String:
	return a + "|" + b if a < b else b + "|" + a


func _load_curtain() -> void:
	curtain = {}
	var raw = params.get("curtainEdges", [])
	if not (raw is Array):
		return
	for e in raw:
		var a := ""
		var b := ""
		if e is Dictionary:
			a = str(e.get("a", ""))
			b = str(e.get("b", ""))
		else:
			var p := str(e).split("|")
			if p.size() == 2:
				a = str(p[0]).strip_edges()
				b = str(p[1]).strip_edges()
		if a == "" or b == "":
			continue
		curtain[_edge_key(a, b)] = true


## 6.0c：这条格边是不是本年代的格挡线（无数据时一律 false）。
func crosses_curtain(_state, from_hx: String, to_hx: String) -> bool:
	if curtain.is_empty():
		return false
	return curtain.has(_edge_key(from_hx, to_hx))


func has_curtain_data() -> bool:
	return not curtain.is_empty()


func begin_phase(_state) -> void:
	open_hex = ""
	pending_roll = false
	done = false
	stack_units = {}
	openings = {}
	assembled = []


# ---------------------------------------------------------------- data queries
func double_ma(side: String) -> bool:
	var p = params.get(side, {})
	return p is Dictionary and bool(p.get("doubleMa", false))


func ends_on(side: String) -> Array:
	var p = params.get(side, {})
	if p is Dictionary and p.has("continuationEndsOn"):
		var arr: Array = []
		for v in p.get("continuationEndsOn", []):
			arr.append(int(v))
		if not arr.is_empty():
			return arr
	return DEFAULT_ENDS_ON.duplicate()


## 4.3e: Western Allied units get DOUBLE MA for each Run Up move (scenario 10.1 only).
func movement_allowance(state, uid: String, value: float) -> float:
	if state == null or str(state.profile.mode) != "runup":
		return value
	if not double_ma(state.unit_side(uid)):
		return value
	return value * 2.0


# ---------------------------------------------------------------- per-stack gating (6.0e)
## Open the stack sitting in `origin`: snapshot every friendly unit in that hex right
## now. 6.0e defines the stack by "residing in a single hex at the moment".
func open_stack(state, origin: String) -> void:
	open_hex = origin
	stack_units = {}
	if state == null:
		return
	var side := str(state.active_side)
	for uid in state.hex_units(origin):
		var u := str(uid)
		if state.unit_side(u) == side and state.is_alive(u):
			stack_units[u] = true


## The stack key of a unit: the open stack while its members are being moved, else
## where the unit stands right now.
func stack_of(state, uid: String) -> String:
	if open_hex != "" and stack_units.has(uid):
		return open_hex
	if state == null:
		return ""
	return str(state.unit_state.get(uid, {}).get("hex", ""))


## Why this unit may not move now ("" = it may). Fed from profile.extra_movement_block.
func block_reason(state, uid: String) -> String:
	if state == null:
		return ""
	if done:
		return "runup_done"
	if pending_roll:
		return "runup_roll"
	if open_hex != "" and not stack_units.has(uid):
		return "runup_other_stack"
	return ""


## Called from profile.on_unit_path_entered: the first move of the phase opens that
## stack (the mover is still in its origin hex at this point, so the snapshot is the
## whole stack, 6.0e); every mover is booked in the "moved" tally (6.0g).
func note_move(state, uid: String, path: Array) -> void:
	if path.is_empty():
		return
	if open_hex == "":
		open_stack(state, str(path[0]))
	openings[uid] = true


## 6.0e：开堆这一堆里还在走、没「停下」的成员 —— 已花过 MP（mp_spent > 0）却还有余量
## （mp_spent < 当前 MA），也没被 finish_move 记满。它们还能继续动，玩家得先让这些单位停下
## （盘面点该堆自身格 = 结束移动，或把 MP 走完），才轮得到掷续掷骰（6.0f）。
func unfinished_movers(state) -> Array:
	var out: Array = []
	if state == null or open_hex == "":
		return out
	for raw in stack_units:
		var uid := str(raw)
		if not state.unit_state.has(uid) or not state.is_alive(uid):
			continue
		var spent := float(state.unit_state[uid].get("mp_spent", 0.0))
		if spent <= 0.01:
			continue
		var ma: float = float(state.effective_ma(uid))
		if ma > 0.0 and spent < ma - 0.001:
			out.append(uid)
	return out


# ---------------------------------------------------------------- continuation (6.0f)
## Roll the continuation die for the stack just moved (or assembled). `state` must be
## the live game. Run-Up 回合里只有移动阶段、且这一堆已停下（没有还在走的单位）才给掷
## （战争回合不走 Run-Up，直接调本函数做提示/规则查询时不拦阶段）。
func finish_stack(state) -> Dictionary:
	if done:
		return {"ok": false, "reason": "本阶段已结束"}
	if state != null and state.profile != null and str(state.profile.get("mode")) == "runup" \
			and state.phase != state.Phase.MOVEMENT:
		return {"ok": false, "reason": "只有移动阶段才能掷续掷骰"}
	if open_hex == "" and not pending_roll:
		return {"ok": false, "reason": "还没有动过的堆"}
	# 6.0e/f：这一堆还有单位在走（没点停下）→ 不许掷续掷骰，先停下（结束移动）。
	if not pending_roll:
		var moving: Array = unfinished_movers(state)
		if not moving.is_empty():
			return {"ok": false, "reason": "这一堆还在移动（%d 个没停下）：点该堆自身格让它停下" % moving.size()}
	var side := str(state.active_side)
	var roll: int = int(state.roll_d6())
	var ends := ends_on(side)
	var ended := ends.has(roll)
	rolls.append({"turn": int(state.turn), "side": side, "roll": roll, "ended": ended})
	var parts: Array = []
	for v in ends:
		parts.append(str(int(v)))
	var label := "骰 %s 结束" % "/".join(parts)
	var members: Array = stack_units.keys()
	open_hex = ""
	pending_roll = false
	stack_units = {}
	if ended:
		# 6.0f: a roll of 1 completes the player's Movement Phase.
		done = true
	else:
		# 6.0f / 6.0g / 6.2a：可再动同一堆或任一堆 —— 每次被选中都是一次满 MA 的移动，
		# 所以刚动完这一堆的成员把本阶段移动记录归零（下次选中按那一刻格内成员重新开堆）。
		for raw in members:
			var uid := str(raw)
			if not state.unit_state.has(uid):
				continue
			state.unit_state[uid]["mp_spent"] = 0.0
			state.unit_state[uid]["moved"] = false
	state.log_event("Run-Up 续掷骰：%s 骰 %d（%s）→ %s" % [state.side_name(side), roll, label,
		"本方移动阶段结束" if ended else "可再动任一堆或宣布结束"])
	state.push_notice("续掷骰 %d：%s" % [roll,
		"本方移动阶段结束（6.0f）" if ended else "可再动任一堆或宣布结束"], "6.0f 续掷骰")
	state.invalidate_zoc()
	return {"ok": true, "roll": roll, "ended": ended, "side": side}


## 6.2a: flip a stack's Reduced units back to Full Strength instead of moving it.
## Counts as that stack's move, so the continuation roll is still owed.
func assemble(state, hx: String) -> Dictionary:
	if state == null:
		return {"ok": false, "reason": "没有棋局"}
	if state.phase != state.Phase.MOVEMENT:
		return {"ok": false, "reason": "只有移动阶段才能整备"}
	if done:
		return {"ok": false, "reason": "本阶段已结束"}
	if pending_roll:
		return {"ok": false, "reason": "先掷续掷骰"}
	if open_hex != "" and open_hex != hx:
		return {"ok": false, "reason": "正在动 %s 这一堆" % open_hex}
	var side := str(state.active_side)
	var flipped: Array = []
	for uid in state.hex_units(hx):
		var u := str(uid)
		if state.unit_side(u) != side or not state.is_alive(u):
			continue
		if not state.is_step_lost(u):
			continue
		flipped.append(u)
	if flipped.is_empty():
		return {"ok": false, "reason": "该堆没有减损单位"}
	state.push_undo("Run-Up 整备 %s" % hx)
	if open_hex == "":
		open_stack(state, hx)  # 6.0e：被选中整备的这一格就是被选中的那一堆
	for u in flipped:
		state.unit_state[str(u)]["step_loss"] = false
		openings[str(u)] = true
	pending_roll = true
	assembled.append(hx)
	state.invalidate_zoc()
	state.log_event("Run-Up 整备 %s：%s 翻回满员（算作本堆移动，须掷续掷骰）" % [
		hx, ", ".join(flipped.map(func(u): return state.unit_name(str(u))))])
	return {"ok": true, "hex": hx, "flipped": flipped}


## 6.0f: "OR declare that he is finished" — allowed only when no stack is mid-move
## and no continuation roll is owed (a stack that just moved must roll first).
func declare_done(state) -> Dictionary:
	if done:
		return {"ok": false, "reason": "本阶段已结束"}
	if pending_roll or open_hex != "":
		return {"ok": false, "reason": "6.0f：这一堆动完要先掷续掷骰"}
	done = true
	if state != null:
		state.log_event("Run-Up：%s 宣布结束移动阶段" % state.side_name(str(state.active_side)))
	return {"ok": true}


# ---------------------------------------------------------------- 6.1 tension / 6.3 outbreak
## 6.2b / 6.3: at Tension 5, place every remaining Run Up reinforcement, re-time the
## war-turn batches so War Turn 1 is the next turn, and let the profile reset the
## turn marker. Returns a summary for logging / tests.
func outbreak(state, push_undo: bool = true) -> Dictionary:
	var placed := 0
	var placed_groups := 0
	var held: Array = []
	if state == null:
		return {"placed": 0, "groups": 0, "retimed": 0, "lastTurn": 0}
	if push_undo:
		state.push_undo("6.3 转入战争")
	var runup_batches: Array = []
	var rest: Array = []
	for batch in state.due_reinforcements:
		if not batch is Dictionary:
			continue
		if str(batch.get("period", "war")) == "runup":
			runup_batches.append(batch)
		else:
			rest.append(batch)
	# 6.2b: 立刻把剩余 Run-Up 增援放到入场区（不看它的回合号）。
	for batch in runup_batches:
		var r: Dictionary = state._place_batch(batch, str(batch.get("side", "")))
		var n := int(r.get("placed", 0))
		if n > 0:
			placed += n
			placed_groups += 1
		if not (r.get("left", []) as Array).is_empty():
			var leftover: Dictionary = batch.duplicate(true)
			leftover["units"] = r["left"]
			leftover["turn"] = int(state.turn)  # 之后再到期也不会被当成战争增援
			held.append(leftover)
	# 6.3：战争回合从 1 重新排，战争增援按 periodTurn 重新落到引擎回合上。
	# 只改 due 列表里的副本，剧本里的增援表保持原样（重开剧本时还能按原值重新算）。
	var epoch := int(state.turn)
	var retimed := 0
	var war_batches: Array = []
	for batch in rest:
		if not batch is Dictionary:
			continue
		var copy: Dictionary = (batch as Dictionary).duplicate(true)
		if str(copy.get("period", "")) == "war":
			var pt := int(copy.get("periodTurn", 0))
			if pt > 0:
				var want := epoch + pt
				if int(copy.get("turn", want)) != want:
					copy["turn"] = want
					retimed += 1
		war_batches.append(copy)
	var all: Array = war_batches + held
	all.sort_custom(func(a, b): return int(a.get("turn", 1)) < int(b.get("turn", 1)))
	state.due_reinforcements = all
	state.pending_reinforcements = []
	# 1.2a：战争回合固定 war_cap 个 —— 末回合跟着开战时刻走（1.3/6.3 的战争回合 1 就是下一回合）。
	# 双向设置：开战早于名义偏移时要收回，不能只往后顺延。
	var war_cap := 10
	if state.profile != null and state.profile.has_method("war_turn_cap"):
		var cap := int(state.profile.war_turn_cap())
		if cap > 0:
			war_cap = cap
	var last := epoch + war_cap
	state.scenario["lastTurn"] = last
	state.invalidate_zoc()
	return {"placed": placed, "groups": placed_groups, "retimed": retimed,
		"lastTurn": last, "epoch": epoch}


## IC-6.0「全面奇袭（Total Surprise）」：不打 Run Up，初设完就从战争回合 1 开始。
## 与 6.3 的区别只在“开战时刻”：6.3 是紧张度满 5 之后的下一回合才进战争回合 1，
## 这里是当前回合（初设所在回合）本身就是战争回合 1。6.2b 的其余口径照常：
## 剩余 Run-Up 增援先落到它的入场区，战争增援按 periodTurn 排到 1..war_cap 上。
func begin_war_now(state, push_undo: bool = true) -> Dictionary:
	if state == null:
		return {"placed": 0, "groups": 0, "retimed": 0, "lastTurn": 0}
	if push_undo:
		state.push_undo("6.0 全面奇袭")
	var placed := 0
	var placed_groups := 0
	var held: Array = []
	var runup_batches: Array = []
	var rest: Array = []
	for batch in state.due_reinforcements:
		if not batch is Dictionary:
			continue
		if str(batch.get("period", "war")) == "runup":
			runup_batches.append(batch)
		else:
			rest.append(batch)
	for batch in runup_batches:
		var r: Dictionary = state._place_batch(batch, str(batch.get("side", "")))
		var n := int(r.get("placed", 0))
		if n > 0:
			placed += n
			placed_groups += 1
		if not (r.get("left", []) as Array).is_empty():
			var leftover: Dictionary = batch.duplicate(true)
			leftover["units"] = r["left"]
			leftover["turn"] = int(state.turn)
			held.append(leftover)
	# 战争回合 1 就是当前回合：epoch 取"上一回合"，让 periodTurn 1 落在当前回合上。
	var epoch := maxi(1, int(state.turn)) - 1
	var retimed := 0
	var war_batches: Array = []
	for batch in rest:
		if not batch is Dictionary:
			continue
		var copy: Dictionary = (batch as Dictionary).duplicate(true)
		if str(copy.get("period", "")) == "war":
			var pt := int(copy.get("periodTurn", 0))
			if pt > 0:
				var want := epoch + pt
				if int(copy.get("turn", want)) != want:
					copy["turn"] = want
					retimed += 1
		war_batches.append(copy)
	var all: Array = war_batches + held
	all.sort_custom(func(a, b): return int(a.get("turn", 1)) < int(b.get("turn", 1)))
	state.due_reinforcements = all
	state.pending_reinforcements = []
	var war_cap := 10
	if state.profile != null and state.profile.has_method("war_turn_cap"):
		var cap := int(state.profile.war_turn_cap())
		if cap > 0:
			war_cap = cap
	var last := epoch + war_cap
	state.scenario["lastTurn"] = last
	state.invalidate_zoc()
	return {"placed": placed, "groups": placed_groups, "retimed": retimed,
		"lastTurn": last, "epoch": epoch}


# ---------------------------------------------------------------- snapshot
func snapshot() -> Dictionary:
	return {"open_hex": open_hex, "pending_roll": pending_roll, "done": done,
		"stack_units": stack_units.duplicate(true),
		"openings": openings.duplicate(true), "rolls": rolls.duplicate(true),
		"assembled": assembled.duplicate(true), "params": params.duplicate(true)}


func restore(s: Dictionary) -> void:
	open_hex = str(s.get("open_hex", ""))
	pending_roll = bool(s.get("pending_roll", false))
	done = bool(s.get("done", false))
	stack_units = (s.get("stack_units", {}) as Dictionary).duplicate(true) if s.get("stack_units") is Dictionary else {}
	openings = (s.get("openings", {}) as Dictionary).duplicate(true) if s.get("openings") is Dictionary else {}
	rolls = (s.get("rolls", []) as Array).duplicate(true) if s.get("rolls") is Array else []
	assembled = (s.get("assembled", []) as Array).duplicate(true) if s.get("assembled") is Array else []
	if s.get("params") is Dictionary:
		params = (s.get("params") as Dictionary).duplicate(true)
	_load_curtain()
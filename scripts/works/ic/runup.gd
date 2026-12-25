extends RefCounted

## Iron Curtain (SCS #23) Run Up (6.0–6.3) state machine.
##
## 6.0e: during a Run Up Movement Phase units move stack by stack. A "stack" is the
## set of units sitting in one hex when the player starts moving it; once moving they
## may move together or split up, and only ONE continuation roll is made when the
## units that began in that stack are done (6.0f: roll 1 = phase over, else the player
## may move the same or any other friendly stack, or declare he is finished).
## 6.2a: flipping a stack's Reduced units to Full Strength counts as that stack's move
## and also requires the continuation roll.
## 6.0g: units may move several times in one Run Up turn (no per-turn flag here).
##
## Scenario shape (data, 4.3e): `scenario.runUp[side] = {"doubleMa": true,
## "continuationEndsOn": [1,2,3]}`. Absent side = normal Run Up (ends on a roll of 1).

## Continuation roll value that ends the Movement Phase when the data says nothing (6.0f).
const DEFAULT_ENDS_ON := [1]

var rules: IcRules = null
var params: Dictionary = {}
## Stack currently being moved (its origin hex); "" = no stack open yet.
var open_hex := ""
## A stack was moved / assembled and still owes its continuation roll (6.0f).
var pending_roll := false
## The player declared the Movement Phase finished (or a roll ended it).
var done := false
## {uid: origin hex} for units that already moved this phase (6.0g: they keep their
## stack key even after leaving the hex, so the stack can be finished as a whole).
var openings: Dictionary = {}
## Log of this turn's continuation rolls: [{turn, side, roll, ended}]
var rolls: Array = []
## Hexes assembled this phase (6.2a), informational.
var assembled: Array = []
## 6.0c：构成铁幕的格边（剧本数据 `runUp.curtainEdges`，元素 "a|b" 或 {a,b}）。
## 边界数据还没入库时为空的（见 docs 待核），此时 Run-Up 不拦越界。
var curtain: Dictionary = {}


func setup(state) -> void:
	params = {}
	open_hex = ""
	pending_roll = false
	done = false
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


## 6.0c：这条格边是不是铁幕（无数据时一律 false）。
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
## The stack key of a unit: its origin hex if it already moved this phase, else where
## it stands right now.
func stack_of(state, uid: String) -> String:
	var key := str(openings.get(uid, ""))
	if key != "":
		return key
	return str(state.unit_state.get(uid, {}).get("hex", ""))


## Why this unit may not move now ("" = it may). Fed from profile.extra_movement_block.
func block_reason(state, uid: String) -> String:
	if state == null:
		return ""
	if done:
		return "runup_done"
	if pending_roll:
		return "runup_roll"
	if open_hex != "" and stack_of(state, uid) != open_hex:
		return "runup_other_stack"
	return ""


## Called from profile.on_unit_path_entered: the first move of the phase opens that
## stack; every mover keeps its origin hex as its stack key (6.0g).
func note_move(state, uid: String, path: Array) -> void:
	if path.is_empty():
		return
	var origin := str(path[0])
	if open_hex == "":
		open_hex = origin
	openings[uid] = origin


# ---------------------------------------------------------------- continuation (6.0f)
## Roll the continuation die for the stack just moved (or assembled). `state` must be
## the live game.
func finish_stack(state) -> Dictionary:
	if done:
		return {"ok": false, "reason": "本阶段已结束"}
	if open_hex == "" and not pending_roll:
		return {"ok": false, "reason": "还没有动过的堆"}
	var side := str(state.active_side)
	var roll: int = int(state.roll_d6())
	var ends := ends_on(side)
	var ended := ends.has(roll)
	rolls.append({"turn": int(state.turn), "side": side, "roll": roll, "ended": ended})
	var parts: Array = []
	for v in ends:
		parts.append(str(int(v)))
	var label := "骰 %s 结束" % "/".join(parts)
	open_hex = ""
	pending_roll = false
	if ended:
		done = true
	state.log_event("Run-Up 续掷骰：%s 骰 %d（%s）→ %s" % [state.side_name(side), roll, label,
		"本方移动阶段结束" if ended else "可再动任一堆或宣布结束"])
	state.invalidate_zoc()
	return {"ok": true, "roll": roll, "ended": ended, "side": side}


## 6.2a: flip a stack's Reduced units back to Full Strength instead of moving it.
## Counts as that stack's move, so the continuation roll is still owed.
func assemble(state, hx: String) -> Dictionary:
	if state == null:
		return {"ok": false, "reason": "没有棋局"}
	if done or pending_roll:
		return {"ok": false, "reason": "先掷续掷骰"}
	if open_hex != "" and open_hex != hx:
		return {"ok": false, "reason": "本阶段正在动 %s 这一堆" % open_hex}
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
		return {"ok": false, "reason": "该堆没有减损单位可翻回满员"}
	state.push_undo("Run-Up 整备 %s" % hx)
	for u in flipped:
		state.unit_state[str(u)]["step_loss"] = false
		openings[str(u)] = hx
	open_hex = hx
	pending_roll = true
	assembled.append(hx)
	state.invalidate_zoc()
	state.log_event("Run-Up 整备 %s：%s 翻回满员（算作本堆移动，须掷续掷骰）" % [
		hx, ", ".join(flipped.map(func(u): return state.unit_name(str(u))))])
	return {"ok": true, "hex": hx, "flipped": flipped}


## 6.0f: "OR declare that he is finished" — no roll needed.
func declare_done(state) -> void:
	pending_roll = false
	open_hex = ""
	done = true
	if state != null:
		state.log_event("Run-Up：%s 宣布结束移动阶段" % state.side_name(str(state.active_side)))


# ---------------------------------------------------------------- 6.1 tension / 6.3 outbreak
## 6.2b / 6.3: at Tension 5, place every remaining Run Up reinforcement, re-time the
## war-turn batches so War Turn 1 is the next turn, and let the profile reset the
## turn marker. Returns a summary for logging / tests.
func outbreak(state) -> Dictionary:
	var placed := 0
	var placed_groups := 0
	var held: Array = []
	if state == null:
		return {"placed": 0, "groups": 0, "retimed": 0, "lastTurn": 0}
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
	# 战争回合固定 10 个：把剧本末回合顺延到开战时刻之后。
	var war_cap := 10
	if state.profile != null and state.profile.has_method("war_turn_cap"):
		var cap := int(state.profile.war_turn_cap())
		if cap > 0:
			war_cap = cap
	var last := epoch + war_cap
	if int(state.scenario.get("lastTurn", 0)) < last:
		state.scenario["lastTurn"] = last
	state.invalidate_zoc()
	return {"placed": placed, "groups": placed_groups, "retimed": retimed,
		"lastTurn": last, "epoch": epoch}


# ---------------------------------------------------------------- snapshot
func snapshot() -> Dictionary:
	return {"open_hex": open_hex, "pending_roll": pending_roll, "done": done,
		"openings": openings.duplicate(true), "rolls": rolls.duplicate(true),
		"assembled": assembled.duplicate(true), "params": params.duplicate(true)}


func restore(s: Dictionary) -> void:
	open_hex = str(s.get("open_hex", ""))
	pending_roll = bool(s.get("pending_roll", false))
	done = bool(s.get("done", false))
	openings = (s.get("openings", {}) as Dictionary).duplicate(true) if s.get("openings") is Dictionary else {}
	rolls = (s.get("rolls", []) as Array).duplicate(true) if s.get("rolls") is Array else []
	assembled = (s.get("assembled", []) as Array).duplicate(true) if s.get("assembled") is Array else []
	if s.get("params") is Dictionary:
		params = (s.get("params") as Dictionary).duplicate(true)
	_load_curtain()

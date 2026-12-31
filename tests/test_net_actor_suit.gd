extends SceneTree

## 联机四玩家四花色（铁幕）：按在座人类席位排序分配 0♠ 1♥ 2♣ 3♦；
## 某席移动算子后该算子记录花色，紧凑/完整视图与客机镜像都能带出。

const SessionScript = preload("res://scripts/net/match_session.gd")
const Proto = preload("res://scripts/net/protocol.gd")
const ViewMirror = preload("res://scripts/net/view_mirror.gd")

var fails := 0


func check(label: String, got, want) -> void:
	if got == want:
		print("PASS  ", label)
	else:
		fails += 1
		print("FAIL  ", label, "  got=", got, " want=", want)


func _init() -> void:
	call_deferred("_run")


func _occupied(state) -> Dictionary:
	var out := {}
	for uid in state.unit_state:
		if state.is_alive(str(uid)):
			out[str(state.unit_state[uid].get("hex", ""))] = true
	return out


func _find_move(state, used: Array) -> Dictionary:
	var occupied := _occupied(state)
	for raw_uid in state.unit_state.keys():
		var uid := str(raw_uid)
		if used.has(uid) or not state.is_alive(uid) or state.unit_side(uid) != str(state.active_side):
			continue
		var origin := str(state.unit_state[uid].get("hex", ""))
		if origin == "":
			continue
		for raw_h in state.reachable(uid).keys():
			var to := str(raw_h)
			if to == origin or occupied.has(to) or state.is_exit_hex(to):
				continue
			if state.stack_room_at(to, str(state.active_side)) <= 0:
				continue
			if not state.enemy_units_at(to, str(state.active_side)).is_empty():
				continue
			return {"uid": uid, "to": to}
	return {}


func _run() -> void:
	var game := GameState.new()
	game.load_work("iron-curtain", "10.1", 42)
	game.finish_reinforcement_decisions()
	game.finish_reinforcement_decisions()
	var active_side := str(game.active_side)
	var other_side := ""
	for raw in game.unit_state.keys():
		var sd := str(game.unit_side(str(raw)))
		if sd != "" and sd != active_side:
			other_side = sd
			break
	var seats := {"a": active_side, "a2": active_side, "b": other_side, "b2": other_side}
	var s = SessionScript.new()
	var r: Dictionary = s.setup_new(game, seats, null, "iron-curtain", "10.1")
	check("2v2 开局", bool(r.get("ok", false)), true)
	check("花色分配 a=♠", s._seat_suit_index("a"), 0)
	check("花色分配 a2=♥", s._seat_suit_index("a2"), 1)
	check("花色分配 b=♣", s._seat_suit_index("b"), 2)
	check("花色分配 b2=♦", s._seat_suit_index("b2"), 3)

	var pick1 := _find_move(s.state, [])
	check("找到可动算子", not pick1.is_empty(), true)
	if pick1.is_empty():
		quit(1)
		return
	var u1 := str(pick1["uid"])
	var t1 := str(pick1["to"])

	var out1: Dictionary = s.submit(Proto.make_command("a", Proto.new_command_id(), s.seq,
		"move", {"unitIds": [u1], "target": t1}))
	check("a 移动 u1 被接受", bool(out1.get("ok", false)), true)
	check("u1 记录 a 的花色", int(s.state.unit_state[u1].get("mover_suit", -1)), 0)
	# 第二席用新的一局同配置对局验证：a2 移动的算子标 ♥(1)。
	var game2 := GameState.new()
	game2.load_work("iron-curtain", "10.1", 42)
	game2.finish_reinforcement_decisions()
	game2.finish_reinforcement_decisions()
	var s2 = SessionScript.new()
	s2.setup_new(game2, seats, null, "iron-curtain", "10.1")
	var pick2 := _find_move(s2.state, [])
	check("找到第二枚可动算子", not pick2.is_empty(), true)
	if pick2.is_empty():
		quit(1)
		return
	var u2 := str(pick2["uid"])
	var t2 := str(pick2["to"])
	check("未动算子无花色", int(s2.state.unit_state[u2].get("mover_suit", -1)), -1)
	var out2: Dictionary = s2.submit(Proto.make_command("a2", Proto.new_command_id(), s2.seq,
		"move", {"unitIds": [u2], "target": t2}))
	check("a2 移动 u2 被接受", bool(out2.get("ok", false)), true)
	check("u2 记录 a2 的花色", int(s2.state.unit_state[u2].get("mover_suit", -1)), 1)

	# 花色只发给己方席位；对手视图与镜像看不到己方花色。
	s.mark_slim("a")
	s.mark_slim("b")
	var view_a: Dictionary = JSON.parse_string(JSON.stringify(s.view_for("a")))
	var view_b: Dictionary = JSON.parse_string(JSON.stringify(s.view_for("b")))
	check("己方紧凑视图带 u1 moverSuit=0",
		int(((view_a.get("units", {}) as Dictionary).get(u1, {}) as Dictionary).get("moverSuit", -1)), 0)
	check("对手紧凑视图看不到 u1 花色",
		((view_b.get("units", {}) as Dictionary).get(u1, {}) as Dictionary).has("moverSuit"), false)
	var s2_view: Dictionary = JSON.parse_string(JSON.stringify(s2.view_for("a2")))
	check("己方紧凑视图带 u2 moverSuit=1",
		int(((s2_view.get("units", {}) as Dictionary).get(u2, {}) as Dictionary).get("moverSuit", -1)), 1)
	s2.mark_slim("b")
	var view_b2: Dictionary = JSON.parse_string(JSON.stringify(s2.view_for("b")))
	check("对手紧凑视图看不到 u2 花色",
		((view_b2.get("units", {}) as Dictionary).get(u2, {}) as Dictionary).has("moverSuit"), false)
	var mirror := GameState.new()
	mirror.load_work("iron-curtain", "10.1", 42)
	ViewMirror.apply(mirror, view_a)
	check("己方镜像 u1 花色", int(mirror.unit_state[u1].get("mover_suit", -1)), 0)
	var mirror_b := GameState.new()
	mirror_b.load_work("iron-curtain", "10.1", 42)
	ViewMirror.apply(mirror_b, view_b)
	check("对手镜像 u1 花色隐藏", int(mirror_b.unit_state[u1].get("mover_suit", -9)), -1)
	var mirror2 := GameState.new()
	mirror2.load_work("iron-curtain", "10.1", 42)
	ViewMirror.apply(mirror2, s2_view)
	check("己方镜像 u2 花色", int(mirror2.unit_state[u2].get("mover_suit", -1)), 1)
	var view_full: Dictionary = s2.view_for("a")
	check("己方完整视图带 moverSuit",
		int((view_full["units"][u2] as Dictionary).get("moverSuit", -1)), 1)
	var view_full_b: Dictionary = s2.view_for("b2")
	check("对手完整视图隐藏 moverSuit",
		int((view_full_b["units"][u2] as Dictionary).get("moverSuit", 0)), -1)

	print("\nACTOR SUIT FAILS=", fails)
	quit(0 if fails == 0 else 1)

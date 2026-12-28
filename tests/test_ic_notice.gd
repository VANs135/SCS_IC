extends SceneTree

## Iron Curtain 批次 32 · 专规掷骰/事件的盘面即时提示（L1 notice_event → 顶部 toast）：
##  - L1：push_notice 入队 + 发信号 + take_notices 清空 + 队列上限，空串不入队；
##  - 3.2 天气骰 / 6.1 紧张度骰 / 6.3 开战 / 8.2 崩溃检定 / 7.5d 核化格入格掷骰 各出一条提示，
##    文案带骰点与结果，日志行照旧（提示不替代日志，也不改规则）；
##  - UI：main.tscn 把 notice_event 接到 _on_notice，多条排队逐条弹，前一条到点后弹下一条。
## 运行：godot --headless --path . --script tests/test_ic_notice.gd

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
	if str(got) == str(want):
		passes += 1
		print("PASS  ", label)
	else:
		fails += 1
		print("FAIL  %s  got=%s want=%s" % [label, str(got), str(want)])


func check_true(label: String, cond: bool) -> void:
	check(label, cond, true)


func _ok(label: String, r: Dictionary) -> void:
	check(label + " ok", bool(r.get("ok", false)), true)


func _load(sid: String) -> DiceState:
	var gs := DiceState.new()
	var good: bool = gs.load_work(WORK_ID, sid)
	check_true("load " + sid, good)
	return gs


func _dice(gs: DiceState, arr: Array) -> void:
	gs.dice = arr
	gs.cursor = 0


## 提示队列 → [{title, text}]，顺手清空。
func _notices(gs) -> Array:
	var out: Array = []
	for n in gs.take_notices():
		out.append({"title": str(n.get("title", "")), "text": str(n.get("text", ""))})
	return out


func _titles(ns: Array) -> Array:
	var out: Array = []
	for n in ns:
		out.append(str(n.get("title", "")))
	return out


func _text_of(ns: Array, title: String) -> String:
	for n in ns:
		if str(n.get("title", "")) == title:
			return str(n.get("text", ""))
	return ""


func _put_side_units(gs: GameState, side: String, hexes: Array) -> Array:
	var avail: Array = []
	for uid in gs.unit_state:
		var u := str(uid)
		if not gs.is_alive(u) or gs.unit_side(u) != side:
			continue
		avail.append(u)
	if avail.size() < hexes.size():
		return []
	var out: Array = []
	for i in hexes.size():
		var u := str(avail[i])
		gs.unit_state[u]["hex"] = str(hexes[i])
		out.append(u)
	return out


# ---------------------------------------------------------------- L1 通道
func _test_channel() -> void:
	var gs := GameState.new()
	var seen: Array = []
	gs.notice_event.connect(func(t: String, ti: String): seen.append([ti, t]))
	gs.push_notice("甲", "6.1 紧张度")
	check("ch: queue size", gs.notice_queue.size(), 1)
	check("ch: queue title", str(gs.notice_queue[0].get("title", "")), "6.1 紧张度")
	check("ch: queue text", str(gs.notice_queue[0].get("text", "")), "甲")
	check("ch: signal fired once", seen.size(), 1)
	check("ch: signal title", str((seen[0] as Array)[0]), "6.1 紧张度")
	check("ch: signal text", str((seen[0] as Array)[1]), "甲")
	gs.push_notice("")
	check("ch: empty text ignored", gs.notice_queue.size(), 1)
	for i in range(30):
		gs.push_notice("第 %d 条" % i, "3.2 天气")
	check("ch: queue capped", gs.notice_queue.size(), GameState.NOTICE_QUEUE_MAX)
	check("ch: keeps newest", str(gs.notice_queue[gs.notice_queue.size() - 1].get("text", "")), "第 29 条")
	var taken: Array = gs.take_notices()
	check("ch: take returns all", taken.size(), GameState.NOTICE_QUEUE_MAX)
	check("ch: take clears", gs.notice_queue.size(), 0)
	# 与既有 notice（一次性拦截原因）互不影响
	gs.notice = "该部已离开地图"
	gs.push_notice("乙", "7.5d 核化格")
	check("ch: notice string untouched", gs.notice, "该部已离开地图")


# ---------------------------------------------------------------- 3.2 天气骰
func _test_weather() -> void:
	var gs := _load("10_3")
	var p = gs.profile
	p.mode = "war"
	p.war_turn = 1
	_dice(gs, [5])
	p.on_turn_begin(gs)
	var ns := _notices(gs)
	check("3.2: one notice", ns.size(), 1)
	check("3.2: title", _titles(ns), ["3.2 天气"])
	var t := _text_of(ns, "3.2 天气")
	check("3.2: fair text", t, "天气骰 5 → 晴朗 Fair：全部空军可用、可空降")
	check_true("3.2: log line kept", gs.log_text(true).contains("战争回合 1 天气：晴朗 Fair（骰 5）"))

	var gs2 := _load("10_3")
	var p2 = gs2.profile
	p2.mode = "war"
	p2.war_turn = 2
	_dice(gs2, [1])
	p2.on_turn_begin(gs2)
	var ns2 := _notices(gs2)
	# 批次74：10.3 的战争回合 2 有 2.3b 特殊资产到货，触发提示会追加在同一次回合开始里；
	# 这里只核对天气提示本身（标题按天气那条取，其余条目允许存在）。
	check_true("3.2 soup: title", _titles(ns2).has("3.2 天气"))
	check("3.2 soup: title", _titles(ns2)[0], "3.2 天气")
	check("3.2 soup: text", _text_of(ns2, "3.2 天气"),
		"天气骰 1 → 浓雾 Soup：仅标 W 的全天候飞机可用、禁止空降")


# ---------------------------------------------------------------- 6.1 / 6.3
func _test_tension_and_outbreak() -> void:
	var gs := _load("10_3")
	var p = gs.profile
	check("6.1: starts in runup", p.mode, "runup")
	_notices(gs)
	p.runup_turn = 1
	p.tension = 0
	_dice(gs, [4])
	p.on_player_turn_end(gs, p._second_side())
	var ns := _notices(gs)
	check("6.1: title", _titles(ns), ["6.1 紧张度"])
	check("6.1: text", _text_of(ns, "6.1 紧张度"), "紧张度骰 4：紧张度 0 → 1（满 5 即开战）")
	check("6.1: level applied", p.tension, 1)
	check("6.1: still runup", p.mode, "runup")
	check_true("6.1: log line kept", gs.log_text(true).contains("紧张度骰 4，0→1"))

	# 6.1 第 4 档掷 2 → 第 5 档，立即 6.3 开战
	var gs2 := _load("10_3")
	var p2 = gs2.profile
	_notices(gs2)
	p2.runup_turn = 3
	p2.tension = 4
	_dice(gs2, [2])
	p2.on_player_turn_end(gs2, p2._second_side())
	var ns2 := _notices(gs2)
	check("6.3: two notices", _titles(ns2), ["6.1 紧张度", "6.3 开战"])
	check("6.3: tension text", _text_of(ns2, "6.1 紧张度"), "紧张度骰 2：紧张度 4 → 5（满 5 即开战）")
	check_true("6.3: war text", _text_of(ns2, "6.3 开战").begins_with("紧张度达 5：战争爆发（6.3）"))
	check("6.3: switched to war", p2.mode, "war")
	check("6.3: war turn reset", p2.war_turn, 1)


# ---------------------------------------------------------------- 8.2 崩溃检定
func _test_collapse() -> void:
	var gs := _load("10_3")
	var p = gs.profile
	var berlin: Array = gs.scenario.victory.berlinTriggerHexes
	check("8.2: berlin hexes", berlin.size(), 4)
	check("8.2: WP occupies berlin", _put_side_units(gs, "wp", berlin).size(), 4)
	# 直接切战争回合（天气骰提示先取走）
	_dice(gs, [5])
	p.mode = "war"
	p.war_turn = 1
	gs.reinforcement_hold_pending = false
	gs.reinforcement_choices.clear()
	p.on_turn_begin(gs)
	_notices(gs)
	_ok("8.2: wp finish", p.special_finish_side(gs, "wp"))
	_ok("8.2: nato release nuke", p.special_release(gs, "nato", "nuclear"))
	check("8.2: reasons = 1", p.rules.collapse_reason_count(gs, berlin, p.special_module()), 1)
	# 骰 2 > 理由 1 → 不崩溃
	_dice(gs, [2])
	p._collapse_check(gs)
	var ns := _notices(gs)
	check("8.2 fail: title", _titles(ns), ["8.2 崩溃检定"])
	check("8.2 fail: text", _text_of(ns, "8.2 崩溃检定"), "崩溃检定骰 2 > 胜利理由 1：未崩溃，继续")
	check("8.2 fail: not over", gs.game_over, false)
	check_true("8.2 fail: log kept", gs.log_text(true).contains("NATO 崩溃检定失败（骰 2 > 理由 1）"))

	# 骰 1 ≤ 理由 1 → 崩溃
	_dice(gs, [1])
	p._collapse_check(gs)
	ns = _notices(gs)
	check("8.2 hit: title", _titles(ns), ["8.2 崩溃检定"])
	check("8.2 hit: text", _text_of(ns, "8.2 崩溃检定"),
		"崩溃检定骰 1 ≤ 胜利理由 1：NATO 崩溃，华约胜（8.2）")
	check("8.2 hit: over", gs.game_over, true)


# ---------------------------------------------------------------- 7.5d 核化格入格
func _test_special_entry() -> void:
	var gs := _load("10_3")
	var p = gs.profile
	_notices(gs)
	var mod = p.special_module()
	var hx := ""
	for raw in gs.hexes:
		var k := str(raw)
		if bool(gs.hexes[k].get("playable", false)) and gs.hex_units(k).is_empty():
			hx = k
			break
	check_true("7.5d: found empty hex", hx != "")
	mod.nuke[hx] = {"by": "nato", "nato": true, "serial": 1}
	var uid := ""
	for raw in gs.unit_state:
		var u := str(raw)
		if gs.is_alive(u) and gs.unit_side(u) == "wp":
			uid = u
			break
	check_true("7.5d: found wp unit", uid != "")
	var uname: String = gs.unit_name(uid)
	_dice(gs, [4])
	p.special_enter(gs, uid, hx)
	var ns := _notices(gs)
	check("7.5d: title", _titles(ns), ["7.5d 核化格"])
	check("7.5d: text", _text_of(ns, "7.5d 核化格"),
		"%s 进入 %s（核 标记）骰 4 → 一步损失" % [uname, hx])
	check_true("7.5d: log kept", gs.log_text(true).contains("7.5d %s 进入 %s（核 标记）骰 4 → 一步损失" % [uname, hx]))
	# 同一 (单位, 标记, 实例) 不重复掷 → 不再出提示
	_dice(gs, [4])
	p.special_enter(gs, uid, hx)
	check("7.5d: no repeat notice", _notices(gs).size(), 0)


# ---------------------------------------------------------------- 6.0f Run-Up 续掷骰
func _test_runup_die() -> void:
	var gs := _load("10_3")
	var p = gs.profile
	_notices(gs)
	var hx := ""
	for raw in gs.hexes:
		var k := str(raw)
		if bool(gs.hexes[k].get("playable", false)):
			hx = k
			break
	check_true("6.0f: found hex", hx != "")
	# 批次43（6.0e/f）：续掷骰只在 Run-Up 移动阶段给掷；段先切到移动段再开堆。
	gs.phase = GameState.Phase.MOVEMENT
	p.runup.open_hex = hx
	_dice(gs, [1])
	var r: Dictionary = p.runup.finish_stack(gs)
	check_true("6.0f: roll ok", bool(r.get("ok", false)))
	check("6.0f: ended on 1", bool(r.get("ended", false)), true)
	var ns := _notices(gs)
	check("6.0f: title", _titles(ns), ["6.0f 续掷骰"])
	check("6.0f: text", _text_of(ns, "6.0f 续掷骰"), "续掷骰 1：本方移动阶段结束（6.0f）")
	check_true("6.0f: log kept", gs.log_text(true).contains("Run-Up 续掷骰"))


# ---------------------------------------------------------------- UI
func _run_ui() -> void:
	var packed = load("res://main.tscn")
	var app = packed.instantiate()
	app.work_id = "iron-curtain"
	app.scenario_id = "10.3"
	app.game_mode = "SOLO"
	app.game_seed = 20261227
	root.add_child(app)
	await process_frame
	await process_frame
	await process_frame
	var gs = app.state
	check_true("ui: 10.3 loaded", gs != null and gs.profile != null)
	if gs == null or gs.profile == null:
		app.queue_free()
		await process_frame
		return
	check_true("ui: notice_event connected", gs.notice_event.is_connected(Callable(app, "_on_notice")))
	app._notice_queue.clear()
	app.toast.visible = false
	app._on_notice("甲", "6.1 紧张度")
	await process_frame
	check_true("ui: toast shows first", app.toast.visible)
	check("ui: first text", app.toast_label.text, "6.1 紧张度：甲")
	app._on_notice("乙", "3.2 天气")
	check("ui: second queued", app._notice_queue.size(), 1)
	check("ui: second not overwriting", app.toast_label.text, "6.1 紧张度：甲")
	app._on_toast_timeout()
	await process_frame
	check("ui: queue drained", app._notice_queue.size(), 0)
	check("ui: second text shown", app.toast_label.text, "3.2 天气：乙")
	check_true("ui: toast visible again", app.toast.visible)
	app.queue_free()
	await process_frame


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_channel()
	_test_weather()
	_test_tension_and_outbreak()
	_test_collapse()
	_test_special_entry()
	_test_runup_die()
	await _run_ui()
	print("IC NOTICE  passes=%d  fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)

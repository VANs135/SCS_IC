extends SceneTree

## 第十三批：主菜单纯 IC 化 + PVE 选边修复 + L1 写死四作 side id 的真缺陷回归。
##  - 主菜单 / SOLO / 选边页文案全部取作品 sideNames（北约 / 华约），无四作阵营字样、无「多作品合集」；
##  - 版本行引擎号取 Engine.get_version_info()（当前 4.8）；
##  - PVE 点选边卡（wp / nato）→ 进作品 → 剧本页点「我执…」→ 进盘面 app.player_side / ai_side 正确对调；
##  - 大厅建房 / 改边认 IC 的 nato/wp，拒 soviet；board_decision 认 IC 侧别的超堆叠待选。

const Flow = preload("res://scripts/core/decision_flow.gd")
const LobbyServiceScript = preload("res://scripts/net/lobby_service.gd")
const NetCaps = preload("res://scripts/net/net_caps.gd")
const WorkCatalog = preload("res://scripts/core/work_catalog.gd")

const BANNED := ["罗斯托夫", "盟军", "德军", "苏军", "苏德", "轴心", "多作品合集", "二战"]

var passes := 0
var fails := 0


class FakeState:
	extends RefCounted
	var retreat_loss_pending: Array = []
	var retreat_path_pending: Array = []
	var overstack_pending: Array = []
	var bridge_value: Dictionary = {}
	var step_pending: Dictionary = {}
	var reinforcement_hold_pending := false
	var reinforcement_choices: Array = []

	func overstack_entries(side: String) -> Array:
		var out: Array = []
		for e in overstack_pending:
			if str(e.get("side", "")) == side:
				out.append(e)
		return out

	func bridge_pending() -> Dictionary:
		return bridge_value

	func is_alive(uid: String) -> bool:
		return uid == "uA"

	func unit_name(_uid: String) -> String:
		return "测试算子"


func check(label: String, got, want) -> void:
	if str(got) == str(want):
		passes += 1
		print("PASS  ", label)
	else:
		fails += 1
		print("FAIL  ", label, "  got=", str(got), " want=", str(want))


func check_true(label: String, cond: bool) -> void:
	check(label, cond, true)


func _collect_labels(node: Node, out: Array) -> void:
	for c in node.get_children():
		if c is Label:
			out.append((c as Label).text)
		_collect_labels(c, out)


func _all_text(node: Node) -> String:
	var labels: Array = []
	_collect_labels(node, labels)
	return "\n".join(labels)


func _page_text(home) -> String:
	return _all_text(home.page_root)


func _find_label(node: Node, text: String) -> Label:
	if node is Label and (node as Label).text == text:
		return node as Label
	for c in node.get_children():
		var r := _find_label(c, text)
		if r != null:
			return r
	return null


func _click(ctrl: Control) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ctrl.gui_input.emit(ev)


func _has_banned(text: String) -> String:
	for w in BANNED:
		if text.contains(str(w)):
			return str(w)
	return ""


func _init() -> void:
	call_deferred("_run")


func _new_home():
	var home = load("res://home.tscn").instantiate()
	root.add_child(home)
	await process_frame
	await process_frame
	return home


func _run() -> void:
	# 1) 主菜单：单作品标题、引擎版本号取运行时、无四作字样
	var home = await _new_home()
	check("home: default player_side is empty (normalized from work sides)", home.player_side, "")
	check("home: default lobby_create_side is empty", home.lobby_create_side, "")
	home.page = "main"
	home._render()
	var main_text := _page_text(home)
	check_true("main: series line names the installed work", main_text.contains("Standard Combat Series · 铁幕"))
	check_true("main: version line uses runtime engine version 4.8", main_text.contains("Godot 4.8"))
	check("main: no four-work copy", _has_banned(main_text), "")
	check_true("main: keep 896×414 layout hint", main_text.contains("896×414"))

	# 2) SOLO 页文案数据驱动
	home.mode_group = "solo"
	home.mode_name = "SOLO"
	home.page = "solo"
	home._render()
	var solo_text := _page_text(home)
	check_true("solo card: pair text comes from sideNames", solo_text.contains("同时操作北约与华约"))
	check("solo page: no four-work copy", _has_banned(solo_text), "")

	# 3) 选边页：两张卡按 work sides 动态生成
	home._choose_mode("solo", "PVE")
	check("side page: opened", home.page, "side")
	var side_text := _page_text(home)
	check("side page: no four-work copy", _has_banned(side_text), "")
	check_true("side page: nato card title 北约", _find_label(home.page_root, "北约") != null)
	check_true("side page: wp card title 华约", _find_label(home.page_root, "华约") != null)
	check_true("side page: nato card desc", side_text.contains("你指挥北约，AI 执华约"))
	check_true("side page: wp card desc", side_text.contains("你指挥华约，AI 执北约"))

	# 4) 侧别归一：只认作品 sides，非法/空值回落 sides[0]
	check("resolve: wp stays wp", home._resolve_player_side("iron-curtain", "wp"), "wp")
	check("resolve: nato stays nato", home._resolve_player_side("iron-curtain", "nato"), "nato")
	check("resolve: old four-work id falls back to sides[0]", home._resolve_player_side("iron-curtain", "soviet"), "nato")
	check("resolve: empty falls back to sides[0]", home._resolve_player_side("iron-curtain", ""), "nato")
	check("work sides: IC returns nato/wp", str(home._sides_of("iron-curtain")), str(["nato", "wp"]))
	check("other side: wp -> nato", home._other_side_for("iron-curtain", "wp"), "nato")
	check("other side: nato -> wp", home._other_side_for("iron-curtain", "nato"), "wp")

	root.remove_child(home)
	home.queue_free()
	await process_frame

	# 5) PVE 全链路：点哪一方，进盘面就是哪一方（wp / nato 两遍）
	await _run_pve_case("wp", "nato")
	await _run_pve_case("nato", "wp")

	# 6) 大厅建房/改边认 IC 的 nato/wp
	_check_lobby_sides()

	# 7) 超堆叠待选认 IC 侧别
	_check_overstack_flow()

	print("IC HOME SIDE  pass=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)


func _run_pve_case(pick_side: String, rival_side: String) -> void:
	var home = await _new_home()
	home._choose_mode("solo", "PVE")
	var pick_name: String = str(home._work_side_name("iron-curtain", pick_side))
	var title_label: Label = _find_label(home.page_root, pick_name)
	check_true("PVE[%s]: side card title label found" % pick_side, title_label != null)
	if title_label == null:
		root.remove_child(home)
		home.queue_free()
		return
	_click(title_label.get_parent() as Control)
	await process_frame
	await process_frame
	check("PVE[%s]: clicking card stores player_side" % pick_side, home.player_side, pick_side)
	check("PVE[%s]: goes to works page" % pick_side, home.page, "works")
	home._select_work("iron-curtain")
	await process_frame
	check("PVE[%s]: selected work keeps the picked side" % pick_side, home.player_side, pick_side)
	check("PVE[%s]: scenario page shown" % pick_side, home.page, "scenarios")
	var foot_text := _all_text(home.scenario_footer_host)
	check_true("PVE[%s]: footer offers 我执%s" % [pick_side, pick_name], foot_text.contains("我执" + pick_name))
	var btn_label: Label = _find_label(home.scenario_footer_host, "我执" + pick_name)
	check_true("PVE[%s]: side launch button found" % pick_side, btn_label != null)
	if btn_label == null:
		root.remove_child(home)
		home.queue_free()
		return
	_click(btn_label.get_parent() as Control)
	for i in 6:
		await process_frame
	var app = home.get_node_or_null("Main")
	check_true("PVE[%s]: app launched from home" % pick_side, app != null)
	if app != null:
		check("PVE[%s]: app.game_mode" % pick_side, app.game_mode, "PVE")
		check("PVE[%s]: app.player_side" % pick_side, app.player_side, pick_side)
		check("PVE[%s]: app.ai_side" % pick_side, app.ai_side, rival_side)
	# 不立刻 remove/free：PVE 起始 AI 回合可能挂着计时器协程，交给 SceneTree.quit 统一收尾。
	await process_frame


func _check_lobby_sides() -> void:
	var entry := {}
	var w_id := "iron-curtain"
	for e in WorkCatalog.entries():
		if str(e.get("id", "")) == w_id:
			entry = e
			break
	check_true("lobby: IC entry present", not entry.is_empty())
	var sid := ""
	for sc in entry.get("scenarios", []):
		var s: Dictionary = sc
		if bool(NetCaps.scenario_gate(w_id, str(s.get("id", ""))).get("ok", false)):
			sid = str(s.get("id", ""))
			break
	check_true("lobby: IC has an open net scenario", sid != "")
	if sid == "":
		return
	var svc = LobbyServiceScript.new()
	var bad: Dictionary = svc.create_room("p1", w_id, sid, "digest-x", "soviet", "房", false, 0, 1, {})
	check("lobby: create_room rejects four-work side id", not bool(bad.get("ok", true)), true)
	check("lobby: BAD_SIDE code for soviet", str(bad.get("code", "")), "BAD_SIDE")
	var ok: Dictionary = svc.create_room("p1", w_id, sid, "digest-x", "wp", "房", false, 0, 1, {})
	check("lobby: create_room accepts wp", bool(ok.get("ok", false)), true)
	var room: Dictionary = ok.get("room", {})
	check("lobby: hostSide wp", str(room.get("hostSide", "")), "wp")
	check("lobby: guestSide nato", str(room.get("guestSide", "")), "nato")
	var token := str(ok.get("token", ""))
	var rev := int(room.get("rev", 0))
	var bad_up: Dictionary = svc.update_room(token, {"hostSide": "axis"}, rev)
	check("lobby: update_room rejects axis side", str(bad_up.get("code", "")), "BAD_SIDE")
	var ok_up: Dictionary = svc.update_room(token, {"hostSide": "nato"}, rev)
	check("lobby: update_room accepts nato", bool(ok_up.get("ok", false)), true)
	check("lobby: hostSide now nato", str((ok_up.get("room", {}) as Dictionary).get("hostSide", "")), "nato")
	check("lobby: guestSide now wp", str((ok_up.get("room", {}) as Dictionary).get("guestSide", "")), "wp")


func _check_overstack_flow() -> void:
	var fake := FakeState.new()
	check("flow: no pending -> empty decision", Flow.board_decision(fake).is_empty(), true)
	fake.overstack_pending.append({"side": "wp", "hex": "10.10", "ids": ["uA"], "excess": 1, "context": "phase"})
	var d: Dictionary = Flow.board_decision(fake)
	check("flow: wp overstack is surfaced", str(d.get("kind", "")), Flow.K_OVERSTACK)
	check("flow: owner is wp", str(d.get("owner", "")), "wp")
	var opts: Dictionary = d.get("options", {})
	check("flow: overstack hex", str(opts.get("hex", "")), "10.10")
	check("flow: overstack unit listed", (opts.get("units", []) as Array).size(), 1)
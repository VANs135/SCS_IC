extends SceneTree

## 等待室连续改配置回归（铁幕）：先切剧本/难度，后一笔记着旧 rev 被拒（REV_MISMATCH）时，
## 应刷新房间后自动按新 rev 重放，最终两笔更改都生效，模式不弹回 PVP。

const ServiceScript = preload("res://scripts/net/lobby_service.gd")
const NetScript = preload("res://scripts/net/lobby_net.gd")
const DifficultyScript = preload("res://scripts/ai/ai_difficulty.gd")

var fails := 0


func check(label: String, got, want) -> void:
	if got == want:
		print("PASS  ", label)
	else:
		fails += 1
		print("FAIL  ", label, "  got=", got, " want=", want)


func _pump(home, net) -> void:
	net.poll()
	if home != null and home.lobby_client != null:
		home._lobby_poll()


func _settle(home, net, cond: Callable, frames: int = 240) -> bool:
	for i in frames:
		_pump(home, net)
		await process_frame
		if bool(cond.call()):
			return true
	return false


func _idle(home, net, frames: int = 30) -> void:
	for i in frames:
		_pump(home, net)
		await process_frame


func _emit_option(home, node_name: String, pick: String, by_label: bool = false) -> void:
	var o := home.find_child(node_name, true, false) as OptionButton
	if o == null:
		return
	var idx := -1
	for i in o.item_count:
		var meta := str(o.get_item_metadata(i))
		if (by_label and o.get_item_text(i).contains(pick)) or (not by_label and meta == pick):
			idx = i
			break
	if idx < 0:
		return
	o.select(idx)
	o.item_selected.emit(idx)


func _mode_text(home) -> String:
	var m := home.find_child("WaitModeOpt", true, false) as OptionButton
	return m.get_item_text(m.selected) if m != null else ""


func _done(home, scen: String, diff: String) -> bool:
	if str(home.lobby_room_data.get("scenarioId", "")) != scen:
		return false
	var ai: Dictionary = home.lobby_room_data.get("aiSides", {})
	return str(ai.get(str(home.lobby_room_data.get("guestSide", "")), "")) == diff


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var svc = ServiceScript.new()
	var net = NetScript.new()
	var started: Dictionary = net.start(svc, 0)
	check("大厅监听", bool(started.get("ok", false)), true)
	if not bool(started.get("ok", false)):
		quit(1)
		return
	var port := int(started.get("port", 0))
	var cert := str(started.get("certPem", ""))

	var a = load("res://home.tscn").instantiate()
	root.add_child(a)
	await process_frame
	a._goto("net_server")
	a.lobby_server_host = "127.0.0.1"
	a.lobby_server_port = str(port)
	a.lobby_server_cert = cert
	a.lobby_server_cn = "SCS Lobby"
	a._lobby_connect()
	var connected := await _settle(a, net, func(): return a.lobby_client != null and a.lobby_client.opened and a.lobby_server_welcomed)
	check("房主连接大厅", connected, true)

	a._goto("net_create")
	a.lobby_create_work = "iron-curtain"
	a.lobby_create_scenario = "10.3"
	a.lobby_create_side = "nato"
	a.lobby_create_name = "竞态测试房"
	a.lobby_create_public = true
	a._lobby_create_room()
	var ready := await _settle(a, net, func(): return not a.lobby_room_data.is_empty())
	check("建房进入等待室", ready, true)
	check("初始剧本 10.3", str(a.lobby_room_data.get("scenarioId", "")), "10.3")

	# ---- 1) 切剧本后不等回包立刻选 PVE：PVE 不能因旧 rev 被拒而弹回 PVP。
	_emit_option(a, "WaitScenarioOpt", "10.5")
	_emit_option(a, "WaitModeOpt", "PVE", true)
	var settled1 := await _settle(a, net, func(): return _done(a, "10.5", str(DifficultyScript.ORDER[0])))
	await _idle(a, net, 20)
	check("切剧本并立刻选 PVE 最终生效", settled1, true)
	check("最终剧本 10.5", str(a.lobby_room_data.get("scenarioId", "")), "10.5")
	check("模式下拉保持 PVE", _mode_text(a).contains("PVE"), true)
	check("重放后状态行不是报错", a.lobby_server_status.begins_with("大厅："), false)

	# ---- 2) 已在 PVE：立刻切回 10.8 并换难度（老兵），两笔都要落地。
	var target_diff := str(DifficultyScript.ORDER[1])
	_emit_option(a, "WaitScenarioOpt", "10.8")
	_emit_option(a, "WaitModeOpt", target_diff)
	var settled2 := await _settle(a, net, func(): return _done(a, "10.8", target_diff))
	await _idle(a, net, 20)
	check("切剧本并立刻换难度最终生效", settled2, true)
	check("最终剧本 10.8", str(a.lobby_room_data.get("scenarioId", "")), "10.8")
	check("模式下拉保持 PVE 新难度", _mode_text(a).contains("PVE"), true)

	# ---- 3) 等待室开局挡因与客席等待提示。
	var base_room := {"state": "waiting", "workId": "iron-curtain", "scenarioId": "10.8",
		"hostSide": "nato", "guestSide": "wp", "aiSides": {},
		"seats": {"a": {"side": "nato", "host": true, "ready": true, "online": true}, "b": {}}}
	check("PVP 无对手提示等待加入", a._lobby_start_hint(base_room), "等待对手加入")
	var host_unready := base_room.duplicate(true)
	host_unready["seats"]["a"]["ready"] = false
	host_unready["seats"]["b"] = {"side": "axis" if "rostov" in str(base_room.get("workId", "")) else "wp", "ready": true, "online": true}
	check("房主未准备提示先准备", a._lobby_start_hint(host_unready), "准备好后才能开局")
	var pve_ready := base_room.duplicate(true)
	pve_ready["aiSides"] = {"wp": "recruit"}
	pve_ready["seats"] = {"a": {"side": "nato", "host": true, "ready": true, "online": true}}
	check("PVE 房主准备好可开局", a._lobby_can_start(pve_ready), true)
	var g_room := base_room.duplicate(true)
	g_room["seats"]["a"]["ready"] = false
	g_room["seats"]["b"] = {"side": "wp", "ready": true, "online": true}
	a.lobby_match_seat = "b"
	check("客席等房主准备提示", a._lobby_guest_wait_hint(g_room), "等待房主准备…")

	if a.lobby_client != null and a.lobby_token != "":
		a.lobby_client.leave_room(a.lobby_token)
		await _idle(a, net, 10)
	a.queue_free()
	await process_frame
	print("\nRAPID UPDATE FAILS=", fails)
	quit(0 if fails == 0 else 1)

extends SceneTree

## 局内菜单存档/读档回归（铁幕）：
## - 本机对局可安全存档时，右上角 ≡ 菜单才出现「存档」；存在本机存档时出现「读档」；
## - 联机模式、危险瞬间（阶段自动结算等）两项都不出现；
## - 菜单存档写入的本机档可读回，保留盘面、回合、随机流与参谋任务；
## - 读回的存档交给盘面装配：直接接管已还原的 GameState，不再重跑开局选项，参谋任务装回参谋室。
## 运行：godot --headless --path . --script tests/test_ic_archive_menu.gd

const Archive = preload("res://scripts/ai/staff_archive.gd")
const WID := "iron-curtain"
const SID := "10.1"

var fails := 0
var passes := 0
var archive := Archive.new()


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


func _menu_texts(app) -> Array:
	app._open_menu()
	var out: Array = []
	for i in app.menu_popup.get_item_count():
		out.append(app.menu_popup.get_item_text(i))
	app.menu_popup.hide()
	return out


func _cleanup() -> void:
	for suffix in ["", ".bak", ".tmp"]:
		var path: String = archive.path_for(WID, SID) + suffix
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)


func _safe_local(app) -> void:
	# 10.1 开局可能停在初设/增援：直接推到玩家可安全存盘的移动阶段，避免存档守卫拦截。
	app.state.setup_active = false
	app.state.active_side = app.player_side
	app.state.phase = GameState.Phase.MOVEMENT
	app.state.begin_phase()
	app.ai_side = str(app.state.profile.opponent(app.player_side))
	app._refresh()


func _run() -> void:
	_cleanup()
	archive = Archive.new()
	var app = load("res://main.tscn").instantiate()
	app.archive = archive
	app.work_id = WID
	app.scenario_id = SID
	app.game_mode = "PVE"
	app.player_side = "nato"
	app.ai_delay = 0.0
	root.add_child(app)
	for i in 3:
		await process_frame
	check("PVE 本地盘面就绪", app.state != null and not app._is_net(), true)
	_safe_local(app)
	var why := Archive.blocked(app)
	check("安全局面可存档", why, "")
	var before_turn := int(app.state.turn)
	var before_phase := int(app.state.phase)
	var before_side := str(app.state.active_side)
	var before_rng := str(app.state.rng.state)
	# 先安排一条参谋任务：任务与回执要随存档保留。
	var nato_uid := ""
	for raw_uid in app.state.unit_state.keys():
		var uid := str(raw_uid)
		if app.state.unit_side(uid) == "nato" and app.state.is_on_map(uid):
			nato_uid = uid
			break
	var mission_hex := str(app.state.unit_state[nato_uid].get("hex", "")) if nato_uid != "" else ""
	# 目标格不能就是算子当前格：那样任务一接受就判定完成并从 missions 里撤掉。
	var target_hex := ""
	for raw_hex in app.state.hexes.keys():
		if str(raw_hex) != mission_hex:
			target_hex = str(raw_hex)
			break
	var job := {"name": "测试目标", "verb": "抵达", "points": [target_hex], "site": {},
		"side": "nato", "ids": [nato_uid], "cautious": false, "expires": -1}
	check_true("拿到一枚在图的北约算子", nato_uid != "" and mission_hex != "" and target_hex != "")
	app.staff_dock.accept_mission(job)
	check_true("任务已挂到参谋室", app.staff_dock.missions.has("nato"))
	app.staff_dock._receipts["nato"] = "测试回执"

	# 初始菜单静态项不摆存档/读档；第一次打开时按当前局面重建。
	var texts := _menu_texts(app)
	check("本地可存档菜单含存档", texts.has("存档"), true)
	check("尚无档时菜单不含读档", texts.has("读档"), false)
	check("菜单仍含回主菜单", texts.has("回主菜单"), true)
	check("菜单仍含设置", texts.has("设置"), true)

	# 点菜单「存档」。
	app._on_menu_id(5)
	check("菜单存档写入本机档", archive.exists(WID, SID), true)
	var texts2 := _menu_texts(app)
	check("有档后菜单出现读档", texts2.has("读档"), true)

	# 存档可读回，且不破坏当前盘面。
	var loaded := archive.load_game(WID, SID)
	check("菜单档可读回", loaded.has("state"), true)
	if loaded.has("state"):
		check("存档保留回合", int(loaded.state.turn), before_turn)
		check("存档保留阶段", int(loaded.state.phase), before_phase)
		check("存档保留行动方", str(loaded.state.active_side), before_side)
		check("存档保留随机流", str(loaded.state.rng.state), before_rng)
		check("存档保留参谋任务", loaded.staff.missions.has("nato"), true)
		check("存档保留参谋回执", str(loaded.staff.receipts.get("nato", "")), "测试回执")
		check("存档保留任务名", str(loaded.staff.missions.get("nato", {}).get("name", "")), "测试目标")
		check("存档带模式", str(loaded.get("mode", "")), "PVE")
		check("存档带玩家方", str(loaded.get("player", "")), "nato")
		check("回读状态是新建盘面", loaded.state == app.state, false)

	# 菜单「读档」发出信号，由 home 重建盘面。
	var got: Array = []
	app.resume_save_requested.connect(func(saved): got.append(saved))
	app._on_menu_id(6)
	check("菜单读档发出续局信号", got.size(), 1)
	if got.size() == 1:
		check("读档信号带有效存档", bool(got[0].get("state") is GameState), true)

	# 阶段自动结算（补给/清理）里不允许存档：菜单里直接不出现。
	app.state.phase = GameState.Phase.SUPPLY
	app._refresh()
	check_true("补给阶段拦截存档", Archive.blocked(app) != "")
	var supply_texts := _menu_texts(app)
	check("补给阶段菜单不含存档", supply_texts.has("存档"), false)
	check("补给阶段菜单仍含读档", supply_texts.has("读档"), true)
	app.state.phase = before_phase
	app._refresh()

	# 联机模式：菜单不出现存档/读档。
	app.net_guest = RefCounted.new()
	var online_texts := _menu_texts(app)
	check("联机菜单不含存档", online_texts.has("存档"), false)
	check("联机菜单不含读档", online_texts.has("读档"), false)
	check_true("联机拦截存档", Archive.blocked(app) != "")
	app.net_guest = null

	# ---------- 续局装配：把读回的存档交给新盘面 ----------
	if not loaded.has("state"):
		print("TOTAL PASS=%d FAIL=%d" % [passes, fails])
		quit(1)
		return
	var saved_state = loaded.state
	var app2 = load("res://main.tscn").instantiate()
	app2.work_id = WID
	app2.scenario_id = SID
	app2.game_mode = "PVE"
	app2.player_side = "nato"
	app2.ai_delay = 0.0
	app2.local_resume = loaded
	# 故意塞一条会改盘面的开局选项：续局不得再跑一遍开局选项落地。
	app2.scenario_options = {"total_surprise": true}
	root.add_child(app2)
	for i in 3:
		await process_frame
	check_true("续局直接接管存档里的盘面", app2.state == saved_state)
	check("续局保留回合", int(app2.state.turn), before_turn)
	check("续局保留行动方", str(app2.state.active_side), before_side)
	check("续局保留随机流", str(app2.state.rng.state), before_rng)
	check("续局后 local_resume 已清空", app2.local_resume.is_empty(), true)
	check("续局把参谋任务装回参谋室", app2.staff_dock.missions.has("nato"), true)
	check("续局任务名一致", str(app2.staff_dock.missions.get("nato", {}).get("name", "")), "测试目标")
	check("续局把回执装回参谋室", str(app2.staff_dock._receipts.get("nato", "")), "测试回执")
	check_true("续局没有自动开始 AI 回合", not app2._ai_running)

	# 损坏的存档不能续局，且不覆盖原档。
	var bad := loaded.duplicate(true)
	bad["manifest"] = "broken"
	var rejected: Dictionary = Archive.restore(bad, WID, SID)
	check_true("清单不符的存档被拒", rejected.has("error"))
	check_true("被拒后原档仍在", archive.exists(WID, SID))

	app.queue_free()
	app2.queue_free()
	await process_frame
	_cleanup()
	print("TOTAL PASS=%d FAIL=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)

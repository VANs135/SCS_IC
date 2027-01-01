extends SceneTree

## 主菜单存档入口回归（铁幕）：
## - 主菜单有「读取存档」卡片，没档时显示暂无存档，有档时显示份数；
## - 「读取存档」页空态与列表（单机档一行）；
## - 剧本页有本机档时出现「继续存档 →」，点它按存档续局（PVE 执原阵营、同回合同随机流）；
## - 局内菜单「读档」重建盘面后仍是同一份存档局面（换掉旧 Main 节点）。
## 运行：godot --headless --path . --script tests/test_ic_archive_home.gd

const Archive = preload("res://scripts/ai/staff_archive.gd")
const NetArchive = preload("res://scripts/net/net_archive.gd")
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


func _find_label(node, text_value: String) -> bool:
	if node is Label and str(node.text) == text_value:
		return true
	if node is Button and str(node.text) == text_value:
		return true
	for c in node.get_children():
		if _find_label(c, text_value):
			return true
	return false


## 主菜单入口行：标题行上写下「读取存档」的那张卡（返回卡控件，找不着返回 null）。
func _find_card(node, title: String):
	for c in node.get_children():
		if c is Panel and _find_label(c, title):
			return c
	return null


## 「读取存档」那一行的全部入口卡（同一 y 的一排），按 x 排序。
func _bottom_row(node, y: float) -> Array:
	var out: Array = []
	for c in node.get_children():
		if c is Panel and absf(c.position.y - y) < 2.0:
			out.append(c)
	out.sort_custom(func(a, b): return a.position.x < b.position.x)
	return out


func _cleanup() -> void:
	for suffix in ["", ".bak", ".tmp"]:
		for p in [archive.path_for(WID, SID), archive.path_for(WID, "10.2")]:
			if FileAccess.file_exists(p + suffix):
				DirAccess.remove_absolute(p + suffix)


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _run() -> void:
	archive.prefix = "user://ic-campaign-test-home-"
	var net_archive := NetArchive.new()
	net_archive.prefix = "user://ic-net-test-home-"
	_cleanup()

	# ---------- 空存档状态 ----------
	var home = load("res://home.tscn").instantiate()
	home.archive = archive
	home.net_archive = net_archive
	root.add_child(home)
	await _frames(2)
	check_true("主菜单有读取存档卡片", _find_label(home, "读取存档"))
	check_true("无档时副标题显示暂无存档", _find_label(home, "暂无存档"))
	check("无档时份数为 0", home._archive_entries().size(), 0)
	# 批次 108：存档入口与其余入口同形制，排在同一行（不再单独浮在右侧留白）。
	var row: Array = _bottom_row(home.page_root, 342.0)
	var save_card = _find_card(home.page_root, "读取存档")
	check_true("存档入口在底部入口那一行", save_card != null and save_card in row)
	check("存档卡与相邻入口同高", save_card.size.y if save_card else -1.0, 46.0)
	check("存档卡不比别的入口宽", save_card.size.x if save_card else -1.0,
		row[0].size.x if row.size() > 0 else -1.0)
	check_true("入口一行不出右边界",
		(row[-1].position.x + row[-1].size.x) <= 872.5 if row.size() > 0 else false)
	check_true("入口一行仍是等距同宽",
		row.size() >= 4 and absf(row[0].size.x - row[-1].size.x) < 0.5)
	home._goto("saves")
	await _frames(2)
	check("点读取存档进入 saves 页", home.page, "saves")
	check_true("空态提示暂无存档", _find_label(home, "暂无存档"))
	check("无档时列表为空", home._archive_entries().size(), 0)
	home.work_id = WID
	home.selected_scenario = SID
	home._goto("scenarios")
	await _frames(2)
	check("剧本页就绪", home.page, "scenarios")
	check("无档时没有继续存档按钮", _find_label(home, "继续存档 →"), false)

	# ---------- 在盘面里存一份本机档 ----------
	var app = load("res://main.tscn").instantiate()
	app.archive = archive
	app.work_id = WID
	app.scenario_id = SID
	app.game_mode = "PVE"
	app.player_side = "nato"
	app.ai_delay = 0.0
	root.add_child(app)
	await _frames(3)
	app.state.setup_active = false
	app.state.active_side = app.player_side
	app.state.phase = GameState.Phase.MOVEMENT
	app.state.begin_phase()
	app.ai_side = str(app.state.profile.opponent(app.player_side))
	app._refresh()
	await _frames(1)
	check("盘面可存档", Archive.blocked(app), "")
	var saved_turn := int(app.state.turn)
	var saved_rng := str(app.state.rng.state)
	app._on_menu_id(5)
	check("菜单存档写入本机档", archive.exists(WID, SID), true)
	app.queue_free()
	await _frames(2)

	# ---------- 有档后的主菜单与存档页 ----------
	check("有档时份数为 1", home._archive_entries().size(), 1)
	home._goto("main")
	await _frames(2)
	check_true("有档时副标题显示份数", _find_label(home, "已存 1 份"))
	var entries: Array = home._archive_entries()
	check("存档列表有 1 项", entries.size(), 1)
	if entries.size() == 1:
		check("列表项类型为单机", str(entries[0].get("kind", "")), "local")
		check("列表项作品为铁幕", str(entries[0].get("work", "")), WID)
		check("列表项剧本为 10.1", str(entries[0].get("scenario", "")), SID)
		check("列表项模式为 PVE", str(entries[0].get("mode", "")), "PVE")
		check("列表项玩家方为 nato", str(entries[0].get("player", "")), "nato")
		check("列表项回合", int(entries[0].get("turn", 0)), saved_turn)
	# 批次 110：份数与列表同源——坏档（文件在、记录头读不出）不再被算进份数。
	var key_before: String = str(home._archive_files_key())
	var bad := archive.path_for(WID, "10.2")
	var bf := FileAccess.open(bad, FileAccess.WRITE)
	if bf != null:
		bf.store_string("not a save")
		bf.close()
	check("坏档不计入份数", home._archive_entries().size(), 1)
	check("坏档不进列表", home._archive_entries().size(), 1)
	check_true("新出现档位会改指纹", home._archive_files_key() != key_before)
	if FileAccess.file_exists(bad):
		DirAccess.remove_absolute(bad)
	# 指纹没变就复用上次的扫描结果（主菜单每次重绘不必重读整份存档）。
	var base: int = home._archive_entries().size()
	home._saves_cache.append({"kind": "probe"})
	check("指纹未变时复用缓存", home._archive_entries().size(), base + 1)
	home._saves_cache.pop_back()
	home._goto("saves")
	await _frames(2)
	check_true("存档页列出单机行徽标", _find_label(home, "单机"))
	check_true("存档页列出读取按钮", _find_label(home, "读取 ›"))

	# ---------- 剧本页「继续存档 →」 ----------
	home.work_id = WID
	home.selected_scenario = SID
	home._goto("scenarios")
	await _frames(2)
	check_true("有档时剧本页出现继续存档按钮", _find_label(home, "继续存档 →"))
	home._continue_archive()
	await _frames(6)
	var first = home.get_node_or_null("Main")
	check_true("继续存档装配出盘面", first != null)
	if first != null:
		check("续局执原阵营", str(first.player_side), "nato")
		check("续局模式为 PVE", str(first.game_mode), "PVE")
		check("续局保留回合", int(first.state.turn), saved_turn)
		check("续局保留随机流", str(first.state.rng.state), saved_rng)
		check("续局后 local_resume 已清空", first.local_resume.is_empty(), true)
		check("续局能存档（回到玩家自己行动）", Archive.blocked(first), "")
		first.archive = archive
		# 局内菜单「读档」：换掉旧盘面重建同一份存档局面。
		first._on_menu_id(6)
		await _frames(6)
		var second = home.get_node_or_null("Main")
		check_true("局内读档重建出盘面", second != null)
		check_true("局内读档换掉了旧盘面", second != first)
		if second != null and second != first:
			check("局内读档保留回合", int(second.state.turn), saved_turn)
			check("局内读档保留随机流", str(second.state.rng.state), saved_rng)
		print("")

	home.queue_free()
	await _frames(2)
	_cleanup()
	print("TOTAL PASS=%d FAIL=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)


extends SceneTree

## 批次89：右上角设置菜单里的「表格」窗。
##  - 入口：≡ 菜单第一项「表格」→ 右上角小窗；一页签一张印刷表，表头与数值全中文。
##  - 数据只从作品图表库取（tec / tec_combat_1945 / tec_combat_1962_1989 /
##    crt_1945 / crt_1962 / nuclear / chemical / air_loss），窗口不认作品名。
##  - 非模态：窗只占右上角一块、不压暗盘面、不占满屏，玩家能一边看表一边操作；
##    只由玩家主动关（关闭键 / Esc），点窗外不关。
## 运行：godot --headless --path . --script tests/test_ic_tables_window.gd

var fails := 0
var passes := 0


func check(label: String, got, want) -> void:
	if str(got) == str(want):
		passes += 1
		print("PASS  ", label)
	else:
		fails += 1
		print("FAIL  %s  got=%s want=%s" % [label, str(got), str(want)])


func check_true(label: String, cond: bool) -> void:
	if cond:
		passes += 1
		print("PASS  ", label)
	else:
		fails += 1
		print("FAIL  %s" % label)


func _init() -> void:
	call_deferred("_run")


func _open(scenario_id: String) -> Object:
	var s = load("res://main.tscn").instantiate()
	s.work_id = "iron-curtain"
	s.scenario_id = scenario_id
	s.game_mode = "SOLO"
	s.game_seed = 20261230
	root.add_child(s)
	return s


func _page(w, title: String) -> Dictionary:
	var titles: Array = w.page_titles()
	for i in titles.size():
		if str(titles[i]) == title:
			return w.page_table(i)
	return {}


func _row(table: Dictionary, head: String) -> Array:
	for r in table.get("rows", []):
		if r is Array and r.size() > 0 and str(r[0]) == head:
			return r
	return []


func _run() -> void:
	var a = _open("10.1")
	for i in range(3):
		await process_frame
	a.size = Vector2(1280, 900)
	a.position = Vector2.ZERO
	var gs = a.state
	a._refresh()
	await process_frame

	# ================= 入口：底栏最左边常驻「表格」，点了才建窗
	check_true("entry: bottom bar has 表格 button", a.table_btn != null)
	check("entry: 表格 button text", a.table_btn.text, "表格")
	var bar := a.tool_bar.get_child(0) as BoxContainer
	check("entry: 表格 sits left of 控制区", bar.get_child(0), a.table_btn)
	check("entry: next to it is 控制区", bar.get_child(1), a.toggle_zone)
	check("entry: bar is right aligned", bar.alignment, BoxContainer.ALIGNMENT_END)
	check("menu: 表格 moved out of menu", a.menu_popup.get_item_text(0), "设置")
	check("menu: 设置 id", a.menu_popup.get_item_id(0), 3)
	check("menu: 操作说明 kept", a.menu_popup.get_item_text(1), "操作说明")
	check("menu: 回主菜单 kept", a.menu_popup.get_item_text(a.menu_popup.item_count - 1), "回主菜单")
	check_true("entry: window not built before open", a.tables_window == null)

	a.table_btn.pressed.emit()
	await process_frame
	await process_frame
	var w = a.tables_window
	check_true("window: opens", w != null and w.visible)
	check("window: backdrop passes clicks to board", w.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	check("window: card itself takes clicks", w._card.mouse_filter, Control.MOUSE_FILTER_STOP)
	# 非模态小窗：不铺暗色遮罩、不占满屏、贴在右上角，盘面照旧可看可点。
	await process_frame
	await process_frame
	var vp: Vector2 = w.get_viewport_rect().size
	check_true("compact: not full screen",
		w._card.size.x < vp.x * 0.7 and w._card.size.y < vp.y * 0.85)
	check_true("compact: docked to top right",
		absf(w._card.position.x + w._card.size.x - (vp.x - 14.0)) < 2.0 and w._card.position.y < 80.0)
	check_true("compact: window stays narrow", w._card.size.x <= 460.0)
	var dims := 0
	for c in w.get_children():
		if c is ColorRect and c.size.x >= vp.x * 0.9 and c.size.y >= vp.y * 0.9:
			dims += 1
	check("window: no background dim", dims, 0)

	# ================= 页签：一张表一页；本局年代那套表才开；五页排一行
	check("tabs: count", w.page_count(), 5)
	check("tabs: titles", w.page_titles(), [
		"地形移动", "地形战斗 1945", "战斗结果 1945", "核武", "化武",
	])
	check("tabs: starts on first", w.current_page(), 0)
	check("tabs: no late-era pages in an early scenario",
		str(w.page_titles()).find("62–89"), -1)
	check("tabs: air loss page removed", str(w.page_titles()).find("空中损失"), -1)
	await process_frame
	await process_frame
	var first_tab: Button = w._tab_buttons[0]
	var same_y := true
	for b in w._tab_buttons:
		if absf(b.position.y - first_tab.position.y) >= 1.0:
			same_y = false
	check_true("tabs: one row only", same_y)
	check_true("tabs: row is a single line tall",
		w._tabs.size.y < first_tab.size.y * 1.6)

	# ================= 地形移动：只出移动两列，缩写翻中文
	var tem: Dictionary = _page(w, "地形移动")
	check("tem: header", tem.get("header", []), ["地形类型", "摩托化移动消耗", "徒步移动消耗"])
	check("tem: rows", tem.get("rows", []).size(), 15)
	check("tem: open", _row(tem, "开阔地"), ["开阔地", "1", "1"])
	check("tem: mountain", _row(tem, "山地"), ["山地", "5", "2"])
	check("tem: ocean 禁止通行", _row(tem, "海面"), ["海面", "禁止通行", "禁止通行"])
	check("tem: major city", _row(tem, "主要城市"), ["主要城市", "1", "1"])
	check("tem: ferry kept hex", _row(tem, "渡口（56.15 格）"),
		["渡口（56.15 格）", "+3", "+3"])
	check_true("tem: notes explain P", ("P = 禁止通行" in str(tem.get("notes", []))))

	# ================= 地形战斗两代分页：空袭成功值按年代不同
	var tec45: Dictionary = _page(w, "地形战斗 1945")
	check("tec45: header", tec45.get("header", []), ["地形类型", "防御方地形", "不退地形", "空袭成功值"])
	check("tec45: open", _row(tec45, "开阔地"), ["开阔地", "—", "—", "5"])
	check("tec45: mountain", _row(tec45, "山地"), ["山地", "是", "是", "6"])
	check("tec45: ferry", _row(tec45, "渡口（56.15 格）"),
		["渡口（56.15 格）", "禁止跨此格边攻击", "—", "—"])
	check("tec45: sea line footnote kept", _row(tec45, "海线"), ["海线", "是[1,2]", "是", "—"])

	# ================= 战斗结果 1945：A/D/r 翻成攻/守/退
	var crt45: Dictionary = _page(w, "战斗结果 1945")
	check("crt45: header", crt45.get("header", []),
		["骰点", "1:3", "1:2", "1:1", "2:1", "3:1", "4:1 及以上"])
	check("crt45: rows", crt45.get("rows", []).size(), 11)
	check("crt45: die5", _row(crt45, "5"), ["5", "攻1", "攻1", "攻1", "攻1", "守1", "守1·退"])
	check("crt45: die6 ne", _row(crt45, "6"), ["6", "攻1", "攻1", "无效果", "守1", "守1·退", "守1·退"])
	check("crt45: die8 A1D1", _row(crt45, "8"), ["8", "攻1", "攻1·守1", "守1·退", "守1·退", "守1·退", "守2·退"])

	# ================= 核 / 化（空中损失那页按用户要求去掉，五张表排一行）
	var nuke: Dictionary = _page(w, "核武")
	check("nuke: header", nuke.get("header", []), ["骰点", "打击", "入格"])
	check("nuke: 6", _row(nuke, "6"), ["6", "消灭", "损一步"])
	check("nuke: 1-2", _row(nuke, "1-2"), ["1-2", "—", "—"])
	var chem: Dictionary = _page(w, "化武")
	check("chem: header", chem.get("header", []),
		["骰点", "打击", "北约单位入格", "华约单位入格"])
	check("chem: 6", _row(chem, "6"), ["6", "损一步", "损一步", "损一步"])
	check("chem: 5", _row(chem, "5"), ["5", "损一步", "损一步", "—"])

	# ================= 全表不允许残留英文缩写／Yes／Step
	var bad: Array = []
	var words := ["Yes", "No", "Step", "Elim", "ot", "Attack Not Allowed", "Shift Only", " or more"]
	for ti in w.page_count():
		var t: Dictionary = w.page_table(ti)
		for r in t.get("rows", []):
			for cell in r:
				for word in words:
					if str(cell).find(word) >= 0:
						bad.append("%s:%s" % [str(t.get("tab", "")), str(cell)])
	check("cells: no english left", bad, [])

	# ================= 拖动：标题行是把手，拖动后换页也不弹回角落；重开回默认右上角
	check_true("drag: card starts unpinned at top right",
		absf(w.card_position().x + w._card.size.x - (vp.x - 14.0)) < 2.0)
	w.move_card_to(Vector2(120, 320))
	check_true("drag: moved to given point",
		w.card_position().distance_to(Vector2(120, 320)) < 1.0)
	w.show_page(1)
	await process_frame
	await process_frame
	check_true("drag: page switch keeps dragged position",
		w.card_position().distance_to(Vector2(120, 320)) < 1.0)
	w.move_card_to(Vector2(-9999, -9999))
	check_true("drag: cannot leave screen left/top",
		w.card_position().x > -w._card.size.x and w.card_position().y >= 0.0)
	w.move_card_to(Vector2(9999, 9999))
	check_true("drag: cannot leave screen right/bottom",
		w.card_position().x < vp.x and w.card_position().y < vp.y)
	# 标题行收拖动事件：按下 → 握手状态，松开 → 放开。
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	w._on_head_gui_input(down)
	check("drag: press on title starts drag", w._dragging, true)
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	w._on_head_gui_input(up)
	check("drag: release ends drag", w._dragging, false)

	# ================= 只由玩家主动关：点窗外不关（非模态，盘面照旧收得到输入）
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = true
	mb.position = Vector2(40, 500)
	w._unhandled_input(mb)
	check_true("window: outside click keeps it open", w.visible)
	w.close()
	check_true("window: close button closes", not w.visible)

	# ================= 换页能切（页签按钮 = 页序）；重开后回到默认右上角
	a.table_btn.pressed.emit()
	await process_frame
	await process_frame
	w = a.tables_window
	check_true("drag: reopen back to default corner",
		absf(w.card_position().x + w._card.size.x - (vp.x - 14.0)) < 2.0)
	w.show_page(4)
	check("tabs: switch page", w.current_page(), 4)
	w.close()

	# ================= 批次107：打开 / 换页 / 重开不跳动
	# 布局当帧就算定：当帧的矩形与随后若干帧一致，换页直接落在终态，同页重开同尺寸。
	a.table_btn.pressed.emit()
	w = a.tables_window
	var open_pos: Vector2 = w._card.position
	var open_size: Vector2 = w._card.size
	await process_frame
	await process_frame
	check("no-jump: open lands final rect on first frame", w._card.position, open_pos)
	check("no-jump: open keeps size after frames", w._card.size, open_size)
	w.show_page(1)
	var p1_pos: Vector2 = w._card.position
	var p1_size: Vector2 = w._card.size
	await process_frame
	await process_frame
	check("no-jump: page switch lands final rect on first frame", w._card.position, p1_pos)
	check("no-jump: page switch keeps size after frames", w._card.size, p1_size)
	w.show_page(0)
	check("no-jump: page 0 back to same rect", w._card.position, open_pos)
	check("no-jump: page 0 back to same size", w._card.size, open_size)
	check_true("no-jump: docked to top right on first frame",
		absf(open_pos.x + open_size.x - (vp.x - 14.0)) < 2.0 and open_pos.y < 80.0)
	w.close()
	a.table_btn.pressed.emit()
	w = a.tables_window
	check("no-jump: reopen same size", w._card.size, open_size)
	check("no-jump: reopen same position", w._card.position, open_pos)
	w.close()

	# ================= 62 年剧本：只开后期那套表，早期那两页不出现（副标题带年代）
	var b = _open("10.3")
	for i in range(3):
		await process_frame
	b.size = Vector2(1280, 900)
	b._refresh()
	await process_frame
	b.table_btn.pressed.emit()
	await process_frame
	var wb = b.tables_window
	check("10.3: opens", wb != null and wb.visible, true)
	check("10.3: late-era pages only", wb.page_count(), 5)
	check("10.3: titles", wb.page_titles(), [
		"地形移动", "地形战斗 62–89", "战斗结果 62–89", "核武", "化武",
	])
	check("10.3: no early-era pages", str(wb.page_titles()).find("1945"), -1)
	check("10.3: subtitle carries era", wb._subtitle_label.text, "印刷表格 · 中文 · 1962 年 · 假如我有一把锤子")
	check("10.3: tem rows intact", _row(_page(wb, "地形移动"), "山地"), ["山地", "5", "2"])
	var tec62: Dictionary = _page(wb, "地形战斗 62–89")
	check("tec62: open", _row(tec62, "开阔地"), ["开阔地", "—", "—", "4"])
	check("tec62: city", _row(tec62, "城市"), ["城市", "是", "—", "5"])
	check("tec62: mountain", _row(tec62, "山地"), ["山地", "是", "是", "5"])
	var crt62: Dictionary = _page(wb, "战斗结果 62–89")
	check("crt62: header", crt62.get("header", []),
		["比值", "攻方损失骰", "守方损失骰", "不退", "退 1 格", "退 2 格", "退 3 格"])
	check("crt62: rows", crt62.get("rows", []).size(), 8)
	check("crt62: 4:1", _row(crt62, "4:1 及以上"), ["4:1 及以上", "(1-3)", "4-6", "—", "—", "1", "2-6"])
	check("crt62: 1:4", _row(crt62, "1:4 及以下"), ["1:4 及以下", "1-4", "6", "1-5", "6", "—", "—"])
	check("crt62: shift-only row", _row(crt62, "1:1（仅左移）")[1], "1-4")
	wb.close()

	print("IC TABLES WINDOW passes=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)

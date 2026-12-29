extends SceneTree

## 剧本页与胜利窗的两处新能力验收：
##  - 8 本正式剧本的 nameZh（中文标题）与 background（战场背景）已进数据包，且中文名不再与英文名同串；
##  - 剧本页列表行与简报面板以中文为主名、英文为小字副名，简报左列出现「战场背景」块；
##  - 胜利条件窗（VictoryDetails 的 VP 地点/计分桥条目）条目文本带可点格号（供点击定位胜利格）。
## 运行：godot --headless --path . --script res://tests/test_ic_scenario_brief.gd

const WORK_ID := "iron-curtain"
const HomeScene := "res://home.tscn"
const WorkCatalog = preload("res://scripts/core/work_catalog.gd")

var passes := 0
var fails := 0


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


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var work: Dictionary = WorkCatalog.entry(WORK_ID)
	var scens: Array = work.get("scenarios", [])

	# 1) 数据层：8 本正式剧本都有中文标题 + 战场背景
	check("scenario count", scens.size(), 8)
	var missing_zh: Array = []
	var missing_bg: Array = []
	for s in scens:
		var sd: Dictionary = s
		var zh := str(sd.get("nameZh", "")).strip_edges()
		var bg := str(sd.get("background", "")).strip_edges()
		if zh == "" or zh == str(sd.get("name", "")):
			missing_zh.append(str(sd.get("id", "")))
		if bg.length() < 20:
			missing_bg.append(str(sd.get("id", "")))
	check("every scenario has a Chinese title", missing_zh, [])
	check("every scenario has a battlefield background", missing_bg, [])
	check("10.1 title is the Berlin song", str((scens[0] as Dictionary).get("nameZh", "")), "柏林城里的热闹时光")

	# 2) 剧本页：中文主名 + 英文副名 + 战场背景块
	var home = load(HomeScene).instantiate()
	root.add_child(home)
	await process_frame
	await process_frame
	home._select_work(WORK_ID)
	await process_frame
	var page_text := _all_text(home.page_root)
	check_true("scenario page shows the Chinese title", page_text.contains("假如我有一把锤子"))
	check_true("scenario page keeps the English original as subtitle",
		page_text.contains("If I Had a Hammer"))
	check_true("scenario page has the battlefield background block",
		page_text.contains("战场背景"))
	check_true("scenario page prints background text",
		page_text.contains("柏林危机") or page_text.contains("长矛"))

	# 3) 胜利条件窗：条目带格号，_open_victory_detail 传了盘面链接回调
	var app_src := FileAccess.get_file_as_string("res://scripts/app.gd")
	check_true("victory window passes board link state",
		app_src.contains("VictoryDetailsScript.sections(state), \"\","))
	var gs = GameState.new()
	check_true("load 10.6", gs.load_work(WORK_ID, "10.6"))
	var vp_items: Array = []
	for sec in VictoryDetails.sections(gs):
		var sd: Dictionary = sec
		if str(sd.get("title", "")).begins_with("VP 地点"):
			vp_items = sd.get("items", [])
	check_true("victory window lists VP locations", vp_items.size() > 0)
	var hex_in_items := false
	for line in vp_items:
		var m := RegEx.new()
		m.compile("\\d{1,2}\\.\\d{1,2}")
		if m.search(str(line)) != null:
			hex_in_items = true
			break
	check_true("VP location lines carry hex numbers (clickable)", hex_in_items)

	# 4) 战场背景字号放大 + 无滚动条上下滚动（SHOW_NEVER 的 ScrollContainer 包住正文 Label）
	var scrolls: Array = []
	_collect_never_scrolls(home.page_root, scrolls)
	check_true("background block wraps text in a scroll container", scrolls.size() >= 1)
	var bg_scroll: ScrollContainer = null
	for sc in scrolls:
		var lb := _first_label(sc)
		if lb != null and (lb.text.contains("柏林危机") or lb.text.contains("长矛")):
			bg_scroll = sc
			break
	check_true("background scroll found", bg_scroll != null)
	if bg_scroll != null:
		var bg_label := _first_label(bg_scroll)
		check_true("background font enlarged (>= 10pt)", bg_label.get_theme_font_size("font_size") >= 10)
		check("background scrollbar hidden", bg_scroll.get_v_scroll_bar().visible, false)
		check("background scroll mode SHOW_NEVER",
			bg_scroll.vertical_scroll_mode, ScrollContainer.SCROLL_MODE_SHOW_NEVER)
		check("background scrolls horizontally disabled",
			bg_scroll.horizontal_scroll_mode, ScrollContainer.SCROLL_MODE_DISABLED)
		check_true("background text overflows viewport (scrollable)",
			bg_label.get_combined_minimum_size().y > bg_scroll.size.y)

	# 5) 主胜利条件写清楚：10.3（victoryReasons）不再是「按主胜利条件（4.0）」占位
	var by_id := {}
	for s in scens:
		by_id[str((s as Dictionary).get("id", ""))] = s
	for sid in ["10.3", "10.4", "10.5", "10.7"]:
		var vt := str((by_id[sid] as Dictionary).get("victoryText", ""))
		check_true(sid + " victoryText names 8.0", vt.contains("8.0") or vt.contains("8.1"))
		check_true(sid + " victoryText names WP/NATO wins",
			vt.contains("华约胜") and vt.contains("北约胜"))
		check_true(sid + " victoryText lists five reasons", vt.contains("胜利理由"))
		check_true(sid + " victoryText has no 4.0 placeholder", not vt.contains("4.0"))
	for sid in ["10.1", "10.6"]:
		check(sid + " cityPoints keeps empty victoryText",
			str((by_id[sid] as Dictionary).get("victoryText", "")).strip_edges(), "")
	var home_src := FileAccess.get_file_as_string("res://scripts/ui/home.gd")
	check_true("scenario page has no 4.0 placeholder", not home_src.contains("按主胜利条件（4.0）"))
	var page_text2 := _all_text(home.page_root)
	check_true("scenario page prints main victory conditions for 10.3",
		page_text2.contains("华约胜") and page_text2.contains("北约胜")
		and page_text2.contains("胜利理由") and not page_text2.contains("4.0"))
	var vic_scroll: ScrollContainer = null
	for sc in scrolls:
		var lb := _first_label(sc)
		if lb != null and lb.text.contains("华约胜"):
			vic_scroll = sc
			break
	check_true("victory condition block is scrollable without bar", vic_scroll != null)
	if vic_scroll != null:
		check("victory block scrollbar hidden", vic_scroll.get_v_scroll_bar().visible, false)

	# 6) 对局内胜利窗：10.3 的「胜利条件」段逐条写主胜利条件；10.1 仍走 VP 地点表说明
	var gs3 = GameState.new()
	check_true("load 10.3", gs3.load_work(WORK_ID, "10.3"))
	var cond3 := _section_text(gs3, "胜利条件")
	check_true("10.3 victory window lists main victory conditions",
		cond3.contains("主胜利条件（8.0") and cond3.contains("华约胜")
		and cond3.contains("北约胜") and cond3.contains("胜利理由（8.2")
		and cond3.contains("8.3") and cond3.contains("8.2a"))
	check_true("10.3 victory window no longer shows old placeholder",
		not cond3.contains("没有单独印出的胜利条件文本"))
	var timing3 := _section_text(gs3, "判定")
	check_true("10.3 timing uses collapse check wording",
		timing3.contains("北约崩溃检定") and not timing3.contains("4.0"))
	var gs1 = GameState.new()
	check_true("load 10.1", gs1.load_work(WORK_ID, "10.1"))
	var cond1 := _section_text(gs1, "胜利条件")
	# cityPoints：不再落「按下方 VP 地点表…控制分与进入分」那句通用兜底，
	# 改按原文口径写实际单位占格/每格 1 分 + 达标线 + 未达标归属（VP 地点表照旧列在下方）。
	check_true("10.1 victory window states occupying-city criterion",
		cond1.contains("胜方：北约") and cond1.contains("11 个城市格中的 6 个即胜")
		and cond1.contains("每格 1 分") and cond1.contains("未达标：由另一方获胜")
		and not cond1.contains("控制分与进入分")
		and not cond1.contains("主胜利条件（8.0"))
	check_true("10.5 victory window lists main victory conditions",
		_section_text(_load("10.5"), "胜利条件").contains("胜利理由（8.2"))
	check_true("10.7 victory window lists main victory conditions",
		_section_text(_load("10.7"), "胜利条件").contains("胜利理由（8.2"))

	print("IC SCENARIO BRIEF  passes=", passes, "  fails=", fails)
	quit(1 if fails > 0 else 0)


func _load(sid: String) -> GameState:
	var gs = GameState.new()
	gs.load_work(WORK_ID, sid)
	return gs


func _section_text(gs, title: String) -> String:
	for sec in VictoryDetails.sections(gs):
		var sd: Dictionary = sec
		if str(sd.get("title", "")) == title:
			return "\n".join(sd.get("items", []))
	return ""


func _collect_never_scrolls(node: Node, out: Array) -> void:
	if node is ScrollContainer and (node as ScrollContainer).vertical_scroll_mode == ScrollContainer.SCROLL_MODE_SHOW_NEVER:
		out.append(node)
	for c in node.get_children():
		_collect_never_scrolls(c, out)


func _first_label(sc: Node) -> Label:
	for c in sc.get_children():
		if c is Label:
			return c as Label
	return null

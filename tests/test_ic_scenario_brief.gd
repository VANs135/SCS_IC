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

	print("IC SCENARIO BRIEF  passes=", passes, "  fails=", fails)
	quit(1 if fails > 0 else 0)

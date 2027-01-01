extends SceneTree

const GuideWindowScript = preload("res://scripts/ui/guide_window.gd")

## 批次109：操作说明改成铁幕专用。
##  - 只讲铁幕自己的操作：不再拼「通用操作说明 + 本作操作」，也不写其他作品的算子/流程。
##  - 铁幕里没有的功能（炮兵炮击、卡车运载、架桥爆桥、补充兵点数、空袭拆分架次）不得出现，
##    否则玩家照着说明去盘面上找按钮会找不到。
##  - 说明窗两个入口（主菜单 open_general / 局内 open_work）都读同一份 JSON，改文案不该动代码逻辑。
## 运行：godot --headless --path . --script tests/test_ic_manual.gd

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


## 把整份 JSON 摊成一段纯文本，供关键词扫描（含标题、引言、每节每条）。
func _flat(d: Dictionary) -> String:
	var out := str(d.get("title", "")) + "\n" + str(d.get("subtitle", "")) + "\n" \
		+ str(d.get("intro", "")) + "\n"
	for s in d.get("sections", []):
		if not s is Dictionary:
			continue
		out += str(s.get("title", "")) + "\n"
		for it in s.get("items", []):
			out += str(it) + "\n"
	return out


func _run() -> void:
	var g := OperationManual.general()
	var w := OperationManual.work("iron-curtain")
	var text := _flat(g)

	# 骨架：一份铁幕说明，不再分「通用 + 本作」两层。
	check("标题", str(g.get("title", "")), "操作说明")
	check_true("副标题点铁幕与版本", str(g.get("subtitle", "")).contains("铁幕")
		and str(g.get("subtitle", "")).contains("SCS 1.8"))
	check_true("本作专规章节已并入通用段", w.get("sections", []).is_empty())
	check("作品名", str(w.get("name", "")), "铁幕")

	var sections: Array = g.get("sections", [])
	check_true("章节数 >= 10", sections.size() >= 10)

	# 每节都要有标题与条目，条目不空、不带空话。
	var bare := []
	var empty_items := []
	for s in sections:
		if not s is Dictionary:
			bare.append(str(s))
			continue
		if str(s.get("title", "")).strip_edges() == "":
			empty_items.append("无标题")
		var items: Array = s.get("items", [])
		if items.is_empty():
			empty_items.append(str(s.get("title", "")))
		for it in items:
			if str(it).strip_edges().length() < 12:
				empty_items.append("短条目：" + str(it))
	check_true("每节都有标题和实质条目", empty_items.is_empty())

	# 其他作品的名字与专有流程不得出现（说明只写铁幕）。
	var other_works := ["FJ", "Fallschirm", "伞兵", "It Never Snows", "INS", "AFB",
		"Africa", "Rostov", "顿河", "斯摩棱斯克", "Smolensk", "OCS", "第三冬", "铁幕之外"]
	var leaked := []
	for key in other_works:
		if text.contains(key):
			leaked.append(key)
	check_true("不含其他作品名", leaked.is_empty())

	# 铁幕里没有的功能词。
	var absent := ["炮击", "炮兵", "卡车运载", "架桥", "爆桥", "爆破桥", "补充兵",
		"补员点", "拆分架次", "未拆分", "装载", "卸载", "运输点", "渡口穿越", "撤离盘面"]
	var phantom := []
	for key in absent:
		if text.contains(key):
			phantom.append(key)
	check_true("不含铁幕没有的功能", phantom.is_empty())

	# 正面必须写到的铁幕机制（缺了说明就不完整）。
	var must := ["Run-Up", "续掷骰", "整备", "紧张度", "空优", "潜在损失",
		"特种弹药", "释放", "空降", "两栖", "战雾", "崩溃检定", "POMCUS",
		"表格", "存档"]
	var missing := []
	for key in must:
		if not text.contains(key):
			missing.append(key)
	check_true("关键机制都有交代", missing.is_empty())

	# 说明窗：局内入口不再插「本作操作 · 铁幕」空标题，标题/副标题都是铁幕口径。
	var win := GuideWindowScript.new()
	root.add_child(win)
	win.open_work("iron-curtain", true, "铁幕")
	check_true("说明窗可见", win.visible)
	var body_text := _body_text(win)
	check_true("不出现「本作操作」分隔标题", not body_text.contains("本作操作 ·"))
	check_true("正文从第一节开始", body_text.contains("一、开一局"))
	check_true("正文含铁幕专有条目", body_text.contains("Run-Up"))
	win.queue_free()

	# 主菜单入口读同一份文案。
	var win2 := GuideWindowScript.new()
	root.add_child(win2)
	win2.open_general()
	check_true("主菜单说明可见", win2.visible)
	check_true("主菜单说明同源", _body_text(win2).contains("一、开一局"))
	win2.queue_free()

	print("\nMANUAL PASS=%d FAIL=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)


func _body_text(win) -> String:
	var out := ""
	var body = win.get("_body")
	if body == null:
		return out
	for c in body.get_children():
		if c is Label:
			out += str(c.text) + "\n"
	return out

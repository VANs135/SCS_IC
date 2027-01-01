extends SceneTree

## Toy 构建的编译期开关：B站 Toy 包暂不开放多人游戏。
##  - BuildFlags 用导出预设的自定义特性 "toy"（OS.has_feature）判构建，PC / 普通网页版照旧有联机；
##  - 主菜单按可用项顺排卡片：Toy 构建没有「多人游戏」这张，剩三张仍从左边同间距起排；
##  - 联机页（multi/lobby/net_*/room）在 Toy 构建里一律退回主菜单（后退键、旧状态都摸不进去），
##    _goto / _choose_mode 也挡住，不靠“把按钮藏了”这种一层皮。
## 运行：godot --headless --path . --script tests/test_ic_toy_flags.gd

const BuildFlags = preload("res://scripts/core/build_flags.gd")

var passes := 0
var fails := 0


func check(label: String, got, want) -> void:
	if str(got) == str(want):
		passes += 1
		print("PASS  ", label)
	else:
		fails += 1
		print("FAIL  %s  got=%s want=%s" % [label, str(got), str(want)])


func check_true(label: String, cond: bool) -> void:
	check(label, cond, true)


func _collect_labels(node: Node, out: Array) -> void:
	for c in node.get_children():
		if c is Label:
			out.append((c as Label).text)
		_collect_labels(c, out)


func _page_text(home) -> String:
	var labels: Array = []
	_collect_labels(home.page_root, labels)
	return "\n".join(labels)


func _has_label(home, text: String) -> bool:
	var labels: Array = []
	_collect_labels(home.page_root, labels)
	return labels.has(text)


func _init() -> void:
	call_deferred("_run")


func _new_home():
	var home = load("res://home.tscn").instantiate()
	root.add_child(home)
	await process_frame
	await process_frame
	return home


func _run() -> void:
	# 1) 开关本体：force_toy 优先；不强制时跟导出预设的特性走
	check("flags: forced toy build hides multiplayer", BuildFlags.multiplayer_enabled(true), false)
	check("flags: plain build follows OS feature", BuildFlags.multiplayer_enabled(false),
		not OS.has_feature(BuildFlags.TOY_FEATURE))
	check_true("flags: toy feature name is a plain tag", BuildFlags.TOY_FEATURE == "toy")

	# 2) Toy 构建的主菜单：没有「多人游戏」，大标题旁也不写联机字样
	var home = await _new_home()
	home.force_toy = true
	home.page = "main"
	home._render()
	var toy_text := _page_text(home)
	check_true("toy main: no 多人游戏 card", not _has_label(home, "多人游戏"))
	check_true("toy main: 单人游戏 still there", _has_label(home, "单人游戏"))
	check_true("toy main: 设置 still there", _has_label(home, "设置"))
	check_true("toy main: 操作说明 still there", _has_label(home, "操作说明"))
	check_true("toy main: series line intact", toy_text.contains("Standard Combat Series · 铁幕"))

	# 3) 联机页一律退回主菜单；_goto / _choose_mode 不放行
	for p in ["multi", "lobby", "net_server", "net_direct", "net_create", "net_wait", "net_mine", "room"]:
		home.page = str(p)
		home._render()
		check("toy: page %s falls back to main" % str(p), home.page, "main")
	home.page = "main"
	home._render()
	home._goto("multi")
	check("toy: _goto(multi) refused", home.page, "main")
	home._goto("lobby")
	check("toy: _goto(lobby) refused", home.page, "main")
	check_true("toy: no lobby client spun up", home.lobby_client == null)
	home._choose_mode("multi", "PVP")
	check("toy: _choose_mode(multi) refused", home.page, "main")
	root.remove_child(home)
	home.queue_free()
	await process_frame

	# 4) 非 Toy（PC / 普通网页）：四人卡照旧，联机入口能进
	var home2 = await _new_home()
	home2.force_toy = false
	if not BuildFlags.multiplayer_enabled():
		print("SKIP  plain-build menu checks (this binary carries the toy feature)")
	else:
		home2.page = "main"
		home2._render()
		check_true("plain main: 多人游戏 card present", _has_label(home2, "多人游戏"))
		home2._goto("multi")
		check("plain: _goto(multi) opens mode page", home2.page, "multi")
		check_true("plain: mode page lists 联机大厅", _has_label(home2, "联机大厅"))
		home2._choose_mode("multi", "PVP")
		check("plain: _choose_mode(multi,PVP) accepted", home2.page, "works")
		check("plain: mode group kept", home2.mode_group, "multi")
	root.remove_child(home2)
	home2.queue_free()
	await process_frame

	print("IC TOY FLAGS  pass=%d fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)

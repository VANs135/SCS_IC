extends SceneTree

## IC 参谋立绘：iron-curtain x 阵营(nato/wp) x 年代(1945/现代) 选图，四张立绘为透明底 384x512；
## 未知作品/阵营落回默认参谋图。
## 运行：godot --headless --path . --script tests/test_ic_staff_portrait.gd

const Portrait = preload("res://scripts/ui/staff_portrait.gd")
const WANT_IDS := ["us_armor_colonel_1945", "us_armor_colonel_1989",
	"soviet_armor_colonel_1945", "soviet_armor_colonel_1989"]

var fails := 0


func check(label: String, got, want) -> void:
	if got == want:
		print("PASS  ", label)
	else:
		fails += 1
		print("FAIL  ", label, "  got=", got, " want=", want)


func check_true(label: String, cond: bool) -> void:
	if cond:
		print("PASS  ", label)
	else:
		fails += 1
		print("FAIL  ", label)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	# 选图矩阵
	check("10.1 nato -> 1945 US", Portrait.select_id("iron-curtain", "10.1", "nato"), "us_armor_colonel_1945")
	check("10.2 wp -> 1945 Soviet", Portrait.select_id("iron-curtain", "10.2", "wp"), "soviet_armor_colonel_1945")
	check("10.3 nato -> modern US", Portrait.select_id("iron-curtain", "10.3", "nato"), "us_armor_colonel_1989")
	check("10.8 wp -> modern Soviet", Portrait.select_id("iron-curtain", "10.8", "wp"), "soviet_armor_colonel_1989")
	check("10.2 nato -> 1945 US", Portrait.select_id("iron-curtain", "10.2", "nato"), "us_armor_colonel_1945")
	check("10.1 wp -> 1945 Soviet", Portrait.select_id("iron-curtain", "10.1", "wp"), "soviet_armor_colonel_1945")
	check("blank side falls back", Portrait.select_id("iron-curtain", "10.3", ""), "")
	check("unknown side falls back", Portrait.select_id("iron-curtain", "10.3", "allied"), "")
	check("other work falls back", Portrait.select_id("it-never-snows", "5.1", "allied"), "")
	# 四张都在且都是透明底 384x512
	check("portrait ids", Portrait.portrait_ids().size(), WANT_IDS.size())
	for id in WANT_IDS:
		check_true("has " + id, Portrait.has_portrait(id))
		check_true("label " + id, Portrait.label_for(id) != "参谋")
		var tex: Texture2D = Portrait.texture_for(id)
		check_true("texture " + id, tex != null and tex != Portrait.default_texture())
		var img := tex.get_image()
		check("size " + id, img.get_size(), Vector2i(384, 512))
		check_true("alpha " + id, img.detect_alpha() != Image.ALPHA_NONE and img.get_pixel(1, 1).a < 0.05)
		check_true("content " + id, img.get_pixel(192, 256).a > 0.9)
	check("unknown id -> default", Portrait.texture_for("nope"), Portrait.default_texture())
	check("unknown label -> 参谋", Portrait.label_for("nope"), "参谋")

	# 面板本体：set_portrait 切换与非法 id 回落
	var btn: Button = Portrait.new()
	root.add_child(btn)
	await process_frame
	btn.set_portrait("us_armor_colonel_1989")
	check("button applies id", btn.portrait_id, "us_armor_colonel_1989")
	check("button swaps texture", btn.portrait_texture, Portrait.texture_for("us_armor_colonel_1989"))
	btn.set_portrait("not_a_portrait")
	check("button rejects bad id", btn.portrait_id, "")
	check("button falls back to advisor", btn.portrait_texture, Portrait.default_texture())

	# 与真实剧本联调：10.1 是 1945、10.4 是 1962 后
	var g45 = GameState.new()
	g45.load_work("iron-curtain", "10.1")
	var sid45 := str(g45.scenario.get("scenarioId", ""))
	check("scenario 10.1 nato portrait", Portrait.select_id(str(g45.profile.work_id), sid45, "nato"), "us_armor_colonel_1945")
	check("scenario 10.1 wp portrait", Portrait.select_id(str(g45.profile.work_id), sid45, "wp"), "soviet_armor_colonel_1945")
	var g62 = GameState.new()
	g62.load_work("iron-curtain", "10.4")
	var sid62 := str(g62.scenario.get("scenarioId", ""))
	check("scenario 10.4 wp portrait", Portrait.select_id(str(g62.profile.work_id), sid62, "wp"), "soviet_armor_colonel_1989")
	check("scenario 10.4 nato portrait", Portrait.select_id(str(g62.profile.work_id), sid62, "nato"), "us_armor_colonel_1989")
	print("IC STAFF PORTRAIT  fails=%d" % fails)
	quit(0 if fails == 0 else 1)
extends SceneTree

## Iron Curtain 顶栏 VP/目标窗（VictoryDetails）验收：
##  - 8.x victoryReasons：进行中「当前局面」列出 8.2 五条胜利理由（✓/× 勾选）+ 柏林 x/4 + 崩溃理由 n；
##  - 10.x cityPoints：进行中「当前局面」列出逐城得分明细（Berlin +3 等）；
##  - 自带字体 NotoSansSC 不含 ✔/✘，窗内改显 ✓/×，不出现原勾叉字符。
## 运行：godot --headless --path . --script res://tests/test_ic_victory_window.gd

const WORK_ID := "iron-curtain"

var fails := 0
var passes := 0


func check(label: String, got, want) -> void:
	if str(got) == str(want):
		passes += 1
		print("PASS  ", label)
	else:
		fails += 1
		print("FAIL  ", label, "  got=", str(got), " want=", str(want))


func check_true(label: String, cond: bool) -> void:
	check(label, cond, true)


func _load(sid: String) -> GameState:
	var gs := GameState.new()
	var good: bool = gs.load_work(WORK_ID, sid)
	check_true("load " + sid, good)
	return gs


func _status_text(gs: GameState) -> String:
	for sec in VictoryDetails.sections(gs):
		if sec is Dictionary and str(sec.get("title", "")) == "当前局面":
			return "\n".join(sec.get("items", []))
	return ""


func _condition_text(gs: GameState) -> String:
	for sec in VictoryDetails.sections(gs):
		if sec is Dictionary and str(sec.get("title", "")) == "胜利条件":
			return "\n".join(sec.get("items", []))
	return ""


func _put_side_units(gs: GameState, side: String, hexes: Array) -> Array:
	var avail: Array = []
	for uid in gs.unit_state:
		var u := str(uid)
		if gs.is_alive(u) and gs.unit_side(u) == side:
			avail.append(u)
	if avail.size() < hexes.size():
		return []
	var out: Array = []
	for i in hexes.size():
		var u := str(avail[i])
		gs.unit_state[u]["hex"] = str(hexes[i])
		out.append(u)
	return out


func _test_victory_reasons_live() -> void:
	var gs := _load("10.3")
	var text := _status_text(gs)
	check_true("10.3 live: score line ★ 0", text.contains("比分：★ 0"))
	check_true("10.3 live: unmet reason shows with ×",
		text.contains("× NATO 核释放而华约未核释放"))
	# 10.3 开局东柏林 39.10 有 WP 单位（四格触发格之一），其余三格是西柏林 → 1/4
	check_true("10.3 live: Berlin 1/4", text.contains("柏林 1/4"))
	check_true("10.3 live: collapse reasons 0", text.contains("崩溃理由 0"))
	check_true("10.3 live: five reasons listed",
		text.contains("× NATO 核释放而华约未核释放")
		and text.contains("× NATO 化释放而华约未化释放")
		and text.contains("× Northern Sea Lanes 受威胁（8.2a）")
		and text.contains("× 埃森 + 杜塞尔多夫 + 多特蒙德 全为 WP 占领")
		and text.contains("× 莱茵河以西 ≥3 格被 WP 非空移进击单位占据"))
	# 自带字体缺 ✔/✘，窗里不能出现这两枚原字符
	check_true("10.3 live: no raw ✔/✘ glyphs", not text.contains("✔") and not text.contains("✘"))
	# 占住鲁尔三城 → 该条理由打 ✓，理由数 1
	var placed := _put_side_units(gs, "wp", ["35.31", "35.29", "34.31"])
	check("10.3 WP occupies Ruhr 3", placed.size(), 3)
	var text2 := _status_text(gs)
	check_true("10.3 live after Ruhr: reason shows with ✓",
		text2.contains("✓ 埃森 + 杜塞尔多夫 + 多特蒙德 全为 WP 占领"))
	check_true("10.3 live after Ruhr: collapse reasons 1", text2.contains("崩溃理由 1"))
	check_true("10.3 live after Ruhr: score ★ 1", text2.contains("比分：★ 1"))
	check_true("10.3 live after Ruhr: other reasons stay ×",
		text2.contains("× NATO 核释放而华约未核释放"))


## cityPoints：胜利条件段要写原文口径（实际单位占格、每格 1 分）+ 达标线 + 未达标归属，
## 不能再落「控制分与进入分」那句通用兜底；比分要带分母（城市格总数）。
func _test_city_points_condition_and_denominator() -> void:
	var cases := [
		{"sid": "10.1", "side": "北约", "of": 11},
		{"sid": "10.2", "side": "华约", "of": 10},
		{"sid": "10.6", "side": "北约", "of": 10},
		{"sid": "10.8", "side": "北约", "of": 10},
	]
	for c in cases:
		var sid := str(c["sid"])
		var gs := _load(sid)
		var cond := _condition_text(gs)
		check_true(sid + " 条件段写明胜方 " + str(c["side"]), cond.contains("胜方：%s" % str(c["side"])))
		check_true(sid + " 条件段写明 %d 格中的 6 格" % int(c["of"]),
			cond.contains("%d 个城市格中的 6 个即胜" % int(c["of"])))
		check_true(sid + " 条件段写明每格 1 分/按实际单位/不看控制",
			cond.contains("每格 1 分") and cond.contains("按格内实际单位算") and cond.contains("不看控制"))
		check_true(sid + " 条件段写明未达标对方胜", cond.contains("未达标：由另一方获胜"))
		check_true(sid + " 条件段不再出现控制分/进入分兜底",
			not cond.contains("控制分与进入分"))
		# 进行中比分带分母
		check_true(sid + " 比分带分母 ★ 0/%d" % int(c["of"]),
			_status_text(gs).contains("比分：★ 0/%d" % int(c["of"])))
	# 达标后分母不变，分子跟着涨
	var gs6 := _load("10.1")
	_put_side_units(gs6, "nato", ["39.10", "39.11", "38.9", "30.9", "24.7", "37.1"])
	check_true("10.1 6 格时比分 ★ 6/11", _status_text(gs6).contains("比分：★ 6/11"))
	# victoryReasons 剧本没有分母（比的是理由条数）
	var s3 := _status_text(_load("10.3"))
	check_true("10.3 比分不带分母", s3.contains("比分：★ 0") and not s3.contains("比分：★ 0/"))


func _test_game_over_summary_glyphs() -> void:
	var gs := _load("10.3")
	gs.game_over = true
	var s: String = gs.vp_summary()
	check_true("10.3 gameover summary: uses ✓/× not ✔/✘",
		not s.contains("✔") and not s.contains("✘") and s.contains("× "))
	check_true("10.3 gameover summary: keeps details",
		s.contains("柏林 1/4") and s.contains("崩溃理由 0"))


func _test_city_points_live() -> void:
	var gs := _load("10.1")
	var text0 := _status_text(gs)
	check_true("10.1 live baseline: score ★ 0", text0.contains("比分：★ 0"))
	# 柏林 3 格 + 其他 3 城 → 6 分，逐城明细进入「当前局面」
	var placed := _put_side_units(gs, "nato", ["39.10", "39.11", "38.9", "30.9", "24.7", "37.1"])
	check("10.1 placed 6 NATO units", placed.size(), 6)
	var text := _status_text(gs)
	check_true("10.1 live: score ★ 6", text.contains("比分：★ 6"))
	check_true("10.1 live: Berlin +3 detail", text.contains("Berlin +3"))
	check_true("10.1 live: Dresden +1 detail", text.contains("Dresden +1"))
	check_true("10.1 live: Prague +1 detail", text.contains("Prague +1"))
	check_true("10.1 live: Poznań +1 detail", text.contains("Poznań +1"))


func _test_city_name_glyph_fallback() -> void:
	# 内置 NotoSansSC 缺 ł（Wrocław），安卓上会缺字/乱码；胜利窗与结算摘要改显 Wroclaw。
	for sid in ["10.6", "10.8"]:
		var gs := _load(sid)
		var all_text := ""
		for sec in VictoryDetails.sections(gs):
			if sec is Dictionary and sec.get("items", []) is Array:
				all_text += "\n".join(sec.get("items", []))
		check_true(sid + " 胜利窗 Wroclaw 无缺字",
			all_text.contains("Wroclaw") and not all_text.contains("Wrocław"))
		var placed := _put_side_units(gs, "nato", ["30.0"])
		check(sid + " placed NATO on 30.0", placed.size(), 1)
		var status := _status_text(gs)
		check_true(sid + " 当前局面明细 Wroclaw +1",
			status.contains("Wroclaw +1") and not status.contains("Wrocław"))
		gs.game_over = true
		var summary: String = gs.vp_summary()
		check_true(sid + " 结算摘要无 Wrocław",
			summary.contains("Wroclaw +1") and not summary.contains("Wrocław"))


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_victory_reasons_live()
	_test_game_over_summary_glyphs()
	_test_city_points_live()
	_test_city_points_condition_and_denominator()
	_test_city_name_glyph_fallback()
	print("IC VICTORY WINDOW  passes=%d  fails=%d" % [passes, fails])
	quit(0 if fails == 0 else 1)
extends SceneTree

## 增量视图补丁回归（铁幕）：welcome 后 committed 只发变化量，客机应用后与裁判一致；
## 基线不连续/校验失败请求重同步；logsReset 回退全量；旧格式无 patch 仍按全量处理。

const SessionScript = preload("res://scripts/net/match_session.gd")
const ClientScript = preload("res://scripts/net/client_session.gd")
const Proto = preload("res://scripts/net/protocol.gd")

var pass_n := 0
var fail_n := 0


class DummyTransport:
	extends RefCounted
	func send(_msg, _opts = null) -> Dictionary:
		return {"ok": true}
	func poll(_opts = null) -> Array:
		return []


func _init() -> void:
	call_deferred("_run")


func check(label: String, got, want) -> void:
	if got == want:
		pass_n += 1
		print("PASS  ", label)
	else:
		fail_n += 1
		print("FAIL  ", label, "  got=", str(got), " want=", str(want))


func _same_view(a: Dictionary, b: Dictionary) -> bool:
	return Proto.canonical(a) == Proto.canonical(b)


func _run() -> void:
	var game := GameState.new()
	check("载入铁幕 10.1", game.load_work("iron-curtain", "10.1", 411), true)
	var s = SessionScript.new()
	var sr: Dictionary = s.setup_new(game, {"a": "nato", "b": "wp"})
	check("会话初始化", bool(sr.get("ok", false)), true)
	# 模拟现代客户端：a/b 都声明 slim + delta。
	for seat in ["a", "b"]:
		s.mark_slim(seat)
		s.mark_delta(seat)
		s.note_welcome(seat, s.view_for(seat))
	check("welcome 后已记录基线", s._last_sent_views.has("a"), true)
	# 模拟一次提交后的投影：序号推进并改变一个单位位置（直接走状态与投影层，
	# 不依赖铁幕阶段命令的具体门禁）。
	var uid := ""
	for raw_uid in s.state.unit_state.keys():
		var st: Dictionary = s.state.unit_state[raw_uid]
		if str(st.get("hex", "")) != "" and not bool(st.get("eliminated", false)):
			uid = str(raw_uid)
			break
	if uid == "":
		for raw_uid in s.state.unit_defs.keys():
			uid = str(raw_uid)
			break
	check("找到承压单位", uid != "", true)
	var old_view_b: Dictionary = s.view_for("b")
	var old_seq := int(s.seq)
	s.seq = old_seq + 1
	if uid != "":
		if not s.state.unit_state.has(uid):
			s.state.unit_state[uid] = {"hex": "0101"}
		var u: Dictionary = s.state.unit_state[uid]
		u["moved"] = not bool(u.get("moved", false))
		u["mp_spent"] = float(u.get("mp_spent", 0.0)) + 1.0
		s.state.log_lines.append("delta-view 压力测试行")
	var msgs: Dictionary = s._committed_for_seats([], false)
	var msg_b: Dictionary = msgs.get("b", {})
	check("delta 席位收到 viewPatch", msg_b.has("viewPatch"), true)
	check("delta 席位不再带完整 view", msg_b.has("view"), false)
	check("patch 带 baseSeq", int(msg_b.get("baseSeq", -1)), old_seq)
	check("patch 仍带 viewStamp", str(msg_b.get("viewStamp", "")) != "", true)

	# 用真实 ClientSession 应用补丁：手工把客机放在 welcome 基线。
	var c = ClientScript.new(null, "b")
	c.seq = old_seq
	c.view = old_view_b.duplicate(true)
	c.side = str(s.seat_side("b"))
	# 模拟 app 已在 welcome 后消费过全量变化，后续补丁才应计入增量变化集合。
	c.consume_view_change()
	c._apply_committed(msg_b)
	check("应用补丁后客机序号推进", int(c.seq), old_seq + 1)
	check("应用补丁后客机视图与裁判一致",
		_same_view(c.view, s.view_for("b")), true)
	var change: Dictionary = c.consume_view_change()
	check("消费变化为增量", bool(change.get("full", true)), false)
	check("补丁记录了变化单位", (change.get("units", []) as Array).has(uid), true)

	# 连续第二笔补丁（基线再次匹配）。
	var old_view_b2: Dictionary = s.view_for("b")
	var old_seq2 := int(s.seq)
	s.seq = old_seq2 + 1
	if uid != "" and s.state.unit_state.has(uid):
		var u2: Dictionary = s.state.unit_state[uid]
		u2["moved"] = not bool(u2.get("moved", false))
	var msg_b2: Dictionary = s._committed_for_seats([], false).get("b", {})
	check("第二笔继续走补丁", msg_b2.has("viewPatch") and not msg_b2.has("view"), true)
	c._apply_committed(msg_b2)
	check("第二笔补丁后视图仍一致",
		_same_view(c.view, s.view_for("b")), true)

	# logsReset 回退全量。
	var full: Dictionary = s._committed_for_seats([], true).get("b", {})
	check("logsReset 强制全量", full.has("view") and not full.has("viewPatch"), true)

	# 错基线/错校验：不覆盖视图并记错误。
	var bad = ClientScript.new(DummyTransport.new(), "b")
	bad.seq = old_seq
	bad.view = old_view_b.duplicate(true)
	var e0 := int(bad.get("error_seq"))
	bad._apply_committed({
		"type": "committed", "seq": old_seq + 1, "baseSeq": old_seq - 1,
		"viewPatch": {"fields": {"turn": 99}}, "viewStamp": "x",
	})
	check("错基线不覆盖视图", int(bad.view.get("turn", -1)) != 99, true)
	check("错基线记错误", int(bad.get("error_seq")) > e0, true)
	var e1 := int(bad.get("error_seq"))
	bad._apply_committed({
		"type": "committed", "seq": old_seq + 1, "baseSeq": old_seq,
		"viewPatch": {"fields": {"turn": 99}}, "viewStamp": "bad",
	})
	check("错校验不覆盖视图", int(bad.view.get("turn", -1)) != 99, true)
	check("错校验记错误", int(bad.get("error_seq")) > e1, true)

	print("\nIC DELTA VIEW  PASS=%d  FAIL=%d" % [pass_n, fail_n])
	quit(0 if fail_n == 0 else 1)

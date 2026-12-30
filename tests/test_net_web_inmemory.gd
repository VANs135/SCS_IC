extends SceneTree

## 铁幕网页中继内存裁判回归：
## - 网页中继开房不创建逐笔落盘 store；
## - 每席 committed 只构造一次，带轻量 viewStamp 而不再算整份摘要；
## - 视图校验跨 JSON 序列化/解析稳定。
##
## 运行：godot --headless --path . --script tests/test_net_web_inmemory.gd

const DirectScript = preload("res://scripts/net/direct_match.gd")
const Proto = preload("res://scripts/net/protocol.gd")

var pass_n := 0
var fail_n := 0


func check(label: String, got, want) -> void:
	if got == want:
		pass_n += 1
		print("PASS  ", label)
	else:
		fail_n += 1
		print("FAIL  ", label, "  got=", got, " want=", want)


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var dir := "user://net_matches_web_inmemory_test_ic"
	var global_dir := ProjectSettings.globalize_path(dir)
	if DirAccess.dir_exists_absolute(global_dir):
		_remove_tree(global_dir)
	var mid := "m_web_mem_%d" % int(Time.get_ticks_msec())
	var made: Dictionary = DirectScript.create_relay_host("iron-curtain", "10.3", 20261228,
		{"a": "nato", "b": "wp"}, "a", dir, mid, get_root(),
		"http://127.0.0.1:1", {}, false)
	check("铁幕中继开房成功", bool(made.get("ok", false)), true)
	if not bool(made.get("ok", false)):
		print("  ", made.get("error", ""))
		_finish()
		return
	var host = made.get("host")
	var sess = host.session
	check("网页中继房主无落盘 store", sess.store == null, true)
	check("开房未创建存档目录", DirAccess.dir_exists_absolute(global_dir), false)
	var persisted: Dictionary = sess._persist()
	check("无 store 落盘为空操作", bool(persisted.get("ok", false)) and sess.store == null, true)

	var msgs: Dictionary = sess._committed_for_seats([])
	check("两席各收到一条回执", msgs.size(), 2)
	for s in ["a", "b"]:
		var msg: Dictionary = msgs.get(s, {})
		var view: Dictionary = msg.get("view", {})
		check("%s 席有本席视图" % s, not view.is_empty(), true)
		check("%s 席视图带本席 seat" % s, str(view.get("seat", "")), s)
		check("%s 席回执不重算整份视图摘要" % s, msg.has("viewDigest"), false)
		check("%s 席回执带轻量视图校验" % s,
			str(msg.get("viewStamp", "")) == Proto.view_stamp(view), true)
		var parsed_view = JSON.parse_string(JSON.stringify(view))
		check("%s 席轻量校验跨 JSON 一致" % s,
			Proto.view_stamp(parsed_view), Proto.view_stamp(view))
		check("%s 席序号一致" % s, int(msg.get("seq", -1)), int(sess.seq))
	sess._fx_buf.clear()
	sess.state.fx_event.emit("combat", {"target": "A.1.1", "roll": 7, "result": "D1"})
	var fx_msgs: Dictionary = sess._committed_for_seats([])
	var fx_list: Array = (fx_msgs.get("a", {}) as Dictionary).get("fx", [])
	check("本笔 fx_event 随 committed 下发",
		fx_list.size() == 1 and str((fx_list[0] as Dictionary).get("kind", "")) == "combat", true)
	check("两席都拿到同一笔 fx",
		((fx_msgs.get("b", {}) as Dictionary).get("fx", []) as Array).size(), 1)
	var next_msgs: Dictionary = sess._committed_for_seats([])
	check("fx 缓冲消费后清空", (next_msgs.get("a", {}) as Dictionary).has("fx"), false)
	check("仍不产生存档目录", DirAccess.dir_exists_absolute(global_dir), false)

	host.host.relay_room = ""
	host.stop()
	_finish()


func _remove_tree(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	for file in dir.get_files():
		DirAccess.remove_absolute(path.path_join(file))
	for sub in dir.get_directories():
		_remove_tree(path.path_join(sub))
	DirAccess.remove_absolute(path)


func _finish() -> void:
	print("WEB INMEMORY  PASS=%d  FAIL=%d" % [pass_n, fail_n])
	quit(0 if fail_n == 0 else 1)

extends RefCounted

## 单机续局只借用裁判的盘面序列化，不创建联机房间，不保存模型会话或控制器实例。
const Session = preload("res://scripts/net/match_session.gd")
const Manifest = preload("res://scripts/net/content_manifest.gd")
const VERSION := 1
const MAX_BYTES := 32*1024*1024
const EXTRA := ["all_log_lines","last_reinforcement","reinforcement_seq","setup_total_units"]
var prefix := "user://ic-campaign-"


static func _fields(source, keys: Array) -> Dictionary:
	var out := {}
	for k in keys:
		out[k]=source.get(k)
	return out.duplicate(true)


static func _assign(target, data: Dictionary, keys: Array) -> void:
	for k in keys:
		target.set(k,data[k])


static func _shape(target, data, keys: Array) -> bool:
	if not data is Dictionary:
		return false
	for k in keys:
		if not data.has(k) or typeof(data[k])!=typeof(target.get(k)):
			return false
	return true


static func blocked(app) -> String:
	var s: GameState = app.state
	if app._is_net() or app.game_mode not in ["PVE","SOLO"] or app.local_side!="" or s.setup_active or s.game_over:
		return "仅可在本机对局完成初始部署后保存。"
	if app._viewer_side()!=s.active_side or (app._ai_running and not app._staff_auto_running):
		return "请在本方接手后保存。"
	if app._staff_auto_running or app._formation_ai_ticking:
		return "正在托管行军，请先结束托管再保存。"
	if app._marching or app._air_mode or app._eng_mode or app._panel_blocked() or app._cstage!="" \
			or app.mode not in ["normal","move"] or app.entry_pick_open or app._selected_move_unfinished() \
			or not app._pending_choice.is_empty() or not s.bridge_pending().is_empty() or not s.retreat_loss_pending.is_empty() \
			or not s._retreat_resolution.is_empty() or not s._advance_resolution.is_empty() or not s.retreat_path_pending.is_empty() \
			or not s.overstack_pending.is_empty() or not app._staff_phase_available(s.phase):
		return "请先完成当前移动、选择或战果结算，再保存。"
	return ""


static func capture(app) -> Dictionary:
	var s: GameState = app.state
	var session := Session.new()
	session.state=s
	var dock = app.staff_dock
	var wid := str(s.profile.work_id)
	var sid := str(s.scenario.get("scenarioId",app.scenario_id))
	return {"version":VERSION,"work":wid,"scenario":sid,"mode":app.game_mode,"player":app.player_side,
		"side":s.active_side,"difficulty":app.ai_difficulty,"manifest":Manifest.build(wid,sid).digest,
		"state":session._capture_state(),"extra":_fields(s,EXTRA),"split":app._air_split_closed.duplicate(true),
		"staff":{"missions":dock.missions.duplicate(true),"receipts":dock._receipts.duplicate(true)}}


func path_for(wid: String, sid: String) -> String:
	return prefix+(wid+"|"+sid).sha256_text().left(24)+".dat"


func exists(wid: String, sid: String) -> bool:
	var path := path_for(wid,sid)
	return FileAccess.file_exists(path) or FileAccess.file_exists(path+".bak")


## 主菜单「读取存档」列表用：只解出记录头（作品/剧本/模式/回合），不重建盘面；
## 完整性校验和载入仍走 load_game。主档损坏时退回 .bak。
func info(wid: String, sid: String) -> Dictionary:
	if wid == "" or sid == "":
		return {}
	var path := path_for(wid, sid)
	var data := _read(path)
	var used := path
	if data.is_empty():
		data = _read(path + ".bak")
		used = path + ".bak"
	if data.is_empty():
		return {}
	if not data.get("work") is String or str(data.work) != wid \
			or not data.get("scenario") is String or str(data.scenario) != sid:
		return {}
	var snap = data.get("state", {})
	if not snap is Dictionary:
		return {}
	var st: Dictionary = snap
	return {
		"kind": "local", "work": wid, "scenario": sid,
		"mode": str(data.get("mode", "")),
		"player": str(data.get("player", "")),
		"difficulty": str(data.get("difficulty", "")),
		"turn": int(st.get("turn", 0)),
		"activeSide": str(st.get("active_side", "")),
		"phase": int(st.get("phase", -1)),
		"savedAt": int(FileAccess.get_modified_time(used)),
		"backup": used.ends_with(".bak"),
	}


static func _read(path: String) -> Dictionary:
	var f := FileAccess.open(path,FileAccess.READ)
	if f==null or f.get_length()<=32 or f.get_length()>MAX_BYTES+32:
		return {}
	var digest := f.get_buffer(32)
	var data := f.get_buffer(f.get_length()-32)
	if _digest(data)!=digest:
		return {}
	var record = bytes_to_var(data)
	return record if record is Dictionary else {}


static func _digest(data: PackedByteArray) -> PackedByteArray:
	var hash_ctx := HashingContext.new()
	hash_ctx.start(HashingContext.HASH_SHA256)
	hash_ctx.update(data)
	return hash_ctx.finish()


func save(app) -> String:
	var why := blocked(app)
	if not why.is_empty():
		return why
	var record := capture(app)
	var path := path_for(record.work,record.scenario)
	var data := var_to_bytes(record)
	if data.is_empty() or data.size()>MAX_BYTES:
		return "存档过大，未覆盖原档。"
	var f := FileAccess.open(path+".tmp",FileAccess.WRITE)
	if f==null:
		return "无法写入本机存档，请检查可用空间。"
	f.store_buffer(_digest(data))
	f.store_buffer(data)
	f.close()
	if _read(path+".tmp").is_empty():
		return "存档校验失败，已保留原档。"
	if FileAccess.file_exists(path) and not _read(path).is_empty():
		if DirAccess.rename_absolute(path,path+".bak")!=OK:
			return "无法备份原档，保存未完成。"
	if DirAccess.rename_absolute(path+".tmp",path)!=OK:
		return "保存未完成，请检查本机存储。"
	return ""


func load_game(wid: String, sid: String) -> Dictionary:
	var path := path_for(wid,sid)
	var data := _read(path)
	var backup := data.is_empty()
	if backup:
		data=_read(path+".bak")
	var result := restore(data,wid,sid)
	result.backup=backup
	return result


static func restore(data: Dictionary, wid: String, sid: String) -> Dictionary:
	var invalid := {"error":"存档内容不完整或版本不匹配，未启动对局。"}
	if not data.get("version") is int or data.version!=VERSION or not data.get("work") is String or data.work!=wid \
			or not data.get("scenario") is String or data.scenario!=sid \
			or data.get("mode") not in ["SOLO","PVE"] or not data.get("difficulty") is String \
			or not data.get("state") is Dictionary or not data.get("staff") is Dictionary or not data.get("split") is Dictionary:
		return invalid
	var snap: Dictionary=data.state
	if not data.get("side") is String or not data.get("player") is String or not snap.get("active_side") is String \
			or data.side!=snap.active_side or (data.mode=="PVE" and data.player!=data.side) \
			or not snap.get("rng") is Dictionary or not snap.get("unit_state") is Dictionary or not snap.get("setup") is Dictionary \
			or snap.setup.get("active",true) or snap.get("game_over",true) or not str(snap.get("seedValue","")).is_valid_int():
		return invalid
	for key in ["rng","air","initiative","weather","ammo"]:
		var pair = snap.rng.get(key)
		if not pair is Array or pair.size()!=2 or not pair.all(func(v):return str(v).is_valid_int()):
			return invalid
	if Manifest.build(wid,sid).digest!=data.get("manifest"):
		return {"error":"作品数据或规则版本与存档不符，已保留原档。"}
	var s := GameState.new()
	if not s.load_work(wid,sid,int(snap.seedValue)) or data.get("player") not in s.profile.side_ids() or data.side not in s.profile.side_ids() \
			or not _shape(s,data.get("extra"),EXTRA) or not snap.get("phase") is int or not snap.get("turn") is int:
		return invalid
	var session := Session.new()
	session.state=s
	if not _shape_dict(session._capture_state(),snap):
		return invalid
	session._restore({"state":snap})
	_assign(s,data.extra,EXTRA)
	# 已离场/被消灭的编制仍在任务 ids 里，还原后由 update_mission 自行结算。
	s.lock_undo()
	s.invalidate_zoc()
	var staff: Dictionary=data.staff
	for key in ["missions","receipts"]:
		if not staff.get(key) is Dictionary:
			return invalid
	for side in staff.missions.keys()+staff.receipts.keys():
		if side not in s.profile.side_ids() or (data.mode=="PVE" and side!=data.player):
			return invalid
	for side in staff.missions:
		if not staff.missions[side] is Dictionary:
			return invalid
		var m: Dictionary=staff.missions[side]
		if m.get("side")!=side or not m.get("ids") is Array or not m.get("points") is Array or not m.get("last") is Array \
				or not m.ids.all(func(u):return s.unit_defs.has(u) and s.unit_side(u)==side) \
				or not m.points.all(func(h):return s.hexes.has(h)):
			return invalid
	for side in staff.receipts:
		if not staff.receipts[side] is String:
			return invalid
	return {"state":s,"mode":data.mode,"player":data.player,"difficulty":data.difficulty,"split":data.split,"staff":staff}


static func _shape_dict(reference: Dictionary, saved: Dictionary) -> bool:
	for key in reference:
		if not saved.has(key) or typeof(saved[key])!=typeof(reference[key]):
			return false
	return true

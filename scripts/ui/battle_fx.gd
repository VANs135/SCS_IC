class_name BattleFx
extends Control
## 战斗/行军特效力层：挂在 BoardView 上，盖在盘面与算子之上。
## 视觉与音效按「E:\Project_SCS\美工\战斗特效_预览」验收版原样移植；
## 所有场景都由实际结算信号触发一次，播放期间不改游戏状态。

const TAU := PI * 2.0
const DUR := {
	"fire": 2.35, "arty": 4.1, "rocket": 5.4, "airstrike": 4.4,
	"shipgun": 6.6, "shatter": 1.45, "advance": 0.95, "offmap_arty": 5.2,
	"nuke": 14.2, "chem": 5.9, "landing": 6.4,
}
const AIR_TEX := {
	"il2": "res://assets/fx/aircraft/il2.png",
	"typhoon": "res://assets/fx/aircraft/typhoon.png",
}
## 冷战机型机模贴图（键前缀 "ic:"）：每型一张 512 级透明底顶视实拍级渲染图，
## 机头朝上；缺图时才退 IcAirArt 参数化绘制。
const IC_AIR_DIR := "res://assets/fx/aircraft/ic/"
## 1945 年那批活塞机沿用既有贴图。
const AIR_ERA_PROP := {"nato": "typhoon", "wp": "il2"}
const AIR_ERA_JET := {"nato": "f4", "wp": "mig21"}
## IcAirArt 里的活塞机机模键（音效仍用二战螺旋桨引擎；其余 ic: 键按喷气机配音）
const IC_PROP := ["p47", "a20", "b26", "spitfire", "typhoon", "yak3", "yak9", "la7", "il2", "pe2"]
## 两栖登陆艇贴图（写实 3D 渲染、透明底、船头朝上）：nato=钢制 LCU，wp=气垫登陆艇
const LAND_DIR := "res://assets/fx/landing/"
## 登陆表演节点（秒）：触滩 → 放跳板下船 → 算子落位 → 艇后退
const LAND_TOUCH := 2.20
const LAND_RAMP := 2.55
const LAND_DONE := 3.45
const LAND_BACK := 3.90
## 核弹投下到起爆、化学炮弹落地到药剂铺开的时间点（秒）
const NUKE_RELEASE := 0.95
const NUKE_DETONATE := 2.15
const CHEM_BURST := 1.70
const MAX_SCENES := 24

var board
var audio: BattleAudio
var _scenes: Array = []
var _pending_elim: Array = []
var _tex: Dictionary = {}
var _seq := 0
var _march: Dictionary = {}
var _march_t := 0.0
var _march_audio: Dictionary = {}
var _march_audio_t := 0.0
var _last_center := Vector2.ZERO
var _last_scale := 1.0


func setup(owner_board) -> void:
	board = owner_board
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if audio == null:
		audio = BattleAudio.new()
		audio.name = "BattleAudio"
		add_child(audio)
	set_process(false)


func reset() -> void:
	for s in _scenes:
		_cleanup_scene(s)
	_scenes.clear()
	_pending_elim.clear()
	_march.clear()
	_march_t = 0.0
	if audio != null:
		audio.stop_all()
	set_process(false)
	queue_redraw()


func _k() -> float:
	if board == null:
		return 1.0
	return clampf(board._hex_r() * board._scale() / 51.5, 0.32, 4.0)


func _r() -> float:
	if board == null:
		return 51.5
	return float(board._hex_r()) * float(board._scale())


func _hc(hx: String) -> Vector2:
	if board == null or hx == "" or not board.state.hexes.has(hx):
		return Vector2.ZERO
	return board._hex_center(hx)


func _ic_air_tex(key: String) -> Texture2D:
	var ck := "ic:" + key
	if _tex.has(ck):
		return _tex[ck]
	var path: String = IC_AIR_DIR + key + ".png"
	var t: Texture2D = load(path) if ResourceLoader.exists(path) else null
	_tex[ck] = t
	return t


## 核爆 3D 体积贴图（写实渲染、透明底）：full=成熟蘑菇云，stem=早期升腾烟柱。
static var _nuke_cache: Dictionary = {}


func _nuke_tex(kind: String) -> Texture2D:
	if _nuke_cache.has(kind):
		return _nuke_cache[kind]
	# 用烘焙好"底边羽化"的 soft 图：单次 draw_texture_rect 即可，
	# 分块绘制会在半透明云体上留下横向接缝线（贴图边缘采样被钳制）。
	var path := "res://assets/fx/nuke/cloud_%s_soft.png" % kind
	if not ResourceLoader.exists(path):
		path = "res://assets/fx/nuke/cloud_%s.png" % kind
	var t: Texture2D = load(path) if ResourceLoader.exists(path) else null
	_nuke_cache[kind] = t
	return t

## 核爆原图（未烘焙底边羽化的整张）：只取它的下半段（柱 + 柱脚尘裙）当"云身"用。
func _nuke_tex_raw(kind: String) -> Texture2D:
	var key := "raw_" + kind
	if _nuke_cache.has(key):
		return _nuke_cache[key]
	var path := "res://assets/fx/nuke/cloud_%s.png" % kind
	var t: Texture2D = load(path) if ResourceLoader.exists(path) else null
	_nuke_cache[key] = t
	return t


## 核/化盘面残留贴图（写实航拍顶视、透明底）：
##   scorch_ground = 核爆焦土（弹坑 + 放射冲刷痕 + 炭块灰烬），gas_haze = 毒气气团（颗粒雾体）。
## 残留层用贴图而非纯程序化圆形，才不会读成"地图上贴了块色板"。
static var _mark_cache: Dictionary = {}


func _mark_tex(key: String) -> Texture2D:
	if _mark_cache.has(key):
		return _mark_cache[key]
	var path := "res://assets/fx/nuke/%s.png" % key
	var t: Texture2D = load(path) if ResourceLoader.exists(path) else null
	_mark_cache[key] = t
	return t


## 登陆艇贴图（写实 3D 渲染、透明底、船头朝上）。
static var _land_cache: Dictionary = {}


func _land_tex(key: String) -> Texture2D:
	if _land_cache.has(key):
		return _land_cache[key]
	var path: String = LAND_DIR + key + ".png"
	var t: Texture2D = load(path) if ResourceLoader.exists(path) else null
	_land_cache[key] = t
	return t


func _air_tex(key: String) -> Texture2D:
	if _tex.has(key):
		return _tex[key]
	var path: String = AIR_TEX.get(key, "")
	var t: Texture2D = load(path) if path != "" and ResourceLoader.exists(path) else null
	_tex[key] = t
	return t


func _unit_tex(uid: String) -> Texture2D:
	if board != null and uid != "":
		return board._unit_texture(uid)
	return null


# ---------------------------------------------------------------- 触发入口
## 战后挺进：算子贴图从原格滑入目标格，带扬尘、速度线和落点冲击环。
func trigger_advance(payload: Dictionary) -> void:
	var uid := str(payload.get("uid", ""))
	var to_hx := str(payload.get("to", ""))
	var from_hx := str(payload.get("from", ""))
	if board == null or uid == "" or from_hx == "" or to_hx == "":
		return
	if not board.state.hexes.has(from_hx) or not board.state.hexes.has(to_hx):
		return
	# 同一单位多格连续挺进时依次播放。
	var delay := 0.0
	for sc in _scenes:
		if str(sc.get("kind", "")) == "advance" and str(sc.get("uid", "")) == uid \
				and str(sc.get("hx", "")) == from_hx:
			delay = maxf(delay, float(sc.get("delay", 0.0)) + ADV_TRAVEL)
	_add_scene("advance", {"hx": to_hx, "from_hx": from_hx, "uid": uid,
		"delay": delay, "hide_until": ADV_TRAVEL, "cat": _march_category(uid)})


const ADV_TRAVEL := 0.56


func on_march_start(uid: String, path: Array) -> void:
	_stop_march_audio()
	var cat0: String = _march_category(uid)
	_march = {"uid": uid, "path": path.duplicate(), "cat": cat0, "cued": {}, "horn2": false}
	_march_t = 0.0
	# 步兵脚步持续循环到行军结束；舰船/自行车保留固定时长给两声笛/两短铃。
	_march_audio = {"cat": cat0, "cued": {}, "dur": 4.9 if cat0 == "ship" else (0.85 if cat0 == "bike" else (60.0 if cat0 == "inf" else 0.45))}
	_march_audio_t = 0.0
	if board != null and board.state != null and board.state.is_alive(uid):
		var mh := str(board.state.unit_state[uid].get("hex", ""))
		if mh != "":
			_last_center = _hc(mh)
	var cat: String = _march.get("cat", "inf")
	if cat == "ship":
		audio.start_loop("march", 32, 0.55)
	elif cat == "bike":
		audio.start_loop("march", 4, 0.78)
	elif cat == "tank":
		audio.start_loop("march_eng", 5, 0.60)
		audio.start_loop("march_trk", 6, 0.80)
	else:
		# 纯军靴走路循环，随行军持续播放。
		audio.start_loop("march", 35, 0.95)
	_ensure_process()


func on_march_end() -> void:
	# 视觉行军立即收束；声音保留一小段尾音，避免短程移动只响一瞬就断掉（舰船两声笛/车铃两短声）。
	if not _march.is_empty():
		_march.clear()
		_march_t = 0.0
	if not _march_audio.is_empty() and str(_march_audio.get("cat", "")) == "inf":
		# 至少让一次迈步完整响完，长距离行军则走完后再收尾淡出。
		_march_audio["dur"] = maxf(_march_audio_t + 0.14, 0.85)
	if board != null and board.state != null:
		_draw_queue_restart()
	queue_redraw()


func _draw_queue_restart() -> void:
	if board != null:
		board.queue_redraw()


func _stop_march_audio(fade: float = 0.0) -> void:
	_march_audio.clear()
	_march_audio_t = 0.0
	if audio == null:
		return
	audio.stop_loop("march", fade)
	audio.stop_loop("march_eng", fade)
	audio.stop_loop("march_trk", fade)


func _march_category(uid: String) -> String:
	if board == null or board.state == null:
		return "inf"
	var cls := str(board.state.unit_class(uid))
	if cls == "ship":
		return "ship"
	var def: Dictionary = board.state.unit_def(uid)
	var text := (str(def.get("name", "")) + " " + str(def.get("type", "")) + " " + str(def.get("kind", ""))).to_lower()
	if def.get("bicycle", false) or text.contains("bicycl") or text.contains("bike") or text.contains("radfahr") or text.contains("自行车"):
		return "bike"
	var caps: Dictionary = def.get("capabilities", {}) if def.get("capabilities", {}) is Dictionary else {}
	var caps_arr: Array = def.get("capabilities", []) if def.get("capabilities", []) is Array else []
	if cls in ["armor", "recon_armor", "tank", "train", "transport"] or cls.contains("armor") or cls.contains("motor") or cls.contains("mechan") or text.contains("tank") or text.contains("panzer") or text.contains("sherman") or text.contains("motor") or bool(caps.get("motorized", false)) or bool(def.get("motorized", false)) or bool(def.get("mechanized", false)):
		return "tank"
	# 装甲车/侦察车归 recon 类：机械化侦察（可进击或 MA≥12）按车辆引擎，徒步侦察仍保留军靴脚步。
	if cls == "recon" and (caps_arr.has("exploit_capable") or int(def.get("movement", 0)) >= 12):
		return "tank"
	return "inf"


func trigger_combat(payload: Dictionary) -> void:
	var target := str(payload.get("target", ""))
	if target == "":
		return
	var ids: Array = payload.get("attacker_ids", [])
	if ids.is_empty():
		ids = payload.get("attackers", [])
	var from_hexes: Array = []
	var lead := ""
	for uid in ids:
		if not board.state.is_alive(str(uid)):
			continue
		var hx := str(board.state.unit_state[uid].get("hex", ""))
		if hx == "" or not board.state.hexes.has(hx):
			continue
		if lead == "":
			lead = hx
		if not from_hexes.has(hx):
			from_hexes.append(hx)
	_add_scene("fire", {"hx": target, "from_hx": lead, "from_hexes": from_hexes, "payload": payload})


func trigger_barrage(payload: Dictionary) -> void:
	var uid := str(payload.get("uid", ""))
	var target := str(payload.get("target", ""))
	var offmap := bool(payload.get("offmap", false))
	if target == "" or board == null or (not offmap and not board.state.is_alive(uid)):
		return
	if offmap:
		# 场外炮兵：炮台不在盘上，统一从地图左侧边缘的炮兵阵地开火。
		var osc := _add_scene("offmap_arty", {"hx": target, "uid": uid, "payload": payload,
			"group": str(payload.get("group", "")), "side": str(payload.get("side", ""))})
		if not _pending_elim.is_empty():
			_flush_elim(target, _impact_at(osc), false)
		return
	var def: Dictionary = board.state.unit_def(uid)
	var cls := str(board.state.unit_class(uid))
	var name_l := str(def.get("name", "")).to_lower()
	var from_hx := str(board.state.unit_state[uid].get("hex", ""))
	var kind := "arty"
	if cls == "ship":
		kind = "shipgun"
	elif name_l.contains("rocket") or name_l.contains("nebel") or name_l.contains("rkt"):
		kind = "rocket"
	var sc := _add_scene(kind, {"hx": target, "from_hx": from_hx, "uid": uid, "payload": payload})
	if not _pending_elim.is_empty():
		_flush_elim(target, _impact_at(sc), false)


func trigger_air(payload: Dictionary) -> void:
	var target := str(payload.get("target", ""))
	if target == "":
		return
	var side := str(payload.get("side", ""))
	var res: Dictionary = payload.get("result", {}) if payload.get("result", {}) is Dictionary else {}
	var breakdown := bool(res.get("breakdown", false))
	var plane := _air_plane_key(payload, side)
	var asc := _add_scene("airstrike", {"hx": target, "payload": payload, "plane": plane, "breakdown": breakdown})
	if not _pending_elim.is_empty():
		_flush_elim(target, _impact_at(asc), false)


## 空袭机模：payload 带 model（单位型号名）时按型号画；
## 没带就按年代退：1945 活塞机 / 冷战喷气机，再按阵营取默认机型。
func _air_plane_key(payload: Dictionary, side: String) -> String:
	var model := str(payload.get("model", ""))
	var era := int(payload.get("era", 0))
	if model != "":
		return "ic:" + IcAirArt.key_for(model)
	if era > 0 and era <= 1945:
		return str(AIR_ERA_PROP.get(side, "il2"))
	return "ic:" + str(AIR_ERA_JET.get(side, "mig21"))


## 核投送机影：7.5 的核标记不挂在任何空军算子上，所以这里不带具体型号时
## 只画一架不冒充计数器的通用重轰（按阵营分涂装）；带 model 时照型号画。
func _nuke_plane_key(payload: Dictionary, side: String) -> String:
	var model := str(payload.get("model", ""))
	if model != "":
		return "ic:" + IcAirArt.key_for(model)
	return "ic:" + ("bomber_wp" if side == "wp" else "bomber_nato")


## 7.5b 核打击：轰炸机投弹 → 白光闪 → 冲击波 → 蘑菇云升起 → 地面焦痕。
func trigger_nuke(payload: Dictionary) -> void:
	var target := str(payload.get("target", payload.get("hx", "")))
	if target == "" or board == null or not board.state.hexes.has(target):
		return
	var side := str(payload.get("side", ""))
	var plane := _nuke_plane_key(payload, side)
	var sc := _add_scene("nuke", {"hx": target, "payload": payload, "plane": plane})
	if not _pending_elim.is_empty():
		_flush_elim(target, _impact_at(sc), false)


## 7.5c 化学武器：毒气炮弹落在格内，弹着后药剂铺开、沿格边向邻格扩散并滞留。
func trigger_chem(payload: Dictionary) -> void:
	var target := str(payload.get("target", payload.get("hx", "")))
	if target == "" or board == null or not board.state.hexes.has(target):
		return
	var sc := _add_scene("chem", {"hx": target, "payload": payload})
	if not _pending_elim.is_empty():
		_flush_elim(target, _impact_at(sc), false)


## 7.6c 两栖登陆：登陆艇自海面驶入沿海格、触滩、放艏跳板，算子下船落格，艇再退回海中。
## 只做 seven 表现层：格与单位的落位由 landings.land() 当场完成，动画只负责"看着像从海上来的"。
func trigger_landing(payload: Dictionary) -> void:
	var hx := str(payload.get("hx", ""))
	var uid := str(payload.get("uid", ""))
	if board == null or hx == "" or not board.state.hexes.has(hx):
		return
	# 7.6b 空降另有伞降表现，这里只管两栖。
	if str(payload.get("kind", "amp")) != "amp":
		return
	if uid != "" and not board.state.unit_state.has(uid):
		return
	var side := str(payload.get("side", ""))
	var dir := _landing_dir(hx)
	var craft := "hover_wp" if side == "wp" else "lcu_nato"
	# 同一格连续登陆时依次排开，两条艇不叠在一起。
	var delay := 0.0
	for sc in _scenes:
		if str(sc.get("kind", "")) == "landing" and str(sc.get("hx", "")) == hx:
			delay = maxf(delay, float(sc.get("delay", 0.0)) + 1.15)
	_add_scene("landing", {"hx": hx, "uid": uid, "side": side, "craft": craft, "dir": dir,
		"delay": delay, "hide_uid": uid, "hide_until": LAND_DONE,
		"cat": _march_category(uid) if uid != "" else "inf",
		"name": str(payload.get("name", ""))})


## 海在哪边：取该格所有 Ocean 邻格的合成方向；没有 Ocean 邻格（旧地图没标 natural）
## 才退回「从屏幕中心朝外」，绝不因为查不到海就不播动画。
func _landing_dir(hx: String) -> Vector2:
	var C := _hc(hx)
	if C == Vector2.ZERO:
		return Vector2.DOWN
	var h: Dictionary = board.state.hexes.get(hx, {})
	var sum := Vector2.ZERO
	var n := 0
	for k in h.get("nb", []):
		var nk := str(k)
		if not board.state.hexes.has(nk):
			continue
		if str(board.state.hexes[nk].get("natural", "")) != "Ocean":
			continue
		var d: Vector2 = _hc(nk) - C
		if d.length() < 0.001:
			continue
		sum += d.normalized()
		n += 1
	if n > 0 and sum.length() > 0.05:
		return sum.normalized()
	var out: Vector2 = C - board.size * 0.5
	if out.length() < 0.001:
		return Vector2.DOWN
	return out.normalized()


func _flush_elim(hx: String, delay: float, flush_all: bool) -> void:
	var keep: Array = []
	for e in _pending_elim:
		if flush_all or str(e.get("hex", "")) == hx:
			_add_scene("shatter", {"hx": str(e.get("hex", "")), "uid": str(e.get("uid", "")),
				"side": str(e.get("side", "")), "payload": e, "delay": delay})
		else:
			keep.append(e)
	_pending_elim = keep


func trigger_eliminated(payload: Dictionary) -> void:
	var hx := str(payload.get("hex", ""))
	if hx == "" or board == null or not board.state.hexes.has(hx):
		return
	var cause := str(payload.get("cause", ""))
	if cause == "barrage" or cause == "air_strike":
		_pending_elim.append(payload.duplicate())
		if _pending_elim.size() > 24:
			_pending_elim.pop_front()
		return
	# 默认立即破裂：己方进攻单位的损失发生在自己的格子里，没有落在它头上的动画，
	# 必须马上播放；只有己方格上确实有正在播放的打击动画时，才等到弹着瞬间。
	var delay := 0.0
	for sc in _scenes:
		if str(sc.get("hx", "")) != hx or str(sc.get("kind", "")) == "shatter":
			continue
		# 进攻方自身损失（即使同格交火）不等待对方格上的开火动画，立即破裂。
		if str(sc.get("kind", "")) == "fire":
			var pl: Dictionary = sc.get("payload", {}) if sc.get("payload", {}) is Dictionary else {}
			var atk_ids: Array = pl.get("attacker_ids", []) if pl.get("attacker_ids", []) is Array else []
			if atk_ids.has(str(payload.get("uid", ""))):
				delay = 0.0
				break
		# 按该场景当前进度计算距离命中还有多久，避免场景已过半还从头等一遍。
		delay = maxf(0.0, float(sc.get("delay", 0.0)) + _impact_at(sc) - float(sc.get("t", 0.0)))
		break
	_add_scene("shatter", {"hx": hx, "uid": str(payload.get("uid", "")),
		"side": str(payload.get("side", "")), "payload": payload, "delay": delay})


## 场景动画真正打到目标格内算子上的相对时刻（秒，从该场景开始播放算起）。
func _impact_at(s: Dictionary) -> float:
	if s.is_empty():
		return 0.0
	var kind := str(s.get("kind", ""))
	match kind:
		"fire": return 0.36
		"arty": return 1.60
		"offmap_arty": return 1.60
		"rocket": return 1.82
		"shipgun": return 2.25
		"nuke": return NUKE_DETONATE
		"chem": return CHEM_BURST
		"airstrike":
			return _air_scene_impact(s)
	return 0.0


func _air_scene_impact(s: Dictionary) -> float:
	_build_air(s)
	var best := 0.0
	var has := false
	for it in s.get("impacts", []):
		var at := float((it as Dictionary).get("at", 0.0))
		if not has or at < best:
			best = at
			has = true
	if has:
		return best
	# 拆分空袭等纯扫射场景：按第一发扫射命中时刻。
	for st in s.get("strafes", []):
		var d: Dictionary = st
		var hit := float(d.get("at", 0.0)) + float(d.get("flight", 0.09))
		if not has or hit < best:
			best = hit
			has = true
	return best


func _add_scene(kind: String, extra: Dictionary) -> Dictionary:
	if board == null:
		return {}
	_seq += 1
	var s := {
		"id": _seq, "kind": kind, "t": 0.0, "dur": float(DUR.get(kind, 5.0)),
		"delay": float(extra.get("delay", 0.0)), "cued": {}, "loops": [],
		"seed": 100 + _seq * 13,
	}
	s.merge(extra, true)
	if _scenes.size() >= MAX_SCENES:
		var old: Dictionary = _scenes.pop_front()
		_cleanup_scene(old)
	_scenes.append(s)
	_ensure_process()
	queue_redraw()
	if board != null:
		board.queue_redraw()
	return s


func _cleanup_scene(s: Dictionary) -> void:
	for key in s.get("loops", []):
		audio.stop_loop(str(key))


func _ensure_process() -> void:
	set_process(not _scenes.is_empty() or not _march.is_empty())


func is_hex_hidden(hx: String) -> bool:
	for s in _scenes:
		if str(s.get("hide_hx", "")) == hx and float(s.get("t", 0.0)) < float(s.get("hide_until", 0.0)):
			return true
	return false


## 挺进动画期间，目标格上的该算子由动画层接管，直到滑入落位再显示真算子。
func is_unit_hidden(uid: String, hx: String) -> bool:
	for s in _scenes:
		var kd := str(s.get("kind", ""))
		if kd != "advance" and kd != "landing":
			continue
		if str(s.get("uid", "")) != uid and str(s.get("hide_uid", "")) != uid:
			continue
		if str(s.get("hx", "")) != hx:
			continue
		if float(s.get("t", 0.0)) < float(s.get("hide_until", 0.0)):
			return true
	return false


## 核/化打击后，目标格若还有单位活着，整格算子跟着地面一起抖（盘面绘制时叠加的位移）。
func unit_offset(hx: String) -> Vector2:
	if _scenes.is_empty() or hx == "" or board == null:
		return Vector2.ZERO
	for s in _scenes:
		var kind := str(s.get("kind", ""))
		var base := 0.0
		if kind == "nuke":
			base = NUKE_DETONATE
		elif kind == "chem":
			base = CHEM_BURST
		else:
			continue
		if str(s.get("hx", "")) != hx:
			continue
		var age := float(s.get("t", 0.0)) - base
		if age < 0.0 or age > 2.6:
			continue
		if not board.state.hexes.has(hx):
			continue
		# 本格已经没有任何存活单位（全被消灭）就不用抖，交给破碎动画。
		if board.state.hex_units(hx).is_empty():
			continue
		var amp: float = _r() * 0.085 * exp(-age * 2.4) * (1.0 - exp(-age * 60.0))
		var ph := float(int(s["seed"])) * 0.7
		return Vector2(sin(age * 46.0 + ph) + 0.4 * sin(age * 79.0),
			cos(age * 39.0 + ph) * 0.75) * amp
	return Vector2.ZERO


func _process(delta: float) -> void:
	var i := _scenes.size() - 1
	while i >= 0:
		var s: Dictionary = _scenes[i]
		if float(s["delay"]) > 0.0:
			s["delay"] = float(s["delay"]) - delta
			i -= 1
			continue
		s["t"] = float(s["t"]) + delta
		_run_cues(s)
		if float(s["t"]) >= float(s["dur"]):
			_cleanup_scene(s)
			_scenes.remove_at(i)
		i -= 1
	if not _march.is_empty():
		_march_t += delta
	if not _march_audio.is_empty():
		_march_audio_t += delta
		_run_march_cues()
		if _march_audio_t >= float(_march_audio.get("dur", 0.45)):
			_stop_march_audio(0.16 if str(_march_audio.get("cat", "")) == "inf" else 0.0)
	var active: bool = not _scenes.is_empty() or not _march.is_empty() or not _march_audio.is_empty()
	set_process(active)
	queue_redraw()
	if board != null:
		board.queue_redraw()


func _run_cues(s: Dictionary) -> void:
	if float(s["delay"]) > 0.0:
		return
	var cues: Array = _cues_for(str(s["kind"]), s)
	var t := float(s["t"])
	for idx in cues.size():
		if s["cued"].has(idx):
			continue
		var c: Dictionary = cues[idx]
		var at := float(c.get("t", 0.0))
		if t >= at:
			s["cued"][idx] = true
			if bool(c.get("loop", false)):
				var key := "%d:%d" % [int(s["id"]), idx]
				audio.start_loop(key, int(c["n"]), float(c.get("vol", 1.0)), float(c.get("mix", 1.0)))
				s["loops"].append(key)
				var stop_at := float(c.get("stop", float(s["dur"]) - 0.1))
				s["cued"]["stop_%d" % idx] = stop_at
				s["cued"]["key_%d" % idx] = key
			else:
				audio.play(int(c["n"]), float(c.get("vol", 1.0)), float(c.get("pitch", 1.0)), float(c.get("mix", 1.0)))
		if s["cued"].has("stop_%d" % idx) and t >= float(s["cued"]["stop_%d" % idx]):
			var key2 := str(s["cued"]["key_%d" % idx])
			if s["cued"].has("stopped_%d" % idx):
				continue
			s["cued"]["stopped_%d" % idx] = true
			audio.stop_loop(key2)


func _run_march_cues() -> void:
	if _march_audio.is_empty():
		return
	var cat: String = _march_audio.get("cat", "inf")
	var cued: Dictionary = _march_audio.get("cued", {})
	var t: float = _march_audio_t
	if cat == "ship":
		if not cued.has("horn1") and t >= 0.10:
			cued["horn1"] = true
			audio.play(33, 0.95, 1.0, 1.25)
		if not cued.has("horn2") and t >= 2.15:
			cued["horn2"] = true
			audio.play(33, 0.85, 0.97, 1.1)
	_march_audio["cued"] = cued


func _cues_for(kind: String, s: Dictionary) -> Array:
	match kind:
		"fire": return [{"t": 0.14, "n": 7, "vol": 0.95}]
		"arty": return [{"t": 0.0, "n": 8, "vol": 0.95}, {"t": 0.46, "n": 9, "vol": 0.7}, {"t": 1.56, "n": 10, "vol": 0.95}]
		"advance":
			# 挺进音效按兵种区分：步兵军靴小跑；坦克装甲引擎轰鸣一次成型的推进声。
			var acat := str(s.get("cat", "inf"))
			if acat == "tank":
				return [{"t": 0.0, "n": 36, "vol": 0.95}]
			if acat == "inf" or acat == "bike":
				return [{"t": 0.0, "n": 35, "vol": 1.0, "loop": true, "stop": 0.66}]
			return []
		"offmap_arty":
			var olane := _offmap_lane_info(s)
			var ostag := float(olane.x) * 0.09
			var ocount := float(olane.y)
			return [{"t": 0.05 + ostag, "n": 8, "vol": 0.86 / sqrt(ocount)}, {"t": 0.26 + ostag, "n": 8, "vol": 0.92 / sqrt(ocount), "pitch": 1.04},
				{"t": 0.47 + ostag, "n": 8, "vol": 0.88 / sqrt(ocount), "pitch": 0.96}, {"t": 0.42 + ostag, "n": 9, "vol": 0.62},
				{"t": 1.60, "n": 10, "vol": 0.9 / sqrt(ocount)}, {"t": 1.81, "n": 10, "vol": 0.84 / sqrt(ocount)}, {"t": 2.02, "n": 10, "vol": 0.88 / sqrt(ocount)}]
		"rocket": return [{"t": 0.12, "n": 16, "vol": 0.95}, {"t": 0.55, "n": 17, "vol": 0.78},
			{"t": 1.82, "n": 18, "vol": 0.9}, {"t": 2.2, "n": 18, "vol": 0.72}, {"t": 2.52, "n": 18, "vol": 0.82}, {"t": 2.84, "n": 18, "vol": 0.7}]
		"airstrike":
			var plane2 := str(s.get("plane", ""))
			var jet := plane2.begins_with("ic:") and not IC_PROP.has(plane2.substr(3))
			if jet:
				# 喷气机：涡轮掠过 + 机炮连射 + 航弹
				var jc: Array = [{"t": 0.06, "n": 41, "vol": 0.92},
					{"t": 0.86, "n": 42, "vol": 0.66, "pitch": 1.06}]
				if not bool(s.get("breakdown", false)):
					jc.append({"t": 1.18, "n": 13, "vol": 0.68})
					jc.append({"t": 2.34, "n": 14, "vol": 0.92})
				return jc
			var eng_n := 25 if plane2 == "il2" or plane2 == "ic:il2" else 24
			var acues: Array = [{"t": 0.10, "n": eng_n, "vol": 0.9},
				{"t": 0.93, "n": 12, "vol": 0.62, "pitch": 1.08}]
			if not bool(s.get("breakdown", false)):
				acues.append({"t": 1.20, "n": 13, "vol": 0.72})
				acues.append({"t": 2.36, "n": 14, "vol": 0.92})
			return acues
		"nuke": return [{"t": 0.10, "n": 41, "vol": 0.85}, {"t": 0.55, "n": 15, "vol": 0.55},
			{"t": NUKE_RELEASE + 0.10, "n": 13, "vol": 0.8, "pitch": 0.72},
			{"t": NUKE_DETONATE, "n": 38, "vol": 1.0, "mix": 1.2},
			{"t": NUKE_DETONATE + 0.45, "n": 39, "vol": 0.95, "mix": 1.25}]
		"chem": return [{"t": 0.30, "n": 9, "vol": 0.62, "pitch": 0.92},
			{"t": CHEM_BURST, "n": 40, "vol": 0.95}, {"t": CHEM_BURST + 0.12, "n": 10, "vol": 0.42, "pitch": 1.2}]
		"shipgun": return [{"t": 0.5, "n": 34, "vol": 0.95, "mix": 1.15}, {"t": 1.15, "n": 20, "vol": 0.55}, {"t": 1.7, "n": 20, "vol": 0.52},
			{"t": 2.25, "n": 21, "vol": 0.74}, {"t": 2.57, "n": 21, "vol": 0.68}, {"t": 2.89, "n": 21, "vol": 0.74}, {"t": 3.21, "n": 21, "vol": 0.68}]
		"shatter": return [{"t": 0.0, "n": 10, "vol": 0.42, "pitch": 1.18, "mix": 0.8}]
		"landing":
			# 海面尾流（艇一直在水里推）→ 触滩刹车 → 下船（步兵军靴 / 装甲引擎）
			var lc: Array = [{"t": 0.10, "n": 32, "vol": 0.58, "loop": true, "stop": LAND_BACK + 0.55},
				{"t": LAND_TOUCH - 0.04, "n": 37, "vol": 0.66, "pitch": 1.05}]
			if str(s.get("cat", "inf")) == "tank":
				lc.append({"t": LAND_RAMP + 0.06, "n": 36, "vol": 0.8})
			else:
				lc.append({"t": LAND_RAMP + 0.04, "n": 35, "vol": 0.82, "loop": true,
					"stop": LAND_RAMP + 0.95})
			return lc
	return []


# ---------------------------------------------------------------- 绘制入口
func _draw() -> void:
	if board == null:
		return
	# 核/化标记的盘面残留不在这里画：那是地形，由 board 在算子之前调 paint_ground_marks()。
	for s in _scenes:
		if float(s.get("delay", 0.0)) > 0.0 or str(s.get("kind", "")) == "shatter":
			continue
		_draw_scene(s, float(s["t"]))
	for s in _scenes:
		if float(s.get("delay", 0.0)) > 0.0 or str(s.get("kind", "")) != "shatter":
			continue
		_draw_scene(s, float(s["t"]))
	if not _march.is_empty():
		_draw_march_ambient(_march_t)


# ---------------------------------------------------------------- 核/化标记的盘面残留
## 核打击格永久留焦痕（IC 的核标记不撤），化学格在整个战争回合内保持毒雾。
## 这两层是"地形"，必须压在算子下面：由 board 在画完地图、画算子之前调用
## paint_ground_marks()，直接往 board 自己的 canvas item 里追加绘制命令，
## 所以不会盖住算子、堆叠数与格号。
func paint_ground_marks(canvas: RID) -> void:
	var st = board.state
	if st == null or st.profile == null:
		return
	var mun = st.profile.munitions
	if mun == null:
		return
	# 正在播核/化动画的格，标记留给动画自己画，免得焦痕/毒雾抢在起爆前露出来
	var busy := {}
	for s in _scenes:
		var kd := str(s.get("kind", ""))
		if kd == "nuke" or kd == "chem":
			if s.has("t") and float(s["t"]) < DUR.get(kd, 1.0) + 0.2:
				busy[str(s.get("hx", ""))] = true
	var now := Time.get_ticks_msec() / 1000.0
	var r: float = _r()
	for hx in mun.nuke.keys():
		var key := str(hx)
		if not st.hexes.has(key) or busy.has(key):
			continue
		_paint_nuke_scar(canvas, _hc(key), r, now, key)
	for hx2 in mun.chem.keys():
		var key2 := str(hx2)
		if not st.hexes.has(key2) or busy.has(key2):
			continue
		_paint_chem_residue(canvas, _hc(key2), r, now, key2)


## 格号哈希出的固定角度/相位：同一格每帧一致，相邻格又各不相同。
func _mark_seed(key: String) -> float:
	return float(absi(key.hash()) % 10000) / 10000.0


# --- RenderingServer 直绘小工具（与 draw_* 等价，但可指定目标 canvas item） ---
func _rs_tex(canvas: RID, tex: Texture2D, center: Vector2, size: float, rot: float, mir: float,
		col: Color) -> void:
	if tex == null or size <= 0.8:
		return
	RenderingServer.canvas_item_add_set_transform(canvas,
		Transform2D(rot, Vector2(mir, 1.0), 0.0, center))
	RenderingServer.canvas_item_add_texture_rect(canvas,
		Rect2(Vector2(-size * 0.5, -size * 0.5), Vector2(size, size)), tex.get_rid(), false, col)
	RenderingServer.canvas_item_add_set_transform(canvas, Transform2D.IDENTITY)


func _rs_hex(canvas: RID, C: Vector2, r: float, col: Color) -> void:
	var pts := HexGrid.hex_corners(C, r)
	var cols := PackedColorArray()
	for i in pts.size():
		cols.append(col)
	RenderingServer.canvas_item_add_polygon(canvas, pts, cols)


func _rs_line(canvas: RID, a: Vector2, b: Vector2, col: Color, w: float) -> void:
	RenderingServer.canvas_item_add_line(canvas, a, b, col, maxf(1.0, w), true)


func _rs_soft(canvas: RID, tex: Texture2D, pos: Vector2, rad: float, col: Color) -> void:
	if tex == null or rad <= 0.6:
		return
	RenderingServer.canvas_item_add_texture_rect(canvas,
		Rect2(pos - Vector2(rad, rad), Vector2(rad, rad) * 2.0), tex.get_rid(), false, col)


## 核爆地表创伤（常驻）：写实焦土贴图（已按六角格裁形）+ 格内焦底 + 冲刷痕 + 炭块灰烬 + 余烬微光。
func _paint_nuke_scar(canvas: RID, C: Vector2, r: float, now: float, key: String) -> void:
	var sd := _mark_seed(key)
	# 贴图已按尖顶六角格裁形：旋转只能取 60° 的整数倍，否则会和盘面格边错开；
	# 再配合左右镜像，让相邻格不至于长成一模一样。
	var ang := float(roundi(sd * 6.0)) / 6.0 * TAU
	var mir := 1.0 if sd < 0.5 else -1.0
	var puff: Texture2D = _puff_tex()
	# 1) 写实焦土贴图：与格子 1:1 铺满（六角形贴图直接对齐格边）
	_rs_tex(canvas, _mark_tex("scorch_ground"), C, r * 2.02, ang, mir, Color(1.04, 0.99, 0.94, 0.96))
	# 2) 不再铺六边形压底色：贴图已按格裁形，多一层多边形会在格边留下可见的六角描边
	# 3) 放射状冲刷痕：只作肌理补充，别盖过贴图
	for i in 9:
		var a := float(i) / 9.0 * TAU + sd * TAU + float(i % 4) * 0.17
		var p0: Vector2 = C + Vector2.from_angle(a) * r * (0.22 + 0.06 * float(i % 3))
		var p1: Vector2 = C + Vector2.from_angle(a) * r * (0.66 + 0.14 * float(i % 2))
		_rs_line(canvas, p0, p1, Color(0.05, 0.045, 0.035, 0.20), maxf(1.8, r * 0.07))
	# 4) 冲击波压边：沿六角格边压一圈暗痕（不是圆环），格与格之间才接得上
	var rim := HexGrid.hex_corners(C, r * 0.968)
	for i in 6:
		_rs_line(canvas, rim[i], rim[(i + 1) % 6], Color(0.16, 0.135, 0.10, 0.30), maxf(1.6, r * 0.05))
	# 5) 炭块与浮灰：外圈碎块、内圈灰烬，位置由格号决定，不会每帧跳动
	for i in 22:
		var a2 := float(i) * 2.39996 + sd * TAU
		var rr := r * (0.34 + 0.58 * absf(sin(float(i) * 1.7 + sd * 6.0)))
		var p: Vector2 = C + Vector2(cos(a2) * rr, sin(a2) * rr * 0.92)
		if i % 3 == 0:
			_rs_soft(canvas, puff, p, r * (0.055 + 0.03 * float(i % 4)), Color(0.05, 0.045, 0.035, 0.34))
		elif i % 3 == 1:
			_rs_soft(canvas, puff, p, r * (0.055 + 0.022 * float(i % 3)), Color(0.42, 0.38, 0.31, 0.14))
		else:
			_rs_soft(canvas, puff, p, r * 0.04, Color(0.11, 0.09, 0.07, 0.22))
	# 6) 余烬微光：爆心附近两三处暗红余烬缓慢明灭（每格相位不同）
	for i in 3:
		var a3 := float(i) * 2.39996 + sd * 7.0
		var pr: Vector2 = C + Vector2.from_angle(a3) * r * (0.10 + 0.26 * float(i) / 3.0)
		var fl := 0.5 + 0.5 * sin(now * (1.1 + 0.35 * float(i)) + sd * 9.0 + float(i) * 2.1)
		_rs_soft(canvas, puff, pr, r * (0.09 + 0.05 * float(i)), Color(0.62, 0.24, 0.07, 0.10 + 0.14 * fl))
	# 7) 残余辐射的极淡脉动（把"核"和普通焦土区分开）
	var pulse := 0.5 + 0.5 * sin(now * 1.4 + sd * TAU)
	_rs_soft(canvas, puff, C, r * 0.95, Color(0.52, 0.40, 0.14, 0.05 + 0.05 * pulse))


## 化学残留（常驻）：写实毒气气团贴图（六角格裁形）两层叠厚 + 边缘雾缕 + 格内淡黄绿染色。
func _paint_chem_residue(canvas: RID, C: Vector2, r: float, now: float, key: String) -> void:
	var sd := _mark_seed(key)
	var ph := sd * TAU
	# 气团贴图已按六角格裁形：只做轻微呼吸，漂移交给雾缕与内层，免得格边错位。
	var breath := 1.0 + 0.03 * sin(now * 0.55 + ph)
	# 1) 格内染色：淡黄绿底，先把这一格标出来
	_rs_hex(canvas, C, r * 0.985, Color(0.34, 0.38, 0.14, 0.10))
	_rs_hex(canvas, C, r * 0.80, Color(0.30, 0.34, 0.12, 0.08))
	var t := _mark_tex("gas_haze")
	if t != null:
		var ang := float(roundi(sd * 6.0)) / 6.0 * TAU
		var mir := 1.0 if sd < 0.5 else -1.0
		# 2) 主气团：贴图自带一点外溢，浓在格心、淡在格边
		_rs_tex(canvas, t, C, r * 2.10 * breath, ang, mir, Color(1.00, 1.04, 0.82, 0.80))
		# 3) 内层气团：略小、慢速起伏偏移，叠出翻滚的厚度（不是单层透明）
		var sz2 := r * 1.36 * (1.0 + 0.05 * sin(now * 0.42 + ph * 1.3))
		var wob := Vector2(cos(now * 0.19 + ph), sin(now * 0.23 + ph * 1.7)) * r * 0.05
		_rs_tex(canvas, t, C + wob, sz2, ang + TAU / 6.0, mir, Color(0.92, 1.00, 0.66, 0.46))
	# 4) 边缘雾缕：写实烟团贴图向外挂几缕，气团才有"泄出去"的边缘
	for i in 7:
		var a := float(i) / 7.0 * TAU + ph + now * 0.06
		var rr := r * (0.78 + 0.26 * absf(sin(float(i) * 2.3 + ph * 3.0)))
		var pe: Vector2 = C + Vector2(cos(a) * rr, sin(a) * rr * 0.86)
		var puff := 0.5 + 0.5 * sin(now * 0.6 + float(i) * 1.7 + ph)
		_rs_soft(canvas, _billow_tex(i % 3), pe, r * (0.30 + 0.10 * float(i % 3)) * breath,
			Color(0.86, 0.94, 0.56, 0.18 + 0.12 * puff))
	# 5) 中心浓区：气团最厚的一块压在格心，远看也能看出这格有毒
	var puff_t: Texture2D = _puff_tex()
	_rs_soft(canvas, puff_t, C, r * 0.72, Color(0.55, 0.64, 0.24, 0.22))
	_rs_soft(canvas, puff_t, C - Vector2(0.14, 0.18) * r, r * 0.42, Color(0.78, 0.88, 0.42, 0.18))
	# 6) 极淡的黄绿呼吸光，区分于普通地面
	var pulse2 := 0.5 + 0.5 * sin(now * 0.9 + ph)
	_rs_soft(canvas, puff_t, C, r * 0.95, Color(0.66, 0.78, 0.26, 0.05 + 0.04 * pulse2))


func _draw_scene(s: Dictionary, t: float) -> void:
	match str(s["kind"]):
		"fire": _draw_fire(s, t)
		"arty": _draw_arty(s, t)
		"offmap_arty": _draw_offmap_arty(s, t)
		"rocket": _draw_rocket(s, t)
		"airstrike": _draw_air_strike(s, t)
		"shipgun": _draw_shipgun(s, t)
		"shatter": _draw_shatter(s, t)
		"advance": _draw_advance(s, t)
		"nuke": _draw_nuke(s, t)
		"chem": _draw_chem(s, t)
		"landing": _draw_landing(s, t)


# ---------------------------------------------------------------- 基础基元
func _cl(v: float, a: float = 0.0, b: float = 1.0) -> float:
	return clampf(v, a, b)


func _ease_out(t: float) -> float:
	var u := _cl(t)
	return 1.0 - pow(1.0 - u, 3.0)


func _ease_in_out(t: float) -> float:
	var u := _cl(t)
	return 2.0 * u * u if u < 0.5 else 1.0 - pow(-2.0 * u + 2.0, 2.0) / 2.0


func _bez3(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, u: float) -> Vector2:
	var v := 1.0 - u
	return p0 * (v * v * v) + p1 * (3.0 * v * v * u) + p2 * (3.0 * v * u * u) + p3 * (u * u * u)


func _bez3d(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, u: float) -> Vector2:
	var v := 1.0 - u
	return (p1 - p0) * (3.0 * v * v) + (p2 - p1) * (6.0 * v * u) + (p3 - p2) * (3.0 * u * u)


func _bez2(p0: Vector2, p1: Vector2, p2: Vector2, u: float) -> Vector2:
	var v := 1.0 - u
	return p0 * (v * v) + p1 * (2.0 * v * u) + p2 * (u * u)


func _soft_shadow(pos: Vector2, rx: float, ry: float, a: float) -> void:
	if a <= 0.004 or rx <= 0.2:
		return
	var sy := maxf(0.08, ry / maxf(0.01, rx))
	draw_set_transform(pos, 0.0, Vector2(1.0, sy))
	# 软边投影：贴图化高斯团，边界不出同心环
	_blob(Vector2.ZERO, rx * 1.06, a * 0.52, Color(0.03, 0.035, 0.02))
	_blob(Vector2.ZERO, rx * 0.74, a * 0.34, Color(0.02, 0.025, 0.015))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## 底边羽化 + 周边渐隐的贴图：
##  - feather：下缘按二次曲线淡出，让云脚融进地面焦土，不留直切线；
##  - vig（0~1）：由外向内渐隐的强度，散场时从四周边缘先化开，云体主体留在原地。
func _draw_tex_soft_bottom(tex: Texture2D, rect: Rect2, col: Color, feather: float,
		vig: float = 0.0) -> void:
	if tex == null or col.a <= 0.004:
		return
	var tw := float(tex.get_width())
	var th := float(tex.get_height())
	var f0 := 1.0 - clampf(feather, 0.02, 0.92)
	var vv := clampf(vig, 0.0, 1.0)
	var rows := 20 if vv <= 0.01 else 14
	var cols := 1 if vv <= 0.01 else 10
	var bh := rect.size.y / float(rows)
	var bw := rect.size.x / float(cols)
	var aspect := rect.size.x / maxf(1.0, rect.size.y)
	for i in rows:
		var v0 := float(i) / float(rows)
		var v1 := float(i + 1) / float(rows)
		var vm := (v0 + v1) * 0.5
		var a_r := col.a
		if vm > f0:
			var uu := (vm - f0) / maxf(0.001, 1.0 - f0)
			a_r *= 1.0 - uu * uu
		if a_r <= 0.004:
			continue
		for j in cols:
			var h0 := float(j) / float(cols)
			var h1 := float(j + 1) / float(cols)
			var hm := (h0 + h1) * 0.5
			var a := a_r
			if vv > 0.01:
				var nd := Vector2((hm - 0.5) * 2.0 * aspect, (vm - 0.5) * 2.0).length() * 0.5
				a *= 1.0 - vv * smoothstep(0.30, 0.96, nd)
			if a <= 0.004:
				continue
			# 分块边界按整数像素对齐（floor/round 到同一套边界），既不重叠也不留缝；
			# 重叠会叠出网格线，留缝会露出底图细线，两者都不可接受。
			var src := Rect2(tw * h0, th * v0, tw * (h1 - h0), th * (v1 - v0))
			var x0: float = floorf(rect.position.x + bw * float(j))
			var x1: float = floorf(rect.position.x + bw * float(j + 1) + 0.5)
			var y0: float = floorf(rect.position.y + bh * float(i))
			var y1: float = floorf(rect.position.y + bh * float(i + 1) + 0.5)
			var dst := Rect2(x0, y0, maxf(1.0, x1 - x0), maxf(1.0, y1 - y0))
			draw_texture_rect_region(tex, dst, src, Color(col.r, col.g, col.b, a))


func _smoke(pos: Vector2, r: float, alpha: float, col: Color = Color(0.76, 0.72, 0.61)) -> void:
	if alpha <= 0.004 or r <= 0.25:
		return
	draw_circle(pos, r, Color(col.r * 0.78, col.g * 0.78, col.b * 0.78, alpha * 0.35))
	draw_circle(pos - Vector2(r * 0.12, r * 0.14), r * 0.76, Color(col.r, col.g, col.b, alpha * 0.5))
	draw_circle(pos - Vector2(r * 0.24, r * 0.28), r * 0.46, Color(minf(1.0, col.r * 1.13), minf(1.0, col.g * 1.1), minf(1.0, col.b * 1.05), alpha * 0.72))


## 软边烟团：贴图化的高斯烟团，边界完全平滑（同心圆叠加会出现一圈圈环带）
static var _ptex: ImageTexture = null
var _ftex: Array = []                     # 火球贴图缓存（核爆用）
var _btex: Array = []                     # 写实烟团贴图缓存（核云用）
var _ltex: Array = []                     # 花椰菜状烟团贴图缓存（核云用）


func _puff_tex() -> ImageTexture:
	if _ptex == null:
		var n := 128
		var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		var c := float(n - 1) * 0.5
		for y in n:
			for x in n:
				var q := clampf(1.0 - Vector2(float(x) - c, float(y) - c).length() / c, 0.0, 1.0)
				img.set_pixel(x, y, Color(1.0, 1.0, 1.0, pow(q, 1.30) * 0.88))
		_ptex = ImageTexture.create_from_image(img)
	return _ptex


## 花椰菜状烟团贴图：256² 透明底，轮廓被角向噪声打碎、内部有团块结构（核云专用）
func _lump_tex(k: int) -> Texture2D:
	if _ltex.is_empty():
		for i in 3:
			var pth := "res://assets/fx/nuke/puff_lump_%d.png" % i
			_ltex.append(load(pth) if ResourceLoader.exists(pth) else _puff_tex())
	return _ltex[abs(k) % _ltex.size()]


## 有体积的烟团：团块贴图 + 背光下层 + 受光上层，叠出来是翻卷的云团而不是光滑雾点
func _lump_lit(pos: Vector2, rad: float, base: Color, alpha: float, k: int,
		lit: Vector2 = Vector2(-0.36, -0.46)) -> void:
	if alpha <= 0.003 or rad <= 0.3:
		return
	var dark := Color(base.r * 0.60, base.g * 0.58, base.b * 0.60)
	var lite := Color(minf(1.0, base.r * 1.16), minf(1.0, base.g * 1.13), minf(1.0, base.b * 1.09))
	_lump(pos, rad, base, alpha, k)
	_lump(pos - lit * rad * 0.46, rad * 0.70, dark, alpha * 0.70, k + 1)
	_lump(pos + lit * rad * 0.40, rad * 0.58, lite, alpha * 0.62, k + 2)


## 火球贴图：image_gen 出的透明底燃烧火团（橙白、暗红外圈）
func _fire_tex(k: int) -> Texture2D:
	if _ftex.is_empty():
		for i in 2:
			var pth := "res://assets/fx/nuke/fire_%d.png" % (i + 1)
			_ftex.append(load(pth) if ResourceLoader.exists(pth) else _puff_tex())
	return _ftex[abs(k) % _ftex.size()]


## 画一颗火球团：tint 控制"白热 → 橙 → 暗红"的冷却，alpha 控制出现与熄灭
func _fire(pos: Vector2, rad: float, k: int, tint: Color, alpha: float) -> void:
	if alpha <= 0.004 or rad <= 0.4:
		return
	draw_texture_rect(_fire_tex(k), Rect2(pos - Vector2(rad, rad), Vector2(rad, rad) * 2.0), false,
		Color(tint.r, tint.g, tint.b, clampf(alpha, 0.0, 1.0)))


## 带色调的写实烟团：用来画地面扬尘（灰褐）等不是纯灰的烟
func _billow_t(pos: Vector2, rad: float, k: int, tint: Color, alpha: float) -> void:
	if alpha <= 0.004 or rad <= 0.4:
		return
	draw_texture_rect(_billow_tex(k), Rect2(pos - Vector2(rad, rad), Vector2(rad, rad) * 2.0), false,
		Color(tint.r, tint.g, tint.b, clampf(alpha, 0.0, 1.0)))


## 单层花椰菜烟团
func _lump(pos: Vector2, rad: float, col: Color, alpha: float, k: int) -> void:
	if alpha <= 0.003 or rad <= 0.3:
		return
	draw_texture_rect(_lump_tex(k), Rect2(pos - Vector2(rad, rad), Vector2(rad, rad) * 2.0), false,
		Color(col.r, col.g, col.b, clampf(alpha, 0.0, 1.0)))


func _blob(pos: Vector2, rad: float, alpha: float, col: Color) -> void:
	if alpha <= 0.003 or rad <= 0.3:
		return
	draw_texture_rect(_puff_tex(), Rect2(pos - Vector2(rad, rad), Vector2(rad, rad) * 2.0), false,
		Color(col.r, col.g, col.b, clampf(alpha, 0.0, 1.0)))


func _puff_soft(pos: Vector2, rad: float, alpha: float, col: Color) -> void:
	_blob(pos, rad, alpha, col)


## 球状烟团：软边团 + 斜上方受光 + 背光压边，俯视下也能读出体积（核爆/毒气共用）
## lit 是受光方向（屏幕坐标，默认左上）。
func _orb(pos: Vector2, rad: float, base: Color, alpha: float, lit: Vector2 = Vector2(-0.36, -0.46)) -> void:
	if alpha <= 0.003 or rad <= 0.3:
		return
	var dark := Color(base.r * 0.62, base.g * 0.60, base.b * 0.62)
	var lite := Color(minf(1.0, base.r * 1.22), minf(1.0, base.g * 1.18), minf(1.0, base.b * 1.12))
	_puff_soft(pos, rad, alpha, base)
	_puff_soft(pos - lit * rad * 0.55, rad * 0.62, alpha * 0.55, dark)
	_puff_soft(pos + lit * rad * 0.45, rad * 0.58, alpha * 0.50, lite)


## 致密烟团：6 层同心圆，中心迅速饱和、边缘仍然柔，用来堆有重量的云体
func _puff_dense(pos: Vector2, rad: float, alpha: float, col: Color) -> void:
	if alpha <= 0.003 or rad <= 0.3:
		return
	_blob(pos, rad, alpha, col)
	_blob(pos, rad * 0.60, alpha * 0.72, col)


## 致密球体：致密团 + 背光压边 + 受光高光（核云/气团的主颗粒）
func _orb_dense(pos: Vector2, rad: float, base: Color, alpha: float, lit: Vector2 = Vector2(-0.36, -0.46)) -> void:
	if alpha <= 0.003 or rad <= 0.3:
		return
	var dark := Color(base.r * 0.56, base.g * 0.54, base.b * 0.56)
	var lite := Color(minf(1.0, base.r * 1.26), minf(1.0, base.g * 1.22), minf(1.0, base.b * 1.14))
	_puff_dense(pos, rad, alpha, base)
	_puff_soft(pos - lit * rad * 0.52, rad * 0.66, alpha * 0.62, dark)
	_puff_soft(pos + lit * rad * 0.44, rad * 0.52, alpha * 0.46, lite)


## 云团块：先垫一层暗轮廓再叠受光球体，块与块之间出现暗沟，轮廓才立得起来
func _lobe(pos: Vector2, rad: float, base: Color, alpha: float, lit: Vector2 = Vector2(-0.36, -0.46)) -> void:
	if alpha <= 0.003 or rad <= 0.3:
		return
	_blob(pos + Vector2(0.05, 0.07) * rad, rad * 1.06, alpha * 0.46, Color(0.27, 0.26, 0.24))
	_orb_dense(pos, rad, base, alpha, lit)


func _glow(pos: Vector2, radius: float, col: Color, alpha: float) -> void:
	if alpha <= 0.004 or radius <= 0.3:
		return
	# 软边光晕：高斯团叠出中心亮、边缘无界的渐变，大半径时不露硬圆边
	_blob(pos, radius, alpha * 0.14, col)
	_blob(pos, radius * 0.62, alpha * 0.12, col)
	draw_circle(pos, radius * 0.64, Color(minf(1.0, col.r + 0.1), minf(1.0, col.g + 0.08), minf(1.0, col.b + 0.05), alpha * 0.36))
	draw_circle(pos, radius * 0.36, Color(1.0, 0.96, 0.82, alpha * 0.75))


func _hex_mark(pos: Vector2, t: float, col: Color, R: float, fill_col: Color = Color(1.0, 0.48, 0.22), fill_a: float = 0.11, width: float = 3.0) -> void:
	var pulse := 0.62 + 0.38 * sin(t * 5.2)
	var poly := HexGrid.hex_corners(pos, R)
	draw_colored_polygon(poly, Color(fill_col.r, fill_col.g, fill_col.b, fill_a))
	var line := HexGrid.hex_polyline(pos, R + 1.0)
	draw_polyline(line, Color(col.r, col.g, col.b, col.a * (0.65 + 0.3 * pulse)), width, true)


func _dust(pos: Vector2, age: float, seed: int, scale: float = 1.0, dur: float = 0.95, count: int = 12, alpha_mul: float = 1.0) -> void:
	if age < 0.0 or age > dur:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = seed + 77
	for i in count:
		var ang := rng.randf() * TAU
		var dist := 14.0 + rng.randf() * 26.0
		var r0 := 9.0 + rng.randf() * 10.0
		var ph := rng.randf() * 6.0
		var lift := 10.0 + rng.randf() * 24.0
		var delay := rng.randf() * 0.12
		var a := age - delay
		if a <= 0.0:
			continue
		var uu := _cl(a / dur)
		var rad := lerpf(14.0, 58.0 + dist * 1.15, _ease_out(uu)) * scale
		var p := pos + Vector2(cos(ang) * rad + sin(uu * 5.0 + ph) * 5.0, sin(ang) * rad * 0.46 - lift * uu * scale)
		var r := (r0 + 16.0 * uu) * scale
		var al := pow(1.0 - uu, 1.5) * 0.42 * alpha_mul * minf(1.0, a / 0.05)
		_smoke(p, r, al, Color(0.77, 0.72, 0.61))


func _scorch(pos: Vector2, age: float, s: float = 1.0) -> void:
	if age < 0.0 or age > 2.2:
		return
	var kk: float = _r() / 51.5
	s *= kk
	var a := minf(1.0, age / 0.18) * 0.58 * clampf(1.0 - (age - 0.85) / 1.35, 0.0, 1.0)
	if a < 0.02:
		return
	draw_set_transform(pos + Vector2(0, 8), 0.0, Vector2(1.0, 0.52))
	var R := 78.0 * s
	# 软边焦痕：三层高斯黑团，不出现"靶心"式的同心硬边
	_blob(Vector2.ZERO, R * 1.04, a * 0.30, Color(0.05, 0.045, 0.035))
	_blob(Vector2.ZERO, R * 0.68, a * 0.34, Color(0.045, 0.04, 0.03))
	_blob(Vector2.ZERO, R * 0.38, a * 0.38, Color(0.035, 0.03, 0.025))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _muzzle(pos: Vector2, ang: float, age: float, dur: float, scale: float = 1.0, seed: int = 1) -> void:
	if age < 0.0 or age > dur:
		return
	scale *= _r() / 51.5
	var u := age / dur
	var al := pow(1.0 - u, 1.5)
	var R := (30.0 + 22.0 * u) * scale
	_glow(pos, R, Color(1.0, 0.78, 0.34), al)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed * 13 + 5
	for i in 7:
		var a := (rng.randf() - 0.5) * 1.05
		var l := (18.0 + rng.randf() * 42.0) * scale * (1.0 - 0.35 * u)
		var dir := Vector2.from_angle(ang + a)
		draw_line(pos + dir * 4.0, pos + dir * l, Color(1.0, 0.92, 0.67, 0.9 * al), (5.4 if i == 0 else 2.6) * scale * (1.0 - u * 0.4), true)


func _tracer(from: Vector2, to: Vector2, p: float, width: float = 2.2, col: Color = Color(1.0, 0.8, 0.41), alpha: float = 1.0) -> void:
	if p <= 0.0 or alpha <= 0.01:
		return
	var u := minf(p, 1.0)
	var head := from.lerp(to, u)
	var tail := from.lerp(to, maxf(0.0, u - 0.22))
	draw_line(tail, head, Color(col.r, col.g, col.b, 0.28 * alpha), width * 2.8, true)
	draw_line(tail, head, Color(1.0, 0.957, 0.824, 0.95 * alpha), width, true)
	draw_circle(head, width * 0.72, Color(1.0, 0.965, 0.863, 0.95 * alpha))


func _shell(from: Vector2, to: Vector2, u: float, width: float, col: Color = Color(1.0, 0.75, 0.36)) -> void:
	if u < 0.0 or u > 1.0:
		return
	for k in range(1, 8):
		var uk := u - float(k) * 0.035
		if uk <= 0.0:
			break
		_smoke(from.lerp(to, uk), 2.2 + float(k) * 0.7, 0.16 * (1.0 - float(k) / 9.0), Color(0.89, 0.86, 0.8))
	var head := from.lerp(to, u)
	var tail := from.lerp(to, maxf(0.0, u - 0.075))
	draw_line(tail, head, Color(col.r, col.g, col.b, 0.42), width * 3.2, true)
	draw_line(tail, head, Color(1.0, 0.965, 0.84, 0.97), width * 1.15, true)
	_glow(head, width * 2.8, Color(1.0, 0.7, 0.25), 1.0)


func _explosion(pos: Vector2, age: float, s: float = 1.0, seed: int = 1) -> void:
	if age < 0.0 or age > 2.4:
		return
	s *= _r() / 51.5
	var rng := RandomNumberGenerator.new()
	# 1) 外围低尘
	if age < 1.0:
		var u := age / 1.0
		rng.seed = seed * 31 + 7
		for i in 16:
			var ang := rng.randf() * TAU
			var d := 18.0 + rng.randf() * 26.0
			var r0 := 14.0 + rng.randf() * 15.0
			var ph := rng.randf() * 6.0
			var rad := lerpf(22.0, 120.0, _ease_out(u)) * s * (0.75 + d / 140.0)
			var p := pos + Vector2(cos(ang) * rad + sin(u * 4.0 + ph) * 6.0, sin(ang) * rad * 0.5 - 12.0 * u * s)
			_smoke(p, (r0 + 22.0 * u) * s, pow(1.0 - u, 1.25) * 0.34 * minf(1.0, age / 0.06), Color(0.69, 0.64, 0.53))
	# 2) 中心火球
	if age < 0.62:
		var u := age / 0.62
		if age < 0.25:
			var uu := age / 0.25
			_glow(pos, (42.0 + 118.0 * uu) * s, Color(1.0, 0.72, 0.22), (1.0 - uu) * 0.96)
		rng.seed = seed * 131 + 9
		for i in 9:
			var ang := rng.randf() * TAU
			var dist := rng.randf() * 46.0 * s
			var base_r := (22.0 + rng.randf() * 28.0) * s
			var ph := rng.randf() * 6.0
			var lift := 20.0 + rng.randf() * 36.0
			var e := _ease_out(u)
			var p := pos + Vector2(cos(ang) * dist * (0.35 + 0.9 * e), sin(ang) * dist * 0.55 * (0.35 + 0.9 * e) - lift * e * s)
			var r := base_r * (0.72 + 0.95 * e)
			var al := pow(1.0 - u, 1.25) * (0.55 + 0.35 * rng.randf())
			_glow(p, r, Color(1.0, 0.6, 0.18), al)
	# 3) 冲击波环
	if age < 0.58:
		var u := age / 0.58
		var R := (26.0 + 152.0 * _ease_out(u)) * s
		draw_set_transform(pos + Vector2(0, 4), 0.0, Vector2(1.0, 0.56))
		draw_arc(Vector2.ZERO, R, 0.0, TAU, 40, Color(1.0, 0.93, 0.79, pow(1.0 - u, 1.8) * 0.82), (6.5 * (1.0 - u) + 1.1) * s, true)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# 4) 飞溅火星
	if age < 1.05:
		rng.seed = seed * 271 + 3
		for i in 34:
			var ang := rng.randf() * TAU
			var sp := (110.0 + rng.randf() * 250.0) * s
			var life := 0.32 + rng.randf() * 0.62
			var delay := rng.randf() * 0.10
			var sz := 1.2 + rng.randf() * 2.0
			var a := age - delay
			if a <= 0.0 or a >= life:
				continue
			var uu := a / life
			var p1 := pos + Vector2(cos(ang) * sp * a, sin(ang) * sp * 0.55 * a - 70.0 * s * a + 130.0 * s * a * a)
			var a0 := maxf(0.0, a - 0.045)
			var p0 := pos + Vector2(cos(ang) * sp * a0, sin(ang) * sp * 0.55 * a0 - 70.0 * s * a0 + 130.0 * s * a0 * a0)
			draw_line(p0, p1, Color(1.0, 0.65 + 0.27 * (1.0 - uu), 0.31, pow(1.0 - uu, 1.1) * 0.95), sz * (1.0 - uu * 0.5), true)
	# 5) 烟柱
	if age > 0.03:
		rng.seed = seed * 613 + 17
		var puffs: Array = []
		for i in 22:
			var delay := 0.04 + rng.randf() * (0.30 + 0.12 * s)
			var life := 0.70 + rng.randf() * (0.85 + 0.20 * s)
			var bx := (rng.randf() - 0.5) * 76.0 * s
			var by := (rng.randf() - 0.5) * 30.0 * s
			var r0 := (13.0 + rng.randf() * 22.0) * s
			var rise := (36.0 + rng.randf() * 88.0) * s
			var ph := rng.randf() * 6.0
			var drift := (rng.randf() - 0.35) * 34.0 * s
			var dark := rng.randf()
			puffs.append({"delay": delay, "life": life, "bx": bx, "by": by, "r0": r0,
				"rise": rise, "ph": ph, "drift": drift, "dark": dark})
		puffs.sort_custom(func(a, b): return float(a["delay"]) < float(b["delay"]))
		for p in puffs:
			var a := age - float(p["delay"])
			if a <= 0.0 or a >= float(p["life"]):
				continue
			var uu := a / float(p["life"])
			var e := _ease_out(uu)
			var px := pos.x + float(p["bx"]) * (0.5 + 0.8 * e) + float(p["drift"]) * pow(uu, 1.2) + sin(uu * 5.2 + float(p["ph"])) * (5.0 + 7.0 * uu) * s
			var py := pos.y + float(p["by"]) * (0.5 + 0.5 * e) - float(p["rise"]) * pow(uu, 0.72)
			var r := float(p["r0"]) * (0.55 + 1.35 * pow(uu, 0.62))
			var al := 0.66 * pow(sin(PI * minf(1.0, uu * 1.08)), 0.72) * minf(1.0, a / 0.07)
			var shade := (48.0 + 34.0 * uu + 18.0 * float(p["dark"])) / 255.0
			_smoke(Vector2(px, py), r, al, Color(shade + 0.04, shade + 0.01, maxf(0.02, shade - 0.02)))


func _aircraft(key: String, pos: Vector2, rot: float, width: float, alpha: float = 1.0, shadow: bool = true, roll: float = 0.0, sx: float = 1.0) -> void:
	if key.begins_with("ic:"):
		if alpha <= 0.01:
			return
		var kk := key.substr(3)
		var tic := _ic_air_tex(kk)
		if tic != null:
			var side := width * 0.60
			if shadow:
				draw_set_transform(pos + Vector2(13.0 * _k(), 17.0 * _k()), rot, Vector2(sx, 1.0))
				draw_texture_rect(tic, Rect2(-side * 0.5, -side * 0.5, side, side), false, Color(0.0, 0.0, 0.0, 0.17 * alpha))
			draw_set_transform(pos, rot, Vector2(maxf(0.15, 1.0 - absf(roll) * 0.55) * sx, 1.0))
			draw_texture_rect(tic, Rect2(-side * 0.5, -side * 0.5, side, side), false, Color(1, 1, 1, alpha))
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			return
		draw_set_transform(pos, rot, Vector2(sx, 1.0))
		IcAirArt.draw(self, kk, width * 0.52, alpha, shadow, 0.45)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		return
	var tex := _air_tex(key)
	if tex == null or alpha <= 0.01:
		return
	var w := width
	var h := width * float(tex.get_height()) / float(maxi(1, tex.get_width()))
	if shadow:
		draw_set_transform(pos + Vector2(22.0 * _k(), 28.0 * _k()), rot, Vector2(sx, 1.0))
		draw_texture_rect(tex, Rect2(-w * 0.5, -h * 0.5, w, h), false, Color(0.0, 0.0, 0.0, 0.24 * alpha))
	draw_set_transform(pos, rot, Vector2(maxf(0.15, 1.0 - absf(roll) * 0.55) * sx, 1.0))
	draw_texture_rect(tex, Rect2(-w * 0.5, -h * 0.5, w, h), false, Color(1, 1, 1, alpha))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _bomb(pos: Vector2, ang: float, sc: float) -> void:
	draw_set_transform(pos, ang, Vector2(sc, sc))
	draw_circle(Vector2(5, 7), 14.0, Color(0, 0, 0, 0.28))
	draw_rect(Rect2(-4.5, -14.0, 9.0, 27.0), Color(0.23, 0.24, 0.21), true)
	draw_rect(Rect2(-2.2, -11.0, 2.4, 18.0), Color(0.45, 0.46, 0.4), true)
	draw_colored_polygon(PackedVector2Array([Vector2(-4.5, 9), Vector2(-10.5, 18), Vector2(-4.5, 15)]), Color(0.17, 0.18, 0.16))
	draw_colored_polygon(PackedVector2Array([Vector2(4.5, 9), Vector2(10.5, 18), Vector2(4.5, 15)]), Color(0.17, 0.18, 0.16))
	draw_circle(Vector2(0, -14), 2.4, Color(0.84, 0.78, 0.56))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _counter(uid: String, pos: Vector2, width: float, rot: float = 0.0, alpha: float = 1.0, sx: float = 1.0, tint: Color = Color(1, 1, 1, 1)) -> void:
	var tex := _unit_tex(uid)
	if tex == null or alpha <= 0.01:
		return
	draw_set_transform(pos, rot, Vector2(sx, 1.0))
	draw_texture_rect(tex, Rect2(-width * 0.5, -width * 0.5, width, width), false, Color(tint.r, tint.g, tint.b, alpha))
	if tint.b > 0.0 and tint.g > 0.8 and tint.r < 0.5:
		pass
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _flash_rect(pos: Vector2, width: float, alpha: float, rot: float = 0.0) -> void:
	if alpha <= 0.02:
		return
	draw_set_transform(pos, rot, Vector2.ONE)
	draw_rect(Rect2(-width * 0.5, -width * 0.5, width, width), Color(1.0, 0.82, 0.48, alpha * 0.5), true)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _ring_at(pos: Vector2, radius: float, col: Color, width: float, sy: float = 0.5) -> void:
	draw_set_transform(pos, 0.0, Vector2(1.0, sy))
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 36, col, width, true)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


# ---------------------------------------------------------------- 行军声景（尘土/尾流）
func _draw_march_ambient(t: float) -> void:
	if board == null or board.march_path.is_empty():
		return
	var pos: Vector2 = board._march_point()
	var prev: Vector2 = pos
	var i := int(floor(board._march_t)) - 1
	if i >= 0 and i < board.march_path.size() - 1:
		prev = board._hex_center(str(board.march_path[clampi(i, 0, board.march_path.size() - 1)]))
	var dir := pos - prev
	if dir.length() < 0.5:
		dir = Vector2.RIGHT
	dir = dir.normalized()
	var r: float = _r()
	var k := r / 51.5
	var cat: String = _march.get("cat", "inf")
	if cat == "ship":
		# 舰艏破浪 + 尾流 + 烟囱轻烟
		for j in 6:
			var back := pos - dir * (18.0 + float(j) * 22.0) * k
			var age := float(j) / 6.0
			var side := Vector2(-dir.y, dir.x)
			_smoke(back + side * (sin(t * 4.0 + j) * 8.0 * k), (14.0 + float(j) * 2.0) * k, (0.20 - age * 0.03), Color(0.9, 0.94, 0.95))
			_smoke(back - side * (14.0 + age * 10.0) * k, (9.0 + float(j) * 1.6) * k, 0.13, Color(0.92, 0.96, 0.98))
		var wake_pts := PackedVector2Array()
		for j in 9:
			var u := float(j) / 8.0
			var back2 := pos - dir * u * 120.0 * k
			var spread := 6.0 + u * 26.0
			var side2 := Vector2(-dir.y, dir.x)
			wake_pts.append(back2 + side2 * spread * k)
			draw_line(back2 - side2 * spread * k, back2 + side2 * spread * k, Color(0.92, 0.96, 0.98, 0.22 * (1.0 - u)), 2.0 * k, true)
		for j in 4:
			var sm := pos - dir * (14.0 + float(j) * 16.0) * k + Vector2(0, -16.0 - float(j) * 9.0) * k
			_smoke(sm, (8.0 + float(j) * 3.0) * k, 0.16 - float(j) * 0.03, Color(0.6, 0.6, 0.58))
	elif cat == "tank":
		var side3 := Vector2(-dir.y, dir.x)
		for sg in [-1.0, 1.0]:
			var sgf: float = float(sg)
			var bp := pos - dir * 14.0 * k + side3 * 15.0 * k * sgf
			_smoke(bp, (11.0 + 5.0 * sin(t * 9.0 + sgf)) * k, 0.20, Color(0.72, 0.67, 0.55))
		for j in 3:
			var bp2 := pos - dir * (30.0 + float(j) * 18.0) * k + Vector2(0, -6.0 * float(j)) * k
			_smoke(bp2, (10.0 + float(j) * 6.0) * k, 0.11 - float(j) * 0.025, Color(0.62, 0.6, 0.56))
	else:
		var back3 := pos - dir * 12.0 * k
		_smoke(back3 + Vector2(sin(t * 8.0) * 4.0, 5.0) * k, 9.0 * k, 0.15, Color(0.76, 0.71, 0.6))
		if cat == "bike":
			_smoke(back3 - dir * 12.0 * k, 7.0 * k, 0.10, Color(0.78, 0.73, 0.62))


# ---------------------------------------------------------------- 场景 04 步兵交火
func _draw_fire(s: Dictionary, t: float) -> void:
	var hx := str(s.get("hx", ""))
	if not board.state.hexes.has(hx):
		return
	var C := _hc(hx)
	var r: float = _r()
	var k := r / 51.5
	var origins: Array = []
	for fh in s.get("from_hexes", []):
		var fhs := str(fh)
		if board.state.hexes.has(fhs):
			origins.append(_hc(fhs))
	if origins.is_empty():
		var from_hx := str(s.get("from_hx", ""))
		if from_hx != "" and board.state.hexes.has(from_hx):
			origins.append(_hc(from_hx))
	if origins.is_empty():
		origins.append(C + Vector2(-210, 60) * k)
	var fixed: Array = []
	for o in origins:
		var op: Vector2 = o
		# 同一格内的攻击（例如突袭/碾压后同格交火）从格内一侧开火，而不是偏移到别处
		if op.distance_to(C) < r * 0.55:
			op = C + Vector2(-r * 0.62, r * 0.38)
		fixed.append(op)
	origins = fixed
	var life := float(DUR.get("fire", 2.35))
	var mark_fade := _cl((life - t) / 0.55)
	_hex_mark(C, t, Color(1.0, 0.52, 0.28, 0.66 * mark_fade), r * 0.98, Color(1.0, 0.5, 0.25), 0.07 * mark_fade, 2.2)
	var shots := [0.18, 0.33, 0.50, 0.67, 0.85]
	var rng := RandomNumberGenerator.new()
	rng.seed = int(s["seed"]) * 97 + 31
	var flash_t := 0.0
	for si in shots.size():
		var at: float = shots[si]
		var age := t - at
		if age < 0.0:
			continue
		if age < 0.28:
			flash_t = maxf(flash_t, exp(-age * 14.0))
		var A: Vector2 = origins[si % origins.size()]
		var ang := (C - A).angle()
		var mdot := 0.62 if A.distance_to(C) > r * 1.05 else 0.32
		var muzzle := A + Vector2.from_angle(ang + 0.16 + rng.randf_range(-0.12, 0.12)) * (r * mdot)
		if age < 0.16:
			_muzzle(muzzle, ang + rng.randf_range(-0.12, 0.12), age, 0.16, 0.45, int(s["seed"]) + si)
		# 每发枪口烟：各自缓慢上飘并在 0.6s 内渐隐，不在最后一发后整体硬切。
		if age < 0.62:
			var su := age / 0.62
			_smoke(muzzle + Vector2.from_angle(ang) * (8.0 + 26.0 * su) * k + Vector2(0.0, -15.0 * su) * k,
				(6.0 + 17.0 * su) * k, 0.26 * pow(1.0 - su, 1.45) * minf(1.0, age / 0.03), Color(0.76, 0.71, 0.6))
		for bi in 2:
			var target_pt := C + Vector2(rng.randf_range(-0.55, 0.55), rng.randf_range(-0.45, 0.45)) * r
			var travel := 0.15 + float(bi) * 0.05 + rng.randf_range(0.0, 0.04)
			var p := age / travel
			if p > 0.0 and p <= 1.0:
				_tracer(muzzle, target_pt, p, 2.0, Color(1.0, 0.8, 0.41))
			elif p > 1.0 and age - travel < 0.42:
				var ia := age - travel
				var uu := ia / 0.42
				# 曳光到位后的短余辉，逐步淡出并接上落点烟尘。
				if ia < 0.11:
					_tracer(muzzle, target_pt, 1.0, 2.0, Color(1.0, 0.8, 0.41), 1.0 - ia / 0.11)
				_smoke(target_pt + Vector2(0, -12.0 * uu) * k, (7.0 + 13.0 * uu) * k, 0.34 * pow(1.0 - uu, 1.15), Color(0.69, 0.63, 0.51))
				_ring_at(target_pt, (8.0 + 20.0 * uu) * k, Color(1.0, 0.86, 0.6, pow(1.0 - uu, 1.3) * 0.6), 1.6 * k)
	# 受击闪白与受弹震动
	var shake := Vector2.ZERO
	for at in shots:
		var atf: float = float(at)
		var age := t - atf - 0.22
		if age >= 0.0 and age < 0.4:
			shake += Vector2(sin(age * 58.0), cos(age * 47.0)) * 5.0 * k * exp(-age * 10.0)
	_flash_rect(C + shake, r * 1.35, flash_t * 0.5)


# ---------------------------------------------------------------- 场景 04b 场外炮兵阵地（地图左缘三炮群射）
## 炮组固定贴在地图贴图的左侧边缘；同格同时有 N 个离图炮兵单位开火时，按 id 排成 N 个三炮炮组。
func _offmap_lane_info(s: Dictionary) -> Vector2i:
	var hx := str(s.get("hx", ""))
	var ids: Array = []
	for sc in _scenes:
		if str(sc.get("kind", "")) == "offmap_arty" and str(sc.get("hx", "")) == hx:
			ids.append(int(sc.get("id", 0)))
	ids.sort()
	var li := ids.find(int(s.get("id", 0)))
	if li < 0:
		li = 0
	return Vector2i(li, maxi(1, ids.size()))


func _offmap_battery_anchor(C: Vector2, k: float, r: float, lane_off: float = 0.0) -> Vector2:
	if board == null or not board.has_method("screen_to_map"):
		return C + Vector2(-360.0, 80.0 + lane_off / maxf(k, 0.01)) * k
	var map_pt: Vector2 = board.screen_to_map(C)
	# 直接取地图贴图左边界（逻辑 x=0）在目标行高处的屏幕点，不吸附视口边缘。
	var edge_screen: Vector2 = board.map_to_screen(Vector2(0.0, map_pt.y))
	var bs: Vector2 = board.size
	var inward := maxf(r * 0.62, 26.0 * k)
	var edge_y := clampf(edge_screen.y + lane_off, r * 1.25, maxf(r * 1.25, bs.y - r * 1.25))
	return Vector2(edge_screen.x + inward, edge_y)


func _draw_offmap_arty(s: Dictionary, t: float) -> void:
	var hx := str(s.get("hx", ""))
	if not board.state.hexes.has(hx):
		return
	var C := _hc(hx)
	var r: float = _r()
	var k := r / 51.5
	var lane := _offmap_lane_info(s)
	var li := lane.x
	var cnt := lane.y
	var lane_off := (float(li) - float(cnt - 1) * 0.5) * r * 2.85
	var stagger := float(li) * 0.09
	var A := _offmap_battery_anchor(C, k, r, lane_off)
	var dir := (C - A).normalized()
	if dir.length() < 0.01:
		dir = Vector2.RIGHT
	var ang := dir.angle()
	var side := Vector2(-dir.y, dir.x)
	var fire_times := [0.05 + stagger, 0.26 + stagger, 0.47 + stagger]
	# 后开火的炮组弹道略短，各炮组炮弹在目标格几乎同时落地（炮群齐爆）
	var flight_t := 1.55 - stagger
	var offsets := [Vector2(-0.22, 0.10), Vector2(0.0, -0.18), Vector2(0.22, 0.14)]
	_hex_mark(C, t, Color(1.0, 0.52, 0.28, 0.66), r * 0.98, Color(1.0, 0.5, 0.25), 0.08, 2.2)
	for i in 3:
		var gp := A + side * (float(i) - 1.0) * r * 0.80
		var at: float = fire_times[i]
		var a := t - at
		var rec := 0.0
		if a >= 0.0 and a < 0.6:
			rec = exp(-a * 8.5) * (1.0 - exp(-a * 45.0))
		var base := gp - dir * 8.0 * rec * k
		# 炮位土垒与沙袋圈
		_soft_shadow(gp + Vector2(0, r * 0.10), r * 0.56, r * 0.26, 0.55)
		_ring_at(gp + Vector2(0, r * 0.08), r * 0.52, Color(0.60, 0.51, 0.35, 0.92), 4.2 * k, 0.55)
		for j in 8:
			var ba := TAU * float(j) / 8.0 + 0.35
			var bpos := gp + Vector2(cos(ba) * r * 0.52, r * 0.08 + sin(ba) * r * 0.52 * 0.55)
			draw_set_transform(bpos, ba, Vector2.ONE)
			draw_rect(Rect2(-r * 0.075, -r * 0.045, r * 0.15, r * 0.09), Color(0.47, 0.40, 0.27, 0.95), true)
			draw_rect(Rect2(-r * 0.075, -r * 0.045, r * 0.15, r * 0.09), Color(0.25, 0.21, 0.15, 0.8), false, 1.2 * k)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		# 防盾、炮轮与炮管
		var sh := base + dir * r * 0.12
		draw_set_transform(sh, ang, Vector2.ONE)
		draw_rect(Rect2(-5.0 * k, -r * 0.20, 10.0 * k, r * 0.40), Color(0.21, 0.23, 0.19), true)
		draw_rect(Rect2(-5.0 * k, -r * 0.20, 10.0 * k, r * 0.40), Color(0.08, 0.09, 0.07, 0.9), false, 1.4 * k)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		draw_circle(base, r * 0.17, Color(0.07, 0.07, 0.06, 0.96))
		draw_circle(base, r * 0.085, Color(0.29, 0.27, 0.22, 0.96))
		draw_line(base + dir * r * 0.12, base + dir * r * 0.90, Color(0.13, 0.14, 0.12), 6.4 * k, true)
		draw_line(base + dir * r * 0.14, base + dir * r * 0.86, Color(0.38, 0.40, 0.35), 2.0 * k, true)
		# 炮口焰与硝烟
		var muz := base + dir * r * 0.90
		if a >= 0.0 and a < 0.5:
			_muzzle(muz, ang, a, 0.24, 1.05, int(s["seed"]) + i * 5)
			for j in 5:
				var u := _cl((a - float(j) * 0.018) / 1.05)
				if u > 0.0:
					_smoke(muz + dir * (18.0 + 68.0 * u) * k + Vector2(0, -26.0 * u) * k,
						(10.0 + 26.0 * u) * k, 0.30 * pow(1.0 - u, 1.3), Color(0.76, 0.72, 0.63))
		# 单发炮弹
		var offv: Vector2 = offsets[i]
		offv = offv.rotated(float(li) * 0.7)
		var E := C + offv * r
		var S := muz
		var imp := at + flight_t
		if t >= at and t <= imp + 0.04:
			var u2 := _cl((t - at) / flight_t)
			var arc_h := (215.0 + float(i) * 12.0) * k
			var ctrl := Vector2(lerpf(S.x, E.x, 0.52), minf(S.y, E.y) - arc_h)
			for j in range(1, 12):
				var uj := u2 - float(j) * 0.026
				if uj <= 0.0:
					continue
				var pk := _bez2(S, ctrl, E, uj)
				_smoke(pk, (3.4 + float(j) * 1.0) * k, 0.16 * (1.0 - float(j) / 14.0), Color(0.88, 0.86, 0.8))
			var p := _bez2(S, ctrl, E, u2)
			var p0 := _bez2(S, ctrl, E, maxf(0.0, u2 - 0.025))
			var tang := (p - p0).angle()
			_glow(p, 12.5 * k, Color(1.0, 0.74, 0.3), 0.95)
			draw_line(p - Vector2.from_angle(tang) * 28.0 * k, p, Color(1.0, 0.82, 0.44, 0.82), 4.0 * k, true)
		# 落点爆炸
		var ia := t - imp
		if i == 0:
			_scorch(E, ia, 0.72)
		if ia >= 0.0 and ia < 1.8:
			_ring_at(E, r * (0.32 + 0.62 * _ease_out(ia / 0.6)), Color(1.0, 0.46, 0.24, 0.66 * (1.0 - ia / 1.8)), 2.0 * k)
		_explosion(E, ia, 0.92 + float(i % 2) * 0.06, int(s["seed"]) + 70 + i * 4)
		if ia >= 0.0 and ia < 0.5:
			_flash_rect(C, r * 1.32, exp(-ia * 11.5) * (0.42 if i == 0 else 0.30))


# ---------------------------------------------------------------- 场景 05 火炮射击
func _draw_arty(s: Dictionary, t: float) -> void:
	var hx := str(s.get("hx", ""))
	if not board.state.hexes.has(hx):
		return
	var C := _hc(hx)
	var r: float = _r()
	var k := r / 51.5
	var from_hx := str(s.get("from_hx", ""))
	var A := _hc(from_hx) if from_hx != "" else C + Vector2(-330, 110) * k
	if A.distance_to(C) < r * 1.5:
		A = C + Vector2(-330, 110) * k
	var ang := (C - A).angle()
	var fire_t := 0.08
	var impact_t := 1.60
	_hex_mark(C, t, Color(1.0, 0.52, 0.28, 0.66), r * 0.98, Color(1.0, 0.5, 0.25), 0.08, 2.2)
	# 炮口后坐、焰、烟
	var fa := t - fire_t
	var rec := 0.0
	if fa >= 0.0 and fa < 0.5:
		rec = exp(-fa * 9.0) * (1.0 - exp(-fa * 40.0))
		_muzzle(A + Vector2.from_angle(ang) * r * 0.58, ang, fa, 0.24, 1.0, int(s["seed"]))
		for j in 5:
			var u := _cl((fa - float(j) * 0.02) / 1.0)
			if u > 0.0:
				_smoke(A + Vector2.from_angle(ang) * (r * 0.5 + 60.0 * u * k) + Vector2(0, -30.0 * u) * k, (12.0 + 28.0 * u) * k, 0.28 * pow(1.0 - u, 1.3), Color(0.75, 0.7, 0.6))
		_ring_at(A + Vector2(0, 10) * k, (r * 0.3 + 70.0 * _ease_out(fa / 0.9) * k), Color(0.85, 0.8, 0.65, (1.0 - fa / 0.9) * 0.35), 2.4 * k)
	_counter(str(s.get("uid", "")), A - Vector2.from_angle(ang) * 8.0 * rec * k, r * 1.35, 0.0)
	# 弹道
	if t >= fire_t and t <= impact_t + 0.05:
		var u := _cl((t - fire_t) / (impact_t - fire_t))
		var S := A + Vector2.from_angle(ang) * r * 0.55
		var ctrl := Vector2(lerpf(S.x, C.x, 0.5), minf(S.y, C.y) - 190.0 * k)
		for j in range(1, 13):
			var uj := u - float(j) * 0.026
			if uj <= 0.0:
				continue
			var pk := _bez2(S, ctrl, C, uj)
			_smoke(pk, (3.0 + float(j) * 1.05) * k, 0.15 * (1.0 - float(j) / 15.0), Color(0.88, 0.86, 0.8))
		var p := _bez2(S, ctrl, C, u)
		_glow(p, 13.0 * k, Color(1.0, 0.74, 0.3), 0.95)
		draw_line(p - Vector2(10, 0).rotated(ang), p, Color(1.0, 0.83, 0.45, 0.8), 3.8 * k, true)
	# 落点爆炸
	var ia := t - impact_t
	_scorch(C, ia, 0.72)
	_explosion(C, ia, 1.18, int(s["seed"]) + 5)
	if ia >= 0.0 and ia < 0.5:
		_flash_rect(C, r * 1.35, exp(-ia * 12.0) * 0.55)


# ---------------------------------------------------------------- 场景 10 火箭炮齐射（6 发）
func _draw_rocket(s: Dictionary, t: float) -> void:
	var hx := str(s.get("hx", ""))
	if not board.state.hexes.has(hx):
		return
	var C := _hc(hx)
	var r: float = _r()
	var k := r / 51.5
	var from_hx := str(s.get("from_hx", ""))
	var A := _hc(from_hx) if from_hx != "" else C + Vector2(-350, 60) * k
	if A.distance_to(C) < r * 1.6:
		A = C + Vector2(-350, 60) * k
	_hex_mark(C, t, Color(1.0, 0.52, 0.28, 0.66), r * 0.86, Color(1.0, 0.55, 0.24), 0.11, 2.4)
	var times := [0.14, 0.30, 0.46, 0.62, 0.78, 0.94]
	var flights := [1.68, 1.78, 1.86, 1.74, 1.82, 1.90]
	var scatter := [Vector2(-16, -8), Vector2(12, -14), Vector2(22, 6), Vector2(-22, 10), Vector2(-4, 14), Vector2(8, -2)]
	var dir := (C - A).normalized()
	for i in 6:
		var at: float = times[i]
		var fl: float = flights[i]
		var imp := at + fl
		var sc_i: Vector2 = scatter[i]
		var E := C + sc_i * k
		_scorch(E, t - imp, 0.62)
		if t >= imp and t < imp + 1.8:
			_ring_at(E, r * (0.35 + 0.6 * _ease_out((t - imp) / 0.6)), Color(1.0, 0.44, 0.24, 0.7 * (1.0 - (t - imp) / 1.8)), 2.0)
		var age := t - at
		if age >= 0.0 and age < 0.13:
			_muzzle(A + dir * r * 0.55, (E - A).angle() + (0.08 if i % 2 else -0.08), age, 0.13, 0.68, int(s["seed"]) + i)
		if age >= 0.0 and age < 1.3:
			var uu := _cl(age / 1.3)
			for j in 4:
				_smoke(A + dir * (22.0 + float(j) * 10.0 + 28.0 * uu) * k + Vector2(0, -8.0 - 12.0 * uu - float(j) * 3.0) * k, (9.0 + 22.0 * uu + float(j) * 2.0) * k, 0.26 * pow(1.0 - uu, 1.2) * (1.0 - float(j) * 0.12), Color(0.77, 0.71, 0.61))
		# 火箭弹拖尾
		if age >= 0.0 and age <= fl + 0.02:
			var u := _cl(age / fl)
			var S := A + dir * r * 0.62
			var ctrl := Vector2((S.x + E.x) * 0.5 + 24.0 * k, minf(S.y, E.y) - (200.0 + float((i * 17) % 3) * 12.0) * k)
			for j in range(1, 10):
				var uj := u - float(j) * 0.032
				if uj <= 0.0:
					continue
				var pk := _bez2(S, ctrl, E, uj)
				_smoke(pk, (3.4 + float(j) * 0.85) * k, 0.24 * (1.0 - float(j) / 11.0), Color(0.9, 0.87, 0.8))
			var p := _bez2(S, ctrl, E, u)
			var p0 := _bez2(S, ctrl, E, maxf(0.0, u - 0.025))
			var ra := (p - p0).angle()
			_glow(p, (12.0 + 6.0 * sin(u * PI)) * k, Color(1.0, 0.72, 0.3), 0.95)
			draw_line(p - Vector2.from_angle(ra) * (28.0 + 10.0 * sin(u * PI)) * k, p, Color(1.0, 0.8, 0.45, 0.85), 4.2 * k, true)
		# 爆炸
		_explosion(E, t - imp, 0.74 + float(i % 3) * 0.06, int(s["seed"]) + 40 + i)
	_counter(str(s.get("uid", "")), A - dir * 6.0 * k * _rocket_recoil(t, times), r * 1.35, 0.0)
	if t >= 1.82 and t < 2.7:
		_flash_rect(C, r * 1.35, exp(-(t - 1.82) * 8.0) * 0.45)


func _rocket_recoil(t: float, times: Array) -> float:
	var rec := 0.0
	for at in times:
		var a := t - float(at)
		if a >= 0.0 and a < 0.26:
			rec = maxf(rec, exp(-a * 17.0))
	return rec


# ---------------------------------------------------------------- 场景 12-14 多机随机方向单格空袭
func _flight_pos(fl: Dictionary, s: float) -> Dictionary:
	var u := (s + float(fl["d0"])) / (float(fl["d0"]) + float(fl["d1"]))
	var t := float(fl["t0"]) + _cl(u) * float(fl["dur"])
	var ang := float(fl["ang"])
	var dir := Vector2.from_angle(ang)
	var perp := Vector2(-dir.y, dir.x)
	var uu := _cl((t - float(fl["t0"])) / float(fl["dur"]))
	var s2 := lerpf(-float(fl["d0"]), float(fl["d1"]), uu)
	var lat := float(fl["lat"]) + float(fl["bend"]) * sin(uu * PI)
	return {"t": t, "s": s2, "u": uu, "ang": ang, "dir": dir, "perp": perp, "lat": lat,
		"x": dir.x * s2 + perp.x * lat, "y": dir.y * s2 + perp.y * lat}


func _build_air(s: Dictionary) -> void:
	if s.has("built"):
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = int(s["seed"]) * 197 + 3
	var plane := str(s.get("plane", ""))
	# 每次空袭事件只出一架飞机；玩家点了几枚空袭就会触发几个事件，各架从随机方向进场。
	var base_ang := rng.randf() * TAU
	var flights: Array = []
	# IC：普通空袭＝扫射＋投弹；拆分空袭（1.9b 拆分子）只有扫射、不投弹。
	var is_break := bool(s.get("breakdown", false))
	var af: Dictionary = {"plane": plane, "width": 152.0 if not is_break else 156.0, "ang": base_ang,
		"d0": 780.0 + rng.randf() * 20.0, "d1": 540.0, "lat": rng.randf_range(-26.0, 26.0),
		"bend": rng.randf_range(-14.0, 14.0), "t0": 0.10, "dur": 2.35, "sRel": -170.0,
		"strafe": {"count": 12 if is_break else 8, "gap": 0.075, "delay": 0.20 if is_break else 0.26}}
	if not is_break:
		af["bombs"] = {"count": 1, "gap": 0.0, "flight": 1.16, "scale": 0.86,
			"offsets": [Vector2(rng.randf_range(-12, 12), rng.randf_range(-10, 10))]}
	flights.append(af)
	s["flights"] = flights
	var impacts: Array = []
	var bombs: Array = []
	var rockets: Array = []
	var strafes: Array = []
	for fi in flights.size():
		var fl: Dictionary = flights[fi]
		if fl.has("rockets"):
			var rk: Dictionary = fl["rockets"]
			var info := _flight_pos(fl, float(fl["sRel"]))
			for k in int(rk["count"]):
				var at := float(info["t"]) + float(k) * float(rk["gap"])
				var off: Vector2 = rk["offsets"][k % rk["offsets"].size()]
				var flight := float(rk["flight"]) + float(k % 2) * 0.04
				var seed_i := int(s["seed"]) + fi * 40 + k
				rockets.append({"fl": fi, "at": at, "flight": flight, "off": off, "seed": seed_i, "scale": float(rk["scale"])})
				impacts.append({"at": at + flight, "off": off, "scale": float(rk["scale"]) * 0.92, "seed": seed_i + 5000, "scorch": 0.55})
		if fl.has("bombs"):
			var bm: Dictionary = fl["bombs"]
			var info2 := _flight_pos(fl, float(fl["sRel"]))
			for k in int(bm["count"]):
				var at2 := float(info2["t"]) + float(k) * float(bm["gap"])
				var off2: Vector2 = bm["offsets"][k % bm["offsets"].size()] * 0.9
				bombs.append({"fl": fi, "at": at2, "flight": float(bm["flight"]), "off": off2,
					"seed": int(s["seed"]) + fi * 40 + k + 20, "scale": float(bm["scale"])})
				impacts.append({"at": at2 + float(bm["flight"]), "off": off2, "scale": float(bm["scale"]), "seed": int(s["seed"]) + fi * 40 + k + 20 + 5000, "scorch": 0.85})
		if fl.has("strafe"):
			var st: Dictionary = fl["strafe"]
			# 所有扫射必须在飞机飞过目标格之前、朝机头前方目标格打出；提前到更远的进场点开火，
			# 并按“到达目标格前的剩余时间”压缩弹距，避免越过后向后扫射。
			var st_from := -330.0
			var info3 := _flight_pos(fl, st_from)
			var pass_dt := (-st_from) / (float(fl["d0"]) + float(fl["d1"])) * float(fl["dur"])
			var max_fire := maxf(0.08, pass_dt - 0.14)
			var st_count := int(st["count"])
			var gap_eff := minf(float(st["gap"]), maxf(0.015, (max_fire - 0.02) / float(maxi(1, st_count - 1))))
			var start_t := float(info3["t"]) + 0.02
			for k in st_count:
				var at3 := start_t + float(k) * gap_eff
				var ang3 := float(k) * 2.399 + float(fi) * 0.8
				var d3 := sqrt(fmod(float(k) * 0.37 + float(fi) * 0.19, 1.0)) * 29.0
				strafes.append({"fl": fi, "at": at3, "flight": 0.09, "off": Vector2.from_angle(ang3) * d3,
					"seed": int(s["seed"]) + fi * 40 + k + 70})
	s["impacts"] = impacts
	s["bombs"] = bombs
	s["rockets"] = rockets
	s["strafes"] = strafes
	s["built"] = true


func _draw_air_strike(s: Dictionary, t: float) -> void:
	var hx := str(s.get("hx", ""))
	if not board.state.hexes.has(hx):
		return
	_build_air(s)
	var C := _hc(hx)
	var r: float = _r()
	var k := r / 51.5
	var flights: Array = s["flights"]
	_hex_mark(C, t, Color(1.0, 0.52, 0.28, 0.66), r * 0.92, Color(1.0, 0.55, 0.24), 0.11, 2.4)
	# 目标受弹震动/闪白
	var flash := 0.0
	var shake := Vector2.ZERO
	for it in s["impacts"]:
		var a := t - float(it["at"])
		if a >= 0.0 and a < 0.5:
			flash = maxf(flash, exp(-a * 13.0))
			if a < 0.45:
				shake += Vector2(sin(a * 44.0), cos(a * 38.0)) * 6.0 * k * exp(-a * 7.0)
		_scorch(C + it["off"] * k, a, float(it["scorch"]))
	# 扫射（先画）
	for st in s["strafes"]:
		var age := t - float(st["at"])
		if age < 0.0 or age > 0.9:
			continue
		var fl: Dictionary = flights[int(st["fl"])]
		var fp := _flight_pos(fl, _s_at_t(fl, float(st["at"])))
		var target_pt: Vector2 = C + st["off"] * k
		var nose: Vector2 = C + Vector2(float(fp["x"]), float(fp["y"])) * k + Vector2.from_angle(float(fp["ang"])) * 34.0 * k
		# 机头/机翼枪口只能向前扫射：目标在机尾后方时这一发不画（禁止越过目标格向后扫射）。
		if (target_pt - nose).dot(Vector2(float(fp["dir"].x), float(fp["dir"].y))) <= 6.0 * k:
			continue
		var aim3 := (target_pt - nose).angle()
		var u := _cl(age / float(st["flight"]))
		if u < 1.0:
			_tracer(nose, target_pt, u, 1.9, Color(1.0, 0.77, 0.38))
			_muzzle(nose, aim3, age, 0.07, 0.32, int(st["seed"]))
		else:
			var ia := age - 0.09
			if ia < 0.55:
				var uu := _cl(ia / 0.55)
				if ia < 0.12:
					_muzzle(target_pt + Vector2(0, 4) * k, float(st["seed"]) * 1.3, ia, 0.12, 0.34, int(st["seed"]) + 3)
				for j in 2:
					var rr := RandomNumberGenerator.new()
					rr.seed = int(st["seed"]) * 17 + j * 5
					_smoke(target_pt + Vector2((rr.randf() - 0.5) * 16.0, -6.0 - rr.randf() * 16.0 * uu + 4.0) * k, (4.0 + 11.0 * uu) * k, 0.36 * pow(1.0 - uu, 1.3), Color(0.69, 0.62, 0.51))
	# 地面爆炸（压在飞机下面）
	for it in s["impacts"]:
		_explosion(C + it["off"] * k, t - float(it["at"]), float(it["scale"]), int(it["seed"]))
	# 航弹
	for b in s["bombs"]:
		var age2 := t - float(b["at"])
		if age2 < 0.0 or age2 > float(b["flight"]) + 0.03:
			continue
		var fl2: Dictionary = flights[int(b["fl"])]
		var fp2 := _flight_pos(fl2, _s_at_t(fl2, float(b["at"])))
		var start := C + Vector2(float(fp2["x"]), float(fp2["y"])) * k + Vector2.from_angle(float(fp2["ang"])) * 14.0 * k
		var dst: Vector2 = C + b["off"] * k
		var ctrl := Vector2((start.x + dst.x) * 0.5 - 14.0 * k, (start.y + dst.y) * 0.5 + 40.0 * k)
		if age2 < 0.4:
			_smoke(start, (6.0 + 9.0 * age2) * k, 0.24 * (1.0 - age2 / 0.4), Color(0.91, 0.89, 0.82))
		var u2 := _cl(age2 / float(b["flight"]))
		if u2 < 1.0:
			for j in range(1, 5):
				var uj := u2 - float(j) * 0.04
				if uj > 0.0:
					var pk := _bez2(start, ctrl, dst, uj)
					_smoke(pk, (2.4 + float(j) * 0.6) * k, 0.12 * (1.0 - float(j) / 6.0), Color(0.94, 0.91, 0.85))
			var p := _bez2(start, ctrl, dst, u2)
			var dd := _bez2(start, ctrl, dst, minf(1.0, u2 + 0.02)) - p
			_bomb(p, (dd.angle() if dd.length() > 0.01 else PI * 0.5) + PI * 0.5, (0.85 + 0.34 * u2) * k)
	# 火箭弹
	for rk in s["rockets"]:
		var age3 := t - float(rk["at"])
		if age3 < 0.0 or age3 > float(rk["flight"]) + 0.03:
			continue
		var fl3: Dictionary = flights[int(rk["fl"])]
		var fp3 := _flight_pos(fl3, _s_at_t(fl3, float(rk["at"])))
		var S: Vector2 = C + Vector2(float(fp3["x"]), float(fp3["y"])) * k + Vector2.from_angle(float(fp3["ang"])) * 30.0 * k
		var dst2: Vector2 = C + rk["off"] * k
		var ctrl2 := Vector2((S.x + dst2.x) * 0.5 + 8.0 * k, (S.y + dst2.y) * 0.5 - 12.0 * k)
		var u3 := _cl(age3 / float(rk["flight"]))
		for j in range(1, 8):
			var uj2 := u3 - float(j) * 0.036
			if uj2 <= 0.0:
				continue
			var pk2 := _bez2(S, ctrl2, dst2, uj2)
			_smoke(pk2, (3.0 + float(j) * 0.72) * k, 0.22 * (1.0 - float(j) / 9.0), Color(0.89, 0.87, 0.82))
		var p2 := _bez2(S, ctrl2, dst2, u3)
		var p0 := _bez2(S, ctrl2, dst2, maxf(0.0, u3 - 0.025))
		_glow(p2, (10.0 + 5.0 * sin(u3 * PI)) * k, Color(1.0, 0.72, 0.3), 0.95)
		if p2.distance_to(p0) > 0.5:
			draw_line(p2 - Vector2.from_angle((p2 - p0).angle()) * (24.0 + 8.0 * sin(u3 * PI)) * k, p2, Color(1.0, 0.8, 0.45, 0.85), 3.8 * k, true)
	# 飞机编队
	for fi in flights.size():
		var fl4: Dictionary = flights[fi]
		var tt := t
		if tt < float(fl4["t0"]) or tt > float(fl4["t0"]) + float(fl4["dur"]):
			continue
		var u4 := (tt - float(fl4["t0"])) / float(fl4["dur"])
		var dir := Vector2.from_angle(float(fl4["ang"]))
		var perp := Vector2(-dir.y, dir.x)
		var s4 := lerpf(-float(fl4["d0"]), float(fl4["d1"]), _cl(u4))
		var lat := float(fl4["lat"]) + float(fl4["bend"]) * sin(_cl(u4) * PI)
		var pos: Vector2 = C + (dir * s4 + perp * lat) * k
		var alpha := minf(1.0, (tt - float(fl4["t0"])) / 0.18) * minf(1.0, (float(fl4["t0"]) + float(fl4["dur"]) - tt) / 0.18)
		var rot := float(fl4["ang"]) + PI * 0.5
		_aircraft(str(fl4["plane"]), pos, rot, float(fl4["width"]) * k, _cl(alpha), true, sin(t * 2.2 + float(fi)) * 0.04)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		# 螺旋桨盘
		_ring_at(pos + Vector2.from_angle(float(fl4["ang"])) * float(fl4["width"]) * 0.39 * k, float(fl4["width"]) * 0.15 * k, Color(0.93, 0.95, 0.87, 0.16 * _cl(alpha)), 1.4 * k, 0.22)
	if flash > 0.02:
		_flash_rect(C + shake, r * 1.4, flash * 0.55)


func _s_at_t(fl: Dictionary, t: float) -> float:
	var u := _cl((t - float(fl["t0"])) / float(fl["dur"]))
	return lerpf(-float(fl["d0"]), float(fl["d1"]), u)


# ---------------------------------------------------------------- 战后挺进
# ---------------------------------------------------------------- 场景 22 战后挺进
func _draw_advance(s: Dictionary, t: float) -> void:
	var hx := str(s.get("hx", ""))
	var from_hx := str(s.get("from_hx", ""))
	if not board.state.hexes.has(hx) or not board.state.hexes.has(from_hx):
		return
	var A := _hc(from_hx)
	var B := _hc(hx)
	var r: float = _r()
	var k := r / 51.5
	var w := maxf(14.0, r * 1.35)
	var uid := str(s.get("uid", ""))
	var cat := _march_category(uid)
	var heavy := cat == "tank" or cat == "ship"
	var u := _cl(t / ADV_TRAVEL)
	var e := u * u * (3.0 - 2.0 * u)
	var dirv := (B - A).normalized()
	if dirv == Vector2.ZERO:
		dirv = Vector2.RIGHT
	var perp := Vector2(-dirv.y, dirv.x)
	var p := A.lerp(B, e)
	if u < 1.0:
		# 目标格提示 + 算子滑入 + 贴地影
		_hex_mark(B, t, Color(1.0, 0.86, 0.48, 0.75), r * 0.95, Color(1.0, 0.8, 0.36), 0.08, 2.4)
		var hop := -sin(e * PI) * r * (0.10 if heavy else 0.075)
		var draw_p := p + Vector2(0, hop)
		_soft_shadow(p + Vector2(0, r * 0.20), w * 0.46, w * 0.17, 0.26 + 0.10 * absf(sin(e * PI)))
		# 尾随扬尘
		for j in 5:
			var uj := e - float(j + 1) * 0.105
			if uj <= 0.0:
				continue
			var age := (e - uj) * ADV_TRAVEL
			var pj := A.lerp(B, uj) + perp * (sin(float(j) * 2.1 + float(s.get("id", 0))) * r * 0.10)
			_dust(pj + Vector2(0, r * 0.14), age, int(s.get("seed", 1)) + j * 9,
				k * (0.78 if heavy else 0.52), 0.55, 6, 0.55)
		# 速度线
		var spd := sin(e * PI)
		if spd > 0.08:
			for li in [-1.0, 0.0, 1.0]:
				var lf: float = float(li)
				var off := perp * lf * w * 0.28
				var ln := w * (0.65 + 0.25 * spd) * (0.6 + 0.4 * absf(lf))
				var stt := p - dirv * (w * 0.48) + off
				draw_line(stt, stt - dirv * ln, Color(1.0, 0.93, 0.74, 0.34 * spd), maxf(1.0, 1.8 * k), true)
		var rot := clampf(dirv.x * 0.16 * spd, -0.18, 0.18)
		_counter(uid, draw_p, w, rot)
		# 行进箭头
		var au := _cl(u * 1.1)
		var ap := A.lerp(B, au)
		for ci in 2:
			var cp := ap - dirv * float(ci) * w * 0.24
			var al := (0.55 - float(ci) * 0.22) * spd
			if al > 0.02:
				var c1 := cp + dirv * w * 0.14
				var c2 := cp - dirv * w * 0.02 + perp * w * 0.13
				var c3 := cp - dirv * w * 0.02 - perp * w * 0.13
				draw_polyline(PackedVector2Array([c2, c1, c3]), Color(1.0, 0.9, 0.62, al), maxf(1.2, 2.0 * k), true)
	# 落位冲击环与扬尘
	var ta := t - ADV_TRAVEL
	if ta >= 0.0:
		var aa := _cl(ta / 0.38)
		if aa < 1.0:
			_ring_at(B + Vector2(0, r * 0.20), r * (0.34 + 0.85 * _ease_out(aa)),
				Color(1.0, 0.88, 0.56, (1.0 - aa) * 0.75), maxf(1.4, 2.8 * k), 0.42)
			_dust(B + Vector2(0, r * 0.16), ta, int(s.get("seed", 1)) + 31,
				k * (0.9 if heavy else 0.62), 0.85, 10, 0.85)


# ---------------------------------------------------------------- 场景 22 两栖登陆（7.6c）
## 登陆艇自海面驶入沿海格、触滩、放下艏跳板，算子沿跳板下船落格，艇再退入海中。
## 海的方向取自该格的 Ocean 邻格（`_landing_dir`），艇的来向随海岸线变化，不是固定从左来。
func _draw_landing(s: Dictionary, t: float) -> void:
	var hx := str(s.get("hx", ""))
	if not board.state.hexes.has(hx):
		return
	var C := _hc(hx)
	var r: float = _r()
	var k := r / 51.5
	var dir: Vector2 = s.get("dir", Vector2.DOWN)
	if dir.length() < 0.001:
		dir = Vector2.DOWN
	dir = dir.normalized()
	var perp := Vector2(-dir.y, dir.x)
	var inward := -dir                          # 艇的前进方向（朝岸）
	var rot := atan2(inward.x, -inward.y)       # 贴图船头朝上，转到朝向岸
	var uid := str(s.get("uid", ""))
	var tex := _land_tex(str(s.get("craft", "lcu_nato")))
	var rng := RandomNumberGenerator.new()
	rng.seed = int(s.get("seed", 1)) * 41 + 7
	var ph := float(int(s.get("seed", 1))) * 0.9

	# 艇体尺寸：艇长按 2.15 格定，宽度受长宽比约束（真实艇太细，略压窄一点才像棋子）
	var hh := r * 2.15
	var ww := r * 1.05
	if tex != null:
		ww = hh * float(tex.get_width()) / float(maxi(1, tex.get_height()))
		ww = clampf(ww, r * 0.86, r * 1.30)

	# 触滩时艏柱贴在海侧格边，艇身留在海上（艇心偏海侧半个艇长）
	var bow_shore := C + dir * r * 0.94
	var pos_beach := bow_shore + dir * hh * 0.5
	var pos_start := bow_shore + dir * (hh * 0.5 + r * 2.30)

	# ---------------- 岸线泡沫：贴在海侧格边，艇来了更亮
	var shore_a := _cl((t - 0.05) / 0.5) * (1.0 - _cl((t - 5.30) / 1.10))
	if shore_a > 0.01:
		for i in 30:
			var fj := (float(i) / 29.0 - 0.5) * 2.0
			var n1 := sin(float(i) * 7.3 + ph * 3.0)
			var n2 := sin(float(i) * 3.1 + ph * 1.7)
			var pj: Vector2 = C + dir * (r * (0.94 + 0.035 * n1 + 0.05 * n2)) + perp * (fj * r * 0.72 + n1 * r * 0.04)
			var pulse := 0.70 + 0.30 * sin(t * 2.2 + float(i) * 1.9 + ph)
			_blob(pj, r * 0.072, 0.50 * shore_a * pulse, Color(0.94, 0.97, 1.0))
			if i % 4 == 0:
				_blob(pj + dir * r * 0.06, r * 0.040, 0.30 * shore_a, Color(1.0, 1.0, 1.0))

	# ---------------- 航行 / 触滩 / 后退
	var pos := pos_beach
	var alpha := 1.0
	var bob := 0.0
	var speed := 0.0
	if t < LAND_TOUCH:
		var u := _cl(t / LAND_TOUCH)
		pos = pos_start.lerp(pos_beach, lerpf(u, _ease_out(u), 0.45))
		speed = 1.0 - u * 0.85
		bob = sin(t * 3.0 + ph) * r * 0.018 * (1.0 - u * 0.6)
	elif t < LAND_BACK:
		pos = pos_beach + dir * r * 0.02 * _cl((t - LAND_TOUCH) / 0.30)
		bob = sin(t * 5.2 + ph) * r * 0.006 * (1.0 - _cl((t - LAND_TOUCH) / 0.5))
	else:
		var u2 := _cl((t - LAND_BACK) / 1.55)
		pos = (pos_beach + dir * r * 0.02).lerp(pos_start, _ease_out(u2) * 0.82)
		alpha = 1.0 - _cl((u2 - 0.58) / 0.42)
		speed = 0.95 * (1.0 - u2 * 0.25)
		bob = sin(t * 3.4 + ph) * r * 0.016

	# 尾流：艇后一串泡沫团 + 人字浪
	if alpha > 0.3:
		for i in 7:
			var back := dir * hh * (0.42 + float(i) * 0.30)
			var wob := sin(float(i) * 1.7 + t * 2.0 + ph) * r * 0.09
			var pw: Vector2 = pos + back + perp * wob
			var aw := (0.34 - float(i) * 0.036) * maxf(speed, 0.22) * alpha
			if aw > 0.01:
				_blob(pw, r * (0.20 + 0.05 * float(i)), aw, Color(0.88, 0.94, 0.96))

	# 艏浪：艇还在走时艏柱两侧翻白
	if speed > 0.05 and t < LAND_TOUCH + 0.2:
		for sgn in [-1.0, 1.0]:
			var bp: Vector2 = pos - dir * hh * 0.42 + perp * float(sgn) * ww * 0.42
			_blob(bp, r * (0.16 + 0.10 * speed), 0.30 * speed * alpha, Color(1.0, 1.0, 1.0))

	# 艇体：水面投影 + 贴图
	pos += Vector2(0.0, bob)
	if tex != null and alpha > 0.01:
		draw_set_transform(pos + Vector2(0.10, 0.16) * r, rot, Vector2.ONE)
		draw_texture_rect(tex, Rect2(-ww * 0.5, -hh * 0.5, ww, hh), false,
			Color(0.03, 0.05, 0.06, 0.26 * alpha))
		draw_set_transform(pos, rot, Vector2.ONE)
		draw_texture_rect(tex, Rect2(-ww * 0.5, -hh * 0.5, ww, hh), false,
			Color(1, 1, 1, alpha))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# 触滩：浪花炸开 + 冲击环
	if t >= LAND_TOUCH and t < LAND_TOUCH + 0.90:
		var ub := (t - LAND_TOUCH) / 0.90
		# 水花：沿艏柱朝海侧半圆抛起再落下的水珠
		for i in 13:
			var a0 := -PI * 0.5 + (float(i) / 12.0 - 0.5) * 2.7
			var v := 0.60 + rng.randf() * 0.55
			var tau := ub * (1.05 + 0.30 * float(i % 3))
			if tau > 1.0:
				continue
			var d0: Vector2 = dir.rotated(a0)
			var px: Vector2 = bow_shore + d0 * r * (0.10 + v * 0.62 * tau)
			var py := -sin(tau * PI) * r * (0.26 + v * 0.34)
			var al := 0.90 * (1.0 - tau * tau)
			_blob(px + Vector2(0, py), r * (0.048 + 0.024 * v), al, Color(0.93, 0.97, 1.0))
			draw_line(px + Vector2(0, py), px + Vector2(0, py - r * (0.03 + 0.03 * v)),
				Color(1, 1, 1, al * 0.55), maxf(1.0, 1.8 * k), true)

	# 艏跳板：触滩后放下，算子落位后收起
	if t >= LAND_TOUCH - 0.05 and t < LAND_BACK + 0.35:
		var ur := _cl((t - (LAND_TOUCH - 0.05)) / 0.34)
		if t > LAND_BACK:
			ur = 1.0 - _cl((t - LAND_BACK) / 0.30)
		if ur > 0.01:
			var len_r := r * (0.10 + 0.62 * _ease_out(ur))
			var p0: Vector2 = bow_shore
			var p1: Vector2 = bow_shore - dir * len_r
			var hw0: float = ww * 0.20 * (0.55 + 0.45 * ur)
			var hw1: float = ww * 0.29 * (0.55 + 0.45 * ur)
			var quad := PackedVector2Array([p0 + perp * hw0, p0 - perp * hw0,
				p1 - perp * hw1, p1 + perp * hw1])
			draw_colored_polygon(quad, Color(0.22, 0.23, 0.23, 0.92 * ur))
			draw_polyline(PackedVector2Array([quad[3], quad[2], quad[1], quad[0]]),
				Color(0.56, 0.58, 0.55, 0.80 * ur), maxf(1.0, 1.4 * k), true)
			for ti in 4:
				var tt := (float(ti) + 1.0) / 5.0
				var c0: Vector2 = p0.lerp(p1, tt)
				var hh2 := lerpf(hw0, hw1, tt) * 0.84
				draw_line(c0 + perp * hh2, c0 - perp * hh2,
					Color(0.48, 0.50, 0.48, 0.45 * ur), maxf(1.0, 1.2 * k), true)

	# 算子下船：从跳板脚滑进格心，落位后交还真算子（is_unit_hidden 放行）
	if uid != "" and t >= LAND_RAMP and t < LAND_DONE + 0.10:
		var uo := _cl((t - LAND_RAMP) / (LAND_DONE - LAND_RAMP))
		var eo := uo * uo * (3.0 - 2.0 * uo)
		var from_p: Vector2 = bow_shore - dir * r * 0.34
		var pp: Vector2 = from_p.lerp(C, eo)
		var hop := -sin(eo * PI) * r * 0.055
		_soft_shadow(pp + Vector2(0, r * 0.16), r * 0.34, r * 0.13, 0.22)
		_counter(uid, pp + Vector2(0, hop), r * 1.24)
		if uo > 0.05:
			_dust(pp + Vector2(0, r * 0.12), (t - LAND_RAMP) * 0.6,
				int(s.get("seed", 1)) + 5, k * 0.45, 0.5, 5, 0.35)
	if t >= LAND_DONE and t < LAND_DONE + 0.55:
		var ud := (t - LAND_DONE) / 0.55
		_ring_at(C + Vector2(0, r * 0.12), r * (0.30 + 0.70 * _ease_out(ud)),
			Color(0.92, 0.97, 1.0, 0.50 * (1.0 - ud)), maxf(1.2, 2.4 * k), 0.42)


# ---------------------------------------------------------------- 场景 20 舰炮齐射
func _draw_shipgun(s: Dictionary, t: float) -> void:
	var hx := str(s.get("hx", ""))
	if not board.state.hexes.has(hx):
		return
	var C := _hc(hx)
	var r: float = _r()
	var k := r / 51.5
	var from_hx := str(s.get("from_hx", ""))
	var A := _hc(from_hx) if from_hx != "" and board.state.hexes.has(from_hx) else C + Vector2(-330, 110) * k
	if A.distance_to(C) < r * 1.5:
		A = C + Vector2(-330, 110) * k
	var uid := str(s.get("uid", ""))
	var dir := (C - A).normalized()
	_hex_mark(C, t, Color(1.0, 0.52, 0.28, 0.66), r * 0.98, Color(1.0, 0.5, 0.25), 0.08, 2.2)
	# 舰体（锚定在出发格，带轻微后坐/摇晃）
	var fire_t := 0.50
	var fa := t - fire_t
	var rec := 0.0
	var shake := 0.0
	if fa >= 0.0 and fa < 0.6:
		rec = exp(-fa * 8.0) * (1.0 - exp(-fa * 40.0))
		shake = sin(fa * 38.0) * exp(-fa * 7.0)
	var ap := A - dir * 8.0 * rec * k
	var wcyc := fmod(t * 0.42, 1.0)
	_ring_at(A + Vector2(0, r * 0.30), r * (0.72 + 0.26 * wcyc), Color(0.86, 0.95, 0.98, 0.34 * (1.0 - wcyc)), 1.6 * k, 0.40)
	_ring_at(A + Vector2(0, r * 0.24), r * (0.58 + 0.06 * sin(t * 2.6)), Color(0.9, 0.97, 0.99, 0.42), 1.4 * k, 0.42)
	if uid != "":
		_counter(uid, ap, r * 1.35, shake * 0.04)
	else:
		draw_colored_polygon(PackedVector2Array([ap + Vector2(-34, 14) * k, ap + Vector2(30, 14) * k, ap + Vector2(38, 0) * k, ap + Vector2(30, -14) * k, ap + Vector2(-34, -14) * k]), Color(0.36, 0.38, 0.4))
	# 齐射炮口焰 + 烟
	for j in 4:
		var at := fire_t + float(j) * 0.03
		var a := t - at
		if a >= 0.0 and a < 0.3:
			var mp := ap + dir * r * 0.5 + Vector2.from_angle(dir.angle() + PI * 0.5) * (float(j) - 1.5) * 9.0 * k
			_muzzle(mp, dir.angle() + float(j - 2) * 0.04, a, 0.26, 1.0, int(s["seed"]) + j)
	for j in 6:
		var u := _cl((fa - float(j) * 0.04) / 1.7)
		if fa >= 0.0 and u > 0.0 and u < 1.0:
			_smoke(ap + dir * (r * 0.5 + 80.0 * u) * k + Vector2(0, -34.0 * u) * k, (14.0 + 34.0 * u) * k, 0.28 * pow(1.0 - u, 1.25), Color(0.75, 0.72, 0.64))
	# 四发舰炮弹道（落点围绕目标格）
	var shots := [
		{"at": 1.15, "flight": 1.10, "off": Vector2(-14, -8), "sc": 0.92},
		{"at": 1.70, "flight": 1.15, "off": Vector2(12, -12), "sc": 0.86},
		{"at": 2.25, "flight": 1.13, "off": Vector2(-10, 10), "sc": 0.90},
		{"at": 2.89, "flight": 1.12, "off": Vector2(16, 8), "sc": 0.88},
	]
	for i in shots.size():
		var sh: Dictionary = shots[i]
		var at2 := float(sh["at"])
		var fl := float(sh["flight"])
		var off3: Vector2 = sh["off"]
		var E := C + off3 * k
		var S := ap + dir * r * 0.55
		_scorch(E, t - (at2 + fl), 0.68)
		if t >= at2 and t <= at2 + fl + 0.03:
			var u2 := _cl((t - at2) / fl)
			var ctrl := Vector2(lerpf(S.x, E.x, 0.5), minf(S.y, E.y) - 180.0 * k)
			for j in range(1, 8):
				var uj := u2 - float(j) * 0.03
				if uj <= 0.0:
					continue
				var pk := _bez2(S, ctrl, E, uj)
				_smoke(pk, (3.2 + float(j) * 0.9) * k, 0.17 * (1.0 - float(j) / 10.0), Color(0.87, 0.84, 0.77))
			var p := _bez2(S, ctrl, E, u2)
			var pp := _bez2(S, ctrl, E, maxf(0.0, u2 - 0.03))
			_glow(p, 14.0 * k, Color(1.0, 0.74, 0.3), 0.9)
			if p.distance_to(pp) > 0.5:
				draw_line(p - Vector2.from_angle((p - pp).angle()) * 30.0 * k, p, Color(1.0, 0.83, 0.45, 0.8), 4.4 * k, true)
		_explosion(E, t - (at2 + fl), float(sh["sc"]), int(s["seed"]) + 90 + i)
	# 落水水柱（目标若在海上可额外白柱，这里统一加沿海涟漪）
	var first_hit := 2.25
	if t >= first_hit and t < first_hit + 3.0:
		var u3 := (t - first_hit) / 3.0
		_ring_at(C + Vector2(0, r * 0.2), r * (0.5 + 1.1 * _ease_out(u3)), Color(0.86, 0.93, 0.96, 0.5 * (1.0 - u3)), 2.2)


# ---------------------------------------------------------------- 7.5b 核打击
## 蘑菇云云体：纯程序化体积云，**不拼任何贴图**。
## 物理读法：一团团致密烟团从地面被"抽"上去堆成柱，到顶后被顶向四周翻卷成伞盖
## （中心隆起、外圈下垂并继续向外滚），整朵云的高度、宽度都随时间生长。
## 每一团都是"软边团 + 背光压边 + 受光高光"的球（`_lobe`/`_orb_dense`），
## 靠球与球之间的暗沟、上下明暗梯度读出立体，而不是一张平图。
## 写实烟团贴图：image_gen 出的透明底浓烟团（左上受光），核云按粒子方式堆出来的基本颗粒
func _billow_tex(k: int) -> Texture2D:
	if _btex.is_empty():
		for i in 3:
			var pth := "res://assets/fx/nuke/billow_%d.png" % (i + 1)
			_btex.append(load(pth) if ResourceLoader.exists(pth) else _puff_tex())
	return _btex[abs(k) % _btex.size()]


## 画一颗写实烟团：rad 为半边长，bright 调明暗（>1 提亮，<1 压暗），alpha 调浓淡
func _billow(pos: Vector2, rad: float, k: int, bright: float, alpha: float) -> void:
	if alpha <= 0.004 or rad <= 0.4:
		return
	var b := clampf(bright, 0.20, 1.70)
	draw_texture_rect(_billow_tex(k), Rect2(pos - Vector2(rad, rad), Vector2(rad, rad) * 2.0), false,
		Color(b, b, b * 1.02, clampf(alpha, 0.0, 1.0)))


## 核爆蘑菇云：柱自地面往上滚、到顶后铺成伞盖。全部是写实烟团粒子的位置/尺寸/浓淡随时间变化，
## 不做整图缩放、不做两张图交叉淡入。
## 核爆"球"的上升轨迹：火球与烟球走同一条路（同一坐标），火退烟接才不断开。
func _nuke_head_y(gnd_y: float, r: float, ta: float) -> float:
	var t: float = maxf(ta, 0.0)
	var rise: float = _ease_out(_cl(t / 3.60))
	return gnd_y + r * 0.15 - r * 2.15 * rise - r * 0.20 * _cl((t - 4.20) / 5.00)


func _nuke_head_r(r: float, ta: float) -> float:
	var t: float = maxf(ta, 0.0)
	return r * (0.40 + 0.60 * _ease_out(_cl(t / 2.10)))


func _nuke_vol(gnd: Vector2, r: float, ta: float, ang: float, fade: float) -> void:
	if fade <= 0.01 or ta < 0.45:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 90210
	var base_y: float = gnd.y + r * 0.80
	var grow: float = _cl((ta - 0.45) / 0.80)                 # 烟球从火球里长出来的那 0.8 s
	var hy: float = _nuke_head_y(gnd.y, r, ta)                # 球心：和火球完全同一个位置
	var hr: float = _nuke_head_r(r, ta)
	var spread: float = _ease_in_out(_cl((ta - 1.70) / 2.90))
	var late: float = _cl((ta - 7.00) / 4.20)
	var Rc: float = r * (0.20 + 1.18 * spread) * (1.0 + 0.12 * late)
	var capH: float = r * (0.30 + 1.16 * spread)
	var cap_y: float = hy - r * 0.30 * late

	# ---- 1) 球体：就长在火球的位置上。火球先把它整个盖住，火一退（同一位置）露出的就是烟，
	#      所以"火光变烟球"是同一个球在冷却，不是两个东西交接。
	var ball_n := 30
	for i in ball_n:
		var th: float = float(i) * 2.39996 + ang + ta * 0.05
		var rr: float = sqrt((float(i) + 0.5) / float(ball_n))
		var dome: float = sqrt(maxf(0.0, 1.0 - rr * rr))
		var bx: float = gnd.x + cos(th) * hr * rr * 0.98
		var by: float = hy + sin(th) * hr * rr * 0.92 - hr * 0.12 * dome
		var side: float = _cl(0.5 - cos(th) * 0.5)
		var bright: float = 0.60 + 0.24 * dome + 0.10 * side
		# 顶部先露烟、底部还压着火：dome 越大越早显形
		var a2: float = fade * grow * (0.44 + 0.52 * dome) * (1.0 - 0.55 * late)
		_billow(Vector2(bx, by), hr * (0.46 + 0.26 * dome), i, bright, a2)

	# ---- 2) 烟柱 = 球升过之后留下的尾迹：沿"球在 age 秒前的位置"排一圈烟团，
	#      越老越靠下、越细、越暗。球一直在升，柱就一直在往下续。
	var trail_n := 24
	var top_y: float = hy + hr * 0.55
	for i in trail_n:
		var u0: float = float(i) / float(trail_n)
		var u: float = fmod(u0 + ta * 0.14, 1.0)              # 柱身持续向上滚
		var ty: float = lerpf(base_y - r * 0.04, top_y, u)     # 柱底钉地、柱顶接进球心下方
		var tx: float = gnd.x + sin(u * 3.1 + ang + float(i) * 2.3) * r * 0.075
		var trad: float = hr * (0.34 + 0.26 * u)               # 越靠下越细，柱比球窄得多
		var tb: float = 0.64 + 0.14 * u
		var taa: float = fade * grow * (0.60 + 0.34 * u) * (1.0 - 0.50 * late)
		_billow(Vector2(tx, ty), trad, i + 3, tb, taa)

	# ---- 3) 伞盖：球升到高位后从球顶向四周翻卷成穹顶（球心即盖心，不再另起一个中心）
	var puffs: Array = []
	var cap_n := 64
	for i in cap_n:
		var th2: float = float(i) * 2.39996 + ang + ta * 0.04
		var rr2: float = sqrt((float(i) + 0.5) / float(cap_n)) * 1.04
		if rr2 > 0.22 + 0.84 * spread:
			continue
		var dome2: float = sqrt(maxf(0.0, 1.0 - pow(rr2 / 1.04, 2.0)))
		var xx: float = gnd.x + cos(th2) * Rc * rr2
		var yy: float = cap_y - capH * dome2 + r * 0.30 * (1.0 - dome2) \
			+ sin(th2 * 2.0 + ta * 0.6) * r * 0.05
		var rad2: float = r * (0.40 + 0.30 * dome2) * (0.90 + 0.18 * sin(float(i) * 1.73))
		var side2: float = _cl(0.5 - cos(th2) * 0.5)
		var bright2: float = 0.56 + 0.26 * dome2 + 0.10 * side2
		var a3: float = fade * grow * (0.72 + 0.28 * dome2) * (1.0 - 0.55 * late)
		puffs.append([Vector2(xx, yy), rad2, i, bright2, a3])
	# 伞盖外沿的下垂滚边
	var rim_n := 16
	for i in rim_n:
		var th3: float = TAU * float(i) / float(rim_n) + ang * 0.6 + 0.3
		if spread < 0.30:
			continue
		var rr3: float = 0.72 + 0.24 * sin(float(i) * 2.1)
		var xx3: float = gnd.x + cos(th3) * Rc * rr3
		var yy3: float = cap_y + r * (0.20 + 0.10 * sin(float(i) * 1.3 + ta * 0.5))
		puffs.append([Vector2(xx3, yy3), r * 0.42 * (0.9 + 0.2 * sin(float(i) * 2.7)),
			i + 9, 0.54 + 0.08 * sin(float(i)), fade * grow * 0.62 * (1.0 - 0.55 * late)])
	# 球底与柱顶之间的过渡团：把球和柱的肩接上，别读成"球插在杆子上"
	for i in 8:
		var ux := float(i) / 7.0 - 0.5
		puffs.append([Vector2(gnd.x + ux * Rc * 0.62, cap_y + hr * (0.70 + 0.06 * float(i % 2))),
			r * 0.58, i + 4, 0.80, fade * grow * 0.80 * (1.0 - 0.5 * late)])
	puffs.sort_custom(func(p, q): return float(p[0].y) < float(q[0].y))
	for pf in puffs:
		_billow(pf[0], pf[1], pf[2], pf[3], pf[4])


## 不规则云团轮廓：以 pos 为心的 40 边形，半径按几个不同频率的正弦扰动，读起来像自然翻卷的云体。
func _cloud_blob(pos: Vector2, rad: float, rot: float, wob: float, col: Color) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var n := 40
	for i in n:
		var a := float(i) / float(n) * TAU
		var m := 1.0 + 0.16 * sin(a * 3.0 + rot * 1.7) + 0.10 * sin(a * 5.0 - rot) + 0.06 * sin(a * 8.0 + rot * 0.6)
		var rr := rad * m + wob * sin(a * 11.0 + rot * 2.3)
		pts.append(pos + Vector2(cos(a + rot * 0.15), sin(a + rot * 0.15)) * rr)
	draw_colored_polygon(pts, col)
	return pts


func _draw_nuke(s: Dictionary, t: float) -> void:
	var hx := str(s.get("hx", ""))
	if not board.state.hexes.has(hx):
		return
	var C := _hc(hx)
	var r: float = _r()
	var k := r / 51.5
	var rng := RandomNumberGenerator.new()
	rng.seed = int(s["seed"]) * 311 + 7
	var ang := rng.randf() * TAU
	var plane := str(s.get("plane", "ic:bomber_nato"))
	var own_nuke := str(s.get("side", "")) != ""
	_hex_mark(C, t, Color(0.94, 0.86, 0.42), r * 0.95, Color(0.9, 0.82, 0.34), 0.07, 2.2)

	# ---- 投弹机：高空进场，投弹后爬升脱离
	var dir := Vector2.from_angle(ang)
	var perp := Vector2(-dir.y, dir.x)
	var fly_end := NUKE_DETONATE + 1.1
	if t < fly_end:
		var u := _cl(t / fly_end)
		var d := lerpf(-400.0, 380.0, pow(u, 0.85))
		var lat := sin(u * PI) * 30.0
		var pos: Vector2 = C + (dir * d + perp * lat) * k
		var alpha := minf(1.0, t / 0.3) * (1.0 if t < NUKE_DETONATE else _cl(1.0 - (t - NUKE_DETONATE) / 1.1))
		_aircraft(plane, pos, ang + PI * 0.5, 120.0 * k, _cl(alpha) * 0.92, true, sin(t * 2.0) * 0.04)

	# ---- 弹体下坠
	var bomb_from: Vector2 = C + (dir * -150.0 + perp * 10.0) * k
	if t >= NUKE_RELEASE and t < NUKE_DETONATE + 0.02:
		var u2 := _cl((t - NUKE_RELEASE) / (NUKE_DETONATE - NUKE_RELEASE))
		var p := bomb_from.lerp(C, u2 * u2 * 0.55 + u2 * 0.45)
		_bomb(p, (C - bomb_from).angle() + PI * 0.5, (0.9 + 0.5 * u2) * k)
		for j in 3:
			var uu := _cl(u2 - 0.05 * float(j + 1))
			if uu > 0.0:
				_smoke(bomb_from.lerp(C, uu), (3.0 + 2.0 * float(j)) * k, 0.16 * (1.0 - float(j) / 4.0) * u2,
					Color(0.92, 0.90, 0.84))

	# ---- 起爆
	var ta := t - NUKE_DETONATE
	if ta < 0.0:
		return
	var wind := Vector2(0.55, 0.28)          # 俯视下的高空风（只用于极轻微的对流抖动，云体不出本格）
	var drift := wind * r * 0.035 * _cl((ta - 0.8) / 4.0)
	var gnd: Vector2 = C + drift * 0.30             # 爆心地面基准（火球/烟球/尘环共用）

	# 1) 核闪光：真实核爆第一下是"整屏白"——先约 0.12 s 全屏打白，再收成爆心一团极亮的白光
	if ta < 0.75:
		var whiten := _cl(1.0 - ta / 0.12)
		if whiten > 0.01:
			draw_rect(Rect2(Vector2.ZERO, size), Color(1.0, 1.0, 0.97, 0.94 * whiten))
		var fl := _cl(1.0 - ta / 0.55)
		if fl > 0.004:
			# 只有软边团：硬圆盘会像在地图上贴了一块白纸
			_blob(C, r * (1.00 + 2.60 * _ease_out(_cl(ta / 0.45))), 0.34 * fl, Color(1.0, 0.94, 0.80))
			_blob(C, r * (0.62 + 0.95 * _ease_out(_cl(ta / 0.28))), 0.62 * fl, Color(1.0, 0.97, 0.90))
			_blob(C, r * (0.34 + 0.52 * _ease_out(_cl(ta / 0.18))), 0.92 * fl, Color(1.0, 1.0, 0.99))

	# 2) 冲击波：亮环只留极短一下，随后是逐团推进的尘墙（不是一条细椭圆）
	if ta < 1.5:
		var u3 := _cl(ta / 0.55)
		_ring_at(C, r * (0.5 + 2.6 * _ease_out(u3)), Color(1.0, 0.97, 0.88, 0.34 * pow(1.0 - u3, 2.0)),
			maxf(3.0, 9.0 * k * (1.0 - 0.5 * u3)), 0.55)
		var u4 := _cl(ta / 1.5)
		var front := r * (0.9 + 2.2 * _ease_out(u4))
		for i in 48:
			var a := float(i) / 48.0 * TAU + rng.randf_range(-0.04, 0.04)
			var jitter := 1.0 + 0.04 * float(i % 5)
			_blob(C + Vector2.from_angle(a) * front * jitter, r * (0.24 + 0.12 * rng.randf()) * (1.0 + 0.3 * u4),
				0.15 * pow(1.0 - u4, 1.8), Color(0.80, 0.74, 0.63))
		# 地面被火球照亮：几格内一圈暖光，随火球冷却退掉（把"光在地上"读出来）
		if ta < 2.8:
			_glow(C + Vector2(0.0, r * 0.12), r * (1.15 + 0.70 * _cl(ta / 0.65)),
				Color(1.0, 0.52, 0.18), 0.26 * exp(-ta * 1.35))
		# 掀起来的碎块：短亮拖尾划向外圈，给爆心一个向外炸开的动势
		if ta < 1.25:
			var ud := _cl(ta / 1.25)
			for i in 24:
				var ad := float(i) * 2.399 + rng.randf() * 0.5
				var spd := r * (0.55 + 0.85 * rng.randf())
				var p0 := C + Vector2.from_angle(ad) * spd * _ease_out(ud)
				var p1 := C + Vector2.from_angle(ad) * spd * _ease_out(maxf(0.0, ud - 0.12))
				draw_line(p1, p0, Color(1.0, 0.86, 0.62, 0.38 * (1.0 - ud)),
					maxf(1.0, 1.8 * k), true)

	# 3) 地面焦痕压在火球/云体下面，火球一亮就把它遮住，火球灭了才露出来
	_scorch(C, ta, 1.15)

	# 3a) 被打击格的地皮：整格压一层烧灼（六角与格边对齐），把"这一格被打过"写在格子里，
	#     云脚、尘裙、残烟全部落在这块烧黑的地皮上，特效与格子就接上了。
	var hex_burn := _cl((ta - 0.22) / 1.10) * (1.0 - _cl((ta - 9.40) / 2.60))
	if hex_burn > 0.01:
		var hp := HexGrid.hex_corners(C, r * 0.97)
		# 写实焦土贴图：火球刚亮起就开始从爆心往外长，到常驻焦痕时正好长满一格，
		# 动画收尾与 _paint_nuke_scar 的常驻版是同一张图、同一个尺寸，切换无缝。
		var st_tex := _mark_tex("scorch_ground")
		if st_tex != null:
			# 与常驻焦痕同一张图、同一个尺寸(2.02r)、同一个 60° 对齐角度：收尾时无缝接上
			var grow: float = 0.62 + 0.38 * _ease_out(_cl((ta - 0.22) / 2.40))
			var ssz: float = r * 2.02 * grow
			var qang := float(roundi(ang / (TAU / 6.0))) * TAU / 6.0
			draw_set_transform(C, qang, Vector2.ONE)
			draw_texture_rect(st_tex, Rect2(Vector2(-ssz * 0.5, -ssz * 0.5), Vector2(ssz, ssz)), false,
				Color(1.04, 0.99, 0.94, 0.92 * hex_burn))
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		draw_colored_polygon(hp, Color(0.16, 0.13, 0.09, 0.42 * hex_burn))
		draw_colored_polygon(HexGrid.hex_corners(C, r * 0.76), Color(0.10, 0.08, 0.06, 0.44 * hex_burn))
		# 沿六角边内侧密排烧斑：把格内那块色块的直边打碎，读成烧进地皮的伤，不是贴了个六边形
		for i in 24:
			var e0: Vector2 = hp[i / 4]
			var e1: Vector2 = hp[(i / 4 + 1) % 6]
			var pe := e0.lerp(e1, float(i % 4) / 3.0)
			_blob(pe, r * (0.10 + 0.05 * float(i % 3)), 0.26 * hex_burn, Color(0.10, 0.09, 0.07))
			if i % 3 == 0:
				_blob(pe.lerp(C, 0.22), r * 0.09, 0.16 * hex_burn, Color(0.20, 0.17, 0.12))

	# 3b) 常驻地面伤疤：_scorch 只活到 2.2 s，之后由这一层（焦土 + 碎土边）压住地面，
	#     云体整个生命期都贴着"被烧过的地"，云散时才一起退掉。
	var scar := _cl((ta - 0.30) / 1.30) * (1.0 - _cl((ta - 9.60) / 2.40))
	if scar > 0.01:
		var gnd0: Vector2 = C + drift * 0.30
		var sr := r * (0.62 + 0.60 * _ease_out(_cl((ta - 0.30) / 3.20)))
		draw_set_transform(gnd0 + Vector2(0.0, r * 0.10), 0.0, Vector2(1.0, 0.60))
		_blob(Vector2.ZERO, sr * 1.10, 0.11 * scar, Color(0.12, 0.11, 0.08))
		_blob(Vector2.ZERO, sr * 0.74, 0.20 * scar, Color(0.19, 0.16, 0.12))
		_blob(Vector2.ZERO, sr * 0.42, 0.16 * scar, Color(0.26, 0.21, 0.15))
		for i in 20:
			var aa := TAU * float(i) / 20.0 + ang
			var rr := sr * (0.84 + 0.20 * sin(float(i) * 2.7 + ang))
			_blob(Vector2(cos(aa) * rr, sin(aa) * rr), r * (0.14 + 0.11 * float(i % 3)),
				0.24 * scar * (0.65 + 0.35 * sin(float(i) * 1.9)), Color(0.15, 0.12, 0.09))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

	# 2b) 云体先画：烟球与烟柱压在地面层之下、火球之下——火还亮时它整个被火盖住，
	#     火退下去的同一位置露出来的就是它，所以"火↔烟"是同一个球在冷却，不是两个图层交接。
	var cap_fade := 1.0 - _cl((ta - 9.40) / 2.60)
	_nuke_vol(gnd, r, ta, ang, cap_fade)

	# 3) 火球：橙白火团由小撑大、上升、由白热冷却成暗红；
	#    火球与烟球是同一条轨迹上的同一个球——火先亮，火退了（同一位置）接上的就是烟。
	var fb_c: Vector2 = Vector2(C.x, _nuke_head_y(gnd.y, r, ta))
	var fb_r: float = _nuke_head_r(r, ta)
	if ta < 2.30:
		var uf := _cl(ta / 2.30)
		var fa := 1.0 - _cl((ta - 1.30) / 1.00)      # 1.3 s 起交棒给上升的烟柱
		var hot := 1.0 - _cl(ta / 1.65)              # 冷却：白热 → 橙 → 暗红
		if fa > 0.01:
			var warm: float = (1.0 - uf * 0.72) * fa
			_blob(fb_c, fb_r * 1.95, 0.13 * warm, Color(1.0, 0.62, 0.30))
			_blob(fb_c, fb_r * 1.25, 0.20 * warm, Color(1.0, 0.78, 0.46))
			_blob(fb_c, fb_r * (0.50 + 0.24 * uf), 0.86 * fa * _cl(0.30 + 1.30 * hot), Color(1.0, 0.97, 0.88))
		for i in 9:
			var th: float = float(i) * 2.39996 + ang
			var rr: float = fb_r * (0.12 + 0.58 * sqrt((float(i) + 0.5) / 9.0))
			var fp: Vector2 = fb_c + Vector2(cos(th), sin(th) * 0.86) * rr
			var frad: float = fb_r * (0.68 + 0.20 * sin(float(i) * 1.7 + ta))
			var tint := Color(1.0 + 0.40 * hot, 0.84 + 0.16 * hot, 0.62 + 0.30 * hot)
			_fire(fp, frad, i, tint, fa * (0.80 + 0.20 * hot))

	# 4) 蘑菇云：写实 3D 体积贴图 + 地面投影 / 尘裙 / 柱脚底火
	#    上升叙事：烟球在火球位置上长出来并持续上升，它升过的地方留下烟柱，到顶翻卷成伞盖。
	var tex_full := _nuke_tex("full")
	var bottom_y := gnd.y + r * 0.92
	var lift_u := _cl((ta - 1.00) / 5.20)
	# 地面投影：云升高后影更大更散、往背光方向偏，读出"云在天上、格还在底下"
	_soft_shadow(gnd + Vector2(0.24, 0.34) * r * (0.30 + 0.70 * lift_u),
		r * (0.52 + 0.42 * lift_u), r * (0.26 + 0.14 * lift_u),
		0.15 * _cl((ta - 0.30) / 0.9) * (1.0 - _cl((ta - 9.0) / 2.6)))
	# 地面烟尘：爆心沿地面向外翻滚的尘环（真实核爆的基底尘环），外沿越推越淡；
	# 内圈再压一层更密的尘裙，把柱脚埋进土里。
	var skirt := _ease_out(_cl((ta - 0.12) / 2.60))
	var dust_a := _cl((ta - 0.12) / 0.85) * (1.0 - _cl((ta - 8.0) / 3.0))
	if dust_a > 0.012:
		var ring_r: float = r * (0.48 + 1.35 * _ease_out(_cl((ta - 0.12) / 2.60)))
		for i in 34:
			var ad: float = TAU * float(i) / 34.0 + ang * 0.5
			var jr: float = ring_r * (0.86 + 0.26 * sin(float(i) * 2.1 + 0.7))
			var pd: Vector2 = gnd + Vector2(cos(ad) * jr, sin(ad) * jr * 0.44 + r * 0.06)
			var fade_r: float = 1.0 - 0.55 * clampf(jr / (r * 2.50), 0.0, 1.0)
			_billow_t(pd, r * (0.30 + 0.26 * skirt) * (0.90 + 0.18 * sin(float(i) * 2.7)),
				i, Color(1.06, 0.96, 0.84), 0.17 * dust_a * fade_r)
		for i in 18:
			var ad2: float = TAU * float(i) / 18.0 + 1.1
			var jr2: float = r * (0.42 + 0.62 * skirt) * (0.94 + 0.14 * sin(float(i) * 1.9))
			_billow_t(gnd + Vector2(cos(ad2) * jr2, sin(ad2) * jr2 * 0.40 + r * 0.10),
				r * (0.34 + 0.24 * skirt), i + 5, Color(0.98, 0.89, 0.78), 0.22 * dust_a)
	# 柱脚底火：热从烟里透出来
	if ta < 5.2:
		var uw := clampf(1.0 - (ta - 0.25) / 4.8, 0.0, 1.0)
		# 柱脚底火：用一圈大小不一的软边火团，别堆成一个亮圆盘
		var hc: Vector2 = gnd + Vector2(0.0, -0.10 * r)
		var hr0: float = r * (0.52 + 0.34 * uw)
		for i in 7:
			var ah := TAU * float(i) / 7.0 + 0.6
			var rr2: float = hr0 * (0.52 + 0.30 * float((i * 3) % 4) / 3.0)
			_blob(hc + Vector2(cos(ah) * rr2, sin(ah) * rr2 * 0.46),
				r * (0.18 + 0.07 * float(i % 3)), 0.10 * uw, Color(1.0, 0.58, 0.22))
	# 4a) 火头 → 云底的热颈：一条从地面火头往上顶的亮颈，把"火"和"云"接成同一条动线
	var neck_a := _cl((ta - 0.45) / 0.60) * (1.0 - _cl((ta - 3.30) / 1.90))
	if neck_a > 0.01:
		var neck_y: float = gnd.y + r * 0.92 - lerpf(0.0, 0.58, _ease_out(_cl((ta - 0.30) / 1.60))) * r
		_glow(Vector2(gnd.x, neck_y), r * (0.30 + 0.20 * _cl(ta / 2.20)), Color(1.0, 0.60, 0.22), 0.30 * neck_a)
		for i in 5:
			var un := _cl((ta - 0.55 - 0.30 * float(i)) / 1.20)
			if un <= 0.01 or un >= 0.99:
				continue
			var pu: Vector2 = Vector2(gnd.x + sin(float(i) * 2.3 + ta * 1.1) * r * 0.10,
				lerpf(gnd.y + r * 0.80, gnd.y + r * 0.26, un))
			_blob(pu, r * (0.10 + 0.07 * un), 0.22 * sin(un * PI) * neck_a, Color(1.0, 0.86, 0.58))


	# 4c) 柱脚埋地：把柱底那一排烟团"坐"进烧过的地面，别让它们浮在地上
	if ta > 0.55:
		var a3 := _cl((ta - 0.55) / 0.90) * (1.0 - _cl((ta - 9.40) / 2.60))
		if a3 > 0.01:
			var by3: float = gnd.y + r * 0.82
			var w3: float = r * 2.30
			draw_set_transform(Vector2(gnd.x, by3 + r * 0.04), 0.0, Vector2(1.0, 0.34))
			_blob(Vector2.ZERO, w3 * 0.56, 0.15 * a3, Color(0.22, 0.19, 0.15))
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			for i in 15:
				var ax := float(i) / 14.0 - 0.5
				var pf := 0.85 + 0.30 * sin(float(i) * 3.7 + ang)
				var dy := (-0.05 if i % 2 == 0 else 0.03) * r + sin(float(i) * 2.1 + ang) * r * 0.04
				var px: Vector2 = Vector2(gnd.x + ax * w3 * 0.92, by3 + dy)
				_blob(px, r * (0.20 + 0.09 * pf), 0.22 * a3, Color(0.44, 0.40, 0.34))
				if i % 3 == 0:
					_blob(px + Vector2(0.0, r * 0.09), r * 0.13, 0.14 * a3, Color(0.30, 0.27, 0.22))

	# 4e) 格边烧焦带：最后沿六角边内侧压一圈深色（画在尘裙之后），
	#     即使地面被扬尘盖住，"这一格被打黑"的边界也始终读得出来
	if hex_burn > 0.01:
		var hp2 := HexGrid.hex_corners(C, r * 0.945)
		var ring := hp2.duplicate()
		ring.append(hp2[0])
		draw_polyline(ring, Color(0.09, 0.07, 0.05, 0.34 * hex_burn), maxf(2.0, 6.0 * k), true)
		for i in 12:
			var aq := TAU * float(i) / 12.0 + 0.26
			_blob(C + Vector2(cos(aq), sin(aq)) * r * 0.80, r * 0.13, 0.20 * hex_burn, Color(0.12, 0.10, 0.07))

	# 5) 掀起的碎块已由上一段的短拖尾表现，不再叠深色圆点（会读成一圈珠子）

	# 6) 起爆后的余震闪动：随蘑菇云上升一路压着地面闪，云升到多高就一直闪到云定住
	if ta > 1.2 and ta < 7.4:
		var pulse := (0.5 + 0.5 * sin(ta * 5.4)) * exp(-(ta - 1.2) * 0.42)
		# 地面余火只用软边团（_glow 的实心圆芯在裸出的地面上会读成两个亮圆盘）
		var pc: Vector2 = C + drift * 0.5 + Vector2(0.0, r * 0.10)
		_blob(pc, r * (0.72 + 0.90 * _cl(ta / 4.0)), 0.10 * pulse, Color(1.0, 0.62, 0.26))
		_blob(pc, r * (0.38 + 0.52 * _cl(ta / 4.0)), 0.12 * pulse, Color(1.0, 0.80, 0.46))


# ---------------------------------------------------------------- 7.5c 化学武器
## 毒气炮弹从地图外打进来，弹着后药剂在格内铺开并越过格边向邻格渗。
func _draw_chem(s: Dictionary, t: float) -> void:
	var hx := str(s.get("hx", ""))
	if not board.state.hexes.has(hx):
		return
	var C := _hc(hx)
	var r: float = _r()
	var k := r / 51.5
	var rng := RandomNumberGenerator.new()
	rng.seed = int(s["seed"]) * 211 + 5
	var ang := rng.randf() * TAU
	var dir := Vector2.from_angle(ang)
	_hex_mark(C, t, Color(0.78, 0.86, 0.34), r * 0.94, Color(0.70, 0.82, 0.28), 0.08, 2.0)
	# ---- 弹道
	var start: Vector2 = C - dir * 760.0 * k
	if t < CHEM_BURST:
		var u := _cl(t / CHEM_BURST)
		var p := start.lerp(C, u)
		p.y -= sin(u * PI) * 150.0 * k
		draw_line(start.lerp(C, maxf(0.0, u - 0.06)), p, Color(1.0, 0.96, 0.78, 0.35), maxf(1.0, 2.0 * k), true)
		draw_circle(p, maxf(1.6, 4.6 * k), Color(0.90, 0.88, 0.66, 0.9))
		return
	var ta := t - CHEM_BURST
	# ---- 弹着：闷爆 + 液滴飞溅
	if ta < 0.55:
		var ub := ta / 0.55
		_blob(C, (16.0 + 40.0 * ub) * k, 0.34 * (1.0 - ub), Color(0.86, 0.84, 0.62))
		for i in 12:
			var a2 := float(i) * 2.399 + rng.randf() * 0.5
			var pp: Vector2 = C + Vector2.from_angle(a2) * r * (0.15 + 1.05 * _ease_out(ub))
			pp.y -= sin(ub * PI) * 16.0 * k
			draw_circle(pp, maxf(1.0, (4.0 * (1.0 - ub) + 0.8) * k), Color(0.74, 0.80, 0.30, 0.75 * (1.0 - ub)))
	# ---- 药剂铺开：贴地气团（投影 → 剪影底 → 下缘暗 → 本体 → 顶部受光带）
	var spread := _ease_out(_cl(ta / 1.6))
	var fadec := _cl(ta / 0.45) * (1.0 - _cl((ta - 3.4) / 2.3))
	var litc := Vector2(-0.40, -0.52)
	var driftc := Vector2(sin(ta * 0.7) * 0.05, ta * 2.2 * k)
	var bank_r := r * (0.30 + 1.00 * spread)
	_soft_shadow(C + Vector2(0.16, 0.20) * r, bank_r * 1.04, bank_r * 0.56, 0.34 * fadec)
	# ---- 落在地上的药剂浸染：写实气团贴图从爆心铺开并在格内定住。
	#      动画收尾时这张床的尺寸/透明度与常驻 _paint_chem_residue 一致，交接时地面不会"变样"。
	var bed_a := _cl((ta - 0.25) / 1.30)
	if bed_a > 0.01:
		var btex := _mark_tex("gas_haze")
		if btex != null:
			# 与常驻毒气残留同一张图、同一尺寸(2.10r)、同一 60° 对齐角度
			var bsz: float = r * 2.10 * (0.70 + 0.30 * _ease_out(bed_a))
			var bq := float(roundi(ang / (TAU / 6.0))) * TAU / 6.0
			draw_set_transform(C, bq, Vector2.ONE)
			draw_texture_rect(btex, Rect2(Vector2(-bsz * 0.5, -bsz * 0.5), Vector2(bsz, bsz)), false,
				Color(1.00, 1.04, 0.82, 0.74 * bed_a))
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# 气团剪影：扁圆 + 谐波起伏，填两层让气团有厚度而不是一层薄雾
	if spread > 0.02:
		var gn := 56
		var gp := PackedVector2Array()
		for i in gn:
			var ag := TAU * float(i) / float(gn) + ta * 0.15
			var wob2 := 1.0 + 0.15 * sin(ag * 3.0 + 0.4) + 0.09 * sin(ag * 7.0 + 1.2) + 0.05 * sin(ag * 11.0 + 0.8)
			var rr2 := bank_r * wob2
			gp.append(C + driftc + Vector2(cos(ag) * rr2, sin(ag) * rr2 * 0.62))
		draw_colored_polygon(gp, Color(0.50, 0.55, 0.26, 0.34 * fadec))
		draw_colored_polygon(gp, Color(0.44, 0.50, 0.22, 0.24 * fadec))
	# 下缘暗面：贴地那圈压暗，气团才"坐"在地上
	for i in 14:
		var ab := lerpf(PI * 0.08, PI * 0.92, float(i) / 13.0) + ta * 0.1
		var fb := 0.60 + 0.10 * sin(float(i) * 1.7)
		var pb: Vector2 = C + driftc + Vector2(cos(ab) * bank_r * fb, sin(ab) * bank_r * fb * 0.62) + Vector2(0.03, 0.05) * r
		_blob(pb, bank_r * 0.32, 0.26 * fadec, Color(0.27, 0.33, 0.11))
	# 本体气团：内部受光球，叠出翻滚的体积
	for i in 8:
		var a3 := TAU * float(i) / 8.0 + 0.6 + ta * 0.2
		var f3 := 0.20 + 0.34 * float(i % 3) / 2.0
		var p3: Vector2 = C + driftc + Vector2(cos(a3) * bank_r * f3, sin(a3) * bank_r * f3 * 0.62) \
			- Vector2(0.0, 4.0 * k * spread)
		_blob(p3, bank_r * (0.40 + 0.10 * float(i % 2)),
			0.22 * fadec, Color(0.58, 0.64, 0.30))
	# 外圈散烟：沿着气团边缘挂一圈极淡的雾，边缘化开、越出格边
	for i in 16:
		var ae := TAU * float(i) / 16.0 + 0.3 + ta * 0.08
		var wob4 := 1.0 + 0.12 * sin(ae * 4.0 + 0.9)
		var re := bank_r * (1.10 + 0.16 * sin(float(i) * 2.3)) * wob4
		var pe: Vector2 = C + driftc + Vector2(cos(ae) * re, sin(ae) * re * 0.60)
		_blob(pe, bank_r * 0.30, 0.14 * fadec, Color(0.56, 0.62, 0.30))
	# 顶部受光带：沿上缘密排小团，气团顶面被照亮
	for i in 24:
		var u := float(i) / 23.0
		var ag := lerpf(PI * 1.02, PI * 1.98, u) + ta * 0.12
		var wob3 := 1.0 + 0.10 * sin(ag * 3.0 + 0.4) + 0.06 * sin(ag * 7.0 + 1.2)
		var rr3 := bank_r * wob3 * 0.92
		var pp2: Vector2 = C + driftc + Vector2(cos(ag) * rr3, sin(ag) * rr3 * 0.62)
		_puff_soft(pp2, bank_r * 0.10, 0.26 * sin(u * PI) * fadec, Color(0.80, 0.85, 0.52))
	# ---- 格边上的滚边（药剂越过格边）
	if ta > 0.5:
		for i in 6:
			var a4 := float(i) / 6.0 * TAU
			var edge: Vector2 = C + Vector2.from_angle(a4) * r * 1.02 + driftc * 0.7
			var puff := 0.26 * _cl((ta - 0.5) / 0.8) * (1.0 - _cl((ta - 3.6) / 2.0))
			_orb(edge, r * 0.24, Color(0.62, 0.72, 0.28), puff, litc)
	# ---- 漂浮的雾团与颗粒
	if ta > 0.3:
		for i in 7:
			var a6 := float(i) * 1.7 + ta * 0.4
			var wob2 := sin(ta * 2.1 + float(i)) * 0.5
			var p6: Vector2 = C + Vector2(cos(a6 + wob2), sin(a6 * 1.3)) * r * (0.32 + 0.52 * rng.randf())
			p6.y -= ta * 2.4 * k
			var al := 0.20 * (1.0 - _cl((ta - 2.0) / 3.2))
			_orb(p6, r * (0.15 + 0.05 * float(i % 3)), Color(0.80, 0.90, 0.38), al, litc)
	# ---- 落地处的浅色地面染色
	draw_circle(C, r * 0.92, Color(0.60, 0.70, 0.26, 0.10 * _cl(ta / 0.5) * (1.0 - _cl((ta - 3.8) / 2.0))))


# ---------------------------------------------------------------- 单位被消灭：算子破裂
func _build_shatter(s: Dictionary) -> void:
	if s.has("pieces"):
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = int(s["seed"]) * 173 + 11
	var xs: Array[float] = [0.0, rng.randf_range(0.24, 0.36), rng.randf_range(0.60, 0.74), 1.0]
	var ys: Array[float] = [0.0, rng.randf_range(0.24, 0.36), rng.randf_range(0.60, 0.74), 1.0]
	var pieces: Array = []
	for iy in 3:
		for ix in 3:
			pieces.append({
				"x0": xs[ix], "x1": xs[ix + 1], "y0": ys[iy], "y1": ys[iy + 1],
				"ang": rng.randf() * TAU, "sp": rng.randf_range(0.75, 1.55),
				"rot0": rng.randf_range(-0.35, 0.35), "spin": rng.randf_range(-6.5, 6.5),
				"lift": rng.randf_range(0.10, 0.60), "delay": rng.randf_range(0.0, 0.05),
				"dark": rng.randf_range(0.78, 1.0),
			})
	s["pieces"] = pieces


func _draw_shatter(s: Dictionary, t: float) -> void:
	var hx := str(s.get("hx", ""))
	if not board.state.hexes.has(hx):
		return
	var C := _hc(hx)
	var r: float = _r()
	var k := r / 51.5
	var w: float = maxf(14.0, r * 1.35)
	_build_shatter(s)
	var uid := str(s.get("uid", ""))
	var tex := _unit_tex(uid)
	# 破裂瞬间闪光
	if t < 0.22:
		var fu := _cl(t / 0.22)
		_glow(C, w * (0.55 + 0.55 * fu), Color(1.0, 0.82, 0.54), (1.0 - fu) * 0.9)
		_flash_rect(C, w * (1.10 + 0.42 * fu), (1.0 - fu) * 0.72)
	# 算子裂纹（先横后竖的折线）
	if t < 0.32:
		var ca := (1.0 - t / 0.32) * 0.9
		var crack_w := maxf(1.0, 1.8 * k)
		draw_line(C + Vector2(-w * 0.46, -w * 0.18), C + Vector2(-w * 0.10, -w * 0.04), Color(1, 0.96, 0.84, ca), crack_w, true)
		draw_line(C + Vector2(-w * 0.10, -w * 0.04), C + Vector2(w * 0.08, w * 0.14), Color(1, 0.96, 0.84, ca), crack_w, true)
		draw_line(C + Vector2(w * 0.08, w * 0.14), C + Vector2(w * 0.44, w * 0.06), Color(1, 0.96, 0.84, ca), crack_w, true)
		draw_line(C + Vector2(w * 0.04, -w * 0.44), C + Vector2(-w * 0.02, -w * 0.06), Color(1, 0.96, 0.84, ca), crack_w, true)
		draw_line(C + Vector2(-w * 0.02, -w * 0.06), C + Vector2(w * 0.16, w * 0.42), Color(1, 0.96, 0.84, ca), crack_w, true)
	# 冲击环
	if t < 0.46:
		var ru := _cl(t / 0.46)
		_ring_at(C, w * (0.30 + 0.75 * _ease_out(ru)), Color(1.0, 0.88, 0.66, (1.0 - ru) * 0.75), 2.2 * k)
	# 尘土
	if t < 1.0:
		var du := _cl(t / 1.0)
		for j in 8:
			var ang := TAU * float(j) / 8.0 + 0.35
			var dp := C + Vector2(cos(ang) * w * (0.35 + 0.72 * _ease_out(du)), sin(ang) * w * 0.34 * (0.35 + 0.72 * _ease_out(du)) - w * 0.08 * du)
			_smoke(dp, w * (0.24 + 0.20 * du), pow(1.0 - du, 1.35) * 0.42, Color(0.69, 0.65, 0.57))
	# 算子碎片（按原贴图局部裁片飞出）
	var pieces: Array = s["pieces"]
	var tw := float(tex.get_width()) if tex != null else 1.0
	var th := float(tex.get_height()) if tex != null else 1.0
	var side := str(s.get("side", ""))
	for pc in pieces:
		var age := t - float(pc["delay"])
		if age < 0.0:
			continue
		var u := _cl(age / 1.16)
		if u >= 1.0:
			continue
		var e := _ease_out(u)
		var dir := Vector2.from_angle(float(pc["ang"]))
		var dist := w * (0.14 + (0.42 + 0.38 * float(pc["sp"])) * e)
		var pos := C + dir * dist + Vector2(0, -w * 0.46 * float(pc["lift"]) * sin(PI * minf(1.0, u * 1.06)) + w * 0.50 * u * u)
		var rot := float(pc["rot0"]) + float(pc["spin"]) * u
		var alpha := _cl(1.0 - (u - 0.56) / 0.44)
		if alpha <= 0.01:
			continue
		var sc := lerpf(1.0, 0.72, u)
		var x0 := float(pc["x0"])
		var x1 := float(pc["x1"])
		var y0 := float(pc["y0"])
		var y1 := float(pc["y1"])
		var fw := (x1 - x0) * w
		var fh := (y1 - y0) * w
		draw_set_transform(pos, rot, Vector2(sc, sc))
		if tex != null:
			var src := Rect2(x0 * tw, y0 * th, (x1 - x0) * tw, (y1 - y0) * th)
			var shade := float(pc["dark"])
			draw_texture_rect_region(tex, Rect2(-fw * 0.5, -fh * 0.5, fw, fh), src, Color(shade, shade, shade, alpha))
		else:
			var c := Color(0.52, 0.49, 0.44)
			if board.state.profile != null:
				c = board.state.profile.side_color(side)
			draw_rect(Rect2(-fw * 0.5, -fh * 0.5, fw, fh), Color(c.r, c.g, c.b, alpha), true)
			draw_rect(Rect2(-fw * 0.5, -fh * 0.5, fw, fh), Color(0.12, 0.11, 0.09, alpha * 0.85), false, maxf(0.8, 1.1 * k))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	# 细碎残片
	if t < 0.95:
		var rng := RandomNumberGenerator.new()
		rng.seed = int(s["seed"]) * 97 + 5
		for j in 14:
			var ang2 := rng.randf() * TAU
			var sp2 := rng.randf_range(0.7, 1.5)
			var life := rng.randf_range(0.45, 0.9)
			if t >= life:
				continue
			var uu := t / life
			var dpos := C + Vector2.from_angle(ang2) * w * (0.25 + sp2 * _ease_out(uu)) + Vector2(0, w * 0.55 * uu * uu - w * 0.25 * sin(PI * uu))
			var da := (1.0 - uu) * 0.9
			draw_line(dpos, dpos + Vector2.from_angle(ang2 + float(j) * 1.7) * w * 0.10 * (1.0 - uu * 0.4), Color(0.16, 0.15, 0.12, da), maxf(0.8, 1.2 * k), true)


# === END ===


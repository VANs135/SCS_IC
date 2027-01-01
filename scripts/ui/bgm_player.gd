class_name BgmPlayer
extends Node
## 全局背景音乐：随机轮播 assets/audio/bgm 下的曲目，不提供播放器界面。
## 音量统一由设置页写入 AppSettings.bgm_volume；本节点只负责选曲、播放与音量映射。

const DIR := "res://assets/audio/bgm/"
const EXTS := ["ogg", "mp3", "wav"]
## 目录列举失败（例如个别导出包不暴露资源名）时的兜底曲目。
const FALLBACK_TRACKS := ["IC1.ogg", "IC2.ogg"]
const SILENT_DB := -80.0

## 当前挂在树上的那只播放器（主菜单建的那只）。进局后主菜单节点不销毁，音乐照常播，
## 局内设置窗改音量时靠它把新音量当场套上去，不用各处去翻节点树。
static var _active = null

var player: AudioStreamPlayer
var tracks: Array[String] = []
var bag: Array[String] = []
var current_track := ""
var muted := false
var _tracks_loaded := false


func _enter_tree() -> void:
	_active = self


func _exit_tree() -> void:
	if _active == self:
		_active = null


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	player = AudioStreamPlayer.new()
	player.name = "Stream"
	add_child(player)
	player.finished.connect(_on_finished)
	# 无头测试/命令行没有声卡，不实际播放；选曲逻辑仍可单独调用做回归。
	muted = DisplayServer.get_name() == "headless"
	load_tracks()
	apply_volume()
	if not muted:
		next_track()


func load_tracks() -> void:
	tracks.clear()
	bag.clear()
	current_track = ""
	_tracks_loaded = true
	var dir := DirAccess.open(DIR)
	if dir != null:
		var seen := {}
		for raw in dir.get_files():
			var fn := str(raw)
			if fn.ends_with(".import"):
				fn = fn.trim_suffix(".import")
			if fn.ends_with(".remap"):
				fn = fn.trim_suffix(".remap")
			var ext := fn.get_extension().to_lower()
			if ext == "oggvorbisstr":
				fn = fn.trim_suffix(".oggvorbisstr") + ".ogg"
				ext = "ogg"
			if not EXTS.has(ext):
				continue
			var path := DIR + fn
			if seen.has(path):
				continue
			seen[path] = true
			tracks.append(path)
	if tracks.is_empty():
		for cand in FALLBACK_TRACKS:
			var path := DIR + str(cand)
			if ResourceLoader.exists(path):
				tracks.append(path)
	tracks.sort()


## 抽下一首：洗牌袋保证每轮每首都放一次，且换轮时首曲不会与刚播完的重复。
func next_track() -> String:
	if not _tracks_loaded or tracks.is_empty():
		load_tracks()
	if tracks.is_empty():
		current_track = ""
		return ""
	if bag.is_empty():
		bag.clear()
		for t in tracks:
			bag.append(str(t))
		bag.shuffle()
		if bag.size() > 1 and bag[0] == current_track:
			var j := randi_range(1, bag.size() - 1)
			var tmp := bag[0]
			bag[0] = bag[j]
			bag[j] = tmp
	var pick: String = bag.pop_front()
	current_track = pick
	_play(pick)
	return pick


func _play(path: String) -> void:
	if muted or player == null:
		return
	if not ResourceLoader.exists(path):
		return
	var res: Resource = load(path)
	if not (res is AudioStream):
		return
	var stream: AudioStream = res
	if stream is AudioStreamOggVorbis:
		(stream as AudioStreamOggVorbis).loop = false
	elif stream is AudioStreamMP3:
		(stream as AudioStreamMP3).loop = false
	elif stream is AudioStreamWAV:
		(stream as AudioStreamWAV).loop_mode = AudioStreamWAV.LOOP_DISABLED
	player.stream = stream
	apply_volume()
	player.play()


func _on_finished() -> void:
	next_track()


## 把设置页的 0–100 音量映射成 dB；0 直接静音，避免 linear_to_db(0) 的 -inf。
func apply_volume() -> void:
	if player == null:
		return
	player.volume_db = volume_to_db(AppSettings.bgm_volume)


## 设置改了音量后调这里：让正在播的那只播放器当场按 AppSettings.bgm_volume 出声。
## 主菜单设置页和局内设置窗共用这一处；没有活着的播放器（无头测试等）就直接跳过。
static func volume_refresh() -> void:
	if _active != null and is_instance_valid(_active):
		_active.apply_volume()


static func volume_to_db(percent: float) -> float:
	if percent <= 0.0:
		return SILENT_DB
	return linear_to_db(clampf(percent / 100.0, 0.0001, 1.0))
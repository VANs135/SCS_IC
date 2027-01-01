extends SceneTree

## BGM 回归：OGG 资产存在且可加载、随机不立即重复、设置页滑条联动、
## 音量存盘/读回与 dB 映射。无头运行时不实际出声，只验证选曲与状态。
## 运行：godot --headless --path . --script tests/test_bgm.gd

var fails := 0
var passes := 0


func check(label: String, got, want) -> void:
	if str(got) == str(want):
		passes += 1
	else:
		fails += 1
		print("FAIL  %s  got=%s want=%s" % [label, str(got), str(want)])


func check_true(label: String, cond: bool) -> void:
	check(label, cond, true)


func _init() -> void:
	call_deferred("_run")


func _find_slider(node: Node) -> HSlider:
	if node is HSlider:
		return node as HSlider
	for c in node.get_children():
		var hit := _find_slider(c)
		if hit != null:
			return hit
	return null


func _find_text(node: Node, text: String) -> bool:
	if node is Label and (node as Label).text == text:
		return true
	for c in node.get_children():
		if _find_text(c, text):
			return true
	return false


func _run() -> void:
	var old_path := AppSettings.settings_path
	var old_vol := AppSettings.bgm_volume
	var tmp := "user://test_bgm_settings.cfg"
	var tmp_abs := ProjectSettings.globalize_path(tmp)
	DirAccess.remove_absolute(tmp_abs)
	AppSettings.settings_path = tmp

	# 1) 音频资产：两首 OGG 均已导入，可作为 AudioStream 加载且时长正确
	var paths := ["res://assets/audio/bgm/IC1.ogg", "res://assets/audio/bgm/IC2.ogg"]
	for path in paths:
		check_true("asset exists: " + path, ResourceLoader.exists(str(path)))
		var res: Resource = load(str(path)) if ResourceLoader.exists(str(path)) else null
		check_true("asset is AudioStream: " + path, res is AudioStream)
		if res is AudioStream:
			check_true("asset length > 60s: " + path, (res as AudioStream).get_length() > 60.0)

	# 2) AppSettings：音量写入 [audio] bgm_volume，读回/夹取/重置正确
	AppSettings.set_bgm_volume(35)
	var cfg := ConfigFile.new()
	check("cfg: load saved settings", cfg.load(tmp), OK)
	check("cfg: bgm_volume saved", int(cfg.get_value("audio", "bgm_volume", -1)), 35)
	AppSettings.bgm_volume = 99
	AppSettings.load_settings()
	check("cfg: bgm_volume reloaded", AppSettings.bgm_volume, 35)
	AppSettings.set_bgm_volume(-10.0)
	check("cfg: clamp low to 0", AppSettings.bgm_volume, 0)
	AppSettings.set_bgm_volume(150.0)
	check("cfg: clamp high to 100", AppSettings.bgm_volume, 100)
	AppSettings.set_bgm_volume(37.6)
	check("cfg: round to integer percent", AppSettings.bgm_volume, 38)
	AppSettings.reset()
	check("cfg: reset restores default 70", AppSettings.bgm_volume, 70)

	# 3) BgmPlayer：洗牌袋每轮每首一次、不连续重复、播完自动下一首
	AppSettings.set_bgm_volume(70)
	var bgm = BgmPlayer.new()
	bgm.name = "TestBgm"
	root.add_child(bgm)
	await process_frame
	check_true("bgm: audio player child exists", bgm.player is AudioStreamPlayer)
	check("bgm: no player UI controls", bgm.get_child_count(), 1)
	check("bgm: headless is muted", bgm.muted, true)
	check_true("bgm: discovered at least 2 tracks", bgm.tracks.size() >= 2)
	check_true("bgm: includes IC1.ogg", bgm.tracks.has("res://assets/audio/bgm/IC1.ogg"))
	check_true("bgm: includes IC2.ogg", bgm.tracks.has("res://assets/audio/bgm/IC2.ogg"))
	bgm.load_tracks()
	var n: int = bgm.tracks.size()
	var seq: Array[String] = []
	for i in n * 2:
		var picked: String = bgm.next_track()
		check_true("pick: in track list", bgm.tracks.has(picked))
		seq.append(picked)
	var first_cycle := {}
	for i in n:
		first_cycle[seq[i]] = true
	check("pick: first cycle plays every track once", first_cycle.size(), n)
	var second_cycle := {}
	for i in range(n, n * 2):
		second_cycle[seq[i]] = true
	check("pick: second cycle plays every track once", second_cycle.size(), n)
	var no_repeat := true
	for i in range(1, seq.size()):
		if seq[i] == seq[i - 1]:
			no_repeat = false
	check("pick: no immediate repeat across cycle boundary", no_repeat, true)
	var before_finish: String = bgm.current_track
	bgm._on_finished()
	check_true("pick: finished advances to another track", bgm.current_track != before_finish)

	# 3b) 实际走一遍播放链路（无头用 dummy 音频驱动，只验证流装载与 play 调用）
	bgm.muted = false
	bgm._play("res://assets/audio/bgm/IC1.ogg")
	check_true("play: OGG stream assigned", bgm.player.stream is AudioStreamOggVorbis)
	check_true("play: player is playing", bgm.player.playing)
	if bgm.player.stream is AudioStreamOggVorbis:
		check("play: one-shot mode so finished fires", (bgm.player.stream as AudioStreamOggVorbis).loop, false)
	bgm.player.stop()
	bgm.muted = true

	# 4) 音量映射：0 静音，100 = 0 dB，50 = -6.02 dB
	AppSettings.bgm_volume = 0
	bgm.apply_volume()
	check_true("volume: 0% is silent (-80 dB)", bgm.player.volume_db <= -79.0)
	AppSettings.bgm_volume = 100
	bgm.apply_volume()
	check_true("volume: 100% is 0 dB", absf(bgm.player.volume_db) < 0.01)
	AppSettings.bgm_volume = 50
	bgm.apply_volume()
	check_true("volume: 50% matches linear_to_db(0.5)",
		absf(bgm.player.volume_db - linear_to_db(0.5)) < 0.01)
	root.remove_child(bgm)
	bgm.free()

	# 5) 主菜单设置页：滑条改音量 → AppSettings 存储 + BgmPlayer 实时生效
	DirAccess.remove_absolute(tmp_abs)
	var home = load("res://home.tscn").instantiate()
	root.add_child(home)
	await process_frame
	await process_frame
	var bplayer = home.get_node_or_null("BgmPlayer")
	check_true("home: BgmPlayer node lives under home", bplayer != null and bplayer is BgmPlayer)
	check("home: settings default volume 70", AppSettings.bgm_volume, 70)
	home.page = "settings"
	home._render()
	await process_frame
	var slider := _find_slider(home.page_root)
	check_true("settings: BGM volume slider present", slider != null)
	if slider != null:
		check("settings: slider min 0", slider.min_value, 0.0)
		check("settings: slider max 100", slider.max_value, 100.0)
		check("settings: slider step 5", slider.step, 5.0)
		check("settings: slider initial 70", slider.value, 70.0)
		check_true("settings: initial 70% label shown", _find_text(home.page_root, "70%"))
		slider.value = 35.0
		await process_frame
		check("settings: slider writes AppSettings", AppSettings.bgm_volume, 35)
		check_true("settings: 35% label shown", _find_text(home.page_root, "35%"))
		if bplayer != null and bplayer.player != null:
			check_true("settings: live BGM player volume follows slider",
				absf(bplayer.player.volume_db - linear_to_db(0.35)) < 0.01)
	var cfg2 := ConfigFile.new()
	check("settings: saved file readable", cfg2.load(tmp), OK)
	check("settings: slider value persisted", int(cfg2.get_value("audio", "bgm_volume", -1)), 35)

	# 6) 局内设置窗：进局后主菜单那只 BgmPlayer 还在放，拖滑条要当场跟着变，
	#    不能等这一曲放完/回主菜单才生效（原先局内窗只写 AppSettings，不刷播放器）。
	var gw = load("res://scripts/ui/game_settings_window.gd").new()
	root.add_child(gw)
	await process_frame
	gw.open()
	await process_frame
	await process_frame
	check("ingame: slider opens at saved volume", gw.volume_slider().value, 35.0)
	gw.volume_slider().value = 20.0
	await process_frame
	check("ingame: slider writes AppSettings", AppSettings.bgm_volume, 20)
	check("ingame: label follows", gw._vol_label.text, "20%")
	if bplayer != null and bplayer.player != null:
		check_true("ingame: live BGM player volume follows at once",
			absf(bplayer.player.volume_db - linear_to_db(0.20)) < 0.01)
	gw.volume_slider().value = 0.0
	await process_frame
	if bplayer != null and bplayer.player != null:
		check_true("ingame: 0% silences the live BGM player", bplayer.player.volume_db <= -79.0)
	gw.reset_button().pressed.emit()
	await process_frame
	check("ingame: reset restores default 70", AppSettings.bgm_volume, 70)
	if bplayer != null and bplayer.player != null:
		check_true("ingame: reset re-applies volume to live BGM player",
			absf(bplayer.player.volume_db - linear_to_db(0.70)) < 0.01)
	root.remove_child(gw)
	gw.queue_free()
	await process_frame

	# 清理
	root.remove_child(home)
	home.queue_free()
	await process_frame
	DirAccess.remove_absolute(tmp_abs)
	AppSettings.settings_path = old_path
	AppSettings.bgm_volume = old_vol
	print("BGM  passes=%d  fails=%d" % [passes, fails])
	quit(1 if fails > 0 else 0)
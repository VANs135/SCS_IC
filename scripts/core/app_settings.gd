class_name AppSettings
extends RefCounted

## Player-facing shell settings. Saves to user://settings.cfg so the front menu
## and the board shell read one source instead of each keeping its own copy.

const PATH := "user://settings.cfg"
static var settings_path := PATH
const SCALES := [1.0, 1.25, 1.5]
const DEFAULT_BGM_VOLUME := 70
## 盘面填色档位（可移动范围、可放增援格、撤离格、撤退/推进落点共用一套）。
## 数值表在 Board 的 FILL_STYLES，这里只管存玩家选的是哪一档。
const FILL_STYLES := ["soft", "clear", "bold"]
const FILL_STYLE_LABELS := {"soft": "柔和", "clear": "清晰", "bold": "浓显"}
const FILL_STYLE_DEFAULT := "clear"
## 对局内「作战参谋」开关。功能仍在测试中，默认关闭：关着时对局右下角不出现参谋立绘，
## 也就没有任何拟案 / 托管入口；在设置里打开后当场出现，不用重开这一局。
const DEFAULT_STAFF_ENABLED := false

static var fullscreen := false
static var ui_scale := 1.0
## 背景音乐音量（0–100）。设置页滑条修改，BgmPlayer 读取并映射成 dB。
static var bgm_volume := DEFAULT_BGM_VOLUME
static var fill_style := FILL_STYLE_DEFAULT
static var staff_enabled := DEFAULT_STAFF_ENABLED


static func load_settings() -> void:
	fullscreen = false
	ui_scale = 1.0
	bgm_volume = DEFAULT_BGM_VOLUME
	fill_style = FILL_STYLE_DEFAULT
	staff_enabled = DEFAULT_STAFF_ENABLED
	var cfg := ConfigFile.new()
	if cfg.load(settings_path) != OK:
		return
	fullscreen = bool(cfg.get_value("display", "fullscreen", false))
	var s := float(cfg.get_value("display", "ui_scale", 1.0))
	ui_scale = _nearest_scale(s)
	bgm_volume = clampi(int(round(float(cfg.get_value("audio", "bgm_volume", DEFAULT_BGM_VOLUME)))), 0, 100)
	fill_style = _known_fill_style(str(cfg.get_value("board", "fill_style", FILL_STYLE_DEFAULT)))
	staff_enabled = bool(cfg.get_value("game", "staff_enabled", DEFAULT_STAFF_ENABLED))


static func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("display", "fullscreen", fullscreen)
	cfg.set_value("display", "ui_scale", ui_scale)
	cfg.set_value("audio", "bgm_volume", bgm_volume)
	cfg.set_value("board", "fill_style", fill_style)
	cfg.set_value("game", "staff_enabled", staff_enabled)
	cfg.save(settings_path)


static func set_fullscreen(value: bool) -> void:
	fullscreen = value
	save_settings()


static func set_ui_scale(value: float) -> void:
	ui_scale = _nearest_scale(value)
	save_settings()


static func set_bgm_volume(value: float) -> void:
	bgm_volume = clampi(int(round(value)), 0, 100)
	save_settings()


static func set_fill_style(value: String) -> void:
	fill_style = _known_fill_style(value)
	save_settings()


## 参谋（测试中）：开关即时生效，下一帧对局里的参谋立绘按新状态出现或收起。
static func set_staff_enabled(value: bool) -> void:
	staff_enabled = value
	save_settings()


static func reset() -> void:
	fullscreen = false
	ui_scale = 1.0
	bgm_volume = DEFAULT_BGM_VOLUME
	fill_style = FILL_STYLE_DEFAULT
	staff_enabled = DEFAULT_STAFF_ENABLED
	save_settings()


static func _known_fill_style(value: String) -> String:
	return value if value in FILL_STYLES else FILL_STYLE_DEFAULT


static func _nearest_scale(value: float) -> float:
	var best: float = SCALES[0]
	for s in SCALES:
		if absf(float(s) - value) < absf(best - value):
			best = float(s)
	return best


## Applied to the real window, not to a control, so the whole shell (menu and
## board) scales together. Headless runs have no window mode to change.
static func apply(win: Window) -> void:
	if win == null:
		return
	win.content_scale_factor = ui_scale
	if DisplayServer.get_name() == "headless":
		return
	var want := DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen \
		else DisplayServer.WINDOW_MODE_WINDOWED
	if DisplayServer.window_get_mode() != want:
		DisplayServer.window_set_mode(want)

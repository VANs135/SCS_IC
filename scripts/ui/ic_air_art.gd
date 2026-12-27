class_name IcAirArt
extends RefCounted
## Iron Curtain 机模绘制：按空军单位的实际型号画俯视机影。
## 冷战一作战区里同一剧本会同时出现 MiG-21 / F-4 / Tornado / Mirage / Su-25 等四十余型，
## 逐张贴图既不现实也容易串版，这里按「气动布局族 + 该型参数」参数化绘制：
## 同一族共用轮廓骨架，逐型改翼展、后掠、翼弦、进气道、发动机数、垂尾、涂装与国籍标志，
## 保证牌面写哪个型号就画哪个型号。
##
## 坐标约定（调用方已把 transform 设到机位）：机头朝 -Y，翼展 = span，
## 机身长度 L = len * span，y 由 -L/2（机头）到 +L/2（机尾）。
## 机翼参数全部以机身长度为基准：
##   wing_y  —— 翼根前缘位置（0 机头 … 1 机尾）
##   sweep   —— 翼尖前缘相对翼根前缘的后掠量
##   wch     —— 翼根弦长；tip_ch —— 翼尖弦长

enum { MARK_NONE, MARK_STAR_US, MARK_RAF, MARK_RED_STAR, MARK_CROSS, MARK_FR }

## 涂装：机身、翼面、暗面/线条、座舱玻璃、金属件
const SCHEMES := {
	"od": {"base": Color(0.45, 0.44, 0.32), "wing": Color(0.39, 0.39, 0.28),
		"dark": Color(0.22, 0.23, 0.16), "glass": Color(0.60, 0.74, 0.78), "metal": Color(0.58, 0.59, 0.55)},
	"raf": {"base": Color(0.36, 0.42, 0.34), "wing": Color(0.31, 0.37, 0.30),
		"dark": Color(0.18, 0.22, 0.18), "glass": Color(0.58, 0.73, 0.77), "metal": Color(0.55, 0.57, 0.53)},
	"vvs": {"base": Color(0.32, 0.37, 0.28), "wing": Color(0.28, 0.33, 0.25),
		"dark": Color(0.16, 0.19, 0.14), "glass": Color(0.56, 0.70, 0.74), "metal": Color(0.52, 0.54, 0.50)},
	"nato": {"base": Color(0.56, 0.60, 0.62), "wing": Color(0.49, 0.53, 0.55),
		"dark": Color(0.28, 0.31, 0.33), "glass": Color(0.66, 0.80, 0.84), "metal": Color(0.70, 0.73, 0.74)},
	"sea": {"base": Color(0.38, 0.40, 0.33), "wing": Color(0.32, 0.35, 0.29),
		"dark": Color(0.19, 0.21, 0.17), "glass": Color(0.60, 0.74, 0.78), "metal": Color(0.58, 0.60, 0.56)},
	"wp": {"base": Color(0.40, 0.45, 0.34), "wing": Color(0.34, 0.40, 0.30),
		"dark": Color(0.20, 0.24, 0.18), "glass": Color(0.58, 0.72, 0.76), "metal": Color(0.55, 0.57, 0.52)},
}

const PRESETS := {
	# ---------------- 活塞机
	"p_inline": {"len": 1.32, "fus": 0.082, "wing_y": 0.30, "ws": 0.92, "sweep": 0.02, "wch": 0.23,
		"tip_ch": 0.11, "tail_y": 0.72, "span_t": 0.42, "ch_t": 0.13, "fins": 1, "fin_y": 0.74,
		"fin_l": 0.20, "fin_h": 0.030, "props": 1, "canopy": [0.16, 0.40, 0.042]},
	"p_radial": {"len": 1.24, "fus": 0.104, "wing_y": 0.29, "ws": 0.96, "sweep": 0.0, "wch": 0.25,
		"tip_ch": 0.13, "tail_y": 0.70, "span_t": 0.44, "ch_t": 0.14, "fins": 1, "fin_y": 0.73,
		"fin_l": 0.21, "fin_h": 0.034, "props": 1, "canopy": [0.17, 0.42, 0.048]},
	"p_twin": {"len": 1.34, "fus": 0.088, "wing_y": 0.30, "ws": 1.0, "sweep": 0.03, "wch": 0.22,
		"tip_ch": 0.11, "tail_y": 0.68, "span_t": 0.42, "ch_t": 0.13, "fins": 1, "fin_y": 0.72,
		"fin_l": 0.19, "fin_h": 0.030, "props": 2, "eng_x": 0.34, "canopy": [0.10, 0.30, 0.048]},
	# ---------------- 喷气机
	"j_early": {"len": 1.16, "fus": 0.094, "wing_y": 0.36, "ws": 0.90, "sweep": 0.21, "wch": 0.21,
		"tip_ch": 0.04, "tail_y": 0.74, "span_t": 0.38, "ch_t": 0.11, "fins": 1, "fin_y": 0.80,
		"fin_l": 0.20, "fin_h": 0.026, "props": 0, "intake": "nose", "canopy": [0.20, 0.42, 0.040]},
	"j_swept": {"len": 1.30, "fus": 0.088, "wing_y": 0.36, "ws": 0.86, "sweep": 0.24, "wch": 0.21,
		"tip_ch": 0.06, "tail_y": 0.76, "span_t": 0.36, "ch_t": 0.11, "fins": 1, "fin_y": 0.82,
		"fin_l": 0.22, "fin_h": 0.026, "props": 0, "intake": "side", "canopy": [0.19, 0.43, 0.042]},
	"j_delta": {"len": 1.32, "fus": 0.082, "wing_y": 0.40, "ws": 0.84, "sweep": 0.42, "wch": 0.42,
		"tip_ch": 0.012, "tail_y": 0.0, "span_t": 0.0, "ch_t": 0.0, "fins": 1, "fin_y": 0.86,
		"fin_l": 0.22, "fin_h": 0.024, "props": 0, "intake": "nose", "canopy": [0.17, 0.40, 0.040]},
	"j_swing": {"len": 1.32, "fus": 0.092, "wing_y": 0.40, "ws": 0.86, "sweep": 0.34, "wch": 0.20,
		"tip_ch": 0.05, "tail_y": 0.76, "span_t": 0.34, "ch_t": 0.12, "fins": 1, "fin_y": 0.82,
		"fin_l": 0.24, "fin_h": 0.028, "props": 0, "intake": "side", "canopy": [0.17, 0.41, 0.044],
		"strake": true},
	"j_twin": {"len": 1.38, "fus": 0.096, "wing_y": 0.38, "ws": 0.90, "sweep": 0.23, "wch": 0.22,
		"tip_ch": 0.06, "tail_y": 0.78, "span_t": 0.40, "ch_t": 0.12, "fins": 2, "fin_y": 0.84,
		"fin_l": 0.24, "fin_h": 0.025, "props": 0, "intake": "side", "engines": 2,
		"canopy": [0.17, 0.41, 0.046]},
	"j_light": {"len": 1.30, "fus": 0.080, "wing_y": 0.44, "ws": 0.82, "sweep": 0.28, "wch": 0.20,
		"tip_ch": 0.04, "tail_y": 0.80, "span_t": 0.34, "ch_t": 0.10, "fins": 1, "fin_y": 0.86,
		"fin_l": 0.22, "fin_h": 0.022, "props": 0, "intake": "side", "canopy": [0.15, 0.38, 0.042]},
	"j_straight": {"len": 1.22, "fus": 0.100, "wing_y": 0.33, "ws": 1.0, "sweep": 0.02, "wch": 0.26,
		"tip_ch": 0.12, "tail_y": 0.74, "span_t": 0.40, "ch_t": 0.12, "fins": 1, "fin_y": 0.80,
		"fin_l": 0.22, "fin_h": 0.028, "props": 0, "intake": "side", "canopy": [0.13, 0.35, 0.046]},
	"j_bomber": {"len": 1.40, "fus": 0.086, "wing_y": 0.35, "ws": 1.02, "sweep": 0.08, "wch": 0.21,
		"tip_ch": 0.10, "tail_y": 0.72, "span_t": 0.40, "ch_t": 0.12, "fins": 1, "fin_y": 0.78,
		"fin_l": 0.20, "fin_h": 0.026, "props": 0, "intake": "side", "engines": 2, "eng_x": 0.34,
		"canopy": [0.07, 0.22, 0.038], "glazed": true},
	# 战略重轰（四发、平直翼、双垂尾）：只作「无具体算子的战略投送」通用机影
	"p_heavy": {"len": 1.66, "fus": 0.108, "wing_y": 0.33, "ws": 1.22, "sweep": 0.01, "wch": 0.25,
		"tip_ch": 0.10, "tail_y": 0.70, "span_t": 0.46, "ch_t": 0.13, "fins": 2, "fin_y": 0.72,
		"fin_l": 0.24, "fin_h": 0.026, "props": 4, "canopy": [0.12, 0.36, 0.044], "glazed": true},
}

const MODELS := {
	# ---- 1945 活塞 ----
	"p47": {"fam": "p_radial", "scheme": "od", "mark": MARK_STAR_US, "span_scale": 1.0, "fus": 0.115},
	"a20": {"fam": "p_twin", "scheme": "od", "mark": MARK_STAR_US, "fins": 1},
	"b26": {"fam": "p_twin", "scheme": "od", "mark": MARK_STAR_US, "len": 1.40, "fins": 2,
		"fin_h": 0.026, "fin_y": 0.74},
	"spitfire": {"fam": "p_inline", "scheme": "raf", "mark": MARK_RAF, "ws": 0.88, "wch": 0.26,
		"tip_ch": 0.11, "elliptic": true, "fus": 0.078},
	"typhoon": {"fam": "p_radial", "scheme": "raf", "mark": MARK_RAF, "ws": 1.0, "fus": 0.110},
	"yak3": {"fam": "p_inline", "scheme": "vvs", "mark": MARK_RED_STAR, "ws": 0.84, "len": 1.26},
	"yak9": {"fam": "p_inline", "scheme": "vvs", "mark": MARK_RED_STAR, "ws": 0.86, "len": 1.30},
	"la7": {"fam": "p_radial", "scheme": "vvs", "mark": MARK_RED_STAR, "ws": 0.86, "fus": 0.098},
	"il2": {"fam": "p_radial", "scheme": "vvs", "mark": MARK_RED_STAR, "ws": 0.94, "fus": 0.112,
		"gull": true},
	"pe2": {"fam": "p_twin", "scheme": "vvs", "mark": MARK_RED_STAR, "ws": 0.96},
	# ---- 喷气：苏东 ----
	"mig15": {"fam": "j_early", "scheme": "wp", "mark": MARK_RED_STAR, "ws": 0.84, "len": 1.12},
	"mig17": {"fam": "j_early", "scheme": "wp", "mark": MARK_RED_STAR, "ws": 0.86, "len": 1.16},
	"mig19": {"fam": "j_early", "scheme": "wp", "mark": MARK_RED_STAR, "ws": 0.82, "sweep": 0.18,
		"wch": 0.19},
	"mig21": {"fam": "j_delta", "scheme": "wp", "mark": MARK_RED_STAR, "ws": 0.76, "len": 1.36,
		"wch": 0.24},
	"mig23": {"fam": "j_swing", "scheme": "wp", "mark": MARK_RED_STAR, "ws": 0.84, "intake": "side"},
	"mig27": {"fam": "j_swing", "scheme": "wp", "mark": MARK_RED_STAR, "ws": 0.82, "fus": 0.098,
		"canopy": [0.10, 0.32, 0.046]},
	"mig29": {"fam": "j_twin", "scheme": "wp", "mark": MARK_RED_STAR, "ws": 0.90, "len": 1.32,
		"fusion": true},
	"su7": {"fam": "j_swept", "scheme": "wp", "mark": MARK_RED_STAR, "ws": 0.90, "intake": "nose",
		"fus": 0.094},
	"su17": {"fam": "j_swing", "scheme": "wp", "mark": MARK_RED_STAR, "ws": 0.84},
	"su24": {"fam": "j_bomber", "scheme": "wp", "mark": MARK_RED_STAR, "len": 1.40, "sweep": 0.26,
		"engines": 2},
	"su25": {"fam": "j_straight", "scheme": "wp", "mark": MARK_RED_STAR, "ws": 0.90, "engines": 2},
	"su27": {"fam": "j_twin", "scheme": "wp", "mark": MARK_RED_STAR, "ws": 0.94, "len": 1.44,
		"fusion": true},
	"il28": {"fam": "j_bomber", "scheme": "wp", "mark": MARK_RED_STAR, "ws": 0.94, "len": 1.36},
	# ---- 喷气：北约 ----
	"f4": {"fam": "j_twin", "scheme": "nato", "mark": MARK_STAR_US, "fins": 1, "span_t": 0.30,
		"ch_t": 0.09, "fin_y": 0.80, "delta_t": true},
	"f15": {"fam": "j_twin", "scheme": "nato", "mark": MARK_STAR_US, "ws": 0.92, "fusion": true},
	"f16": {"fam": "j_light", "scheme": "nato", "mark": MARK_STAR_US, "ws": 0.84},
	"f18": {"fam": "j_twin", "scheme": "nato", "mark": MARK_STAR_US, "ws": 0.90, "len": 1.34},
	"f104": {"fam": "j_light", "scheme": "nato", "mark": MARK_STAR_US, "ws": 0.56, "len": 1.50,
		"wch": 0.18, "tip_ch": 0.06, "sweep": 0.08, "wing_y": 0.44},
	"f100": {"fam": "j_swept", "scheme": "nato", "mark": MARK_STAR_US, "ws": 0.82, "len": 1.24},
	"f102": {"fam": "j_delta", "scheme": "nato", "mark": MARK_STAR_US, "ws": 0.80, "intake": "side",
		"len": 1.40},
	"f105": {"fam": "j_swept", "scheme": "nato", "mark": MARK_STAR_US, "ws": 0.86, "len": 1.34,
		"fus": 0.096},
	"f111": {"fam": "j_swing", "scheme": "sea", "mark": MARK_STAR_US, "ws": 0.92, "len": 1.46,
		"engines": 2, "fin_l": 0.28},
	"a7": {"fam": "j_straight", "scheme": "sea", "mark": MARK_STAR_US, "ws": 0.92, "fus": 0.106,
		"intake": "side"},
	"a10": {"fam": "j_straight", "scheme": "sea", "mark": MARK_STAR_US, "ws": 1.0, "engines": 2,
		"pods": 2, "fins": 2, "fin_h": 0.024, "wing_y": 0.31, "wch": 0.30},
	"f84f": {"fam": "j_early", "scheme": "nato", "mark": MARK_STAR_US, "ws": 0.84},
	"canberra": {"fam": "j_bomber", "scheme": "raf", "mark": MARK_RAF, "ws": 1.0, "len": 1.42},
	"harrier": {"fam": "j_straight", "scheme": "raf", "mark": MARK_RAF, "ws": 0.86, "outrigger": true,
		"fus": 0.104},
	"javelin": {"fam": "j_delta", "scheme": "raf", "mark": MARK_RAF, "ws": 0.92, "intake": "side",
		"wch": 0.28, "sweep": 0.30},
	"uk_phantom": {"fam": "j_twin", "scheme": "raf", "mark": MARK_RAF, "fins": 1, "span_t": 0.30,
		"ch_t": 0.09, "fin_y": 0.80, "delta_t": true},
	"tornado": {"fam": "j_swing", "scheme": "raf", "mark": MARK_RAF, "ws": 0.90, "engines": 2,
		"len": 1.38},
	"mirage3": {"fam": "j_delta", "scheme": "nato", "mark": MARK_FR, "ws": 0.78, "intake": "side",
		"wch": 0.24},
	"mirage_f1": {"fam": "j_swept", "scheme": "nato", "mark": MARK_FR, "ws": 0.80, "intake": "side",
		"wch": 0.22},
	"mirage2000": {"fam": "j_delta", "scheme": "nato", "mark": MARK_FR, "ws": 0.82, "intake": "side"},
	"mystere": {"fam": "j_swept", "scheme": "nato", "mark": MARK_FR, "ws": 0.80, "intake": "nose"},
	"cf18": {"fam": "j_twin", "scheme": "nato", "mark": MARK_STAR_US, "ws": 0.90, "len": 1.34},
	"default_jet": {"fam": "j_swept", "scheme": "nato", "mark": MARK_STAR_US},
	# 无具体空军算子时的战略投送机影（不冒充任何一型计数器）
	"bomber_nato": {"fam": "p_heavy", "scheme": "nato", "mark": MARK_STAR_US},
	"bomber_wp": {"fam": "p_heavy", "scheme": "wp", "mark": MARK_RED_STAR},
}


## 型号名（单位名 / 型号串）→ 机模键。
static func key_for(text: String) -> String:
	var s := text.to_lower().replace("(", " ").replace(")", " ")
	if s.contains("mirage 2000"): return "mirage2000"
	if s.contains("mirage f-1") or s.contains("mirage f1"): return "mirage_f1"
	if s.contains("mirage iii") or s.contains("mirage 3"): return "mirage3"
	if s.contains("mystere"): return "mystere"
	if s.contains("mig-15"): return "mig15"
	if s.contains("mig-17"): return "mig17"
	if s.contains("mig-19"): return "mig19"
	if s.contains("mig-21"): return "mig21"
	if s.contains("mig-23"): return "mig23"
	if s.contains("mig-27"): return "mig27"
	if s.contains("mig-29"): return "mig29"
	if s.contains("su-7"): return "su7"
	if s.contains("su-17"): return "su17"
	if s.contains("su-24"): return "su24"
	if s.contains("su-25"): return "su25"
	if s.contains("su-27"): return "su27"
	if s.contains("il-28"): return "il28"
	if s.contains("il-2"): return "il2"
	if s.contains("pe-2"): return "pe2"
	if s.contains("yak-3"): return "yak3"
	if s.contains("yak-9"): return "yak9"
	if s.contains("la-7"): return "la7"
	if s.contains("p-47"): return "p47"
	if s.contains("a-20"): return "a20"
	if s.contains("b-26"): return "b26"
	if s.contains("spitfire"): return "spitfire"
	if s.contains("typhoon"): return "typhoon"
	if s.contains("canberra"): return "canberra"
	if s.contains("harrier"): return "harrier"
	if s.contains("javelin"): return "javelin"
	if s.contains("phantom"): return "uk_phantom"
	if s.contains("tornado"): return "tornado"
	if s.contains("f-4"): return "f4"
	if s.contains("f-15"): return "f15"
	if s.contains("f-16"): return "f16"
	if s.contains("cf-18") or s.contains("f-18") or s.contains("f/a-18"): return "cf18"
	if s.contains("f-104"): return "f104"
	if s.contains("f-100"): return "f100"
	if s.contains("f-102"): return "f102"
	if s.contains("f-105"): return "f105"
	if s.contains("f-111"): return "f111"
	if s.contains("f-84"): return "f84f"
	if s.contains("a-7"): return "a7"
	if s.contains("a-10"): return "a10"
	return "default_jet"


static func spec(key: String) -> Dictionary:
	var m: Dictionary = MODELS.get(key, MODELS["default_jet"])
	var sp: Dictionary = (PRESETS.get(str(m.get("fam", "j_swept")), PRESETS["j_swept"]) as Dictionary).duplicate(true)
	for k in m.keys():
		if k == "fam":
			continue
		sp[k] = m[k]
	return sp


## 画一架俯视机影。调用方需先把 transform 设到机位（含旋转与缩放），
## span 为翼展像素，alpha 为整体透明度，flame 为尾焰强度 0..1。
static func draw(cv: CanvasItem, key: String, span: float, alpha: float = 1.0,
		shadow: bool = false, flame: float = 0.0) -> void:
	var sp := spec(key)
	var sch: Dictionary = SCHEMES.get(str(sp.get("scheme", "nato")), SCHEMES["nato"])
	var a := clampf(alpha, 0.0, 1.0)
	if a <= 0.01 or span <= 1.0:
		return
	var L: float = float(sp.get("len", 1.3)) * span
	var hw: float = float(sp.get("fus", 0.09)) * span
	var yN := -L * 0.5
	var yT := L * 0.5
	var half_ws: float = float(sp.get("ws", 0.9)) * span * 0.5
	var base: Color = sch["base"]
	var wing_c: Color = sch["wing"]
	var dark: Color = sch["dark"]
	var glass: Color = sch["glass"]
	var metal: Color = sch["metal"]
	base.a = a
	wing_c.a = a
	dark.a = a
	glass.a = minf(1.0, 0.92 * a)
	metal.a = a
	var line_w: float = maxf(0.7, span * 0.007)
	var line_c := Color(dark.r, dark.g, dark.b, 0.55 * a)

	if shadow:
		var sh := PackedVector2Array()
		for i in 20:
			var ang := float(i) / 20.0 * TAU
			sh.append(Vector2(cos(ang) * span * 0.34, sin(ang) * L * 0.50))
		cv.draw_colored_polygon(sh, Color(0.0, 0.0, 0.0, 0.18 * a))

	var wing_y: float = yN + L * float(sp.get("wing_y", 0.36))
	var sweep: float = L * float(sp.get("sweep", 0.2))
	var wch: float = L * float(sp.get("wch", 0.21))
	var tip_ch: float = L * float(sp.get("tip_ch", 0.06))
	var root_x: float = hw * 0.85

	# ---- 边条（变后掠机型的翼根前伸）
	if bool(sp.get("strake", false)):
		for side in [-1.0, 1.0]:
			var sgf: float = float(side)
			var st := PackedVector2Array([
				Vector2(sgf * hw * 0.9, wing_y - L * 0.16),
				Vector2(sgf * hw * 1.5, wing_y - L * 0.02),
				Vector2(sgf * root_x, wing_y + wch * 0.55),
			])
			cv.draw_colored_polygon(st, wing_c)

	# ---- 机翼
	for side in [-1.0, 1.0]:
		var sg: float = float(side)
		var pts := PackedVector2Array()
		if bool(sp.get("elliptic", false)):
			# 椭圆翼（喷火）：前后缘都按椭圆收，最厚在翼根
			var n := 9
			for i in n + 1:
				var u := float(i) / float(n)
				var x: float = sg * half_ws * sin(u * PI * 0.5)
				var k_u: float = sqrt(maxf(0.02, 1.0 - u * u * 0.94))
				var chord: float = wch * k_u
				var le: float = wing_y + wch * (1.0 - k_u) * 0.55
				pts.append(Vector2(x, le))
			for j in range(n, -1, -1):
				var u2 := float(j) / float(n)
				var x2: float = sg * half_ws * sin(u2 * PI * 0.5)
				var k2: float = sqrt(maxf(0.02, 1.0 - u2 * u2 * 0.94))
				var chord2: float = wch * k2
				var le2: float = wing_y + wch * (1.0 - k2) * 0.55
				pts.append(Vector2(x2, le2 + chord2))
		elif bool(sp.get("gull", false)):
			var g := PackedVector2Array([
				Vector2(sg * root_x, wing_y - L * 0.03),
				Vector2(sg * half_ws * 0.45, wing_y + sweep * 0.15),
				Vector2(sg * half_ws, wing_y + sweep),
				Vector2(sg * half_ws, wing_y + sweep + tip_ch),
				Vector2(sg * half_ws * 0.40, wing_y + wch * 1.02),
				Vector2(sg * root_x, wing_y + wch),
			])
			pts = g
		else:
			pts = PackedVector2Array([
				Vector2(sg * root_x, wing_y),
				Vector2(sg * half_ws, wing_y + sweep),
				Vector2(sg * half_ws, wing_y + sweep + tip_ch),
				Vector2(sg * root_x, wing_y + wch),
			])
		if pts.size() >= 3:
			cv.draw_colored_polygon(pts, wing_c)
			var outline := pts.duplicate()
			outline.append(pts[0])
			cv.draw_polyline(outline, line_c, line_w, true)
			# 翼面副翼/襟翼分块线
			if tip_ch > span * 0.03:
				var mid_le: Vector2 = (pts[0] + pts[1]) * 0.5
				var mid_te: Vector2 = (pts[3] + pts[2]) * 0.5
				cv.draw_line(mid_le, mid_te, Color(dark.r, dark.g, dark.b, 0.30 * a), maxf(0.6, span * 0.004), true)

	# ---- 平尾 / 三角翼的升降副翼
	var span_t: float = float(sp.get("span_t", 0.38)) * span * 0.5
	var tail_y: float = yN + L * float(sp.get("tail_y", 0.76))
	var ch_t: float = L * float(sp.get("ch_t", 0.11))
	if span_t > 2.0 and ch_t > 1.0:
		for side2 in [-1.0, 1.0]:
			var sg2: float = float(side2)
			var tp: PackedVector2Array
			if bool(sp.get("delta_t", false)):
				tp = PackedVector2Array([
					Vector2(sg2 * hw * 0.8, tail_y - ch_t * 0.2),
					Vector2(sg2 * span_t, tail_y + ch_t * 0.9),
					Vector2(sg2 * span_t, tail_y + ch_t * 1.35),
					Vector2(sg2 * hw * 0.8, tail_y + ch_t),
				])
			else:
				tp = PackedVector2Array([
					Vector2(sg2 * hw * 0.8, tail_y),
					Vector2(sg2 * span_t, tail_y + ch_t * 0.32),
					Vector2(sg2 * span_t, tail_y + ch_t * 0.80),
					Vector2(sg2 * hw * 0.8, tail_y + ch_t),
				])
			cv.draw_colored_polygon(tp, wing_c)
			cv.draw_polyline(PackedVector2Array([tp[0], tp[1], tp[2], tp[3]]), line_c, line_w * 0.8, true)

	# ---- 机身
	var nose_w: float = hw * (0.40 if str(sp.get("intake", "")) == "nose" else 0.34)
	var fpts := PackedVector2Array([
		Vector2(0.0, yN),
		Vector2(nose_w, yN + L * 0.05),
		Vector2(hw, yN + L * 0.22),
		Vector2(hw * 0.99, yN + L * 0.62),
		Vector2(hw * 0.86, yT - L * 0.04),
		Vector2(hw * 0.34, yT),
		Vector2(-hw * 0.34, yT),
		Vector2(-hw * 0.86, yT - L * 0.04),
		Vector2(-hw * 0.99, yN + L * 0.62),
		Vector2(-hw, yN + L * 0.22),
		Vector2(-nose_w, yN + L * 0.05),
	])
	cv.draw_colored_polygon(fpts, base)
	cv.draw_polyline(fpts, Color(dark.r, dark.g, dark.b, 0.45 * a), line_w, true)
	# 机背高光（让机身从翼面上读得出来）
	cv.draw_line(Vector2(-hw * 0.34, yN + L * 0.16), Vector2(-hw * 0.30, yT - L * 0.10),
		Color(1.0, 1.0, 1.0, 0.10 * a), maxf(1.0, span * 0.03), true)

	# ---- 双发短舱 / 翼上吊舱
	if int(sp.get("pods", 0)) > 0:
		for side3 in [-1.0, 1.0]:
			var sg3: float = float(side3)
			var px: float = sg3 * half_ws * 0.60
			var pod := PackedVector2Array([
				Vector2(px - span * 0.038, wing_y - L * 0.06),
				Vector2(px + span * 0.038, wing_y - L * 0.06),
				Vector2(px + span * 0.032, wing_y + L * 0.20),
				Vector2(px - span * 0.032, wing_y + L * 0.20),
			])
			cv.draw_colored_polygon(pod, base)
			cv.draw_polyline(PackedVector2Array([pod[0], pod[1], pod[2], pod[3]]), line_c, line_w * 0.8, true)
	if int(sp.get("engines", 0)) >= 2 and int(sp.get("props", 0)) == 0:
		for side4 in [-1.0, 1.0]:
			var sg4: float = float(side4)
			var ex: float = sg4 * half_ws * float(sp.get("eng_x", 0.36))
			var nac := PackedVector2Array([
				Vector2(ex - span * 0.048, wing_y - L * 0.13),
				Vector2(ex + span * 0.048, wing_y - L * 0.13),
				Vector2(ex + span * 0.042, wing_y + L * 0.24),
				Vector2(ex - span * 0.042, wing_y + L * 0.24),
			])
			cv.draw_colored_polygon(nac, wing_c)
			cv.draw_polyline(PackedVector2Array([nac[0], nac[1], nac[2], nac[3]]), line_c, line_w * 0.8, true)
			cv.draw_circle(Vector2(ex, wing_y + L * 0.24), span * 0.030, Color(0.10, 0.11, 0.11, a))

	# ---- 进气道
	if str(sp.get("intake", "")) == "nose":
		cv.draw_circle(Vector2(0.0, yN + L * 0.06), nose_w * 0.92, Color(dark.r * 0.55, dark.g * 0.55, dark.b * 0.55, a))
		cv.draw_circle(Vector2(0.0, yN + L * 0.06), nose_w * 0.42, Color(0.05, 0.06, 0.06, a))
	elif str(sp.get("intake", "")) == "side":
		for side5 in [-1.0, 1.0]:
			var sg5: float = float(side5)
			var ip := PackedVector2Array([
				Vector2(sg5 * hw * 0.75, yN + L * 0.13),
				Vector2(sg5 * hw * 1.38, yN + L * 0.22),
				Vector2(sg5 * hw * 1.32, yN + L * 0.42),
				Vector2(sg5 * hw * 0.72, yN + L * 0.36),
			])
			cv.draw_colored_polygon(ip, Color(dark.r * 0.72, dark.g * 0.72, dark.b * 0.72, a))

	# ---- 垂尾（俯视为窄梯形，双垂尾分列两侧）
	var fin_h: float = span * float(sp.get("fin_h", 0.026))
	var fin_l: float = L * float(sp.get("fin_l", 0.22))
	var fin_y: float = yN + L * float(sp.get("fin_y", 0.80))
	if int(sp.get("fins", 1)) >= 1:
		var offsets: Array = [0.0] if int(sp.get("fins", 1)) == 1 else [-half_ws * 0.26, half_ws * 0.26]
		for off in offsets:
			var ox: float = float(off)
			var fp := PackedVector2Array([
				Vector2(ox, fin_y - fin_l),
				Vector2(ox + fin_h * 1.7, fin_y - fin_l * 0.60),
				Vector2(ox + fin_h * 0.62, fin_y),
				Vector2(ox - fin_h * 0.62, fin_y),
				Vector2(ox - fin_h * 1.7, fin_y - fin_l * 0.60),
			])
			cv.draw_colored_polygon(fp, base)
			cv.draw_polyline(PackedVector2Array([fp[0], fp[1], fp[2]]), Color(dark.r, dark.g, dark.b, 0.55 * a), line_w * 0.8, true)

	# ---- 座舱
	var canopy: Array = sp.get("canopy", [0.17, 0.41, 0.044])
	var cy0: float = yN + L * float(canopy[0])
	var cy1: float = yN + L * float(canopy[1])
	var chw: float = span * float(canopy[2])
	var cp := PackedVector2Array([
		Vector2(-chw * 0.34, cy0),
		Vector2(chw * 0.34, cy0),
		Vector2(chw, lerpf(cy0, cy1, 0.40)),
		Vector2(chw * 0.80, cy1),
		Vector2(-chw * 0.80, cy1),
		Vector2(-chw, lerpf(cy0, cy1, 0.40)),
	])
	cv.draw_colored_polygon(cp, glass)
	cv.draw_polyline(PackedVector2Array([cp[0], cp[1], cp[2], cp[3]]), Color(0.14, 0.18, 0.20, 0.50 * a), line_w * 0.7, true)
	if bool(sp.get("glazed", false)):
		cv.draw_circle(Vector2(0.0, yN + L * 0.085), hw * 0.70, Color(glass.r, glass.g, glass.b, 0.60 * a))

	# ---- 螺旋桨 / 尾喷口
	if int(sp.get("props", 0)) > 0:
		var xs: Array
		if int(sp.get("props", 0)) == 1:
			xs = [0.0]
		elif int(sp.get("props", 0)) >= 4:
			# 四发重轰：每侧两台（内侧 0.24、外侧 0.50 半翼展）
			xs = [-half_ws * 0.24, -half_ws * 0.50, half_ws * 0.50, half_ws * 0.24]
		else:
			xs = [-float(sp.get("eng_x", 0.34)) * half_ws, float(sp.get("eng_x", 0.34)) * half_ws]
		for x in xs:
			var cx: float = float(x)
			var py: float = (yN + L * 0.015) if xs.size() == 1 else (wing_y - L * 0.10)
			cv.draw_circle(Vector2(cx, py), span * 0.050, Color(0.16, 0.17, 0.16, 0.22 * a))
			cv.draw_arc(Vector2(cx, py), span * 0.056, 0.0, TAU, 20, Color(0.90, 0.92, 0.88, 0.34 * a), maxf(0.9, span * 0.008), true)
			cv.draw_circle(Vector2(cx, py), span * 0.016, metal)
	else:
		var nozzles: Array = [0.0] if int(sp.get("engines", 1)) < 2 else [-hw * 0.52, hw * 0.52]
		for nz in nozzles:
			var npos := Vector2(float(nz), yT - L * 0.015)
			cv.draw_circle(npos, hw * 0.40, Color(0.08, 0.09, 0.09, a))
			if flame > 0.01:
				var fl: float = clampf(flame, 0.0, 1.0)
				cv.draw_colored_polygon(PackedVector2Array([
					npos + Vector2(-hw * 0.30, 0),
					npos + Vector2(0.0, L * 0.16 * fl),
					npos + Vector2(hw * 0.30, 0),
				]), Color(1.0, 0.72, 0.34, 0.55 * a * fl))
				cv.draw_circle(npos + Vector2(0, L * 0.02), hw * 0.30, Color(1.0, 0.88, 0.62, 0.72 * a * fl))
			cv.draw_arc(npos, hw * 0.50, 2.0, 4.28, 8, Color(metal.r, metal.g, metal.b, 0.45 * a), maxf(0.7, span * 0.007), true)

	if bool(sp.get("outrigger", false)):
		for side6 in [-1.0, 1.0]:
			var sg6: float = float(side6)
			cv.draw_line(Vector2(sg6 * half_ws * 0.55, wing_y + sweep * 0.5),
				Vector2(sg6 * half_ws, wing_y + sweep + L * 0.05),
				Color(metal.r, metal.g, metal.b, 0.75 * a), maxf(1.0, span * 0.010), true)

	# ---- 国籍标志（两翼各一）
	var mark := int(sp.get("mark", MARK_NONE))
	var my: float = wing_y + wch * 0.45
	for side7 in [-1.0, 1.0]:
		var sg7: float = float(side7)
		_mark(cv, mark, Vector2(sg7 * half_ws * 0.60, my), span * 0.055, a)


static func _mark(cv: CanvasItem, kind: int, p: Vector2, r: float, a: float) -> void:
	match kind:
		MARK_STAR_US:
			cv.draw_circle(p, r, Color(0.14, 0.22, 0.50, 0.92 * a))
			_star(cv, p, r * 0.66, Color(0.96, 0.96, 0.94, a), 5)
		MARK_RAF:
			cv.draw_circle(p, r, Color(0.15, 0.26, 0.50, a))
			cv.draw_circle(p, r * 0.68, Color(0.94, 0.94, 0.91, a))
			cv.draw_circle(p, r * 0.34, Color(0.70, 0.17, 0.15, a))
		MARK_RED_STAR:
			_star(cv, p, r * 1.10, Color(0.76, 0.15, 0.13, a), 5)
		MARK_CROSS:
			cv.draw_line(p + Vector2(-r, -r), p + Vector2(r, r), Color(0.09, 0.09, 0.09, a), maxf(1.0, r * 0.45), true)
			cv.draw_line(p + Vector2(-r, r), p + Vector2(r, -r), Color(0.09, 0.09, 0.09, a), maxf(1.0, r * 0.45), true)
		MARK_FR:
			cv.draw_circle(p, r, Color(0.15, 0.26, 0.50, a))
			cv.draw_circle(p, r * 0.66, Color(0.94, 0.94, 0.91, a))
			cv.draw_circle(p, r * 0.31, Color(0.70, 0.17, 0.15, a))


static func _star(cv: CanvasItem, p: Vector2, r: float, col: Color, pts: int = 5) -> void:
	var arr := PackedVector2Array()
	for i in pts * 2:
		var ang := -PI * 0.5 + float(i) * PI / float(pts)
		var rr: float = r if i % 2 == 0 else r * 0.42
		arr.append(p + Vector2.from_angle(ang) * rr)
	cv.draw_colored_polygon(arr, col)

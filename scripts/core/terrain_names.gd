extends RefCounted

## 地形名的中文显示，只服务界面；规则判定一律用地形原文，不读这张表。
## 收录 IC 地图与 TEC 里出现过的地形名（含通规系列的通用叫法），未收录的原样返回，
## 避免界面出现空白。

const ZH := {
	"Open": "开阔地",
	"Clear": "开阔地",
	"Rough": "崎岖地",
	"Mountain": "山地",
	"Forest": "森林",
	"Woods": "树林",
	"Light Woods": "疏林",
	"Orchard": "果园",
	"Village": "村庄",
	"City": "城市",
	"Major City": "主要城市",
	"Hills": "丘陵",
	"Marsh": "湿地",
	"Swamp": "沼泽",
	"Polder": "圩田",
	"Dunes": "沙丘",
	"Water": "水域",
	"Ocean": "海面",
	"Sea": "海面",
	"River/Canal": "河流/运河",
	"Major River": "大河",
	"Sea Line": "海线",
	"Ferry": "渡口",
	"Primary Road": "主要道路",
	"Secondary Road": "次要道路",
	"Secondary Road Bridge": "次要道路桥",
	"Road": "道路",
	"Track": "小径",
	"RR": "铁路",
	"Railroad": "铁路",
	"Bridge": "桥梁",
	"Full-Hex Bridge": "全格桥",
	"Full Hex Bridge": "全格桥",
	"Border": "边界",
	"Entry Area": "入场区",
}

## 没有任何负面地形时，气泡地形行统一写这个词。
const NEUTRAL := "开阔地"


static func zh(name: String) -> String:
	var key := name.strip_edges()
	if key == "":
		return ""
	return str(ZH.get(key, key))


## 该地形是否就是“无修正”的底地形（Open / Clear）。
static func is_neutral(name: String) -> bool:
	return name.strip_edges() in ["Open", "Clear"]

class_name UpgradeCards
extends RefCounted
## 周奖励卡池：中英双语的标题/描述 + 权重。
## 可用性由 Simulation 按当前资源过滤（线路/列车/车厢/桥隧上限、能否升级换乘站）。

const CARDS := {
	"line": {
		"id": "line",
		"title_zh": "新线路",
		"title_en": "New Line",
		"desc_zh": "可以再画一条线路，并附赠 1 列车",
		"desc_en": "Draw another line and get 1 extra train",
		"weight": 3.0,
	},
	"train": {
		"id": "train",
		"title_zh": "列车",
		"title_en": "Train",
		"desc_zh": "增开一列车次，缩短乘客等车时间",
		"desc_en": "Add a train, shorter waits",
		"weight": 4.0,
	},
	"express": {
		"id": "express",
		"title_zh": "新干线",
		"title_en": "Shinkansen",
		"desc_zh": "一列最高速为普通列车 2 倍的高速列车（入库后拖到线路上）",
		"desc_en": "A high-speed train with 2x top speed (drag it onto a line)",
		"weight": 1.2,
	},
	"carriage": {
		"id": "carriage",
		"title_zh": "车厢",
		"title_en": "Carriage",
		"desc_zh": "给线路加挂车厢，单车容量 +6",
		"desc_en": "Attach a carriage: +6 capacity",
		"weight": 3.0,
	},
	"bridge": {
		"id": "bridge",
		"title_zh": "桥梁",
		"title_en": "Bridge",
		"desc_zh": "增加一座桥，可跨越一段连续水面",
		"desc_en": "One more river crossing",
		"weight": 2.5,
	},
	"tunnel": {
		"id": "tunnel",
		"title_zh": "隧道",
		"title_en": "Tunnel",
		"desc_zh": "增加一条隧道，可穿过一段连续山体",
		"desc_en": "Pass through another mountain ridge",
		"weight": 2.5,
	},
	"interchange": {
		"id": "interchange",
		"title_zh": "换乘站",
		"title_en": "Interchange",
		"desc_zh": "拖到车站，容量提升至 12",
		"desc_en": "Upgrade a station to capacity 12",
		"weight": 2.0,
	},
}


static func get_card(card_id: String) -> Dictionary:
	var source: Dictionary = CARDS.get(card_id, {})
	if source.is_empty():
		return {}
	return {
		"id": String(source["id"]),
		"title": Loc.t(String(source["title_zh"]), String(source["title_en"])),
		"desc": Loc.t(String(source["desc_zh"]), String(source["desc_en"])),
		"weight": float(source["weight"]),
	}

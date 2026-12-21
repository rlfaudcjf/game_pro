extends RefCounted
## Loads the design data in res://data/*.json (the same files the design docs describe).

static var config: Dictionary = {}
static var mercs: Dictionary = {}
static var enemies: Dictionary = {}
static var bosses: Dictionary = {}
static var elites: Dictionary = {}
static var joints: Array = []
static var loaded := false


static func load_all() -> void:
	if loaded:
		return
	config = _read("res://data/config.json")
	var m: Dictionary = _read("res://data/mercenaries.json")
	for x in m["mercenaries"]:
		mercs[x["id"]] = x
	var e: Dictionary = _read("res://data/enemies.json")
	for x in e["enemies"]:
		enemies[x["id"]] = x
	for b in e["bosses"]:
		bosses[b["id"]] = b
	elites = e["elites"]
	var f: Dictionary = _read("res://data/fusions.json")
	joints = f["joint_skills"]
	loaded = true


static func _read(path: String) -> Dictionary:
	var txt := FileAccess.get_file_as_string(path)
	var parsed = JSON.parse_string(txt)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("데이터를 읽지 못했습니다: " + path)
		return {}
	return parsed


static func merc_stats(id: String, level: int) -> Dictionary:
	return mercs[id]["levels"][level - 1]


static func merc_name(id: String) -> String:
	return mercs[id]["name_ko"]

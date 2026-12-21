extends Node2D
## A mercenary in one of the two rings. Attacks on its own (docs/02 section 3).

const COLORS := {
	"spearman": Color(0.35, 0.55, 1.0),
	"shieldbearer": Color(0.2, 0.8, 0.75),
	"archer": Color(0.45, 0.85, 0.35),
	"mage": Color(0.7, 0.45, 1.0),
	"scout": Color(0.95, 0.6, 0.25),
	"medic": Color(1.0, 0.95, 0.95),
}
const LABELS := {"spearman": "창", "shieldbearer": "방", "archer": "궁", "mage": "술", "scout": "척", "medic": "의"}

var game
var id := ""
var level := 1
var ring := "outer"
var slot := 0
var cd := 0.4
var offset := Vector2.ZERO
var move_from := Vector2.ZERO
var move_t := 0.0  # seconds left in a reposition (no attacks meanwhile)
var reposition_time := 1.0
var spear_dir := Vector2.RIGHT


func setup(g, merc_id: String, ring_name: String, slot_idx: int) -> void:
	game = g
	id = merc_id
	ring = ring_name
	slot = slot_idx
	reposition_time = float(g.DB.config["formation_edit"]["reposition_sec"])
	offset = g.slot_offset(ring, slot)
	z_index = 4


func stats() -> Dictionary:
	return game.DB.merc_stats(id, level)


func home_ring() -> String:
	return game.DB.mercs[id]["ring"]


func ring_match() -> bool:
	return home_ring() == ring


func dmg_mult() -> float:
	# Outer ring: melee damage +20% for classes that belong there.
	return 1.2 if (ring_match() and ring == "outer") else 1.0


func range_m() -> float:
	var r := float(stats()["range"])
	if ring_match() and ring == "inner":
		r *= 1.2  # inner ring: range +20%
	return r


func start_move() -> void:
	move_from = offset
	move_t = reposition_time


func _process(delta: float) -> void:
	var target: Vector2 = game.slot_offset(ring, slot)
	if move_t > 0.0:
		move_t = max(0.0, move_t - delta)
		offset = target.lerp(move_from, move_t / reposition_time)
	else:
		offset = target
	position = game.commander.position + offset
	queue_redraw()
	if move_t > 0.0:
		return
	cd -= delta
	if cd <= 0.0:
		cd = float(stats()["cooldown"]) if _attack() else 0.1


func _attack() -> bool:
	match id:
		"spearman":
			return _spear()
		"shieldbearer":
			return _shield()
		"archer":
			return _archer()
		"mage":
			return _mage()
	return false


func _spear() -> bool:
	var dir: Vector2 = offset.normalized() if offset.length() > 1.0 else game.commander.facing
	var s := stats()
	var length: float = float(s["range"]) * game.M
	var half_w: float = float(s["area"]) * 0.5 * game.M
	if _line_targets(dir, length, half_w).is_empty():
		return false
	spear_dir = dir
	_thrust(dir, length, half_w)
	if int(s["count"]) >= 2:
		_second_thrust(dir, length, half_w)
	return true


func _second_thrust(dir: Vector2, length: float, half_w: float) -> void:
	await get_tree().create_timer(0.15, false).timeout
	if is_instance_valid(self):
		_thrust(dir, length, half_w)


func _line_targets(dir: Vector2, length: float, half_w: float) -> Array:
	var out := []
	for e in game.enemies:
		var rel: Vector2 = e.position - position
		var along := rel.dot(dir)
		if along < -e.radius * game.M or along > length + e.radius * game.M:
			continue
		if abs(rel.cross(dir)) < half_w + e.radius * game.M:
			out.append(e)
	return out


func _thrust(dir: Vector2, length: float, half_w: float) -> void:
	var s := stats()
	var dmg: float = float(s["damage"]) * dmg_mult()
	for e in _line_targets(dir, length, half_w):
		game.damage_enemy(e, dmg, dir, float(s["knockback"]))
	game.spawn_fx("line", position, COLORS[id], 0.15, 0.0, dir * length, half_w * 2.0 + 2.0)


func _shield() -> bool:
	var s := stats()
	var r: float = float(s["area"]) * game.M
	var hits := []
	for e in game.enemies:
		if position.distance_to(e.position) < r + e.radius * game.M:
			hits.append(e)
	if hits.is_empty():
		return false
	var stun := 0.5 if level >= 5 else 0.0
	for e in hits:
		game.damage_enemy(e, float(s["damage"]) * dmg_mult(), e.position - position, float(s["knockback"]), stun)
	game.spawn_fx("ring", position, COLORS[id], 0.25, r, Vector2.ZERO, 5.0)
	return true


func _archer() -> bool:
	var s := stats()
	var rng: float = range_m() * game.M
	var best = null
	var best_d := INF
	for e in game.enemies:
		var d := position.distance_to(e.position)
		if d < rng and d < best_d:
			best_d = d
			best = e
	if best == null:
		return false
	var base: Vector2 = (best.position - position).normalized()
	var n := int(s["count"])
	for i in n:
		var ang := deg_to_rad(8.0) * (i - (n - 1) / 2.0)
		game.spawn_arrow(position, base.rotated(ang), float(s["damage"]) * dmg_mult(), int(s["pierce"]), rng)
	return true


func _mage() -> bool:
	var s := stats()
	var rng: float = range_m() * game.M
	var area: float = float(s["area"]) * game.M
	var cands := []
	for e in game.enemies:
		if position.distance_to(e.position) < rng:
			cands.append(e)
	if cands.is_empty():
		return false
	cands.shuffle()
	var best_pos: Vector2 = cands[0].position
	var best_n := -1
	for c in cands.slice(0, 25):
		var n := 0
		for e in game.enemies:
			if c.position.distance_to(e.position) < area:
				n += 1
		if n > best_n:
			best_n = n
			best_pos = c.position
	_explode_later(best_pos, area, float(s["damage"]) * dmg_mult())
	return true


func _explode_later(pos: Vector2, area: float, dmg: float) -> void:
	game.spawn_fx("warn", pos, COLORS[id], 0.25, area)
	await get_tree().create_timer(0.25, false).timeout
	if not is_instance_valid(self):
		return
	for e in game.enemies.duplicate():
		if not e.dead and pos.distance_to(e.position) < area + e.radius * game.M:
			game.damage_enemy(e, dmg, e.position - pos, 0.2)
	game.spawn_fx("circle", pos, Color(COLORS[id], 0.5), 0.3, area)
	if level >= 5:
		var pool = game.spawn_fx("circle", pos, Color(1.0, 0.4, 0.1, 0.25), 2.0, area)
		pool.dps = 5.0


func _draw() -> void:
	var r: float = 0.35 * game.M
	var col: Color = COLORS[id]
	if move_t > 0.0:
		col = Color(col, 0.5)
	draw_circle(Vector2.ZERO, r + 2.0, Color.BLACK)
	draw_circle(Vector2.ZERO, r, col)
	draw_string(game.FONT, Vector2(-8, 6), LABELS[id], HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color.BLACK)
	if ring_match():
		draw_circle(Vector2(r * 0.7, -r * 0.7), 4.0, Color(1, 0.9, 0.2))  # ring bonus active

extends Node2D
## The commander: the only unit the player moves, and the only one enemies can hurt.

var game
var hp := 100.0
var max_hp := 100.0
var speed_m := 4.0
var pickup_m := 2.0
var invuln := 0.0
var invuln_time := 0.5
var radius_m := 0.35
var facing := Vector2.RIGHT
var auto_move := false  # used by the autotest
var _auto_t := 0.0


func setup(g) -> void:
	game = g
	var c: Dictionary = g.DB.config["commander"]
	max_hp = float(c["max_hp"])
	hp = max_hp
	speed_m = float(c["move_speed"])
	pickup_m = float(c["pickup_radius"])
	invuln_time = float(c["invuln_after_hit"])
	z_index = 5


func _process(delta: float) -> void:
	var dir := Vector2.ZERO
	if auto_move:
		# Autotest pilot: drift in a slow circle, steer away from nearby enemies.
		_auto_t += delta
		dir = Vector2.from_angle(_auto_t * 0.35) * 0.6
		for e in game.enemies:
			var rel: Vector2 = position - e.position
			var d := rel.length()
			if d < 4.0 * game.M and d > 0.01:
				dir += rel / d * (4.0 * game.M - d) / (4.0 * game.M) * 1.5
		for p in game.enemy_shots:
			if not is_instance_valid(p):
				continue
			var rel2: Vector2 = position - p.position
			if rel2.length() < 3.0 * game.M and p.vel.dot(rel2) > 0.0:
				dir += p.vel.normalized().orthogonal() * signf(p.vel.normalized().orthogonal().dot(rel2) + 0.001) * 1.5
		var best_d: float = 8.0 * game.M
		var best = null
		for o in game.orbs:
			var od: float = position.distance_to(o.position)
			if od < best_d:
				best_d = od
				best = o
		if best != null:
			dir += (best.position - position).normalized() * 0.8
	else:
		if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
			dir.y -= 1
		if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
			dir.y += 1
		if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
			dir.x -= 1
		if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
			dir.x += 1
		var joy := Vector2(Input.get_joy_axis(0, JOY_AXIS_LEFT_X), Input.get_joy_axis(0, JOY_AXIS_LEFT_Y))
		if joy.length() > 0.25:
			dir = joy
	if dir != Vector2.ZERO:
		dir = dir.limit_length(1.0)
		facing = dir.normalized()
		position += dir * speed_m * game.M * delta
	invuln = max(0.0, invuln - delta)
	queue_redraw()


var damage_log := {}


func hurt(amount: float, source := "?") -> void:
	if invuln > 0.0 or hp <= 0.0:
		return
	damage_log[source] = damage_log.get(source, 0.0) + amount
	hp -= amount
	invuln = invuln_time
	if hp <= 0.0:
		hp = 0.0
		game.on_commander_dead()


func _draw() -> void:
	var r: float = radius_m * game.M
	var col := Color(1.0, 0.82, 0.3)
	if invuln > 0.0 and int(invuln * 20.0) % 2 == 0:
		col = Color(1, 1, 1, 0.5)
	draw_circle(Vector2.ZERO, r + 3.0, Color.BLACK)
	draw_circle(Vector2.ZERO, r, col)
	draw_line(Vector2.ZERO, facing * r, Color(0.2, 0.1, 0.0), 3.0)

extends Node2D
## A single enemy. Stats come from data/enemies.json (round 1 scaling).

var game
var kind := ""
var name_ko := ""
var hp := 10.0
var max_hp := 10.0
var speed := 2.0  # m/s
var contact := 5.0
var radius := 0.3  # m
var xp := 1
var kb_resist := 0.0
var color := Color(0.85, 0.25, 0.25)
var knock := Vector2.ZERO  # px/s, decays
var stun := 0.0
var flash := 0.0
var dmg_taken_mult := 1.0
var is_elite := false
var is_boss := false
var ranged := false
var fire_cd := 3.0
var summon_cd := 8.0
var enraged := false
var dead := false


func _process(delta: float) -> void:
	var c = game.commander
	var to: Vector2 = c.position - position
	var dist := to.length()
	var dir: Vector2 = to / maxf(dist, 0.001)
	flash = max(0.0, flash - delta)
	if stun > 0.0:
		stun -= delta
	else:
		var mv := dir
		if ranged:
			var keep: float = 5.0 * game.M
			if dist < keep * 0.85:
				mv = -dir
			elif dist < keep * 1.1:
				mv = Vector2.ZERO
			fire_cd -= delta
			if fire_cd <= 0.0 and dist < 9.0 * game.M:
				fire_cd = 3.0
				game.spawn_enemy_shot(position, dir, 6.0)
		position += mv * speed * game.M * delta
	if knock.length_squared() > 1.0:
		position += knock * delta
		knock *= exp(-8.0 * delta)
	if is_boss:
		_boss_logic(delta)
	if dist < (radius + c.radius_m) * game.M:
		c.hurt(contact, "접촉:" + name_ko)
	queue_redraw()


func _boss_logic(delta: float) -> void:
	summon_cd -= delta
	if summon_cd <= 0.0:
		summon_cd = 8.0
		for i in 12:
			var a := TAU * i / 12.0
			game.spawn_enemy("swarmer", position + Vector2.from_angle(a) * 1.6 * game.M)
	if not enraged and hp < max_hp * 0.5:
		enraged = true
		speed *= 1.3
		game.show_message("보스 분노! 이동 속도 증가")


func _draw() -> void:
	var r: float = radius * game.M
	var col := color
	if flash > 0.0:
		col = Color.WHITE
	elif stun > 0.0:
		col = col.lerp(Color(0.6, 0.6, 1.0), 0.6)
	draw_circle(Vector2.ZERO, r, col)
	if is_elite or is_boss:
		draw_arc(Vector2.ZERO, r + 3.0, 0, TAU, 32, Color(1, 0.9, 0.2), 3.0)
		var w := r * 2.0
		draw_rect(Rect2(-w / 2, -r - 12, w, 6), Color(0, 0, 0, 0.7))
		draw_rect(Rect2(-w / 2, -r - 12, w * hp / max_hp, 6), Color(0.9, 0.2, 0.2))
	if ranged:
		draw_circle(Vector2.ZERO, r * 0.4, Color(0.3, 0.1, 0.0))

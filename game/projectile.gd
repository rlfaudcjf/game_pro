extends Node2D
## Arrows (friendly) and enemy shots.

var game
var vel := Vector2.ZERO  # px/s
var dmg := 8.0
var pierce := 0
var friendly := true
var life := 1.5
var radius := 0.15  # m
var hit := {}


func _process(delta: float) -> void:
	position += vel * delta
	life -= delta
	if life <= 0.0:
		queue_free()
		return
	if friendly:
		for e in game.enemies:
			if e.dead or hit.has(e):
				continue
			if position.distance_to(e.position) < (e.radius + radius) * game.M:
				hit[e] = true
				game.damage_enemy(e, dmg, vel, 0.15)
				pierce -= 1
				if pierce < 0:
					queue_free()
					return
	else:
		var c = game.commander
		if position.distance_to(c.position) < (c.radius_m + radius) * game.M:
			c.hurt(dmg, "투사체")
			queue_free()
			return
	queue_redraw()


func _draw() -> void:
	if friendly:
		var d := vel.normalized() * 10.0
		draw_line(-d, d, Color(0.9, 1.0, 0.7), 3.0)
	else:
		# Enemy shots get a red outline so danger stands out (docs/02 section 7).
		draw_circle(Vector2.ZERO, radius * game.M + 2.0, Color(1, 0.1, 0.1))
		draw_circle(Vector2.ZERO, radius * game.M, Color(1, 0.85, 0.6))

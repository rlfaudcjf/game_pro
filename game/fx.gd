extends Node2D
## Short-lived visual effects; a "pool" effect also damages enemies over time.

var game
var kind := "circle"  # circle, ring, line, warn
var color := Color.WHITE
var life := 0.2
var max_life := 0.2
var radius := 20.0  # px
var to := Vector2.ZERO  # line end, relative
var width := 4.0
var dps := 0.0
var tick := 0.0


func _process(delta: float) -> void:
	life -= delta
	if life <= 0.0:
		queue_free()
		return
	if dps > 0.0:
		tick -= delta
		if tick <= 0.0:
			tick = 0.5
			for e in game.enemies.duplicate():
				if not e.dead and position.distance_to(e.position) < radius + e.radius * game.M:
					game.damage_enemy(e, dps * 0.5)
	queue_redraw()


func _draw() -> void:
	var a: float = clamp(life / max_life, 0.0, 1.0)
	var c := Color(color.r, color.g, color.b, color.a * a)
	match kind:
		"circle":
			draw_circle(Vector2.ZERO, radius, c)
		"ring":
			draw_arc(Vector2.ZERO, radius, 0, TAU, 40, c, width)
		"line":
			draw_line(Vector2.ZERO, to, c, width)
		"warn":
			draw_arc(Vector2.ZERO, radius, 0, TAU, 40, Color(1, 0.6, 0.2, 0.9), 2.0)

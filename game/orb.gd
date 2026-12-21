extends Node2D
## Experience orb. Flies to the commander once inside the pickup radius.

var game
var value := 1
var attracted := false
var spd := 0.0


func _process(delta: float) -> void:
	var c = game.commander
	var to: Vector2 = c.position - position
	var d := to.length()
	if not attracted and d < c.pickup_m * game.M:
		attracted = true
	if attracted:
		spd = min(spd + 30.0 * game.M * delta, 16.0 * game.M)
		position += to / max(d, 0.001) * min(spd * delta, d)
		if d < 0.4 * game.M:
			if value < 0:  # meat: heals the commander
				c.hp = min(c.max_hp, c.hp + 30.0)
				game.show_message("고기: HP 30 회복")
			else:
				game.add_xp(value)
			game.orbs.erase(self)
			queue_free()


func _draw() -> void:
	var r := 4.0
	var col := Color(0.4, 0.8, 1.0)
	if value < 0:
		draw_circle(Vector2.ZERO, 9.0, Color(0.55, 0.25, 0.1))
		draw_circle(Vector2(-2, -2), 5.0, Color(0.9, 0.45, 0.35))
		return
	if value >= 25:
		r = 8.0
		col = Color(1.0, 0.5, 0.9)
	elif value >= 5:
		r = 6.0
		col = Color(0.4, 1.0, 0.5)
	draw_circle(Vector2.ZERO, r, col)

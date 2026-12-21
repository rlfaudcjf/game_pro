extends Control
## Formation board: shows both rings and lets the player click slots
## (place a new hire, or swap mercs while editing).

var game
var big := false


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP


func _process(_delta: float) -> void:
	queue_redraw()


func _layout() -> Dictionary:
	return game.pending if game.editing else game.layout


func slot_r() -> float:
	return min(size.x, size.y) * 0.055


func _radius(ring: String) -> float:
	var s: float = min(size.x, size.y) * 0.5 - slot_r() - 6.0
	return s * (0.5 if ring == "inner" else 1.0)


func _slot_pos(ring: String, idx: int, n: int) -> Vector2:
	var deg: float = -90.0 + 360.0 * idx / maxi(1, n)
	if ring == "outer":
		deg += game.outer_rot  # turn with the real outer ring so the board matches the field
	var ang := deg_to_rad(deg)
	return size * 0.5 + Vector2.from_angle(ang) * _radius(ring)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var lay := _layout()
		for rn in ["inner", "outer"]:
			var n: int = lay[rn].size()
			for i in n:
				if event.position.distance_to(_slot_pos(rn, i, n)) < slot_r() + 4.0:
					game.on_board_click(rn, i)
					accept_event()
					return
	elif event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		if game.editing:
			game.close_edit(false)


func _draw() -> void:
	var c := size * 0.5
	draw_rect(Rect2(Vector2.ZERO, size), Color(0, 0, 0, 0.55))
	draw_rect(Rect2(Vector2.ZERO, size), Color(1, 1, 1, 0.25), false, 2.0)
	draw_arc(c, _radius("inner"), 0, TAU, 48, Color(0.6, 1.0, 0.6, 0.35), 2.0)
	draw_arc(c, _radius("outer"), 0, TAU, 64, Color(0.6, 0.8, 1.0, 0.35), 2.0)
	draw_circle(c, slot_r() * 0.35, Color(1.0, 0.82, 0.3))
	var lay := _layout()
	# Joint links between neighbours that form a joint skill.
	for rn in ["inner", "outer"]:
		var n: int = lay[rn].size()
		for i in n:
			if n < 2 or (n == 2 and i == 1):
				continue
			var j := (i + 1) % n
			var a = lay[rn][i]
			var b = lay[rn][j]
			if a != null and b != null and _is_joint(a.id, b.id):
				draw_line(_slot_pos(rn, i, n), _slot_pos(rn, j, n), Color(1.0, 0.85, 0.3, 0.9), 4.0)
	for rn in ["inner", "outer"]:
		var n: int = lay[rn].size()
		for i in n:
			var p := _slot_pos(rn, i, n)
			var m = lay[rn][i]
			var sel = game.selected
			if sel != null and sel[0] == rn and sel[1] == i:
				draw_circle(p, slot_r() + 5.0, Color(1, 1, 0.2))
			if m == null:
				var col := Color(1, 1, 1, 0.5)
				if game.state == "place":
					col = Color(0.4, 1.0, 0.4, 0.9)
				draw_arc(p, slot_r(), 0, TAU, 24, col, 2.0)
			else:
				draw_circle(p, slot_r(), m.COLORS[m.id])
				var r := slot_r()
				var fs := int(r * 0.8)
				draw_string(game.FONT, p + Vector2(-r * 0.4, r * 0.15), m.LABELS[m.id], HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color.BLACK)
				if big:
					draw_string(game.FONT, p + Vector2(-r * 0.55, r * 0.8), "Lv%d" % m.level, HORIZONTAL_ALIGNMENT_LEFT, -1, int(r * 0.5), Color.BLACK)
				if game.DB.mercs[m.id]["ring"] == rn:
					draw_circle(p + Vector2(slot_r() * 0.75, -slot_r() * 0.75), slot_r() * 0.22, Color(1, 0.9, 0.2))


func _is_joint(a: String, b: String) -> bool:
	for js in game.DB.joints:
		var pair: Array = js["pair"]
		if (pair[0] == a and pair[1] == b) or (pair[0] == b and pair[1] == a):
			return true
	return false

extends Node2D
## Prototype game manager: one round (about 4 minutes) of the mercenary survivors design.
## Design: docs/01_core_system.md, docs/02_combat_rules.md. Numbers: data/*.json.

const DB = preload("res://game/db.gd")
const FONT = preload("res://game/fonts/NotoSansKR-Bold.ttf")
const CommanderScript = preload("res://game/commander.gd")
const EnemyScript = preload("res://game/enemy.gd")
const MercScript = preload("res://game/merc.gd")
const ProjectileScript = preload("res://game/projectile.gd")
const OrbScript = preload("res://game/orb.gd")
const FxScript = preload("res://game/fx.gd")
const HudScript = preload("res://game/hud.gd")

const M := 48.0  # pixels per meter
const POOL := ["spearman", "shieldbearer", "archer", "mage"]  # prototype mercenaries
const ROUND_LEN := 240.0
const MAX_ENEMIES := 300
const SPAWN_DIST := 14.0  # m

var commander
var hud
var world: Node2D
var enemies: Array = []
var mercs: Array = []
var orbs: Array = []
var enemy_shots: Array = []

# Formation: slot arrays hold a merc node or null.
var layout := {"inner": [], "outer": []}
var outer_rot := 0.0  # degrees
var outer_rot_speed := 30.0
var ring_radius := {"inner": 1.5, "outer": 3.0}
var ring_max := {"inner": 3, "outer": 5}

# Formation editing (docs/02 section 4)
var editing := false
var pending := {}
var selected = null  # [ring, idx]
var edit_cd := 0.0
var edit_cd_max := 20.0
var edit_time_scale := 0.25
var presets := [null, null]
var active_preset := -1

# Progress
var t := 0.0
var level := 1
var xp := 0
var kills := 0
var gold := 0
var pending_levelups := 0
var state := "play"  # play, levelup, place, win, lose
var cards: Array = []
var hire_id := ""
var spawn_acc := 0.0
var events_done := {}
var boss = null
var joint_timers := {}
var joint_walls: Array = []  # {a, b, t, tick}

# Dev options (command line: -- --autotest=SECONDS --shot=PATH)
var autotest := -1.0
var shot_path := ""
var _auto_edit_done := false
var _last_log := -1


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	DB.load_all()
	randomize()
	var rings: Dictionary = DB.config["rings"]
	for rn in ["inner", "outer"]:
		ring_radius[rn] = float(rings[rn]["radius"])
		ring_max[rn] = int(rings[rn]["slots_max"])
		layout[rn] = []
		for i in int(rings[rn]["slots_start"]):
			layout[rn].append(null)
	outer_rot_speed = float(rings["outer"]["rotation_deg_per_sec"])
	var fe: Dictionary = DB.config["formation_edit"]
	edit_cd_max = float(fe["cooldown_sec"])
	edit_time_scale = float(fe["time_scale"])

	world = Node2D.new()
	world.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(world)
	commander = CommanderScript.new()
	commander.setup(self)
	world.add_child(commander)
	var cam := Camera2D.new()
	commander.add_child(cam)
	cam.make_current()

	# Starting squad: spear + shield side by side (joint skill), archer inside.
	add_merc("spearman", "outer", 0)
	add_merc("shieldbearer", "outer", 1)
	add_merc("archer", "inner", 0)

	hud = HudScript.new()
	hud.game = self
	add_child(hud)

	for a in OS.get_cmdline_user_args():
		if a.begins_with("--autotest="):
			autotest = float(a.split("=")[1])
			commander.auto_move = true
		elif a.begins_with("--shot="):
			shot_path = a.split("=")[1]
	show_message("WASD 이동 · Tab 진형 편집 · Q 프리셋 전환")


# ---------------------------------------------------------------- formation

func slot_offset(ring: String, idx: int) -> Vector2:
	var n: int = max(1, layout[ring].size())
	var ang := -90.0 + 360.0 * idx / n
	if ring == "outer":
		ang += outer_rot
	return Vector2.from_angle(deg_to_rad(ang)) * ring_radius[ring] * M


func add_merc(id: String, ring: String, idx: int):
	var m = MercScript.new()
	m.setup(self, id, ring, idx)
	m.position = commander.position + m.offset
	world.add_child(m)
	mercs.append(m)
	layout[ring][idx] = m
	return m


func free_slots(ring: String) -> Array:
	var out := []
	for i in layout[ring].size():
		if layout[ring][i] == null:
			out.append(i)
	return out


func has_free_slot() -> bool:
	return not free_slots("inner").is_empty() or not free_slots("outer").is_empty()


func copy_layout(src: Dictionary) -> Dictionary:
	return {"inner": src["inner"].duplicate(), "outer": src["outer"].duplicate()}


## Applies a target layout. Mercs missing from it keep their slot if free, else take any free slot.
func apply_layout(target: Dictionary) -> bool:
	var new_layout := {"inner": [], "outer": []}
	var placed := {}
	for rn in ["inner", "outer"]:
		for i in layout[rn].size():
			var m = target[rn][i] if i < target[rn].size() else null
			if m != null and is_instance_valid(m) and mercs.has(m) and not placed.has(m):
				new_layout[rn].append(m)
				placed[m] = true
			else:
				new_layout[rn].append(null)
	for m in mercs:
		if placed.has(m):
			continue
		var spot = null
		if new_layout[m.ring][m.slot] == null:
			spot = [m.ring, m.slot]
		else:
			for rn in ["inner", "outer"]:
				var idx: int = new_layout[rn].find(null)
				if idx >= 0:
					spot = [rn, idx]
					break
		if spot != null:
			new_layout[spot[0]][spot[1]] = m
			placed[m] = true
	var changed := false
	for rn in ["inner", "outer"]:
		for i in new_layout[rn].size():
			var m = new_layout[rn][i]
			if m != null and (m.ring != rn or m.slot != i):
				m.ring = rn
				m.slot = i
				m.start_move()
				changed = true
	layout = new_layout
	return changed


func open_edit() -> void:
	if state != "play" or editing or edit_cd > 0.0:
		return
	editing = true
	pending = copy_layout(layout)
	selected = null
	Engine.time_scale = edit_time_scale


func close_edit(apply: bool) -> void:
	if not editing:
		return
	editing = false
	selected = null
	Engine.time_scale = 1.0
	if apply and apply_layout(pending):
		edit_cd = edit_cd_max
		active_preset = -1


func save_preset(i: int) -> void:
	presets[i] = copy_layout(pending if editing else layout)
	show_message("프리셋 %d 저장" % (i + 1))


func switch_preset() -> void:
	if state != "play" or editing or edit_cd > 0.0:
		return
	var target := 0 if active_preset != 0 else 1
	if presets[target] == null:
		target = 1 - target
	if presets[target] == null:
		show_message("저장된 프리셋이 없습니다 (편집 중 1·2 키로 저장)")
		return
	if apply_layout(presets[target]):
		edit_cd = edit_cd_max
	active_preset = target
	show_message("프리셋 %d로 전환" % (target + 1))


## Called by the formation board when a slot is clicked.
func on_board_click(ring: String, idx: int) -> void:
	if state == "place":
		if layout[ring][idx] == null:
			_place_hire(ring, idx)
		return
	if not editing:
		return
	if selected == null:
		if pending[ring][idx] != null:
			selected = [ring, idx]
		return
	var a = pending[selected[0]][selected[1]]
	pending[selected[0]][selected[1]] = pending[ring][idx]
	pending[ring][idx] = a
	selected = null


# ---------------------------------------------------------------- spawning

func spawn_enemy(kind: String, pos = null, elite := false):
	if enemies.size() >= MAX_ENEMIES and not elite:
		return null
	var d: Dictionary = DB.enemies[kind]
	var e = EnemyScript.new()
	e.game = self
	e.kind = kind
	e.name_ko = d["name_ko"]
	e.max_hp = float(d["hp"])
	e.speed = float(d["speed"])
	e.contact = float(d["contact_damage"])
	e.xp = int(d["xp"])
	e.kb_resist = float(d["knockback_resist_pct"]) / 100.0
	e.ranged = d["type"] == "ranged"
	match d["type"]:
		"tank":
			e.radius = 0.5
			e.color = Color(0.6, 0.15, 0.15)
		"ranged":
			e.radius = 0.3
			e.color = Color(0.95, 0.55, 0.2)
		_:
			e.radius = 0.3
			e.color = Color(0.85, 0.3, 0.3)
	if elite:
		e.is_elite = true
		e.max_hp *= 12.0
		e.radius *= 1.8
		e.kb_resist = 0.8
		e.dmg_taken_mult = 0.7  # "armored" trait
		e.speed *= 0.8
	e.hp = e.max_hp
	e.fire_cd = randf_range(1.0, 3.0)
	e.position = pos if pos != null else _spawn_point()
	e.z_index = 3
	world.add_child(e)
	enemies.append(e)
	return e


func spawn_boss() -> void:
	var b: Dictionary = DB.bosses["boss_r1"]
	var e = spawn_enemy("swarmer", _spawn_point(), true)
	e.is_elite = false
	e.is_boss = true
	e.name_ko = b["name_ko"]
	e.max_hp = float(b["hp"])
	e.hp = e.max_hp
	e.speed = float(b["speed"])
	e.contact = float(b["contact_damage"])
	e.radius = 1.2
	e.kb_resist = 0.95
	e.dmg_taken_mult = 1.0
	e.color = Color(0.55, 0.2, 0.75)
	e.xp = 0
	boss = e


func _spawn_point() -> Vector2:
	var ang := randf() * TAU
	if randf() < 0.5:  # more spawns ahead of the commander (docs/02 5.3)
		ang = commander.facing.angle() + randf_range(-1.0, 1.0)
	return commander.position + Vector2.from_angle(ang) * randf_range(SPAWN_DIST, SPAWN_DIST + 2.0) * M


func spawn_arrow(pos: Vector2, dir: Vector2, dmg: float, pierce: int, rng_px: float) -> void:
	var p = ProjectileScript.new()
	p.game = self
	p.position = pos
	p.vel = dir * 12.0 * M
	p.dmg = dmg
	p.pierce = pierce
	p.life = rng_px / (12.0 * M) + 0.1
	p.z_index = 6
	world.add_child(p)


func spawn_enemy_shot(pos: Vector2, dir: Vector2, dmg: float) -> void:
	var p = ProjectileScript.new()
	p.game = self
	p.friendly = false
	p.position = pos
	p.vel = dir * 6.0 * M
	p.dmg = dmg
	p.life = 2.5
	p.z_index = 6
	world.add_child(p)
	enemy_shots.append(p)
	p.tree_exiting.connect(func(): enemy_shots.erase(p))


func spawn_fx(kind: String, pos: Vector2, color: Color, life: float, radius := 20.0, to := Vector2.ZERO, width := 4.0):
	var f = FxScript.new()
	f.game = self
	f.kind = kind
	f.position = pos
	f.color = color
	f.life = life
	f.max_life = life
	f.radius = radius
	f.to = to
	f.width = width
	f.z_index = 7
	world.add_child(f)
	return f


func spawn_orb(pos: Vector2, value: int) -> void:
	var o = OrbScript.new()
	o.game = self
	o.value = value
	o.position = pos + Vector2(randf_range(-6, 6), randf_range(-6, 6))
	o.z_index = 1
	world.add_child(o)
	orbs.append(o)


# ---------------------------------------------------------------- combat

func damage_enemy(e, amount: float, kb_dir := Vector2.ZERO, kb_dist := 0.0, stun := 0.0) -> void:
	if e == null or e.dead:
		return
	e.hp -= amount * e.dmg_taken_mult
	e.flash = 0.06
	if kb_dist > 0.0 and kb_dir != Vector2.ZERO:
		e.knock += kb_dir.normalized() * kb_dist * (1.0 - e.kb_resist) * 8.0 * M
	if stun > 0.0:
		e.stun = max(e.stun, stun)
	if e.hp <= 0.0:
		_kill(e)


func _kill(e) -> void:
	e.dead = true
	enemies.erase(e)
	kills += 1
	if e.is_boss:
		e.queue_free()
		boss = null
		_end("win")
		return
	if e.is_elite:
		spawn_orb(e.position, 25)
		spawn_orb(e.position, 25)
		gold += 12
		spawn_orb(e.position, -1)
		_chest()
	else:
		spawn_orb(e.position, e.xp)
		if randf() < 0.05:
			gold += 1
		if randf() < 0.01:  # stand-in for the map's meat boxes (docs/02 6.3)
			spawn_orb(e.position, -1)
	e.queue_free()


func _chest() -> void:
	var cand := mercs.filter(func(m): return m.level < 5)
	if cand.is_empty():
		return
	var m = cand.pick_random()
	m.level += 1
	show_message("보물 상자: %s Lv%d" % [DB.merc_name(m.id), m.level])


func on_commander_dead() -> void:
	_end("lose")


func _end(result: String) -> void:
	if editing:
		close_edit(false)
	state = result
	Engine.time_scale = 1.0
	get_tree().paused = true


func _body_block() -> void:
	# Outer-ring mercs push enemies away (docs/02 2.2).
	var base_kb := float(DB.config["rings"]["outer"]["contact_knockback"])
	for m in mercs:
		if m.ring != "outer":
			continue
		var kb := 1.5 if m.id == "shieldbearer" else base_kb
		for e in enemies:
			var rel: Vector2 = e.position - m.position
			var minimum: float = (0.35 + e.radius) * M
			var d := rel.length()
			if d < minimum and d > 0.01:
				var n := rel / d
				e.position = m.position + n * minimum
				if e.knock.length() < 2.0 * M:
					e.knock += n * kb * (1.0 - e.kb_resist) * 8.0 * M


func _separate() -> void:
	var cell := M
	var grid := {}
	for e in enemies:
		var k := Vector2i(floori(e.position.x / cell), floori(e.position.y / cell))
		if not grid.has(k):
			grid[k] = []
		grid[k].append(e)
	for e in enemies:
		var k := Vector2i(floori(e.position.x / cell), floori(e.position.y / cell))
		for dx in [-1, 0, 1]:
			for dy in [-1, 0, 1]:
				var k2 := k + Vector2i(dx, dy)
				if not grid.has(k2):
					continue
				for o in grid[k2]:
					if o == e:
						continue
					var rel: Vector2 = e.position - o.position
					var minimum: float = (e.radius + o.radius) * M * 0.9
					var d := rel.length()
					if d < minimum and d > 0.01:
						e.position += rel / d * (minimum - d) * 0.25


func _joints(delta: float) -> void:
	# Joint skills: matching pair on neighbouring slots of the same ring, every 10 s.
	var interval := float(DB.config["joint_skill_interval_sec"])
	var active := {}
	for rn in ["inner", "outer"]:
		var arr: Array = layout[rn]
		var n := arr.size()
		if n < 2:
			continue
		for i in n:
			var j := (i + 1) % n
			if n == 2 and i == 1:
				continue
			var a = arr[i]
			var b = arr[j]
			if a == null or b == null or a.move_t > 0.0 or b.move_t > 0.0:
				continue
			for js in DB.joints:
				var pair: Array = js["pair"]
				if (pair[0] == a.id and pair[1] == b.id) or (pair[0] == b.id and pair[1] == a.id):
					var key := "%s:%d:%s" % [rn, i, js["id"]]
					active[key] = true
					joint_timers[key] = joint_timers.get(key, interval * 0.5) - delta
					if joint_timers[key] <= 0.0:
						joint_timers[key] = interval
						_fire_joint(js, a, b)
	for k in joint_timers.keys():
		if not active.has(k):
			joint_timers.erase(k)
	for w in joint_walls.duplicate():
		w["t"] -= delta
		w["tick"] -= delta
		if w["t"] <= 0.0 or not is_instance_valid(w["a"]) or not is_instance_valid(w["b"]):
			joint_walls.erase(w)
			continue
		if w["tick"] <= 0.0:
			w["tick"] = 0.25
			var p1: Vector2 = w["a"].position
			var p2: Vector2 = w["b"].position
			for e in enemies.duplicate():
				var q := Geometry2D.get_closest_point_to_segment(e.position, p1, p2)
				if q.distance_to(e.position) < (0.4 + e.radius) * M:
					damage_enemy(e, 6.0, e.position - q, 0.3)


func _fire_joint(js: Dictionary, a, b) -> void:
	show_message("합동 기술: " + js["name_ko"])
	match js["id"]:
		"joint_heavy":  # spear + shield: wall between them for 3 s
			joint_walls.append({"a": a, "b": b, "t": 3.0, "tick": 0.0})
		"joint_arcane":  # archer + mage: rain of fire arrows
			for i in 10:
				var pos: Vector2 = commander.position + Vector2.from_angle(randf() * TAU) * randf_range(2.0, 7.0) * M
				_delayed_blast(pos, 0.1 * i)


func _delayed_blast(pos: Vector2, delay: float) -> void:
	await get_tree().create_timer(delay, false).timeout
	spawn_fx("circle", pos, Color(1.0, 0.5, 0.2, 0.6), 0.3, 1.0 * M)
	for e in enemies.duplicate():
		if pos.distance_to(e.position) < (1.0 + e.radius) * M:
			damage_enemy(e, 15.0, e.position - pos, 0.3)


# ---------------------------------------------------------------- growth

func xp_needed() -> int:
	return 5 + (level - 1) * 6


func add_xp(v: int) -> void:
	xp += v
	while xp >= xp_needed():
		xp -= xp_needed()
		level += 1
		pending_levelups += 1


func _try_levelup() -> void:
	if state != "play" or pending_levelups <= 0:
		return
	pending_levelups -= 1
	cards = _make_cards()
	state = "levelup"
	get_tree().paused = true


func _make_cards() -> Array:
	var c := []
	if has_free_slot():
		for id in POOL:
			c.append({"type": "hire", "id": id, "w": 3.0})
	for m in mercs:
		if m.level < 5:
			c.append({"type": "up", "merc": m, "w": 4.0})
	for rn in ["inner", "outer"]:
		if layout[rn].size() < ring_max[rn]:
			c.append({"type": "expand", "ring": rn, "w": 2.0})
	c.append({"type": "cmd", "stat": "hp", "w": 1.0})
	c.append({"type": "cmd", "stat": "speed", "w": 1.0})
	c.append({"type": "cmd", "stat": "pickup", "w": 1.0})
	var out := []
	var hires := 0
	while out.size() < 3 and not c.is_empty():
		var total := 0.0
		for x in c:
			total += x["w"]
		var r := randf() * total
		var pick = c[0]
		for x in c:
			r -= x["w"]
			if r <= 0.0:
				pick = x
				break
		c.erase(pick)
		if pick["type"] == "hire":
			if hires >= 2:
				continue
			hires += 1
		pick["text"] = _card_text(pick)
		out.append(pick)
	return out


func _card_text(c: Dictionary) -> String:
	match c["type"]:
		"hire":
			var d: Dictionary = DB.mercs[c["id"]]
			var rn := "안쪽" if d["ring"] == "inner" else "바깥쪽"
			return "[고용] %s\n%s\n(어울리는 원: %s)" % [d["name_ko"], d["attack"], rn]
		"up":
			var m = c["merc"]
			var nxt: Dictionary = DB.merc_stats(m.id, m.level + 1)
			return "[강화] %s Lv%d → Lv%d\n%s" % [DB.merc_name(m.id), m.level, m.level + 1, nxt["note"]]
		"expand":
			var rn2: String = c["ring"]
			var name := "안쪽 원" if rn2 == "inner" else "바깥쪽 원"
			return "[진형 확장] %s 칸 +1\n(%d칸 → %d칸)" % [name, layout[rn2].size(), layout[rn2].size() + 1]
		"cmd":
			match c["stat"]:
				"hp":
					return "[단장] 최대 HP +20\nHP 20 회복"
				"speed":
					return "[단장] 이동 속도 +10%"
				"pickup":
					return "[단장] 구슬 흡수 범위 +0.5 m"
	return "?"


func choose_card(i: int) -> void:
	if state != "levelup" or i >= cards.size():
		return
	var c: Dictionary = cards[i]
	match c["type"]:
		"hire":
			hire_id = c["id"]
			state = "place"
			return
		"up":
			c["merc"].level += 1
		"expand":
			var rn: String = c["ring"]
			layout[rn].append(null)
			for m in mercs:
				if m.ring == rn:
					m.start_move()
			if editing:
				pending[rn].append(null)
		"cmd":
			match c["stat"]:
				"hp":
					commander.max_hp += 20.0
					commander.hp = min(commander.max_hp, commander.hp + 20.0)
				"speed":
					commander.speed_m *= 1.1
				"pickup":
					commander.pickup_m += 0.5
	_resume()


func _place_hire(ring: String, idx: int) -> void:
	add_merc(hire_id, ring, idx)
	if editing:
		pending[ring][idx] = layout[ring][idx]
	hire_id = ""
	_resume()


func place_hire_auto() -> void:
	if state != "place":
		return
	var home: String = DB.mercs[hire_id]["ring"]
	for rn in [home, "outer" if home == "inner" else "inner"]:
		var free := free_slots(rn)
		if not free.is_empty():
			_place_hire(rn, free[0])
			return


func _resume() -> void:
	cards = []
	state = "play"
	get_tree().paused = false


# ---------------------------------------------------------------- loop

func _process(delta: float) -> void:
	if autotest >= 0.0:
		_autotest_step()
	queue_redraw()
	if get_tree().paused:
		return
	t += delta
	outer_rot = fmod(outer_rot + outer_rot_speed * delta, 360.0)
	if not editing:
		edit_cd = max(0.0, edit_cd - delta)
	_spawning(delta)
	_body_block()
	_separate()
	_joints(delta)
	_try_levelup()


func _spawning(delta: float) -> void:
	var tt: float = min(t, ROUND_LEN)
	var rate := 0.8 + tt / 40.0  # enemies per second: 0.8 at start, 6.8 at 4:00
	if boss != null:
		rate *= 0.3
	spawn_acc += rate * delta
	while spawn_acc >= 1.0:
		spawn_acc -= 1.0
		var kind := "swarmer"
		if t >= 90.0:
			var r := randf()
			# Brutes and slingers belong to round 2 in data/enemies.json; the one-round
			# prototype borrows a smaller share of them from 1:30 on.
			if r < 0.08:
				kind = "brute"
			elif r < 0.18:
				kind = "slinger"
		spawn_enemy(kind)
	if t >= 90.0 and not events_done.has("siege"):
		events_done["siege"] = true
		show_message("포위 웨이브! 사방에서 몰려온다")
		for i in 36:
			spawn_enemy("swarmer", commander.position + Vector2.from_angle(TAU * i / 36.0) * 7.5 * M)
	if t >= 180.0 and not events_done.has("elite"):
		events_done["elite"] = true
		show_message("정예 등장: 중갑 거한")
		spawn_enemy("brute", null, true)
	if t >= ROUND_LEN and not events_done.has("boss"):
		events_done["boss"] = true
		show_message("보스 등장: " + DB.bosses["boss_r1"]["name_ko"])
		spawn_boss()


func show_message(text: String) -> void:
	if hud != null:
		hud.message(text)
	if autotest >= 0.0:
		print("[%6.1fs] %s" % [t, text])


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	var k: int = event.physical_keycode
	match state:
		"levelup":
			if k in [KEY_1, KEY_2, KEY_3]:
				choose_card(k - KEY_1)
		"place":
			if k == KEY_SPACE:
				place_hire_auto()
		"win", "lose":
			if k == KEY_R:
				restart()
		"play":
			if k == KEY_TAB:
				if editing:
					close_edit(true)
				else:
					open_edit()
			elif k == KEY_ESCAPE and editing:
				close_edit(false)
			elif editing and k in [KEY_1, KEY_2]:
				save_preset(k - KEY_1)
			elif k == KEY_Q:
				switch_preset()


func restart() -> void:
	Engine.time_scale = 1.0
	get_tree().paused = false
	get_tree().reload_current_scene()


func _draw() -> void:
	# Ground grid (so movement is visible) and the two ring guides.
	var c: Vector2 = commander.position
	var step := M * 2.0
	var half := Vector2(1400, 900)
	var x0 := floorf((c.x - half.x) / step) * step
	var y0 := floorf((c.y - half.y) / step) * step
	var gcol := Color(1, 1, 1, 0.05)
	var x := x0
	while x < c.x + half.x:
		draw_line(Vector2(x, c.y - half.y), Vector2(x, c.y + half.y), gcol)
		x += step
	var y := y0
	while y < c.y + half.y:
		draw_line(Vector2(c.x - half.x, y), Vector2(c.x + half.x, y), gcol)
		y += step
	if hud == null or hud.show_rings:
		draw_arc(c, ring_radius["inner"] * M, 0, TAU, 48, Color(0.6, 1.0, 0.6, 0.18), 1.5)
		draw_arc(c, ring_radius["outer"] * M, 0, TAU, 64, Color(0.6, 0.8, 1.0, 0.18), 1.5)
		var ar: float = ring_radius["outer"] * M
		draw_circle(c + Vector2(ar, 0).rotated(deg_to_rad(outer_rot - 90.0)), 3.0, Color(0.6, 0.8, 1.0, 0.4))
	for w in joint_walls:
		if is_instance_valid(w["a"]) and is_instance_valid(w["b"]):
			draw_line(w["a"].position, w["b"].position, Color(1.0, 0.85, 0.3, 0.8), 8.0)


# ---------------------------------------------------------------- autotest

func _autotest_step() -> void:
	if state == "levelup":
		var order := {"hire": 0, "up": 1, "expand": 2, "cmd": 3}
		var best := 0
		for i in cards.size():
			if order[cards[i]["type"]] < order[cards[best]["type"]]:
				best = i
		choose_card(best)
	elif state == "place":
		place_hire_auto()
	elif state in ["win", "lose"]:
		_autotest_finish()
		return
	if not _auto_edit_done and t > 20.0 and state == "play":
		_auto_edit_done = true
		open_edit()
		on_board_click("outer", 0)
		on_board_click("outer", 1)
		save_preset(0)
		close_edit(true)
		print("[%6.1fs] 진형 편집 테스트: 바깥쪽 0번 <-> 1번 교체, 쿨다운 %.0f초" % [t, edit_cd])
	if int(t / 10.0) != _last_log and state == "play":
		_last_log = int(t / 10.0)
		print("[%6.1fs] Lv%d 적 %d 구슬 %d 처치 %d HP %.0f (실제 %d ms)" % [t, level, enemies.size(), orbs.size(), kills, commander.hp, Time.get_ticks_msec()])
	if t >= autotest:
		_autotest_finish()


func _autotest_finish() -> void:
	autotest = -1.0
	var squad := []
	for m in mercs:
		squad.append("%s Lv%d (%s %d)" % [DB.merc_name(m.id), m.level, m.ring, m.slot])
	print("결과: state=%s t=%.1f level=%d kills=%d hp=%.0f/%.0f enemies=%d" % [state, t, level, kills, commander.hp, commander.max_hp, enemies.size()])
	print("용병: " + ", ".join(squad))
	print("받은 피해: " + str(commander.damage_log))
	if shot_path != "":
		if "--shot-edit" in OS.get_cmdline_user_args() and state == "play":
			edit_cd = 0.0
			open_edit()
			selected = ["outer", 0]
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(shot_path)
		print("스크린샷 저장: " + shot_path)
	get_tree().quit()

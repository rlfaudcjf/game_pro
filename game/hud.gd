extends CanvasLayer
## HUD built in code: XP bar, status, HP, formation board, level-up cards, result screen.

const BoardScript = preload("res://game/board.gd")

var game
var show_rings := true
var root: Control
var xp_fg: ColorRect
var top: Label
var hp_fg: ColorRect
var hp_label: Label
var status: Label
var msg: Label
var msg_t := 0.0
var board
var board_title: Label
var card_panel: PanelContainer
var card_title: Label
var card_buttons: Array = []
var result: Label


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	var xp_bg := _rect(Color(0, 0, 0, 0.6))
	xp_bg.position = Vector2(0, 0)
	xp_bg.size = Vector2(1280, 14)
	xp_fg = _rect(Color(0.4, 0.8, 1.0))
	xp_fg.position = Vector2(0, 0)
	xp_fg.size = Vector2(0, 14)

	top = _label(20)
	top.position = Vector2(16, 18)

	var hp_bg := _rect(Color(0, 0, 0, 0.6))
	hp_bg.position = Vector2(16, 650)
	hp_bg.size = Vector2(300, 20)
	hp_fg = _rect(Color(0.9, 0.25, 0.25))
	hp_fg.position = Vector2(16, 650)
	hp_fg.size = Vector2(300, 20)
	hp_label = _label(16)
	hp_label.position = Vector2(22, 649)

	status = _label(16)
	status.position = Vector2(16, 584)

	msg = _label(26)
	msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	msg.position = Vector2(240, 90)
	msg.size = Vector2(800, 40)

	board = BoardScript.new()
	board.game = game
	root.add_child(board)
	board_title = _label(16)
	board_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	card_panel = PanelContainer.new()
	card_panel.position = Vector2(190, 200)
	card_panel.size = Vector2(900, 260)
	root.add_child(card_panel)
	var vb := VBoxContainer.new()
	card_panel.add_child(vb)
	card_title = Label.new()
	card_title.add_theme_font_size_override("font_size", 24)
	card_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(card_title)
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 12)
	vb.add_child(hb)
	for i in 3:
		var b := Button.new()
		b.custom_minimum_size = Vector2(290, 180)
		b.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		b.add_theme_font_size_override("font_size", 17)
		b.pressed.connect(func(): game.choose_card(i))
		hb.add_child(b)
		card_buttons.append(b)

	result = _label(30)
	result.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result.position = Vector2(240, 260)
	result.size = Vector2(800, 200)


func _rect(c: Color) -> ColorRect:
	var r := ColorRect.new()
	r.color = c
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(r)
	return r


func _label(fs: int) -> Label:
	var l := Label.new()
	l.add_theme_font_size_override("font_size", fs)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 6)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(l)
	return l


func message(text: String) -> void:
	if msg == null:
		return
	msg.text = text
	msg_t = 2.5


func _process(delta: float) -> void:
	var g = game
	xp_fg.size.x = 1280.0 * g.xp / max(1, g.xp_needed())
	var tt: float = min(g.t, g.ROUND_LEN)
	var clock := "%02d:%02d" % [int(tt) / 60, int(tt) % 60]
	if g.boss != null:
		clock = "보스전"
	top.text = "Lv %d    라운드 1/1    %s    처치 %d    금화 %d" % [g.level, clock, g.kills, g.gold]
	hp_fg.size.x = 300.0 * g.commander.hp / g.commander.max_hp
	hp_label.text = "HP %d / %d" % [int(g.commander.hp), int(g.commander.max_hp)]
	var tab_txt := "준비됨" if g.edit_cd <= 0.0 else "%d초" % ceili(g.edit_cd)
	if g.editing:
		tab_txt = "편집 중 (게임 속도 25%)"
	var preset_txt := "프리셋 없음"
	if g.presets[0] != null or g.presets[1] != null:
		preset_txt = "프리셋 %s%s" % ["1 " if g.presets[0] != null else "", "2" if g.presets[1] != null else ""]
	status.text = "[Tab] 진형 편집: %s\n[Q] 프리셋 전환: %s" % [tab_txt, preset_txt]

	msg_t -= delta
	msg.visible = msg_t > 0.0

	# Board: small in the corner, big while editing or placing.
	board.big = g.editing or g.state == "place"
	if board.big:
		board.position = Vector2(760, 150)
		board.size = Vector2(420, 420)
		board_title.visible = true
		board_title.position = Vector2(760, 92)
		board_title.size = Vector2(420, 56)
		if g.state == "place":
			board_title.text = "%s 배치: 초록 빈 칸을 클릭 (Space: 추천 위치)" % g.DB.merc_name(g.hire_id)
		else:
			board_title.text = "용병 클릭 → 옮길 칸 클릭 · Tab 적용 · Esc 취소 · 1/2 프리셋 저장"
	else:
		board.position = Vector2(1030, 470)
		board.size = Vector2(235, 235)
		board_title.visible = false

	card_panel.visible = g.state == "levelup"
	if card_panel.visible:
		card_title.text = "레벨 업! 카드를 고르세요 (1 · 2 · 3)"
		for i in 3:
			var b: Button = card_buttons[i]
			b.visible = i < g.cards.size()
			if b.visible:
				b.text = "%d. %s" % [i + 1, g.cards[i]["text"]]

	result.visible = g.state in ["win", "lose"]
	if result.visible:
		var head := "승리! 1라운드 보스를 쓰러뜨렸다" if g.state == "win" else "패배... 단장이 쓰러졌다"
		result.text = "%s\n\n시간 %s · 레벨 %d · 처치 %d\n\nR: 다시 시작" % [head, clock, g.level, g.kills]

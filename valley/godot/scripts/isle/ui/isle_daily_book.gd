extends Control
## A read-only view of completed activities. The character profile remains editable separately.
const M = preload("res://scripts/isle/ui/isle_millennium_theme.gd")
const Key = preload("res://scripts/isle/ui/isle_millennium_button.gd")
const ICONS := {"water":"flower", "harvest":"leaf", "fish":"fish", "sell":"coin", "buy":"bag",
	"order":"package", "eat":"apple", "gift":"gift", "rest":"coffee", "sleep":"moon",
	"awake":"sun", "craft":"hammer", "cooking":"coffee", "manage":"shop", "store":"bag",
	"plant":"leaf", "read":"book", "sit":"chair", "stroll":"leaf", "view":"sun", "shop":"shop"}
var close := Key.new("close", "合上", "normal", Vector2(32, 30), true)
var prev := Key.new("chevron_left", "上一页", "normal", Vector2(36, 30), true)
var next := Key.new("chevron_right", "下一页", "normal", Vector2(36, 30), true)
var nap := Key.new("coffee", "休息", "mint", Vector2(94, 34), false, "休息")
var sleep := Key.new("moon", "睡觉", "normal", Vector2(94, 34), false, "睡觉")
var kernel: Node
var card: Rect2
var page := 0
var per_page := 6
var records: Array
var cached := {}
var last_serial := -1


func _init() -> void:
	hide()
	for button in [close, prev, next, nap, sleep]:
		add_child(button)


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	close.pressed.connect(hide)
	prev.pressed.connect(func(): _turn(-1))
	next.pressed.connect(func(): _turn(1))
	nap.pressed.connect(func(): _rest("rest" if kernel.villagers.life.mode == "awake" else "awake"))
	sleep.pressed.connect(func(): _rest("sleep"))
	resized.connect(_layout)


func open(k: Node) -> void:
	kernel = k
	page = 0
	show()
	_refresh()
	ValleyPocketUiTheme.play_sfx("open", self)


func _rest(mode: String) -> void:
	var res: Dictionary = kernel.hero_life.request_rest(kernel, mode)
	if res.ok:
		hide()
	else:
		kernel.ui_root.show_toast("现在不方便休息")


func _process(_delta: float) -> void:
	if visible and (cached != kernel.villagers.life.body() or last_serial != kernel.villagers.life.serial):
		_refresh()


func _refresh() -> void:
	last_serial = kernel.villagers.life.serial
	records = kernel.villagers.life.recent("clover")
	cached = kernel.villagers.life.body()
	_layout()


func _turn(step: int) -> void:
	page += step
	_layout()


func _layout() -> void:
	if not visible:
		return
	var sz := (size - Vector2(24, 24)).min(Vector2(524, 450))
	card = Rect2(((size - sz) * 0.5).round(), sz)
	per_page = maxi(1, int((sz.y - 154) / 32))
	page = clampi(page, 0, maxi(0, ceili(float(records.size()) / per_page) - 1))
	close.position = Vector2(card.end.x - 48, card.position.y + 12)
	prev.position = Vector2(card.position.x + 16, card.end.y - 46)
	next.position = prev.position + Vector2(106, 0)
	prev.disabled = page == 0
	next.disabled = (page + 1) * per_page >= records.size()
	sleep.visible = cached.mode == "awake"
	sleep.position = card.end - Vector2(110, 48)
	nap.position = sleep.position - Vector2(102 if sleep.visible else 0, 0)
	nap.display_label = {"awake":"休息", "rest":"起身", "sleep":"唤醒"}[cached.mode]
	nap.icon_name = "coffee" if sleep.visible else "sun"
	nap.tooltip_text = nap.display_label
	nap.queue_redraw()
	queue_redraw()


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_turn(1)
		elif event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_turn(-1)
		elif event.button_index == MOUSE_BUTTON_RIGHT or not card.has_point(event.position):
			hide()
		accept_event()


func _draw() -> void:
	if not visible:
		return
	draw_rect(Rect2(Vector2.ZERO, size), Color("#34283A66"))
	M.draw_chassis(self, card, false, M.COL_PANEL)
	var f := M.get_body_font()
	var origin := card.position + Vector2(18, 0)
	var w := card.size.x - 36
	M.draw_icon(self, origin + Vector2(0, 19), "book", 16)
	var title: String = kernel.onboarding.player_name + "的手帐"
	M.draw_text(self, f, origin + Vector2(26, 33), M.fit_text_px(title, w - 158, 16), HORIZONTAL_ALIGNMENT_LEFT, w - 158, 16, M.COL_INK_DEEP)
	var state: String = {"awake":"醒着", "rest":"休息中", "sleep":"睡梦中"}[cached.mode]
	M.draw_text(self, f, origin + Vector2(w - 129, 31), state, HORIZONTAL_ALIGNMENT_RIGHT, 76, 12, M.COL_ACCENT_TEXT)
	var half := floorf((w - 10) / 2)
	for i in 2:
		var pos := origin + Vector2(i * (half + 10), 52)
		var value := roundi(cached.fullness if i == 0 else cached.energy)
		M.draw_icon(self, pos + Vector2(0, 2), "apple" if i == 0 else "moon", 14)
		M.draw_text(self, f, pos + Vector2(21, 14), "饱腹" if i == 0 else "精力", HORIZONTAL_ALIGNMENT_LEFT, 40, 12)
		M._draw_round_box(self, Rect2(pos + Vector2(56, 5), Vector2(half - 96, 9)), Color("#E0D9C6"), Color("#E0D9C6"), 0, 4)
		var fill := roundf((half - 96) * value / 100.0)
		if fill > 0:
			var color := Color("#E48050") if i == 0 else Color("#5CA78B")
			M._draw_round_box(self, Rect2(pos + Vector2(56, 5), Vector2(fill, 9)), color, color, 0, mini(4, int(fill / 2)))
		M.draw_text(self, f, pos + Vector2(half - 35, 14), str(value), HORIZONTAL_ALIGNMENT_RIGHT, 32, 12)
	var paper := Rect2(origin + Vector2(0, 82), Vector2(w, card.size.y - 142))
	M._draw_round_box(self, paper, Color("#FFFCF1"), Color("#D7CEB6"), 1, 9)
	if records.is_empty():
		M.draw_text(self, f, Vector2(paper.position.x, paper.get_center().y), "今天还没有记录", HORIZONTAL_ALIGNMENT_CENTER, w, 12, M.COL_SCREEN_DIM)
	for i in mini(per_page, records.size() - page * per_page):
		var e: Dictionary = records[page * per_page + i]
		var p := paper.position + Vector2(14, 7 + i * 32)
		if i > 0:
			M.draw_hairline(self, p.x, p.y, w - 28.0, false, Color("#EBE3CE"))
		M.draw_text(self, f, p + Vector2(0, 21), e.stamp, HORIZONTAL_ALIGNMENT_LEFT, 122, 12, M.COL_SCREEN_DIM)
		M.draw_icon(self, p + Vector2(122, 9), ICONS.get(e.kind, "book"), 14)
		M.draw_text(self, f, p + Vector2(148, 21), M.fit_text_px(e.summary, w - 176, 12), HORIZONTAL_ALIGNMENT_LEFT, w - 176, 12, M.COL_INK_DEEP)
	var pages := maxi(1, ceili(float(records.size()) / per_page))
	M.draw_text(self, f, prev.position + Vector2(38, 20), "%d / %d" % [page + 1, pages], HORIZONTAL_ALIGNMENT_CENTER, 66, 12, M.COL_INK_DEEP)

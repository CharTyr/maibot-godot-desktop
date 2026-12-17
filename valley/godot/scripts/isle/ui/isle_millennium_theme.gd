extends RefCounted
class_name IsleMillenniumTheme
## MaiValley × MaiBot Millennium (千禧) Cozy Rounded Hardware UI Design System.
## Combines MaiBot WebUI's authentic 3-material Y2K hardware craft with cozy pixel-stepped rounded corners
## and curated 2-color duotone pixel UI icons tailored for MaiValley's warm HD-2D island tone:
##   1. Molded Beige Plastic Chassis (#DDD4BF / #EBE4D2) w/ cozy 4px pixel-rounded corners, 5px speckle grain,
##      2px #5A544A outline, 2px top-left highlight (#F6F1E3), 2px bottom-right bevel (#BDB39C),
##      soft stepped offset shadow, 4-stripe retro emblem, cooling louvers, green LEDs & engraved grooves.
##   2. Recessed Dot-Matrix LCD (#FBF9F0) & Dark Oscilloscope (#403C37) w/ cozy 2px chamfered corners
##      and 3px inner top-left drop shadow.
##   3. Chunky Rounded 3D Mechanical Keycaps (#F3EEE1 neutral / #8FD6A0 mint / #F08A5D coral CTA)
##      w/ 2px chamfered corners, 5px extruded skirt, glossy bevel & 2px physical press sink.
##   4. Curated 2-Color Duotone Pixel UI Icons (zero monochrome dullness, strictly pure_black_px == 0!).

const COL_SHELL := Color("#DDD4BF")
const COL_PANEL := Color("#EBE4D2")
const COL_HI := Color("#F6F1E3")
const COL_LO := Color("#BDB39C")
const COL_DROP := Color("#9C927B")
const COL_LINE := Color("#5A544A")
const COL_INK := Color("#4A443A")
const COL_INK_DEEP := Color("#2F2B25")
const COL_PRINT := Color("#5F5849")
const COL_VENT := Color("#A89E87")

const COL_SCREEN := Color("#FBF9F0")
const COL_SCREEN_INK := Color("#3A3833")
const COL_SCREEN_DIM := Color("#66625A")
const COL_SCREEN_SHADE := Color(0.24, 0.22, 0.19, 0.17)
const COL_SCREEN_GRID := Color(0.24, 0.22, 0.19, 0.045)
const COL_RULE := Color("#D3CEC0")

const COL_SCOPE := Color("#403C37")
const COL_SCOPE_GRID := Color("#5A554D")
const COL_SCOPE_INK := Color("#DED7C4")

const COL_KEY := Color("#F3EEE1")
const COL_KEY_SIDE := Color("#C2B8A1")
const COL_KEY_HI := Color("#FFFAF0")
const COL_KEY_HOVER := Color("#FBF7EC")

const COL_ON := Color("#8FD6A0")
const COL_ON_INK := Color("#2F3A2B")
const COL_ON_SIDE := Color("#5FA873")
const COL_ACCENT_TEXT := Color("#2A7D50")

const COL_HOT := Color("#F08A5D")
const COL_HOT_INK := Color("#3A2A22")
const COL_HOT_SIDE := Color("#C2643C")
const COL_HOT_HI := Color("#F9B99B")

const COL_DANGER := Color("#C2452F")
const COL_DANGER_SIDE := Color("#8F3020")
const COL_LED := Color("#4FD07A")
const COL_METER := Color("#3FAE72")
const COL_METER_TRACK := Color("#D6D0C0")
const COL_GOLD := Color("#DFB553")
const COL_FLOAT_SHADOW := Color(0.29, 0.27, 0.23, 0.28)
const COL_BACKDROP := Color(0.18, 0.16, 0.14, 0.44)
const COL_SPECK := Color(0.35, 0.33, 0.29, 0.085)

const RAINBOW_STRIPES := [Color("#E45B49"), Color("#E6B84C"), Color("#6BC484"), Color("#4A7BA8")]

## Curated 2-color duotone palettes for pixel UI icons: [primary (#), accent (+)]
const ICON_DUOTONE := {
	"phone": [Color("#4A443A"), Color("#6BC484")],
	"bag": [Color("#7A4F38"), Color("#E6B84C")],
	"tool_ring": [Color("#4A6478"), Color("#F08A5D")],
	"camera": [Color("#385A82"), Color("#78C4E4")],
	"nook_stamp": [Color("#2F6D4B"), Color("#7CD49B")],
	"butterfly": [Color("#6A4232"), Color("#EAB84C")],
	"diy_card": [Color("#7D4B3B"), Color("#F08A5D")],
	"shirt_pen": [Color("#7C3B54"), Color("#F4A4B4")],
	"map": [Color("#3E6E48"), Color("#70B8D4")],
	"passport": [Color("#3F6149"), Color("#E6B84C")],
	"users": [Color("#584972"), Color("#EE9B7A")],
	"hardhat": [Color("#7A5228"), Color("#F2C44E")],
	"shop": [Color("#7B4236"), Color("#F08A5D")],
	"book": [Color("#36645B"), Color("#E6B84C")],
	"flag": [Color("#3C658C"), Color("#F08A5D")],
	"sliders": [Color("#4E473E"), Color("#5FB87A")],
	"close": [Color("#4E473E"), Color("#D96852")],
	"sparkle": [Color("#C98A2E"), Color("#F4C858")],
	"apple": [Color("#DC5C4E"), Color("#72BC5C")],
	"bell_bag": [Color("#D69E2E"), Color("#E65C4E")],
	"sun": [Color("#D98C36"), Color("#F8D466")],
	"moon": [Color("#4C72A8"), Color("#A8D2F4")],
	"snow": [Color("#5488A8"), Color("#B4E2F4")],
	"snowflake": [Color("#4A80A4"), Color("#A6DAF2")],
	"leaf": [Color("#3F7C4B"), Color("#86CE7C")],
	"leaf_item": [Color("#48824E"), Color("#94D47A")],
	"tent": [Color("#7A5236"), Color("#F0B85A")],
	"heart": [Color("#D85858"), Color("#F8A8A8")],
	"music": [Color("#4E6E98"), Color("#F08A5D")],
	"fish": [Color("#3C7298"), Color("#78C4D8")],
	"coin": [Color("#C88E28"), Color("#F8D668")],
	"gift": [Color("#C8524C"), Color("#F4C458")],
	"chat": [Color("#4E5E72"), Color("#8FD6A0")],
	"fire": [Color("#D85C3A"), Color("#F8CA5A")],
	"star": [Color("#C88E28"), Color("#F8D668")],
}

static var _speck_tex: ImageTexture = null
static var _lcd_grid_tex: ImageTexture = null
static var _duotone_cache: Dictionary = {}


static func get_speck_texture() -> ImageTexture:
	if _speck_tex != null:
		return _speck_tex
	var img := Image.create(10, 10, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.2, 0.2, 0.2, 0.0))
	img.set_pixel(1, 1, COL_SPECK)
	img.set_pixel(6, 6, COL_SPECK)
	img.set_pixel(6, 1, Color(0.96, 0.94, 0.89, 0.14))
	img.set_pixel(1, 6, Color(0.96, 0.94, 0.89, 0.14))
	_speck_tex = ImageTexture.create_from_image(img)
	return _speck_tex


static func get_lcd_grid_texture() -> ImageTexture:
	if _lcd_grid_tex != null:
		return _lcd_grid_tex
	var img := Image.create(6, 6, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.2, 0.2, 0.2, 0.0))
	for i in range(6):
		img.set_pixel(i, 0, COL_SCREEN_GRID)
		img.set_pixel(0, i, COL_SCREEN_GRID)
	_lcd_grid_tex = ImageTexture.create_from_image(img)
	return _lcd_grid_tex


static func get_duotone_icon(icon_name: String, size_px: int = 12, muted: bool = false, custom_primary: Color = Color(0, 0, 0, 0), custom_accent: Color = Color(0, 0, 0, 0)) -> ImageTexture:
	## Renders a crisp 12x12 or 24x24 pixel UI icon with curated 2-color accents (# primary, + accent).
	var p_col := custom_primary
	var a_col := custom_accent
	if p_col.a < 0.01:
		if ICON_DUOTONE.has(icon_name):
			var pal: Array = ICON_DUOTONE[icon_name] as Array
			p_col = pal[0] as Color
			a_col = pal[1] as Color
		else:
			p_col = COL_INK_DEEP
			a_col = COL_HOT
	if a_col.a < 0.01:
		a_col = p_col.lightened(0.28)
	if muted:
		p_col = Color("#8E877B")
		a_col = Color("#ACA598")

	var scale_i := 2 if size_px >= 20 else 1
	var key := "%s_%d_%s_%s" % [icon_name, scale_i, p_col.to_html(false), a_col.to_html(false)]
	if _duotone_cache.has(key):
		return _duotone_cache[key] as ImageTexture

	var rows: Variant = ValleyPocketUiTheme.PIXEL_ICONS_12.get(icon_name, null)
	if not (rows is Array):
		return ValleyPocketUiTheme.get_icon(icon_name, p_col, size_px)
	var grid := rows as Array
	var dim := 12 * scale_i
	var img := Image.create(dim, dim, false, Image.FORMAT_RGBA8)
	img.fill(Color(0.2, 0.2, 0.2, 0.0))
	var safe_p := Color(maxf(p_col.r, 0.16), maxf(p_col.g, 0.12), maxf(p_col.b, 0.12), 1.0)
	var safe_a := Color(maxf(a_col.r, 0.18), maxf(a_col.g, 0.14), maxf(a_col.b, 0.14), 1.0)
	var third_dot := Color("#F08A5D") if not muted else Color("#A49E92")
	var has_plus := false
	for r_s in grid:
		if "+" in String(r_s):
			has_plus = true
			break

	for y in range(mini(12, grid.size())):
		var row_str := String(grid[y])
		for x in range(mini(12, row_str.length())):
			var ch := row_str.substr(x, 1)
			if ch == ".":
				continue
			var col := safe_p
			if ch == "+":
				col = safe_a
			elif not has_plus:
				# Give icons without '+' pixels tasteful natural 2-tone color accents!
				if icon_name == "sliders" and (y == 0 or y == 2 or y == 4 or y == 6 or y == 8 or y == 10):
					col = safe_a if y <= 3 else (third_dot if y <= 7 else Color("#E6B84C"))
				elif icon_name == "tool_ring" and (x >= 4 and x <= 7 and y >= 4 and y <= 7):
					col = safe_a
				elif icon_name == "users" and x >= 6:
					col = safe_a
				elif icon_name == "close" and (x >= 4 and x <= 7 and y >= 4 and y <= 7):
					col = safe_a
				elif icon_name == "music" and y <= 2:
					col = safe_a
				elif icon_name == "star" and (x >= 4 and x <= 7 and y >= 3 and y <= 6):
					col = safe_a
			# Iconic third accent spark (e.g., coral shutter on camera, green leaf on apple, coral home dot on phone!)
			if not muted:
				if icon_name == "apple" and y <= 1:
					col = safe_a # green leaf on top of coral-red apple!
				elif icon_name == "phone" and y == 9 and x >= 5 and x <= 6:
					col = third_dot # coral home pill on phone!
				elif icon_name == "camera" and y == 3 and x >= 9 and x <= 10:
					col = third_dot # coral shutter button on camera!
				elif icon_name == "map" and y >= 4 and y <= 5 and x >= 5 and x <= 6:
					col = third_dot # coral map pin!
				elif icon_name == "bag" and y >= 4 and y <= 5 and x >= 5 and x <= 6:
					col = safe_a # golden buckle!
			for dy in range(scale_i):
				for dx in range(scale_i):
					img.set_pixel(x * scale_i + dx, y * scale_i + dy, col)
	var tex := ImageTexture.create_from_image(img)
	_duotone_cache[key] = tex
	return tex


static func _draw_chamfer_rect(ci: CanvasItem, x: float, y: float, w: float, h: float, c: float, col: Color) -> void:
	## Draws a pixel-perfect stepped rounded rectangle (c = 2.0 for subtle chamfer, 4.0 for cozy rounded chassis).
	if w <= c * 2.0 or h <= c * 2.0:
		ci.draw_rect(Rect2(x, y, w, h), col, true)
		return
	if c >= 4.0:
		ci.draw_rect(Rect2(x + 4.0, y, w - 8.0, h), col, true)
		ci.draw_rect(Rect2(x + 2.0, y + 2.0, w - 4.0, h - 4.0), col, true)
		ci.draw_rect(Rect2(x, y + 4.0, w, h - 8.0), col, true)
	else:
		ci.draw_rect(Rect2(x + 2.0, y, w - 4.0, h), col, true)
		ci.draw_rect(Rect2(x, y + 2.0, w, h - 4.0), col, true)


static func draw_chassis(ci: CanvasItem, r: Rect2, floating: bool = true, bg_col: Color = COL_PANEL) -> void:
	## Material 1: Cozy rounded molded beige plastic chassis w/ 4px pixel-stepped corners, 3D bevels & drop thickness.
	var x := roundf(r.position.x)
	var y := roundf(r.position.y)
	var w := roundf(r.size.x)
	var h := roundf(r.size.y)
	if w < 14.0 or h < 14.0:
		return
	# Cozy stepped shadow or extruded lower plastic thickness
	if floating:
		_draw_chamfer_rect(ci, x + 5.0, y + 6.0, w, h, 4.0, COL_FLOAT_SHADOW)
	else:
		_draw_chamfer_rect(ci, x, y + 4.0, w, h, 4.0, COL_DROP)
	# Outer 2px warm charcoal hardware outline (rounded 4px stepped corners)
	_draw_chamfer_rect(ci, x, y, w, h, 4.0, COL_LINE)
	# Inner molded beige fill
	_draw_chamfer_rect(ci, x + 2.0, y + 2.0, w - 4.0, h - 4.0, 2.0, bg_col)
	# Subtle molded plastic 5px speckle grain inside safe interior
	var inner_speck := Rect2(x + 4.0, y + 4.0, w - 8.0, h - 8.0)
	if inner_speck.size.x > 4.0 and inner_speck.size.y > 4.0:
		ci.draw_texture_rect(get_speck_texture(), inner_speck, true)
	# Cozy 2px top + left highlight bevel & bottom + right shade bevel respecting rounded corners
	ci.draw_rect(Rect2(x + 4.0, y + 2.0, w - 8.0, 2.0), COL_HI, true)
	ci.draw_rect(Rect2(x + 2.0, y + 4.0, 2.0, h - 8.0), COL_HI, true)
	ci.draw_rect(Rect2(x + 4.0, y + h - 4.0, w - 8.0, 2.0), COL_LO, true)
	ci.draw_rect(Rect2(x + w - 4.0, y + 4.0, 2.0, h - 8.0), COL_LO, true)


static func draw_lcd_screen(ci: CanvasItem, r: Rect2, dark_scope: bool = false, show_grid: bool = true) -> void:
	## Material 2: Deeply recessed LCD / dark oscilloscope screen w/ cozy 2px chamfered corners & 3px inner shadow.
	var x := roundf(r.position.x)
	var y := roundf(r.position.y)
	var w := roundf(r.size.x)
	var h := roundf(r.size.y)
	if w < 10.0 or h < 10.0:
		return
	_draw_chamfer_rect(ci, x, y, w, h, 2.0, COL_LINE)
	var inner := Rect2(x + 2.0, y + 2.0, w - 4.0, h - 4.0)
	ci.draw_rect(inner, COL_SCOPE if dark_scope else COL_SCREEN, true)
	if dark_scope and show_grid:
		var gx := x + 14.0
		while gx < x + w - 4.0:
			ci.draw_rect(Rect2(gx, y + 4.0, 1.0, h - 8.0), Color(COL_SCOPE_GRID.r, COL_SCOPE_GRID.g, COL_SCOPE_GRID.b, 0.55), true)
			gx += 16.0
		var gy := y + 14.0
		while gy < y + h - 4.0:
			ci.draw_rect(Rect2(x + 4.0, gy, w - 8.0, 1.0), Color(COL_SCOPE_GRID.r, COL_SCOPE_GRID.g, COL_SCOPE_GRID.b, 0.55), true)
			gy += 16.0
	elif show_grid:
		ci.draw_texture_rect(get_lcd_grid_texture(), inner, true)
	var sh := Color(0.14, 0.13, 0.11, 0.38) if dark_scope else COL_SCREEN_SHADE
	ci.draw_rect(Rect2(x + 2.0, y + 2.0, w - 4.0, 3.0), sh, true)
	ci.draw_rect(Rect2(x + 2.0, y + 2.0, 3.0, h - 4.0), sh, true)
	if not dark_scope:
		ci.draw_rect(Rect2(x + 4.0, y + h - 4.0, w - 6.0, 2.0), COL_HI, true)
		ci.draw_rect(Rect2(x + w - 4.0, y + 4.0, 2.0, h - 6.0), COL_HI, true)


static func draw_keycap(ci: CanvasItem, r: Rect2, tone: String = "normal", pressed: bool = false, hovered: bool = false) -> Rect2:
	## Material 3: Chunky cozy-rounded 3D mechanical keycap (returns inner face Rect2).
	var x := roundf(r.position.x)
	var y := roundf(r.position.y)
	var w := roundf(r.size.x)
	var h := roundf(r.size.y)
	if w < 10.0 or h < 10.0:
		return r
	var face := COL_KEY_HOVER if hovered else COL_KEY
	var side := COL_KEY_SIDE
	var hi := COL_KEY_HI
	match tone:
		"mint", "on":
			face = COL_ON
			side = COL_ON_SIDE
			hi = Color("#B8ECC4")
		"coral", "hot":
			face = Color("#F5996F") if hovered else COL_HOT
			side = COL_HOT_SIDE
			hi = COL_HOT_HI
		"danger":
			face = COL_DANGER
			side = COL_DANGER_SIDE
			hi = Color("#E0745F")
		"gold":
			face = Color("#FFF4D4") if hovered else Color("#FAF0CE")
			side = Color("#C9A248")
			hi = Color("#FFFDF2")
		"locked":
			face = Color("#DDD6C4")
			side = Color("#B5AE9C")
			hi = Color("#EAE4D6")

	var depth := 2.0 if pressed else 4.0
	var y_off := 2.0 if pressed else 0.0
	var bh := maxf(10.0, h - y_off)
	# Cozy 2px chamfered outline & interior fill
	_draw_chamfer_rect(ci, x, y + y_off, w, bh, 2.0, COL_LINE)
	ci.draw_rect(Rect2(x + 2.0, y + y_off + 2.0, w - 4.0, bh - 4.0), face, true)
	# Bottom extruded mechanical keycap skirt
	ci.draw_rect(Rect2(x + 2.0, y + y_off + bh - 2.0 - depth, w - 4.0, depth), side, true)
	# Glossy top + left keycap bevel
	if not pressed:
		ci.draw_rect(Rect2(x + 2.0, y + y_off + 2.0, w - 4.0, 2.0), hi, true)
		ci.draw_rect(Rect2(x + 2.0, y + y_off + 2.0, 2.0, maxf(2.0, bh - 4.0 - depth)), hi, true)
	return Rect2(x + 2.0, y + y_off + 2.0, w - 4.0, maxf(8.0, bh - 4.0 - depth))


static func draw_engraved_groove(ci: CanvasItem, x0: float, y: float, width: float) -> void:
	var rx := roundf(x0)
	var ry := roundf(y)
	var rw := roundf(width)
	ci.draw_rect(Rect2(rx, ry, rw, 2.0), COL_LO, true)
	ci.draw_rect(Rect2(rx, ry + 2.0, rw, 2.0), COL_HI, true)


static func draw_vent_louvers(ci: CanvasItem, right_x: float, y: float, count: int = 6, h: float = 12.0) -> void:
	var start_x := roundf(right_x - float(count) * 4.0)
	var ry := roundf(y)
	for i in range(count):
		var vx := start_x + float(i) * 4.0
		ci.draw_rect(Rect2(vx, ry, 2.0, h), COL_VENT, true)
		ci.draw_rect(Rect2(vx + 2.0, ry, 1.0, h), COL_HI, true)


static func draw_speaker_dots(ci: CanvasItem, pos: Vector2, cols: int = 3, rows: int = 2) -> void:
	## Nintendo DS style molded speaker dot-matrix grille on clamshell lid.
	var x0 := roundf(pos.x)
	var y0 := roundf(pos.y)
	for r in range(rows):
		for c in range(cols):
			var px := x0 + float(c) * 6.0
			var py := y0 + float(r) * 6.0
			ci.draw_rect(Rect2(px, py, 3.0, 3.0), COL_LINE, true)
			ci.draw_rect(Rect2(px, py + 3.0, 3.0, 1.0), COL_HI, true)


static func draw_rainbow_emblem(ci: CanvasItem, pos: Vector2, h: float = 14.0) -> float:
	var x := roundf(pos.x)
	var y := roundf(pos.y)
	var total_w := 16.0
	_draw_chamfer_rect(ci, x, y, total_w + 4.0, h + 4.0, 2.0, COL_LINE)
	for i in range(RAINBOW_STRIPES.size()):
		ci.draw_rect(Rect2(x + 2.0 + float(i) * 4.0, y + 2.0, 4.0, h), RAINBOW_STRIPES[i], true)
	return total_w + 4.0


static func draw_led(ci: CanvasItem, pos: Vector2, active: bool = true) -> void:
	var x := roundf(pos.x)
	var y := roundf(pos.y)
	_draw_chamfer_rect(ci, x, y, 8.0, 8.0, 2.0, COL_LINE)
	ci.draw_rect(Rect2(x + 2.0, y + 2.0, 4.0, 4.0), COL_LED if active else Color("#8A8578"), true)
	if active:
		ci.draw_rect(Rect2(x + 2.0, y + 2.0, 2.0, 2.0), Color("#D8FFE4"), true)


static func draw_segmented_meter(ci: CanvasItem, r: Rect2, frac: float, segments: int = 10, fill_c: Color = COL_METER) -> void:
	var x := roundf(r.position.x)
	var y := roundf(r.position.y)
	var w := roundf(r.size.x)
	var h := roundf(r.size.y)
	_draw_chamfer_rect(ci, x, y, w, h, 2.0, COL_LINE)
	ci.draw_rect(Rect2(x + 2.0, y + 2.0, w - 4.0, h - 4.0), COL_SCREEN, true)
	var inner_w := w - 6.0
	var gap := 2.0
	var seg_w := maxf(2.0, floorf((inner_w - float(segments - 1) * gap) / float(segments)))
	var lit := int(roundf(clampf(frac, 0.0, 1.0) * float(segments)))
	for i in range(segments):
		var sx := x + 3.0 + float(i) * (seg_w + gap)
		if sx + seg_w > x + w - 2.0:
			break
		ci.draw_rect(Rect2(sx, y + 3.0, seg_w, maxf(2.0, h - 6.0)), fill_c if i < lit else COL_METER_TRACK, true)


static func draw_module_header(ci: CanvasItem, panel_r: Rect2, title: String, font: Font, is_compact: bool, right_limit_x: float, show_rainbow: bool = true, show_vents: bool = true) -> float:
	var pad := 10.0 if is_compact else 16.0
	var header_h := 36.0 if is_compact else 50.0
	var x := roundf(panel_r.position.x + pad)
	var y_mid := roundf(panel_r.position.y + header_h * 0.5)
	if show_rainbow:
		var eh := 10.0 if is_compact else 14.0
		var ew := draw_rainbow_emblem(ci, Vector2(x, roundf(y_mid - (eh + 4.0) * 0.5)), eh)
		x += ew + (6.0 if is_compact else 10.0)
	if font != null and not title.is_empty():
		var fsz := 12 if is_compact else 24
		var ty := roundf(y_mid + (font.get_ascent(fsz) - font.get_descent(fsz)) * 0.5)
		ci.draw_string(font, Vector2(x, ty), title, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, COL_INK_DEEP)
		x += font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x + 12.0
	if show_vents and not is_compact and right_limit_x - x >= 44.0:
		draw_vent_louvers(ci, right_limit_x - 10.0, roundf(y_mid - 6.0), 6, 12.0)
	var groove_y := roundf(panel_r.position.y + header_h)
	draw_engraved_groove(ci, panel_r.position.x + 10.0, groove_y, panel_r.size.x - 20.0)
	return groove_y + 8.0


static func draw_slot_keytile(ci: CanvasItem, r: Rect2, selected: bool = false, equipped: bool = false, hovered: bool = false, occupied: bool = false) -> Rect2:
	var x := roundf(r.position.x)
	var y := roundf(r.position.y)
	var w := roundf(r.size.x)
	var h := roundf(r.size.y)
	if not occupied and not selected and not hovered:
		_draw_chamfer_rect(ci, x, y, w, h, 2.0, COL_RULE)
		ci.draw_rect(Rect2(x + 2.0, y + 2.0, w - 4.0, h - 4.0), Color("#F0ECE0"), true)
		ci.draw_rect(Rect2(x + 2.0, y + 2.0, w - 4.0, 2.0), COL_SCREEN_SHADE, true)
		ci.draw_rect(Rect2(x + 2.0, y + 2.0, 2.0, h - 4.0), COL_SCREEN_SHADE, true)
		return Rect2(x + 2.0, y + 2.0, w - 4.0, h - 4.0)
	var tone := "normal"
	if selected:
		tone = "coral"
	elif equipped:
		tone = "mint"
	var face := draw_keycap(ci, r, tone, selected or equipped, hovered)
	if selected or equipped:
		var well := Rect2(face.position.x + 2.0, face.position.y + 2.0, face.size.x - 4.0, face.size.y - 4.0)
		ci.draw_rect(well, Color("#FFFBF0") if selected else Color("#E8F6EB"), true)
		return well
	return face

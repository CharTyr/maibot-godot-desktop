extends RefCounted
## Mai Valley v3 (r27 · P1+P2) · 声明式参数化原语 v2 引擎、新曲面几何原语、16px/m 像素可读性守卫与 32x32 即时软件光栅预览器
## 核心能力:
##   1. 安全无沙箱逃逸的参数表达式求值器 ($param, 算术/比较/三元运算, min/max/clamp/round/lerp/sin/cos/snap/randf/randi)
##   2. 声明式控制流节点: repeat_linear (SUMMERHOUSE 步长无损细分阵列), repeat_radial (环形阵列), group (局部坐标组), when (条件分支), seed_pick / switch / jitter
##   3. 四类全新 CW 绕序零退化 3D 像素原语:
##      - lathe       : 车削回转体 (支持 wall_t 自动掏空生成碗、茶杯、花瓶、灯罩、喷泉盆，或实心桌腿/钟罩)
##      - arch        : 建筑圆拱/扁拱门楣 (支持矩形隅石截面与圆管截面，可选拱顶中心楔石 keystone)
##      - curved_tube : 三点二次贝塞尔弯管扫掠 (弯木椅背扶手、茶壶提梁壶嘴、鹅颈台灯臂)
##      - wedge/gable : 斜劈楔形体与双坡屋脊棱柱 (书报斜架、斜坡、山墙挑檐)
##      - hollow_box  : 五面/四面开口凹腔壳体 (敞口木箱、壁龛书格、水槽、抽屉柜壳，自动无重叠收口与内腔暗阶加深)
##   4. 1.0m = 16.0px (1px = 0.0625m) 亚像素噪点审计守卫 (lint_blueprint) 与 <0.5ms 纯 CPU 32x32 等轴像素缩略图光栅器 (兼容 headless 与 Vulkan RPC 实时自检)

const PIXEL_M: float = 0.0625
const MAX_EXPANDED_PRIMS: int = 384
const MAX_REPEAT_COUNT: int = 32
const MAX_NESTING_DEPTH: int = 6

const INTERNAL_PARAM_KEYS: Array[String] = [
	"min_width_m", "max_width_m", "step_width_m",
	"min_height_m", "max_height_m", "step_height_m",
	"min_depth_m", "max_depth_m", "step_depth_m"
]


# ==============================================================================
# 1. 参数 Schema 推导与归一化 (同时赋能内置 19 原型与开放 v2 JSON 蓝图)
# ==============================================================================
static func resolve_effective_params(bp: Dictionary, override_params: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {}
	var schema_v: Variant = bp.get("param_schema", {})
	if schema_v is Dictionary:
		var schema_d: Dictionary = schema_v
		for k in schema_d.keys():
			var spec_v: Variant = schema_d[k]
			if spec_v is Dictionary and (spec_v as Dictionary).has("default"):
				out[String(k)] = (spec_v as Dictionary)["default"]
	var base_v: Variant = bp.get("params", {})
	if base_v is Dictionary:
		var base_d: Dictionary = base_v
		for k in base_d.keys():
			out[String(k)] = base_d[k]
	for k in override_params.keys():
		out[String(k)] = override_params[k]

	# 根据 schema 或 min/max 约束安全钳位
	var specs: Array[Dictionary] = extract_editable_param_specs(bp)
	for sp in specs:
		var pname: String = String(sp.get("name", ""))
		if not out.has(pname):
			continue
		var ptype: String = String(sp.get("type", "float"))
		if ptype == "float":
			var fv: float = _to_float(out[pname], float(sp.get("default", 1.0)))
			if sp.has("min") and sp.has("max"):
				fv = clampf(fv, float(sp["min"]), float(sp["max"]))
			out[pname] = fv
		elif ptype == "int":
			var iv: int = int(round(_to_float(out[pname], float(sp.get("default", 1)))))
			if sp.has("min") and sp.has("max"):
				iv = clampi(iv, int(sp["min"]), int(sp["max"]))
			out[pname] = iv
		elif ptype == "bool":
			out[pname] = _to_bool(out[pname])
		elif ptype == "enum":
			var opts: Array = sp.get("options", [])
			var sv: String = str(out[pname])
			if not opts.is_empty() and not opts.has(sv):
				out[pname] = String(opts[0])
			else:
				out[pname] = sv
	return out


static func extract_editable_param_specs(bp: Dictionary) -> Array[Dictionary]:
	var specs: Array[Dictionary] = []
	var seen: Dictionary = {}
	var base_p: Dictionary = bp.get("params", {}) if bp.get("params", null) is Dictionary else {}
	var schema_d: Dictionary = bp.get("param_schema", {}) if bp.get("param_schema", null) is Dictionary else {}

	# 1) 优先读取显式声明的 param_schema
	var s_keys: Array = schema_d.keys()
	for k_v in s_keys:
		var k: String = String(k_v)
		var raw_s: Variant = schema_d[k_v]
		if not (raw_s is Dictionary):
			continue
		var sd: Dictionary = (raw_s as Dictionary).duplicate(true)
		sd["name"] = k
		if not sd.has("default") and base_p.has(k):
			sd["default"] = base_p[k]
		if not sd.has("label"):
			sd["label"] = _friendly_param_label(k)
		specs.append(sd)
		seen[k] = true

	# 2) 自动从 params 推导内置与 legacy 蓝图的可调参数 (零迁移成本支持全部既有资产!)
	var known_enums: Dictionary = {
		"goods_mode": ["florist", "bakery", "pottery", "mixed"],
		"partition_mode": ["solid", "shaker_wall", "arch_doorway", "glass_lattice", "half_counter"],
		"stack_mode": ["triple_stack", "twin_cover", "xbox_boost"],
		"site_letter": ["A", "B"],
		"wall_mode": ["solid", "b_window_breach", "arcade_arch"],
		"sub_style": ["classic", "modern", "rustic"],
		"tea_style": ["celadon", "terracotta", "porcelain"],
		"herb_mode": ["herbs", "potions", "scrolls"]
	}

	if base_p.has("width_m") and not seen.has("width_m"):
		specs.append({
			"name": "width_m",
			"label": "宽",
			"type": "float",
			"default": float(base_p.get("width_m", 2.0)),
			"min": float(base_p.get("min_width_m", 0.6)),
			"max": float(base_p.get("max_width_m", 5.2)),
			"step": float(base_p.get("step_width_m", 0.45))
		})
		seen["width_m"] = true

	var p_keys: Array = base_p.keys()
	p_keys.sort()
	for kv in p_keys:
		var k: String = String(kv)
		if seen.has(k) or k in INTERNAL_PARAM_KEYS or k.ends_with("_ramp"):
			continue
		var val: Variant = base_p[kv]
		if val is bool:
			specs.append({
				"name": k,
				"label": _friendly_param_label(k),
				"type": "bool",
				"default": bool(val)
			})
			seen[k] = true
		elif val is String and known_enums.has(k):
			specs.append({
				"name": k,
				"label": _friendly_param_label(k),
				"type": "enum",
				"default": String(val),
				"options": (known_enums[k] as Array).duplicate()
			})
			seen[k] = true
		elif k in ["tiers", "floors", "cols", "rows", "panes_per_row"]:
			specs.append({
				"name": k,
				"label": _friendly_param_label(k),
				"type": "int",
				"default": int(val),
				"min": 1 if k != "tiers" else 2,
				"max": 5,
				"step": 1
			})
			seen[k] = true
		elif k == "height_m":
			var hv: float = float(val)
			specs.append({
				"name": "height_m",
				"label": "高",
				"type": "float",
				"default": hv,
				"min": float(base_p.get("min_height_m", maxf(0.45, snappedf(hv * 0.65, 0.05)))),
				"max": float(base_p.get("max_height_m", snappedf(hv * 1.45, 0.05))),
				"step": float(base_p.get("step_height_m", 0.25))
			})
			seen[k] = true
		elif k == "depth_m":
			var dv: float = float(val)
			specs.append({
				"name": "depth_m",
				"label": "深",
				"type": "float",
				"default": dv,
				"min": float(base_p.get("min_depth_m", maxf(0.24, snappedf(dv * 0.65, 0.05)))),
				"max": float(base_p.get("max_depth_m", snappedf(dv * 1.55, 0.05))),
				"step": float(base_p.get("step_depth_m", 0.15))
			})
			seen[k] = true
		elif k == "door_angle_deg":
			specs.append({
				"name": "door_angle_deg",
				"label": "开角",
				"type": "float",
				"default": float(val),
				"min": 0.0,
				"max": 80.0,
				"step": 20.0
			})
			seen[k] = true
	return specs


static func cycle_param_value(spec: Dictionary, cur_val: Variant, dir_sign: int = 1) -> Variant:
	var ptype: String = String(spec.get("type", "float"))
	if ptype == "bool":
		return not _to_bool(cur_val if cur_val != null else spec.get("default", false))
	elif ptype == "enum":
		var opts: Array = spec.get("options", [])
		if opts.is_empty():
			return cur_val
		var sv: String = str(cur_val if cur_val != null else spec.get("default", opts[0]))
		var idx: int = opts.find(sv)
		var nxt_i: int = posmod((idx if idx >= 0 else 0) + dir_sign, opts.size())
		return String(opts[nxt_i])
	elif ptype == "int":
		var lo_i: int = int(spec.get("min", 1))
		var hi_i: int = int(spec.get("max", 5))
		var st_i: int = maxi(1, int(spec.get("step", 1)))
		var cur_i: int = int(round(_to_float(cur_val, float(spec.get("default", lo_i)))))
		var nxt_iv: int = cur_i + dir_sign * st_i
		if nxt_iv > hi_i:
			nxt_iv = lo_i
		elif nxt_iv < lo_i:
			nxt_iv = hi_i
		return nxt_iv
	else:
		var lo_f: float = float(spec.get("min", 0.5))
		var hi_f: float = float(spec.get("max", 4.0))
		var st_f: float = maxf(0.05, float(spec.get("step", 0.25)))
		var cur_f: float = _to_float(cur_val, float(spec.get("default", lo_f)))
		var nxt_fv: float = snappedf(cur_f + float(dir_sign) * st_f, 0.01)
		if nxt_fv > hi_f + 0.005:
			nxt_fv = lo_f
		elif nxt_fv < lo_f - 0.005:
			nxt_fv = hi_f
		return snappedf(clampf(nxt_fv, lo_f, hi_f), 0.01)


static func format_param_badge(spec: Dictionary, val: Variant) -> String:
	var lbl: String = String(spec.get("label", _friendly_param_label(String(spec.get("name", "参数")))))
	var ptype: String = String(spec.get("type", "float"))
	if ptype == "bool":
		return "%s:%s" % [lbl, "开" if _to_bool(val) else "关"]
	elif ptype == "enum":
		var zh_map: Dictionary = {
			"florist": "花艺", "bakery": "烘焙", "pottery": "陶艺", "mixed": "杂货",
			"celadon": "青瓷", "terracotta": "红陶", "porcelain": "白瓷",
			"herbs": "草药", "potions": "药瓶", "scrolls": "卷轴",
			"solid": "实墙", "shaker_wall": "护墙", "arch_doorway": "拱门", "glass_lattice": "花窗", "half_counter": "吧台",
			"triple_stack": "三箱", "twin_cover": "双箱", "xbox_boost": "垫箱",
			"b_window_breach": "破窗", "arcade_arch": "拱洞",
			"classic": "古典", "modern": "现代", "rustic": "田园"
		}
		var sv: String = str(val)
		return "%s:%s▸" % [lbl, String(zh_map.get(sv, sv))]
	elif ptype == "int":
		return "%s:%d▸" % [lbl, int(round(_to_float(val, 1.0)))]
	else:
		return "%s:%sm▸" % [lbl, String.num(_to_float(val, 1.0), 2)]


static func _friendly_param_label(k: String) -> String:
	var m: Dictionary = {
		"width_m": "宽", "height_m": "高", "depth_m": "深",
		"tiers": "层数", "goods_mode": "货品", "partition_mode": "隔断",
		"has_awning": "顶篷", "has_trellis": "花格", "has_curtains": "窗帘",
		"has_sill_pot": "窗花", "has_cushion": "坐垫", "has_backrest": "靠背", "has_teapot": "茶壶",
		"has_keystone": "拱心石", "has_lantern": "挂灯", "auto_tableware": "餐具",
		"tea_style": "茶器", "herb_mode": "陈列", "door_angle_deg": "门角",
		"stack_mode": "箱组", "site_letter": "点位", "wall_mode": "墙式", "sub_style": "款式"
	}
	return String(m.get(k, k.replace("has_", "").replace("_m", "")))


# ==============================================================================
# 2. 纯函数式安全表达式求值器 (杜绝任意代码注入)
# ==============================================================================
class ExprParser extends RefCounted:
	var tokens: Array = []
	var pos: int = 0
	var scope: Dictionary
	var rng: RandomNumberGenerator

	static func _f(v: Variant, def_v: float = 0.0) -> float:
		if v is float or v is int:
			var fv: float = float(v)
			return def_v if (is_nan(fv) or is_inf(fv)) else fv
		if v is bool:
			return 1.0 if bool(v) else 0.0
		if v is String:
			var sv: String = (v as String).strip_edges()
			if sv.is_valid_float():
				return float(sv)
		return def_v

	static func _b(v: Variant) -> bool:
		if v is bool:
			return bool(v)
		if v is int or v is float:
			return absf(float(v)) > 1e-6
		if v is String:
			var sv: String = (v as String).strip_edges().to_lower()
			return not (sv.is_empty() or sv == "false" or sv == "0" or sv == "off")
		return v != null

	func _init(p_tokens: Array, p_scope: Dictionary, p_rng: RandomNumberGenerator) -> void:
		tokens = p_tokens
		scope = p_scope
		rng = p_rng

	func peek() -> Dictionary:
		if pos < tokens.size():
			return tokens[pos]
		return {"t": "eof", "v": ""}

	func consume() -> Dictionary:
		var tk: Dictionary = peek()
		pos += 1
		return tk

	func parse_expr() -> Variant:
		var cond: Variant = parse_or()
		if String(peek()["v"]) == "?":
			consume()
			var tv: Variant = parse_expr()
			if String(peek()["v"]) == ":":
				consume()
			var fv: Variant = parse_expr()
			return tv if ExprParser._b(cond) else fv
		return cond

	func parse_or() -> Variant:
		var left: Variant = parse_and()
		while String(peek()["v"]) in ["or", "||"]:
			consume()
			var right: Variant = parse_and()
			left = ExprParser._b(left) or ExprParser._b(right)
		return left

	func parse_and() -> Variant:
		var left: Variant = parse_cmp()
		while String(peek()["v"]) in ["and", "&&"]:
			consume()
			var right: Variant = parse_cmp()
			left = ExprParser._b(left) and ExprParser._b(right)
		return left

	func parse_cmp() -> Variant:
		var left: Variant = parse_add()
		var op: String = String(peek()["v"])
		if op in ["==", "!=", "<", "<=", ">", ">="]:
			consume()
			var right: Variant = parse_add()
			if (left is String or right is String) and op in ["==", "!="]:
				var eq_s: bool = (str(left) == str(right))
				return eq_s if op == "==" else (not eq_s)
			var lf: float = ExprParser._f(left, 0.0)
			var rf: float = ExprParser._f(right, 0.0)
			match op:
				"==": return absf(lf - rf) <= 1e-5
				"!=": return absf(lf - rf) > 1e-5
				"<": return lf < rf
				"<=": return lf <= rf + 1e-6
				">": return lf > rf
				">=": return lf >= rf - 1e-6
		return left

	func parse_add() -> Variant:
		var left: Variant = parse_mul()
		while String(peek()["v"]) in ["+", "-"]:
			var op: String = String(consume()["v"])
			var right: Variant = parse_mul()
			if op == "+":
				left = ExprParser._f(left, 0.0) + ExprParser._f(right, 0.0)
			else:
				left = ExprParser._f(left, 0.0) - ExprParser._f(right, 0.0)
		return left

	func parse_mul() -> Variant:
		var left: Variant = parse_unary()
		while String(peek()["v"]) in ["*", "/", "%"]:
			var op: String = String(consume()["v"])
			var right: Variant = parse_unary()
			var lf: float = ExprParser._f(left, 0.0)
			var rf: float = ExprParser._f(right, 0.0)
			if op == "*":
				left = lf * rf
			elif op == "/":
				left = (lf / rf) if absf(rf) > 1e-7 else 0.0
			else:
				left = fposmod(lf, rf) if absf(rf) > 1e-7 else 0.0
		return left

	func parse_unary() -> Variant:
		var op: String = String(peek()["v"])
		if op == "-":
			consume()
			return -ExprParser._f(parse_unary(), 0.0)
		if op == "+":
			consume()
			return ExprParser._f(parse_unary(), 0.0)
		if op in ["!", "not"]:
			consume()
			return not ExprParser._b(parse_unary())
		return parse_primary()

	func parse_primary() -> Variant:
		var tk: Dictionary = peek()
		var t: String = String(tk["t"])
		if t == "num":
			consume()
			return float(tk["n"])
		if t == "str":
			consume()
			return String(tk["v"])
		if t == "var":
			consume()
			var vname: String = String(tk["v"])
			return scope.get(vname, 0.0)
		if t == "id":
			consume()
			var name_s: String = String(tk["v"])
			if name_s == "true":
				return true
			if name_s == "false":
				return false
			if name_s == "PI":
				return PI
			if name_s == "TAU":
				return TAU
			if String(peek()["v"]) == "(":
				consume()
				var args: Array = []
				if String(peek()["v"]) != ")":
					args.append(parse_expr())
					while String(peek()["v"]) == ",":
						consume()
						args.append(parse_expr())
				if String(peek()["v"]) == ")":
					consume()
				return _call_fn(name_s, args)
			return scope.get(name_s, 0.0)
		if String(tk["v"]) == "(":
			consume()
			var inner: Variant = parse_expr()
			if String(peek()["v"]) == ")":
				consume()
			return inner
		consume()
		return 0.0

	func _call_fn(fn_name: String, args: Array) -> Variant:
		var a0: float = ExprParser._f(args[0], 0.0) if args.size() > 0 else 0.0
		var a1: float = ExprParser._f(args[1], 0.0) if args.size() > 1 else 0.0
		var a2: float = ExprParser._f(args[2], 0.0) if args.size() > 2 else 0.0
		match fn_name:
			"min": return minf(a0, a1)
			"max": return maxf(a0, a1)
			"clamp": return clampf(a0, minf(a1, a2), maxf(a1, a2))
			"abs": return absf(a0)
			"floor": return floorf(a0)
			"ceil": return ceilf(a0)
			"round": return roundf(a0)
			"lerp": return lerpf(a0, a1, a2)
			"sin": return sin(a0)
			"cos": return cos(a0)
			"deg2rad": return deg_to_rad(a0)
			"sqrt": return sqrt(maxf(0.0, a0))
			"snap": return snappedf(a0, maxf(a1, 0.001))
			"randf":
				if rng == null:
					return (a0 + a1) * 0.5
				return rng.randf_range(minf(a0, a1), maxf(a0, a1))
			"randi":
				if rng == null:
					return int(round((a0 + a1) * 0.5))
				return rng.randi_range(mini(int(a0), int(a1)), maxi(int(a0), int(a1)))
		return 0.0


static func _tokenize_expr(s: String) -> Array:
	var out: Array = []
	var n: int = s.length()
	var i: int = 0
	while i < n:
		var c: String = s[i]
		if c == " " or c == "\t" or c == "\n" or c == "\r":
			i += 1
			continue
		if c == "'" or c == "\"":
			var quote: String = c
			i += 1
			var start_q: int = i
			while i < n and s[i] != quote:
				i += 1
			out.append({"t": "str", "v": s.substr(start_q, i - start_q)})
			if i < n:
				i += 1
			continue
		if (c >= "0" and c <= "9") or (c == "." and i + 1 < n and s[i + 1] >= "0" and s[i + 1] <= "9"):
			var start_n: int = i
			var has_dot: bool = (c == ".")
			i += 1
			while i < n:
				var cn: String = s[i]
				if cn >= "0" and cn <= "9":
					i += 1
				elif cn == "." and not has_dot:
					has_dot = true
					i += 1
				else:
					break
			var num_s: String = s.substr(start_n, i - start_n)
			out.append({"t": "num", "v": num_s, "n": float(num_s)})
			continue
		if c == "$":
			i += 1
			var start_v: int = i
			while i < n and _is_ident_char(s[i]):
				i += 1
			out.append({"t": "var", "v": s.substr(start_v, i - start_v)})
			continue
		if _is_ident_start(c):
			var start_id: int = i
			i += 1
			while i < n and _is_ident_char(s[i]):
				i += 1
			var word: String = s.substr(start_id, i - start_id)
			if word in ["and", "or", "not"]:
				out.append({"t": "op", "v": word})
			else:
				out.append({"t": "id", "v": word})
			continue
		if i + 1 < n:
			var two: String = s.substr(i, 2)
			if two in ["==", "!=", "<=", ">=", "&&", "||"]:
				out.append({"t": "op", "v": two})
				i += 2
				continue
		out.append({"t": "op", "v": c})
		i += 1
	return out


static func _is_ident_start(c: String) -> bool:
	return (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or c == "_"


static func _is_ident_char(c: String) -> bool:
	return _is_ident_start(c) or (c >= "0" and c <= "9")


static func _to_float(v: Variant, def_v: float = 0.0) -> float:
	if v is float or v is int:
		var fv: float = float(v)
		return def_v if (is_nan(fv) or is_inf(fv)) else fv
	if v is bool:
		return 1.0 if bool(v) else 0.0
	if v is String:
		var sv: String = (v as String).strip_edges()
		if sv.is_valid_float():
			return float(sv)
	return def_v


static func _to_bool(v: Variant) -> bool:
	if v is bool:
		return bool(v)
	if v is int or v is float:
		return absf(float(v)) > 1e-6
	if v is String:
		var sv: String = (v as String).strip_edges().to_lower()
		return not (sv.is_empty() or sv == "false" or sv == "0" or sv == "off")
	return v != null


static func _is_pure_var_ident(s: String) -> bool:
	if s.length() < 2 or not s.begins_with("$"):
		return false
	for ci in range(1, s.length()):
		var code: int = s.unicode_at(ci)
		var is_az: bool = (code >= 65 and code <= 90) or (code >= 97 and code <= 122) or code == 95
		var is_09: bool = (code >= 48 and code <= 57)
		if ci == 1 and not is_az:
			return false
		if not (is_az or is_09):
			return false
	return true


static func _looks_like_expr(s: String) -> bool:
	if s in ["+x", "-x", "+y", "-y", "+z", "-z"] or "://" in s or s.begins_with("#"):
		return false
	if "$" in s or "(" in s or "?" in s:
		return true
	if "==" in s or "!=" in s or "<=" in s or ">=" in s or " and " in s or " or " in s or s.begins_with("not ") or s.begins_with("!"):
		return true
	if "+" in s or "-" in s or "*" in s or "/" in s or "%" in s or "<" in s or ">" in s:
		var has_digit: bool = false
		var has_non_num_alpha: bool = false
		for ci in range(s.length()):
			var c: int = s.unicode_at(ci)
			if c >= 48 and c <= 57:
				has_digit = true
			elif (c >= 65 and c <= 90) or (c >= 97 and c <= 122) or c == 95:
				if c != 69 and c != 101:
					has_non_num_alpha = true
		if has_digit and not has_non_num_alpha:
			return true
	return false


static func eval_variant(raw_v: Variant, scope: Dictionary, sub_rng: RandomNumberGenerator, depth: int = 0) -> Variant:
	if depth > 16:
		return 0.0
	if raw_v is float or raw_v is int or raw_v is bool:
		return raw_v
	if raw_v is String:
		var s: String = (raw_v as String).strip_edges()
		if s.is_empty():
			return ""
		if s.is_valid_float():
			return float(s)
		if _is_pure_var_ident(s):
			var key_only: String = s.substr(1)
			var sv_lookup: Variant = scope.get(key_only, 0.0)
			if (sv_lookup is String and (sv_lookup as String) == s) or (sv_lookup is Dictionary):
				return eval_variant(sv_lookup, scope, sub_rng, depth + 1)
			if sv_lookup is String and _looks_like_expr(sv_lookup as String):
				return eval_variant(sv_lookup, scope, sub_rng, depth + 1)
			return sv_lookup
		if _looks_like_expr(s):
			var parser: ExprParser = ExprParser.new(_tokenize_expr(s), scope, sub_rng)
			return parser.parse_expr()
		return s
	if raw_v is Dictionary:
		var d: Dictionary = raw_v
		if d.has("seed_pick") and d["seed_pick"] is Array:
			var arr: Array = d["seed_pick"]
			if arr.is_empty():
				return ""
			var pick_i: int = sub_rng.randi_range(0, arr.size() - 1) if sub_rng != null else 0
			return eval_variant(arr[pick_i], scope, sub_rng, depth + 1)
		if d.has("switch"):
			var key_val: String = str(eval_variant(d["switch"], scope, sub_rng, depth + 1))
			var cases: Dictionary = d.get("cases", {}) if d.get("cases", null) is Dictionary else {}
			if cases.has(key_val):
				return eval_variant(cases[key_val], scope, sub_rng, depth + 1)
			return eval_variant(d.get("default", ""), scope, sub_rng, depth + 1)
		if d.has("expr"):
			var base_f: float = eval_num(d["expr"], 0.0, scope, sub_rng, -1000.0, 1000.0, depth + 1)
			if d.has("jitter"):
				var j: float = absf(eval_num(d["jitter"], 0.0, scope, sub_rng, 0.0, 10.0, depth + 1))
				if j > 0.0 and sub_rng != null:
					base_f += sub_rng.randf_range(-j, j)
			return base_f
	return raw_v


static func eval_num(raw_v: Variant, def_v: float, scope: Dictionary, sub_rng: RandomNumberGenerator, min_v: float = -24.0, max_v: float = 24.0, depth: int = 0) -> float:
	if depth > 16 or raw_v == null:
		return clampf(def_v, min_v, max_v)
	var ev: Variant = eval_variant(raw_v, scope, sub_rng, depth)
	var fv: float = _to_float(ev, def_v)
	if is_nan(fv) or is_inf(fv):
		fv = def_v
	return clampf(fv, min_v, max_v)


static func eval_bool(raw_v: Variant, def_v: bool, scope: Dictionary, sub_rng: RandomNumberGenerator) -> bool:
	if raw_v == null:
		return def_v
	if raw_v is String:
		var s: String = (raw_v as String).strip_edges()
		if s.is_empty():
			return def_v
		var parser: ExprParser = ExprParser.new(_tokenize_expr(s), scope, sub_rng)
		return _to_bool(parser.parse_expr())
	return _to_bool(eval_variant(raw_v, scope, sub_rng))


static func eval_str(raw_v: Variant, def_s: String, scope: Dictionary, sub_rng: RandomNumberGenerator) -> String:
	if raw_v == null:
		return def_s
	var ev: Variant = eval_variant(raw_v, scope, sub_rng)
	var s: String = str(ev).strip_edges()
	return def_s if s.is_empty() else s


static func eval_vec3(raw_v: Variant, def_v: Vector3, scope: Dictionary, sub_rng: RandomNumberGenerator, min_c: float = -24.0, max_c: float = 24.0) -> Vector3:
	if raw_v is Array and (raw_v as Array).size() >= 3:
		var a: Array = raw_v
		return Vector3(
			eval_num(a[0], def_v.x, scope, sub_rng, min_c, max_c),
			eval_num(a[1], def_v.y, scope, sub_rng, min_c, max_c),
			eval_num(a[2], def_v.z, scope, sub_rng, min_c, max_c)
		)
	return def_v


static func _make_sub_rng(base_seed: int, salt: int) -> RandomNumberGenerator:
	var r: RandomNumberGenerator = RandomNumberGenerator.new()
	r.seed = int((base_seed * 1103515245 + salt * 2654435761 + 12345) & 0x7FFFFFFF)
	return r


# ==============================================================================
# 3. 严格 CW 绕序与零退化三角面几何发射辅助器
# ==============================================================================
static func _emit_tri_cw(
	ctx: RefCounted,
	slot_k: String,
	v0: Vector3,
	v1: Vector3,
	v2: Vector3,
	outward_hint: Vector3,
	uv: Vector2
) -> void:
	var fc: Vector3 = (v2 - v0).cross(v1 - v0)
	var area2: float = fc.length()
	if area2 <= 1e-5 or is_nan(area2) or is_inf(area2):
		return
	var fn: Vector3 = fc / area2
	if outward_hint.length_squared() > 1e-6 and fn.dot(outward_hint) < 0.0:
		ctx.emit_tri(slot_k, v0, v2, v1, -fn, uv)
	else:
		ctx.emit_tri(slot_k, v0, v1, v2, fn, uv)


static func _emit_quad_cw(
	ctx: RefCounted,
	slot_k: String,
	v0: Vector3,
	v1: Vector3,
	v2: Vector3,
	v3: Vector3,
	outward_hint: Vector3,
	uv: Vector2
) -> void:
	_emit_tri_cw(ctx, slot_k, v0, v1, v2, outward_hint, uv)
	_emit_tri_cw(ctx, slot_k, v0, v2, v3, outward_hint, uv)


static func _add_oriented_box(
	ctx: RefCounted,
	size: Vector3,
	local_center: Vector3,
	parent_center: Vector3,
	parent_rot: Basis,
	ramp_name: String,
	bevel: float,
	slot_k: String,
	step_col: int
) -> void:
	var world_c: Vector3 = parent_center + parent_rot * local_center
	var eul: Vector3 = parent_rot.get_euler()
	var rot_deg: Vector3 = Vector3(rad_to_deg(eul.x), rad_to_deg(eul.y), rad_to_deg(eul.z))
	ctx.add_box(size, world_c, ramp_name, bevel, rot_deg, slot_k, step_col)


# ==============================================================================
# 4. 四大全新 3D 像素原语: lathe / arch / curved_tube / wedge(gable) / hollow_box
# ==============================================================================

## 原语 A: 车削回转体 (碗、茶杯、花瓶、台灯灯罩、喷泉水盆、车削木柱)
static func add_lathe(
	ctx: RefCounted,
	profile_pts: Array,
	center: Vector3,
	rot_deg: Vector3,
	ramp_name: String,
	sides: int = 10,
	wall_t: float = 0.0,
	open_top: bool = true,
	open_bottom: bool = false,
	inner_ramp: String = "",
	slot_k: String = "palette",
	step_col: int = 2
) -> void:
	if profile_pts.size() < 2:
		return
	var segs: int = clampi(sides, 4, 24)
	var b_rot: Basis = Basis.from_euler(Vector3(deg_to_rad(rot_deg.x), deg_to_rad(rot_deg.y), deg_to_rad(rot_deg.z)))
	var up_w: Vector3 = (b_rot * Vector3.UP).normalized()
	var uv_out: Vector2 = ctx.uv_for(ramp_name, step_col)
	var in_r_name: String = ramp_name if inner_ramp.is_empty() else inner_ramp
	var uv_in: Vector2 = ctx.uv_for(in_r_name, maxi(0, step_col - 1))

	var clean_pts: Array[Vector2] = []
	for pt in profile_pts:
		var rx: float = clampf(pt.x, 0.0, 12.0)
		if rx <= 0.002:
			rx = 0.0
		var ry: float = clampf(pt.y, -12.0, 12.0)
		if clean_pts.is_empty() or clean_pts[clean_pts.size() - 1].distance_to(Vector2(rx, ry)) > 0.004:
			clean_pts.append(Vector2(rx, ry))
	if clean_pts.size() < 2:
		return
	# 归一化自上而下传入的轮廓点列 (y0 > yN -> 反转为自底向上)，确保外壁法线始终严格朝外!
	if clean_pts[0].y > clean_pts[clean_pts.size() - 1].y:
		clean_pts.reverse()

	# 构建外壁顶点环
	var outer_rings: Array = []
	for pi in range(clean_pts.size()):
		var ring: Array[Vector3] = []
		var rad: float = clean_pts[pi].x
		var yy: float = clean_pts[pi].y
		for s in range(segs):
			var ang: float = TAU * float(s) / float(segs)
			var lp: Vector3 = Vector3(rad * cos(ang), yy, rad * sin(ang))
			ring.append(center + b_rot * lp)
		outer_rings.append(ring)

	# 发射外壁侧面
	for pi in range(clean_pts.size() - 1):
		var p0: Vector2 = clean_pts[pi]
		var p1: Vector2 = clean_pts[pi + 1]
		if p0.x <= 0.002 and p1.x <= 0.002:
			continue
		var dr: float = p1.x - p0.x
		var dy: float = p1.y - p0.y
		var r0_arr: Array = outer_rings[pi]
		var r1_arr: Array = outer_rings[pi + 1]
		for s in range(segs):
			var ns: int = (s + 1) % segs
			var mid_ang: float = TAU * (float(s) + 0.5) / float(segs)
			var local_out: Vector3 = Vector3(dy * cos(mid_ang), -dr, dy * sin(mid_ang))
			if local_out.length_squared() < 1e-8:
				local_out = Vector3(0.0, 1.0 if dr < 0.0 else -1.0, 0.0)
			var out_w: Vector3 = (b_rot * local_out).normalized()
			if p0.x <= 0.002:
				_emit_tri_cw(ctx, slot_k, r0_arr[0], r1_arr[s], r1_arr[ns], out_w, uv_out)
			elif p1.x <= 0.002:
				_emit_tri_cw(ctx, slot_k, r0_arr[s], r1_arr[0], r0_arr[ns], out_w, uv_out)
			else:
				_emit_quad_cw(ctx, slot_k, r0_arr[s], r1_arr[s], r1_arr[ns], r0_arr[ns], out_w, uv_out)

	var is_hollow: bool = (wall_t >= 0.015 and open_top and clean_pts[clean_pts.size() - 1].x > wall_t + 0.012)
	if not is_hollow:
		if not open_bottom and clean_pts[0].x > 0.002:
			var bot_r: Array = outer_rings[0]
			for s in range(1, segs - 1):
				_emit_tri_cw(ctx, slot_k, bot_r[0], bot_r[s], bot_r[s + 1], -up_w, uv_out)
		if (not open_top or wall_t <= 0.001) and clean_pts[clean_pts.size() - 1].x > 0.002:
			var top_r: Array = outer_rings[clean_pts.size() - 1]
			for s in range(1, segs - 1):
				_emit_tri_cw(ctx, slot_k, top_r[0], top_r[s], top_r[s + 1], up_w, uv_out)
		return

	# 薄壳掏空器物 (茶碗、花盆、杯盏、灯罩): 生成顶唇环、内腔侧壁与内底面
	var eff_t: float = clampf(wall_t, 0.015, clean_pts[clean_pts.size() - 1].x * 0.65)
	var floor_y: float = clean_pts[0].y + (0.0 if open_bottom else eff_t)
	var inner_pts: Array[Vector2] = []
	for pi in range(clean_pts.size()):
		var op: Vector2 = clean_pts[pi]
		if not open_bottom and op.y < floor_y and pi < clean_pts.size() - 1:
			continue
		var ir: float = maxf(op.x - eff_t, 0.012)
		var iy: float = maxf(op.y, floor_y) if not open_bottom else op.y
		if inner_pts.is_empty() or inner_pts[inner_pts.size() - 1].distance_to(Vector2(ir, iy)) > 0.004:
			inner_pts.append(Vector2(ir, iy))
	if inner_pts.size() < 2:
		var top_op: Vector2 = clean_pts[clean_pts.size() - 1]
		inner_pts = [
			Vector2(maxf(clean_pts[0].x - eff_t, 0.012), minf(floor_y, top_op.y - 0.015)),
			Vector2(maxf(top_op.x - eff_t, 0.012), top_op.y)
		]

	var inner_rings: Array = []
	for ip in inner_pts:
		var iring: Array[Vector3] = []
		for s in range(segs):
			var ang: float = TAU * float(s) / float(segs)
			iring.append(center + b_rot * Vector3(ip.x * cos(ang), ip.y, ip.x * sin(ang)))
		inner_rings.append(iring)

	# 顶部口沿厚度环
	var top_out_ring: Array = outer_rings[clean_pts.size() - 1]
	var top_in_ring: Array = inner_rings[inner_rings.size() - 1]
	for s in range(segs):
		var ns: int = (s + 1) % segs
		_emit_quad_cw(ctx, slot_k, top_out_ring[s], top_in_ring[s], top_in_ring[ns], top_out_ring[ns], up_w, uv_out)

	# 内腔壁 (法线朝向旋转轴中心)
	for pi in range(inner_pts.size() - 1):
		var p0: Vector2 = inner_pts[pi]
		var p1: Vector2 = inner_pts[pi + 1]
		var dr: float = p1.x - p0.x
		var dy: float = p1.y - p0.y
		var r0_in: Array = inner_rings[pi]
		var r1_in: Array = inner_rings[pi + 1]
		for s in range(segs):
			var ns: int = (s + 1) % segs
			var mid_ang: float = TAU * (float(s) + 0.5) / float(segs)
			var local_in: Vector3 = -Vector3(dy * cos(mid_ang), -dr, dy * sin(mid_ang))
			if local_in.length_squared() < 1e-8:
				local_in = Vector3(-cos(mid_ang), 0.0, -sin(mid_ang))
			_emit_quad_cw(ctx, slot_k, r0_in[s], r1_in[s], r1_in[ns], r0_in[ns], (b_rot * local_in).normalized(), uv_in)

	if open_bottom:
		var bot_out_r: Array = outer_rings[0]
		var bot_in_r: Array = inner_rings[0]
		for s in range(segs):
			var ns: int = (s + 1) % segs
			_emit_quad_cw(ctx, slot_k, bot_out_r[s], bot_in_r[s], bot_in_r[ns], bot_out_r[ns], -up_w, uv_out)
	else:
		if clean_pts[0].x > 0.002:
			var bot_o: Array = outer_rings[0]
			for s in range(1, segs - 1):
				_emit_tri_cw(ctx, slot_k, bot_o[0], bot_o[s], bot_o[s + 1], -up_w, uv_out)
		var bot_i: Array = inner_rings[0]
		for s in range(1, segs - 1):
			_emit_tri_cw(ctx, slot_k, bot_i[0], bot_i[s], bot_i[s + 1], up_w, uv_in)


## 原语 B1: 建筑圆拱/扁拱门楣 (支持矩形石拱/木拱与拱心楔石 keystone)
static func add_arch(
	ctx: RefCounted,
	span: float,
	rise: float,
	depth: float,
	radial_t: float,
	center: Vector3,
	rot_deg: Vector3,
	ramp_name: String,
	segments: int = 10,
	start_deg: float = 0.0,
	end_deg: float = 180.0,
	has_keystone: bool = false,
	keystone_ramp: String = "",
	slot_k: String = "palette",
	step_col: int = 2
) -> void:
	var half_span: float = maxf(span * 0.5, 0.10)
	var rise_h: float = maxf(rise, 0.08)
	var hz: float = maxf(depth * 0.5, 0.03)
	var rt: float = clampf(radial_t, 0.04, minf(half_span, rise_h) * 0.85)
	var in_rx: float = maxf(half_span - rt, 0.025)
	var in_ry: float = maxf(rise_h - rt, 0.025)
	var segs: int = clampi(segments, 4, 28)

	var b_rot: Basis = Basis.from_euler(Vector3(deg_to_rad(rot_deg.x), deg_to_rad(rot_deg.y), deg_to_rad(rot_deg.z)))
	var nf: Vector3 = (b_rot * Vector3(0, 0, 1)).normalized()
	var nb: Vector3 = -nf
	var uv_main: Vector2 = ctx.uv_for(ramp_name, step_col)
	var uv_soffit: Vector2 = ctx.uv_for(ramp_name, maxi(0, step_col - 1))

	var a0: float = deg_to_rad(start_deg)
	var a1: float = deg_to_rad(end_deg)
	if absf(a1 - a0) < 0.05:
		a1 = a0 + PI

	var out_f: Array[Vector3] = []
	var out_b: Array[Vector3] = []
	var in_f: Array[Vector3] = []
	var in_b: Array[Vector3] = []
	var rad_dirs: Array[Vector3] = []

	for i in range(segs + 1):
		var a: float = lerpf(a0, a1, float(i) / float(segs))
		var ca: float = cos(a)
		var sa: float = sin(a)
		out_f.append(center + b_rot * Vector3(half_span * ca, rise_h * sa, hz))
		out_b.append(center + b_rot * Vector3(half_span * ca, rise_h * sa, -hz))
		in_f.append(center + b_rot * Vector3(in_rx * ca, in_ry * sa, hz))
		in_b.append(center + b_rot * Vector3(in_rx * ca, in_ry * sa, -hz))
		rad_dirs.append((b_rot * Vector3(ca / half_span, sa / rise_h, 0.0)).normalized())

	for i in range(segs):
		var r_hint: Vector3 = (rad_dirs[i] + rad_dirs[i + 1]).normalized()
		# 外弧背 + 内拱腹 + 前立面 + 后立面
		_emit_quad_cw(ctx, slot_k, out_f[i], out_b[i], out_b[i + 1], out_f[i + 1], r_hint, uv_main)
		_emit_quad_cw(ctx, slot_k, in_f[i], in_b[i], in_b[i + 1], in_f[i + 1], -r_hint, uv_soffit)
		_emit_quad_cw(ctx, slot_k, in_f[i], out_f[i], out_f[i + 1], in_f[i + 1], nf, uv_main)
		_emit_quad_cw(ctx, slot_k, in_b[i], out_b[i], out_b[i + 1], in_b[i + 1], nb, uv_main)

	# 封闭两端起拱座截面
	if absf(absf(end_deg - start_deg) - 360.0) > 1.0:
		var t_start: Vector3 = (b_rot * Vector3(sin(a0), -cos(a0), 0.0)).normalized()
		var t_end: Vector3 = (b_rot * Vector3(-sin(a1), cos(a1), 0.0)).normalized()
		_emit_quad_cw(ctx, slot_k, in_f[0], out_f[0], out_b[0], in_b[0], t_start, uv_main)
		_emit_quad_cw(ctx, slot_k, in_f[segs], out_f[segs], out_b[segs], in_b[segs], t_end, uv_main)

	if has_keystone:
		var mid_a: float = (a0 + a1) * 0.5
		var mid_r: float = (rise_h + in_ry) * 0.5
		var ks_pos_local: Vector3 = Vector3(((half_span + in_rx) * 0.5) * cos(mid_a), mid_r * sin(mid_a), 0.0)
		var ks_w: float = clampf(span * 0.13, 0.10, 0.36)
		var ks_r: String = ramp_name if keystone_ramp.is_empty() else keystone_ramp
		var ks_rot: Basis = b_rot * Basis(Vector3(0, 0, 1), mid_a - PI * 0.5)
		var ks_eul: Vector3 = ks_rot.get_euler()
		ctx.add_box(
			Vector3(ks_w, rt + 0.065, depth + 0.065),
			center + b_rot * ks_pos_local,
			ks_r,
			0.02,
			Vector3(rad_to_deg(ks_eul.x), rad_to_deg(ks_eul.y), rad_to_deg(ks_eul.z)),
			slot_k,
			min(4, step_col + 1)
		)


## 原语 B2: 三点二次贝塞尔弯管扫掠 (弯木椅背、扶手、茶壶把与鹅颈灯杆)
static func add_curved_tube(
	ctx: RefCounted,
	p0: Vector3,
	p_ctrl: Vector3,
	p1: Vector3,
	r0: float,
	r1: float,
	ramp_name: String,
	sides: int = 6,
	segments: int = 8,
	cap_ends: bool = true,
	slot_k: String = "palette",
	step_col: int = 2
) -> void:
	if p0.distance_to(p1) < 0.015 and p0.distance_to(p_ctrl) < 0.015:
		return
	var segs: int = clampi(segments, 3, 24)
	var n_sides: int = clampi(sides, 4, 14)
	var uv: Vector2 = ctx.uv_for(ramp_name, step_col)

	var centers: Array[Vector3] = []
	var tangents: Array[Vector3] = []
	for i in range(segs + 1):
		var t: float = float(i) / float(segs)
		var omt: float = 1.0 - t
		var pt: Vector3 = (omt * omt) * p0 + (2.0 * omt * t) * p_ctrl + (t * t) * p1
		var tg: Vector3 = 2.0 * omt * (p_ctrl - p0) + 2.0 * t * (p1 - p_ctrl)
		if tg.length_squared() < 1e-6:
			tg = (p1 - p0) if p1.distance_squared_to(p0) > 1e-6 else Vector3.UP
		centers.append(pt)
		tangents.append(tg.normalized())

	# 平行传输无扭结局部标架
	var t0: Vector3 = tangents[0]
	var ref_up: Vector3 = Vector3(0, 0, 1) if absf(t0.dot(Vector3(0, 0, 1))) < 0.90 else Vector3(1, 0, 0)
	var cur_n: Vector3 = t0.cross(ref_up).normalized()
	var rings: Array = []

	for i in range(segs + 1):
		var ti: Vector3 = tangents[i]
		if i > 0:
			var proj_n: Vector3 = cur_n - ti * cur_n.dot(ti)
			if proj_n.length_squared() > 1e-6:
				cur_n = proj_n.normalized()
		var cur_b: Vector3 = ti.cross(cur_n).normalized()
		var rad: float = maxf(lerpf(r0, r1, float(i) / float(segs)), 0.012)
		var ring: Array[Vector3] = []
		for s in range(n_sides):
			var ang: float = TAU * float(s) / float(n_sides)
			ring.append(centers[i] + (cur_n * cos(ang) + cur_b * sin(ang)) * rad)
		rings.append(ring)

	for i in range(segs):
		var r_a: Array = rings[i]
		var r_b: Array = rings[i + 1]
		var c_a: Vector3 = centers[i]
		var c_b: Vector3 = centers[i + 1]
		for s in range(n_sides):
			var ns: int = (s + 1) % n_sides
			var out_h: Vector3 = ((r_a[s] - c_a) + (r_a[ns] - c_a) + (r_b[s] - c_b) + (r_b[ns] - c_b)).normalized()
			_emit_quad_cw(ctx, slot_k, r_a[s], r_b[s], r_b[ns], r_a[ns], out_h, uv)

	if cap_ends:
		if r0 > 0.008:
			var ring0: Array = rings[0]
			for s in range(1, n_sides - 1):
				_emit_tri_cw(ctx, slot_k, ring0[0], ring0[s], ring0[s + 1], -tangents[0], uv)
		if r1 > 0.008:
			var ring_end: Array = rings[segs]
			for s in range(1, n_sides - 1):
				_emit_tri_cw(ctx, slot_k, ring_end[0], ring_end[s], ring_end[s + 1], tangents[segs], uv)


## 原语 C: 斜劈楔形体 (wedge) 与双坡屋脊棱柱 (gable)
static func add_wedge_or_gable(
	ctx: RefCounted,
	size: Vector3,
	center: Vector3,
	rot_deg: Vector3,
	ramp_name: String,
	is_gable: bool = false,
	slope_dir: String = "+z",
	top_ratio: float = 0.0,
	ridge_axis: String = "x",
	slot_k: String = "palette",
	step_col: int = 2
) -> void:
	var hx: float = maxf(size.x * 0.5, 0.02)
	var hy: float = maxf(size.y * 0.5, 0.02)
	var hz: float = maxf(size.z * 0.5, 0.02)
	var b_rot: Basis = Basis.from_euler(Vector3(deg_to_rad(rot_deg.x), deg_to_rad(rot_deg.y), deg_to_rad(rot_deg.z)))
	var uv: Vector2 = ctx.uv_for(ramp_name, step_col)

	if is_gable:
		var along_z: bool = (ridge_axis.to_lower() == "z")
		var flat_k: float = clampf(top_ratio, 0.0, 0.82)
		if not along_z:
			# 屋脊沿 X 轴延伸，前后 (±Z) 放坡
			var tz: float = hz * flat_k
			var b_lf: Vector3 = center + b_rot * Vector3(-hx, -hy,  hz)
			var b_rf: Vector3 = center + b_rot * Vector3( hx, -hy,  hz)
			var b_rb: Vector3 = center + b_rot * Vector3( hx, -hy, -hz)
			var b_lb: Vector3 = center + b_rot * Vector3(-hx, -hy, -hz)
			var t_lf: Vector3 = center + b_rot * Vector3(-hx,  hy,  tz)
			var t_rf: Vector3 = center + b_rot * Vector3( hx,  hy,  tz)
			var t_rb: Vector3 = center + b_rot * Vector3( hx,  hy, -tz)
			var t_lb: Vector3 = center + b_rot * Vector3(-hx,  hy, -tz)

			_emit_quad_cw(ctx, slot_k, b_lb, b_lf, b_rf, b_rb, (b_rot * Vector3(0, -1, 0)).normalized(), uv)
			_emit_quad_cw(ctx, slot_k, b_lf, t_lf, t_rf, b_rf, (b_rot * Vector3(0, hz - tz, size.y)).normalized(), uv)
			_emit_quad_cw(ctx, slot_k, b_rb, t_rb, t_lb, b_lb, (b_rot * Vector3(0, hz - tz, -size.y)).normalized(), uv)
			if tz > 0.004:
				_emit_quad_cw(ctx, slot_k, t_lb, t_rb, t_rf, t_lf, (b_rot * Vector3(0, 1, 0)).normalized(), uv)
				_emit_quad_cw(ctx, slot_k, b_lb, t_lb, t_lf, b_lf, (b_rot * Vector3(-1, 0, 0)).normalized(), uv)
				_emit_quad_cw(ctx, slot_k, b_rf, t_rf, t_rb, b_rb, (b_rot * Vector3(1, 0, 0)).normalized(), uv)
			else:
				_emit_tri_cw(ctx, slot_k, b_lb, t_lf, b_lf, (b_rot * Vector3(-1, 0, 0)).normalized(), uv)
				_emit_tri_cw(ctx, slot_k, b_rf, t_rf, b_rb, (b_rot * Vector3(1, 0, 0)).normalized(), uv)
		else:
			# 屋脊沿 Z 轴延伸，左右 (±X) 放坡
			var tx: float = hx * flat_k
			var b_lf2: Vector3 = center + b_rot * Vector3(-hx, -hy,  hz)
			var b_rf2: Vector3 = center + b_rot * Vector3( hx, -hy,  hz)
			var b_rb2: Vector3 = center + b_rot * Vector3( hx, -hy, -hz)
			var b_lb2: Vector3 = center + b_rot * Vector3(-hx, -hy, -hz)
			var t_lf2: Vector3 = center + b_rot * Vector3(-tx,  hy,  hz)
			var t_rf2: Vector3 = center + b_rot * Vector3( tx,  hy,  hz)
			var t_rb2: Vector3 = center + b_rot * Vector3( tx,  hy, -hz)
			var t_lb2: Vector3 = center + b_rot * Vector3(-tx,  hy, -hz)

			_emit_quad_cw(ctx, slot_k, b_lb2, b_lf2, b_rf2, b_rb2, (b_rot * Vector3(0, -1, 0)).normalized(), uv)
			_emit_quad_cw(ctx, slot_k, b_lb2, t_lb2, t_lf2, b_lf2, (b_rot * Vector3(-size.y, hx - tx, 0)).normalized(), uv)
			_emit_quad_cw(ctx, slot_k, b_rf2, t_rf2, t_rb2, b_rb2, (b_rot * Vector3(size.y, hx - tx, 0)).normalized(), uv)
			if tx > 0.004:
				_emit_quad_cw(ctx, slot_k, t_lb2, t_rb2, t_rf2, t_lf2, (b_rot * Vector3(0, 1, 0)).normalized(), uv)
				_emit_quad_cw(ctx, slot_k, b_lf2, t_lf2, t_rf2, b_rf2, (b_rot * Vector3(0, 0, 1)).normalized(), uv)
				_emit_quad_cw(ctx, slot_k, b_rb2, t_rb2, t_lb2, b_lb2, (b_rot * Vector3(0, 0, -1)).normalized(), uv)
			else:
				_emit_tri_cw(ctx, slot_k, b_lf2, t_lf2, b_rf2, (b_rot * Vector3(0, 0, 1)).normalized(), uv)
				_emit_tri_cw(ctx, slot_k, b_rb2, t_rb2, b_lb2, (b_rot * Vector3(0, 0, -1)).normalized(), uv)
		return

	# 单向斜坡楔形体: 默认 "+z" 表示高背在 -hz，向 +hz 低端倾斜 (旋转 Basis 即可适配四个朝向)
	var dir_yaw: float = 0.0
	match slope_dir.to_lower():
		"-z": dir_yaw = PI
		"+x": dir_yaw = PI * 0.5
		"-x": dir_yaw = -PI * 0.5
	var eff_rot: Basis = b_rot * Basis(Vector3.UP, dir_yaw)
	var eff_hx: float = hz if absf(sin(dir_yaw)) > 0.5 else hx
	var eff_hz: float = hx if absf(sin(dir_yaw)) > 0.5 else hz
	var top_d: float = clampf(top_ratio, 0.0, 0.90) * (eff_hz * 2.0)
	var front_top_z: float = -eff_hz + top_d

	var w_blf: Vector3 = center + eff_rot * Vector3(-eff_hx, -hy,  eff_hz)
	var w_brf: Vector3 = center + eff_rot * Vector3( eff_hx, -hy,  eff_hz)
	var w_brb: Vector3 = center + eff_rot * Vector3( eff_hx, -hy, -eff_hz)
	var w_blb: Vector3 = center + eff_rot * Vector3(-eff_hx, -hy, -eff_hz)
	var w_tlb: Vector3 = center + eff_rot * Vector3(-eff_hx,  hy, -eff_hz)
	var w_trb: Vector3 = center + eff_rot * Vector3( eff_hx,  hy, -eff_hz)
	var w_tlf: Vector3 = center + eff_rot * Vector3(-eff_hx,  hy,  front_top_z)
	var w_trf: Vector3 = center + eff_rot * Vector3( eff_hx,  hy,  front_top_z)

	_emit_quad_cw(ctx, slot_k, w_blb, w_blf, w_brf, w_brb, (eff_rot * Vector3(0, -1, 0)).normalized(), uv)
	_emit_quad_cw(ctx, slot_k, w_brb, w_trb, w_tlb, w_blb, (eff_rot * Vector3(0, 0, -1)).normalized(), uv)
	_emit_quad_cw(ctx, slot_k, w_blf, w_tlf, w_trf, w_brf, (eff_rot * Vector3(0, eff_hz - front_top_z, size.y)).normalized(), uv)
	if top_d > 0.005:
		_emit_quad_cw(ctx, slot_k, w_tlb, w_trb, w_trf, w_tlf, (eff_rot * Vector3(0, 1, 0)).normalized(), uv)
		_emit_quad_cw(ctx, slot_k, w_blb, w_tlb, w_tlf, w_blf, (eff_rot * Vector3(-1, 0, 0)).normalized(), uv)
		_emit_quad_cw(ctx, slot_k, w_brf, w_trf, w_trb, w_brb, (eff_rot * Vector3(1, 0, 0)).normalized(), uv)
	else:
		_emit_tri_cw(ctx, slot_k, w_blb, w_tlb, w_blf, (eff_rot * Vector3(-1, 0, 0)).normalized(), uv)
		_emit_tri_cw(ctx, slot_k, w_brf, w_trb, w_brb, (eff_rot * Vector3(1, 0, 0)).normalized(), uv)


## 原语 D: 开口凹腔壳体 (敞口木箱、水槽、托盘、前开书格壁龛、抽屉柜体)
static func add_hollow_box(
	ctx: RefCounted,
	size: Vector3,
	center: Vector3,
	rot_deg: Vector3,
	ramp_name: String,
	wall_t: float = 0.065,
	floor_t: float = -1.0,
	open_face: String = "+y",
	bevel: float = 0.016,
	inner_ramp: String = "",
	slot_k: String = "palette",
	step_col: int = 2
) -> void:
	var sx: float = maxf(size.x, 0.14)
	var sy: float = maxf(size.y, 0.10)
	var sz: float = maxf(size.z, 0.14)
	var b_rot: Basis = Basis.from_euler(Vector3(deg_to_rad(rot_deg.x), deg_to_rad(rot_deg.y), deg_to_rad(rot_deg.z)))

	# 将任意单向开口旋转映射到局部 "+y" 朝上开口 (或 "through_z" 前后贯通框)，彻底避免六种分支手算拼缝误差!
	var face_key: String = open_face.strip_edges().to_lower()
	if face_key == "through_z" or face_key == "tunnel_z":
		var wt_z: float = clampf(wall_t, 0.025, minf(sx, sy) * 0.40)
		var inner_w: float = maxf(sx - wt_z * 2.0, 0.04)
		_add_oriented_box(ctx, Vector3(sx, wt_z, sz), Vector3(0.0, -sy * 0.5 + wt_z * 0.5, 0.0), center, b_rot, ramp_name, bevel, slot_k, step_col)
		_add_oriented_box(ctx, Vector3(sx, wt_z, sz), Vector3(0.0,  sy * 0.5 - wt_z * 0.5, 0.0), center, b_rot, ramp_name, bevel, slot_k, step_col)
		_add_oriented_box(ctx, Vector3(wt_z, maxf(sy - wt_z * 2.0, 0.04), sz), Vector3(-sx * 0.5 + wt_z * 0.5, 0.0, 0.0), center, b_rot, ramp_name, bevel * 0.6, slot_k, step_col)
		_add_oriented_box(ctx, Vector3(wt_z, maxf(sy - wt_z * 2.0, 0.04), sz), Vector3( sx * 0.5 - wt_z * 0.5, 0.0, 0.0), center, b_rot, ramp_name, bevel * 0.6, slot_k, step_col)
		if inner_w > 0.05 and not inner_ramp.is_empty():
			_add_oriented_box(ctx, Vector3(inner_w, 0.016, sz * 0.96), Vector3(0.0, -sy * 0.5 + wt_z + 0.008, 0.0), center, b_rot, inner_ramp, 0.0, slot_k, maxi(0, step_col - 1))
		return

	var orient_rot: Basis = Basis.IDENTITY
	var loc_sz: Vector3 = Vector3(sx, sy, sz)
	match face_key:
		"-y":
			orient_rot = Basis(Vector3(1, 0, 0), PI)
			loc_sz = Vector3(sx, sy, sz)
		"+z", "front":
			orient_rot = Basis(Vector3(1, 0, 0), PI * 0.5)
			loc_sz = Vector3(sx, sz, sy)
		"-z", "back":
			orient_rot = Basis(Vector3(1, 0, 0), -PI * 0.5)
			loc_sz = Vector3(sx, sz, sy)
		"+x", "right":
			orient_rot = Basis(Vector3(0, 0, 1), -PI * 0.5)
			loc_sz = Vector3(sy, sx, sz)
		"-x", "left":
			orient_rot = Basis(Vector3(0, 0, 1), PI * 0.5)
			loc_sz = Vector3(sy, sx, sz)

	var total_rot: Basis = b_rot * orient_rot
	var lx: float = loc_sz.x
	var ly: float = loc_sz.y
	var lz: float = loc_sz.z
	var wt: float = clampf(wall_t, 0.025, minf(lx, lz) * 0.40)
	var ft: float = clampf(wt if floor_t <= 0.0 else floor_t, 0.025, ly * 0.65)
	var wall_h: float = maxf(ly - ft, 0.035)
	var wall_cy: float = -ly * 0.5 + ft + wall_h * 0.5
	var in_z_span: float = maxf(lz - wt * 2.0, 0.03)
	var in_x_span: float = maxf(lx - wt * 2.0, 0.03)
	var in_r_eff: String = ramp_name if inner_ramp.is_empty() else inner_ramp
	var in_step: int = maxi(0, step_col - 1)

	# 底板 + 前后长侧壁 + 左右夹心短侧壁 (无重叠严丝合缝!)
	_add_oriented_box(ctx, Vector3(lx, ft, lz), Vector3(0.0, -ly * 0.5 + ft * 0.5, 0.0), center, total_rot, ramp_name, bevel * 0.5, slot_k, step_col)
	_add_oriented_box(ctx, Vector3(lx, wall_h, wt), Vector3(0.0, wall_cy,  lz * 0.5 - wt * 0.5), center, total_rot, ramp_name, bevel, slot_k, step_col)
	_add_oriented_box(ctx, Vector3(lx, wall_h, wt), Vector3(0.0, wall_cy, -lz * 0.5 + wt * 0.5), center, total_rot, ramp_name, bevel, slot_k, step_col)
	if in_z_span > 0.031:
		_add_oriented_box(ctx, Vector3(wt, wall_h, in_z_span), Vector3(-lx * 0.5 + wt * 0.5, wall_cy, 0.0), center, total_rot, ramp_name, bevel, slot_k, step_col)
		_add_oriented_box(ctx, Vector3(wt, wall_h, in_z_span), Vector3( lx * 0.5 - wt * 0.5, wall_cy, 0.0), center, total_rot, ramp_name, bevel, slot_k, step_col)
	# 内底深色衬垫面，强化 3D 像素凹腔纵深层次
	if in_x_span > 0.04 and in_z_span > 0.04 and wall_h > 0.04:
		_add_oriented_box(ctx, Vector3(in_x_span, 0.018, in_z_span), Vector3(0.0, -ly * 0.5 + ft + 0.009, 0.0), center, total_rot, in_r_eff, 0.0, slot_k, in_step)


# ==============================================================================
# 5. 声明式原语树展开与生成引擎 (支持 repeat_linear / repeat_radial / group / when)
# ==============================================================================
static func build_declarative_assembly(
	ctx: RefCounted,
	bp: Dictionary,
	effective_params: Dictionary,
	ugc_seed: int
) -> Dictionary:
	var pixel_guard: bool = bool(bp.get("pixel_guard", false))
	var root_scope: Dictionary = effective_params.duplicate(true)
	root_scope["seed"] = ugc_seed

	var is_surf_host: bool = bool(bp.get("is_surface_host", false))
	var state: Dictionary = {
		"emitted": 0,
		"salt": 1,
		"pixel_guard": pixel_guard,
		"is_surface_host": is_surf_host,
		"expanded_records": [],
		"auto_colliders": [],
		"auto_surface_planes": [],
		"has_hollow_or_arch": false,
		"visits": 0,
		"visit_budget_exceeded": false,
	}

	var prims_v: Variant = bp.get("primitives", [])
	if prims_v is Array:
		_expand_and_emit_prim_list(ctx, prims_v as Array, root_scope, ugc_seed, Transform3D.IDENTITY, 0, state)

	var ds_v: Variant = bp.get("declarative_sockets", null)
	var raw_sockets: Array = (ds_v as Array) if (ds_v is Array and not (ds_v as Array).is_empty()) else (bp.get("sockets", []) as Array if bp.get("sockets", null) is Array else [])
	var eval_sockets: Array = _expand_sockets(raw_sockets, root_scope, ugc_seed)

	var dl_v: Variant = bp.get("declarative_lights", null)
	var raw_lights: Array = (dl_v as Array) if (dl_v is Array and not (dl_v as Array).is_empty()) else (bp.get("lights", []) as Array if bp.get("lights", null) is Array else [])
	var eval_lights: Array = _expand_lights(raw_lights, root_scope, ugc_seed)

	var raw_cols: Array = bp.get("collider_boxes", []) if bp.get("collider_boxes", null) is Array else []
	if not raw_cols.is_empty():
		_expand_colliders(ctx, raw_cols, root_scope, ugc_seed)
	else:
		var mount_m: String = String(bp.get("mount", "ground"))
		var allow_auto_col: bool = bool(bp.get("auto_collider", mount_m == "ground" and not bool(bp.get("is_flat_floor", false))))
		if allow_auto_col:
			_finalize_auto_compound_colliders(ctx, state, eval_sockets, is_surf_host)

	var dp_v: Variant = bp.get("declarative_surface_planes", null)
	var raw_planes: Array = (dp_v as Array) if (dp_v is Array and not (dp_v as Array).is_empty()) else (bp.get("surface_planes", []) as Array if bp.get("surface_planes", null) is Array else [])
	var final_planes: Array = _finalize_surface_planes(ctx, raw_planes, state["auto_surface_planes"] as Array, root_scope, ugc_seed, is_surf_host)

	return {
		"emitted_count": int(state["emitted"]),
		"visit_count": int(state.get("visits", 0)),
		"visit_budget_exceeded": bool(state.get("visit_budget_exceeded", false)),
		"sockets": eval_sockets,
		"lights": eval_lights,
		"surface_planes": final_planes,
		"expanded_records": state["expanded_records"]
	}


static func _expand_and_emit_prim_list(
	ctx: RefCounted,
	items: Array,
	scope: Dictionary,
	ugc_seed: int,
	parent_xf: Transform3D,
	depth: int,
	state: Dictionary
) -> void:
	if depth > MAX_NESTING_DEPTH:
		return
	for idx in range(items.size()):
		if int(state["emitted"]) >= MAX_EXPANDED_PRIMS:
			break
		var next_vis: int = int(state.get("visits", 0)) + 1
		state["visits"] = next_vis
		if next_vis > 512:
			state["visit_budget_exceeded"] = true
			break
		var pv: Variant = items[idx]
		if not (pv is Dictionary):
			continue
		var pd: Dictionary = pv
		state["salt"] = int(state["salt"]) + 1
		var sub_rng: RandomNumberGenerator = _make_sub_rng(ugc_seed, int(state["salt"]) * 131 + idx * 17)

		if pd.has("when") and not eval_bool(pd["when"], true, scope, sub_rng):
			continue

		# 支持内联 repeat_linear 语法糖 (无需再套一层 kind: repeat_linear)
		if pd.has("repeat_linear") and pd["repeat_linear"] is Dictionary and String(pd.get("kind", "")) != "repeat_linear":
			var stripped: Dictionary = pd.duplicate(false)
			stripped.erase("repeat_linear")
			var wrapper: Dictionary = (pd["repeat_linear"] as Dictionary).duplicate(false)
			wrapper["kind"] = "repeat_linear"
			wrapper["items"] = [stripped]
			_run_repeat_linear(ctx, wrapper, scope, ugc_seed, parent_xf, depth + 1, state)
			continue

		var kind: String = eval_str(pd.get("kind", pd.get("type", "chamfer_box")), "chamfer_box", scope, sub_rng)
		if kind == "repeat_linear":
			_run_repeat_linear(ctx, pd, scope, ugc_seed, parent_xf, depth + 1, state)
			continue
		elif kind == "repeat_radial":
			_run_repeat_radial(ctx, pd, scope, ugc_seed, parent_xf, depth + 1, state)
			continue
		elif kind == "group":
			var g_pos: Vector3 = eval_vec3(pd.get("pos", [0.0, 0.0, 0.0]), Vector3.ZERO, scope, sub_rng, -24.0, 24.0)
			var g_rot: Vector3 = eval_vec3(pd.get("rot_deg", [0.0, 0.0, 0.0]), Vector3.ZERO, scope, sub_rng, -360.0, 360.0)
			var g_basis: Basis = Basis.from_euler(Vector3(deg_to_rad(g_rot.x), deg_to_rad(g_rot.y), deg_to_rad(g_rot.z)))
			var child_xf: Transform3D = parent_xf * Transform3D(g_basis, g_pos)
			var child_items: Array = pd.get("items", pd.get("primitives", [])) if pd.get("items", pd.get("primitives", [])) is Array else []
			_expand_and_emit_prim_list(ctx, child_items, scope, ugc_seed, child_xf, depth + 1, state)
			continue

		_emit_single_leaf_primitive(ctx, kind, pd, scope, sub_rng, parent_xf, state)


static func _run_repeat_linear(
	ctx: RefCounted,
	pd: Dictionary,
	scope: Dictionary,
	ugc_seed: int,
	parent_xf: Transform3D,
	depth: int,
	state: Dictionary
) -> void:
	var sub_rng: RandomNumberGenerator = _make_sub_rng(ugc_seed, int(state["salt"]) * 97)
	var cnt: int = 1
	var span_val: float = 0.0
	var has_span: bool = pd.has("span")
	if has_span:
		span_val = eval_num(pd["span"], 0.0, scope, sub_rng, -24.0, 24.0)
	if pd.has("count"):
		cnt = clampi(int(round(eval_num(pd["count"], 1.0, scope, sub_rng, 0.0, float(MAX_REPEAT_COUNT)))), 0, MAX_REPEAT_COUNT)
	elif pd.has("spacing_m") and has_span:
		var sp_m: float = maxf(0.08, eval_num(pd["spacing_m"], 0.5, scope, sub_rng, 0.05, 10.0))
		cnt = clampi(int(round(absf(span_val) / sp_m)) + 1, 1, MAX_REPEAT_COUNT)
	if cnt <= 0:
		return

	var axis_s: String = String(pd.get("axis", "x")).to_lower()
	var var_as: String = String(pd.get("as", "rx"))
	var use_from_to: bool = pd.has("from") and pd.has("to")
	var p_from: Vector3 = eval_vec3(pd.get("from", [0, 0, 0]), Vector3.ZERO, scope, sub_rng) if use_from_to else Vector3.ZERO
	var p_to: Vector3 = eval_vec3(pd.get("to", [0, 0, 0]), Vector3.ZERO, scope, sub_rng) if use_from_to else Vector3.ZERO
	var apply_offset_xf: bool = bool(pd.get("translate_items", use_from_to))
	var child_items: Array = pd.get("items", []) if pd.get("items", null) is Array else []

	for i in range(cnt):
		if bool(state.get("visit_budget_exceeded", false)) or int(state.get("visits", 0)) >= 512:
			state["visit_budget_exceeded"] = true
			break
		var t: float = 0.5 if cnt == 1 else (float(i) / float(cnt - 1))
		var child_scope: Dictionary = scope.duplicate(false)
		child_scope["i"] = i
		child_scope["count"] = cnt
		child_scope["t"] = t
		var cur_xf: Transform3D = parent_xf
		if use_from_to:
			var cur_p: Vector3 = p_from.lerp(p_to, t)
			child_scope[var_as] = cur_p.x
			child_scope["ry"] = cur_p.y
			child_scope["rz"] = cur_p.z
			if apply_offset_xf:
				cur_xf = parent_xf * Transform3D(Basis.IDENTITY, cur_p)
		else:
			var coord: float = 0.0 if cnt == 1 else lerpf(-span_val * 0.5, span_val * 0.5, t)
			child_scope[var_as] = coord
			if apply_offset_xf:
				var off_v: Vector3 = Vector3(coord, 0, 0) if axis_s == "x" else (Vector3(0, coord, 0) if axis_s == "y" else Vector3(0, 0, coord))
				cur_xf = parent_xf * Transform3D(Basis.IDENTITY, off_v)
		state["salt"] = int(state["salt"]) + 37
		_expand_and_emit_prim_list(ctx, child_items, child_scope, ugc_seed, cur_xf, depth, state)


static func _run_repeat_radial(
	ctx: RefCounted,
	pd: Dictionary,
	scope: Dictionary,
	ugc_seed: int,
	parent_xf: Transform3D,
	depth: int,
	state: Dictionary
) -> void:
	var sub_rng: RandomNumberGenerator = _make_sub_rng(ugc_seed, int(state["salt"]) * 193)
	var cnt: int = clampi(int(round(eval_num(pd.get("count", 4), 4.0, scope, sub_rng, 0.0, float(MAX_REPEAT_COUNT)))), 0, MAX_REPEAT_COUNT)
	if cnt <= 0:
		return
	var rad: float = eval_num(pd.get("radius", 0.35), 0.35, scope, sub_rng, 0.0, 12.0)
	var ctr: Vector3 = eval_vec3(pd.get("center", [0.0, 0.0, 0.0]), Vector3.ZERO, scope, sub_rng)
	var start_d: float = eval_num(pd.get("start_deg", 0.0), 0.0, scope, sub_rng, -720.0, 720.0)
	var arc_d: float = eval_num(pd.get("arc_deg", 360.0), 360.0, scope, sub_rng, -720.0, 720.0)
	var full_circle: bool = absf(absf(arc_d) - 360.0) < 0.5
	var align_yaw: bool = bool(pd.get("align_yaw", true))
	var child_items: Array = pd.get("items", []) if pd.get("items", null) is Array else []

	for i in range(cnt):
		if bool(state.get("visit_budget_exceeded", false)) or int(state.get("visits", 0)) >= 512:
			state["visit_budget_exceeded"] = true
			break
		var frac: float = (float(i) / float(cnt)) if full_circle else (0.5 if cnt == 1 else float(i) / float(cnt - 1))
		var ang_deg: float = start_d + arc_d * frac
		var ang_rad: float = deg_to_rad(ang_deg)
		var rx: float = ctr.x + rad * cos(ang_rad)
		var rz: float = ctr.z + rad * sin(ang_rad)
		var child_scope: Dictionary = scope.duplicate(false)
		child_scope["i"] = i
		child_scope["count"] = cnt
		child_scope["t"] = frac
		child_scope["angle_deg"] = ang_deg
		child_scope["angle_rad"] = ang_rad
		child_scope["rad_x"] = rx
		child_scope["rad_z"] = rz
		var rot_b: Basis = Basis(Vector3.UP, -ang_rad) if align_yaw else Basis.IDENTITY
		var cur_xf: Transform3D = parent_xf * Transform3D(rot_b, Vector3(rx, ctr.y, rz))
		state["salt"] = int(state["salt"]) + 53
		_expand_and_emit_prim_list(ctx, child_items, child_scope, ugc_seed, cur_xf, depth, state)


static func _emit_single_leaf_primitive(
	ctx: RefCounted,
	kind: String,
	pd: Dictionary,
	scope: Dictionary,
	sub_rng: RandomNumberGenerator,
	parent_xf: Transform3D,
	state: Dictionary
) -> void:
	var rmp: String = eval_str(pd.get("ramp", "wood_oak"), "wood_oak", scope, sub_rng)
	var raw_slot: String = eval_str(pd.get("slot", "palette"), "palette", scope, sub_rng)
	var slot_k: String = raw_slot if raw_slot in ["palette", "glass", "foliage"] else "palette"
	var step_c: int = clampi(int(round(eval_num(pd.get("step_col", 2), 2.0, scope, sub_rng, 0.0, 4.0))), 0, 4)
	var guard: bool = bool(state.get("pixel_guard", false))
	var min_dim_floor: float = PIXEL_M if guard else 0.02

	var local_pos: Vector3 = eval_vec3(pd.get("pos", [0.0, 0.25, 0.0]), Vector3(0.0, 0.25, 0.0), scope, sub_rng, -20.0, 20.0)
	var local_rot: Vector3 = eval_vec3(pd.get("rot_deg", [0.0, 0.0, 0.0]), Vector3.ZERO, scope, sub_rng, -360.0, 360.0)
	var local_basis: Basis = Basis.from_euler(Vector3(deg_to_rad(local_rot.x), deg_to_rad(local_rot.y), deg_to_rad(local_rot.z)))
	var world_pos: Vector3 = parent_xf * local_pos
	var world_basis: Basis = parent_xf.basis * local_basis
	var w_eul: Vector3 = world_basis.get_euler()
	var world_rot_deg: Vector3 = Vector3(rad_to_deg(w_eul.x), rad_to_deg(w_eul.y), rad_to_deg(w_eul.z))

	var rec_list: Array = state["expanded_records"]

	if kind in ["chamfer_box", "box"]:
		var raw_sz: Vector3 = eval_vec3(pd.get("size", [0.5, 0.5, 0.5]), Vector3(0.5, 0.5, 0.5), scope, sub_rng, 0.01, 16.0)
		rec_list.append({"kind": kind, "min_dim": minf(raw_sz.x, minf(raw_sz.y, raw_sz.z)), "ramp": rmp})
		var sz_v: Vector3 = Vector3(maxf(raw_sz.x, min_dim_floor), maxf(raw_sz.y, min_dim_floor), maxf(raw_sz.z, min_dim_floor))
		var bev: float = 0.0 if kind == "box" else eval_num(pd.get("bevel", 0.025), 0.025, scope, sub_rng, 0.0, 0.35)
		ctx.add_box(sz_v, world_pos, rmp, bev, world_rot_deg, slot_k, step_c)
		if pd.has("plank_grooves"):
			_emit_plank_grooves_on_box(ctx, pd["plank_grooves"], sz_v, world_pos, world_basis, rmp, slot_k, step_c, scope, sub_rng)
		_record_box_collider_and_plane(state, sz_v, world_pos, world_rot_deg, world_basis, pd)
		state["emitted"] = int(state["emitted"]) + 1

	elif kind in ["limb", "tapered_limb", "cylinder"]:
		var p0_l: Vector3 = eval_vec3(pd.get("p0", pd.get("from", [0.0, 0.0, 0.0])), Vector3.ZERO, scope, sub_rng, -20.0, 20.0)
		var p1_l: Vector3 = eval_vec3(pd.get("p1", pd.get("to", [0.0, 1.0, 0.0])), Vector3(0.0, 1.0, 0.0), scope, sub_rng, -20.0, 20.0)
		var p0_w: Vector3 = parent_xf * p0_l
		var p1_w: Vector3 = parent_xf * p1_l
		if p0_w.distance_to(p1_w) >= 0.02:
			var def_r: float = eval_num(pd.get("radius", 0.15), 0.15, scope, sub_rng, 0.006, 8.0)
			var rb_raw: float = eval_num(pd.get("r_bot", pd.get("r0", pd.get("r_bottom", def_r))), def_r, scope, sub_rng, 0.006, 8.0)
			var rt_raw: float = eval_num(pd.get("r_top", pd.get("r1", def_r)), def_r, scope, sub_rng, 0.006, 8.0)
			rec_list.append({"kind": kind, "min_dim": minf(rb_raw, rt_raw) * 2.0, "ramp": rmp})
			var r_floor: float = (PIXEL_M * 0.5) if guard else 0.008
			ctx.add_limb(
				maxf(rb_raw, r_floor),
				maxf(rt_raw, r_floor),
				p0_w,
				p1_w,
				rmp,
				clampi(int(round(eval_num(pd.get("sides", 8), 8.0, scope, sub_rng, 4.0, 16.0))), 4, 16),
				slot_k,
				step_c
			)
			var limb_len: float = p0_w.distance_to(p1_w)
			var max_lr: float = maxf(rb_raw, rt_raw)
			if limb_len >= 0.28 and max_lr >= 0.028 and not bool(pd.get("no_collider", false)):
				var l_mid: Vector3 = (p0_w + p1_w) * 0.5
				var l_span: Vector3 = Vector3(
					maxf(absf(p1_w.x - p0_w.x) + max_lr * 2.0, 0.08),
					maxf(absf(p1_w.y - p0_w.y) + max_lr * 0.5, 0.08),
					maxf(absf(p1_w.z - p0_w.z) + max_lr * 2.0, 0.08)
				)
				(state["auto_colliders"] as Array).append({"size": l_span, "center": l_mid, "rot_deg": Vector3.ZERO, "layers": 1, "priority": 1})
			state["emitted"] = int(state["emitted"]) + 1

	elif kind in ["puff", "foliage", "foliage_puff"]:
		var rad_raw: Vector3 = eval_vec3(pd.get("radii", pd.get("size", [0.3, 0.25, 0.3])), Vector3(0.3, 0.25, 0.3), scope, sub_rng, 0.02, 8.0)
		rec_list.append({"kind": "foliage_puff", "min_dim": minf(rad_raw.x, minf(rad_raw.y, rad_raw.z)) * 2.0, "ramp": rmp})
		var rf: float = (PIXEL_M * 0.5) if guard else 0.03
		var rad_v: Vector3 = Vector3(maxf(rad_raw.x, rf), maxf(rad_raw.y, rf), maxf(rad_raw.z, rf))
		var ph: float = eval_num(pd.get("phase", world_pos.x * 2.3), 0.0, scope, sub_rng, -200.0, 200.0)
		ctx.add_puff(rad_v, world_pos, rmp, slot_k, step_c, ph)
		state["emitted"] = int(state["emitted"]) + 1

	elif kind in ["soft_cloud_puff", "cloud"]:
		var rad_c: Vector3 = eval_vec3(pd.get("radii", pd.get("size", [0.35, 0.28, 0.35])), Vector3(0.35, 0.28, 0.35), scope, sub_rng, 0.03, 8.0)
		rec_list.append({"kind": "soft_cloud_puff", "min_dim": minf(rad_c.x, minf(rad_c.y, rad_c.z)) * 2.0, "ramp": rmp})
		var ph_c: float = eval_num(pd.get("phase", world_pos.x * 2.1), 0.0, scope, sub_rng, -200.0, 200.0)
		ctx.add_cloud(rad_c, world_pos, rmp, slot_k, step_c, ph_c)
		state["emitted"] = int(state["emitted"]) + 1

	elif kind in ["lathe", "revolve", "vessel"]:
		var raw_prof: Variant = pd.get("profile", [[0.10, 0.0], [0.18, 0.14], [0.16, 0.28]])
		var prof_pts: Array[Vector2] = []
		var max_r_seen: float = 0.0
		var min_y_seen: float = 999.0
		var max_y_seen: float = -999.0
		if raw_prof is Array:
			for pt_v in raw_prof:
				if pt_v is Array and (pt_v as Array).size() >= 2:
					var pa: Array = pt_v
					var pr: float = eval_num(pa[0], 0.12, scope, sub_rng, 0.0, 8.0)
					var py: float = eval_num(pa[1], 0.0, scope, sub_rng, -8.0, 12.0)
					max_r_seen = maxf(max_r_seen, pr)
					min_y_seen = minf(min_y_seen, py)
					max_y_seen = maxf(max_y_seen, py)
					prof_pts.append(Vector2(pr, py))
		var wt_l: float = eval_num(pd.get("wall_t", 0.0), 0.0, scope, sub_rng, 0.0, 2.0)
		var eff_min_d: float = minf(max_r_seen * 2.0, maxf(max_y_seen - min_y_seen, 0.0))
		if wt_l > 0.0:
			eff_min_d = minf(eff_min_d, wt_l)
		rec_list.append({"kind": "lathe", "min_dim": eff_min_d, "ramp": rmp})
		if guard and wt_l > 0.0 and wt_l < PIXEL_M:
			wt_l = PIXEL_M
		add_lathe(
			ctx,
			prof_pts,
			world_pos,
			world_rot_deg,
			rmp,
			clampi(int(round(eval_num(pd.get("sides", 10), 10.0, scope, sub_rng, 4.0, 24.0))), 4, 24),
			wt_l,
			eval_bool(pd.get("open_top", wt_l > 0.0), wt_l > 0.0, scope, sub_rng),
			eval_bool(pd.get("open_bottom", false), false, scope, sub_rng),
			eval_str(pd.get("inner_ramp", ""), "", scope, sub_rng),
			slot_k,
			step_c
		)
		state["emitted"] = int(state["emitted"]) + 1

	elif kind == "arch":
		var sp_a: float = eval_num(pd.get("span", 1.20), 1.20, scope, sub_rng, 0.16, 16.0)
		var rs_a: float = eval_num(pd.get("rise", pd.get("arch_height", sp_a * 0.5)), sp_a * 0.5, scope, sub_rng, 0.08, 12.0)
		var dp_a: float = eval_num(pd.get("depth", 0.32), 0.32, scope, sub_rng, 0.03, 8.0)
		var rt_a: float = eval_num(pd.get("radial_t", pd.get("thickness", 0.18)), 0.18, scope, sub_rng, 0.02, 4.0)
		rec_list.append({"kind": "arch", "min_dim": minf(dp_a, rt_a), "ramp": rmp})
		if guard:
			dp_a = maxf(dp_a, PIXEL_M)
			rt_a = maxf(rt_a, PIXEL_M)
		add_arch(
			ctx,
			sp_a,
			rs_a,
			dp_a,
			rt_a,
			world_pos,
			world_rot_deg,
			rmp,
			clampi(int(round(eval_num(pd.get("segments", 10), 10.0, scope, sub_rng, 4.0, 28.0))), 4, 28),
			eval_num(pd.get("start_deg", 0.0), 0.0, scope, sub_rng, -360.0, 360.0),
			eval_num(pd.get("end_deg", 180.0), 180.0, scope, sub_rng, -360.0, 720.0),
			eval_bool(pd.get("keystone", false), false, scope, sub_rng),
			eval_str(pd.get("keystone_ramp", ""), "", scope, sub_rng),
			slot_k,
			step_c
		)
		state["has_hollow_or_arch"] = true
		if not bool(pd.get("no_collider", false)):
			# 拱顶三段式高空门楣碰撞盒: 保留下方整片拱门净空供角色与寻路网格自由穿行!
			var crown_sz: Vector3 = Vector3(sp_a * 0.56, rt_a + 0.06, dp_a)
			var crown_c: Vector3 = world_pos + world_basis * Vector3(0.0, rs_a - rt_a * 0.45, 0.0)
			(state["auto_colliders"] as Array).append({"size": crown_sz, "center": crown_c, "rot_deg": world_rot_deg, "layers": 1, "priority": 3})
			for s_side in [-1.0, 1.0]:
				var h_c: Vector3 = world_pos + world_basis * Vector3(s_side * (sp_a * 0.5 - rt_a * 0.55), rs_a * 0.36, 0.0)
				var h_sz: Vector3 = Vector3(rt_a * 1.25, rs_a * 0.68, dp_a)
				(state["auto_colliders"] as Array).append({"size": h_sz, "center": h_c, "rot_deg": world_rot_deg, "layers": 1, "priority": 3})
		state["emitted"] = int(state["emitted"]) + 1

	elif kind in ["curved_tube", "bent_tube", "bezier_tube"]:
		var cp0: Vector3 = parent_xf * eval_vec3(pd.get("p0", [-0.3, 0.0, 0.0]), Vector3(-0.3, 0.0, 0.0), scope, sub_rng, -20.0, 20.0)
		var cpc: Vector3 = parent_xf * eval_vec3(pd.get("p_ctrl", pd.get("ctrl", [0.0, 0.4, 0.0])), Vector3(0.0, 0.4, 0.0), scope, sub_rng, -20.0, 20.0)
		var cp1: Vector3 = parent_xf * eval_vec3(pd.get("p1", [0.3, 0.0, 0.0]), Vector3(0.3, 0.0, 0.0), scope, sub_rng, -20.0, 20.0)
		var def_tr: float = eval_num(pd.get("radius", 0.045), 0.045, scope, sub_rng, 0.008, 4.0)
		var tr0: float = eval_num(pd.get("r0", def_tr), def_tr, scope, sub_rng, 0.008, 4.0)
		var tr1: float = eval_num(pd.get("r1", def_tr), def_tr, scope, sub_rng, 0.008, 4.0)
		rec_list.append({"kind": "curved_tube", "min_dim": minf(tr0, tr1) * 2.0, "ramp": rmp})
		if guard:
			tr0 = maxf(tr0, PIXEL_M * 0.5)
			tr1 = maxf(tr1, PIXEL_M * 0.5)
		add_curved_tube(
			ctx,
			cp0,
			cpc,
			cp1,
			tr0,
			tr1,
			rmp,
			clampi(int(round(eval_num(pd.get("sides", 6), 6.0, scope, sub_rng, 4.0, 14.0))), 4, 14),
			clampi(int(round(eval_num(pd.get("segments", 8), 8.0, scope, sub_rng, 3.0, 24.0))), 3, 24),
			eval_bool(pd.get("cap_ends", true), true, scope, sub_rng),
			slot_k,
			step_c
		)
		state["emitted"] = int(state["emitted"]) + 1

	elif kind in ["wedge", "gable", "prism"]:
		var raw_wsz: Vector3 = eval_vec3(pd.get("size", [0.8, 0.4, 0.8]), Vector3(0.8, 0.4, 0.8), scope, sub_rng, 0.02, 16.0)
		rec_list.append({"kind": kind, "min_dim": minf(raw_wsz.x, minf(raw_wsz.y, raw_wsz.z)), "ramp": rmp})
		var wsz: Vector3 = Vector3(maxf(raw_wsz.x, min_dim_floor), maxf(raw_wsz.y, min_dim_floor), maxf(raw_wsz.z, min_dim_floor))
		var is_g: bool = (kind == "gable") or (eval_str(pd.get("mode", ""), "", scope, sub_rng) == "gable")
		add_wedge_or_gable(
			ctx,
			wsz,
			world_pos,
			world_rot_deg,
			rmp,
			is_g,
			eval_str(pd.get("slope_dir", "+z"), "+z", scope, sub_rng),
			eval_num(pd.get("top_ratio", 0.0), 0.0, scope, sub_rng, 0.0, 0.90),
			eval_str(pd.get("ridge_axis", "x"), "x", scope, sub_rng),
			slot_k,
			step_c
		)
		if not bool(pd.get("no_collider", false)):
			(state["auto_colliders"] as Array).append({"size": wsz, "center": world_pos, "rot_deg": world_rot_deg, "layers": 1, "priority": 2})
		var tr_w: float = eval_num(pd.get("top_ratio", 0.0), 0.0, scope, sub_rng, 0.0, 0.90)
		if bool(state.get("is_surface_host", false)) and not is_g and tr_w >= 0.22 and wsz.x >= 0.32 and wsz.z * tr_w >= 0.16:
			(state["auto_surface_planes"] as Array).append({
				"y": world_pos.y + wsz.y * 0.5,
				"min_x": world_pos.x - wsz.x * 0.46,
				"max_x": world_pos.x + wsz.x * 0.46,
				"min_z": world_pos.z - wsz.z * 0.46,
				"max_z": world_pos.z - wsz.z * 0.5 + wsz.z * tr_w * 0.92
			})
		state["emitted"] = int(state["emitted"]) + 1

	elif kind in ["hollow_box", "niche", "container", "tray"]:
		var raw_hsz: Vector3 = eval_vec3(pd.get("size", [0.8, 0.5, 0.6]), Vector3(0.8, 0.5, 0.6), scope, sub_rng, 0.08, 16.0)
		var wt_h: float = eval_num(pd.get("wall_t", 0.07), 0.07, scope, sub_rng, 0.015, 2.0)
		var ft_h: float = eval_num(pd.get("floor_t", wt_h), wt_h, scope, sub_rng, 0.015, 2.0)
		rec_list.append({"kind": "hollow_box", "min_dim": minf(wt_h, ft_h), "ramp": rmp})
		if guard:
			wt_h = maxf(wt_h, PIXEL_M)
			ft_h = maxf(ft_h, PIXEL_M)
		var open_f_s: String = eval_str(pd.get("open_face", "+y"), "+y", scope, sub_rng)
		add_hollow_box(
			ctx,
			raw_hsz,
			world_pos,
			world_rot_deg,
			rmp,
			wt_h,
			ft_h,
			open_f_s,
			eval_num(pd.get("bevel", 0.016), 0.016, scope, sub_rng, 0.0, 0.25),
			eval_str(pd.get("inner_ramp", ""), "", scope, sub_rng),
			slot_k,
			step_c
		)
		state["has_hollow_or_arch"] = true
		if not bool(pd.get("no_collider", false)):
			_record_hollow_box_colliders_and_planes(state, raw_hsz, world_pos, world_rot_deg, world_basis, wt_h, ft_h, open_f_s)
		state["emitted"] = int(state["emitted"]) + 1

	elif kind == "prism_xy":
		var pts_raw: Variant = pd.get("pts", [])
		if pts_raw is Array and (pts_raw as Array).size() >= 3:
			var zb_v: float = eval_num(pd.get("z0", -0.5), -0.5, scope, sub_rng, -20.0, 20.0)
			var zf_v: float = eval_num(pd.get("z1", 0.5), 0.5, scope, sub_rng, -20.0, 20.0)
			var pts_eval: Array = []
			var min_x := 999.0
			var max_x := -999.0
			var min_y := 999.0
			var max_y := -999.0
			for pv in (pts_raw as Array):
				if pv is Array and (pv as Array).size() >= 2:
					var pa := pv as Array
					var px := eval_num(pa[0], 0.0, scope, sub_rng, -20.0, 20.0)
					var py := eval_num(pa[1], 0.0, scope, sub_rng, -20.0, 20.0)
					pts_eval.append(Vector2(px, py))
					min_x = minf(min_x, px)
					max_x = maxf(max_x, px)
					min_y = minf(min_y, py)
					max_y = maxf(max_y, py)
			if pts_eval.size() >= 3:
				var span_z := absf(zf_v - zb_v)
				rec_list.append({"kind": "prism_xy", "min_dim": minf(max_x - min_x, minf(max_y - min_y, span_z)), "ramp": rmp})
				ctx.add_prism_xy(pts_eval, zb_v, zf_v, rmp, slot_k, step_c)
				if not bool(pd.get("no_collider", false)):
					var c_sz := Vector3(maxf(max_x - min_x, 0.08), maxf(max_y - min_y, 0.08), maxf(span_z, 0.08))
					var c_ctr := Vector3((min_x + max_x) * 0.5, (min_y + max_y) * 0.5, (zb_v + zf_v) * 0.5)
					(state["auto_colliders"] as Array).append({"size": c_sz, "center": c_ctr, "rot_deg": Vector3.ZERO, "layers": 1, "priority": 2})
				state["emitted"] = int(state["emitted"]) + 1


static func _expand_sockets(raw_sockets: Array, scope: Dictionary, ugc_seed: int) -> Array:
	var out: Array = []
	for idx in range(raw_sockets.size()):
		if out.size() >= 16:
			break
		var sv: Variant = raw_sockets[idx]
		if not (sv is Dictionary):
			continue
		var sd: Dictionary = sv
		var srng: RandomNumberGenerator = _make_sub_rng(ugc_seed, 7001 + idx * 31)
		if sd.has("when") and not eval_bool(sd["when"], true, scope, srng):
			continue
		if sd.has("repeat_linear") and sd["repeat_linear"] is Dictionary:
			var rep: Dictionary = sd["repeat_linear"]
			var span_s: float = eval_num(rep.get("span", 0.0), 0.0, scope, srng, -20.0, 20.0)
			var cnt_s: int = 1
			if rep.has("count"):
				cnt_s = clampi(int(round(eval_num(rep["count"], 1.0, scope, srng, 0.0, 12.0))), 0, 12)
			elif rep.has("spacing_m"):
				var sp_s: float = maxf(0.25, eval_num(rep["spacing_m"], 0.6, scope, srng, 0.2, 6.0))
				cnt_s = clampi(int(round(absf(span_s) / sp_s)) + 1, 1, 12)
			var var_as: String = String(rep.get("as", "sx"))
			for i in range(cnt_s):
				var t: float = 0.5 if cnt_s == 1 else float(i) / float(cnt_s - 1)
				var c_scope: Dictionary = scope.duplicate(false)
				c_scope["i"] = i
				c_scope["count"] = cnt_s
				c_scope["t"] = t
				c_scope[var_as] = 0.0 if cnt_s == 1 else lerpf(-span_s * 0.5, span_s * 0.5, t)
				var off_v: Vector3 = eval_vec3(sd.get("offset", [0.0, 0.48, 0.08]), Vector3(0.0, 0.48, 0.08), c_scope, srng, -12.0, 12.0)
				out.append({
					"type": eval_str(sd.get("type", "seat"), "seat", c_scope, srng),
					"offset": [snappedf(off_v.x, 0.001), snappedf(off_v.y, 0.001), snappedf(off_v.z, 0.001)],
					"facing_deg": snappedf(eval_num(sd.get("facing_deg", 0.0), 0.0, c_scope, srng, -360.0, 360.0), 0.1)
				})
		else:
			var off_single: Vector3 = eval_vec3(sd.get("offset", [0.0, 0.48, 0.08]), Vector3(0.0, 0.48, 0.08), scope, srng, -12.0, 12.0)
			out.append({
				"type": eval_str(sd.get("type", "seat"), "seat", scope, srng),
				"offset": [snappedf(off_single.x, 0.001), snappedf(off_single.y, 0.001), snappedf(off_single.z, 0.001)],
				"facing_deg": snappedf(eval_num(sd.get("facing_deg", 0.0), 0.0, scope, srng, -360.0, 360.0), 0.1)
			})
	return out


static func _expand_lights(raw_lights: Array, scope: Dictionary, ugc_seed: int) -> Array:
	var out: Array = []
	for idx in range(raw_lights.size()):
		if out.size() >= 3:
			break
		var lv: Variant = raw_lights[idx]
		if not (lv is Dictionary):
			continue
		var ld: Dictionary = lv
		var lrng: RandomNumberGenerator = _make_sub_rng(ugc_seed, 9001 + idx * 41)
		if ld.has("when") and not eval_bool(ld["when"], true, scope, lrng):
			continue
		var off_l: Vector3 = eval_vec3(ld.get("offset", [0.0, 1.0, 0.2]), Vector3(0.0, 1.0, 0.2), scope, lrng, -10.0, 10.0)
		out.append({
			"mode": eval_str(ld.get("mode", "night"), "night", scope, lrng),
			"color": eval_str(ld.get("color", "#FFCA72"), "#FFCA72", scope, lrng),
			"energy": snappedf(eval_num(ld.get("energy", 1.0), 1.0, scope, lrng, 0.05, 2.2), 0.01),
			"range": snappedf(eval_num(ld.get("range", 4.8), 4.8, scope, lrng, 0.8, 9.5), 0.05),
			"offset": [snappedf(off_l.x, 0.001), snappedf(off_l.y, 0.001), snappedf(off_l.z, 0.001)]
		})
	return out


static func _expand_colliders(
	ctx: RefCounted,
	raw_cols: Array,
	scope: Dictionary,
	ugc_seed: int
) -> void:
	for idx in range(raw_cols.size()):
		if ctx.collider_boxes.size() >= 16:
			break
		var cv: Variant = raw_cols[idx]
		if not (cv is Dictionary):
			continue
		var cd: Dictionary = cv
		var crng: RandomNumberGenerator = _make_sub_rng(ugc_seed, 8101 + idx * 29)
		if cd.has("when") and not eval_bool(cd["when"], true, scope, crng):
			continue
		var c_sz: Vector3 = eval_vec3(cd.get("size", [1.0, 1.0, 1.0]), Vector3.ONE, scope, crng, 0.06, 20.0)
		var c_ct: Vector3 = eval_vec3(cd.get("center", [0.0, 0.5, 0.0]), Vector3(0.0, 0.5, 0.0), scope, crng, -20.0, 20.0)
		var c_rt: Vector3 = eval_vec3(cd.get("rot_deg", [0.0, 0.0, 0.0]), Vector3.ZERO, scope, crng, -360.0, 360.0)
		var c_ly: int = int(round(eval_num(cd.get("layers", 1), 1.0, scope, crng, 1.0, 64.0)))
		ctx.add_collider_box(c_sz, c_ct, c_rt, c_ly)


static func _emit_plank_grooves_on_box(
	ctx: RefCounted,
	raw_spec: Variant,
	sz: Vector3,
	world_pos: Vector3,
	world_basis: Basis,
	base_ramp: String,
	slot_k: String,
	step_c: int,
	scope: Dictionary,
	sub_rng: RandomNumberGenerator
) -> void:
	var cnt: int = 0
	var face_s: String = "+y" if sz.y <= minf(sz.x, sz.z) else "+z"
	var axis_s: String = "x"
	var groove_r: String = base_ramp
	var groove_step: int = maxi(0, step_c - 1)
	if raw_spec is int or raw_spec is float or raw_spec is String:
		cnt = clampi(int(round(eval_num(raw_spec, 0.0, scope, sub_rng, 0.0, 14.0))), 0, 14)
	elif raw_spec is Dictionary:
		var gd: Dictionary = raw_spec
		cnt = clampi(int(round(eval_num(gd.get("count", 4), 4.0, scope, sub_rng, 0.0, 14.0))), 0, 14)
		face_s = eval_str(gd.get("face", face_s), face_s, scope, sub_rng).to_lower()
		axis_s = eval_str(gd.get("axis", axis_s), axis_s, scope, sub_rng).to_lower()
		groove_r = eval_str(gd.get("ramp", base_ramp), base_ramp, scope, sub_rng)
		groove_step = clampi(int(round(eval_num(gd.get("step_col", groove_step), float(groove_step), scope, sub_rng, 0.0, 4.0))), 0, 4)
	if cnt < 2:
		return
	var eul: Vector3 = world_basis.get_euler()
	var rot_d: Vector3 = Vector3(rad_to_deg(eul.x), rad_to_deg(eul.y), rad_to_deg(eul.z))
	var seam_w: float = PIXEL_M
	var seam_proud: float = 0.014
	if face_s == "+y":
		var span_len: float = sz.x if axis_s == "x" else sz.z
		if span_len < float(cnt) * 0.14:
			return
		for gi in range(1, cnt):
			var frac: float = -0.5 + float(gi) / float(cnt)
			var l_off: Vector3 = Vector3(frac * sz.x, sz.y * 0.5 + seam_proud * 0.4, 0.0) if axis_s == "x" else Vector3(0.0, sz.y * 0.5 + seam_proud * 0.4, frac * sz.z)
			var g_sz: Vector3 = Vector3(seam_w, seam_proud, sz.z * 0.94) if axis_s == "x" else Vector3(sz.x * 0.94, seam_proud, seam_w)
			ctx.add_box(g_sz, world_pos + world_basis * l_off, groove_r, 0.0, rot_d, slot_k, groove_step)
	else:
		var f_sign: float = -1.0 if face_s == "-z" else 1.0
		var span_f: float = sz.x if axis_s == "x" else sz.y
		if span_f < float(cnt) * 0.14:
			return
		for gi in range(1, cnt):
			var frac2: float = -0.5 + float(gi) / float(cnt)
			var l_off2: Vector3 = (
				Vector3(frac2 * sz.x, 0.0, f_sign * (sz.z * 0.5 + seam_proud * 0.4))
				if axis_s == "x"
				else Vector3(0.0, frac2 * sz.y, f_sign * (sz.z * 0.5 + seam_proud * 0.4))
			)
			var g_sz2: Vector3 = Vector3(seam_w, sz.y * 0.92, seam_proud) if axis_s == "x" else Vector3(sz.x * 0.92, seam_w, seam_proud)
			ctx.add_box(g_sz2, world_pos + world_basis * l_off2, groove_r, 0.0, rot_d, slot_k, groove_step)


static func _record_box_collider_and_plane(
	state: Dictionary,
	sz_v: Vector3,
	world_pos: Vector3,
	world_rot_deg: Vector3,
	world_basis: Basis,
	pd: Dictionary
) -> void:
	if bool(pd.get("no_collider", false)):
		return
	var max_horiz: float = maxf(sz_v.x, sz_v.z)
	var vol: float = sz_v.x * sz_v.y * sz_v.z
	var is_shelf_slab: bool = (
		absf(world_basis.y.y) > 0.92
		and sz_v.x >= 0.30
		and sz_v.z >= 0.22
		and sz_v.y <= 0.26
	)
	var is_surf_host: bool = bool(state.get("is_surface_host", false)) or bool(pd.get("is_shelf", false))
	var layers_b: int = (1 | 4) if (is_shelf_slab and is_surf_host) else 1
	if vol >= 0.0045 or max_horiz >= 0.24 or is_shelf_slab:
		var prio: int = 3 if is_shelf_slab else (2 if vol >= 0.04 else 1)
		(state["auto_colliders"] as Array).append({
			"size": sz_v,
			"center": world_pos,
			"rot_deg": world_rot_deg,
			"layers": layers_b,
			"priority": prio
		})
	if bool(state.get("is_surface_host", false)) and (is_shelf_slab or (absf(world_basis.y.y) > 0.92 and sz_v.x >= 0.32 and sz_v.z >= 0.24)):
		var hx_w: float = (absf(world_basis.x.x) * sz_v.x + absf(world_basis.z.x) * sz_v.z) * 0.48
		var hz_w: float = (absf(world_basis.x.z) * sz_v.x + absf(world_basis.z.z) * sz_v.z) * 0.48
		(state["auto_surface_planes"] as Array).append({
			"y": snappedf(world_pos.y + sz_v.y * 0.5, 0.001),
			"min_x": snappedf(world_pos.x - hx_w, 0.005),
			"max_x": snappedf(world_pos.x + hx_w, 0.005),
			"min_z": snappedf(world_pos.z - hz_w, 0.005),
			"max_z": snappedf(world_pos.z + hz_w, 0.005)
		})


static func _record_hollow_box_colliders_and_planes(
	state: Dictionary,
	sz: Vector3,
	center: Vector3,
	rot_deg: Vector3,
	b_rot: Basis,
	wall_t: float,
	floor_t: float,
	open_face: String
) -> void:
	var sx: float = maxf(sz.x, 0.14)
	var sy: float = maxf(sz.y, 0.10)
	var sz_d: float = maxf(sz.z, 0.14)
	var fk: String = open_face.strip_edges().to_lower()
	var is_surf: bool = bool(state.get("is_surface_host", false))
	var cols: Array = state["auto_colliders"]
	var planes: Array = state["auto_surface_planes"]

	if fk == "through_z" or fk == "tunnel_z":
		var wt_z: float = clampf(wall_t, 0.04, minf(sx, sy) * 0.40)
		# 顶部过梁 + 左右双柱为 Layer 1 实体；底部薄门槛标记为 Layer 4 可通行踏面，确保角色自由穿洞!
		var bot_layer: int = 4 if wt_z <= 0.32 else 1
		cols.append({"size": Vector3(sx, wt_z, sz_d), "center": center + b_rot * Vector3(0.0, -sy * 0.5 + wt_z * 0.5, 0.0), "rot_deg": rot_deg, "layers": bot_layer, "priority": 3})
		cols.append({"size": Vector3(sx, wt_z, sz_d), "center": center + b_rot * Vector3(0.0,  sy * 0.5 - wt_z * 0.5, 0.0), "rot_deg": rot_deg, "layers": 1 | (4 if is_surf else 0), "priority": 3})
		cols.append({"size": Vector3(wt_z, maxf(sy - wt_z * 2.0, 0.06), sz_d), "center": center + b_rot * Vector3(-sx * 0.5 + wt_z * 0.5, 0.0, 0.0), "rot_deg": rot_deg, "layers": 1, "priority": 3})
		cols.append({"size": Vector3(wt_z, maxf(sy - wt_z * 2.0, 0.06), sz_d), "center": center + b_rot * Vector3( sx * 0.5 - wt_z * 0.5, 0.0, 0.0), "rot_deg": rot_deg, "layers": 1, "priority": 3})
		if is_surf:
			planes.append({"y": snappedf(center.y - sy * 0.5 + wt_z, 0.001), "min_x": center.x - (sx * 0.5 - wt_z), "max_x": center.x + (sx * 0.5 - wt_z), "min_z": center.z - sz_d * 0.46, "max_z": center.z + sz_d * 0.46})
			planes.append({"y": snappedf(center.y + sy * 0.5, 0.001), "min_x": center.x - sx * 0.48, "max_x": center.x + sx * 0.48, "min_z": center.z - sz_d * 0.48, "max_z": center.z + sz_d * 0.48})
		return

	var orient_rot: Basis = Basis.IDENTITY
	var loc_sz: Vector3 = Vector3(sx, sy, sz_d)
	match fk:
		"-y":
			orient_rot = Basis(Vector3(1, 0, 0), PI)
		"+z", "front":
			orient_rot = Basis(Vector3(1, 0, 0), PI * 0.5)
			loc_sz = Vector3(sx, sz_d, sy)
		"-z", "back":
			orient_rot = Basis(Vector3(1, 0, 0), -PI * 0.5)
			loc_sz = Vector3(sx, sz_d, sy)
		"+x", "right":
			orient_rot = Basis(Vector3(0, 0, 1), -PI * 0.5)
			loc_sz = Vector3(sy, sx, sz_d)
		"-x", "left":
			orient_rot = Basis(Vector3(0, 0, 1), PI * 0.5)
			loc_sz = Vector3(sy, sx, sz_d)

	var total_rot: Basis = b_rot * orient_rot
	var teul: Vector3 = total_rot.get_euler()
	var trot_d: Vector3 = Vector3(rad_to_deg(teul.x), rad_to_deg(teul.y), rad_to_deg(teul.z))
	var lx: float = loc_sz.x
	var ly: float = loc_sz.y
	var lz: float = loc_sz.z
	var wt: float = clampf(wall_t, 0.03, minf(lx, lz) * 0.40)
	var ft: float = clampf(wt if floor_t <= 0.0 else floor_t, 0.03, ly * 0.65)
	var wall_h: float = maxf(ly - ft, 0.04)
	var wall_cy: float = -ly * 0.5 + ft + wall_h * 0.5
	var slab_layers: int = 1 | 4

	cols.append({"size": Vector3(lx, ft, lz), "center": center + total_rot * Vector3(0.0, -ly * 0.5 + ft * 0.5, 0.0), "rot_deg": trot_d, "layers": slab_layers, "priority": 3})
	cols.append({"size": Vector3(lx, wall_h, wt), "center": center + total_rot * Vector3(0.0, wall_cy,  lz * 0.5 - wt * 0.5), "rot_deg": trot_d, "layers": slab_layers, "priority": 3})
	cols.append({"size": Vector3(lx, wall_h, wt), "center": center + total_rot * Vector3(0.0, wall_cy, -lz * 0.5 + wt * 0.5), "rot_deg": trot_d, "layers": slab_layers, "priority": 3})
	var in_z: float = maxf(lz - wt * 2.0, 0.04)
	cols.append({"size": Vector3(wt, wall_h, in_z), "center": center + total_rot * Vector3(-lx * 0.5 + wt * 0.5, wall_cy, 0.0), "rot_deg": trot_d, "layers": 1, "priority": 3})
	cols.append({"size": Vector3(wt, wall_h, in_z), "center": center + total_rot * Vector3( lx * 0.5 - wt * 0.5, wall_cy, 0.0), "rot_deg": trot_d, "layers": 1, "priority": 3})

	# 记录凹腔内底台面与柜顶台面，支持往敞口壁龛内部及顶面双层摆物!
	if is_surf and (fk in ["+y", "+z", "front", "-z", "back", "+x", "right", "-x", "left"]):
		if fk == "+y":
			planes.append({
				"y": snappedf(center.y - sy * 0.5 + ft + 0.018, 0.001),
				"min_x": snappedf(center.x - (sx * 0.5 - wt), 0.005),
				"max_x": snappedf(center.x + (sx * 0.5 - wt), 0.005),
				"min_z": snappedf(center.z - (sz_d * 0.5 - wt), 0.005),
				"max_z": snappedf(center.z + (sz_d * 0.5 - wt), 0.005)
			})
		else:
			planes.append({
				"y": snappedf(center.y - sy * 0.5 + wt + 0.018, 0.001),
				"min_x": snappedf(center.x - (sx * 0.5 - wt), 0.005),
				"max_x": snappedf(center.x + (sx * 0.5 - wt), 0.005),
				"min_z": snappedf(center.z - (sz_d * 0.5 - ft * 0.5), 0.005),
				"max_z": snappedf(center.z + (sz_d * 0.5 - 0.04), 0.005)
			})
			planes.append({
				"y": snappedf(center.y + sy * 0.5, 0.001),
				"min_x": snappedf(center.x - sx * 0.48, 0.005),
				"max_x": snappedf(center.x + sx * 0.48, 0.005),
				"min_z": snappedf(center.z - sz_d * 0.48, 0.005),
				"max_z": snappedf(center.z + sz_d * 0.48, 0.005)
			})


static func _finalize_auto_compound_colliders(
	ctx: RefCounted,
	state: Dictionary,
	eval_sockets: Array,
	is_surf_host: bool
) -> void:
	var raw_auto: Array = state.get("auto_colliders", [])
	if raw_auto.size() <= 1 and not bool(state.get("has_hollow_or_arch", false)):
		return
	var aabb_sz: Vector3 = ctx.max_v - ctx.min_v
	var aabb_vol: float = maxf(aabb_sz.x * aabb_sz.y * aabb_sz.z, 0.001)
	var sum_vol: float = 0.0
	for c_v in raw_auto:
		var csz: Vector3 = (c_v as Dictionary)["size"]
		sum_vol += csz.x * csz.y * csz.z

	var has_seats: bool = false
	var seat_pts: Array[Vector3] = []
	for sk_v in eval_sockets:
		if sk_v is Dictionary and String((sk_v as Dictionary).get("type", "")) == "seat":
			has_seats = true
			var oa: Array = (sk_v as Dictionary).get("offset", [0, 0.5, 0])
			seat_pts.append(Vector3(float(oa[0]), float(oa[1]), float(oa[2])))

	# 若既无门洞凹腔/坐席/台面分层，又填满了外包盒 >84% 体积，则保持单 AABB 最优性能!
	var need_compound: bool = (
		bool(state.get("has_hollow_or_arch", false))
		or has_seats
		or is_surf_host
		or (sum_vol < aabb_vol * 0.84)
	)
	if not need_compound:
		return

	# 按结构优先级与体积降序挑选最多 14 个互不冗余包络的碰撞子盒
	var candidates: Array = raw_auto.duplicate()
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var pa: int = int(a.get("priority", 1))
		var pb: int = int(b.get("priority", 1))
		if pa != pb:
			return pa > pb
		var sa: Vector3 = a["size"]
		var sb2: Vector3 = b["size"]
		return (sa.x * sa.y * sa.z) > (sb2.x * sb2.y * sb2.z)
	)

	var chosen: Array[Dictionary] = []
	for cand_v in candidates:
		if chosen.size() >= 14:
			break
		var cd: Dictionary = cand_v
		var c_sz: Vector3 = cd["size"]
		var c_ct: Vector3 = cd["center"]

		# 坐席净空保护: 跳过直接横亘在坐垫上方躯干空腔 (y > seat.y + 0.06 且水平距离 < 0.18m) 的细碎碰撞块
		var blocks_seat: bool = false
		for sp in seat_pts:
			if c_ct.y - c_sz.y * 0.5 > sp.y + 0.04 and Vector2(c_ct.x - sp.x, c_ct.z - sp.z).length() < 0.16 and c_sz.z < 0.35:
				blocks_seat = true
				break
		if blocks_seat:
			continue

		# 剔除已被更大轴对齐结构盒 >85% 包含的内部小盒
		var redundant: bool = false
		var c_rot: Vector3 = cd["rot_deg"]
		if c_rot.length_squared() < 1.0:
			for ex in chosen:
				if (ex["rot_deg"] as Vector3).length_squared() < 1.0:
					var e_ct: Vector3 = ex["center"]
					var e_sz: Vector3 = ex["size"]
					if (
						absf(c_ct.x - e_ct.x) + c_sz.x * 0.42 <= e_sz.x * 0.5
						and absf(c_ct.y - e_ct.y) + c_sz.y * 0.42 <= e_sz.y * 0.5
						and absf(c_ct.z - e_ct.z) + c_sz.z * 0.42 <= e_sz.z * 0.5
					):
						redundant = true
						break
		if redundant:
			continue

		chosen.append(cd)
		ctx.add_collider_box(c_sz, c_ct, c_rot, int(cd.get("layers", 1)))


static func _finalize_surface_planes(
	ctx: RefCounted,
	raw_explicit: Array,
	auto_planes: Array,
	scope: Dictionary,
	ugc_seed: int,
	is_surf_host: bool
) -> Array:
	var merged: Array = []
	for idx in range(raw_explicit.size()):
		var pv: Variant = raw_explicit[idx]
		if not (pv is Dictionary):
			continue
		var pd: Dictionary = pv
		var srng: RandomNumberGenerator = _make_sub_rng(ugc_seed, 6101 + idx * 19)
		if pd.has("when") and not eval_bool(pd["when"], true, scope, srng):
			continue
		merged.append({
			"id": eval_str(pd.get("id", "plane_%d" % idx), "plane_%d" % idx, scope, srng),
			"y": snappedf(eval_num(pd.get("y", 0.75), 0.75, scope, srng, 0.02, 8.0), 0.001),
			"min_x": snappedf(eval_num(pd.get("min_x", -0.4), -0.4, scope, srng, -10.0, 10.0), 0.005),
			"max_x": snappedf(eval_num(pd.get("max_x",  0.4),  0.4, scope, srng, -10.0, 10.0), 0.005),
			"min_z": snappedf(eval_num(pd.get("min_z", -0.3), -0.3, scope, srng, -10.0, 10.0), 0.005),
			"max_z": snappedf(eval_num(pd.get("max_z",  0.3),  0.3, scope, srng, -10.0, 10.0), 0.005)
		})

	if merged.is_empty() and is_surf_host:
		for ap_v in auto_planes:
			if ap_v is Dictionary:
				merged.append((ap_v as Dictionary).duplicate(true))

	if merged.is_empty() and is_surf_host and ctx.min_v.x <= ctx.max_v.x:
		merged.append({
			"y": snappedf(ctx.max_v.y, 0.001),
			"min_x": snappedf(ctx.min_v.x * 0.92, 0.005),
			"max_x": snappedf(ctx.max_v.x * 0.92, 0.005),
			"min_z": snappedf(ctx.min_v.z * 0.92, 0.005),
			"max_z": snappedf(ctx.max_v.z * 0.92, 0.005)
		})

	# 按高度升序聚类去重 (合并高差 <= 0.045m 且水平高度重叠的相邻板面)
	merged.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a.get("y", 0.0)) < float(b.get("y", 0.0))
	)
	var clean_out: Array = []
	for mp_v in merged:
		var mp: Dictionary = mp_v
		if float(mp["max_x"]) - float(mp["min_x"]) < 0.16 or float(mp["max_z"]) - float(mp["min_z"]) < 0.14:
			continue
		var merged_into_prev: bool = false
		for ci in range(clean_out.size()):
			var ex_p: Dictionary = clean_out[ci]
			if absf(float(ex_p["y"]) - float(mp["y"])) <= 0.045:
				ex_p["y"] = snappedf(maxf(float(ex_p["y"]), float(mp["y"])), 0.001)
				ex_p["min_x"] = minf(float(ex_p["min_x"]), float(mp["min_x"]))
				ex_p["max_x"] = maxf(float(ex_p["max_x"]), float(mp["max_x"]))
				ex_p["min_z"] = minf(float(ex_p["min_z"]), float(mp["min_z"]))
				ex_p["max_z"] = maxf(float(ex_p["max_z"]), float(mp["max_z"]))
				clean_out[ci] = ex_p
				merged_into_prev = true
				break
		if not merged_into_prev and clean_out.size() < 8:
			mp["id"] = String(mp.get("id", "tier_%d" % clean_out.size()))
			clean_out.append(mp)
	for fi in range(clean_out.size()):
		if not (clean_out[fi] as Dictionary).has("id") or String((clean_out[fi] as Dictionary)["id"]).begins_with("tier_"):
			(clean_out[fi] as Dictionary)["id"] = "tier_%d" % fi
	return clean_out


# ==============================================================================
# 6. 1.0m = 16.0px (1px = 0.0625m) 像素可读性审计器 (Sub-pixel Noise Linter)
# ==============================================================================
static func lint_blueprint(
	builder_cls: Variant,
	catalog: ValleyCatalog,
	bp: Dictionary,
	ugc_seed: int = -1,
	override_params: Dictionary = {}
) -> Dictionary:
	var errors: Array[String] = []
	var subpixel_warnings: Array[String] = []
	var ramp_warnings: Array[String] = []

	var bid: String = String(bp.get("id", "")).strip_edges()
	if bid.is_empty():
		errors.append("Missing non-empty blueprint 'id'")

	var seed_use: int = ugc_seed if ugc_seed > 0 else int(bp.get("default_seed", 101))
	var eff_p: Dictionary = resolve_effective_params(bp, override_params)
	var ctx: RefCounted = builder_cls.create_build_ctx(catalog)

	var arch: String = String(bp.get("archetype", "ugc_primitive_assembly"))
	var exp_count: int = 0
	var visit_budget_exceeded: bool = false
	var is_builtin_arch: bool = (arch != "ugc_primitive_assembly") and builder_cls.BUILTIN_ARCHETYPES.has(arch)
	if not is_builtin_arch:
		var decl_res: Dictionary = build_declarative_assembly(ctx, bp, eff_p, seed_use)
		exp_count = int(decl_res["emitted_count"])
		visit_budget_exceeded = bool(decl_res.get("visit_budget_exceeded", false))
		if visit_budget_exceeded:
			errors.append("Expanded visit budget exceeded (>512)")
		var recs: Array = decl_res["expanded_records"]
		for ri in range(recs.size()):
			var rd: Dictionary = recs[ri]
			var md: float = float(rd.get("min_dim", 0.1))
			if md < PIXEL_M - 1e-4:
				if subpixel_warnings.size() < 16:
					subpixel_warnings.append(
						"prim[%d] (%s): min_thickness=%.3fm (%.2fpx < 1.0px @ 0.0625m) — risks sub-pixel flicker or 1px outline swallow" % [
							ri, String(rd.get("kind", "")), md, md / PIXEL_M
						]
					)
			var rname: String = String(rd.get("ramp", ""))
			if catalog != null and not catalog.ramp_rows.has(rname) and not ramp_warnings.has(rname):
				ramp_warnings.append(rname)
	else:
		var pkg_b: Dictionary = builder_cls.build_ugc_package(catalog, bp, seed_use, override_params)
		var m_b: ArrayMesh = pkg_b.get("mesh", null)
		var tri_b: int = _count_mesh_triangles(m_b)
		var aabb_b: Dictionary = pkg_b.get("aabb", {})
		var sz_b: Array = aabb_b.get("size", [1.0, 1.0, 1.0])
		return {
			"ok": errors.is_empty(),
			"id": bid,
			"archetype": arch,
			"pixel_scale_m_per_px": PIXEL_M,
			"triangle_count": tri_b,
			"aabb": aabb_b,
			"projected_game_px": [snappedf(float(sz_b[0]) / PIXEL_M, 0.1), snappedf(float(sz_b[1]) / PIXEL_M, 0.1)],
			"editable_params": extract_editable_param_specs(bp),
			"subpixel_warnings": subpixel_warnings,
			"unknown_ramps": ramp_warnings,
			"errors": errors
		}

	var total_verts: int = int(ctx.counts["palette"]) + int(ctx.counts["glass"]) + int(ctx.counts["foliage"])
	var tri_cnt: int = int(total_verts / 3)
	if exp_count <= 0:
		errors.append("Blueprint produced 0 valid geometric primitives")

	var sz_v: Vector3 = (ctx.max_v - ctx.min_v) if ctx.min_v.x <= ctx.max_v.x else Vector3.ZERO
	var aabb_d: Dictionary = {
		"min": [snappedf(ctx.min_v.x, 0.001), snappedf(ctx.min_v.y, 0.001), snappedf(ctx.min_v.z, 0.001)],
		"max": [snappedf(ctx.max_v.x, 0.001), snappedf(ctx.max_v.y, 0.001), snappedf(ctx.max_v.z, 0.001)],
		"size": [snappedf(sz_v.x, 0.001), snappedf(sz_v.y, 0.001), snappedf(sz_v.z, 0.001)]
	} if ctx.min_v.x <= ctx.max_v.x else {}

	return {
		"ok": errors.is_empty(),
		"id": bid,
		"archetype": arch,
		"pixel_scale_m_per_px": PIXEL_M,
		"primitive_count_expanded": exp_count,
		"triangle_count": tri_cnt,
		"aabb": aabb_d,
		"projected_game_px": [snappedf(sz_v.x / PIXEL_M, 0.1), snappedf(sz_v.y / PIXEL_M, 0.1)],
		"editable_params": extract_editable_param_specs(bp),
		"subpixel_warning_count": subpixel_warnings.size(),
		"subpixel_warnings": subpixel_warnings,
		"unknown_ramps": ramp_warnings,
		"errors": errors
	}


static func _count_mesh_triangles(mesh: ArrayMesh) -> int:
	if mesh == null:
		return 0
	var total: int = 0
	for s in range(mesh.get_surface_count()):
		var arr: Array = mesh.surface_get_arrays(s)
		if arr.is_empty():
			continue
		var idx_v: Variant = arr[Mesh.ARRAY_INDEX]
		if idx_v is PackedInt32Array and not (idx_v as PackedInt32Array).is_empty():
			total += int((idx_v as PackedInt32Array).size() / 3)
		elif arr[Mesh.ARRAY_VERTEX] is PackedVector3Array:
			total += int((arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() / 3)
	return total


static var _cached_pal_rid: RID = RID()
static var _cached_pal_img: Image = null


static func _get_cached_palette_img(catalog: ValleyCatalog) -> Image:
	if catalog == null or catalog.palette_tex == null:
		return null
	var rid: RID = catalog.palette_tex.get_rid()
	if _cached_pal_img != null and not _cached_pal_img.is_empty() and rid == _cached_pal_rid:
		return _cached_pal_img
	_cached_pal_img = catalog.palette_tex.get_image()
	_cached_pal_rid = rid
	return _cached_pal_img


# ==============================================================================
# 7. 纯 CPU 32x32 等轴正交像素光栅预览器 (<0.5ms 零 GPU 阻塞，同时支持 Headless 与 Vulkan)
# ==============================================================================
static func rasterize_32x32_preview(
	builder_cls: Variant,
	catalog: ValleyCatalog,
	b_meta: Dictionary,
	ugc_seed: int = -1,
	override_params: Dictionary = {},
	remap_dict: Dictionary = {},
	yaw_deg: float = 0.0
) -> Dictionary:
	var tile_px: int = 32
	var fit_half_m: float = 1.44
	var cell_span_m: float = 4.0
	var seed_use: int = ugc_seed if ugc_seed > 0 else int(b_meta.get("default_seed", 101))
	var pkg: Dictionary = builder_cls.build_ugc_package(catalog, b_meta, seed_use, override_params)
	var mesh: ArrayMesh = pkg.get("mesh", null)
	var aabb_d: Dictionary = pkg.get("aabb", {})
	var mn_a: Array = aabb_d.get("min", [-0.45, 0.0, -0.45])
	var mx_a: Array = aabb_d.get("max", [0.45, 0.9, 0.45])
	var mn_v: Vector3 = Vector3(float(mn_a[0]), float(mn_a[1]), float(mn_a[2]))
	var mx_v: Vector3 = Vector3(float(mx_a[0]), float(mx_a[1]), float(mx_a[2]))
	var center_local: Vector3 = (mn_v + mx_v) * 0.5

	var cam_basis: Basis = Basis.from_euler(Vector3(deg_to_rad(-30.0), deg_to_rad(32.0 + yaw_deg), 0.0))
	var hx: float = 0.08
	var hy: float = 0.08
	for ix in range(2):
		for iy in range(2):
			for iz in range(2):
				var corner: Vector3 = Vector3(
					mx_v.x if ix == 1 else mn_v.x,
					mx_v.y if iy == 1 else mn_v.y,
					mx_v.z if iz == 1 else mn_v.z
				) - center_local
				hx = maxf(hx, absf(corner.dot(cam_basis.x)))
				hy = maxf(hy, absf(corner.dot(cam_basis.y)))
	var fit_scale: float = fit_half_m / maxf(maxf(hx, hy), 0.14)
	var px_per_m: float = float(tile_px) / cell_span_m

	var pal_img: Image = _get_cached_palette_img(catalog)
	var raw_img: Image = Image.create_empty(tile_px, tile_px, false, Image.FORMAT_RGBA8)
	raw_img.fill(Color(0, 0, 0, 0))
	var zbuf: PackedFloat32Array = PackedFloat32Array()
	zbuf.resize(tile_px * tile_px)
	zbuf.fill(-99999.0)

	var sun_dir: Vector3 = Vector3(0.42, 0.72, 0.55).normalized()
	var tri_total: int = 0

	if mesh != null:
		for s_idx in range(mesh.get_surface_count()):
			var arr: Array = mesh.surface_get_arrays(s_idx)
			if arr.is_empty() or not (arr[Mesh.ARRAY_VERTEX] is PackedVector3Array):
				continue
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var norms: PackedVector3Array = arr[Mesh.ARRAY_NORMAL] if arr[Mesh.ARRAY_NORMAL] is PackedVector3Array else PackedVector3Array()
			var uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV] if arr[Mesh.ARRAY_TEX_UV] is PackedVector2Array else PackedVector2Array()
			var indices: PackedInt32Array = arr[Mesh.ARRAY_INDEX] if arr[Mesh.ARRAY_INDEX] is PackedInt32Array else PackedInt32Array()
			var has_idx: bool = not indices.is_empty()
			var t_cnt: int = int(indices.size() / 3) if has_idx else int(verts.size() / 3)
			tri_total += t_cnt

			var surf_mat: Material = mesh.surface_get_material(s_idx)
			var is_glass: bool = (surf_mat != null and "glass" in surf_mat.resource_name)

			for ti in range(t_cnt):
				var i0: int = indices[ti * 3] if has_idx else (ti * 3)
				var i1: int = indices[ti * 3 + 1] if has_idx else (ti * 3 + 1)
				var i2: int = indices[ti * 3 + 2] if has_idx else (ti * 3 + 2)

				var p0: Vector3 = (verts[i0] - center_local) * fit_scale
				var p1: Vector3 = (verts[i1] - center_local) * fit_scale
				var p2: Vector3 = (verts[i2] - center_local) * fit_scale

				var s0: Vector3 = Vector3(float(tile_px) * 0.5 + p0.dot(cam_basis.x) * px_per_m, float(tile_px) * 0.5 - p0.dot(cam_basis.y) * px_per_m, p0.dot(cam_basis.z))
				var s1: Vector3 = Vector3(float(tile_px) * 0.5 + p1.dot(cam_basis.x) * px_per_m, float(tile_px) * 0.5 - p1.dot(cam_basis.y) * px_per_m, p1.dot(cam_basis.z))
				var s2: Vector3 = Vector3(float(tile_px) * 0.5 + p2.dot(cam_basis.x) * px_per_m, float(tile_px) * 0.5 - p2.dot(cam_basis.y) * px_per_m, p2.dot(cam_basis.z))

				var n_world: Vector3 = norms[i0] if i0 < norms.size() else (p2 - p0).cross(p1 - p0).normalized()
				var ndotl: float = clampf(n_world.normalized().dot(sun_dir) * 0.5 + 0.5, 0.0, 1.0)
				var shade_col: int = 0 if is_glass else clampi(4 - int(round(ndotl * 3.4)), 0, 4)

				var uv0: Vector2 = uvs[i0] if i0 < uvs.size() else Vector2(0.5, 0.1)
				var tri_col: Color = _sample_palette_color(catalog, pal_img, uv0, shade_col, remap_dict)

				var min_px: int = maxi(1, int(floorf(minf(s0.x, minf(s1.x, s2.x)))))
				var max_px: int = mini(tile_px - 2, int(ceilf(maxf(s0.x, maxf(s1.x, s2.x)))))
				var min_py: int = maxi(1, int(floorf(minf(s0.y, minf(s1.y, s2.y)))))
				var max_py: int = mini(tile_px - 2, int(ceilf(maxf(s0.y, maxf(s1.y, s2.y)))))
				if min_px > max_px or min_py > max_py:
					continue

				var denom: float = (s1.y - s2.y) * (s0.x - s2.x) + (s2.x - s1.x) * (s0.y - s2.y)
				if absf(denom) < 1e-5:
					continue
				var inv_d: float = 1.0 / denom

				for py in range(min_py, max_py + 1):
					var fy: float = float(py) + 0.5
					for px in range(min_px, max_px + 1):
						var fx: float = float(px) + 0.5
						var w0: float = ((s1.y - s2.y) * (fx - s2.x) + (s2.x - s1.x) * (fy - s2.y)) * inv_d
						var w1: float = ((s2.y - s0.y) * (fx - s2.x) + (s0.x - s2.x) * (fy - s2.y)) * inv_d
						var w2: float = 1.0 - w0 - w1
						if w0 >= -1e-4 and w1 >= -1e-4 and w2 >= -1e-4:
							var z_val: float = w0 * s0.z + w1 * s1.z + w2 * s2.z
							var b_idx: int = py * tile_px + px
							if z_val > zbuf[b_idx]:
								zbuf[b_idx] = z_val
								raw_img.set_pixel(px, py, tri_col)

	# Measure raw rendered pixels BEFORE _finalize_32x32_icon clamps dark values (prevents S7 pure-black masking!)
	var raw_solid_px: int = 0
	var raw_pure_black_px: int = 0
	for ry in range(tile_px):
		for rx in range(tile_px):
			var rc: Color = raw_img.get_pixel(rx, ry)
			if rc.a > 0.05:
				raw_solid_px += 1
				if rc.r8 == 0 and rc.g8 == 0 and rc.b8 == 0:
					raw_pure_black_px += 1

	var final_img: Image = _finalize_32x32_icon(raw_img)
	var png_bytes: PackedByteArray = final_img.save_png_to_buffer()
	var b64_png: String = Marshalls.raw_to_base64(png_bytes)

	# 构建 16x16 字符剪影矩阵供纯文本 Coding Agent 直接视觉自检!
	var ascii_rows: Array[String] = []
	var solid_px: int = 0
	var pure_black_px: int = 0
	for y in range(tile_px):
		for x in range(tile_px):
			var c_chk: Color = final_img.get_pixel(x, y)
			if c_chk.a > 0.5:
				solid_px += 1
				if c_chk.r <= 0.01 and c_chk.g <= 0.01 and c_chk.b <= 0.01:
					pure_black_px += 1

	for gy in range(16):
		var row_s: String = ""
		for gx in range(16):
			var hits: int = 0
			var lum_sum: float = 0.0
			for dy in range(2):
				for dx in range(2):
					var pc: Color = final_img.get_pixel(gx * 2 + dx, gy * 2 + dy)
					if pc.a > 0.5:
						hits += 1
						lum_sum += pc.get_luminance()
			if hits == 0:
				row_s += "·"
			else:
				var avg_l: float = lum_sum / float(hits)
				if avg_l < 0.25:
					row_s += "#"
				elif avg_l < 0.52:
					row_s += "▓"
				elif avg_l < 0.74:
					row_s += "▒"
				else:
					row_s += "░"
		ascii_rows.append(row_s)

	return {
		"image": final_img,
		"png_base64": b64_png,
		"tile_px": tile_px,
		"solid_px": solid_px,
		"pure_black_px": pure_black_px,
		"raw_solid_px": raw_solid_px,
		"raw_pure_black_px": raw_pure_black_px,
		"triangle_count": tri_total,
		"aabb": aabb_d,
		"ascii_16x16": ascii_rows
	}


const _PREVIEW_OUTLINE_INK: Color = Color("#422A2D")


static func _finalize_32x32_icon(raw_tile: Image) -> Image:
	const TILE_PX: int = 32
	var out: Image = Image.create_empty(TILE_PX, TILE_PX, false, Image.FORMAT_RGBA8)
	var solid: PackedByteArray = PackedByteArray()
	solid.resize(TILE_PX * TILE_PX)

	for y in range(TILE_PX):
		for x in range(TILE_PX):
			if x == 0 or x == TILE_PX - 1 or y == 0 or y == TILE_PX - 1:
				solid[y * TILE_PX + x] = 0
			else:
				solid[y * TILE_PX + x] = 1 if raw_tile.get_pixel(x, y).a >= 0.42 else 0

	for y in range(TILE_PX):
		for x in range(TILE_PX):
			var idx: int = y * TILE_PX + x
			if solid[idx] == 1:
				var c: Color = raw_tile.get_pixel(x, y)
				out.set_pixel(x, y, Color(
					maxf(c.r, 0.045),
					maxf(c.g, 0.035),
					maxf(c.b, 0.032),
					1.0
				))
			else:
				var has_solid_nb: bool = (
					(x > 0 and solid[idx - 1] == 1)
					or (x + 1 < TILE_PX and solid[idx + 1] == 1)
					or (y > 0 and solid[idx - TILE_PX] == 1)
					or (y + 1 < TILE_PX and solid[idx + TILE_PX] == 1)
				)
				if has_solid_nb:
					out.set_pixel(x, y, _PREVIEW_OUTLINE_INK)
				else:
					out.set_pixel(x, y, Color(0.0, 0.0, 0.0, 0.0))
	return out


static func _sample_palette_color(
	catalog: ValleyCatalog,
	pal_img: Image,
	uv: Vector2,
	shade_col: int,
	remap_dict: Dictionary
) -> Color:
	if catalog == null or pal_img == null:
		return Color("#D6B68A")
	var row_cnt: int = maxi(1, pal_img.get_height())
	var row_idx: int = clampi(int(floorf(uv.y * float(row_cnt))), 0, row_cnt - 1)
	if not remap_dict.is_empty():
		for src_r in remap_dict.keys():
			if catalog.ramp_rows.has(src_r) and int(catalog.ramp_rows[src_r]) == row_idx:
				var dst_r: String = String(remap_dict[src_r])
				if catalog.ramp_rows.has(dst_r):
					row_idx = int(catalog.ramp_rows[dst_r])
				break
	var col_idx: int = clampi(shade_col, 0, pal_img.get_width() - 1)
	var c: Color = pal_img.get_pixel(col_idx, row_idx)
	c.a = 1.0
	return c

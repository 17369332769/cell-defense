extends RefCounted
## 细胞阵地 v5 —— 界面 / 视觉设计规范（方向 A · 显微荧光）
## 深靛蓝 / 暗紫组织背景 + 荧光染色细胞 + 玻璃质感霓虹 HUD。
## 用法：const UI := preload("res://scripts/ui_theme.gd")  或  Data.UI_THEME
##       UI.C.cyan / UI.state_colors("hover", "primary") / UI.draw_panel(self, rect, {...})
## 说明：本文件只提供「令牌 + 通用绘制函数 + 素材加载回退」，不含玩法逻辑；
##       所有绘制函数都是 static，第一个参数 ci 传调用方（ui.gd / renderer.gd 的 self）。
##       素材缺失（未生成 / 未被 Godot 导入）时 art_tex() 返回 null，调用方必须回退到现有程序化绘制。

# ── 配色令牌 ─────────────────────────────────────────────
const C := {
	# 底与组织背景
	"bg_deep": Color(0.03137, 0.04706, 0.10980, 1.0),      # #080C1C
	"bg": Color(0.04706, 0.07059, 0.18824, 1.0),           # #0C1230
	"bg_purple": Color(0.10196, 0.06275, 0.25098, 1.0),    # #1A1040 暗紫组织
	"field": Color(0.03922, 0.06667, 0.17255, 1.0),        # #0A112C 战场底
	# 玻璃面板（v20：更深邃通透的玄青光学玻璃，衬托高饱和 3D 活体荧光细胞）
	"glass": Color(0.03922, 0.06667, 0.15686, 0.88),       # rgba(10,17,40,0.88)
	"glass_deep": Color(0.02549, 0.04314, 0.11373, 0.94),  # 更深的内嵌仪表槽底
	"glass_light": Color(0.07059, 0.11373, 0.25882, 0.86), # 抬起的卡片/hover
	"glass_hi": Color(1.0, 1.0, 1.0, 0.10),                # 顶部高光线
	"glass_hi_strong": Color(1.0, 1.0, 1.0, 0.20),
	# 描边
	"border": Color(0.30980, 0.89020, 0.87843, 0.50),     # 青色描边 #4FE3E0
	"border_soft": Color(0.30980, 0.89020, 0.87843, 0.20),
	"border_strong": Color(0.30980, 0.89020, 0.87843, 0.92),
	# 强调色
	"cyan": Color(0.30980, 0.89020, 0.87843, 1.0),        # #4FE3E0 青
	"mint": Color(0.23137, 0.90980, 0.69020, 1.0),        # #3BE8B0 薄荷绿
	"gold": Color(1.0, 0.78431, 0.34118, 1.0),            # #FFC857 琥珀金
	"pink": Color(1.0, 0.36078, 0.54118, 1.0),            # #FF5C8A 品红
	"red": Color(1.0, 0.30196, 0.36863, 1.0),             # #FF4D5E 危险红
	# 文字
	"text": Color(0.91765, 0.94902, 1.0, 1.0),            # #EAF2FF
	"text_sub": Color(0.62353, 0.69020, 0.81569, 1.0),    # #9FB0D0
	"text_dim": Color(0.41961, 0.49804, 0.65098, 1.0),    # #6B7FA6
	# 阴影/遮罩
	"shadow": Color(0.0, 0.0, 0.0, 0.45),
	"overlay": Color(0.01569, 0.02745, 0.07451, 0.72),    # 过场/弹窗压暗
	"white": Color(1.0, 1.0, 1.0, 1.0),
	"black": Color(0.0, 0.0, 0.0, 1.0),
}

# ── 字号层级（全部用内置 Noto Sans SC：res://fonts/NotoSansSC.otf）──
const FONT_SIZE := {
	"title": 50,       # 主标题（44–52，带发光）
	"title_sm": 44,
	"subtitle": 19,    # 副标题（18–20）
	"panel_title": 22, # 面板标题（20–22）
	"heading": 18,     # 卡片标题/按钮大字
	"body": 16,        # 正文（15–16）
	"body_sm": 15,
	"small": 14,
	"caption": 13,     # 说明/角标（12–13）
	"micro": 12,
	"hotkey": 11,
}

# ── 间距（4/8 网格）与圆角 ──────────────────────────────
const SPACE := {"xs": 4, "sm": 8, "md": 12, "lg": 16, "xl": 20, "xxl": 24}
const RADIUS := {"sm": 8, "md": 12, "lg": 16, "pill": 18}
const ICON_BUTTON_SIZE := 36.0  # 图标按钮统一 36×36 圆角方块玻璃底
const PANEL_BORDER_W := 1

# ── 动效时序（秒） ───────────────────────────────────────
const DUR_FAST := 0.12          # 图标/按钮按下
const DUR_PANEL := 0.16         # 面板淡入/上滑 120–180ms
const DUR_HOVER := 0.10
const HOVER_LIFT := 1.5         # hover 轻微上浮像素
const PRESS_SINK := 1.5         # pressed 下沉像素
const HOVER_SCALE := 1.03       # hover 轻微放大
const PANEL_SLIDE := 10.0       # 面板上滑像素

const ART_ROOT := "res://assets/art/"
const FONT_PATH := "res://fonts/NotoSansSC.otf"
# 真粗体 FreeType 矢量加粗分级（按字号微调 variation_embolden，小字不糊笔、大字更有分量）
const FONT_EMBOLDEN_SM := 0.36    # ≤ 12px：微字/角标轻加粗，防止中文笔画粘连
const FONT_EMBOLDEN_MD := 0.50    # 13–19px：正文/按钮/HUD 数值标准粗体
const FONT_EMBOLDEN_LG := 0.60    # ≥ 20px：面板标题/结算数字加粗
const FONT_EMBOLDEN_HEAVY := 0.72 # 特粗（对应原 ol >= 2 的 Boss 警报/胜负标题）
const _FONT_VAR_CACHE_MAX := 128

static var _font_cache: Font = null
static var _font_var_cache: Dictionary = {}
static var _art_cache: Dictionary = {}


# ── 基础颜色工具 ─────────────────────────────────────────

static func a(c: Color, alpha: float) -> Color:
	return Color(c.r, c.g, c.b, c.a * alpha)


## 数值变化着色：上升绿 / 下降红 / 不变次文字色（v5 分支对比用）
static func delta_color(delta: float) -> Color:
	if delta > 0.0001:
		return C.mint
	if delta < -0.0001:
		return C.red
	return C.text_sub


## 生命/血量比例 → 颜色（高=薄荷绿 → 中=琥珀金 → 低=危险红）
static func health_color(ratio: float) -> Color:
	var r: float = clampf(ratio, 0.0, 1.0)
	if r > 0.6:
		return C.mint
	if r > 0.3:
		return C.gold
	return C.red


## 缓出曲线：给面板淡入/上滑用（t: 0..1）
static func ease_out(t: float) -> float:
	var x: float = clampf(t, 0.0, 1.0)
	return 1.0 - (1.0 - x) * (1.0 - x)


## 面板入场进度 0..1 → alpha（用于 120–180ms 淡入/上滑）
static func appear_alpha(elapsed: float, dur: float = DUR_PANEL) -> float:
	return ease_out(elapsed / maxf(dur, 0.001))


## 面板入场进度 0..1 → 垂直偏移（从下往上滑入，返回正的像素偏移）
static func appear_slide(elapsed: float, dur: float = DUR_PANEL, dist: float = PANEL_SLIDE) -> float:
	return (1.0 - ease_out(elapsed / maxf(dur, 0.001))) * dist


# ── 按钮状态 / 变体配色 ──────────────────────────────────
## state: normal / hover / pressed / disabled / selected（selected 等同 hover 但描边更亮）
## variant: default（玻璃）/ primary（薄荷绿主按钮）/ cyan / gold / danger / ghost / pink
## 返回 {bg, border, border_w, text, glow, glow_size, shadow, shadow_size, lift, scale, alpha}
static func state_colors(state: String, variant: String = "default") -> Dictionary:
	var base: Color = C.glass_light
	var border: Color = C.border_soft
	var text: Color = C.text
	var accent: Color = C.cyan
	var glow: Color = Color(0, 0, 0, 0)
	var glow_size: int = 0
	var shadow: Color = Color(0, 0, 0, 0.35)
	var shadow_size: int = 6
	var lift: float = 0.0
	var scale: float = 1.0
	var alpha: float = 1.0
	var bw: int = 1
	match variant:
		"primary":
			accent = C.mint
			base = Color(0.06667, 0.43529, 0.34902, 0.96)
			border = Color(0.46, 0.98, 0.80, 0.88)
			text = Color(0.97, 1.0, 0.99, 1.0)
			glow = a(C.mint, 0.26)
			glow_size = 14
			bw = 1
		"cyan":
			accent = C.cyan
		"gold":
			accent = C.gold
			base = Color(0.16471, 0.13333, 0.06275, 0.90)
			border = a(C.gold, 0.58)
		"danger":
			accent = C.red
			base = Color(0.21961, 0.06667, 0.10588, 0.92)
			border = a(C.red, 0.62)
		"pink":
			accent = C.pink
		"ghost":
			accent = C.cyan
			base = Color(0.05490, 0.08627, 0.20392, 0.45)
			border = C.border_soft
		_:
			accent = C.cyan
	match state:
		"hover", "selected":
			base = Color(clampf(base.r * 1.28 + 0.03, 0.0, 1.0), clampf(base.g * 1.28 + 0.03, 0.0, 1.0), clampf(base.b * 1.28 + 0.04, 0.0, 1.0), 0.94)
			border = Color(accent.r, accent.g, accent.b, 0.95 if state == "hover" else 1.0)
			glow = a(accent, 0.34 if state == "hover" else 0.46)
			glow_size = 12 if state == "hover" else 16
			lift = -HOVER_LIFT
			scale = HOVER_SCALE if state == "hover" else 1.0
			bw = 2 if variant == "primary" or state == "selected" else 1
		"pressed":
			base = Color(base.r * 0.72, base.g * 0.72, base.b * 0.74, 0.96)
			border = a(accent, 0.75)
			glow = a(accent, 0.18)
			glow_size = 6
			lift = PRESS_SINK
			scale = 0.985
			shadow_size = 2
			shadow = Color(0, 0, 0, 0.45)
		"disabled":
			base = Color(0.11765, 0.14510, 0.23529, 0.62)
			border = Color(0.49, 0.54, 0.65, 0.26)
			text = Color(0.55, 0.61, 0.72, 0.62)
			accent = Color(0.49, 0.54, 0.65, 0.5)
			glow = Color(0, 0, 0, 0)
			glow_size = 0
			shadow = Color(0, 0, 0, 0.15)
			shadow_size = 3
			alpha = 0.78
		_:
			pass
	return {
		"bg": base, "border": border, "border_w": bw, "text": text, "accent": accent,
		"glow": glow, "glow_size": glow_size, "shadow": shadow, "shadow_size": shadow_size,
		"lift": lift, "scale": scale, "alpha": alpha,
	}


# ── StyleBox 与通用绘制 ──────────────────────────────────

static var _sb_cache: Dictionary = {}
const _SB_CACHE_MAX := 256

static func make_sb(bg: Color, border: Color, radius: int = 12, border_w: int = 1, shadow_col: Color = Color(0, 0, 0, 0), shadow_size: int = 0, shadow_off: Vector2 = Vector2.ZERO) -> StyleBoxFlat:
	var key: String = "%x|%x|%d|%d|%x|%d|%d|%d" % [
		bg.to_rgba32(), border.to_rgba32(), radius, border_w,
		shadow_col.to_rgba32(), shadow_size, int(round(shadow_off.x)), int(round(shadow_off.y))
	]
	if _sb_cache.has(key):
		return _sb_cache[key]
	if _sb_cache.size() >= _SB_CACHE_MAX:
		_sb_cache.clear()
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.border_width_left = border_w
	sb.border_width_right = border_w
	sb.border_width_top = border_w
	sb.border_width_bottom = border_w
	sb.corner_radius_top_left = radius
	sb.corner_radius_top_right = radius
	sb.corner_radius_bottom_left = radius
	sb.corner_radius_bottom_right = radius
	sb.shadow_color = shadow_col
	sb.shadow_size = shadow_size
	sb.shadow_offset = shadow_off
	sb.anti_aliasing = true
	_sb_cache[key] = sb
	return sb


## 单次 4 顶点垂直渐变矩形（0 贴图、1 次绘制，营造真实光学玻璃与液态琉璃纵深）
static func draw_vgrad_rect(ci: CanvasItem, rect: Rect2, col_top: Color, col_bot: Color) -> void:
	if rect.size.x <= 1.0 or rect.size.y <= 1.0:
		return
	var pts := PackedVector2Array([
		rect.position,
		Vector2(rect.end.x, rect.position.y),
		rect.end,
		Vector2(rect.position.x, rect.end.y),
	])
	var cols := PackedColorArray([col_top, col_top, col_bot, col_bot])
	ci.draw_polygon(pts, cols)


## 精密显微目镜微折角（极克制 7px 内角刻度，绝不浮夸赛博，强化科研光学仪器质感）
static func draw_optical_corners(ci: CanvasItem, rect: Rect2, col: Color, length: float = 7.0, inset: float = 5.5) -> void:
	if rect.size.x < 120.0 or rect.size.y < 60.0 or col.a <= 0.005:
		return
	var x0: float = rect.position.x + inset
	var y0: float = rect.position.y + inset
	var x1: float = rect.end.x - inset
	var y1: float = rect.end.y - inset
	var l: float = minf(length, minf(rect.size.x, rect.size.y) * 0.12)
	var w: float = 1.2
	ci.draw_line(Vector2(x0, y0 + l), Vector2(x0, y0), col, w, true)
	ci.draw_line(Vector2(x0, y0), Vector2(x0 + l, y0), col, w, true)
	ci.draw_line(Vector2(x1 - l, y0), Vector2(x1, y0), col, w, true)
	ci.draw_line(Vector2(x1, y0), Vector2(x1, y0 + l), col, w, true)
	ci.draw_line(Vector2(x0, y1 - l), Vector2(x0, y1), col, w, true)
	ci.draw_line(Vector2(x0, y1), Vector2(x0 + l, y1), col, w, true)
	ci.draw_line(Vector2(x1 - l, y1), Vector2(x1, y1), col, w, true)
	ci.draw_line(Vector2(x1, y1 - l), Vector2(x1, y1), col, w, true)


## 统一精密显微光学玻璃面板（v20）：
## 宽柔悬浮投影 + 深邃玻璃底 + 内部垂直反光渐变 + 顶部主题柔晕 + 双层玻璃内倒角 + 微距目镜四角刻度
static func draw_panel(ci: CanvasItem, rect: Rect2, opts: Dictionary = {}) -> void:
	var radius: int = int(opts.get("radius", RADIUS["md"]))
	var level: int = int(opts.get("level", 0))
	var accent: Color = opts.get("accent", C.cyan)
	var am: float = float(opts.get("alpha", 1.0))
	var glow_on: bool = bool(opts.get("glow", true))
	var shadow_on: bool = bool(opts.get("shadow", true))
	var corners_on: bool = bool(opts.get("corners", level == 0))
	var bg: Color = C.glass
	var border: Color = Color(accent.r, accent.g, accent.b, 0.56).lerp(C.border, 0.35)
	var border_w: int = int(opts.get("border_w", PANEL_BORDER_W))
	var shadow_col: Color = Color(0.0, 0.008, 0.028, 0.58) if shadow_on else Color(0, 0, 0, 0)
	var shadow_size: int = 18 if level == 0 else (6 if level == 1 else 14)
	if level == 1:
		bg = C.glass_deep
		border = Color(accent.r, accent.g, accent.b, 0.24).lerp(C.border_soft, 0.5)
		shadow_col = Color(0.0, 0.005, 0.020, 0.32) if shadow_on else Color(0, 0, 0, 0)
	elif level == 2:
		bg = C.glass_light
		border = a(accent, 0.94)
		border_w = 2
		shadow_col = a(accent, 0.36) if glow_on else Color(0, 0, 0, 0.42)
		shadow_size = 16
	# 1) 柔和主题外晕（level 0 主浮卡/弹窗）
	if glow_on and level == 0:
		var glow_sb := make_sb(Color(0, 0, 0, 0), Color(0, 0, 0, 0), radius, 0, a(accent, 0.14 * am), 16, Vector2.ZERO)
		ci.draw_style_box(glow_sb, rect)
	# 2) 主体玻璃底 + 深邃悬浮落影
	var sb := make_sb(a(bg, am), a(border, am), radius, border_w, a(shadow_col, am), shadow_size, Vector2(0, 5 if level == 0 else 2))
	ci.draw_style_box(sb, rect)
	# 3) 内部光学纵深渐变（上微亮冷玻反光 + 主题微晕 → 下沉稳暗底）
	var pad_x: float = maxf(2.0, float(radius) * 0.42)
	var inner_w: float = rect.size.x - pad_x * 2.0
	if inner_w > 8.0 and rect.size.y > 14.0:
		var top_h: float = minf(rect.size.y * 0.48, 56.0)
		var sheen_a: float = (0.068 if level != 1 else 0.032) * am
		draw_vgrad_rect(ci, Rect2(rect.position.x + pad_x, rect.position.y + 1.5, inner_w, top_h), Color(0.76, 0.90, 1.0, sheen_a), Color(0.76, 0.90, 1.0, 0.0))
		if level != 1:
			var wash_h: float = minf(rect.size.y * 0.34, 38.0)
			draw_vgrad_rect(ci, Rect2(rect.position.x + pad_x, rect.position.y + 1.5, inner_w, wash_h), Color(accent.r, accent.g, accent.b, (0.085 if level == 2 else 0.055) * am), Color(accent.r, accent.g, accent.b, 0.0))
		var bot_h: float = minf(rect.size.y * 0.36, 44.0)
		draw_vgrad_rect(ci, Rect2(rect.position.x + pad_x, rect.end.y - bot_h - 1.5, inner_w, bot_h), Color(0.0, 0.008, 0.025, 0.0), Color(0.0, 0.008, 0.025, (0.24 if level != 1 else 0.14) * am))
	# 4) 内缩 1px 玻璃微倒角（Apple / AAA 液态暗玻核心细节）
	if rect.size.x > 20.0 and rect.size.y > 16.0:
		var bevel_r: int = maxi(2, radius - 1)
		var bevel_a: float = (0.095 if level == 2 else (0.070 if level == 0 else 0.042)) * am
		ci.draw_style_box(make_sb(Color(0, 0, 0, 0), Color(0.86, 0.95, 1.0, bevel_a), bevel_r, 1), rect.grow(-1.0))
	draw_top_highlight(ci, rect, radius, (1.05 if level == 2 else (0.90 if level == 0 else 0.50)) * am)
	# 5) 极克制显微目镜角落微刻度（仅大/中型浮卡与弹窗）
	if corners_on and rect.size.x >= 180.0 and rect.size.y >= 72.0:
		draw_optical_corners(ci, rect, Color(accent.r, accent.g, accent.b, 0.36 * am), 7.0, 6.0)


## 面板顶部高光（沿圆角内侧的一条渐隐液态白线 + 柔和镜面微亮带）
static func draw_top_highlight(ci: CanvasItem, rect: Rect2, radius: int = 12, strength: float = 1.0) -> void:
	var inset: float = 6.0
	var x0: float = rect.position.x + maxf(float(radius), inset) - 2.0
	var x1: float = rect.end.x - maxf(float(radius), inset) + 2.0
	if x1 - x0 > 12.0:
		var mid: float = (x0 + x1) * 0.5
		var half: float = (x1 - x0) * 0.5
		var col: Color = Color(0.92, 0.98, 1.0, 0.28 * strength)
		ci.draw_line(Vector2(x0, rect.position.y + 1.5), Vector2(mid - half * 0.38, rect.position.y + 1.5), a(col, 0.35), 1.1, true)
		ci.draw_line(Vector2(mid - half * 0.38, rect.position.y + 1.5), Vector2(mid, rect.position.y + 1.5), col, 1.3, true)
		ci.draw_line(Vector2(mid, rect.position.y + 1.5), Vector2(mid + half * 0.38, rect.position.y + 1.5), col, 1.3, true)
		ci.draw_line(Vector2(mid + half * 0.38, rect.position.y + 1.5), Vector2(x1, rect.position.y + 1.5), a(col, 0.35), 1.1, true)
	if rect.size.y > 16.0:
		ci.draw_line(Vector2(rect.position.x + float(radius), rect.position.y + 4.0), Vector2(rect.end.x - float(radius), rect.position.y + 4.0), Color(1, 1, 1, 0.048 * strength), 2.5, true)


## 统一立体琉璃按钮（v20：垂直液态光泽 + 内微倒角 + 底部微压暗 + 悬停柔和外泛光）
static func draw_button(ci: CanvasItem, rect: Rect2, state: String, opts: Dictionary = {}) -> Rect2:
	var variant: String = str(opts.get("variant", "default"))
	var radius: int = int(opts.get("radius", RADIUS["md"]))
	var am: float = float(opts.get("alpha", 1.0))
	var sc: Dictionary = state_colors(state, variant)
	var r: Rect2 = rect
	var lift: float = float(sc["lift"])
	if not is_zero_approx(lift):
		r.position.y += lift
	var pulse: float = float(opts.get("pulse", 0.0))  # 0..1 额外呼吸光（主按钮用）
	var glow_col: Color = sc["glow"]
	var glow_size: int = int(sc["glow_size"])
	if pulse > 0.0 and state != "disabled":
		glow_col = a(glow_col.lerp(sc["accent"], 0.5), clampf(glow_col.a + 0.22 * pulse, 0.0, 1.0))
		glow_size += int(6.0 * pulse)
	if glow_size > 0:
		var glow_sb := make_sb(Color(0, 0, 0, 0), Color(0, 0, 0, 0), radius, 0, a(glow_col, am), glow_size, Vector2(0, 2))
		ci.draw_style_box(glow_sb, r)
	var sb := make_sb(a(sc["bg"], am), a(sc["border"], am), radius, int(sc["border_w"]), a(sc["shadow"], am * (0.0 if state == "disabled" else 1.0)), int(sc["shadow_size"]) if state != "disabled" else 0, Vector2(0, 3))
	ci.draw_style_box(sb, r)
	if state != "disabled" and r.size.x > 16.0 and r.size.y > 12.0:
		var px: float = maxf(2.0, float(radius) * 0.45)
		var iw: float = r.size.x - px * 2.0
		if iw > 6.0:
			var hi_a: float = (0.16 if variant == "primary" else 0.095) * (1.25 if state == "hover" else 1.0) * am
			draw_vgrad_rect(ci, Rect2(r.position.x + px, r.position.y + 1.5, iw, r.size.y * 0.50), Color(1.0, 1.0, 1.0, hi_a), Color(1.0, 1.0, 1.0, 0.0))
			draw_vgrad_rect(ci, Rect2(r.position.x + px, r.position.y + r.size.y * 0.54, iw, r.size.y * 0.42), Color(0.0, 0.0, 0.02, 0.0), Color(0.0, 0.0, 0.02, (0.22 if variant == "primary" else 0.18) * am))
		ci.draw_style_box(make_sb(Color(0, 0, 0, 0), Color(1, 1, 1, (0.14 if variant == "primary" else 0.08) * am), maxi(2, radius - 1), 1), r.grow(-1.0))
		draw_top_highlight(ci, r, radius, (1.0 if variant == "primary" else 0.85) * am)
	return r


## 胶囊 / chip：深透玻璃底 + 垂直微光 + 描边 + 可选发光
static func draw_chip(ci: CanvasItem, rect: Rect2, accent: Color, opts: Dictionary = {}) -> void:
	var selected: bool = bool(opts.get("selected", false))
	var hovered: bool = bool(opts.get("hovered", false))
	var am: float = float(opts.get("alpha", 1.0))
	var radius: int = int(opts.get("radius", int(rect.size.y * 0.5)))
	var bg_a: float = float(opts.get("bg_alpha", 0.26 if (selected or hovered) else 0.16))
	var bd_a: float = float(opts.get("border_alpha", 0.95 if selected else (0.78 if hovered else 0.48)))
	var bg: Color = Color(accent.r * 0.28 + 0.022, accent.g * 0.28 + 0.032, accent.b * 0.28 + 0.075, minf(0.92, bg_a + 0.56))
	if bool(opts.get("glow", false)) or selected:
		var glow_sb := make_sb(Color(0, 0, 0, 0), Color(0, 0, 0, 0), radius, 0, a(accent, 0.28 * am), 10 if selected else 6, Vector2(0, 1))
		ci.draw_style_box(glow_sb, rect)
	ci.draw_style_box(make_sb(a(bg, am), a(accent, bd_a * am), radius, 1 if not selected else 2, Color(0, 0, 0, 0.28 * am), 3 if not hovered else 5, Vector2(0, 1)), rect)
	if rect.size.x > 16.0 and rect.size.y > 12.0:
		var px: float = minf(float(radius) * 0.6, rect.size.x * 0.25)
		draw_vgrad_rect(ci, Rect2(rect.position.x + px, rect.position.y + 1.0, rect.size.x - px * 2.0, rect.size.y * 0.46), Color(1, 1, 1, 0.07 * am), Color(1, 1, 1, 0.0))
	draw_top_highlight(ci, rect, radius, 0.60 * am)


## 36×36 图标按钮玻璃底（v20：立体微高光 + 内倒角）
static func draw_icon_button(ci: CanvasItem, rect: Rect2, state: String, active: bool = false, opts: Dictionary = {}) -> void:
	var accent: Color = opts.get("accent", C.cyan)
	var radius: int = int(opts.get("radius", 10))
	var am: float = float(opts.get("alpha", 1.0))
	var sc: Dictionary = state_colors("hover" if (active and state == "normal") else state, "default")
	if active and state == "normal":
		sc["bg"] = Color(accent.r * 0.24 + 0.03, accent.g * 0.24 + 0.04, accent.b * 0.24 + 0.08, 0.90)
		sc["border"] = a(accent, 0.88)
		sc["glow"] = a(accent, 0.26)
		sc["glow_size"] = 8
	var r: Rect2 = rect
	var lift: float = float(sc["lift"])
	if not is_zero_approx(lift):
		r.position.y += lift
	if state != "disabled" and int(sc["glow_size"]) > 0:
		ci.draw_style_box(make_sb(Color(0, 0, 0, 0), Color(0, 0, 0, 0), radius, 0, a(sc["glow"], am), int(sc["glow_size"]), Vector2(0, 1)), r)
	ci.draw_style_box(make_sb(a(sc["bg"], am), a(sc["border"], am), radius, int(sc["border_w"]) if active else 1, a(C.shadow, am * 0.85) if state != "disabled" else Color(0, 0, 0, 0), 5 if state != "disabled" else 0, Vector2(0, 2)), r)
	if state != "disabled":
		draw_vgrad_rect(ci, Rect2(r.position.x + 3.0, r.position.y + 1.5, r.size.x - 6.0, r.size.y * 0.46), Color(1, 1, 1, 0.09 * am), Color(1, 1, 1, 0.0))
		ci.draw_style_box(make_sb(Color(0, 0, 0, 0), Color(1, 1, 1, 0.07 * am), maxi(2, radius - 1), 1), r.grow(-1.0))
		draw_top_highlight(ci, r, radius, 0.78 * am)


## 分段控件段（难度/模式选择）：选中高亮 + hover，不画文字
static func draw_segment(ci: CanvasItem, rect: Rect2, selected: bool, hovered: bool, accent: Color = C.cyan, radius: int = 9, alpha: float = 1.0) -> void:
	if selected:
		ci.draw_style_box(make_sb(Color(0, 0, 0, 0), Color(0, 0, 0, 0), radius, 0, a(accent, 0.34), 10, Vector2(0, 1)), rect)
		var bg: Color = Color(accent.r * 0.30 + 0.03, accent.g * 0.30 + 0.04, accent.b * 0.30 + 0.08, 0.90)
		ci.draw_style_box(make_sb(bg, a(accent, 0.95), radius, 2, a(C.shadow, 0.4), 4, Vector2(0, 2)), rect)
		draw_top_highlight(ci, rect, radius, 0.9 * alpha)
	elif hovered:
		draw_style_box_simple(ci, rect, Color(accent.r, accent.g, accent.b, 0.12), a(accent, 0.45), radius, 1, alpha)
		draw_top_highlight(ci, rect, radius, 0.5)
	else:
		draw_style_box_simple(ci, rect, Color(0.05, 0.08, 0.20, 0.35), Color(0.49, 0.60, 0.78, 0.18), radius, 1, alpha)


static func draw_style_box_simple(ci: CanvasItem, rect: Rect2, bg: Color, border: Color, radius: int = 10, border_w: int = 1, alpha: float = 1.0) -> void:
	ci.draw_style_box(make_sb(a(bg, alpha), a(border, alpha), radius, border_w, Color(0, 0, 0, 0), 0, Vector2.ZERO), rect)


## 液态荧光毛细玻璃管进度条（v20：深内凹玻璃槽 + 荧光外晕 + 液面顶高光 + 前端亮珠）
static func draw_bar(ci: CanvasItem, rect: Rect2, ratio: float, fill: Color, opts: Dictionary = {}) -> void:
	var radius: int = int(opts.get("radius", int(rect.size.y * 0.5)))
	var am: float = float(opts.get("alpha", 1.0))
	var r: float = clampf(ratio, 0.0, 1.0)
	ci.draw_style_box(make_sb(Color(0.018, 0.032, 0.090, 0.94 * am), Color(0.45, 0.62, 0.82, 0.26 * am), radius, 1, Color(0, 0, 0, 0.36 * am), 3, Vector2(0, 1)), rect)
	if rect.size.x > 8.0:
		ci.draw_line(Vector2(rect.position.x + float(radius), rect.end.y - 0.8), Vector2(rect.end.x - float(radius), rect.end.y - 0.8), Color(1, 1, 1, 0.08 * am), 1.0, true)
	if r > 0.001:
		var w: float = maxf(rect.size.x * r, float(radius) * 2.0 if rect.size.x * r >= float(radius) * 2.0 else rect.size.x * r)
		var fill_rect := Rect2(rect.position.x + 1.0, rect.position.y + 1.0, maxf(w - 2.0, 1.0), rect.size.y - 2.0)
		ci.draw_style_box(make_sb(Color(0, 0, 0, 0), Color(0, 0, 0, 0), radius, 0, a(fill, 0.30 * am), 6, Vector2.ZERO), fill_rect)
		ci.draw_style_box(make_sb(a(fill, am), a(fill.lightened(0.40), 0.65 * am), radius, 0, Color(0, 0, 0, 0), 0, Vector2.ZERO), fill_rect)
		if fill_rect.size.y >= 5.0 and fill_rect.size.x > 6.0:
			ci.draw_line(Vector2(fill_rect.position.x + 2.5, fill_rect.position.y + 1.6), Vector2(fill_rect.end.x - 2.5, fill_rect.position.y + 1.6), Color(1, 1, 1, 0.44 * am), 1.2, true)
		if fill_rect.size.x > 6.0 and r < 0.995:
			ci.draw_circle(Vector2(fill_rect.end.x - 1.5, fill_rect.position.y + fill_rect.size.y * 0.5), maxf(1.8, fill_rect.size.y * 0.36), Color(1.0, 1.0, 1.0, 0.72 * am))


# ── 字体 / 文字工具 ──────────────────────────────────────

static func _base_font() -> Font:
	if _font_cache == null:
		_font_cache = load(FONT_PATH) as Font
		if _font_cache == null:
			_font_cache = ThemeDB.fallback_font
	return _font_cache


## 按字号分级返回真粗体 variation_embolden 强度（小字克制不糊、大字厚重醒目）
static func bold_embolden_for_size(size: int, heavy: bool = false) -> float:
	if heavy:
		return FONT_EMBOLDEN_HEAVY
	if size <= 12:
		return FONT_EMBOLDEN_SM
	if size < 20:
		return FONT_EMBOLDEN_MD
	return FONT_EMBOLDEN_LG


## 统一字体入口（带缓存）：常规 / 真粗体（FontVariation.variation_embolden）/ 字距变体（spacing_glyph）。
## 无参调用 UI.font() 返回基础常规字体，完全兼容旧接口。
static func font(bold: bool = false, size: int = 16, spacing: float = 0.0, heavy: bool = false) -> Font:
	var base: Font = _base_font()
	var embolden: float = bold_embolden_for_size(size, heavy) if bold else 0.0
	var sp_px: int = int(round(spacing))
	if embolden <= 0.0 and sp_px == 0:
		return base
	var key: String = "%d|%d" % [int(round(embolden * 100.0)), sp_px]
	if _font_var_cache.has(key):
		var cached: FontVariation = _font_var_cache[key]
		if cached != null and cached.base_font == base:
			return cached
	if _font_var_cache.size() >= _FONT_VAR_CACHE_MAX:
		_font_var_cache.clear()
	var fv := FontVariation.new()
	fv.base_font = base
	if embolden > 0.0:
		fv.variation_embolden = embolden
	if sp_px != 0:
		fv.spacing_glyph = sp_px
	_font_var_cache[key] = fv
	return fv


static func font_regular() -> Font:
	return _base_font()


static func font_bold(size: int = 16, heavy: bool = false) -> Font:
	return font(true, size, 0.0, heavy)


static func font_for(size: int = 16, bold: bool = false, spacing: float = 0.0, heavy: bool = false) -> Font:
	return font(bold, size, spacing, heavy)


static func clear_font_cache() -> void:
	_font_cache = null
	_font_var_cache.clear()


static func text_width(text: String, size: int, spacing: float = 0.0, bold: bool = false) -> float:
	return font(bold, size, spacing).get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


## 发光标题：阴影 + 两层青色外发光 + 真粗体亮色字面 + 顶部高光叠层。
static func draw_title(ci: CanvasItem, cx: float, baseline_y: float, text: String, size: int = 50, t: float = 0.0) -> void:
	var f: Font = font_bold(size)
	var tw: float = f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var x: float = cx - tw * 0.5
	var pulse: float = 0.5 + 0.5 * sin(t * 1.8)
	ci.draw_string(f, Vector2(x + 3.0, baseline_y + 4.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(0.0, 0.0, 0.02, 0.55))
	ci.draw_string_outline(f, Vector2(x, baseline_y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 14, Color(C.cyan.r, C.cyan.g, C.cyan.b, 0.10 + 0.05 * pulse))
	ci.draw_string_outline(f, Vector2(x, baseline_y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 6, Color(C.cyan.r, C.cyan.g, C.cyan.b, 0.26 + 0.08 * pulse))
	ci.draw_string_outline(f, Vector2(x, baseline_y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 2, Color(0.74, 0.97, 1.0, 0.55))
	ci.draw_string(f, Vector2(x, baseline_y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(0.93, 0.98, 1.0, 1.0))
	# 字面顶部冷白高光
	ci.draw_string(f, Vector2(x, baseline_y - 1.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(1.0, 1.0, 1.0, 0.16))


## 带字距的居中文字（副标题/小标签；经 FontVariation.spacing_glyph 单次绘制，保留字偶距与精确居中）
static func draw_spaced_center(ci: CanvasItem, cx: float, baseline_y: float, text: String, size: int, color: Color, spacing: float = 2.0, bold: bool = false) -> void:
	var f: Font = font(bold, size, spacing)
	var w: float = f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	ci.draw_string(f, Vector2(cx - w * 0.5, baseline_y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


## 发光文字（标题/大数字）：一层柔和描边 + 字面
static func draw_text_glow(ci: CanvasItem, pos: Vector2, text: String, size: int, color: Color, glow: Color, glow_w: int = 5, bold: bool = false) -> void:
	var f: Font = font(bold, size)
	ci.draw_string_outline(f, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, glow_w, glow)
	ci.draw_string(f, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


## 居中发光文字
static func draw_text_center_glow(ci: CanvasItem, cx: float, baseline_y: float, text: String, size: int, color: Color, glow: Color, glow_w: int = 5, bold: bool = false) -> void:
	var tw: float = text_width(text, size, 0.0, bold)
	draw_text_glow(ci, Vector2(cx - tw * 0.5, baseline_y), text, size, color, glow, glow_w, bold)


# ── 矢量小图标（线性、圆头，与 A 风格一致）──────────────────
## name: pause / play / speed / mute / sound / settings / star / arrow_up / arrow_down /
##       clock / cross / check / lock / restart / home / chevron_right
static func draw_icon(ci: CanvasItem, name: String, center: Vector2, size: float, color: Color) -> void:
	var s: float = size * 0.5
	var w: float = maxf(1.6, size * 0.10)
	match name:
		"pause":
			var bw: float = size * 0.20
			var bh: float = size * 0.62
			ci.draw_rect(Rect2(center.x - size * 0.28, center.y - bh * 0.5, bw, bh), color)
			ci.draw_rect(Rect2(center.x + size * 0.08, center.y - bh * 0.5, bw, bh), color)
		"play":
			var pts := PackedVector2Array([
				center + Vector2(-s * 0.55, -s * 0.72),
				center + Vector2(s * 0.78, 0.0),
				center + Vector2(-s * 0.55, s * 0.72),
			])
			ci.draw_colored_polygon(pts, color)
		"speed":
			for k in range(2):
				var ox: float = -s * 0.55 + float(k) * s * 0.62
				var pts2 := PackedVector2Array([
					center + Vector2(ox, -s * 0.62),
					center + Vector2(ox + s * 0.66, 0.0),
					center + Vector2(ox, s * 0.62),
				])
				ci.draw_colored_polygon(pts2, color)
		"mute", "sound":
			# 喇叭：小矩形 + 梯形
			ci.draw_rect(Rect2(center.x - s * 0.78, center.y - s * 0.26, s * 0.36, s * 0.52), color)
			var sp := PackedVector2Array([
				center + Vector2(-s * 0.44, -s * 0.28),
				center + Vector2(-s * 0.02, -s * 0.66),
				center + Vector2(-s * 0.02, s * 0.66),
				center + Vector2(-s * 0.44, s * 0.28),
			])
			ci.draw_colored_polygon(sp, color)
			if name == "mute":
				var c0: Vector2 = center + Vector2(s * 0.34, 0.0)
				var d: float = s * 0.30
				ci.draw_line(c0 + Vector2(-d, -d), c0 + Vector2(d, d), color, w, true)
				ci.draw_line(c0 + Vector2(d, -d), c0 + Vector2(-d, d), color, w, true)
			else:
				for k in range(2):
					var rr: float = s * (0.34 + 0.30 * float(k))
					ci.draw_arc(center + Vector2(-s * 0.02, 0.0), rr, -0.82, 0.82, 10, color, w, true)
		"settings":
			for k in range(3):
				var y: float = center.y + (float(k) - 1.0) * s * 0.58
				ci.draw_line(Vector2(center.x - s * 0.80, y), Vector2(center.x + s * 0.80, y), color, w, true)
				var kx: float = [-0.34, 0.28, -0.06][k] * s
				ci.draw_circle(Vector2(center.x + kx, y), maxf(2.2, s * 0.24), color)
		"star":
			ci.draw_colored_polygon(ngon_points(center, s * 0.92, 5, -PI * 0.5, 0.44), color)
		"arrow_up":
			ci.draw_line(center + Vector2(-s * 0.62, s * 0.34), center + Vector2(0, -s * 0.44), color, w + 0.6, true)
			ci.draw_line(center + Vector2(0, -s * 0.44), center + Vector2(s * 0.62, s * 0.34), color, w + 0.6, true)
		"arrow_down":
			ci.draw_line(center + Vector2(-s * 0.62, -s * 0.34), center + Vector2(0, s * 0.44), color, w + 0.6, true)
			ci.draw_line(center + Vector2(0, s * 0.44), center + Vector2(s * 0.62, -s * 0.34), color, w + 0.6, true)
		"clock":
			ci.draw_arc(center, s * 0.78, 0.0, TAU, 24, color, w, true)
			ci.draw_line(center, center + Vector2(0, -s * 0.48), color, w, true)
			ci.draw_line(center, center + Vector2(s * 0.36, s * 0.14), color, w, true)
		"cross":
			ci.draw_line(center + Vector2(-s * 0.56, -s * 0.56), center + Vector2(s * 0.56, s * 0.56), color, w + 0.4, true)
			ci.draw_line(center + Vector2(s * 0.56, -s * 0.56), center + Vector2(-s * 0.56, s * 0.56), color, w + 0.4, true)
		"check":
			ci.draw_line(center + Vector2(-s * 0.66, 0.0), center + Vector2(-s * 0.16, s * 0.48), color, w + 0.6, true)
			ci.draw_line(center + Vector2(-s * 0.16, s * 0.48), center + Vector2(s * 0.68, -s * 0.48), color, w + 0.6, true)
		"lock":
			ci.draw_style_box(make_sb(color, color, 3, 0), Rect2(center.x - s * 0.62, center.y - s * 0.08, s * 1.24, s * 0.86))
			ci.draw_arc(center + Vector2(0, -s * 0.10), s * 0.40, PI, TAU, 14, color, w + 0.6, true)
		"restart":
			ci.draw_arc(center, s * 0.72, -PI * 0.35, PI * 1.25, 22, color, w + 0.4, true)
			var tip: Vector2 = center + Vector2(s * 0.72 * cos(-PI * 0.35), s * 0.72 * sin(-PI * 0.35))
			ci.draw_colored_polygon(PackedVector2Array([tip + Vector2(-s * 0.34, -s * 0.06), tip + Vector2(s * 0.22, -s * 0.34), tip + Vector2(s * 0.20, s * 0.26)]), color)
		"home":
			ci.draw_colored_polygon(PackedVector2Array([center + Vector2(0, -s * 0.74), center + Vector2(s * 0.82, -s * 0.02), center + Vector2(-s * 0.82, -s * 0.02)]), color)
			ci.draw_rect(Rect2(center.x - s * 0.56, center.y - s * 0.06, s * 1.12, s * 0.72), color)
		"chevron_right":
			ci.draw_line(center + Vector2(-s * 0.32, -s * 0.60), center + Vector2(s * 0.36, 0.0), color, w + 0.6, true)
			ci.draw_line(center + Vector2(s * 0.36, 0.0), center + Vector2(-s * 0.32, s * 0.60), color, w + 0.6, true)
		"book":
			# 免疫手册双页书本图标
			var lx: float = center.x - s * 0.72
			var rx: float = center.x + s * 0.72
			var ty: float = center.y - s * 0.56
			var by: float = center.y + s * 0.56
			ci.draw_line(Vector2(center.x, ty + s * 0.14), Vector2(center.x, by), color, w, true)
			ci.draw_line(Vector2(lx, ty), Vector2(center.x, ty + s * 0.14), color, w, true)
			ci.draw_line(Vector2(rx, ty), Vector2(center.x, ty + s * 0.14), color, w, true)
			ci.draw_line(Vector2(lx, by - s * 0.12), Vector2(center.x, by), color, w, true)
			ci.draw_line(Vector2(rx, by - s * 0.12), Vector2(center.x, by), color, w, true)
			ci.draw_line(Vector2(lx, ty), Vector2(lx, by - s * 0.12), color, w, true)
			ci.draw_line(Vector2(rx, ty), Vector2(rx, by - s * 0.12), color, w, true)
		"crown":
			# MVP 皇冠图标
			var pts_c := PackedVector2Array([
				center + Vector2(-s * 0.76, s * 0.46),
				center + Vector2(-s * 0.84, -s * 0.34),
				center + Vector2(-s * 0.34, s * 0.06),
				center + Vector2(0.0, -s * 0.60),
				center + Vector2(s * 0.34, s * 0.06),
				center + Vector2(s * 0.84, -s * 0.34),
				center + Vector2(s * 0.76, s * 0.46),
			])
			ci.draw_colored_polygon(pts_c, color)
		_:
			ci.draw_arc(center, s * 0.64, 0.0, TAU, 18, color, w, true)


static func ngon_points(center: Vector2, radius: float, sides: int, rotation: float = 0.0, inner_ratio: float = 1.0) -> PackedVector2Array:
	var pts := PackedVector2Array()
	if inner_ratio >= 0.999:
		for i in range(sides):
			var ang: float = rotation + TAU * float(i) / float(sides)
			pts.append(center + Vector2(cos(ang), sin(ang)) * radius)
	else:
		for i in range(sides * 2):
			var ang2: float = rotation + TAU * float(i) / float(sides * 2)
			var r: float = radius if i % 2 == 0 else radius * inner_ratio
			pts.append(center + Vector2(cos(ang2), sin(ang2)) * r)
	return pts


# ── 素材路径与安全加载（缺图回退）─────────────────────────
## 素材清单（相对 assets/art/，由协调者用生图接口生成；总指挥负责 --import）
##   title_bg.jpg（1152×648，为控制 Web 体积用 jpg） / app_icon.png
##   maps/bg_{petri,vessel,marrow,lymph}.jpg（1144×484 战场背景，jpg）
##   towers/{neutrophil,macrophage,plasma,killer_t,nk,dendritic}.png（256×256 方形头像）
##   enemies/{virus,bacteria,spore,sprinter,shield,splitter,aerosol,phage,boss}.png（方形头像）
## 说明：素材分批落盘；缺失项 art_tex() 返回 null，调用方回退现有程序化绘制（不要断言素材存在）。
const ART_FILES := {
	"title_bg": "title_bg.jpg",
	"app_icon": "app_icon.png",
	"map:petri": "maps/bg_petri.jpg",
	"map:vessel": "maps/bg_vessel.jpg",
	"map:marrow": "maps/bg_marrow.jpg",
	"map:lymph": "maps/bg_lymph.jpg",
	"tower:neutrophil": "towers/neutrophil.png",
	"tower:macrophage": "towers/macrophage.png",
	"tower:plasma": "towers/plasma.png",
	"tower:killer_t": "towers/killer_t.png",
	"tower:nk": "towers/nk.png",
	"tower:dendritic": "towers/dendritic.png",
	"enemy:virus": "enemies/virus.png",
	"enemy:bacteria": "enemies/bacteria.png",
	"enemy:spore": "enemies/spore.png",
	"enemy:sprinter": "enemies/sprinter.png",
	"enemy:shield": "enemies/shield.png",
	"enemy:splitter": "enemies/splitter.png",
	"enemy:aerosol": "enemies/aerosol.png",
	"enemy:phage": "enemies/phage.png",
	"enemy:boss": "enemies/boss.png",
	"enemy:boss_aegis": "enemies/boss_aegis.png",
	"enemy:boss_brood": "enemies/boss_brood.png",
	"enemy:boss_sky_lord": "enemies/boss_sky_lord.png",
	"enemy:boss_apex": "enemies/boss_apex.png",
	# v8：Blender 3D 预渲染多帧动画序列（横向 6 帧透明 PNG）
	"tower_sheet:neutrophil": "towers/neutrophil_sheet.png",
	"tower_sheet:macrophage": "towers/macrophage_sheet.png",
	"tower_sheet:plasma": "towers/plasma_sheet.png",
	"tower_sheet:killer_t": "towers/killer_t_sheet.png",
	"tower_sheet:nk": "towers/nk_sheet.png",
	"tower_sheet:dendritic": "towers/dendritic_sheet.png",
	"enemy_sheet:virus": "enemies/virus_sheet.png",
	"enemy_sheet:bacteria": "enemies/bacteria_sheet.png",
	"enemy_sheet:spore": "enemies/spore_sheet.png",
	"enemy_sheet:sprinter": "enemies/sprinter_sheet.png",
	"enemy_sheet:shield": "enemies/shield_sheet.png",
	"enemy_sheet:splitter": "enemies/splitter_sheet.png",
	"enemy_sheet:aerosol": "enemies/aerosol_sheet.png",
	"enemy_sheet:phage": "enemies/phage_sheet.png",
	"enemy_sheet:boss": "enemies/boss_sheet.png",
	"enemy_sheet:boss_aegis": "enemies/boss_aegis_sheet.png",
	"enemy_sheet:boss_brood": "enemies/boss_brood_sheet.png",
	"enemy_sheet:boss_sky_lord": "enemies/boss_sky_lord_sheet.png",
	"enemy_sheet:boss_apex": "enemies/boss_apex_sheet.png",
	# v8：场景立体障碍物与入口/器官
	"prop:obstacle_petri": "props/obstacle_petri.png",
	"prop:obstacle_vessel": "props/obstacle_vessel.png",
	"prop:obstacle_marrow": "props/obstacle_marrow.png",
	"prop:obstacle_lymph": "props/obstacle_lymph.png",
	"prop:entry_portal": "props/entry_portal.png",
	"prop:organ_core": "props/organ_core.png",
	"prop_sheet:entry_portal": "props/entry_portal_sheet.png",
	"prop_sheet:organ_core": "props/organ_core_sheet.png",
	# v8：通用程序化光效贴图（Additive 混合用）
	"fx:glow_soft": "fx/glow_soft.png",
	"fx:ring_soft": "fx/ring_soft.png",
	"fx:noise_cloud": "fx/noise_cloud.png",
}


static func art_path(rel_or_key: String) -> String:
	var rel: String = str(ART_FILES.get(rel_or_key, rel_or_key))
	return ART_ROOT + rel


## 安全加载素材纹理：文件不存在 / 未被 --import 导入 / 类型不符 → 返回 null（调用方回退程序化绘制）。
## 结果带缓存（未导入时的 null 也会缓存，避免每帧重复尝试 load）。
static func art_tex(rel_or_key: String) -> Texture2D:
	var full: String = art_path(rel_or_key)
	if _art_cache.has(full):
		return _art_cache[full]
	var tex: Texture2D = null
	if ResourceLoader.exists(full):
		var res = load(full)
		if res is Texture2D:
			tex = res
	_art_cache[full] = tex
	return tex


static func tower_art(key: String) -> Texture2D:
	return art_tex("tower:" + key)


static func tower_sheet_art(key: String) -> Texture2D:
	return art_tex("tower_sheet:" + key)


## v9：按塔种 + 分支 + 等级（Lv.2 / Lv.3）加载专属 3D 进化 6 帧序列图；
## Lv.1 或无分支或素材缺失时自动回退至基础 tower_sheet_art(key)（再回退 tower_art(key)）。
static func tower_evo_sheet_art(type_key: String, branch_key: String = "", level: int = 1) -> Texture2D:
	if level >= 2 and branch_key != "":
		var lv: int = clampi(level, 2, 3)
		var evo_rel: String = "towers/evo/%s_%s_lv%d_sheet.png" % [type_key, branch_key, lv]
		var evo_tex: Texture2D = art_tex(evo_rel)
		if evo_tex != null:
			return evo_tex
		# 若 Lv.3 缺失则顺延回退 Lv.2 进化图
		if lv == 3:
			var lv2_tex: Texture2D = art_tex("towers/evo/%s_%s_lv2_sheet.png" % [type_key, branch_key])
			if lv2_tex != null:
				return lv2_tex
	var base_sheet: Texture2D = tower_sheet_art(type_key)
	if base_sheet != null:
		return base_sheet
	return tower_art(type_key)


static func enemy_art(kind: String) -> Texture2D:
	return art_tex("enemy:" + kind)


static func enemy_sheet_art(kind: String) -> Texture2D:
	return art_tex("enemy_sheet:" + kind)


## v10：按 Boss 变体 key（aegis / brood / sky_lord / apex）加载独立 3D 静图/序列帧；
## 变体为空或素材缺失时平滑回退至默认 boss 贴图。
static func boss_variant_art(variant_key: String) -> Texture2D:
	if variant_key != "":
		var vtex: Texture2D = art_tex("enemy:boss_" + variant_key)
		if vtex != null:
			return vtex
	return enemy_art("boss")


static func boss_variant_sheet_art(variant_key: String) -> Texture2D:
	if variant_key != "":
		var vtex: Texture2D = art_tex("enemy_sheet:boss_" + variant_key)
		if vtex != null:
			return vtex
		var vstill: Texture2D = art_tex("enemy:boss_" + variant_key)
		if vstill != null:
			return vstill
	return enemy_sheet_art("boss")


static func prop_art(key: String) -> Texture2D:
	return art_tex("prop:" + key)


static func prop_sheet_art(key: String) -> Texture2D:
	return art_tex("prop_sheet:" + key)


static func fx_art(key: String) -> Texture2D:
	return art_tex("fx:" + key)


static func map_bg_art(id_or_style: String) -> Texture2D:
	return art_tex("map:" + id_or_style)


static func title_bg_art() -> Texture2D:
	return art_tex("title_bg")


## 按横向方形拼接序列帧估算帧数（如 768x128 -> 6 帧；普通方形单帧 -> 1）
static func sheet_frame_count(tex: Texture2D) -> int:
	if tex == null:
		return 1
	var h: float = float(tex.get_height())
	if h <= 1.0:
		return 1
	return maxi(1, int(round(float(tex.get_width()) / h)))


## 绘制横向序列帧中的指定帧（支持普通单帧图回退）
static func draw_sheet_frame(ci: CanvasItem, tex: Texture2D, dest: Rect2, frame_idx: int, modulate: Color = Color.WHITE) -> void:
	if tex == null:
		return
	var n: int = sheet_frame_count(tex)
	if n <= 1:
		ci.draw_texture_rect(tex, dest, false, modulate)
		return
	var fw: float = float(tex.get_width()) / float(n)
	var fh: float = float(tex.get_height())
	var idx: int = posmod(frame_idx, n)
	var src := Rect2(fw * float(idx), 0.0, fw, fh)
	ci.draw_texture_rect_region(tex, dest, src, modulate)


## 测试/热重载用：清空素材缓存后重新按磁盘加载
static func clear_art_cache() -> void:
	_art_cache.clear()

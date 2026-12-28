extends RefCounted
## The typeface: Bahnschrift, the road sign face of Windows, with digits of equal width. Falls back to Segoe UI.

static func face(weight: int, width := 100) -> Font:
	var s := SystemFont.new()
	s.font_names = PackedStringArray(["Bahnschrift", "Segoe UI Variable Display", "Segoe UI", "Arial"])
	s.font_weight = weight
	s.font_stretch = width
	s.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	s.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
	s.hinting = TextServer.HINTING_NONE
	var v := FontVariation.new()
	v.base_font = s
	v.variation_opentype = {"wght": weight, "wdth": width}
	v.opentype_features = {"tnum": 1, "lnum": 1}
	return v


static func label(font: Font, size: int, align := HORIZONTAL_ALIGNMENT_CENTER) -> Label:
	var l := Label.new()
	var ls := LabelSettings.new()
	ls.font = font
	ls.font_size = size
	# Three dark rims, each wider and fainter, read as one soft shadow.
	ls.outline_size = maxi(4, size / 18)
	ls.outline_color = Color(0.0, 0.0, 0.03, 0.34)
	ls.stacked_outline_count = 2
	ls.set("stacked_outline_0/size", maxi(7, size / 12))
	ls.set("stacked_outline_0/color", Color(0.0, 0.0, 0.03, 0.11))
	ls.set("stacked_outline_1/size", maxi(11, size / 8))
	ls.set("stacked_outline_1/color", Color(0.0, 0.0, 0.03, 0.07))
	l.label_settings = ls
	l.horizontal_alignment = align
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## 12345 -> "12,345"
static func thousands(n: int) -> String:
	if n < 1000: return str(n)
	return "%s,%03d" % [thousands(n / 1000), n % 1000]

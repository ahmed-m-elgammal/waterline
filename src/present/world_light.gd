extends RefCounted
## The world's light, in one place.
##
## Every colour a dressed screen draws comes from here, and every colour here is derived from the
## room's authored palette (data/art/art_refs.json) plus the one rule the concept frames carry:
## cold pale light above the water, warm lantern light below it, and the same water seen from both
## sides. If a screen needs a colour that is not in here, it is a decision about the world and it
## belongs in this file where the other side can see it too.
##
## Nothing in this file reads state. It takes a palette and returns light.

static func _c(hex: String, fallback: Color) -> Color:
	if hex == "":
		return fallback
	return Color.from_string(hex, fallback)

static func world(palette: Dictionary) -> Dictionary:
	var deep := _c(str(palette.get("water_deep", "")), Color(0.043, 0.122, 0.165))
	var shallow := _c(str(palette.get("water_shallow", "")), Color(0.114, 0.290, 0.361))
	var stone_wet := _c(str(palette.get("stone_wet", "")), Color(0.184, 0.231, 0.247))
	var stone_dry := _c(str(palette.get("stone_dry", "")), Color(0.353, 0.325, 0.282))
	var brass := _c(str(palette.get("brass", "")), Color(0.659, 0.510, 0.235))
	var lamp := _c(str(palette.get("lamp", "")), Color(0.910, 0.769, 0.416))

	# Above: the sky is pale cream and warms a little at the horizon, which is what makes the
	# silhouettes read as silhouettes rather than as dark shapes on a dark ground.
	var sky_top := Color(0.957, 0.933, 0.874)
	var sky_low := Color(0.937, 0.894, 0.792)
	var haze := Color(0.816, 0.827, 0.796)

	# The far water is the sky, reflected: pale, low contrast, almost white at the horizon. The near
	# water keeps the authored deep colour, because that is what the quay stands in.
	var water_far := shallow.lerp(Color(0.831, 0.882, 0.882), 0.62)
	var water_near := deep.lerp(shallow, 0.45)
	var water_glint := Color(0.925, 0.945, 0.925)
	var water_warm := lamp.lerp(Color(1.0, 0.878, 0.639), 0.45)

	# Stone: the deck is lit from a low pale sun, so its top faces are warm-grey and everything
	# vertical falls quickly to the wet colour. The foreground goes nearly black, as in the frames.
	var stone_lit := stone_dry.lerp(Color(0.804, 0.769, 0.686), 0.55)
	var stone_mid := stone_dry.lerp(stone_wet, 0.35)
	var stone_shadow := stone_wet.darkened(0.35)
	var stone_edge := stone_dry.lerp(Color(0.91, 0.88, 0.79), 0.35)

	# Below: no sky at all. The wall keeps the wet stone's hue and loses most of its value, and the
	# only light in the room is the lamp, so everything warm below is the lamp and nothing else.
	var under_wall := stone_wet.darkened(0.42).lerp(deep, 0.35)
	var under_wall_lit := stone_wet.darkened(0.08).lerp(brass.darkened(0.2), 0.22)
	var under_floor := under_wall.darkened(0.22)
	var under_floor_wet := under_floor.lerp(shallow.darkened(0.25), 0.45)
	var under_void := Color(0.024, 0.043, 0.055)

	var ink_above := Color(0.106, 0.125, 0.137)
	var ink_below := Color(0.039, 0.055, 0.063)

	return {
		"sky_top": sky_top, "sky_low": sky_low, "haze": haze,
		"skyline_far": haze.lerp(Color(0.639, 0.698, 0.722), 0.55),
		"skyline_mid": Color(0.502, 0.576, 0.612).lerp(haze, 0.15),
		"skyline_near": Color(0.318, 0.388, 0.427),
		"water_deep": deep, "water_shallow": shallow,
		"water_far": water_far, "water_near": water_near,
		"water_glint": water_glint, "water_warm": water_warm,
		"stone_lit": stone_lit, "stone_mid": stone_mid, "stone_shadow": stone_shadow,
		"stone_edge": stone_edge, "stone_wet": stone_wet, "stone_dry": stone_dry,
		"brass": brass, "brass_dark": brass.darkened(0.45), "brass_lit": brass.lerp(Color(1, 0.93, 0.72), 0.4),
		"lamp": lamp, "lamp_core": Color(1.0, 0.925, 0.741), "lamp_halo": Color(1.0, 0.792, 0.451),
		"under_wall": under_wall, "under_wall_lit": under_wall_lit,
		"under_floor": under_floor, "under_floor_wet": under_floor_wet, "under_void": under_void,
		"ink_above": ink_above, "ink_below": ink_below,
		"glass": Color(0.706, 0.788, 0.796),
		"plant": Color(0.216, 0.290, 0.235),
	}

## The waterline is the same number on both screens: it is the same water. The surface reads it as
## the street against the quay's far edge; the under side reads it as the chamber's own surface,
## which starts at the ceiling and falls to the floor. One function, so they cannot drift.
const SURFACE_WATER_HIGH := 0.472   # lapping the deck's far edge
const SURFACE_WATER_LOW := 0.372    # the quay stands clear of it
const UNDER_WATER_HIGH := 0.262     # brim full: above the ceiling line
const UNDER_WATER_LOW := 0.902      # a film on the floor

static func surface_waterline(water: float, h: float) -> float:
	return lerpf(SURFACE_WATER_LOW, SURFACE_WATER_HIGH, clampf(water, 0.0, 1.0)) * h

static func under_waterline(water: float, h: float) -> float:
	return lerpf(UNDER_WATER_LOW, UNDER_WATER_HIGH, clampf(water, 0.0, 1.0)) * h

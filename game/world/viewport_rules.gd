extends RefCounted
class_name ViewportRules

const ENCODED_REGION_STRIDE: int = 16
const REGION_HEIGHT: int = 15
const TILE_PIXELS: int = 16
const REGION_PIXEL_HEIGHT: int = REGION_HEIGHT * TILE_PIXELS
const CAMERA_ANCHOR_Y: int = 112

static func floor_divide(value: int, divisor: int) -> int:
	if divisor <= 0:
		push_error("divisor must be positive (C# ArgumentOutOfRangeException).")
		return 0
	var quotient: int = value / divisor
	return quotient - 1 if value % divisor < 0 else quotient

static func positive_modulo(value: int, divisor: int) -> int:
	if divisor <= 0:
		push_error("divisor must be positive (C# ArgumentOutOfRangeException).")
		return 0
	var remainder: int = value % divisor
	return remainder + divisor if remainder < 0 else remainder

## Canonical logical positions use localY 0..14; row15 is storage padding.
static func is_canonical_tile_y(encoded_tile_y: int) -> bool:
	return positive_modulo(encoded_tile_y, ENCODED_REGION_STRIDE) < REGION_HEIGHT

static func encoded_tile_y_to_continuous_tile_y(encoded_tile_y: int) -> int:
	return floor_divide(encoded_tile_y, ENCODED_REGION_STRIDE) * REGION_HEIGHT \
		+ positive_modulo(encoded_tile_y, ENCODED_REGION_STRIDE)

static func continuous_tile_y_to_encoded_tile_y(continuous_tile_y: int) -> int:
	return floor_divide(continuous_tile_y, REGION_HEIGHT) * ENCODED_REGION_STRIDE \
		+ positive_modulo(continuous_tile_y, REGION_HEIGHT)

## Movement/collision callers can offset encoded Y without entering padding row15.
static func offset_tile_y(encoded_tile_y: int, walking_steps: int) -> int:
	return continuous_tile_y_to_encoded_tile_y(encoded_tile_y_to_continuous_tile_y(encoded_tile_y) + walking_steps)

static func tile_y_to_pixel_y(encoded_tile_y: int) -> int:
	return encoded_tile_y_to_continuous_tile_y(encoded_tile_y) * TILE_PIXELS

## Convert both endpoints before interpolation, including a region boundary.
static func interpolate_pixel_y(from_encoded_tile_y: int, to_encoded_tile_y: int, progress: float) -> float:
	var t: float = clampf(progress, 0.0, 1.0)
	return float(tile_y_to_pixel_y(from_encoded_tile_y)) \
		+ float(tile_y_to_pixel_y(to_encoded_tile_y) - tile_y_to_pixel_y(from_encoded_tile_y)) * t

static func camera_pixel_y(encoded_center_tile_y: int, signed_motion_pixel_offset: int = 0) -> int:
	return tile_y_to_pixel_y(encoded_center_tile_y) - CAMERA_ANCHOR_Y + signed_motion_pixel_offset

## Pass this encoded row to the existing ROM BlockAt lookup.
static func sample_encoded_tile_y(continuous_camera_pixel_y: int, screen_pixel_y: int) -> int:
	var tile: int = floor_divide(continuous_camera_pixel_y + screen_pixel_y, TILE_PIXELS)
	return continuous_tile_y_to_encoded_tile_y(tile)

static func sample_pixel_y_within_tile(continuous_camera_pixel_y: int, screen_pixel_y: int) -> int:
	return positive_modulo(continuous_camera_pixel_y + screen_pixel_y, TILE_PIXELS)

## Original D815/FC value at a settled tile; 240px PPU nametable wrap.
static func scroll_y(encoded_center_tile_y: int, signed_motion_pixel_offset: int = 0) -> int:
	return positive_modulo(camera_pixel_y(encoded_center_tile_y, signed_motion_pixel_offset), REGION_PIXEL_HEIGHT)

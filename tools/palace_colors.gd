extends RefCounted
## 0D 图页原件的色阶。柱、御座、围栏和城砖共用三个源色，按原件编号区分。
const WHITE := 0xf8f8f8
const LIGHT := 0xc55bff
const DARK := 0x6b47ff
const GROUND := 0x00882c
const PATTERN := 0x2eb878
const RED := 0xbc1900
const COPPER := 0xff49df
const RIM := 0xffc3ff
const DAIS_SHADOW := 0x92512d
const BASE := {
	WHITE: [0xf7edd6, 0xd9d5c5, 0xb8b5b1], LIGHT: [0xc1c1b5, 0x9498a1, 0x697487],
	DARK: [0x67778d, 0x43506a, 0x283449],
	GROUND: [0x406570, 0x355865, 0x2d4b59], PATTERN: [0x6c9392, 0x598183, 0x4b737b],
	RED: [0xb73237, 0x922039, 0x741a33], COPPER: [0xc64d40, 0x992736, 0x65192d],
	RIM: [0xffc573, 0xe6854d, 0xb83336],
	0xf7b400: [0xffda7e, 0xe7aa4f, 0xae602d], 0xffda9a: [0xffedbb, 0xfbd28b, 0xe59e4f],
}
const GOLD := {
	WHITE: [0xfffad5, 0xffdf78, 0xfabe43], LIGHT: [0xffcf58, 0xf59d31, 0xc46d24],
	DARK: [0xbe631b, 0x8f3a1b, 0x582131],
}
const COLUMN_GOLD := {
	WHITE: [0xfff9b6, 0xffdf61, 0xffb930], LIGHT: [0xffcb40, 0xe69b20, 0xbb6915],
	DARK: [0xc47b19, 0x8f4e0e, 0x552d11],
}
# 68/69 号盘龙柱外圈仍是地砖，柱冠、柱脚与前景按同一弧线裁切。
const COLUMN_INSET := [5,3,2,1,1,1,1,0,0,0,0,1,1,1,1,1,
		1,1,1,2,1,1,1,1,1,1,1,1,1,1,3,8]
const LACQUER := {
	WHITE: [0xffdd81, 0xfabe4d, 0xd9872b], LIGHT: [0xf17040, 0xce3829, 0xa92228],
	DARK: [0x9e2529, 0x70192a, 0x430f25],
}
const JADE := {
	WHITE: [0xe2f7dd, 0xb6dece, 0x77b7b0], LIGHT: [0x72a5a4, 0x427f86, 0x346072],
	DARK: [0x386373, 0x244059, 0x19293e],
}
const SILK := {
	WHITE: [0xffab70, 0xff885a, 0xf05a43], LIGHT: [0xff6846, 0xf04032, 0xca1d32],
	DARK: [0xe62a31, 0xbc1026, 0x820f26],
}
const CURTAIN := {COPPER: [0x434885, 0x2d3466, 0x191d44], RIM: [0xb65848, 0x953248, 0x6f213a]}
const BRONZE := {COPPER: [0x75b3a1, 0x448477, 0x275762], RIM: [0xffe7a0, 0xe6ac58, 0xa06134]}


static func shade(tile: int, c: int, tone: int, x: int, y: int) -> int:
	var table := BASE
	match tile:
		0x68, 0x69:
			var row := y + (16 if tile == 0x69 else 0)
			# 柱冠、盘龙纹、柱箍和底座共用一条金色渐阶，背光面跨上下两格连续。
			if mini(x, 15 - x) < COLUMN_INSET[row]:
				return BASE[c][tone] if BASE.has(c) else c
			if c == 0:
				return COLUMN_GOLD[DARK][2]
			table = COLUMN_GOLD
			if x >= 11 and row >= 3:
				tone = mini(2, tone + 1)
			elif x <= 4:
				tone = maxi(0, tone - 1)
		0x46, 0x47:
			var row := y + (16 if tile == 0x47 else 0)
			var edge := mini(x, 15 - x)
			var cushion := (row >= 7 and row <= 13 and edge >= 4) or (row >= 15 and row <= 21 and edge >= 3)
			table = SILK if cushion else GOLD
			if row > 22 and edge > 1 and row != 27:
				table = LACQUER
		0x58:
			table = BRONZE
			if c == RED and y == 6 and x >= 5 and x <= 8:
				return 0xc65426
			if x >= 10 or y >= 13:
				tone = mini(2, tone + 1)
			elif x < 5 or y < 4:
				tone = maxi(0, tone - 1)
		0x44, 0x45:
			table = CURTAIN
		0x5d, 0x5e:
			table = JADE
	if not table.has(c):
		table = BASE
	return table[c][tone] if table.has(c) else c

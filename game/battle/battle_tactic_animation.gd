extends RefCounted
class_name BattleTacticAnimation

class Tile extends RefCounted:
	var low_plane: int = 0
	var high_plane: int = 0

	func _init(low_plane_: int, high_plane_: int) -> void:
		low_plane = low_plane_
		high_plane = high_plane_


class Cell extends RefCounted:
	var x: int = 0
	var y: int = 0
	var tile: int = 0
	var flip: int = 0

	func _init(x: int, y: int, tile: int, flip: int) -> void:
		self.x = x
		self.y = y
		self.tile = tile
		self.flip = flip


class Pose extends RefCounted:
	var frames: int = 0
	var cells: Array = []
	var texture: ImageTexture
	var bounds: Rect2i

	func _init(frames: int, cells: Array = []) -> void:
		self.frames = frames
		self.cells = cells


# 一张动作帧中的小图块有自己的覆盖顺序。按原顺序合成后，所有目标共用一张纹理。
class PoseCanvas:
	var image: Image

	func fill(x: int, y: int, w: int, h: int, ink: Color) -> void:
		image.fill_rect(Rect2i(x, y, w, h), ink)


class Clip extends RefCounted:
	var frame_count: int = 0
	var bottom: int = 0
	var palette: Array = []
	var poses: Array = []

	func _init(first: int, second: int, third: int, poses: Array) -> void:
		palette = [0, first, second, third]
		self.poses = poses
		for pose in poses:
			frame_count += pose.frames
			for cell in pose.cells:
				bottom = maxi(bottom, cell.y + 8)


static var data_ready: bool = false
static var tiles: Array = []
static var fire: Clip = null
static var tall_fire: Clip = null
static var water: Clip = null
static var cascade: Clip = null
static var recovery: Clip = null
static var logs: Clip = null
static var rocks: Clip = null
static var revival: Clip = null


static func _ensure_data() -> void:
	if data_ready:
		return
	data_ready = true
	tiles = [
	Tile.new((0x00000000 << 32) | 0x00000000, (0x3F7FFFFF << 32) | 0xFF7F7F37),  # 0x0000000000000000 / 0x3F7FFFFFFF7F7F37
	Tile.new((0x00000000 << 32) | 0x00000000, (0x1F8E8000 << 32) | 0x80808000),  # 0x0000000000000000 / 0x1F8E800080808000
	Tile.new((0x70A8DCFE << 32) | 0x70301000, (0x00502804 << 32) | 0x00000000),  # 0x70A8DCFE70301000 / 0x0050280400000000
	Tile.new((0x50B8DCFE << 32) | 0x7D3B1D0E, (0xA0502804 << 32) | 0x02050201),  # 0x50B8DCFE7D3B1D0E / 0xA050280402050201
	Tile.new((0x00080C0E << 32) | 0x773E1C08, (0x00000804 << 32) | 0x08030706),  # 0x00080C0E773E1C08 / 0x0000080408030706
	Tile.new((0x00708ED3 << 32) | 0xEA7D1F03, (0x0000782F << 32) | 0x15020000),  # 0x00708ED3EA7D1F03 / 0x0000782F15020000
	Tile.new((0xC0784EA6 << 32) | 0xFC780C00, (0x00E0B85B << 32) | 0x07070200),  # 0xC0784EA6FC780C00 / 0x00E0B85B07070200
	Tile.new((0x00000000 << 32) | 0x00000000, (0x06070000 << 32) | 0x011C3E3F),  # 0x0000000000000000 / 0x06070000011C3E3F
	Tile.new((0x00000000 << 32) | 0x00000000, (0x00070F06 << 32) | 0x0000000E),  # 0x0000000000000000 / 0x00070F060000000E
	Tile.new((0x00000000 << 32) | 0x00000420, (0x00000000 << 32) | 0x0001031F),  # 0x0000000000000420 / 0x000000000001031F
	Tile.new((0x00000000 << 32) | 0x08400000, (0x00000000 << 32) | 0x079FFFFF),  # 0x0000000008400000 / 0x00000000079FFFFF
	Tile.new((0x00000000 << 32) | 0x80402000, (0x00000000 << 32) | 0x0080D8FC),  # 0x0000000080402000 / 0x000000000080D8FC
	Tile.new((0x00000001 << 32) | 0x12000000, (0x00400000 << 32) | 0x0D1F3FFF),  # 0x0000000112000000 / 0x004000000D1F3FFF
	Tile.new((0x00000000 << 32) | 0x00000000, (0x00070FFF << 32) | 0xFFFFFFFF),  # 0x0000000000000000 / 0x00070FFFFFFFFFFF
	Tile.new((0x00944014 << 32) | 0x000A0100, (0x00089CC8 << 32) | 0xE0F4FEFF),  # 0x00944014000A0100 / 0x00089CC8E0F4FEFF
	Tile.new((0x050C383C << 32) | 0x23E06060, (0x031F3F7F << 32) | 0x7F7FFFFF),  # 0x050C383C23E06060 / 0x031F3F7F7F7FFFFF
	Tile.new((0x10000200 << 32) | 0xD7FF7F3F, (0xE0F8FCFE << 32) | 0xF8E0C0C0),  # 0x10000200D7FF7F3F / 0xE0F8FCFEF8E0C0C0
	Tile.new((0x40404040 << 32) | 0x40211F07, (0xFFFFFF7F << 32) | 0x3F1E0000),  # 0x4040404040211F07 / 0xFFFFFF7F3F1E0000
	Tile.new((0x3F7F7F7F << 32) | 0x1EE2FCF0, (0xC0808080 << 32) | 0xE01C0000),  # 0x3F7F7F7F1EE2FCF0 / 0xC0808080E01C0000
	Tile.new((0x001F2040 << 32) | 0x40C0C0E0, (0x070F1F3F << 32) | 0x3F3F3F1F),  # 0x001F204040C0C0E0 / 0x070F1F3F3F3F3F1F
	Tile.new((0x20E0FC0C << 32) | 0x0E0B1011, (0xC0F8FCFE << 32) | 0xFEFEFFFF),  # 0x20E0FC0C0E0B1011 / 0xC0F8FCFEFEFEFFFF
	Tile.new((0xE0EEEFDF << 32) | 0x5F5F3F0F, (0x1F111020 << 32) | 0x20200000),  # 0xE0EEEFDF5F5F3F0F / 0x1F11102020200000
	Tile.new((0x3070E0F1 << 32) | 0xE0F0F4F0, (0xFFFF3F1E << 32) | 0x1E0C0800),  # 0x3070E0F1E0F0F4F0 / 0xFFFF3F1E1E0C0800
	Tile.new((0x0F3F4778 << 32) | 0xFEFEFEFC, (0x00003807 << 32) | 0x01010103),  # 0x0F3F4778FEFEFEFC / 0x0000380701010103
	Tile.new((0xE0F88402 << 32) | 0x02020202, (0x000078FC << 32) | 0xFEFFFFFF),  # 0xE0F8840202020202 / 0x000078FCFEFFFFFF
	Tile.new((0xFCFEFFEB << 32) | 0x00400008, (0x0303071F << 32) | 0x7F3F1F07),  # 0xFCFEFFEB00400008 / 0x0303071F7F3F1F07
	Tile.new((0x060607C4 << 32) | 0x3C1C30A0, (0xFFFFFEFE << 32) | 0xFEFCF8C0),  # 0x060607C43C1C30A0 / 0xFFFFFEFEFEFCF8C0
	Tile.new((0x0F2F0F07 << 32) | 0x8F070E0C, (0x00103078 << 32) | 0x78FCFFFF),  # 0x0F2F0F078F070E0C / 0x0010307878FCFFFF
	Tile.new((0xF0FCFAFA << 32) | 0xFBF77707, (0x00000404 << 32) | 0x040888F8),  # 0xF0FCFAFAFBF77707 / 0x00000404040888F8
	Tile.new((0x8808D070 << 32) | 0x303F0704, (0xFFFF7F7F << 32) | 0x7F3F1F03),  # 0x8808D070303F0704 / 0xFFFF7F7F7F3F1F03
	Tile.new((0x07030302 << 32) | 0x0204F800, (0xF8FCFCFC << 32) | 0xFCF8F0E0),  # 0x070303020204F800 / 0xF8FCFCFCFCF8F0E0
	Tile.new((0x0008083E << 32) | 0x08080000, (0x0808087F << 32) | 0x08080800),  # 0x0008083E08080000 / 0x0808087F08080800
	Tile.new((0x1C382466 << 32) | 0x425A5A24, (0x00001818 << 32) | 0x3C3C3C18),  # 0x1C382466425A5A24 / 0x000018183C3C3C18
	Tile.new((0x02031313 << 32) | 0x190D4F4B, (0x00000000 << 32) | 0x00000004),  # 0x02031313190D4F4B / 0x0000000000000004
	Tile.new((0x20203098 << 32) | 0x7CACA602, (0x00000000 << 32) | 0x805058FC),  # 0x202030987CACA602 / 0x00000000805058FC
	Tile.new((0x7C2E2015 << 32) | 0x14170B04, (0x03111F0F << 32) | 0x0F0F0703),  # 0x7C2E201514170B04 / 0x03111F0F0F0F0703
	Tile.new((0x8A726448 << 32) | 0x62E8E890, (0xFCFCF8F0 << 32) | 0xF8F0F0E0),  # 0x8A72644862E8E890 / 0xFCFCF8F0F8F0F0E0
	Tile.new((0x02200501 << 32) | 0x06361460, (0x00000000 << 32) | 0x00000000),  # 0x0220050106361460 / 0x0000000000000000
	Tile.new((0x080000F0 << 32) | 0xD8400280, (0x00000000 << 32) | 0x00000000),  # 0x080000F0D8400280 / 0x0000000000000000
	Tile.new((0x00000000 << 32) | 0x001C34FC, (0x00000000 << 32) | 0x000018B0),  # 0x00000000001C34FC / 0x00000000000018B0
	Tile.new((0x03020C15 << 32) | 0x363F1F36, (0x0101030B << 32) | 0x0F0F1801),  # 0x03020C15363F1F36 / 0x0101030B0F0F1801
	Tile.new((0xD8B2C6BE << 32) | 0x7CD8B020, (0x6060E0C4 << 32) | 0x8C3C78F0),  # 0xD8B2C6BE7CD8B020 / 0x6060E0C48C3C78F0
	Tile.new((0x0007272F << 32) | 0x1B131D0D, (0x071F1E09 << 32) | 0x050D0302),  # 0x0007272F1B131D0D / 0x071F1E09050D0302
	Tile.new((0xC878F898 << 32) | 0x1058D0E0, (0xE0C0C060 << 32) | 0xE0E0E080),  # 0xC878F8981058D0E0 / 0xE0C0C060E0E0E080
	Tile.new((0x0307070A << 32) | 0x1F060916, (0x0103040D << 32) | 0x0101070B),  # 0x0307070A1F060916 / 0x0103040D0101070B
	Tile.new((0x80D898A0 << 32) | 0xD8A05C5E, (0x00002070 << 32) | 0x60C08084),  # 0x80D898A0D8A05C5E / 0x0000207060C08084
	Tile.new((0x36310716 << 32) | 0x0007272F, (0x0E0E1801 << 32) | 0x071F1E09),  # 0x363107160007272F / 0x0E0E1801071F1E09
	Tile.new((0xFED8B020 << 32) | 0xC878FEBE, (0x0C3C78F0 << 32) | 0xE0C0C044),  # 0xFED8B020C878FEBE / 0x0C3C78F0E0C0C044
	Tile.new((0x1B171F0C << 32) | 0x090E0D08, (0x050D0403 << 32) | 0x07070307),  # 0x1B171F0C090E0D08 / 0x050D040307070307
	Tile.new((0xEEF0E0C8 << 32) | 0x98D01030, (0x983C78F0 << 32) | 0xE060E0C0),  # 0xEEF0E0C898D01030 / 0x983C78F0E060E0C0
	Tile.new((0x01020706 << 32) | 0x09163631, (0x00010101 << 32) | 0x070B0E0E),  # 0x0102070609163631 / 0x00010101070B0E0E
	Tile.new((0x80A0D0A0 << 32) | 0x5C66DEAC, (0x007060C0 << 32) | 0x809C3870),  # 0x80A0D0A05C66DEAC / 0x007060C0809C3870
	Tile.new((0x07160007 << 32) | 0x272F1917, (0x1801071F << 32) | 0x1E09070D),  # 0x07160007272F1917 / 0x1801071F1E09070D
	Tile.new((0x7850E878 << 32) | 0xFEBEEEF0, (0xE0E0C0C0 << 32) | 0xC044983C),  # 0x7850E878FEBEEEF0 / 0xE0E0C0C0C044983C
	Tile.new((0x1F0C090E << 32) | 0x0D080C0C, (0x04030707 << 32) | 0x03070303),  # 0x1F0C090E0D080C0C / 0x0403070703070303
	Tile.new((0xE0C898D0 << 32) | 0x101030B0, (0x78F0E060 << 32) | 0xE0E0C040),  # 0xE0C898D0101030B0 / 0x78F0E060E0E0C040
	Tile.new((0x0002050E << 32) | 0x07161D06, (0x00010303 << 32) | 0x0E090201),  # 0x0002050E07161D06 / 0x000103030E090201
	Tile.new((0xD0B060F8 << 32) | 0x785CB020, (0x60C08000 << 32) | 0x8CB078F0),  # 0xD0B060F8785CB020 / 0x60C080008CB078F0
	Tile.new((0x00072F3F << 32) | 0x1B171F0C, (0x071F1E19 << 32) | 0x050D0403),  # 0x00072F3F1B171F0C / 0x071F1E19050D0403
	Tile.new((0xC878FEBE << 32) | 0xEEF0E048, (0xE0C0C044 << 32) | 0x983C78F0),  # 0xC878FEBEEEF0E048 / 0xE0C0C044983C78F0
	Tile.new((0x0B0E0D0A << 32) | 0x080D0E08, (0x070F0307 << 32) | 0x07030107),  # 0x0B0E0D0A080D0E08 / 0x070F030707030107
	Tile.new((0x18D05890 << 32) | 0xB090B030, (0xE060E0E0 << 32) | 0xE0E0C0C0),  # 0x18D05890B090B030 / 0xE060E0E0E0E0C0C0
	Tile.new((0x0E1C3B36 << 32) | 0x3D2F3F1F, (0x010F1C19 << 32) | 0x13170E01),  # 0x0E1C3B363D2F3F1F / 0x010F1C1913170E01
	Tile.new((0xF866BE6E << 32) | 0xDC4C8EBE, (0x809870F0 << 32) | 0xE0F0F044),  # 0xF866BE6EDC4C8EBE / 0x809870F0E0F0F044
	Tile.new((0x0F0F1F0C << 32) | 0x0B0E0D06, (0x01050403 << 32) | 0x070F0301),  # 0x0F0F1F0C0B0E0D06 / 0x01050403070F0301
	Tile.new((0xEEF0E048 << 32) | 0x18D05850, (0x983C78F0 << 32) | 0xE060E0A0),  # 0xEEF0E04818D05850 / 0x983C78F0E060E0A0
	Tile.new((0x02030101 << 32) | 0x4181C35F, (0x01000000 << 32) | 0x00000020),  # 0x020301014181C35F / 0x0100000000000020
	Tile.new((0x702020A0 << 32) | 0xA0A0A1FE, (0x80808000 << 32) | 0x00000000),  # 0x702020A0A0A0A1FE / 0x8080800000000000
	Tile.new((0x071D73C4 << 32) | 0xDDFFD575, (0x00030F7F << 32) | 0xFEF06B0B),  # 0x071D73C4DDFFD575 / 0x00030F7FFEF06B0B
	Tile.new((0xF0D43EFF << 32) | 0xDFFF8F6E, (0x00E8F804 << 32) | 0x22F8FC90),  # 0xF0D43EFFDFFF8F6E / 0x00E8F80422F8FC90
	Tile.new((0xBF6D7C26 << 32) | 0x12121808, (0x70D20618 << 32) | 0x08080000),  # 0xBF6D7C2612121808 / 0x70D2061808080000
	Tile.new((0x00007048 << 32) | 0x0890C07A, (0x00000030 << 32) | 0x90000000),  # 0x000070480890C07A / 0x0000003090000000
	Tile.new((0x80808086 << 32) | 0x0909031E, (0x00000000 << 32) | 0x06000000),  # 0x808080860909031E / 0x0000000006000000
	Tile.new((0x07142F5D << 32) | 0x1E784518, (0x000B132E << 32) | 0x603C3800),  # 0x07142F5D1E784518 / 0x000B132E603C3800
	Tile.new((0xE018E47A << 32) | 0x1EDCDEAC, (0x00E0D82C << 32) | 0x200E0400),  # 0xE018E47A1EDCDEAC / 0x00E0D82C200E0400
	Tile.new((0xA0808080 << 32) | 0x80808000, (0x00000000 << 32) | 0x00000000),  # 0xA080808080808000 / 0x0000000000000000
	Tile.new((0x00001008 << 32) | 0x38300000, (0x00000000 << 32) | 0x00000000),  # 0x0000100838300000 / 0x0000000000000000
	Tile.new((0x00000000 << 32) | 0x0C0C0000, (0x00000000 << 32) | 0x00000000),  # 0x000000000C0C0000 / 0x0000000000000000
	Tile.new((0x00000021 << 32) | 0x29DF0000, (0x0000FFFF << 32) | 0xD6200000),  # 0x0000002129DF0000 / 0x0000FFFFD6200000
	Tile.new((0x00000008 << 32) | 0x45FB0000, (0x0000FFFF << 32) | 0xBA040000),  # 0x0000000845FB0000 / 0x0000FFFFBA040000
	Tile.new((0x00000001 << 32) | 0x001A0044, (0x48000000 << 32) | 0x0004FFFF),  # 0x00000001001A0044 / 0x480000000004FFFF
	Tile.new((0x03132E92 << 32) | 0x6B07035F, (0x4222131F << 32) | 0x9F7FFFFF),  # 0x03132E926B07035F / 0x4222131F9F7FFFFF
	Tile.new((0x14FF0100 << 32) | 0x02000002, (0xEB004401 << 32) | 0x00000180),  # 0x14FF010002000002 / 0xEB00440100000180
	Tile.new((0x0183278B << 32) | 0x332E1743, (0xFF7FDF3F << 32) | 0x5F932202),  # 0x0183278B332E1743 / 0xFF7FDF3F5F932202
	Tile.new((0x02600802 << 32) | 0x00110009, (0x00011084 << 32) | 0x0320FFFF),  # 0x0260080200110009 / 0x000110840320FFFF
	Tile.new((0x10088C37 << 32) | 0xE0BA1A7F, (0x2010124A << 32) | 0x3FDFFFFF),  # 0x10088C37E0BA1A7F / 0x2010124A3FDFFFFF
	Tile.new((0x45BB0618 << 32) | 0x01010820, (0xBA440104 << 32) | 0x80020410),  # 0x45BB061801010820 / 0xBA44010480020410
	Tile.new((0x0F9EE4C8 << 32) | 0x23190488, (0xFF7F3F7F << 32) | 0xDE264A10),  # 0x0F9EE4C823190488 / 0xFF7F3F7FDE264A10
	Tile.new((0xA5EBB3AD << 32) | 0xB7B393B5, (0x7A3C7C7A << 32) | 0x787C7C7A),  # 0xA5EBB3ADB7B393B5 / 0x7A3C7C7A787C7C7A
	Tile.new((0xA593B395 << 32) | 0xAFF5B3AB, (0x7A7C7C7A << 32) | 0x783A7C7C),  # 0xA593B395AFF5B3AB / 0x7A7C7C7A783A7C7C
	Tile.new((0x02200904 << 32) | 0x822002D1, (0x0001100A << 32) | 0x451B0F2F),  # 0x02200904822002D1 / 0x0001100A451B0F2F
	Tile.new((0xBBA572F5 << 32) | 0x28B275FE, (0x7C7ABD7F << 32) | 0xFFFFFFFF),  # 0xBBA572F528B275FE / 0x7C7ABD7FFFFFFFFF
	Tile.new((0x4008A003 << 32) | 0x08A0008B, (0x00801060 << 32) | 0xC6D8E0F4),  # 0x4008A00308A0008B / 0x00801060C6D8E0F4
	Tile.new((0x00000004 << 32) | 0x0092414E, (0x00002000 << 32) | 0x04000B25),  # 0x000000040092414E / 0x0000200004000B25
	Tile.new((0x00000020 << 32) | 0x04805041, (0x00040000 << 32) | 0x20498090),  # 0x0000002004805041 / 0x0004000020498090
	Tile.new((0x2C9B1D1A << 32) | 0x5D170B27, (0x134D271F << 32) | 0xCF3F0FFF),  # 0x2C9B1D1A5D170B27 / 0x134D271FCF3F0FFF
	Tile.new((0xB5F8F3DD << 32) | 0xFEBFFFFF, (0xFF7FFEFF << 32) | 0xFFFFFFFF),  # 0xB5F8F3DDFEBFFFFF / 0xFF7FFEFFFFFFFFFF
	Tile.new((0x44A2CC50 << 32) | 0xA4D860B4, (0xA2CCB8F9 << 32) | 0xFAF4B8FF),  # 0x44A2CC50A4D860B4 / 0xA2CCB8F9FAF4B8FF
	Tile.new((0x00000000 << 32) | 0x01000000, (0x00000000 << 32) | 0x81000000),  # 0x0000000001000000 / 0x0000000081000000
	Tile.new((0x00000000 << 32) | 0x01008000, (0x00000000 << 32) | 0x01008000),  # 0x0000000001008000 / 0x0000000001008000
	Tile.new((0x00400000 << 32) | 0x00000040, (0x40E04000 << 32) | 0x00000247),  # 0x0040000000000040 / 0x40E0400000000247
	Tile.new((0x00400000 << 32) | 0x00000000, (0x40E04000 << 32) | 0x00000000),  # 0x0040000000000000 / 0x40E0400000000000
	Tile.new((0x00000000 << 32) | 0x00020000, (0x00000000 << 32) | 0x02070280),  # 0x0000000000020000 / 0x0000000002070280
	Tile.new((0x01000000 << 32) | 0x00000000, (0x01000000 << 32) | 0x40E04000),  # 0x0100000000000000 / 0x0100000040E04000
	]
	fire = Clip.new(0x16, 0x27, 0x38, [
		Pose.new(4, [Cell.new( -4,   0, 32, 0)]),
		Pose.new(5, [Cell.new( -4,   0, 32, 1)]),
		Pose.new(5, [Cell.new( -8,  -8, 33, 0), Cell.new(  0,  -8, 34, 0), Cell.new( -8,   0, 35, 0), Cell.new(  0,   0, 36, 0)]),
		Pose.new(5, [Cell.new( -8,  -8, 34, 1), Cell.new(  0,  -8, 33, 1), Cell.new( -8,   0, 36, 1), Cell.new(  0,   0, 35, 1)]),
		Pose.new(5, [Cell.new( -8,  -8, 33, 0), Cell.new(  0,  -8, 34, 0), Cell.new( -8,   0, 35, 0), Cell.new(  0,   0, 36, 0)]),
		Pose.new(5, [Cell.new( -8,  -8, 34, 1), Cell.new(  0,  -8, 33, 1), Cell.new( -8,   0, 36, 1), Cell.new(  0,   0, 35, 1)]),
		Pose.new(5, [Cell.new( -8,  -8, 33, 0), Cell.new(  0,  -8, 34, 0), Cell.new( -8,   0, 35, 0), Cell.new(  0,   0, 36, 0)]),
		Pose.new(5, [Cell.new( -8,  -8, 34, 1), Cell.new(  0,  -8, 33, 1), Cell.new( -8,   0, 36, 1), Cell.new(  0,   0, 35, 1)]),
		Pose.new(5, [Cell.new( -8, -11, 37, 0), Cell.new(  0, -11, 38, 0)]),
		Pose.new(5, [Cell.new( -8, -13, 37, 0), Cell.new(  0, -13, 38, 0)])
	])
	tall_fire = Clip.new(0x16, 0x27, 0x38, [
		Pose.new(4, [Cell.new( -4,   0, 32, 0)]),
		Pose.new(5, [Cell.new( -4,   0, 32, 1)]),
		Pose.new(5, [Cell.new(  0, -16, 39, 0), Cell.new( -8,  -8, 40, 0), Cell.new(  0,  -8, 41, 0), Cell.new( -8,   0, 42, 0),
		Cell.new(  0,   0, 43, 0)]),
		Pose.new(5, [Cell.new( -8, -16, 44, 0), Cell.new(  0, -16, 45, 0), Cell.new( -8,  -8, 46, 0), Cell.new(  0,  -8, 47, 0),
		Cell.new( -8,   0, 48, 0), Cell.new(  0,   0, 49, 0)]),
		Pose.new(5, [Cell.new( -8, -16, 50, 0), Cell.new(  0, -16, 51, 0), Cell.new( -8,  -8, 52, 0), Cell.new(  0,  -8, 53, 0),
		Cell.new( -8,   0, 54, 0), Cell.new(  0,   0, 55, 0)]),
		Pose.new(5, [Cell.new( -8, -16, 56, 0), Cell.new(  0, -16, 57, 0), Cell.new( -8,  -8, 58, 0), Cell.new(  0,  -8, 59, 0),
		Cell.new( -8,   0, 60, 0), Cell.new(  0,   0, 61, 0)]),
		Pose.new(5, [Cell.new( -8, -16, 44, 0), Cell.new(  0, -16, 45, 0), Cell.new( -8,  -8, 46, 0), Cell.new(  0,  -8, 47, 0),
		Cell.new( -8,   0, 48, 0), Cell.new(  0,   0, 49, 0)]),
		Pose.new(5, [Cell.new( -8, -16, 50, 0), Cell.new(  0, -16, 51, 0), Cell.new( -8,  -8, 52, 0), Cell.new(  0,  -8, 53, 0),
		Cell.new( -8,   0, 54, 0), Cell.new(  0,   0, 55, 0)]),
		Pose.new(5, [Cell.new( -8, -16, 56, 0), Cell.new(  0, -16, 57, 0), Cell.new( -8,  -8, 58, 0), Cell.new(  0,  -8, 59, 0),
		Cell.new( -8,   0, 60, 0), Cell.new(  0,   0, 61, 0)]),
		Pose.new(5, [Cell.new( -8, -16, 44, 0), Cell.new(  0, -16, 45, 0), Cell.new( -8,  -8, 46, 0), Cell.new(  0,  -8, 47, 0),
		Cell.new( -8,   0, 48, 0), Cell.new(  0,   0, 49, 0)]),
		Pose.new(5, [Cell.new( -8, -16, 50, 0), Cell.new(  0, -16, 51, 0), Cell.new( -8,  -8, 52, 0), Cell.new(  0,  -8, 53, 0),
		Cell.new( -8,   0, 54, 0), Cell.new(  0,   0, 55, 0)]),
		Pose.new(5, [Cell.new( -8, -16, 56, 0), Cell.new(  0, -16, 57, 0), Cell.new( -8,  -8, 58, 0), Cell.new(  0,  -8, 59, 0),
		Cell.new( -8,   0, 60, 0), Cell.new(  0,   0, 61, 0)]),
		Pose.new(5, [Cell.new( -8, -16, 62, 0), Cell.new(  0, -16, 63, 0), Cell.new( -8,  -8, 64, 0), Cell.new(  0,  -8, 65, 0),
		Cell.new( -8,   0, 66, 0), Cell.new(  0,   0, 67, 0)]),
		Pose.new(5, [Cell.new( -8, -16, 68, 0), Cell.new(  0, -16, 69, 0), Cell.new( -4,  -8, 70, 0), Cell.new( -8,   0, 71, 0),
		Cell.new(  0,   0, 72, 0)]),
		Pose.new(5, [Cell.new( -8, -17, 73, 0), Cell.new(  0, -17, 74, 0), Cell.new(  0,  -9, 75, 0), Cell.new( -8,   0, 76, 0),
		Cell.new(  0,   0, 77, 0)]),
		Pose.new(5, [Cell.new( -8, -19, 73, 0), Cell.new(  0, -19, 74, 0), Cell.new(  0, -11, 75, 0)])
	])
	water = Clip.new(0x02, 0x21, 0x20, [
		Pose.new(5, [Cell.new(-28,  -4, 78, 0)]),
		Pose.new(6, [Cell.new(-28,  -4, 79, 0), Cell.new(-20,  -4, 78, 0)]),
		Pose.new(6, [Cell.new(-28,  -4, 78, 0), Cell.new(-20,  -4, 79, 0), Cell.new(-12,  -4, 78, 0)]),
		Pose.new(3, [Cell.new(-28,  -4, 79, 0), Cell.new(-20,  -8, 80, 0), Cell.new(-12,  -8, 81, 0), Cell.new(-20,   0, 82, 0),
		Cell.new(-12,   0, 83, 0)]),
		Pose.new(3, [Cell.new(-28,  -4, 78, 0), Cell.new(-20,  -8, 84, 0), Cell.new(-12,  -8, 85, 0), Cell.new(-20,   0, 86, 0),
		Cell.new(-12,   0, 87, 0)]),
		Pose.new(3, [Cell.new(-28,  -4, 79, 0), Cell.new(-20,  -8, 80, 0), Cell.new(-12,  -8, 81, 0), Cell.new(-20,   0, 82, 0),
		Cell.new(-12,   0, 83, 0)]),
		Pose.new(3, [Cell.new(-28,  -4, 78, 0), Cell.new(-20,  -8, 84, 0), Cell.new(-12,  -8, 85, 0), Cell.new(-20,   0, 86, 0),
		Cell.new(-12,   0, 87, 0)]),
		Pose.new(3, [Cell.new(-28,  -4, 79, 0), Cell.new(-20,  -8, 80, 0), Cell.new(-12,  -8, 81, 0), Cell.new(-20,   0, 82, 0),
		Cell.new(-12,   0, 83, 0)]),
		Pose.new(3, [Cell.new(-28,  -4, 78, 0), Cell.new(-20,  -8, 84, 0), Cell.new(-12,  -8, 85, 0), Cell.new(-20,   0, 86, 0),
		Cell.new(-12,   0, 87, 0)]),
		Pose.new(3, [Cell.new(-28,  -4, 79, 0), Cell.new(-20,  -8, 80, 0), Cell.new(-12,  -8, 81, 0), Cell.new(-20,   0, 82, 0),
		Cell.new(-12,   0, 83, 0)]),
		Pose.new(3, [Cell.new(-28,  -4, 78, 0), Cell.new(-20,  -8, 84, 0), Cell.new(-12,  -8, 85, 0), Cell.new(-20,   0, 86, 0),
		Cell.new(-12,   0, 87, 0)]),
		Pose.new(3, [Cell.new(-28,  -4, 79, 0), Cell.new(-20,  -8, 80, 0), Cell.new(-12,  -8, 81, 0), Cell.new(-20,   0, 82, 0),
		Cell.new(-12,   0, 83, 0)]),
		Pose.new(3, [Cell.new(-20,  -8, 80, 0), Cell.new(-12,  -8, 81, 0), Cell.new(-20,   0, 82, 0), Cell.new(-12,   0, 83, 0)])
	])
	cascade = Clip.new(0x02, 0x21, 0x20, [
		Pose.new(5, [Cell.new( -4, -16, 88, 0)]),
		Pose.new(6, [Cell.new( -4, -16, 89, 0), Cell.new( -4,  -8, 89, 0)]),
		Pose.new(3, [Cell.new( -4, -16, 88, 0), Cell.new( -4,  -8, 88, 0), Cell.new(-12,   0, 90, 0), Cell.new( -4,   0, 91, 0),
		Cell.new(  4,   0, 92, 0)]),
		Pose.new(3, [Cell.new( -4, -16, 89, 0), Cell.new(-12,  -8, 93, 0), Cell.new( -4,  -8, 89, 0), Cell.new(  4,  -8, 94, 0),
		Cell.new(-12,   0, 95, 0), Cell.new( -4,   0, 96, 0), Cell.new(  4,   0, 97, 0)]),
		Pose.new(3, [Cell.new( -4, -16, 88, 0), Cell.new( -4,  -8, 88, 0), Cell.new(-12,   0, 90, 0), Cell.new( -4,   0, 91, 0),
		Cell.new(  4,   0, 92, 0)]),
		Pose.new(3, [Cell.new( -4, -16, 89, 0), Cell.new(-12,  -8, 93, 0), Cell.new( -4,  -8, 89, 0), Cell.new(  4,  -8, 94, 0),
		Cell.new(-12,   0, 95, 0), Cell.new( -4,   0, 96, 0), Cell.new(  4,   0, 97, 0)]),
		Pose.new(3, [Cell.new( -4, -16, 88, 0), Cell.new( -4,  -8, 88, 0), Cell.new(-12,   0, 90, 0), Cell.new( -4,   0, 91, 0),
		Cell.new(  4,   0, 92, 0)]),
		Pose.new(3, [Cell.new( -4, -16, 89, 0), Cell.new(-12,  -8, 93, 0), Cell.new( -4,  -8, 89, 0), Cell.new(  4,  -8, 94, 0),
		Cell.new(-12,   0, 95, 0), Cell.new( -4,   0, 96, 0), Cell.new(  4,   0, 97, 0)]),
		Pose.new(3, [Cell.new( -4, -16, 88, 0), Cell.new( -4,  -8, 88, 0), Cell.new(-12,   0, 90, 0), Cell.new( -4,   0, 91, 0),
		Cell.new(  4,   0, 92, 0)]),
		Pose.new(3, [Cell.new( -4, -16, 89, 0), Cell.new(-12,  -8, 93, 0), Cell.new( -4,  -8, 89, 0), Cell.new(  4,  -8, 94, 0),
		Cell.new(-12,   0, 95, 0), Cell.new( -4,   0, 96, 0), Cell.new(  4,   0, 97, 0)]),
		Pose.new(3, [Cell.new( -4, -16, 88, 0), Cell.new( -4,  -8, 88, 0), Cell.new(-12,   0, 90, 0), Cell.new( -4,   0, 91, 0),
		Cell.new(  4,   0, 92, 0)]),
		Pose.new(3, [Cell.new(-12,  -8, 93, 0), Cell.new( -4,  -8, 89, 0), Cell.new(  4,  -8, 94, 0), Cell.new(-12,   0, 95, 0),
		Cell.new( -4,   0, 96, 0), Cell.new(  4,   0, 97, 0)]),
		Pose.new(3, [Cell.new(-12,   0, 90, 0), Cell.new( -4,   0, 91, 0), Cell.new(  4,   0, 92, 0)])
	])
	recovery = Clip.new(0x16, 0x27, 0x38, [
		Pose.new(4, [Cell.new(  5, -16, 31, 1), Cell.new(  2,  -8, 98, 1), Cell.new(  0,   0, 99, 1), Cell.new( -8, -16, 100, 1),
		Cell.new(-16, -16, 101, 1), Cell.new(-16,   0, 31, 1)]),
		Pose.new(5, [Cell.new(  2, -16, 102, 1), Cell.new( -8, -16, 98, 1), Cell.new( -5,  -8, 99, 3), Cell.new(  8,  -1, 31, 1),
		Cell.new(-12,   0, 103, 1)]),
		Pose.new(5, [Cell.new( -1, -17, 98, 1), Cell.new(-12, -12, 31, 1), Cell.new(  2,  -4, 98, 3), Cell.new( -3,   0, 98, 1),
		Cell.new(-11,  -2, 102, 2)])
	])
	logs = Clip.new(0x17, 0x28, 0x38, [
		Pose.new(4, [Cell.new(-28, -22,  0, 1), Cell.new(-36, -22,  1, 1), Cell.new(-16, -16,  2, 1), Cell.new(-20, -12,  3, 1),
		Cell.new(-24,  -8,  4, 1), Cell.new( -6,  -2,  5, 1), Cell.new(-14,   2,  6, 1)]),
		Pose.new(5, [Cell.new(-27, -20,  7, 2), Cell.new(-35, -20,  8, 2), Cell.new(-15, -11,  5, 1), Cell.new(-23,  -8,  6, 1),
		Cell.new( -5, -10,  2, 1), Cell.new( -9,  -6,  3, 1), Cell.new(-13,  -2,  4, 1)]),
		Pose.new(5, [Cell.new(-26, -18,  0, 1), Cell.new(-34, -18,  1, 1), Cell.new(-14, -12,  2, 1), Cell.new(-18,  -8,  3, 1),
		Cell.new(-22,  -4,  4, 1), Cell.new( -4,   2,  5, 1), Cell.new(-12,   6,  6, 1)]),
		Pose.new(5, [Cell.new(-25, -14,  7, 2), Cell.new(-33, -14,  8, 2), Cell.new(-13,  -5,  5, 1), Cell.new(-21,  -2,  6, 1),
		Cell.new( -3,  -4,  2, 1), Cell.new( -7,   0,  3, 1), Cell.new(-11,   4,  4, 1)]),
		Pose.new(5, [Cell.new(  4,   0,  9, 1), Cell.new( -4,   0, 10, 1), Cell.new(-12,   0, 11, 1)]),
		Pose.new(5, [Cell.new(  4,   0, 11, 0), Cell.new( -4,   0, 10, 0), Cell.new(-12,   0,  9, 0)]),
		Pose.new(5, [Cell.new(  4,   0, 12, 1), Cell.new( -4,   0, 13, 1), Cell.new(-12,   0, 14, 1)]),
		Pose.new(5, [Cell.new(  4,   0, 14, 0), Cell.new( -4,   0, 13, 0), Cell.new(-12,   0, 12, 0)])
	])
	rocks = Clip.new(0x00, 0x10, 0x20, [
		Pose.new(2, [Cell.new(-24, -24, 15, 0), Cell.new(-16, -24, 16, 0), Cell.new(-24, -16, 17, 0), Cell.new(-16, -16, 18, 0)]),
		Pose.new(3, [Cell.new(-23, -23, 19, 0), Cell.new(-15, -23, 20, 0), Cell.new(-23, -15, 21, 0), Cell.new(-15, -15, 22, 0)]),
		Pose.new(3, [Cell.new(-22, -21, 23, 0), Cell.new(-14, -21, 24, 0), Cell.new(-22, -13, 25, 0), Cell.new(-14, -13, 26, 0)]),
		Pose.new(3, [Cell.new(-21, -17, 27, 0), Cell.new(-13, -17, 28, 0), Cell.new(-21,  -9, 29, 0), Cell.new(-13,  -9, 30, 0)]),
		Pose.new(3, [Cell.new(-20, -11, 15, 0), Cell.new(-12, -11, 16, 0), Cell.new(-20,  -3, 17, 0), Cell.new(-12,  -3, 18, 0)]),
		Pose.new(3, [Cell.new(-19,  -8, 19, 0), Cell.new(-11,  -8, 20, 0), Cell.new(-19,   0, 21, 0), Cell.new(-11,   0, 22, 0)]),
		Pose.new(3, [Cell.new(-18,  -8, 23, 0), Cell.new(-10,  -8, 24, 0), Cell.new(-18,   0, 25, 0), Cell.new(-10,   0, 26, 0)]),
		Pose.new(3, [Cell.new(-17,  -8, 27, 0), Cell.new( -9,  -8, 28, 0), Cell.new(-17,   0, 29, 0), Cell.new( -9,   0, 30, 0)]),
		Pose.new(3, [Cell.new(-16,  -8, 15, 0), Cell.new( -8,  -8, 16, 0), Cell.new(-16,   0, 17, 0), Cell.new( -8,   0, 18, 0)]),
		Pose.new(3, [Cell.new(-15,  -8, 19, 0), Cell.new( -7,  -8, 20, 0), Cell.new(-15,   0, 21, 0), Cell.new( -7,   0, 22, 0)]),
		Pose.new(3, [Cell.new(-14,  -8, 23, 0), Cell.new( -6,  -8, 24, 0), Cell.new(-14,   0, 25, 0), Cell.new( -6,   0, 26, 0)]),
		Pose.new(3, [Cell.new(-13,  -8, 27, 0), Cell.new( -5,  -8, 28, 0), Cell.new(-13,   0, 29, 0), Cell.new( -5,   0, 30, 0)])
	])
	revival = Clip.new(0x27, 0x38, 0x20, [
		Pose.new(3, [Cell.new(  0, -20, 31, 1), Cell.new( 14, -14, 31, 1), Cell.new( 20,   0, 31, 1), Cell.new( 14,  14, 31, 1),
		Cell.new(  0,  20, 31, 1), Cell.new(-14,  14, 31, 1), Cell.new(-20,   0, 31, 1), Cell.new(-14, -14, 31, 1)]),
		Pose.new(4, [Cell.new(  6, -19, 31, 1), Cell.new( 14, -11, 31, 1), Cell.new( 19,   6, 31, 1), Cell.new( 11,  17, 31, 1),
		Cell.new( -6,  19, 31, 1), Cell.new(-17,  11, 31, 1), Cell.new(-19,  -6, 31, 1), Cell.new(-11, -17, 31, 1)]),
		Pose.new(4, [Cell.new( 11, -17, 31, 1), Cell.new( 19,  -6, 31, 1), Cell.new( 17,  11, 31, 1), Cell.new(  6,  19, 31, 1),
		Cell.new(-11,  17, 31, 1), Cell.new(-19,   6, 31, 1), Cell.new(-17, -11, 31, 1), Cell.new( -6, -19, 31, 1)]),
		Pose.new(4, [Cell.new(  0, -20, 31, 1), Cell.new( 14, -14, 31, 1), Cell.new( 20,   0, 31, 1), Cell.new( 14,  14, 31, 1),
		Cell.new(  0,  20, 31, 1), Cell.new(-14,  14, 31, 1), Cell.new(-20,   0, 31, 1), Cell.new(-14, -14, 31, 1)]),
		Pose.new(4, [Cell.new(  6, -19, 31, 1), Cell.new( 14, -11, 31, 1), Cell.new( 19,   6, 31, 1), Cell.new( 11,  17, 31, 1),
		Cell.new( -6,  19, 31, 1), Cell.new(-17,  11, 31, 1), Cell.new(-19,  -6, 31, 1), Cell.new(-11, -17, 31, 1)]),
		Pose.new(4, [Cell.new( 11, -17, 31, 1), Cell.new( 19,  -6, 31, 1), Cell.new( 17,  11, 31, 1), Cell.new(  6,  19, 31, 1),
		Cell.new(-11,  17, 31, 1), Cell.new(-19,   6, 31, 1), Cell.new(-17, -11, 31, 1), Cell.new( -6, -19, 31, 1)]),
		Pose.new(4, [Cell.new(  0, -20, 31, 1), Cell.new( 14, -14, 31, 1), Cell.new( 20,   0, 31, 1), Cell.new( 14,  14, 31, 1),
		Cell.new(  0,  20, 31, 1), Cell.new(-14,  14, 31, 1), Cell.new(-20,   0, 31, 1), Cell.new(-14, -14, 31, 1)]),
		Pose.new(4, [Cell.new(  6, -19, 31, 1), Cell.new( 14, -11, 31, 1), Cell.new( 19,   6, 31, 1), Cell.new( 11,  17, 31, 1),
		Cell.new( -6,  19, 31, 1), Cell.new(-17,  11, 31, 1), Cell.new(-19,  -6, 31, 1), Cell.new(-11, -17, 31, 1)]),
		Pose.new(4, [Cell.new( 11, -17, 31, 1), Cell.new( 19,  -6, 31, 1), Cell.new( 17,  11, 31, 1), Cell.new(  6,  19, 31, 1),
		Cell.new(-11,  17, 31, 1), Cell.new(-19,   6, 31, 1), Cell.new(-17, -11, 31, 1), Cell.new( -6, -19, 31, 1)]),
		Pose.new(4, [Cell.new(  0, -20, 31, 1), Cell.new( 14, -14, 31, 1), Cell.new( 20,   0, 31, 1), Cell.new( 14,  14, 31, 1),
		Cell.new(  0,  20, 31, 1), Cell.new(-14,  14, 31, 1), Cell.new(-20,   0, 31, 1), Cell.new(-14, -14, 31, 1)]),
		Pose.new(4, [Cell.new(  6, -19, 31, 1), Cell.new( 14, -11, 31, 1), Cell.new( 19,   6, 31, 1), Cell.new( 11,  17, 31, 1),
		Cell.new( -6,  19, 31, 1), Cell.new(-17,  11, 31, 1), Cell.new(-19,  -6, 31, 1), Cell.new(-11, -17, 31, 1)]),
		Pose.new(4, [Cell.new( 11, -17, 31, 1), Cell.new( 19,  -6, 31, 1), Cell.new( 17,  11, 31, 1), Cell.new(  6,  19, 31, 1),
		Cell.new(-11,  17, 31, 1), Cell.new(-19,   6, 31, 1), Cell.new(-17, -11, 31, 1), Cell.new( -6, -19, 31, 1)])
	])


static func get_clip(source_tactic_id: int):
	match source_tactic_id:
		0x01, 0x02:
			return fire
		0x03, 0x04, 0x05:
			return tall_fire
		0x06, 0x07:
			return water
		0x08, 0x09, 0x0A:
			return cascade
		0x10, 0x11, 0x12, 0x13, 0x14:
			return recovery
		0x0B, 0x0C:
			return logs
		0x0D, 0x0E, 0x0F:
			return rocks
		0x34:
			return revival
		_:
			return null


static func frames(source_tactic_id: int) -> int:
	_ensure_data()
	var clip = get_clip(source_tactic_id)
	return 0 if clip == null else clip.frame_count


static func bottom(source_tactic_id: int) -> int:
	_ensure_data()
	var clip = get_clip(source_tactic_id)
	return 0 if clip == null else clip.bottom


static func draw(screen, source_tactic_id: int, center: Vector2i, age: int, mirror: bool) -> void:
	_ensure_data()
	var clip = get_clip(source_tactic_id)
	if clip == null or age < 0 or age >= clip.frame_count:
		return
	for pose in clip.poses:
		if age >= pose.frames:
			age -= pose.frames
			continue

		if pose.cells.is_empty():
			return
		if screen is UiScene and screen.battle_scene != null:
			_draw_pose_sprite(screen, pose, clip.palette, center, mirror)
		else:
			_paint_cells(screen, pose, clip.palette, center, mirror)
		return


static func _draw_pose_sprite(screen: UiScene, pose: Pose, palette: Array, center: Vector2i, mirror: bool) -> void:
	if pose.texture == null:
		for cell in pose.cells:
			var rect := Rect2i(cell.x, cell.y, 8, 8)
			pose.bounds = pose.bounds.merge(rect) if pose.bounds.has_area() else rect
		var canvas := PoseCanvas.new()
		canvas.image = Image.create_empty(pose.bounds.size.x, pose.bounds.size.y, false, Image.FORMAT_RGBA8)
		canvas.image.fill(Color.TRANSPARENT)
		_paint_cells(canvas, pose, palette, -pose.bounds.position, false)
		pose.texture = ImageTexture.create_from_image(canvas.image)
	var offset := pose.bounds.position
	if mirror:
		offset.x = -pose.bounds.end.x
	screen.battle_scene.place_sprite("Battle Effect", pose.texture, Rect2(Vector2.ZERO, pose.bounds.size),
		center + offset + Vector2i(screen.center_offset_x, 0), mirror, false, Color.WHITE, screen.next_order())


static func _paint_cells(screen, pose: Pose, palette: Array, center: Vector2i, mirror: bool) -> void:
	for i in range(pose.cells.size() - 1, -1, -1):
		var cell: Cell = pose.cells[i]
		var projected_x: int = -cell.x - 8 if mirror else cell.x
		draw_tile(screen, tiles[cell.tile], palette, center.x + projected_x, center.y + cell.y,
			((cell.flip & 1) != 0) != mirror, (cell.flip & 2) != 0)


static func draw_tile(screen, tile: Tile, palette: Array, x: int, y: int,
		flip_x: bool, flip_y: bool) -> void:
	for row in 8:
		var shift: int = (row if flip_y else 7 - row) * 8
		var low: int = (tile.low_plane >> shift) & 0xFF
		var high: int = (tile.high_plane >> shift) & 0xFF
		var run_start := 0
		var run_color := 0
		for column in range(0, 9):
			var bit: int = column if flip_x else 7 - column
			var color: int = ((low >> bit) & 1 | ((high >> bit) & 1) << 1) if column < 8 else 0
			if color == run_color:
				continue
			if run_color != 0:
				screen.fill(x + run_start, y + row, column - run_start, 1,
					PaletteDisplay.color(palette[run_color]))
			run_start = column
			run_color = color

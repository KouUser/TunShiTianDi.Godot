extends RefCounted
class_name RomBlockTile

## 地图图形类别：0世界 1房屋 2洞窟 3宫城 4山寨 5村镇 6特殊。
var category: int = 0
## 原 ROM 地块编号 0x00-0xFF。
var block: int = 0
## 行走/碰撞码：小于0x10可走，0x0E入口，0x0F楼梯或出口，0x10及以上阻挡。
var behavior: int = 0
## 水面动画覆盖的8x8四分块：1左上 2右上 4左下 8右下。
var water_mask: int = 0
## 水面动画所用的子调色板 0-3。
var water_palette: int = 0

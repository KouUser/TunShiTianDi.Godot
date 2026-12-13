extends RefCounted
class_name NpcSpawn

## ROM NPC 表序号，决定对白和出现条件，请勿修改。
var npc_index: int = 0
## 同屏 NPC 槽位。
var slot: int = 0
## 外观人物编号 00-EF，运行时按人物目录取外观。
var general_id: int = 0
## 对白编号（只读参考）。
var text1: int = 0
## 对白编号（只读参考）。
var text2: int = 0
var cell: Vector2i = Vector2i.ZERO

class_name RosterPolicy
extends Resource

## 武将编号与图鉴一致。编辑默认资源即可调整限制，玩家进度仍保存在各自的存档里。
@export_group("编成所")
## 无法手动寄存的武将。剧情离队独立处理。
@export var protected_from_storage: Array[int]
## 允许寄存但需要保留身份的剧情武将也应列在这里。
@export var protected_from_dismissal: Array[int]

@export_group("剧情与野战")
## 三城攻克后驻守青州，接管徐州后才可在野外招降。
@export var xuzhou_recruits: Array[int]
## 长沙战后留在当地的剧情武将。
@export var changsha_officers: Array[int]
## 司马懿兵变后首次回城时解锁。
@export var sima_recruits: Array[int]
## 吕布在不同战役中的敌方编号，归属以入队身份为准。
@export var lu_bu_identities: Array[int]

class_name SupplementalItems
extends RefCounted

const CRITICAL_PILL: int = 0x38
const CRITICAL_PILL_IDS := [0x35, 0x36, 0x37, CRITICAL_PILL]
const CAMPING_TENT: int = 0x70
const TACTICS_PILL: int = 0x71
const STRATEGY_RESTORE_LIMIT: int = 30

# shopLookupLate 中的道具店货单编号。六城各用独立货单，徐州和青州等共用的货单不加丹药。
const CRITICAL_PILL_SHOPS := [14, 20, 35] # 冀州、长沙、汝南
const TACTICS_PILL_SHOPS := [9, 25, 31] # 南阳、成都、建业


static func configure_shop_pills(shops: Array) -> void:
	for shop in shops:
		# 会心丹有四个旧编号。商店统一卖 0x38，保留其他商品的原有顺序。
		var stock: Array[int] = shop.item_ids
		for i in range(stock.size() - 1, -1, -1):
			if stock[i] in CRITICAL_PILL_IDS or stock[i] == TACTICS_PILL:
				stock.remove_at(i)
		if shop.id in CRITICAL_PILL_SHOPS:
			stock.append(CRITICAL_PILL)
		elif shop.id in TACTICS_PILL_SHOPS:
			stock.append(TACTICS_PILL)


static func contains(item_id: int) -> bool:
	return item_id == CAMPING_TENT or item_id == TACTICS_PILL

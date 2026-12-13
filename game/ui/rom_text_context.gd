extends RefCounted
class_name RomTextContext

var actor_id: int = -1        # $4A -> $60A8, F5
var target_id: int = -1       # $4B -> $60A8, F4 / D549
var secondary_id: int = -1    # $4C -> $60A8, F6
var speaker_id: int = -1      # $72 -> $05F0, F7
var item_id: int = -1         # $4D, F3; $8262 acquired item
var previous_item_id: int = -1 # $6E, D59F, e.g. replaced equipment
var acquired_item_id: int = -1 # Search pending6E, independent of discarded4D.
var acquired_amount = null    # long? Already committed search currency; formatting is pure.
var tactic_id: int = -1       # $4D, D565
var amount = null            # long? original decimal scratch buffer $0104..010A
var price = null             # long?
var experience_reward = null  # long?
var gold_reward = null        # long?
var food_reward = null        # long?
var inn_price = null          # long?
var remaining_experience = null  # long?
var selection_index = null    # int?
var talking_npc_local_x = null  # int?
# D58A indexes the bank0C A100/A140 name table using $4D. No inference
# from analyst map labels: caller supplies a verified decoded name.
var name_table_value = null    # String 或 null
var party_order = null        # $6090[0..6], optional override of state.formation（int Array 或 null）

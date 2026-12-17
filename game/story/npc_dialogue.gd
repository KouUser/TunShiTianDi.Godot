class_name NpcDialogue
extends RefCounted

## 只在说话时选正文。沿用原编号的头像、首次交谈位、选择和事件回调，不改共享数据。
const Flags := CampaignContracts.CampaignFlags


static func text_for(id: int, state: GameState, original: String) -> String:
	if id <= 0x0C7 or id == 0x1E2:
		return _yellow_turbans(id, state, original)
	if id <= 0x104 or id in [0x118, 0x288]:
		return _dong_zhuo(id, state, original)
	if id <= 0x183 or id in [0x26F, 0x289, 0x2A3, 0x2A4]:
		return _yuan_brothers(id, state, original)
	if id <= 0x1CE or id in [0x28A, 0x2A1, 0x2A2]:
		return _jingzhou(id, state, original)
	return _shu_wu_wei(id, state, original)


static func _yellow_turbans(id: int, state: GameState, original: String) -> String:
	# 青州可以先打。三处初战告捷后张角会反攻，直到正面或密道复战获胜才算平定。
	var settled := SiegeRules.is_owned(state, 3) or state.flag(Flags.TAO_QIAN_SUCCESSION)
	var counterattack := not settled and state.flag(Flags.map_variant(0))
	match id:
		0x089 when settled:
			return "当初我也嚷着要去打黄巾。如今贼人散了，我还是帮家里种田吧。"
		0x08D when settled:
			return "在下<F8:D021>，这位是我兄弟<F8:D421>。我兄弟二人也想投军，将军肯收下我们吗？"
		0x090 when state.flag(Flags.TAO_QIAN_SUCCESSION):
			return "陶公把徐州托付给了刘备大人。咱们还记着他老人家的好呢。"
		0x095 when settled:
			return "将军替我一家老小报了仇。明日上坟，我总算能告诉他们了。"
		0x096:
			if counterattack:
				return "青州又丢了！这回连张角也来了！"
			if settled or SiegeRules.is_owned(state, 0):
				return "北边青州城的黄巾旗，总算换下来了。"
		0x097:
			if settled:
				return "三城的路都通了，商旅又多起来了。"
			if counterattack:
				return "张家三兄弟又聚到青州去了。将军可得当心！"
			if SiegeRules.is_owned(state, 0) or SiegeRules.is_owned(state, 1) or SiegeRules.is_owned(state, 2):
				return "听说义军打了胜仗！余下的黄巾贼也得早些除掉才好。"
		0x098 when settled:
			return "在下<F7>，久仰将军大名。可否让我随军效力？"
		0x0A7 when SiegeRules.is_owned(state, 4):
			return "方才还在城里逞威风的马元义，叫将军收拾了！"
		0x0A8 when SiegeRules.is_owned(state, 1):
			return "都说张宝有妖术，还不是守不住大兴山！"
		0x0AD when SiegeRules.is_owned(state, 1):
			return "饶命！连大兴山的张宝大人都败了，我哪还敢跟诸位作对！"
		0x0B2 when state.flag(Flags.TAO_QIAN_SUCCESSION):
			return "陶公没看错人。把徐州交给刘备大人，我们也放心了。"
		0x0B3 when settled:
			return "我儿陈登也练过几年武艺，将军可愿带他出去见见世面？"
		0x0B8 when SiegeRules.is_owned(state, 2):
			return "往南便是铁门峡。听说义军已经拿下了那座城寨！"
		0x0BC when SiegeRules.is_owned(state, 2):
			return "张角连老巢都丢了，这回还能往哪儿逃？"
		0x0BD when state.flag(Flags.TAO_QIAN_SUCCESSION):
			return "咱们能有今日，多亏了当年那支义军。"
		0x0C1 when SiegeRules.is_owned(state, 2) and not counterattack and not settled:
			return "铁门峡虽已攻下，张角却逃了。别让他再聚起人马来！"
		0x1E2 when state.flag(Flags.map_variant(1)):
			return "河上有桥了！这下能从密道绕到青州城后了。"
	return original


static func _dong_zhuo(id: int, state: GameState, original: String) -> String:
	var defeated := SiegeRules.is_owned(state, 0x0D)
	match id:
		0x0D7 when SiegeRules.is_owned(state, 7):
			return "当年若非袁术误了军粮，孙家何至于在这里吃败仗！"
		0x0D8 when SiegeRules.is_owned(state, 7):
			return "前面就是虎牢关。连吕布都没能守住它！"
		0x0D9 when SiegeRules.is_owned(state, 7):
			return "听说诸位助曹军拿下了虎牢关，这仗可真不容易！"
		0x0E6, 0x0E8:
			if defeated:
				return "董卓一倒，他手下的将领也都各奔东西了。"
			if state.owns_character(0xBC):
				return "吕布竟肯投到将军帐下！往后可得提防他的反复。"
			if state.has_item(0x19):
				return "吕布最爱宝刀。下回阵前相见，何不把七星刀赠给他？"
		0x0E7, 0x0EE when state.flag(CampaignKeyEvents.gold_cache_flag()):
			return "七星刀既已取出，如何用它，就看将军的了。"
		0x0F1 when state.owns_character(0xBC) or defeated:
			return "自打吕布走了，就再没人来这里翻箱倒柜了。"
		0x0F5 when state.owns_character(0xBC) or defeated:
			return "想当初，吕布为了那把七星刀，把这里翻了个遍。"
		0x0F3 when state.flag(CampaignKeyEvents.gold_cache_flag()):
			return "听说王允大人府里那把宝刀，已经有了主人。"
		0x0F4 when state.flag(Flags.FAQIU_SEAL_FOUND):
			return "两池之间那枚官印，原来让将军找到了！"
		0x0F7 when defeated:
			return "当年追击董卓的曹军中，还有专门掘墓取财的发丘中郎将呢！"
		0x0F8 when defeated:
			return "长安传来捷报，董卓已死！可惜咱们的洛阳城啊……"
		0x101 when defeated:
			return "往西便是长安。董卓逃到那里，终究还是没能保住性命。"
		0x104 when defeated:
			return "逆贼董卓伏诛，天子总算可以安心了！"
		0x102 when defeated or state.flag(Flags.place_exited(0x09)):
			return "曹操大人已护着天子脱险，大伙儿总算能松口气了。"
		0x118 when defeated:
			return "在下王贵，特地赶来投军。将军可愿收留我？"
		0x288 when defeated:
			return "董卓已除，诸位辛苦了。如今长安初定，百姓还要仰仗诸位。"
	return original


static func _yuan_brothers(id: int, state: GameState, original: String) -> String:
	var nanyang := SiegeRules.is_owned(state, 0x13)
	var jizhou := state.flag(Flags.story_bit(4)) or SiegeRules.is_owned(state, 0x1A)
	match id:
		0x10D when nanyang:
			return "袁术的皇帝梦也醒了。只盼往后少些这样的人。"
		0x10E when nanyang:
			return "董卓和袁术都倒了，这世道也该好起来了吧？"
		0x110 when jizhou:
			return "当年袁家兄弟声势那样大，到头来又如何？"
		0x113 when nanyang:
			return "往西走就是南阳。自打袁术兵败，来往的商人又多了。"
		0x12F when nanyang:
			return "这里是宛城。袁术一败，咱们才算熬出了头。"
		0x132 when SiegeRules.is_owned(state, 0x0F):
			return "听说守淮南的纪灵也败了，袁军没能守住这座城。"
		0x146 when state.flag(Flags.npc_spoken(0x0E, 0)):
			return "先生肯见诸位，我这封介绍信也就没白写。"
		0x150:
			if state.owns_character(0xD5):
				return "孔明既已出山，遇事不妨多听听他的主张。"
			if state.owns_character(0x9D):
				return "凤雏已在将军帐下。将军可曾听他谈起伏龙？"
		0x155:
			if jizhou:
				return "冀州传来捷报，袁绍败了！这下南阳能过安稳日子了。"
			if SiegeRules.is_owned(state, 0x48):
				return "袁军这一回虽已退去，冀州还在袁绍手里。"
			if not state.flag(Flags.YUAN_SHU_EXECUTED):
				return "<F6>大人，袁术已投奔兄长袁绍。\n听说袁军要来夺回南阳，还请多加提防！"
		0x15E when not state.flag(Flags.YUAN_SHU_EXECUTED):
			return "<F6>，我乃渤海太守袁绍！\n我弟袁术已把南阳之事尽数告知。\n今日我来会会你！"
		0x156 when jizhou:
			return "当初我说在城外瞧见了袁术，你们还不信呢！"
		0x16A, 0x16B when jizhou:
			return "冀州的袁家大旗，前些日子也倒了。"
		0x16C, 0x16D when jizhou:
			return "袁家的兵马散了，再也没人来这里拉壮丁了。"
		0x161 when jizhou:
			return "往东就是冀州城。从前袁绍坐镇那里，如今已换了旗号。"
		0x162 when jizhou:
			return "当年袁绍帐下，数颜良、文丑的名声最响。"
		0x166 when state.owns_character(0xD6) or state.flag(Flags.story_bit(0x11)):
			return "那你也知道单福就是徐庶了吧？"
		0x168, 0x169 when state.owns_character(0xD6) or state.flag(Flags.story_bit(0x11)):
			return "徐庶先生从前就住在那儿。为了躲避官府，他才改名叫单福。"
		0x171, 0x173:
			if state.flag(Flags.story_bit(0x11)):
				return "单福便是徐庶。他已辞别刘备大人，不在洞里了。"
			if state.owns_character(0xD6):
				return "将军身边那位徐庶先生，就是从前住在洞里的单福啊。"
		0x176 when jizhou:
			return "袁兵走了，我也敢出门了。"
		0x177 when jizhou:
			return "听说冀州平定了，这下夜里能睡个好觉了。"
		0x178 when jizhou:
			return "这回我可认得了，诸位是刘备军的将士！"
		0x17A when jizhou:
			return "从前一听见马蹄声，就怕是袁绍的兵。如今可不怕了！"
		0x183 when state.flag(Flags.npc_spoken(0x14, 0)):
			return "城外那位僧人总算见着将军了。"
		0x26F when jizhou:
			return "南阳、冀州都已安定。这一路，诸位辛苦了！"
		0x26F when SiegeRules.is_owned(state, 0x48):
			return "此番虽已击退袁军，袁绍仍据冀州，诸位不可轻敌。"
		0x289 when nanyang:
			return "南阳百姓得脱袁术之苦，多亏诸位。"
		0x2A3, 0x2A4 when jizhou:
			return "冀州已定，诸位不必再为袁绍分心了。"
	return original


static func _four_counties(state: GameState) -> bool:
	return state.flag(Flags.story_bit(5)) or (state.flag(Flags.story_bit(0x0E))
			and SiegeRules.is_owned(state, 0x1C) and SiegeRules.is_owned(state, 0x1E)
			and SiegeRules.is_owned(state, 0x1F))


static func _jingzhou(id: int, state: GameState, original: String) -> String:
	match id:
		0x197 when state.flag(Flags.story_bit(0x0E)):
			return "桂阳的路又通了。从前那边常有伏兵，谁敢独自赶路啊！"
		0x19A when state.flag(Flags.story_bit(0x0E)):
			return "我就说赵范信不得，幸好将军平安归来。"
		0x1A5 when _four_counties(state):
			if _wu_invasion(state):
				return "东吴趁乱来犯，还请将军守住荆州！"
			return "四郡的仗打完了，乡亲们又能下田了。"
		0x1A7 when _four_counties(state):
			return "将军好不容易平定了四郡，千万别让百姓再遭兵灾了。"
		0x1AD when _wu_invasion(state):
			return "吴军打来了！大伙儿快去避一避！"
		0x1A6 when SiegeRules.is_owned(state, 0x1C):
			return "连邢道荣也没能守住零陵。将军这一路真是势如破竹！"
		0x1B1 when state.owns_character(0x41):
			return "我说的那位老将，正是将军帐下的黄忠！"
		0x1B2 when SiegeRules.is_owned(state, 0x1F):
			return "长沙也打下来了！那里的守军可不好对付。"
		0x1B3 when state.owns_character(0x9D):
			return "原来传说中的凤雏，当真跟着将军出山了！"
		0x1C6 when state.flag(Flags.story_bit(0x13)):
			return "零陵已经夺回来了，城里的亲人也捎来了平安信。"
		0x1C9:
			if state.flag(Flags.story_bit(0x13)) and state.flag(Flags.story_bit(0x14)):
				return "两城都收复了，荆州又能过安生日子了。"
			if state.flag(Flags.story_bit(0x13)):
				return "零陵已经收复，武陵还在吴军手里。请将军速去相救！"
			if state.flag(Flags.story_bit(0x14)):
				return "武陵已经收复，零陵还在吴军手里。请将军速去相救！"
		0x28A:
			if state.flag(Flags.story_bit(4)) and _four_counties(state):
				return "冀州、荆州都已平定，诸位一路辛苦了。"
			if state.flag(Flags.story_bit(4)):
				return "冀州已定，荆州四郡还得请诸位费心。"
			if _four_counties(state):
				return "荆州四郡已定，袁绍还据着冀州。请诸位早作准备。"
		0x2A1, 0x2A2 when _four_counties(state):
			return "荆州四郡已经平定，百姓们总算能回家了。"
	return original


static func _wu_invasion(state: GameState) -> bool:
	return state.flag(Flags.story_bit(0x12)) and not (
			state.flag(Flags.story_bit(0x13)) and state.flag(Flags.story_bit(0x14)))


static func _shu_wu_wei(id: int, state: GameState, original: String) -> String:
	match id:
		0x202, 0x204, 0x31D when state.flag(Flags.story_bit(0x15)):
			return "刘璋大人已经脱险了！将军来得真及时。"
		0x205 when SiegeRules.is_owned(state, 0x24):
			return "雒城也已归了刘备大人，往来的路好走多了。"
		0x21E when state.flag(Flags.story_bit(0x12)):
			return "自打咱们在蜀中站稳了脚，成都一天比一天热闹。"
		0x220, 0x29A when state.place == CaoCaoTomb.CHENGDU and CaoCaoTomb.open(state):
			return CaoCaoTomb.clue(state)
		0x263 when state.flag(0x607E5D) or state.flag(Flags.story_bit(0x12)):
			return "当初盼着刘备大人来成都，如今这盼头可算成真了。"
		0x232, 0x233, 0x23C when state.flag(Flags.place_changed(0x5C)):
			return "水口堵住了！从建安往南，又能走到会稽了。"
		0x245 when SiegeRules.is_owned(state, 0x2D):
			return "从前镇守吴城的诸葛瑾，正是孔明的兄长。"
		0x252 when SiegeRules.is_owned(state, 0x36):
			return "当年孙权和陆逊还一同从这里回建业呢……"
		0x25B when SiegeRules.is_owned(state, 0x36):
			return "建业已经易主，孙家三代打下的江山，到底没能守住。"
		0x25C when SiegeRules.is_owned(state, 0x36):
			return "往东北走就是建业，孙权当年就住在那里。"
		0x299 when SiegeRules.is_owned(state, 0x36):
			return "东吴的仗打完了，往来蜀地的商船也渐渐多了。"
		0x275 when SiegeRules.is_owned(state, 0x37):
			return "东北方的广陵已经换了汉军的旗号。"
		0x276, 0x2BD when SiegeRules.is_owned(state, 0x3D):
			return "听说司马懿在汝南起兵，连曹丕也死在了他手里。"
		0x28D, 0x316 when SiegeRules.is_owned(state, 0x27):
			return "蜀中已定，诸位辛苦了。"
		0x28E, 0x27E when SiegeRules.is_owned(state, 0x36):
			return "江东已定，诸位辛苦了。"
		0x2E4 when state.is_battle_won(0x46):
			return "司马家的两位公子联手设伏，还是让汉军破了阵。"
		0x2E1 when state.flag(Flags.story_bit(0x1D)):
			return "洛阳传来捷报，司马懿的大军全散了！"
		0x2E2 when state.flag(Flags.story_bit(0x1D)):
			return "这下去洛阳，总算不用再担心路上有伏兵了。"
		0x2E5 when state.flag(Flags.story_bit(0x1D)):
			return "司马懿算来算去，到头来还是没能坐上皇位。"
		0x2E6 when state.flag(Flags.story_bit(0x1D)):
			return "这一仗总算打完了！我得去城门口等我儿子回来。"
		0x277, 0x290 when state.flag(Flags.story_bit(0x1D)):
			return "天下重归一统，诸位辛苦了！"
	return original

class_name MahjongPlayer
extends RefCounted

# 玩家的发出操作指令后，所有的逻辑都由服务端处理，客户端只负责输入信息，然后根据服务端中的快照来更新UI

# 玩家基本信息
# NOTE：后面可以加入从微信SDK接入的 [微信头像]
var peer_id: int
var name: String
var is_ready: bool = false
var is_dealer: bool = false  # 是否为庄家

# 牌组数据
var hand_cards: Array[MahjongCard] = []      # 手牌（私有）
var peng_cards: Array[Array] = []            # 碰牌组（公开）
var gang_cards: Array[Array] = []            # 杠牌组（公开）
var hu_cards: Array[MahjongCard] = []        # 可胡牌列表（私有）- 表示哪些牌可以胡
var winning_card: MahjongCard = null         # 胡牌展示（公开）- 胡牌后实际胡到的单张牌
var discarded_cards: Array[MahjongCard] = [] # 打出的牌（公开）

# NOTE:  后面添加 [羁绊] 和 [海克斯] 的数据在这儿

# 游戏状态：由服务端来控制
var current_turn: bool = false  # 是否轮到该玩家
var can_peng: bool = false      # 是否可以碰
var can_gang: bool = false      # 是否可以杠
var can_hu: bool = false        # 是否可以胡
var has_won: bool = false       # 是否已胡牌

func _init(p_peer_id: int, p_name: String = ""):
	peer_id = p_peer_id
	name = p_name if p_name != "" else "玩家" + str(p_peer_id)

# 添加手牌
func add_hand_card(card: MahjongCard):
	hand_cards.append(card)
	sort_hand_cards()

# 移除手牌
func remove_hand_card(card_index: int) -> MahjongCard:
	if card_index >= 0 and card_index < hand_cards.size():
		return hand_cards.pop_at(card_index)
	return null

# 移除指定的手牌
func remove_hand_card_by_card(card: MahjongCard) -> bool:
	for i in range(hand_cards.size()):
		if hand_cards[i].equals(card):
			hand_cards.remove_at(i)
			return true
	return false

# 手牌排序
func sort_hand_cards():
	hand_cards.sort_custom(func(a: MahjongCard, b: MahjongCard): return a.compare_to(b) < 0)

# 添加碰牌组
func add_peng_group(cards: Array[MahjongCard]):
	if cards.size() == 3:
		peng_cards.append(cards)

# 添加杠牌组
func add_gang_group(cards: Array[MahjongCard]):
	if cards.size() == 4:
		gang_cards.append(cards)

# 打出牌
func discard_card(card_index: int) -> MahjongCard:
	var card = remove_hand_card(card_index)
	if card:
		discarded_cards.append(card)
	return card

# ========== 客户端数据操作方法（由服务端结果驱动） ==========

# 根据服务端结果执行碰牌操作
func apply_peng_result(target_card: MahjongCard, peng_group: Array[MahjongCard]):
	# 从手牌中移除对应的牌
	for card in peng_group:
		if card.equals(target_card):
			continue  # 跳过目标牌（来自其他玩家）
		remove_hand_card_by_card(card)
	
	# 添加碰牌组
	add_peng_group(peng_group)

# 根据服务端结果执行杠牌操作
func apply_gang_result(target_card: MahjongCard, gang_group: Array[MahjongCard]):
	# 从手牌中移除对应的牌
	for card in gang_group:
		if card.equals(target_card):
			continue  # 跳过目标牌（来自其他玩家）
		remove_hand_card_by_card(card)
	
	# 添加杠牌组
	add_gang_group(gang_group)

# 根据服务端结果执行自摸杠操作
func apply_self_gang_result(gang_group: Array[MahjongCard]):
	# 从手牌中移除四张相同的牌
	for card in gang_group:
		remove_hand_card_by_card(card)
	
	# 添加杠牌组
	add_gang_group(gang_group)

# 重置玩家状态（新局开始），在重置的时候，后面添加的分数不用重置，只重置round内的内容
func reset_for_new_round():
	hand_cards.clear()
	peng_cards.clear()
	gang_cards.clear()
	hu_cards.clear()
	winning_card = null  # 重置胡牌展示
	discarded_cards.clear()
	current_turn = false
	can_peng = false
	can_gang = false
	can_hu = false
	has_won = false

# 复杂数据都做了序列化
# 获取公开信息（用于发送给其他玩家）
func get_public_info() -> Dictionary:
	return {
		"peer_id": peer_id,
		"name": name,
		"is_ready": is_ready,
		"is_dealer": is_dealer,
		"hand_card_count": hand_cards.size(),
		"peng_cards": serialize_card_groups(peng_cards),
		"gang_cards": serialize_card_groups(gang_cards),
		"winning_card": _get_winning_card_data(),
		"discarded_cards": serialize_cards(discarded_cards),
		"current_turn": current_turn,
		"can_peng": can_peng,
		"can_gang": can_gang,
		"can_hu": can_hu,
		"has_won": has_won
	}

# 获取私有信息（发送给玩家自己）
# 后面 [海克斯] 和 [羁绊] 的收益都在这个private_info中
func get_private_info() -> Dictionary:
	var info = get_public_info()
	info["hand_cards"] = serialize_cards(hand_cards)
	info["hu_cards"] = serialize_cards(hu_cards)  # 可胡牌列表只对玩家自己可见
	return info

# 序列化牌组
func serialize_cards(cards: Array[MahjongCard]) -> Array:
	var result = []
	for card in cards:
		result.append(card.to_dict())
	return result

# 序列化单张牌
func serialize_card(card: MahjongCard) -> Dictionary:
	if card:
		return card.to_dict()
	else:
		return {}

# 获取胡牌展示数据（避免三元操作符类型兼容性问题）
func _get_winning_card_data():
	if winning_card != null:
		return serialize_card(winning_card)
	else:
		return null

# 序列化牌组数组
func serialize_card_groups(card_groups: Array[Array]) -> Array:
	var result = []
	for group in card_groups:
		var group_data = []
		for card in group:
			group_data.append(card.to_dict())
		result.append(group_data)
	return result

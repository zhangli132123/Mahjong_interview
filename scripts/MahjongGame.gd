class_name MahjongGame
extends RefCounted

# 麻将游戏类 - 负责游戏逻辑的处理，负责进入正式牌局后的所有游戏内容

# 游戏状态枚举
enum GameState {
	WAITING,    # 等待玩家
	DEALING,    # 发牌中
	PLAYING,    # 游戏中
	ROUND_END,  # 小局结束
	GAME_END    # 大局结束
}

# 游戏配置
const ROUNDS_PER_GAME = 12  # 每局12小局
const CARDS_PER_SUIT = 9    # 每种花色9张牌
const SUITS_COUNT = 3       # 3种花色
const TOTAL_CARDS = CARDS_PER_SUIT * SUITS_COUNT * 4  # 总牌数108张
const HAND_CARDS_COUNT = 13  # 每人13张手牌

# 游戏状态
var current_state: GameState = GameState.WAITING
var players: Array[MahjongPlayer] = []
var current_player_index: int = 0  # 当前正在操作的玩家索引
var dealer_index: int = 0  # 庄家索引
var current_round: int = 0  # 当前小局数
var deck: Array[MahjongCard] = []  # 牌堆
var last_discarded_card: MahjongCard = null  # 最后打出的牌
var last_discard_player_index: int = -1  # 最后打牌的玩家索引
var player_discarded_cards: Array[Array] = []  # 每个玩家各自打出的牌 [玩家0的牌, 玩家1的牌, 玩家2的牌, 玩家3的牌]
var player_positions: Dictionary = {}  # 玩家ID到位置的映射 {peer_id: position_index}
var room_snapshot: Dictionary = {}  # 房间快照数据

# 信号
signal game_state_changed(new_state: GameState)
signal player_turn_changed(player_index: int)
signal card_discarded(player_index: int, card: MahjongCard)
signal round_ended(winner_index: int)
signal game_ended()

func _init():
	pass

# 添加玩家
func add_player(peer_id: int, player_name: String = "") -> bool:
	if players.size() >= 4:
		return false
	
	var player = MahjongPlayer.new(peer_id, player_name)
	var position_index = players.size()  # 当前位置索引
	players.append(player)
	
	# 维护玩家位置映射
	player_positions[peer_id] = position_index
	
	# 更新房间快照
	update_room_snapshot()
	
	return true

# 移除玩家
func remove_player(peer_id: int) -> bool:
	for i in range(players.size()):
		if players[i].peer_id == peer_id:
			players.remove_at(i)
			
			# 重新构建玩家位置映射
			player_positions.clear()
			for j in range(players.size()):
				player_positions[players[j].peer_id] = j
			
			# 更新房间快照
			update_room_snapshot()
			
			return true
	return false

# 获取玩家
func get_player(peer_id: int) -> MahjongPlayer:
	for player in players:
		if player.peer_id == peer_id:
			return player
	return null

# 获取玩家索引
func get_player_index(peer_id: int) -> int:
	for i in range(players.size()):
		if players[i].peer_id == peer_id:
			return i
	return -1

# 检查是否可以开始游戏
func can_start_game() -> bool:
	if players.size() != 4:
		return false
	
	for player in players:
		if not player.is_ready:
			return false
	
	return true

# 开始游戏（第一小局）
func start_game():
	if not can_start_game():
		return false
	
	current_round = 0
	# 随机选择庄家
	dealer_index = randi() % players.size()
	players[dealer_index].is_dealer = true
	
	start_new_round()
	return true

# 开始新的一局（又一小局）
func start_new_round():
	current_round += 1
	current_state = GameState.DEALING
	game_state_changed.emit(current_state)
	
	# 重置所有玩家状态
	for player in players:
		player.reset_for_new_round()
	
	# 初始化每个玩家的打牌记录
	player_discarded_cards.clear()
	for i in range(4):
		player_discarded_cards.append([])
	
	# 创建并洗牌
	create_deck()
	shuffle_deck()
	
	# 发牌（每个人发的13张，后面单独给庄家多发一张）
	deal_cards()
	
	# 设置当前玩家为庄家
	current_player_index = dealer_index
	players[current_player_index].current_turn = true
	
	# 庄家摸第14张牌开始游戏
	var dealer_card = draw_card(dealer_index)
	if dealer_card:
		print("DEBUG: 庄家摸到第14张牌: ", dealer_card.to_dict())
	
	current_state = GameState.PLAYING
	game_state_changed.emit(current_state)
	player_turn_changed.emit(current_player_index)
	
	# 更新房间快照
	update_room_snapshot()

# 创建牌堆
func create_deck():
	deck.clear()
	var card_id = 0
	
	# 每种牌4张
	for suit in range(MahjongCard.Suit.size()):
		for rank in range(1, CARDS_PER_SUIT + 1):
			for _i in range(4):
				var card = MahjongCard.new(suit as MahjongCard.Suit, rank, card_id)
				deck.append(card)
				card_id += 1

# 洗牌
func shuffle_deck():
	# 随机交换两张牌的位置，一共交换108次
	for i in range(deck.size()):
		var j = randi() % deck.size()
		var temp = deck[i]
		deck[i] = deck[j]
		deck[j] = temp

# 发牌
func deal_cards():
	# 每个玩家发13张牌
	for _round in range(HAND_CARDS_COUNT):
		for player in players:
			if deck.size() > 0:
				var card = deck.pop_back()
				player.add_hand_card(card)

# 摸牌
func draw_card(player_index: int) -> MahjongCard:
	if deck.size() == 0:
		return null
	
	var card = deck.pop_back()
	players[player_index].add_hand_card(card)
	return card

# 处理玩家操作（上层的调用函数，只有在服务端才能执行，相当于这个函数也是只有服务端能运行）
func process_player_action(peer_id: int, action_data: Dictionary) -> Dictionary:
	# 根据peer_id，找到在players中的Index
	var player_index = get_player_index(peer_id)
	if player_index == -1:
		return {"success": false, "error": "玩家不存在"}
	
	var _player = players[player_index]  # 添加下划线前缀表示故意未使用
	var action_type = action_data.get("type", "")
	
	match action_type:
		"play":
			return process_play_action(player_index, action_data)
		"draw":
			return process_draw_action(player_index, action_data)
		"peng":
			return process_peng_action(player_index, action_data)
		"gang":
			return process_gang_action(player_index, action_data)
		"win":
			return process_win_action(player_index, action_data)
		"pass":
			return process_pass_action(player_index)
		_:
			return {"success": false, "error": "未知操作类型"}

# 处理出牌操作
func process_play_action(player_index: int, action_data: Dictionary) -> Dictionary:
	var player = players[player_index]
	
	# 检查是否轮到该玩家
	if not player.current_turn:
		return {"success": false, "error": "不是你的回合"}
	
	var card_index = action_data.get("card_index", -1)
	if card_index < 0 or card_index >= player.hand_cards.size():
		return {"success": false, "error": "无效的牌索引"}
	
	# 出牌
	var discarded_card = player.discard_card(card_index)
	if not discarded_card:
		return {"success": false, "error": "出牌失败"}
	
	last_discarded_card = discarded_card
	last_discard_player_index = player_index
	
	# 记录该玩家打出的牌
	if player_index < player_discarded_cards.size():
		player_discarded_cards[player_index].append(discarded_card)
	
	# 检查其他玩家是否可以碰、杠、胡
	update_player_actions(discarded_card, player_index)
	
	# 如果没有人可以操作，则轮到下一个玩家
	if not has_pending_actions():
		next_turn()
	
	# 更新房间快照
	update_room_snapshot()
	
	card_discarded.emit(player_index, discarded_card)
	
	return {
		"success": true,
		"card": discarded_card.to_dict(),
		"next_actions": get_available_actions()
	}

# 处理摸牌操作
func process_draw_action(player_index: int, _action_data: Dictionary) -> Dictionary:
	var player = players[player_index]
	
	if not player.current_turn:
		return {"success": false, "error": "不是你的回合"}
	
	var card = draw_card(player_index)
	if not card:
		# 牌堆已空，结束当前小局（流局）
		end_round(-1)  # -1表示流局，没有胜利者
		return {"success": false, "error": "牌堆已空，小局结束"}
	
	# 检查是否可以胡牌
	if can_player_hu(player):
		player.can_hu = true
	
	# 检查是否可以自摸杠
	var gang_cards = get_player_self_gang_cards(player)
	if gang_cards.size() > 0:
		player.can_gang = true
	
	# 更新房间快照
	update_room_snapshot()
	
	return {
		"success": true,
		"card": card.to_dict(),
		"can_hu": player.can_hu,
		"can_gang": player.can_gang,
		"gang_cards": serialize_cards(gang_cards)
	}

# 处理碰牌操作
func process_peng_action(player_index: int, _action_data: Dictionary) -> Dictionary:
	var player = players[player_index]
	
	if not player.can_peng or not last_discarded_card:
		return {"success": false, "error": "无法碰牌"}
	
	if execute_player_peng(player, last_discarded_card):
		# 清除其他玩家的操作状态（比如自己碰了后，其他玩家就不能胡牌了）
		clear_all_actions()
		
		# 轮到碰牌玩家
		set_current_player(player_index)
		
		# 更新房间快照
		update_room_snapshot()
		
		return {"success": true, "message": "碰牌成功"}
	
	return {"success": false, "error": "碰牌失败"}

# 处理杠牌操作
func process_gang_action(player_index: int, action_data: Dictionary) -> Dictionary:
	var player = players[player_index]
	
	if not player.can_gang:
		return {"success": false, "error": "无法杠牌"}
	
	var card_data = action_data.get("card", {})
	var target_card = MahjongCard.from_dict(card_data)
	
	var success = false
	if last_discarded_card and target_card.equals(last_discarded_card):
		# 杠别人打出的牌
		success = execute_player_gang(player, last_discarded_card)
	else:
		# 自摸杠
		success = execute_player_self_gang(player, target_card)
	
	if success:
		# 杠牌后摸一张牌
		draw_card(player_index)
		
		# 清除其他玩家的操作状态
		clear_all_actions()
		
		# 继续该玩家的回合
		set_current_player(player_index)
		
		# 更新房间快照
		update_room_snapshot()
		
		return {"success": true, "message": "杠牌成功"}
	
	return {"success": false, "error": "杠牌失败"}

# 处理胡牌操作
func process_win_action(player_index: int, action_data: Dictionary) -> Dictionary:
	var player = players[player_index]
	
	if not player.can_hu:
		return {"success": false, "error": "无法胡牌"}
	
	player.has_won = true
	
	# 设置胡到的牌（如果有传入card数据）
	if action_data.has("card") and action_data.card is Dictionary:
		var card_data = action_data.card
		if card_data.has("suit") and card_data.has("rank"):
			player.winning_card = MahjongCard.new(card_data.suit, card_data.rank)
	
	# 检查是否三家胡牌，如果是则结束小局
	if check_should_end_round():
		end_round(player_index)  # 最后胡牌的玩家作为胜利者
	
	# 更新房间快照
	update_room_snapshot()
	
	return {"success": true, "message": "胡牌成功！"}

# 处理过牌操作
func process_pass_action(player_index: int) -> Dictionary:
	var player = players[player_index]
	
	# 清除该玩家的操作状态（现在重置了，但是在每次有新牌打出，都会重新计算player的标志位）
	player.can_peng = false
	player.can_gang = false
	player.can_hu = false
	
	# 检查是否还有其他玩家有操作（通过其他玩家的标志位直接判断）
	if not has_pending_actions():
		next_turn()
	
	# 更新房间快照
	update_room_snapshot()
	
	return {"success": true, "message": "过牌"}
# ==================== 上面是根据UI button点击来执行的方法 ====================





# ==================== 下面是客户端自己调用后，判断自己能不能执行对应的操作 ====================
# 检查玩家是否可以碰指定牌
func can_player_peng_card(player: MahjongPlayer, card: MahjongCard) -> bool:
	var count = 0
	for hand_card in player.hand_cards:
		if hand_card.equals(card):
			count += 1
	return count >= 2

# 检查玩家是否可以杠指定牌
func can_player_gang_card(player: MahjongPlayer, card: MahjongCard) -> bool:
	var count = 0
	for hand_card in player.hand_cards:
		if hand_card.equals(card):
			count += 1
	return count >= 3

# 检查玩家是否可以自摸杠
func get_player_self_gang_cards(player: MahjongPlayer) -> Array[MahjongCard]:
	var gang_cards_available: Array[MahjongCard] = []
	var card_counts = {}
	
	# 统计手牌数量
	for card in player.hand_cards:
		var key = str(card.suit) + "_" + str(card.rank)
		card_counts[key] = card_counts.get(key, 0) + 1
	
	# 检查哪些牌可以杠
	for key in card_counts:
		if card_counts[key] >= 4:
			# 找到对应的牌
			for card in player.hand_cards:
				var card_key = str(card.suit) + "_" + str(card.rank)
				if card_key == key:
					gang_cards_available.append(card)
					break
	
	return gang_cards_available

# 简化的胡牌检查（25%概率）
func can_player_hu(_player: MahjongPlayer) -> bool:
	# 这里可以实现更复杂的胡牌逻辑
	# 目前使用简化版本
	return randf() < 0.25





# ==================== UI点击peng，然后服务端根据对应的peer_id找到对应的players[index]引用，找到对应的player并修改player中的内容 ====================
# 执行碰牌操作（对客户端的players[index]执行具体的操作）
func execute_player_peng(player: MahjongPlayer, target_card: MahjongCard) -> bool:
	if not can_player_peng_card(player, target_card):
		return false
	
	var peng_group: Array[MahjongCard] = [target_card]
	var removed_count = 0
	
	# 从手牌中移除两张相同的牌
	for i in range(player.hand_cards.size() - 1, -1, -1):
		if player.hand_cards[i].equals(target_card) and removed_count < 2:
			peng_group.append(player.hand_cards[i])
			player.hand_cards.remove_at(i)
			removed_count += 1
	
	if removed_count == 2:
		player.add_peng_group(peng_group)
		return true
	
	return false

# 执行杠牌操作（对客户端的players[index]执行具体的操作）
func execute_player_gang(player: MahjongPlayer, target_card: MahjongCard) -> bool:
	if not can_player_gang_card(player, target_card):
		return false
	
	var gang_group: Array[MahjongCard] = [target_card]
	var removed_count = 0
	
	# 从手牌中移除三张相同的牌
	for i in range(player.hand_cards.size() - 1, -1, -1):
		if player.hand_cards[i].equals(target_card) and removed_count < 3:
			gang_group.append(player.hand_cards[i])
			player.hand_cards.remove_at(i)
			removed_count += 1
	
	if removed_count == 3:
		player.add_gang_group(gang_group)
		return true
	
	return false

# 执行自摸杠操作（对客户端的players[index]执行具体的操作）
func execute_player_self_gang(player: MahjongPlayer, target_card: MahjongCard) -> bool:
	var gang_group: Array[MahjongCard] = []
	var removed_count = 0
	
	# 从手牌中移除四张相同的牌
	for i in range(player.hand_cards.size() - 1, -1, -1):
		if player.hand_cards[i].equals(target_card) and removed_count < 4:
			gang_group.append(player.hand_cards[i])
			player.hand_cards.remove_at(i)
			removed_count += 1
	
	if removed_count == 4:
		player.add_gang_group(gang_group)
		return true
	
	return false

# 更新玩家可执行的操作
func update_player_actions(discarded_card: MahjongCard, discard_player_index: int):
	for i in range(players.size()):
		if i == discard_player_index:
			continue
		
		var player = players[i]
		player.can_peng = can_player_peng_card(player, discarded_card)
		player.can_gang = can_player_gang_card(player, discarded_card)
		player.can_hu = can_player_hu(player)

# 检查是否有待处理的操作
func has_pending_actions() -> bool:
	for player in players:
		if player.can_peng or player.can_gang or player.can_hu:
			return true
	return false

# 清除所有玩家的操作状态
func clear_all_actions():
	for player in players:
		player.can_peng = false
		player.can_gang = false
		player.can_hu = false

# 设置当前玩家
func set_current_player(player_index: int):
	# 清除所有玩家的回合状态
	for player in players:
		player.current_turn = false
	
	current_player_index = player_index
	players[current_player_index].current_turn = true
	player_turn_changed.emit(current_player_index)

# 下一个玩家回合
func next_turn():
	current_player_index = (current_player_index + 1) % players.size()
	set_current_player(current_player_index)
	
	# 注意：不在这里自动摸牌，玩家需要主动摸牌
	print("DEBUG: 轮到玩家 %d (%s) 的回合" % [current_player_index, players[current_player_index].name])

# 结束当前小局
func end_round(winner_index: int):
	current_state = GameState.ROUND_END
	game_state_changed.emit(current_state)
	
	# 设置下一局庄家为胜利者（如果有胜利者的话）
	if winner_index >= 0:
		dealer_index = winner_index
		for i in range(players.size()):
			players[i].is_dealer = (i == dealer_index)
	
	round_ended.emit(winner_index)
	
	# 检查是否游戏结束
	if current_round >= ROUNDS_PER_GAME:
		end_game()
	else:
		# 小局结束后，不自动开始下一局
		# 需要等待所有玩家重新准备
		current_state = GameState.WAITING
		game_state_changed.emit(current_state)

# 结束游戏
func end_game():
	current_state = GameState.GAME_END
	game_state_changed.emit(current_state)
	game_ended.emit()

# 获取可以执行的操作（其他人打牌或自己摸牌，能否碰杠胡）
func get_available_actions() -> Dictionary:
	var actions = {}
	for i in range(players.size()):
		var player = players[i]
		actions[str(player.peer_id)] = {
			"can_peng": player.can_peng,
			"can_gang": player.can_gang,
			"can_hu": player.can_hu,
			"current_turn": player.current_turn
		}
	return actions

# 获取游戏状态快照
func get_game_snapshot() -> Dictionary:
	update_room_snapshot()
	return room_snapshot.duplicate()

# 获取所有玩家信息
func get_all_players_info() -> Array:
	var players_info = []
	for player in players:
		players_info.append(player.get_public_info())
	return players_info

# 获取玩家私有信息
func get_player_private_info(peer_id: int) -> Dictionary:
	var player = get_player(peer_id)
	if player:
		return player.get_private_info()
	return {}

# 更新房间快照
func update_room_snapshot():
	room_snapshot = {
		"player_count": players.size(),
		"players_info": [],
		"player_positions": player_positions.duplicate(),
		"game_state": current_state,
		"current_round": current_round,
		"dealer_index": dealer_index,
		"current_player_index": current_player_index,
		"player_discarded_cards": get_serialized_discarded_cards(),
		"last_discarded_card": _get_last_discarded_card_data(),
		"deck_size": deck.size(),
		"available_actions": get_available_actions()
	}

	# 添加每个玩家的公开信息（避免对 Dictionary 使用点语法，静态类型更安全）
	var players_info_array := []
	for i in range(players.size()):
		var player_info = players[i].get_public_info()
		player_info["position"] = i
		players_info_array.append(player_info)
	room_snapshot["players_info"] = players_info_array

# 获取序列化的打牌记录
func get_serialized_discarded_cards() -> Array:
	var serialized = []
	for player_cards in player_discarded_cards:
		var player_serialized = []
		for card in player_cards:
			if card is MahjongCard:
				player_serialized.append(card.to_dict())
		serialized.append(player_serialized)
	return serialized

# 获取房间快照
func get_room_snapshot() -> Dictionary:
	update_room_snapshot()
	return room_snapshot.duplicate()

# 序列化牌组
func serialize_cards(cards: Array[MahjongCard]) -> Array:
	var result = []
	for card in cards:
		result.append(card.to_dict())
	return result

# 获取最后打出牌的数据（避免三元操作符类型兼容性问题）
func _get_last_discarded_card_data():
	if last_discarded_card != null:
		return last_discarded_card.to_dict()
	else:
		return null

# 检查已胡牌的玩家数量
func get_won_players_count() -> int:
	var count = 0
	for player in players:
		if player.has_won:
			count += 1
	return count

# 检查是否应该结束小局（三家胡牌）
func check_should_end_round() -> bool:
	return get_won_players_count() >= 3

extends VBoxContainer

class_name UI_test

# UI节点引用
@onready var status_label: Label = $Status
@onready var chat_log: RichTextLabel = $Chat
@onready var message_input: LineEdit = $HBoxContainer/Message
@onready var send_button: Button = $HBoxContainer/Send
@onready var server_button: Button = $HBoxContainer2/Server
@onready var join_ip: LineEdit = $HBoxContainer2/JoinIP
@onready var join_button: Button = $HBoxContainer2/Join
@onready var ready_button: Button = $HBoxContainer3/ReadyButton
@onready var ready_status: Label = $HBoxContainer3/ReadyStatus

# UI中的Player标签
@onready var player_labels: Array[Label] = [
	$GameArea/LeftPanel/PlayersInfo/Player1,
	$GameArea/LeftPanel/PlayersInfo/Player2,
	$GameArea/LeftPanel/PlayersInfo/Player3,
	$GameArea/LeftPanel/PlayersInfo/Player4
]
@onready var current_round_label: Label = $GameArea/LeftPanel/GameInfo/CurrentRound
@onready var current_player_label: Label = $GameArea/LeftPanel/GameInfo/CurrentPlayer
@onready var deck_count_label: Label = $GameArea/LeftPanel/GameInfo/DeckCount

@onready var hand_cards_container: HBoxContainer = $GameArea/RightPanel/HandCards/HandCardsContainer
@onready var peng_container: HBoxContainer = $GameArea/RightPanel/PublicCards/PengCards/PengContainer
@onready var gang_container: HBoxContainer = $GameArea/RightPanel/PublicCards/GangCards/GangContainer
@onready var discarded_container: GridContainer = $GameArea/RightPanel/DiscardedCards/DiscardedContainer

@onready var draw_button: Button = $ActionButtons/DrawButton
@onready var peng_button: Button = $ActionButtons/PengButton
@onready var gang_button: Button = $ActionButtons/GangButton
@onready var win_button: Button = $ActionButtons/WinButton
@onready var pass_button: Button = $ActionButtons/PassButton

# 游戏逻辑实例
var game_logic: GameLogic
var selected_card_index: int = -1
var hand_card_buttons: Array[Button] = []

func _ready():
	# 创建游戏逻辑实例
	game_logic = GameLogic.new()
	add_child(game_logic)
	
	# 都是在这个脚本内进行了封装，实际调用的是game_logic中的方法
	send_button.pressed.connect(_on_send_pressed)
	server_button.pressed.connect(_on_server_pressed)
	join_button.pressed.connect(_on_join_pressed)
	ready_button.pressed.connect(_on_ready_pressed)
	message_input.text_submitted.connect(_on_message_submitted)		# 点击回车键后

	# 麻将操作的按钮
	draw_button.pressed.connect(_on_draw_pressed)
	peng_button.pressed.connect(_on_peng_pressed)
	gang_button.pressed.connect(_on_gang_pressed)
	win_button.pressed.connect(_on_win_pressed)
	pass_button.pressed.connect(_on_pass_pressed)
	
	# 在执行了game_logic中信号的时候，也需要更新UI，所以将回调函数订阅到信号中
	game_logic.status_updated.connect(_on_status_updated)	# 状态更新
	game_logic.message_received.connect(_on_message_received)	# 接受信息
	game_logic.system_message.connect(_on_system_message)	# 系统消息
	
	# 游戏大厅的信号
	game_logic.ready_status_updated.connect(_on_ready_status_updated)
	game_logic.room_info_updated.connect(_on_room_info_updated)
	game_logic.room_ready_notified.connect(_on_room_ready_notified)
	game_logic.chat_enabled.connect(_on_chat_enabled)
	
	# 单局游戏内的信号
	game_logic.game_started.connect(_on_game_started)
	game_logic.game_state_changed.connect(_on_game_state_changed)
	game_logic.player_turn_changed.connect(_on_player_turn_changed)
	game_logic.card_dealt.connect(_on_card_dealt)
	game_logic.card_drawn.connect(_on_card_drawn)
	game_logic.card_discarded.connect(_on_card_discarded)
	game_logic.action_available.connect(_on_action_available)
	game_logic.round_ended.connect(_on_round_ended)
	game_logic.game_ended.connect(_on_game_ended)
	game_logic.player_info_updated.connect(_on_player_info_updated)
	game_logic.private_info_updated.connect(_on_private_info_updated)

# 发送信息
func _on_send_pressed():
	# 获取发送输入框中的text
	var message = message_input.text.strip_edges()
	if message != "":
		# 调用game_logic中的send_message方法发送消息
		game_logic.send_message(message)
		# 发送完成后需要将text置空
		message_input.text = ""

func _on_message_submitted(_text: String):
	_on_send_pressed()

func _on_server_pressed():
	game_logic.start_server()

# 根据输入的ip号加入server，或是默认加入localhost
func _on_join_pressed():
	var ip = join_ip.text.strip_edges()
	if ip == "":
		ip = "127.0.0.1"
	game_logic.join_server(ip)

# 完成准备
func _on_ready_pressed():
	game_logic.toggle_ready()


# 麻将游戏按钮事件
func _on_draw_pressed():
	game_logic.handle_player_action("draw", {})

func _on_peng_pressed():
	game_logic.handle_player_action("peng", {})

func _on_gang_pressed():
	game_logic.handle_player_action("gang", {})

func _on_win_pressed():
	game_logic.handle_player_action("win", {})

func _on_pass_pressed():
	game_logic.handle_player_action("pass", {})


# 手牌按钮点击事件
func _on_hand_card_pressed(index: int):
	selected_card_index = index
	_update_hand_card_selection()
	
	# 如果轮到自己，自动出牌
	if game_logic.mahjong_game and game_logic.mahjong_game.current_player_index == _get_my_player_index():
		var my_player = _get_my_player()
		if my_player and index < my_player.hand_cards.size():
			game_logic.handle_player_action("play", {"card_index": index})

# 游戏逻辑信号处理
func _on_status_updated(status: String):
	status_label.text = status
	# 更新准备按钮状态
	_update_ready_button_state()

func _on_message_received(sender: String, message: String):
	_append_message("[color=blue]%s[/color]: %s" % [sender, message])

func _on_system_message(message: String):
	_append_message("[color=red]系统[/color]: %s" % message)

# 准备状态更新
func _on_ready_status_updated(ready_count: int, total_count: int, is_room_ready: bool):
	ready_status.text = "准备状态: %d/%d" % [ready_count, total_count]
	if is_room_ready:
		ready_status.text += " (房间已准备)"
	
	# 更新准备按钮状态
	_update_ready_button_state()

func _update_ready_button_state():
	if game_logic.current_room:
		ready_button.disabled = false
		var my_id = multiplayer.get_unique_id()
		var is_ready = game_logic.current_room.is_player_ready(my_id)
		ready_button.text = "取消准备" if is_ready else "准备"
	else:
		ready_button.disabled = true
		ready_button.text = "准备"

func _on_room_info_updated(_room_info: Dictionary):
	pass

func _on_room_ready_notified(_room_info: Dictionary):
	pass

func _on_chat_enabled(enabled: bool):
	_enable_chat(enabled)

# 麻将游戏信号处理
func _on_game_started(game_info: Dictionary):
	_append_message("[color=green]游戏开始！[/color]")
	_update_game_info(game_info)

func _on_game_state_changed(state: Dictionary):
	_update_game_info(state)
	
	# 更新所有玩家的打牌记录显示
	if state.has("player_discarded_cards"):
		_update_all_discarded_cards(state.player_discarded_cards)

# 根据信号调用，根据当前玩家的turn来判断哪个玩家的操作按钮需要显示
func _on_player_turn_changed(_player_index: int, player_name: String):
	current_player_label.text = "当前玩家: %s" % player_name
	_update_action_buttons()

func _on_card_dealt(_player_index: int, _cards: Array):
	_append_message("[color=yellow]玩家收到手牌[/color]")

func _on_card_drawn(_player_index: int, _card: Dictionary):
	_append_message("[color=yellow]玩家摸牌[/color]")

func _on_card_discarded(player_index: int, card: Dictionary):
	var card_name = _get_card_display_name(card)
	_append_message("[color=orange]玩家 %d 打出 %s[/color]" % [player_index + 1, card_name])

func _on_action_available(actions: Array):
	_update_available_actions(actions)

func _on_round_ended(result: Dictionary):
	_append_message("[color=purple]本局结束！[/color]")
	if result.has("winner"):
		_append_message("[color=purple]获胜者: 玩家 %d[/color]" % (result.winner + 1))

func _on_game_ended(_final_result: Dictionary):
	_append_message("[color=red]游戏结束！[/color]")

func _on_player_info_updated(players_info: Array):
	_update_players_display(players_info)

func _on_private_info_updated(private_info: Dictionary):
	print("DEBUG: 收到私有信息更新: ", private_info)
	_update_private_info(private_info)

# UI更新函数
func _update_game_info(info: Dictionary):
	if info.has("current_round"):
		current_round_label.text = "当前局数: %d/12" % info.current_round
	if info.has("deck_count"):
		deck_count_label.text = "剩余牌数: %d" % info.deck_count

func _update_players_display(players_info: Array):
	print("DEBUG: 更新玩家显示，玩家数量: ", players_info.size())
	for i in range(min(players_info.size(), player_labels.size())):
		var player_info = players_info[i]
		print("DEBUG: 玩家", i, "信息: ", player_info)
		var display_text = "玩家%d: %s" % [i + 1, player_info.get("name", "未知")]
		
		# 显示公开牌组信息
		var peng_count = player_info.get("peng_cards", []).size()
		var gang_count = player_info.get("gang_cards", []).size()
		var hand_count = player_info.get("hand_card_count", 0)  # 修复字段名
		print("DEBUG: 玩家", i, "手牌数量: ", hand_count)
		
		if peng_count > 0 or gang_count > 0:
			display_text += " (碰:%d 杠:%d 手牌:%d)" % [peng_count, gang_count, hand_count]
		else:
			display_text += " (手牌:%d)" % hand_count
			
		player_labels[i].text = display_text

func _update_private_info(private_info: Dictionary):
	# 更新手牌显示
	_update_hand_cards(private_info.get("hand_cards", []))
	
	# 更新公开牌组
	_update_peng_cards(private_info.get("peng_cards", []))
	_update_gang_cards(private_info.get("gang_cards", []))
	
	# 更新打出的牌
	_update_discarded_cards(private_info.get("discarded_cards", []))

func _update_hand_cards(cards: Array):
	print("DEBUG: 更新手牌，牌数量: ", cards.size(), " 牌数据: ", cards)
	print("DEBUG: hand_cards_container是否为null: ", hand_cards_container == null)
	
	if hand_cards_container == null:
		print("ERROR: hand_cards_container为null，无法显示手牌")
		return
	
	# 清除现有按钮
	for button in hand_card_buttons:
		button.queue_free()
	hand_card_buttons.clear()
	
	# 创建新的手牌按钮
	for i in range(cards.size()):
		var card_id = cards[i]
		var button = Button.new()
		button.text = _get_card_display_name_by_id(card_id)
		button.pressed.connect(_on_hand_card_pressed.bind(i))
		hand_cards_container.add_child(button)
		hand_card_buttons.append(button)
		print("DEBUG: 创建手牌按钮 ", i, ": ", button.text)
	
	_update_hand_card_selection()

func _update_hand_card_selection():
	for i in range(hand_card_buttons.size()):
		if i == selected_card_index:
			hand_card_buttons[i].modulate = Color.YELLOW
		else:
			hand_card_buttons[i].modulate = Color.WHITE

func _update_peng_cards(peng_groups: Array):
	# 清除现有显示
	for child in peng_container.get_children():
		child.queue_free()
	
	# 显示碰牌组
	for group in peng_groups:
		var label = Label.new()
		label.text = _get_card_display_name_by_id(group[0]) + " x3"
		peng_container.add_child(label)

func _update_gang_cards(gang_groups: Array):
	# 清除现有显示
	for child in gang_container.get_children():
		child.queue_free()
	
	# 显示杠牌组
	for group in gang_groups:
		var label = Label.new()
		label.text = _get_card_display_name_by_id(group[0]) + " x4"
		gang_container.add_child(label)

func _update_discarded_cards(cards: Array):
	# 清除现有显示
	for child in discarded_container.get_children():
		child.queue_free()
	
	# 显示打出的牌
	for card_dict in cards:
		var label = Label.new()
		label.text = _get_card_display_name(card_dict)
		discarded_container.add_child(label)

# 更新所有玩家的打牌记录显示
func _update_all_discarded_cards(all_player_cards: Array):
	# 清除现有显示
	for child in discarded_container.get_children():
		child.queue_free()
	
	# 显示所有玩家的打牌记录
	for player_index in range(all_player_cards.size()):
		var player_cards = all_player_cards[player_index]
		if player_cards.size() > 0:
			# 添加玩家标签
			var player_label = Label.new()
			player_label.text = "玩家%d:" % (player_index + 1)
			player_label.modulate = Color.CYAN
			discarded_container.add_child(player_label)
			
			# 添加该玩家的打牌记录
			for card_dict in player_cards:
				var label = Label.new()
				label.text = _get_card_display_name(card_dict)
				discarded_container.add_child(label)

func _update_action_buttons():
	var _is_my_turn = false
	if game_logic.mahjong_game:
		var my_index = _get_my_player_index()
		_is_my_turn = (game_logic.mahjong_game.current_player_index == my_index)
	
	# 默认禁用所有按钮
	draw_button.disabled = true
	peng_button.disabled = true
	gang_button.disabled = true
	win_button.disabled = true
	pass_button.disabled = true

func _update_available_actions(actions: Array):
	# 重置按钮状态
	peng_button.disabled = true
	gang_button.disabled = true
	win_button.disabled = true
	pass_button.disabled = true
	
	# 根据可用操作启用按钮
	for action in actions:
		match action:
			"peng":
				peng_button.disabled = false
			"gang":
				gang_button.disabled = false
			"win":
				win_button.disabled = false
			"pass":
				pass_button.disabled = false

# 辅助函数
func _enable_chat(enabled: bool):
	message_input.editable = enabled
	send_button.disabled = not enabled

func _append_message(message: String):
	chat_log.append_text(message + "\n")

func _get_card_display_name(card: Dictionary) -> String:
	var suit_names = {"Tiao": "条", "Tong": "筒", "Wan": "万"}
	var suit_name = suit_names.get(card.get("suit", ""), "未知")
	return "%s%d" % [suit_name, card.get("rank", 0)]

func _get_card_display_name_by_id(card_id: int) -> String:
	# 简化的卡牌ID到显示名称的转换
	# 假设ID范围: 1-9条, 10-18筒, 19-27万
	if card_id >= 1 and card_id <= 9:
		return "条%d" % card_id
	elif card_id >= 10 and card_id <= 18:
		return "筒%d" % (card_id - 9)
	elif card_id >= 19 and card_id <= 27:
		return "万%d" % (card_id - 18)
	else:
		return "未知%d" % card_id

func _get_my_player_index() -> int:
	if not game_logic.mahjong_game:
		return -1
	
	var my_peer_id = multiplayer.get_unique_id()
	var mahjong_game = game_logic.mahjong_game as MahjongGame
	if not mahjong_game:
		return -1
		
	for i in range(mahjong_game.players.size()):
		var player = mahjong_game.players[i]
		if player.peer_id == my_peer_id:
			return i
	return -1

func _get_my_player():
	var index = _get_my_player_index()
	if index >= 0 and game_logic.mahjong_game:
		var mahjong_game = game_logic.mahjong_game as MahjongGame
		if mahjong_game:
			return mahjong_game.players[index]
	return null

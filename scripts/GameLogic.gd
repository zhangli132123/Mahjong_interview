extends Node

# 游戏逻辑处理类 - 负责网络连接、房间管理等核心逻辑，负责除开进入游戏后的其他内容
class_name GameLogic

# 信号定义 - 用于与UI通信
signal status_updated(status_text: String)	# 更新信息的信号, 用于通知用户当前状态
signal message_received(sender_id: int, message: String) 	# 收到的消息，包含发送者id和消息内容
signal system_message(message: String)	# 系统消息，用于通知用户或房间状态
signal ready_status_updated(ready_count: int, total_count: int, is_room_ready: bool)	# 房间的ready状态更新，包含ready人数、总人数和房间是否ready
signal room_info_updated(room_id: int, player_count: int, max_players: int, is_ready: bool)	# 房间的当前信息
signal room_ready_notified(room_id: int)	# room_id的房间是不是已经ready了
signal chat_enabled(enabled: bool)	# 聊天是否启用

# 麻将游戏信号
signal game_started()
signal game_state_changed(new_state: int)
signal player_turn_changed(player_index: int, peer_id: int)
signal card_dealt(cards: Array)
signal card_drawn(card: Dictionary)
signal card_discarded(player_index: int, card: Dictionary)
signal action_available(actions: Dictionary)
signal round_ended(winner_index: int, winner_peer_id: int)	# NOTE：这个后面需要修改，round_ended应该输入各个玩家的分数
signal game_ended()
signal player_info_updated(players_info: Array)
signal private_info_updated(private_info: Dictionary)

# 游戏运行状态
var is_server: bool = false
var is_player: bool = false
var room_manager: RoomManager
var current_room: Room

# 麻将游戏实例
var mahjong_game: MahjongGame
var room_games: Dictionary = {}  # room_id -> MahjongGame

# 常量
const DEFAULT_PORT := 9000
const MAX_PLAYERS := 4

func _ready():
	# 网络信号连接：multiplayer中的信号，绑定到对应的处理函数
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)

# ---------------------------
# 网络连接管理
# ---------------------------

func start_server(port: int = DEFAULT_PORT) -> bool:
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(port, MAX_PLAYERS * 10)
	if err != OK:
		system_message.emit("服务端创建失败: %s" % [err])
		return false

	multiplayer.multiplayer_peer = peer
	is_server = true
	is_player = false
	room_manager = RoomManager.new()

	system_message.emit("服务端已启动，端口 %d，等待玩家加入..." % port)
	chat_enabled.emit(true)
	_update_status()
	return true

func join_server(ip: String = "127.0.0.1", port: int = DEFAULT_PORT) -> bool:
	if ip.strip_edges().is_empty():
		ip = "127.0.0.1"

	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(ip, port)
	if err != OK:
		system_message.emit("连接失败: %s" % [err])
		return false

	multiplayer.multiplayer_peer = peer
	is_server = false
	is_player = true

	system_message.emit("正在连接到服务端 %s:%d..." % [ip, port])
	_update_status()
	chat_enabled.emit(false)
	return true

func disconnect_from_network():
	multiplayer.multiplayer_peer = null
	is_server = false
	is_player = false
	room_manager = null
	current_room = null
	chat_enabled.emit(false)
	_update_status()

# ---------------------------
# 消息处理（是不是和游戏逻辑相关的消息？）
# ---------------------------
# 功能上最上层的函数
func send_message(message: String):
	var text := message.strip_edges()
	if text.is_empty():
		return

	# 只有服务器的is_server才为true
	if is_server:
		var sender_id := multiplayer.get_unique_id()
		# 更新其他客户端的信息
		_broadcast_message(sender_id, text)
		# 服务器自己也要更新信息
		message_received.emit(sender_id, text)
	else:
		# 指定server来执行这个函数
		_send_message_to_server.rpc_id(1, text)

# 所有client都可以调用，用来发送消息给server，然后server会广播给所有玩家
@rpc("any_peer", "call_local")
func _send_message_to_server(message: String):
	# 如果不是server，就会返回，保证只有server可以调用这个方法
	# 在执行的时候其实设置了rpc_id为1，应该不会存在其他peer调用这个方法
	if not is_server:
		return
	var sender_id := multiplayer.get_remote_sender_id()
	# 广播消息给所有玩家
	_broadcast_message(sender_id, message)

# 只有server可以执行，用来接收client发送的消息，由server来触发对应接收者peer_id的信号emit
@rpc("authority", "call_local")
func _receive_message(sender_id: int, message: String):
	message_received.emit(sender_id, message)

# 房间范围内广播消息
# 这个sender_id是上曾调用者提供的
func _broadcast_message(sender_id: int, message: String):
	# 确保只有server可以broadcast消息
	if not is_server:
		return

	# room_maanger中保存了player - room的键值对，可以快速找到对应的room
	var room := room_manager.get_player_room(sender_id)
	if not room:
		return

	for peer_id in room.players:
		# 排除发送者，只向其他玩家广播
		if peer_id != sender_id:
			# 向peer_id通知：sender_id向你发送了message信息
			# 实际就是调用其他peer的方法，来emit其他peer的message_received信号
			_receive_message.rpc_id(peer_id, sender_id, message)



# ---------------------------
# 房间管理：准备系统
# ---------------------------
func toggle_ready():
	# 当地端是玩家，且必须在房间内才能准备
	if not is_player or not current_room:
		return
	# 将 [准备] 和 [未准备反转] 
	var current_ready := current_room.is_player_ready(multiplayer.get_unique_id())
	var new_ready := not current_ready
	current_room.set_player_ready(multiplayer.get_unique_id(), new_ready)
	# client让server来更新player_ready_status字典
	_set_player_ready.rpc_id(1, new_ready)

@rpc("any_peer", "call_local")
func _set_player_ready(is_ready: bool):
	# server才可以执行这个方法，由server来修改cliend中的状态
	if not is_server:
		return
	# 获取调用这个方法的sender的id
	var sender_id := multiplayer.get_remote_sender_id()
	var room := room_manager.get_player_room(sender_id)
	if not room:
		return
	# 玩家是否准备好，是由room具体控制的
	room.set_player_ready(sender_id, is_ready)
	_broadcast_room_status(room)

	if room.is_ready:
		_broadcast_room_ready(room)
		
		# 检查是否有正在进行的游戏
		var game = room_games.get(room.room_id)
		# start_new_round保留上一局的游戏状态，start_mahjong_game会重新初始化游戏状态
		if game and game.current_state == MahjongGame.GameState.WAITING:
			# 继续下一局
			game.start_new_round()
		else:
			# 房间满员后自动开始新的麻将游戏
			start_mahjong_game(room)

@rpc("authority", "call_local")
func _update_ready_status(ready_count: int, total_count: int, is_room_ready: bool):
	if is_player:
		ready_status_updated.emit(ready_count, total_count, is_room_ready)

# ---------------------------
# 网络事件处理
# ---------------------------
func _on_peer_connected(peer_id: int):
	if is_server:
		print("DEBUG: 玩家 %d 连接到服务器" % peer_id)
		var room := room_manager.add_player_to_room(peer_id)
		if room:
			print("DEBUG: 玩家 %d 被分配到房间 %d" % [peer_id, room.room_id])
			# 只向房间内的玩家广播加入消息
			var message = "玩家 %d 加入房间 %d (当前 %d/%d 人)" % [peer_id, room.room_id, room.get_player_count(), room.max_players]
			_broadcast_room_system_message(room, message)
			_broadcast_room_status(room)
			if room.is_ready:
				_broadcast_room_ready(room)
		else:
			# 房间满员时，只在服务端显示消息，不广播给其他玩家
			print("玩家 %d 加入失败 - 所有房间已满" % peer_id)
	else:
		print("DEBUG: 客户端 %d 检测到玩家 %d 连接" % [multiplayer.get_unique_id(), peer_id])
	# 客户端不需要显示其他玩家的连接消息，因为不知道他们是否在同一房间
	_update_status()

func _on_peer_disconnected(peer_id: int):
	if is_server:
		var room := room_manager.remove_player_from_room(peer_id)
		if room:
			# 只向房间内的玩家广播离开消息
			var message = "玩家 %d 离开房间 %d (当前 %d/%d 人)" % [peer_id, room.room_id, room.get_player_count(), room.max_players]
			_broadcast_room_system_message(room, message)
			_broadcast_room_status(room)
	# 客户端不需要显示其他玩家的断开消息，因为不知道他们是否在同一房间
	_update_status()

func _on_connected_to_server():
	system_message.emit("已连接到服务端，等待分配房间...")
	_update_status()

func _on_connection_failed():
	system_message.emit("连接失败")
	disconnect_from_network()

func _on_server_disconnected():
	system_message.emit("与服务端断开连接")
	disconnect_from_network()

# ---------------------------
# 房间管理：广播与同步
# ---------------------------
func _broadcast_room_status(room: Room):
	if not is_server:
		return
	for peer_id in room.players:
		_send_room_info_to_player.rpc_id(peer_id, room.room_id, room.get_player_count(),
			room.max_players, room.is_ready)
		_update_ready_status.rpc_id(peer_id, room.get_ready_count(),
			room.get_player_count(), room.is_ready)

# 给所有房间内的玩家展示几人准备好了
func _broadcast_room_ready(room: Room):
	if not is_server:
		return
	for peer_id in room.players:
		_notify_room_ready.rpc_id(peer_id, room.room_id)

# 将房间的信息，又server分发给client
@rpc("authority", "call_local")
func _send_room_info_to_player(room_id: int, player_count: int, max_players: int, is_ready: bool):
	if is_player:
		# 检查是否需要创建新的房间对象
		if current_room == null or current_room.room_id != room_id:
			current_room = Room.new(room_id)
		
		# 更新房间信息
		current_room.max_players = max_players
		current_room.players.clear()
		for i in player_count:
			current_room.players.append(i)
		current_room.is_ready = is_ready
		
		# 发送信号更新UI
		room_info_updated.emit(room_id, player_count, max_players, is_ready)
		chat_enabled.emit(is_ready)
		# 更新服务端中的信息显示
		_update_status()

@rpc("authority", "call_local")
func _notify_room_ready(room_id: int):
	if is_player:
		system_message.emit("房间 %d 已满员，游戏开始！" % room_id)
		room_ready_notified.emit(room_id)
		chat_enabled.emit(true)

# ---------------------------
# 状态更新
# ---------------------------

# 更新状态文本，展示当前连接状态和房间信息
func _update_status():
	var status_text: String
	var total_players := 0
	var total_rooms := 0
	
	if is_server and room_manager:
		total_rooms = room_manager.rooms.size()
		for room in room_manager.rooms.values():
			total_players += room.get_player_count()
		status_text = "服务端运行中 - %d个房间，共%d名玩家" % [total_rooms, total_players]
	elif is_player:
		if current_room:
			status_text = "已连接 - 房间%d (%d/%d人)" % [current_room.room_id, current_room.get_player_count(), current_room.max_players]
		else:
			status_text = "已连接 - 等待分配房间"
	else:
		status_text = "未连接"
	
	status_updated.emit(status_text)

# ---------------------------
# 辅助方法
# ---------------------------
func get_current_ready_state() -> bool:
	if current_room and is_player:
		return current_room.is_player_ready(multiplayer.get_unique_id())
	return false

# ---------------------------
# 麻将游戏逻辑处理
# ---------------------------

# 开始麻将游戏
func start_mahjong_game(room: Room):
	if not is_server:
		return
	
	# 分配了房间，需要将 [房间] 和 [单局麻将] 关联起来
	print("DEBUG: 开始创建麻将游戏，房间 %d" % room.room_id)
	var game = MahjongGame.new()
	room_games[room.room_id] = game
	
	# 添加玩家到游戏
	for peer_id in room.players:
		game.add_player(peer_id, "玩家" + str(peer_id))
		# 设置玩家的准备状态
		var player = game.get_player(peer_id)
		if player:
			# 将room维护的是否准备好的状态，同步到单局游戏内的player对象中
			var is_ready = room.is_player_ready(peer_id)
			player.is_ready = is_ready
			print("DEBUG: 玩家 %d 准备状态: %s" % [peer_id, is_ready])
	
	print("DEBUG: 检查游戏是否可以开始...")
	print("DEBUG: 玩家数量: %d" % game.players.size())
	for player in game.players:
		print("DEBUG: 玩家 %d 准备状态: %s" % [player.peer_id, player.is_ready])
	
	# 连接游戏信号，房间级别的广博事件
	# 传入room_id的原因是，room_id和game是一一对应的，所以需要在信号中传递room_id，来确定是哪个房间的游戏
	game.game_state_changed.connect(_on_game_state_changed.bind(room.room_id))	# 因为游戏状态变化，需要通知房间内的玩家，且不属于单局游戏内的内容，所以由GameLogic来维护
	game.player_turn_changed.connect(_on_player_turn_changed.bind(room.room_id))	 	# 因为玩家回合变化，需要通知房间内的玩家，且不属于单局游戏内的内容，所以由GameLogic来维护
	game.card_discarded.connect(_on_card_discarded.bind(room.room_id))	 	# 因为牌被打出，需要通知房间内的玩家，且不属于单局游戏内的内容，所以由GameLogic来维护
	game.round_ended.connect(_on_round_ended.bind(room.room_id))	 	# 因为回合结束，需要通知房间内的玩家，且不属于单局游戏内的内容，所以由GameLogic来维护
	game.game_ended.connect(_on_game_ended.bind(room.room_id))	 	# 因为游戏结束，需要通知房间内的玩家，且不属于单局游戏内的内容，所以由GameLogic来维护
	
	# 开始游戏
	if game.start_game():
		print("DEBUG: 游戏成功开始！")
		_broadcast_game_started(room)
		_broadcast_game_state(room, game)
	else:
		print("DEBUG: 游戏开始失败！")

# 便捷方法：处理玩家操作（兼容UI调用）
func handle_player_action(action_type: String, action_params: Dictionary = {}):
	var action_data = {"type": action_type}
	action_data.merge(action_params)
	handle_mahjong_action(action_data)

# 处理玩家麻将操作
func handle_mahjong_action(action_data: Dictionary):
	if not is_player:
		return
	
	_send_mahjong_action.rpc_id(1, action_data)

# 处理玩家麻将操作（服务器端才可以调用）
@rpc("any_peer", "call_local")
func _send_mahjong_action(action_data: Dictionary):
	if not is_server:
		return
	
	var sender_id = multiplayer.get_remote_sender_id()
	var room = room_manager.get_player_room(sender_id)
	if not room:
		return
	
	# 找到玩家所在房间的MahjongGame对象（在构建房间字典的时候，服务端存储了对应的引用）
	var game = room_games.get(room.room_id)
	if not game:
		return
	
	# 处理玩家操作（由规则对象[game]来处理具体的操作）
	var result = game.process_player_action(sender_id, action_data)
	
	# 广播操作结果
	_broadcast_action_result(room, sender_id, result)
	
	# 更新游戏状态
	_broadcast_game_state(room, game)

# 广播游戏开始（只有在全局游戏开始的时候才被服务端调用），有服务端来直接开始，而不是客户端来调用服务端的方法
func _broadcast_game_started(room: Room):
	var game = room_games.get(room.room_id)
	if not game:
		return
		
	for peer_id in room.players:
		_notify_game_started.rpc_id(peer_id)
	
	# 立即发送初始游戏状态
	_broadcast_game_state(room, game)

# 服务端来通知玩家游戏开始
@rpc("authority", "call_local")
func _notify_game_started():
	game_started.emit()

# 广播游戏状态
func _broadcast_game_state(room: Room, game: MahjongGame):
	var game_snapshot = game.get_game_snapshot()
	
	for peer_id in room.players:
		# 更新了每个玩家各自的信息
		var private_info = game.get_player_private_info(peer_id)
		# 更新了属于game的公共信息
		_update_game_state.rpc_id(peer_id, game_snapshot, private_info)

@rpc("authority", "call_local")
func _update_game_state(game_snapshot: Dictionary, private_info: Dictionary):
	player_info_updated.emit(game_snapshot.get("players_info", []))
	private_info_updated.emit(private_info)
	
	var available_actions = game_snapshot.get("available_actions", {})
	var my_peer_id = str(multiplayer.get_unique_id())
	if my_peer_id in available_actions:
		action_available.emit(available_actions[my_peer_id])

# 广播操作结果
func _broadcast_action_result(room: Room, sender_id: int, result: Dictionary):
	for peer_id in room.players:
		_notify_action_result.rpc_id(peer_id, sender_id, result)

# 因为通知是服务端调用的，但是还需要知道谁通过服务端发送的消息，所以需要加入一个sender_id的参数
@rpc("authority", "call_local")
func _notify_action_result(sender_id: int, result: Dictionary):
	if result.get("success", false):
		var message = "玩家%d %s" % [sender_id, result.get("message", "执行了操作")]
		system_message.emit(message)
	else:
		if sender_id == multiplayer.get_unique_id():
			system_message.emit("操作失败: " + result.get("error", "未知错误"))

# 房间内广播系统消息
func _broadcast_room_system_message(room: Room, message: String):
	if not is_server or not room:
		return
	
	print("DEBUG: 向房间 %d 广播系统消息: %s" % [room.room_id, message])
	print("DEBUG: 房间内玩家: %s" % str(room.players))
	
	for peer_id in room.players:
		print("DEBUG: 发送消息给玩家 %d" % peer_id)
		_notify_room_system_message.rpc_id(peer_id, message)

@rpc("authority", "call_local")
func _notify_room_system_message(message: String):
	print("DEBUG: 玩家 %d 收到房间系统消息: %s" % [multiplayer.get_unique_id(), message])
	system_message.emit(message)

# 游戏状态game_state处理
func _on_game_state_changed(room_id: int, new_state: int):
	var room = room_manager.get_room(room_id)
	if not room:
		return
	for peer_id in room.players:
		_notify_game_state_changed.rpc_id(peer_id, new_state)

@rpc("authority", "call_local")
func _notify_game_state_changed(new_state: int):
	game_state_changed.emit(new_state)

func _on_player_turn_changed(room_id: int, player_index: int):
	var room = room_manager.get_room(room_id)
	var game = room_games.get(room_id)
	if not room or not game:
		return
	
	var peer_id = game.players[player_index].peer_id
	for p_id in room.players:
		_notify_player_turn_changed.rpc_id(p_id, player_index, peer_id)

# 广播所有人，当前玩家的turn改变了
@rpc("authority", "call_local")
func _notify_player_turn_changed(player_index: int, peer_id: int):
	player_turn_changed.emit(player_index, peer_id)

func _on_card_discarded(room_id: int, player_index: int, card: MahjongCard):
	var room = room_manager.get_room(room_id)
	if not room:
		return
	
	var card_data = card.to_dict()
	for peer_id in room.players:
		_notify_card_discarded.rpc_id(peer_id, player_index, card_data)

@rpc("authority", "call_local")
func _notify_card_discarded(player_index: int, card_data: Dictionary):
	card_discarded.emit(player_index, card_data)

func _on_round_ended(room_id: int, winner_index: int):
	var room = room_manager.get_room(room_id)
	var game = room_games.get(room_id)
	if not room or not game:
		return
	
	# 重置房间中所有玩家的准备状态
	for peer_id in room.players:
		room.set_player_ready(peer_id, false)
	
	# 广播房间状态更新
	_broadcast_room_status(room)
	
	var winner_peer_id = -1
	if winner_index >= 0 and winner_index < game.players.size():
		winner_peer_id = game.players[winner_index].peer_id
	
	for peer_id in room.players:
		_notify_round_ended.rpc_id(peer_id, winner_index, winner_peer_id)

@rpc("authority", "call_local")
func _notify_round_ended(winner_index: int, winner_peer_id: int):
	round_ended.emit(winner_index, winner_peer_id)

func _on_game_ended(room_id: int):
	var room = room_manager.get_room(room_id)
	if not room:
		return
	
	# 清理游戏实例
	room_games.erase(room_id)
	
	for peer_id in room.players:
		_notify_game_ended.rpc_id(peer_id)

@rpc("authority", "call_local")
func _notify_game_ended():
	game_ended.emit()

# 便捷方法：发送麻将操作
func play_card(card_index: int):
	var action = {"type": "play", "card_index": card_index}
	handle_mahjong_action(action)

func draw_card():
	var action = {"type": "draw"}
	handle_mahjong_action(action)

func peng_card(card_data: Dictionary):
	var action = {"type": "peng", "card": card_data}
	handle_mahjong_action(action)

func gang_card(card_data: Dictionary):
	var action = {"type": "gang", "card": card_data}
	handle_mahjong_action(action)

func win_game(card_data: Dictionary):
	var action = {"type": "win", "card": card_data}
	handle_mahjong_action(action)

func pass_action():
	var action = {"type": "pass"}
	handle_mahjong_action(action)

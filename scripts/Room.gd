extends Node

# 房间类：所有房间类被服务端统一管理
class_name Room

const DEFAULT_PORT = 8910
const MAX_PLAYERS = 4

var room_id: int
# 当前房间中的玩家
var players: Array[int] = []
# 玩家准备状态字典 {peer_id: bool}
var player_ready_status: Dictionary = {}
# is_ready后才能开始消息传递
var is_ready: bool = false
var max_players: int = MAX_PLAYERS

func _init(id: int):
	room_id = id

func add_player(peer_id: int) -> bool:
	if players.size() >= max_players:
		return false
	if peer_id in players:
		return false
	players.append(peer_id)
	player_ready_status[peer_id] = false
	_check_ready()
	return true

func remove_player(peer_id: int) -> bool:
	var index = players.find(peer_id)
	if index == -1:
		return false
	players.remove_at(index)
	player_ready_status.erase(peer_id)
	_check_ready()
	return true

# 设置哪些Player是准备好了的player_ready_status字典
func set_player_ready(peer_id: int, ready_state: bool) -> bool:
	if not has_player(peer_id):
		return false
	player_ready_status[peer_id] = ready_state
	# 在有Player调用了set_player_ready后，检查是否所有玩家都准备好了
	_check_ready()
	return true

# 如果peer_idu存在于player_ready_status字典中，就相当于准备好了
func is_player_ready(peer_id: int) -> bool:
	return player_ready_status.get(peer_id, false)

func get_ready_count() -> int:
	var count = 0
	for ready_state in player_ready_status.values():
		if ready_state:
			count += 1
	return count

func _check_ready():
	var new_ready = (players.size() == max_players and get_ready_count() == max_players)
	if new_ready != is_ready:
		is_ready = new_ready

func get_player_count() -> int:
	return players.size()

func is_full() -> bool:
	return players.size() >= max_players

func has_player(peer_id: int) -> bool:
	return peer_id in players

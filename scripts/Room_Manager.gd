extends Node
# 作为Room的管理类RoomManager，负责对所有房间的管理，保证room和player的交互是正常的
class_name RoomManager

# 房间管理器类
var rooms: Dictionary = {}  # room_id -> Room
var player_to_room: Dictionary = {}  # peer_id -> room_id
var next_room_id: int = 1

# 根据next_room_id创建Room对象
func create_room() -> Room:
	var room = Room.new(next_room_id)
	rooms[next_room_id] = room
	next_room_id += 1
	return room

# 找到合适的房间：未满的，或者新开一个房间
func get_available_room() -> Room:
	for room in rooms.values():
		if not room.is_full():
			return room
	return create_room()

# 将player添加到合适的房间中
func add_player_to_room(peer_id: int) -> Room:
	if peer_id in player_to_room:
		remove_player_from_room(peer_id)
	
	var room = get_available_room()
	if room.add_player(peer_id):
		player_to_room[peer_id] = room.room_id
		return room
	return null

# 从房间中移除玩家
func remove_player_from_room(peer_id: int) -> Room:
	if peer_id not in player_to_room:
		return null
	
	var room_id = player_to_room[peer_id]
	var room = rooms.get(room_id)
	if room:
		room.remove_player(peer_id)
		player_to_room.erase(peer_id)
		
		if room.get_player_count() == 0:
			rooms.erase(room_id)
	
	return room

# 获得peer_id所在的房间
func get_player_room(peer_id: int) -> Room:
	if peer_id not in player_to_room:
		return null
	var room_id = player_to_room[peer_id]
	return rooms.get(room_id)

# 根据room_id获取房间
func get_room(room_id: int) -> Room:
	return rooms.get(room_id)

# 返回一个room中的所有players
func get_room_players(room_id: int) -> Array[int]:
	var room = rooms.get(room_id)
	if room:
		return room.players
	return []

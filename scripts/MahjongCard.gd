class_name MahjongCard
extends RefCounted

# 主要是判断牌的花色和点数是否相同，还有排序的功能

# 麻将牌的花色
enum Suit {
	TIAO,  # 条
	TONG,  # 筒
	WAN    # 万
}

# 麻将牌的基本属性：[花色]、[点数]、[id]
var suit: Suit
var rank: int  # 1-9
var id: int    # 唯一标识符

func _init(p_suit: Suit, p_rank: int, p_id: int = -1):
	suit = p_suit
	rank = p_rank
	# 如果没有显示设置p_id，就调用generate_id生成p_id
	id = p_id if p_id != -1 else generate_id()

# 生成唯一ID
func generate_id() -> int:
	return hash(str(suit) + str(rank) + str(Time.get_unix_time_from_system()))

# 获取花色名称
func get_suit_name() -> String:
	match suit:
		Suit.TIAO:
			return "条"
		Suit.TONG:
			return "筒"
		Suit.WAN:
			return "万"
		_:
			return "未知"

# 获取牌的显示名称（后面在UI层面的初始化，可以在UI_Manager调用这里后，生成单张麻将）
func get_display_name() -> String:
	return str(rank) + get_suit_name()

# 转换为字典（用于网络传输）
func to_dict() -> Dictionary:
	return {
		"suit": get_suit_name(),
		"rank": rank,
		"id": id
	}

# 从字典创建牌（创建单张牌）
static func from_dict(data: Dictionary):
	var suit_value: Suit
	match data.get("suit", ""):
		"条":
			suit_value = Suit.TIAO
		"筒":
			suit_value = Suit.TONG
		"万":
			suit_value = Suit.WAN
		_:
			suit_value = Suit.TIAO
	
	var new_card = load("res://scripts/MahjongCard.gd").new(suit_value, data.get("rank", 1), data.get("id", -1))
	return new_card

# 比较两张牌是否相同（不考虑ID）
func equals(other) -> bool:
	if not other is MahjongCard:
		return false
	return suit == other.suit and rank == other.rank

# 用于排序的比较函数
func compare_to(other) -> int:
	if not other is MahjongCard:
		return 0
	if suit != other.suit:
		return suit - other.suit
	return rank - other.rank

# 检查牌的有效性
func is_valid() -> bool:
	return rank >= 1 and rank <= 9 and suit in [Suit.TIAO, Suit.TONG, Suit.WAN]

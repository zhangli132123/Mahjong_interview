# Mahjong 项目接口文档（API Reference）

> 适用于当前仓库的 Godot 多人麻将项目。内容基于 `scripts/GameLogic.gd` 与 `scripts/MahjongGame.gd` 的实现，帮助后续功能开发与联机集成。

## 概览
- 运行模型：服务端持有规则引擎（`MahjongGame`），客户端通过 `GameLogic` 发送操作，接收服务端广播的“动作结果 + 状态快照”，据此更新 UI。
- 职责划分：
  - `GameLogic.gd`：网络、房间管理、RPC、广播、UI信号桥接。
  - `MahjongGame.gd`：一局麻将的状态机与规则处理（发牌、摸/打、碰/杠/胡、回合轮转、结束）。
- 多房间支持：服务端用 `room_games: Dictionary` 管理 `room_id -> MahjongGame` 映射，确保并行房间互不干扰。

## 数据结构
- `MahjongCard.to_dict()`：序列化牌对象（参考 `MahjongCard.gd`）。
- `game_snapshot: Dictionary`（服务端广播给客户端的公共快照）：
  - `player_count: int`
  - `players_info: Array[Dictionary]`（每个玩家公开信息，含 `position`）
  - `player_positions: Dictionary`（`peer_id -> position_index`）
  - `game_state: int`（`MahjongGame.GameState` 枚举）
  - `current_round: int`
  - `dealer_index: int`
  - `current_player_index: int`
  - `player_discarded_cards: Array[Array[Dictionary]]`
  - `last_discarded_card: Dictionary|null`
  - `deck_size: int`
  - `available_actions: Dictionary{ peer_id_string -> { can_peng: bool, can_gang: bool, can_hu: bool, current_turn: bool } }`
- `private_info: Dictionary`（针对每个客户端的私有信息，如手牌等，来源 `MahjongGame.get_player_private_info(peer_id)`）。
- `action_data: Dictionary`（客户端发起的操作）：
  - 基本结构：`{ "type": String, ... }`
  - 例：`{"type": "play", "card_index": int}`；`{"type": "draw"}`；`{"type": "peng", "card": Dictionary}`；`{"type": "gang", "card": Dictionary}`；`{"type": "win", "card": Dictionary}`；`{"type": "pass"}`。
- `action_result: Dictionary`（服务端处理后的结果）：
  - 典型结构：`{ "success": bool, "message": String, ... }`（可能附带额外字段）。

## GameLogic.gd（协调器 / 客户端入口）

### 信号（客户端接收，用于驱动 UI）
- `status_updated(status_text: String)`：连接/房间状态文本。
- `message_received(sender_id: int, message: String)`：房间内聊天消息。
- `system_message(message: String)`：系统提示（如操作结果、房间事件）。
- `ready_status_updated(ready_count: int, total_count: int, is_room_ready: bool)`：房间准备进度。
- `room_info_updated(room_id: int, player_count: int, max_players: int, is_ready: bool)`：房间基础信息。
- `room_ready_notified(room_id: int)`：房间满员/就绪通知。
- `chat_enabled(enabled: bool)`：聊天开关。
- `game_started()`：大局开始。
- `game_state_changed(new_state: int)`：局状态变化（`MahjongGame.GameState`）。
- `player_turn_changed(player_index: int, peer_id: int)`：回合变更。
- `card_dealt(cards: Array)`：发牌（如后续扩展）。
- `card_drawn(card: Dictionary)`：摸牌（如后续扩展）。
- `card_discarded(player_index: int, card: Dictionary)`：有人出牌。
- `action_available(actions: Dictionary)`：当前客户端可用的操作（来自快照的裁剪）。
- `round_ended(winner_index: int, winner_peer_id: int)`：小局结束。
- `game_ended()`：整场结束。
- `player_info_updated(players_info: Array)`：公共快照的玩家概览。
- `private_info_updated(private_info: Dictionary)`：当前客户端的私有信息（手牌等）。

### 客户端公开方法（UI 调用入口）
- `join_server(ip: String = "127.0.0.1", port: int = 9000) -> bool`
  - 连接到服务端。返回是否成功（失败时会发出 `system_message`）。
- `disconnect_from_network()`
  - 断开连接并重置状态。
- `send_message(message: String)`
  - 向房间发送聊天消息（经服务端广播）。
- `toggle_ready()`
  - 切换准备状态（经服务端确认与房间广播）。
- `get_current_ready_state() -> bool`
  - 获取当前客户端在房间内的准备状态（本地视图）。
- `handle_player_action(action_type: String, action_params: Dictionary = {})`
  - 统一动作入口：构造 `action_data` 并发给服务端。
- 便捷操作封装（等价于 `handle_player_action`）：
  - `play_card(card_index: int)`
  - `draw_card()`
  - `peng_card(card_data: Dictionary)`
  - `gang_card(card_data: Dictionary)`
  - `win_game(card_data: Dictionary)`
  - `pass_action()`

### 服务端专属方法（内部使用 / RPC 路由）
- `start_server(port: int = 9000) -> bool`
  - 启动服务端（支持多房间）。
- `start_mahjong_game(room: Room)`
  - 为指定房间创建并启动一局麻将，连接 `MahjongGame` 的房间级信号，并发送初始快照。
- `handle_mahjong_action(action_data: Dictionary)`（客户端调用触发 RPC）
  - 将动作转发到服务端处理流程。
- `@rpc("any_peer", "call_local") _send_mahjong_action(action_data: Dictionary)`
  - 服务端接收客户端动作，找到所属房间的 `game`，调用 `game.process_player_action(sender_id, action_data)`，随后广播 `action_result` 与 `game_snapshot`。
- 房间广播与通知：
  - `_broadcast_room_status(room: Room)`、`_broadcast_room_ready(room: Room)`、`@rpc _send_room_info_to_player(...)`、`@rpc _notify_room_ready(room_id: int)`。
- 游戏广播：
  - `_broadcast_game_started(room: Room)`、`_broadcast_game_state(room: Room, game: MahjongGame)`、`@rpc _update_game_state(game_snapshot, private_info)`。
  - `_broadcast_action_result(room: Room, sender_id: int, result: Dictionary)`、`@rpc _notify_action_result(sender_id: int, result: Dictionary)`。
- 房间级事件桥接（绑定自 `MahjongGame` 的信号）：
  - `_on_game_state_changed(room_id: int, new_state: int)`、`@rpc _notify_game_state_changed(new_state: int)`。
  - `_on_player_turn_changed(room_id: int, player_index: int)`、`@rpc _notify_player_turn_changed(player_index: int, peer_id: int)`。
  - `_on_card_discarded(room_id: int, player_index: int, card: MahjongCard)`、`@rpc _notify_card_discarded(player_index: int, card_data: Dictionary)`。
  - `_on_round_ended(room_id: int, winner_index: int)`、`@rpc _notify_round_ended(winner_index: int, winner_peer_id: int)`。
  - `_on_game_ended(room_id: int)`、`@rpc _notify_game_ended()`。

### 客户端应当遵循的用法
- 不在客户端持有/操作服务端的 `MahjongGame` 对象；一切 UI 刷新以 `@rpc _update_game_state` 下发的 `game_snapshot + private_info` 为准。
- 动作发起统一走 `handle_player_action` 或其便捷方法；客户端不直接调用规则引擎函数。
- UI 通过信号（比如 `action_available`、`player_turn_changed` 等）驱动交互，并根据 `available_actions` 判定可行操作。

## MahjongGame.gd（规则引擎 / 服务端权威）

### 枚举与常量
- `GameState`：`WAITING`、`DEALING`、`PLAYING`、`ROUND_END`、`GAME_END`。
- `ROUNDS_PER_GAME = 12`、`CARDS_PER_SUIT = 9`、`SUITS_COUNT = 3`、`TOTAL_CARDS = 108`、`HAND_CARDS_COUNT = 13`。

### 信号（服务端发出，GameLogic 绑定后广播）
- `game_state_changed(new_state: GameState)`
- `player_turn_changed(player_index: int)`
- `card_discarded(player_index: int, card: MahjongCard)`
- `round_ended(winner_index: int)`
- `game_ended()`

### 公开方法（服务端内部调用）
- `add_player(peer_id: int, player_name: String = "") -> bool`
- `remove_player(peer_id: int) -> bool`
- `get_player(peer_id: int) -> MahjongPlayer`
- `get_player_index(peer_id: int) -> int`
- `can_start_game() -> bool`
- `start_game() -> bool`
- `start_new_round()`
- `create_deck()`、`shuffle_deck()`、`deal_cards()`
- `draw_card(player_index: int) -> MahjongCard`（在代码中被调用；具体签名视实现）
- `process_player_action(sender_id: int, action_data: Dictionary) -> Dictionary`
  - 动作分发与规则判定的入口，涵盖出牌/摸牌/碰/杠/胡/过等。
- `player_turn_changed.emit(current_player_index)`、`next_turn()`（轮转回合）
- `end_round(winner_index: int)`、`end_game()`
- `get_available_actions() -> Dictionary`（按玩家生成可用操作标志）
- `get_game_snapshot() -> Dictionary`、`get_room_snapshot() -> Dictionary`
- `get_all_players_info() -> Array`
- `get_player_private_info(peer_id: int) -> Dictionary`

### 典型规则动作（内部）
- 碰/杠/胡相关：
  - 判定：`can_player_peng_card(...)`、`can_player_gang_card(...)`、`can_player_hu(...)`。
  - 执行：`execute_player_peng(...)`、`execute_player_gang(...)`、`execute_player_hu(...)`。
  - 动作由 `process_player_action` 统一路由，成功后更新状态并发出必要信号（例如 `player_turn_changed`、`card_discarded` 或在 `end_round` 前后发出相应信号）。

### 快照更新
- `update_room_snapshot()`：构建并刷新 `room_snapshot`（供 `get_game_snapshot()` 返回）。
- 私有信息：`get_player_private_info(peer_id)`，仅对指定玩家返回可见数据。

## 房间与多房间映射
- `room_games: Dictionary`（服务端）：`room_id -> MahjongGame`。
  - 赋值：`start_mahjong_game(room)` 中 `room_games[room.room_id] = game`。
  - 清理：`_on_game_ended(room_id)` 中 `room_games.erase(room_id)`。
  - 读取：准备完成时决定 `start_new_round()` 或新建；处理玩家操作与广播时按房间路由。

## 使用示例（客户端）
```gdscript
# 连接到服务器
var ok := game_logic.join_server("127.0.0.1", 9000)
if not ok:
    return

# 切换准备状态
game_logic.toggle_ready()

# 监听信号更新 UI
func _ready():
    game_logic.status_updated.connect(_on_status)
    game_logic.player_info_updated.connect(_on_players)
    game_logic.private_info_updated.connect(_on_private)
    game_logic.action_available.connect(_on_actions)

func _on_actions(actions: Dictionary):
    if actions.get("can_peng", false):
        # 例如从最后一张打出的牌构造 card_data
        var card_data := {"suit": 0, "rank": 3, "id": 42}
        game_logic.peng_card(card_data)

# 出牌
game_logic.play_card(0)

# 摸牌
game_logic.draw_card()

# 胡牌
var winning_tile := {"suit": 1, "rank": 9, "id": 77}
game_logic.win_game(winning_tile)
```

## 开发注意事项
- 客户端只消费服务端的广播，不直接访问服务端的 `MahjongGame` 实例；避免状态偏差与作弊风险。
- 任何新规则事件（如更细粒度的碰/杠/胡动画）建议仍走“动作结果 → 状态快照”的主通路，必要时可在 `MahjongGame` 增加细粒度信号并由 `GameLogic` 路由，但要保证时序与快照一致性。
- 多房间下所有广播都必须按 `room_id` 进行路由；新增 API 时注意房间隔离。

---
如需扩展本 API（例如新增记分、结算详情、观战模式），建议在 `MahjongGame` 中保持规则内聚，在 `GameLogic` 中统一广播与房间上下文处理，客户端只依赖信号与快照渲染 UI。

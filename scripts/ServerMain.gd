extends Node

## 独立服务端入口脚本：在_ready中启动GameLogic为服务器模式

var game_logic

var log_level := "info" # 可选: debug|info|warn|error
var port := 9000
var log_to_file := false
var log_file_path := "user://server.log"
var log_file: FileAccess

func _parse_args():
    var args := OS.get_cmdline_args()
    for a in args:
        if a.begins_with("--port="):
            var p := a.split("=")[1]
            if p.is_valid_int():
                port = int(p)
        elif a.begins_with("--log-level="):
            var lvl := a.split("=")[1].to_lower()
            if ["debug","info","warn","error"].has(lvl):
                log_level = lvl
        elif a == "--log-file":
            log_to_file = true
        elif a.begins_with("--log-file="):
            log_to_file = true
            log_file_path = a.split("=")[1]

    # 环境变量兜底
    var env_port := OS.get_environment("MAHJONG_PORT")
    if env_port != "" and env_port.is_valid_int():
        port = int(env_port)
    var env_loglevel := OS.get_environment("MAHJONG_LOG_LEVEL").to_lower()
    if ["debug","info","warn","error"].has(env_loglevel):
        log_level = env_loglevel
    var env_logfile := OS.get_environment("MAHJONG_LOG_FILE")
    if env_logfile != "":
        log_to_file = true
        log_file_path = env_logfile

func _open_log_file():
    if not log_to_file:
        return
    log_file = FileAccess.open(log_file_path, FileAccess.READ_WRITE)
    if log_file:
        log_file.seek_end()

func _log(level: String, msg: String):
    var levels := {"debug":0, "info":1, "warn":2, "error":3}
    if levels.get(level, 1) < levels.get(log_level, 1):
        return
    var line := "[%s] %s" % [level.to_upper(), msg]
    print(line)
    if log_file:
        log_file.store_string("%s\n" % line)

func _ready():
    _parse_args()
    _open_log_file()
    _log("info", "[ServerMain] 初始化服务端入口...")
    game_logic = GameLogic.new()
    add_child(game_logic)

    var ok = game_logic.start_server(port)
    if ok:
        _log("info", "[ServerMain] 服务端已启动，端口:%d" % port)
    else:
        _log("error", "[ServerMain] 服务端启动失败")

    # 周期性输出状态，便于云端观察
    var t := Timer.new()
    t.wait_time = 10.0
    t.autostart = true
    t.one_shot = false
    add_child(t)
    t.timeout.connect(_on_status_tick)

func _on_status_tick():
    var rooms: Dictionary = {}
    if game_logic and game_logic.room_manager:
        rooms = game_logic.room_manager.rooms
    var room_count := rooms.size()
    var player_count := 0
    for r in rooms.values():
        player_count += r.players.size()
    _log("debug", "[ServerMain] 房间数:%d, 玩家数:%d" % [room_count, player_count])

extends Node
## Relay server: every client sends its own state, everyone else receives it.
## Messages are JSON text. Client -> server: {"t":"s","n":name,"c":"#hex","p":[...]}
## Server -> client: {"t":"s","id":int,...}, {"t":"hello","id":int}, {"t":"left","id":int}

const MAX_CLIENTS := 32
const TIMEOUT_MSEC := 15000

var _tcp := TCPServer.new()
var _pending: Array[WebSocketPeer] = []
var _clients: Dictionary = {}   # id -> WebSocketPeer
var _last_seen: Dictionary = {} # id -> msec
var _next_id := 1


func _ready() -> void:
	Engine.max_fps = 30
	var port_text := OS.get_environment("PORT")
	var port := int(port_text) if port_text != "" else 8080
	var err := _tcp.listen(port)
	if err != OK:
		push_error("Could not listen on port %d (error %d)" % [port, err])
		get_tree().quit(1)
		return
	print("Gorilla Tag server listening on port ", port)


func _process(_delta: float) -> void:
	while _tcp.is_connection_available():
		var ws := WebSocketPeer.new()
		var conn := _tcp.take_connection()
		conn.set_no_delay(true)
		if ws.accept_stream(conn) == OK:
			_pending.append(ws)
	for ws in _pending.duplicate():
		ws.poll()
		match ws.get_ready_state():
			WebSocketPeer.STATE_OPEN:
				_pending.erase(ws)
				_admit(ws)
			WebSocketPeer.STATE_CLOSED:
				_pending.erase(ws)
	var now := Time.get_ticks_msec()
	for id in _clients.keys():
		var ws: WebSocketPeer = _clients[id]
		ws.poll()
		if ws.get_ready_state() != WebSocketPeer.STATE_OPEN \
				or now - int(_last_seen[id]) > TIMEOUT_MSEC:
			_drop(id)
			continue
		while ws.get_available_packet_count() > 0:
			_last_seen[id] = now
			var packet := ws.get_packet()
			if ws.was_string_packet():
				_handle(id, packet.get_string_from_utf8())
			else:
				_relay_voice(id, packet)


func _admit(ws: WebSocketPeer) -> void:
	if _clients.size() >= MAX_CLIENTS:
		ws.close(1013, "full")
		return
	var id := _next_id
	_next_id += 1
	_clients[id] = ws
	_last_seen[id] = Time.get_ticks_msec()
	ws.send_text(JSON.stringify({"t": "hello", "id": id}))
	print("join ", id, " (", _clients.size(), " online)")


func _handle(id: int, text: String) -> void:
	if text.length() > 2000:
		return
	var data: Variant = JSON.parse_string(text)
	if typeof(data) != TYPE_DICTIONARY or data.get("t", "") != "s":
		return
	data["id"] = id
	var out := JSON.stringify(data)
	for other in _clients.keys():
		if other != id:
			(_clients[other] as WebSocketPeer).send_text(out)


## Voice: client sends [1, pcm16 mono 16 kHz...]; others get [1, id u32, pcm...].
func _relay_voice(id: int, packet: PackedByteArray) -> void:
	if packet.size() < 3 or packet.size() > 4000 or packet[0] != 1:
		return
	var out := PackedByteArray([1, 0, 0, 0, 0])
	out.encode_u32(1, id)
	out.append_array(packet.slice(1))
	for other in _clients.keys():
		if other != id:
			(_clients[other] as WebSocketPeer).send(out, WebSocketPeer.WRITE_MODE_BINARY)


func _drop(id: int) -> void:
	var ws: WebSocketPeer = _clients[id]
	_clients.erase(id)
	_last_seen.erase(id)
	ws.close()
	var out := JSON.stringify({"t": "left", "id": id})
	for other in _clients.keys():
		(_clients[other] as WebSocketPeer).send_text(out)
	print("leave ", id, " (", _clients.size(), " online)")

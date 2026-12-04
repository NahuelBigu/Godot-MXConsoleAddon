extends Node
## Bounded, nonblocking loopback HTTP server. A 204 means accepted, not applied.
const PORT := 17421
const MAX_CLIENTS := 16
const MAX_BYTES := 262144
const MAX_EVENTS := 512
const MAX_BATCH := 64
const CLIENT_TIMEOUT_MS := 2000
const FRAME_BUDGET_US := 2000

var _server: TCPServer
var _clients: Array = []
var _pending_events: Array = []
var _snapshot_json := "{}"
var session_id := "%s-%s" % [OS.get_process_id(), Time.get_ticks_usec()]
var rejected_events := 0
## Event schema this addon accepts; the Logi plugin (GodotMxBridge) must send the same one.
const EVENTS_SCHEMA := 2
## Set once a plugin with another bridge version talks to us; shown in the MX panel.
var compatibility_warning := ""

func _ready() -> void:
	var tcp := TCPServer.new()
	var err := tcp.listen(PORT, "127.0.0.1")
	if err != OK:
		push_warning("MX bridge: cannot bind loopback port %d: %s" % [PORT, err])
		return
	_server = tcp
	print("[MX Creative Console] Bridge v3 escuchando en http://127.0.0.1:%d" % PORT)

func _exit_tree() -> void:
	if _server:
		_server.stop()
	for item in _clients:
		item.peer.disconnect_from_host()
	_clients.clear()
	_pending_events.clear()

func set_snapshot_json(json_text: String) -> void:
	var data: Variant = JSON.parse_string(json_text)
	if data is Dictionary:
		data["session"] = session_id
		_snapshot_json = JSON.stringify(data)

func take_pending_events() -> Array:
	var count := mini(MAX_BATCH, _pending_events.size())
	var result := _pending_events.slice(0, count)
	_pending_events = _pending_events.slice(count)
	return result

func _process(_delta: float) -> void:
	if _server == null:
		return
	var started := Time.get_ticks_usec()
	var accepted := 0
	while _server.is_connection_available() and accepted < 4:
		var peer := _server.take_connection()
		accepted += 1
		if _clients.size() >= MAX_CLIENTS:
			peer.disconnect_from_host()
		else:
			_clients.append({"peer": peer, "buf": PackedByteArray(),
				"response": PackedByteArray(), "offset": 0, "started": Time.get_ticks_msec()})
	var count := _clients.size()
	for _index in range(count):
		if Time.get_ticks_usec() - started >= FRAME_BUDGET_US:
			break
		var item: Dictionary = _clients.pop_front()
		if not _process_client(item):
			_clients.append(item)

func _process_client(item: Dictionary) -> bool:
	var peer: StreamPeerTCP = item.peer
	peer.poll()
	if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED 			or Time.get_ticks_msec() - int(item.started) > CLIENT_TIMEOUT_MS:
		peer.disconnect_from_host()
		return true
	var response: PackedByteArray = item.response
	if not response.is_empty():
		var sent := peer.put_partial_data(response.slice(int(item.offset), int(item.offset) + 16384))
		if sent[0] != OK:
			peer.disconnect_from_host()
			return true
		item.offset = int(item.offset) + int(sent[1])
		if int(item.offset) >= response.size():
			peer.disconnect_from_host()
			return true
		return false
	var avail := mini(peer.get_available_bytes(), 16384)
	if avail > 0:
		var received := peer.get_partial_data(avail)
		if received[0] != OK:
			peer.disconnect_from_host()
			return true
		var buffer: PackedByteArray = item.buf
		buffer.append_array(received[1])
		item.buf = buffer
		if buffer.size() > MAX_BYTES:
			_reply(item, 413)
		else:
			_try_handle_request(item)
	return false

func _try_handle_request(item: Dictionary) -> void:
	var buffer: PackedByteArray = item.buf
	# Header bytes are ASCII; locate delimiter before decoding the UTF-8 body.
	var separator := -1
	for i in range(maxi(0, buffer.size() - 16388), buffer.size() - 3):
		if buffer[i] == 13 and buffer[i + 1] == 10 and buffer[i + 2] == 13 and buffer[i + 3] == 10:
			separator = i
			break
	# A body may arrive over multiple frames; retain the parsed header offset.
	separator = int(item.get("header_end", separator))
	if separator < 0:
		if buffer.size() > 8192:
			_reply(item, 431)
		return
	item.header_end = separator
	var lines := buffer.slice(0, separator).get_string_from_ascii().split("\r\n")
	var request := lines[0].split(" ", false)
	if request.size() != 3:
		_reply(item, 400)
		return
	var headers := {}
	for line in lines:
		var colon := line.find(":")
		if colon >= 0:
			headers[line.substr(0, colon).to_lower()] = line.substr(colon + 1).strip_edges()
	var length_text := str(headers.get("content-length", "0"))
	if not length_text.is_valid_int() or headers.has("transfer-encoding"):
		_reply(item, 400)
		return
	var length := int(length_text)
	if length < 0 or length > MAX_BYTES - separator - 4:
		_reply(item, 413)
		return
	if buffer.size() < separator + 4 + length:
		return
	if request[0] == "GET" and request[1] == "/context":
		_reply(item, 200, _snapshot_json)
	elif request[0] == "POST" and request[1] == "/events":
		var body := buffer.slice(separator + 4, separator + 4 + length).get_string_from_utf8()
		_reply(item, _append_events_from_body(body))
	else:
		_reply(item, 404)

func _append_events_from_body(body: String) -> int:
	var parser := JSON.new()
	if parser.parse(body) != OK:
		return 400
	var data: Variant = parser.data
	if not data is Dictionary:
		return 400
	var schema := int(data.get("schema", 0))
	if schema != EVENTS_SCHEMA:
		_warn_version_mismatch(schema)
		return 400
	var events: Variant = data.get("events")
	if not events is Array or events.is_empty() or events.size() > MAX_BATCH:
		return 400
	if _pending_events.size() + events.size() > MAX_EVENTS:
		rejected_events += events.size()
		return 429
	for event in events:
		if not event is Dictionary or str(event.get("id", "")).is_empty():
			return 400
		if str(event.get("session", "")) != session_id:
			return 409
		if str(event.get("context_token", "")).is_empty():
			return 400
		if str(event.get("kind", "")) not in ["trigger", "set_bool", "set_float", "set_int", "editor_shortcut"]:
			return 400
	_pending_events.append_array(events)
	return 204

func _warn_version_mismatch(schema: int) -> void:
	if not compatibility_warning.is_empty():
		return
	if schema < EVENTS_SCHEMA:
		compatibility_warning = ("The Logi plugin (GodotMxBridge) is outdated, so its actions are ignored. "
			+ "Update it to 1.1.0 or newer from the Logi Marketplace in Logi Options+.")
	else:
		compatibility_warning = ("This addon is older than the Logi plugin (GodotMxBridge), so its actions are ignored. "
			+ "Update the MX Creative Console addon from the Godot Asset Store.")
	push_warning("MX Creative Console: " + compatibility_warning)

func _reply(item: Dictionary, status: int, body: String = "") -> void:
	var bytes := body.to_utf8_buffer()
	var header := "HTTP/1.1 %d Response\r\nContent-Type: application/json\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" % [status, bytes.size()]
	var packet := header.to_utf8_buffer()
	packet.append_array(bytes)
	item.response = packet
	item.offset = 0


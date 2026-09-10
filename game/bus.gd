extends Node

const DEFAULT_PORT := 9080

var world: Node
var bus_mode := "ws"
var port := DEFAULT_PORT

var _seq := 0
var _mutex := Mutex.new()
var _inbound: Array = []
var _conns: Array = []
var _stdio_conn: Dictionary = {}
var _stdio_alive := false
var _stdin_thread: Thread
var _stdin_running := false
var _tcp: TCPServer
var _peers := {}
var _peer_seq := 1
var _started := false


func start(p_world: Node) -> void:
	world = p_world
	_parse_args()
	_started = true
	if bus_mode == "stdio":
		_start_stdio()
	else:
		_start_ws()
	if world.has_method("set_hud"):
		if bus_mode == "stdio":
			world.set_hud("va-bus v1  stdio")
		else:
			world.set_hud("va-bus v1  ws://127.0.0.1:%d" % port)


func _parse_args() -> void:
	var args := OS.get_cmdline_user_args()
	var i := 0
	while i < args.size():
		var a := str(args[i])
		if a.begins_with("--bus="):
			bus_mode = a.substr(6)
		elif a == "--bus" and i + 1 < args.size():
			i += 1
			bus_mode = str(args[i])
		elif a.begins_with("--port="):
			port = int(a.substr(7))
		elif a == "--port" and i + 1 < args.size():
			i += 1
			port = int(args[i])
		i += 1
	if bus_mode != "stdio" and bus_mode != "ws":
		printerr("va-bus: unknown --bus=%s, defaulting to ws" % bus_mode)
		bus_mode = "ws"


func _start_stdio() -> void:
	_stdio_conn = {"id": "stdio", "actor": "", "kind": "stdio"}
	_conns.append(_stdio_conn)
	_stdio_alive = true
	_stdin_running = true
	_stdin_thread = Thread.new()
	_stdin_thread.start(_stdin_loop)
	printerr("va-bus: stdio listening")


func _stdin_loop() -> void:
	var acc := PackedByteArray()
	while _stdin_running:
		var chunk := OS.read_buffer_from_stdin(1)
		if chunk.is_empty():
			_push_raw(_stdio_conn, "")
			break
		if chunk[0] == 10:
			var n := acc.size()
			if n > 0 and acc[n - 1] == 13:
				acc = acc.slice(0, n - 1)
			var line := acc.get_string_from_utf8()
			acc = PackedByteArray()
			_push_raw(_stdio_conn, line)
		else:
			acc.append_array(chunk)


func _start_ws() -> void:
	_tcp = TCPServer.new()
	var err := _tcp.listen(port, "127.0.0.1")
	if err != OK:
		printerr("va-bus: ws listen failed on 127.0.0.1:%d err=%s" % [port, err])
		_tcp = null
		return
	printerr("va-bus: ws listening on 127.0.0.1:%d" % port)


func _process(_delta: float) -> void:
	if not _started:
		return
	if bus_mode == "ws":
		_poll_ws()


func service_physics() -> void:
	var items := _drain()
	for item in items:
		_dispatch(item["conn"], item["raw"])
	_flush_world_events()
	if Engine.get_physics_frames() % 3 == 0:
		_broadcast_state()


func _push_raw(conn: Dictionary, raw: String) -> void:
	_mutex.lock()
	_inbound.append({"conn": conn, "raw": raw})
	_mutex.unlock()


func _drain() -> Array:
	_mutex.lock()
	var out: Array = _inbound.duplicate()
	_inbound.clear()
	_mutex.unlock()
	return out


func _poll_ws() -> void:
	if _tcp:
		while _tcp.is_connection_available():
			_peer_seq += 1
			var ws := WebSocketPeer.new()
			ws.accept_stream(_tcp.take_connection())
			_peers[_peer_seq] = ws
			var conn := {"id": "ws-%d" % _peer_seq, "actor": "", "kind": "ws", "peer_id": _peer_seq, "peer": ws}
			_conns.append(conn)
			printerr("va-bus: peer %d connected" % _peer_seq)
	var dead: Array = []
	for peer_id in _peers.keys():
		var peer: WebSocketPeer = _peers[peer_id]
		peer.poll()
		var st := peer.get_ready_state()
		if st == WebSocketPeer.STATE_OPEN:
			while peer.get_available_packet_count() > 0:
				var pkt := peer.get_packet()
				var conn := _conn_for_peer(int(peer_id))
				if not peer.was_string_packet():
					_send_error(conn, "", "malformed", "binary frames are a protocol error")
					continue
				_push_raw(conn, pkt.get_string_from_utf8())
		elif st == WebSocketPeer.STATE_CLOSED:
			dead.append(int(peer_id))
	for peer_id in dead:
		printerr("va-bus: peer %d closed" % peer_id)
		_unbind_peer(int(peer_id))
		_peers.erase(peer_id)


func _conn_for_peer(peer_id: int) -> Dictionary:
	for c in _conns:
		if int(c.get("peer_id", -1)) == peer_id:
			return c
	return {"id": "ws-%d" % peer_id, "actor": "", "kind": "ws"}


func _unbind_peer(peer_id: int) -> void:
	var keep: Array = []
	for c in _conns:
		if int(c.get("peer_id", -1)) == peer_id:
			c["actor"] = ""
		else:
			keep.append(c)
	_conns = keep


func _dispatch(conn: Dictionary, raw: String) -> void:
	if raw == "":
		if conn.get("kind", "") == "stdio":
			_stdio_alive = false
			conn["actor"] = ""
			printerr("va-bus: stdio EOF, world keeps ticking")
		return
	var stripped := raw.strip_edges()
	if stripped.is_empty():
		return
	var parsed = JSON.parse_string(stripped)
	if typeof(parsed) != TYPE_DICTIONARY:
		_send_error(conn, "", "malformed", "not a JSON object")
		return
	var msg: Dictionary = parsed
	if not msg.has("v") or not msg.has("type"):
		_send_error(conn, str(msg.get("id", "")), "malformed", "missing v or type")
		return
	var t := str(msg["type"])
	if _as_int(msg["v"]) != 1:
		if t == "action":
			_send_ack(conn, str(msg.get("id", "")), {
				"ok": false,
				"verb": str((msg.get("payload", {}) as Dictionary).get("verb", "")) if typeof(msg.get("payload", {})) == TYPE_DICTIONARY else "",
				"epoch": _as_int((msg.get("payload", {}) as Dictionary).get("epoch", 0)) if typeof(msg.get("payload", {})) == TYPE_DICTIONARY else 0,
				"actor": str(conn.get("actor", "")),
				"code": "bad_version",
				"msg": "v must be 1",
			})
		else:
			_send_error(conn, str(msg.get("id", "")), "bad_version", "v must be 1")
		return
	match t:
		"hello":
			_on_hello(conn, msg)
		"action":
			_on_action(conn, msg)
		"speech":
			_on_speech(conn, msg)
		"ping":
			_send(conn, _envelope("pong", str(msg.get("id", "")), {}))
		"pong":
			pass
		"error":
			printerr("va-bus: remote error %s" % stripped)
		_:
			pass


func _on_hello(conn: Dictionary, msg: Dictionary) -> void:
	var payload = msg.get("payload", {})
	if typeof(payload) != TYPE_DICTIONARY:
		payload = {}
	var want := str(payload.get("actor", ""))
	var actor := want
	if actor == "":
		actor = world.first_unbound(_bound_actors())
		if actor == "":
			_send_error(conn, str(msg.get("id", "")), "bind_failed", "no unbound creature")
			return
	elif not world.has_creature(actor):
		_send_error(conn, str(msg.get("id", "")), "bind_failed", "unknown actor")
		return
	else:
		for other in _conns:
			if other != conn and str(other.get("actor", "")) == actor:
				_steal(other)
	var persona_id := str(payload.get("persona", "fox"))
	if persona_id == "":
		persona_id = "fox"
	var bound: Dictionary = world.bind_persona(actor, persona_id)
	if not bound.get("ok", false):
		_send_error(conn, str(msg.get("id", "")), str(bound.get("code", "unknown_persona")), str(bound.get("msg", "unknown persona")))
		return
	conn["actor"] = actor
	if world.has_method("set_hud"):
		world.set_hud("va-bus v1  persona=%s" % persona_id)
	var beat := str(payload.get("beat", "")).strip_edges()
	if beat != "" and world.has_method("play_beat"):
		world.play_beat(beat)
	var hello_ok := _envelope("hello_ok", str(msg.get("id", "")), {
		"role": "game",
		"protocol": 1,
		"actor": actor,
		"persona": persona_id,
		"personas": world.persona_ids(),
		"tick_hz": 60,
		"state_hz": 20,
		"arena": world.arena_info(),
	})
	_send(conn, hello_ok)
	_send(conn, _envelope("state", _next_id(), world.export_state()))
	if world.has_method("on_controller_bound"):
		world.on_controller_bound(actor)


func _steal(other: Dictionary) -> void:
	other["actor"] = ""
	if other.get("kind", "") == "ws" and other.has("peer"):
		var peer: WebSocketPeer = other["peer"]
		if peer.get_ready_state() == WebSocketPeer.STATE_OPEN:
			peer.close()
	printerr("va-bus: stole bind from %s" % other.get("id", ""))


func _bound_actors() -> Array:
	var out: Array = []
	for c in _conns:
		var a := str(c.get("actor", ""))
		if a != "":
			out.append(a)
	return out


func _on_action(conn: Dictionary, msg: Dictionary) -> void:
	var payload = msg.get("payload", {})
	if typeof(payload) != TYPE_DICTIONARY:
		payload = {}
	var ack: Dictionary = world.apply_action(payload, str(conn.get("actor", "")))
	_send_ack(conn, str(msg.get("id", "")), ack)


func _on_speech(conn: Dictionary, msg: Dictionary) -> void:
	if str(conn.get("actor", "")) == "":
		return
	var payload = msg.get("payload", {})
	if typeof(payload) != TYPE_DICTIONARY:
		return
	if not payload.has("actor"):
		payload = payload.duplicate()
		payload["actor"] = conn["actor"]
	world.apply_speech(payload)


func _flush_world_events() -> void:
	if world == null or not world.has_method("pop_world_events"):
		return
	if not _any_bound():
		return
	var evs: Array = world.pop_world_events()
	if evs.is_empty():
		return
	for payload in evs:
		var env := _envelope("world_event", _next_id(), payload)
		_send_bound(env)


func _broadcast_state() -> void:
	if not _any_bound():
		return
	var env := _envelope("state", _next_id(), world.export_state())
	_send_bound(env)


func _any_bound() -> bool:
	for c in _conns:
		if str(c.get("actor", "")) != "":
			return true
	return false


func _send_bound(env: Dictionary) -> void:
	for c in _conns:
		if str(c.get("actor", "")) != "":
			_send(c, env)


func _send_ack(conn: Dictionary, id: String, payload: Dictionary) -> void:
	_send(conn, _envelope("ack", id, payload))


func _send_error(conn: Dictionary, id: String, code: String, msg: String) -> void:
	var eid := id if id != "" else _next_id()
	_send(conn, _envelope("error", eid, {"code": code, "msg": msg}))


func _send(conn: Dictionary, obj: Dictionary) -> void:
	var line := JSON.stringify(obj)
	if conn.get("kind", "") == "stdio":
		if _stdio_alive:
			print(line)
		return
	if conn.get("kind", "") == "ws" and conn.has("peer"):
		var peer: WebSocketPeer = conn["peer"]
		if peer.get_ready_state() == WebSocketPeer.STATE_OPEN:
			peer.send_text(line)


func _envelope(type: String, id: String, payload: Dictionary) -> Dictionary:
	if id == "":
		id = _next_id()
	return {
		"v": 1,
		"type": type,
		"id": id,
		"tick": Engine.get_physics_frames(),
		"t_ms": int(Time.get_unix_time_from_system() * 1000.0),
		"payload": payload,
	}


func _next_id() -> String:
	_seq += 1
	return "g-%06d" % _seq


func _as_int(v) -> int:
	if v is int:
		return v
	if v is float:
		return int(v)
	return 0


func _exit_tree() -> void:
	_stdin_running = false
	if _tcp:
		_tcp.stop()

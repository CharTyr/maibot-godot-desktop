extends SceneTree
## Exercise the resident gateway over ephemeral loopback TCP connections.

class Probe:
	extends "res://scripts/valley_resident_gateway.gd"
	var calls: Array[int] = []
	var last_line := ""
	var slow := false
	var ws_packets := 0
	var error_reason := ""

	func _handle_client_json_line(cd: Dictionary, line_str: String) -> void:
		calls.append(cd.id)
		last_line = line_str
		if slow:
			OS.delay_usec(POLL_BUDGET_USEC + 500)

	func _poll_ws_relay(_deadline_usec: int, line_limit: int) -> int:
		ws_packets += line_limit
		return line_limit

	func _send_json_to_client(cd: Dictionary, payload: Variant) -> void:
		error_reason = payload.error.data.reason
		super._send_json_to_client(cd, payload)


var gw := Probe.new()
var peers: Array[StreamPeerTCP] = []
var failures := 0


func _check(ok: bool, label: String) -> bool:
	if not ok:
		failures += 1
		printerr("[FAIL] ", label)
	return ok


func _connect(count: int) -> bool:
	gw.tcp_server = TCPServer.new()
	if not _check(gw.tcp_server.listen(0, "127.0.0.1") == OK, "loopback listen"):
		return false
	gw.is_listening = true
	for i in count:
		var peer := StreamPeerTCP.new()
		if not _check(peer.connect_to_host("127.0.0.1", gw.tcp_server.get_local_port()) == OK, "connect"):
			return false
		peers.append(peer)
		var deadline := Time.get_ticks_msec() + 2000
		while Time.get_ticks_msec() < deadline:
			peer.poll()
			gw.poll_once()
			if peer.get_status() == StreamPeerTCP.STATUS_CONNECTED and gw._clients_by_id.size() == peers.size():
				break
			OS.delay_msec(1)
		if not _check(peer.get_status() == StreamPeerTCP.STATUS_CONNECTED and gw._clients_by_id.size() == peers.size(),
				"peer %d status=%d accepted=%d" % [i, peer.get_status(), gw._clients_by_id.size()]):
			return false
	return true


func _test_backlog() -> void:
	if not _connect(12):
		return
	var burst := "rpc\n".repeat(512).to_utf8_buffer()
	for peer in peers:
		_check(peer.put_data(burst) == OK, "write first burst")
	var seen := {}
	var max_lines := 0
	var totals_match := true
	gw.ws_relay_url = "fixture"
	for i in 8:
		OS.delay_msec(1)
		var start := gw.calls.size() + gw.ws_packets
		gw.poll_once()
		max_lines = maxi(max_lines, gw.last_poll_lines)
		totals_match = totals_match and gw.calls.size() + gw.ws_packets - start == gw.last_poll_lines
	for cid in gw.calls:
		seen[cid] = true
	_check(seen.size() == peers.size() and gw.ws_packets > 0, "all TCP peers and WS receive turns")
	_check(totals_match and max_lines <= gw.MAX_LINES_PER_TICK, "shared packet limit")
	gw.ws_relay_url = ""
	for peer in peers:
		_check(peer.put_data(burst) == OK, "write second burst")
	OS.delay_msec(2)
	for i in 4:
		gw.poll_once()
	_check(gw.peak_tcp_buffer_bytes <= burst.size(), "queued complete lines defer socket reads")

	gw.slow = true
	var before := gw.calls.size()
	gw.poll_once()
	gw.poll_once()
	_check(gw.calls.size() == before + 2, "one over-budget RPC per poll")
	_check(gw.calls[-1] != gw.calls[-2], "next poll resumes with another peer")
	print("peak_lines=", max_lines, " peak_peer_bytes=", gw.peak_tcp_buffer_bytes, " peers=", seen.size())


func _send_fragment(data: PackedByteArray) -> void:
	var peer := peers[0]
	var client: Dictionary = gw._clients_by_id.values()[0]
	var expected_size: int = client.buf.size() + data.size()
	var deadline := Time.get_ticks_msec() + 2000
	var sent := 0
	while not gw._clients_by_id.is_empty() and Time.get_ticks_msec() < deadline:
		if sent < data.size():
			var result := peer.put_partial_data(data.slice(sent, sent + gw.MAX_TCP_READ_BYTES))
			if not _check(result[0] == OK or result[0] == ERR_BUSY, "write fragment"):
				return
			sent += int(result[1])
		gw.poll_once()
		if sent == data.size() and (gw.last_poll_lines > 0 or int(client.scan_from) == expected_size):
			return
		OS.delay_msec(1)
	_check(sent == data.size() and gw._clients_by_id.is_empty(), "fragment consumed or rejected")


func _test_frames() -> void:
	if not _connect(1):
		return
	var utf8 := "麦麦\n".to_utf8_buffer()
	_send_fragment(utf8.slice(0, 2))
	var client: Dictionary = gw._clients_by_id.values()[0]
	_check(client.scan_from == 2 and gw.calls.is_empty(), "incomplete UTF-8 retained")
	_send_fragment(utf8.slice(2))
	_check(gw.last_line == "麦麦", "fragmented UTF-8 decoded once")
	var full := "x".repeat(gw.MAX_RPC_BUFFER_BYTES)
	_send_fragment(full.to_utf8_buffer())
	_check(client.scan_from == gw.MAX_RPC_BUFFER_BYTES, "complete scan retained across polls")
	_send_fragment("\n".to_utf8_buffer())
	_check(gw.last_line == full, "exactly 1 MiB plus terminator accepted")
	_send_fragment((full + "x").to_utf8_buffer())
	_check(gw._clients_by_id.is_empty() and gw.error_reason == "rpc_buffer_overflow", "overlong line disconnected")
	_check(gw.peak_tcp_buffer_bytes == gw.MAX_RPC_BUFFER_BYTES + 1, "hard receive buffer limit")


func _initialize() -> void:
	_test_backlog()
	gw.stop_listening()
	gw.free()
	peers.clear()
	gw = Probe.new()
	_test_frames()
	gw.stop_listening()
	gw.free()
	print("ISLE_GATEWAY_BACKPRESSURE_CHECK failures=", failures)
	quit(1 if failures else 0)

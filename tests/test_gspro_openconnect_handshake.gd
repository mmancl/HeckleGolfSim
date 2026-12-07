extends SceneTree

var _tested := false


func _initialize() -> void:
	print("=== Running GSPro OpenConnect v1 Handshake & Framing Tests ===")
	process_frame.connect(_on_frame)


func _read_json_responses(client: StreamPeerTCP, expected_count: int, max_frames: int = 40) -> Array[Dictionary]:
	var collected: Array[Dictionary] = []
	var buffer := ""
	for _i in range(max_frames):
		client.poll()
		var avail := client.get_available_bytes()
		if avail > 0:
			buffer += client.get_utf8_string(avail)
			var lines := buffer.split("\n", false)
			for line in lines:
				var trimmed := line.strip_edges()
				if trimmed.is_empty():
					continue
				var parsed: Variant = JSON.parse_string(trimmed)
				if parsed is Dictionary:
					collected.append(parsed)
			if buffer.ends_with("\n"):
				buffer = ""
			if collected.size() >= expected_count:
				break
		await process_frame
	return collected


func _on_frame() -> void:
	if _tested:
		return
	_tested = true

	var tcp_script = load("res://addons/launch_monitors/common/tcp_server/TcpServer.cs")
	assert(tcp_script != null, "TcpServer.cs must load")
	var tcp = tcp_script.new()
	tcp.Port = 49154
	tcp.BindAddress = "127.0.0.1"
	root.add_child(tcp)
	await process_frame
	if tcp.has_method("Restart"):
		tcp.Restart(49154, "127.0.0.1")

	var is_listening := false
	for _attempt in range(10):
		await create_timer(0.05).timeout
		if tcp.call("IsListening") if tcp.has_method("IsListening") else tcp.IsListening:
			is_listening = true
			break
	assert(is_listening, "TcpServer must bind and listen on 127.0.0.1:49154")

	var received_shots: Array[Dictionary] = []
	tcp.connect("HitBall", func(d: Dictionary): received_shots.append(d))

	var client := StreamPeerTCP.new()
	client.connect_to_host("127.0.0.1", 49154)
	for _w in range(20):
		client.poll()
		if client.get_status() == StreamPeerTCP.STATUS_CONNECTED:
			break
		await create_timer(0.05).timeout
	assert(client.get_status() == StreamPeerTCP.STATUS_CONNECTED, "Client must connect to TcpServer")

	# 1. Verify initial handshake greeting (Code 200 + Code 201)
	var greeting := await _read_json_responses(client, 2)
	assert(greeting.size() >= 2, "Expected at least 2 handshake responses on connect, got %d" % greeting.size())
	assert(int(greeting[0].get("Code", 0)) == 200, "First handshake message must be Code 200, got %s" % str(greeting[0]))
	assert(int(greeting[1].get("Code", 0)) == 201, "Second handshake message must be Code 201, got %s" % str(greeting[1]))
	assert(greeting[1].has("Player") and greeting[1]["Player"].get("Handed") == "RH", "Code 201 must include Player Handed")
	print("  PASS: Initial connect receives Code 200 + Code 201 player info.")

	# 2. Verify OpenConnect v1 heartbeat / status packet (ContainsBallData = false)
	var heartbeat_payload := {
		"DeviceID": "SkyTrak",
		"Units": "Yards",
		"ShotNumber": 0,
		"APIversion": "1",
		"ShotDataOptions": {
			"ContainsBallData": false,
			"ContainsClubData": false,
			"LaunchMonitorIsReady": true,
			"LaunchMonitorBallDetected": false,
			"IsHeartBeat": true
		}
	}
	client.put_data((JSON.stringify(heartbeat_payload) + "\n").to_utf8_buffer())
	client.poll()
	var hb_resp := await _read_json_responses(client, 2)
	assert(hb_resp.size() >= 2, "Heartbeat must return Code 200 and Code 201, got %d" % hb_resp.size())
	assert(int(hb_resp[0].get("Code", 0)) == 200, "Heartbeat must return Code 200, got %s" % str(hb_resp[0]))
	assert(int(hb_resp[1].get("Code", 0)) == 201, "Heartbeat must return Code 201, got %s" % str(hb_resp[1]))
	assert(received_shots.is_empty(), "Heartbeat must not emit HitBall")
	print("  PASS: Heartbeat packet receives Code 200 + Code 201 without 501 error.")

	# 3. Verify stationary ball / practice swing (Speed = 0.0) gets Code 200 without HitBall
	var stationary_payload := {
		"DeviceID": "SkyTrak",
		"APIversion": "1",
		"BallData": {"Speed": 0.0, "VLA": 0.0, "HLA": 0.0},
		"ShotDataOptions": {"ContainsBallData": true, "ContainsClubData": false}
	}
	client.put_data((JSON.stringify(stationary_payload) + "\n").to_utf8_buffer())
	client.poll()
	var stat_resp := await _read_json_responses(client, 1)
	assert(stat_resp.size() >= 1 and int(stat_resp[0].get("Code", 0)) == 200, "Stationary ball must return Code 200")
	assert(received_shots.is_empty(), "Stationary ball must not emit HitBall")
	print("  PASS: Stationary ball (Speed 0.0) acknowledged with Code 200.")

	# 4. Verify concatenated JSON packets (heartbeat + valid shot in one write)
	var shot_payload := {
		"DeviceID": "SkyTrak",
		"Units": "Yards",
		"ShotNumber": 1,
		"APIversion": "1",
		"BallData": {
			"Speed": 135.5,
			"SpinAxis": -2.1,
			"TotalSpin": 2650.0,
			"HLA": 1.2,
			"VLA": 14.8
		},
		"ShotDataOptions": {
			"ContainsBallData": true,
			"ContainsClubData": false,
			"LaunchMonitorIsReady": true,
			"LaunchMonitorBallDetected": true,
			"IsHeartBeat": false
		}
	}
	var combined := JSON.stringify(heartbeat_payload) + "\n" + JSON.stringify(shot_payload) + "\n"
	client.put_data(combined.to_utf8_buffer())
	client.poll()
	var combo_resp := await _read_json_responses(client, 3)
	assert(combo_resp.size() >= 3, "Concatenated heartbeat + shot must return 3 responses (200, 201, 200), got %d" % combo_resp.size())
	assert(int(combo_resp[0].get("Code", 0)) == 200, "First combo response must be 200")
	assert(int(combo_resp[1].get("Code", 0)) == 201, "Second combo response must be 201")
	assert(int(combo_resp[2].get("Code", 0)) == 200, "Third combo response must be 200")
	assert(received_shots.size() == 1, "Concatenated shot must emit HitBall once, got %d" % received_shots.size())
	assert(is_equal_approx(float(received_shots[0].get("Speed", 0.0)), 135.5), "Shot Speed must be 135.5")
	print("  PASS: Concatenated heartbeat + shot packets framed and acknowledged cleanly.")

	client.disconnect_from_host()
	tcp.queue_free()
	print("=== All GSPro OpenConnect v1 Handshake Tests PASSED ===")
	quit(0)

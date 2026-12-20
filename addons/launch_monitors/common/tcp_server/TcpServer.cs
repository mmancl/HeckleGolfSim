using System;
using System.Text;
using Godot;
using Godot.Collections;
using TcpServerPeer = Godot.TcpServer;

namespace LaunchMonitors.Common.Tcp;

public partial class TcpServer : Node
{
	private const int MaxTcpBuffer = 65536;
	private const int DefaultPort = 49152;
	private const string DefaultAddress = "*";

	private readonly TcpServerPeer _tcpServer = new();
	private StreamPeerTcp? _tcpConnection;
	private bool _tcpConnected;
	private string _tcpString = string.Empty;
	private string _receiveBuffer = string.Empty;
	private Dictionary _shotData = new();
	private readonly Dictionary _resp200 = new() { { "Code", 200 }, { "Message", "GSProLM API Ready" } };
	private readonly Dictionary _resp50x = new() { { "Code", 501 }, { "Message", "Failure Occured" } };

	[Export]
	public string PlayerHanded { get; set; } = "RH";

	[Export]
	public string PlayerClub { get; set; } = "DR";

	[Signal]
	public delegate void HitBallEventHandler(Dictionary data);

	[Signal]
	public delegate void ServerStatusChangedEventHandler(bool isListening, string host, int port, string error);

	[Export]
	public int Port { get; set; } = DefaultPort;

	[Export]
	public string BindAddress { get; set; } = DefaultAddress;

	public bool IsListening => _tcpServer.IsListening();
	public string LastError { get; private set; } = string.Empty;

	public override void _Ready()
	{
		CallDeferred(MethodName.ListenDeferred);
	}

	private void ListenDeferred()
	{
		if (!GodotObject.IsInstanceValid(this) || !IsInsideTree())
		{
			return;
		}

		var parent = GetParent();
		if (parent != null)
		{
			if (Name == "TcpServer" && parent.HasNode("TCPServer"))
			{
				GD.Print("[TcpServer] Detected duplicate node. Skipping port binding.");
				return;
			}
		}

		LoadConfiguredEndpoint();
		ListenOnEndpoint(Port, BindAddress);
	}

	public override void _ExitTree()
	{
		Shutdown();
	}

	public override void _Process(double delta)
	{
		if (!_tcpConnected)
		{
			_tcpConnection = _tcpServer.TakeConnection();
			if (_tcpConnection != null)
			{
				GD.Print($"We have a tcp connection at {_tcpConnection.GetConnectedHost()}");
				_tcpConnected = true;
				_receiveBuffer = string.Empty;
				SendHandshakeGreeting();
			}

			return;
		}

		if (_tcpConnection == null)
		{
			_tcpConnected = false;
			return;
		}

		_tcpConnection.Poll();
		var status = _tcpConnection.GetStatus();
		if (status == StreamPeerTcp.Status.None)
		{
			_tcpConnected = false;
			_receiveBuffer = string.Empty;
			GD.Print("tcp disconnected");
			return;
		}

		if (status != StreamPeerTcp.Status.Connected)
		{
			return;
		}

		var bytesAvailable = (int)_tcpConnection.GetAvailableBytes();
		if (bytesAvailable <= 0)
		{
			return;
		}

		if (bytesAvailable > MaxTcpBuffer || _receiveBuffer.Length + bytesAvailable > MaxTcpBuffer)
		{
			GD.PushWarning($"TCP payload too large ({bytesAvailable} bytes), dropping");
			_ = _tcpConnection.GetUtf8String(bytesAvailable);
			_receiveBuffer = string.Empty;
			respond_error(413, "Payload too large");
			return;
		}

		_receiveBuffer += _tcpConnection.GetUtf8String(bytesAvailable);
		ProcessReceiveBuffer();
	}

	private void ProcessReceiveBuffer()
	{
		int index = 0;
		while (index < _receiveBuffer.Length)
		{
			// Skip whitespace and any stray characters before the next JSON object
			int start = _receiveBuffer.IndexOf('{', index);
			if (start < 0)
			{
				var trailing = _receiveBuffer.Substring(index).Trim();
				if (!string.IsNullOrEmpty(trailing))
				{
					respond_error(501, "Bad JSON data");
				}
				_receiveBuffer = string.Empty;
				return;
			}

			if (start > index)
			{
				var skipped = _receiveBuffer.Substring(index, start - index).Trim();
				if (!string.IsNullOrEmpty(skipped))
				{
					respond_error(501, "Bad JSON data");
				}
			}

			int depth = 0;
			bool inString = false;
			bool escaped = false;
			int end = -1;

			for (int i = start; i < _receiveBuffer.Length; i++)
			{
				char c = _receiveBuffer[i];
				if (escaped)
				{
					escaped = false;
					continue;
				}
				if (inString)
				{
					if (c == '\\')
					{
						escaped = true;
					}
					else if (c == '"')
					{
						inString = false;
					}
					continue;
				}

				if (c == '"')
				{
					inString = true;
				}
				else if (c == '{')
				{
					depth++;
				}
				else if (c == '}')
				{
					depth--;
					if (depth == 0)
					{
						end = i;
						break;
					}
				}
			}

			if (end < 0)
			{
				// Incomplete JSON object; wait for remaining bytes
				_receiveBuffer = _receiveBuffer.Substring(start);
				return;
			}

			string packet = _receiveBuffer.Substring(start, end - start + 1);
			index = end + 1;
			HandleJsonPacket(packet);
		}

		_receiveBuffer = string.Empty;
	}

	private void HandleJsonPacket(string packet)
	{
		_tcpString = packet;
		var json = new Json();
		if (json.Parse(_tcpString) != Error.Ok)
		{
			respond_error(501, "Bad JSON data");
			return;
		}

		var data = json.GetData();
		if (data.VariantType != Variant.Type.Dictionary)
		{
			respond_error(501, "Expected JSON object");
			return;
		}

		_shotData = data.AsGodotDictionary();
		GD.Print($"Launch monitor payload: {_tcpString}");

		if (_shotData.TryGetValue("ShotDataOptions", out var shotDataOptionsVar)
			&& shotDataOptionsVar.VariantType == Variant.Type.Dictionary)
		{
			var shotDataOptions = shotDataOptionsVar.AsGodotDictionary();
			bool containsBallData = shotDataOptions.TryGetValue("ContainsBallData", out var containsBallDataVar)
				&& containsBallDataVar.VariantType == Variant.Type.Bool
				&& (bool)containsBallDataVar;

			if (!containsBallData)
			{
				// OpenConnect v1 heartbeat, readiness status, or club-only message
				SendOkResponse("GSProLM API Ready");
				SendPlayerInfoResponse();
				return;
			}

			if (_shotData.TryGetValue("BallData", out var ballDataVar)
				&& ballDataVar.VariantType == Variant.Type.Dictionary)
			{
				var ballData = ballDataVar.AsGodotDictionary();
				var hitData = ballData.Duplicate();

				float ballSpeed = 0f;
				if (ballData.TryGetValue("Speed", out var bsVar))
				{
					ballSpeed = bsVar.AsSingle();
				}
				else if (ballData.TryGetValue("BallSpeed", out var bsVar2))
				{
					ballSpeed = bsVar2.AsSingle();
				}

				float clubSpeed = 0f;
				if (_shotData.TryGetValue("ClubData", out var clubDataVar)
					&& clubDataVar.VariantType == Variant.Type.Dictionary)
				{
					var clubData = clubDataVar.AsGodotDictionary();
					if (clubData.TryGetValue("Speed", out var csVar))
					{
						clubSpeed = csVar.AsSingle();
					}
					else if (clubData.TryGetValue("ClubSpeed", out var csVar2))
					{
						clubSpeed = csVar2.AsSingle();
					}

					foreach (var kvp in clubData)
					{
						var key = kvp.Key.AsString();
						// Do NOT allow ClubData's "Speed" to overwrite BallData's "Speed"
						if (key.Equals("Speed", StringComparison.OrdinalIgnoreCase))
						{
							continue;
						}
						hitData[kvp.Key] = kvp.Value;
					}

					if (clubData.TryGetValue("AngleOfAttack", out var aoa)) hitData["AttackAngle"] = aoa;
					if (clubData.TryGetValue("FaceToTarget", out var ft)) hitData["FaceAngle"] = ft;
					if (clubData.TryGetValue("Path", out var cp)) hitData["ClubPath"] = cp;
					if (clubData.TryGetValue("FaceToPath", out var ftp)) hitData["FaceToPath"] = ftp;
					if (clubData.TryGetValue("SmashFactor", out var sf)) hitData["SmashFactor"] = sf;
					if (clubData.TryGetValue("DynamicLoft", out var dl)) hitData["DynamicLoft"] = dl;
				}

				// Check if ball speed and club speed were inverted by an external connector/bridge.
				// In golf full swings (clubSpeed > 30 mph), ball speed is always significantly higher than club speed.
				if (ballSpeed > 0f && clubSpeed > 30f && ballSpeed < clubSpeed * 0.85f)
				{
					GD.PushWarning($"[TcpServer] Detected inverted BallSpeed ({ballSpeed:F1}) and ClubSpeed ({clubSpeed:F1}). Auto-swapping.");
					float temp = ballSpeed;
					ballSpeed = clubSpeed;
					clubSpeed = temp;
				}

				hitData["Speed"] = ballSpeed;
				hitData["BallSpeed"] = ballSpeed;
				if (clubSpeed > 0f)
				{
					hitData["ClubSpeed"] = clubSpeed;
				}

				// Preserve SmashFactor only if directly reported (> 0.05); remove dummy 0.0 so ShotFormatter handles computed stats setting
				if (hitData.TryGetValue("SmashFactor", out var sfCheck))
				{
					float smash = 0f;
					try { smash = sfCheck.AsSingle(); } catch { smash = 0f; }
					if (smash <= 0.05f)
					{
						hitData.Remove("SmashFactor");
					}
				}

				if (ballSpeed <= 0.1f)
				{
					GD.Print($"[TcpServer] Ignored practice swing or stationary ball ({ballSpeed:F1} mph).");
					SendOkResponse("GSProLM API Ready");
					return;
				}

				_shotAcked = true;
				SendOkResponse("Shot received successfully");
				EmitSignal(SignalName.HitBall, hitData);
				return;
			}
		}

		// Handle minimal handshake / heartbeat packets that omit ShotDataOptions
		if (_shotData.ContainsKey("IsHeartBeat") || _shotData.ContainsKey("APIversion") || _shotData.ContainsKey("DeviceID"))
		{
			SendOkResponse("GSProLM API Ready");
			SendPlayerInfoResponse();
			return;
		}

		respond_error(501, "Missing or invalid shot data");
	}

	private bool _shotAcked;

	private void SendHandshakeGreeting()
	{
		SendOkResponse("GSProLM API Ready");
		SendPlayerInfoResponse();
	}

	private void SendOkResponse(string message)
	{
		_resp200["Code"] = 200;
		_resp200["Message"] = message;
		SendJsonResponse(_resp200);
	}

	private void SendPlayerInfoResponse()
	{
		var player = new Dictionary
		{
			{ "Handed", string.IsNullOrWhiteSpace(PlayerHanded) ? "RH" : PlayerHanded },
			{ "Club", string.IsNullOrWhiteSpace(PlayerClub) ? "DR" : PlayerClub }
		};
		var resp201 = new Dictionary
		{
			{ "Code", 201 },
			{ "Message", "GSPro Player Information" },
			{ "Player", player }
		};
		SendJsonResponse(resp201);
	}

	private void SendJsonResponse(Dictionary payload)
	{
		if (_tcpConnection == null)
		{
			return;
		}

		_tcpConnection.Poll();
		var status = _tcpConnection.GetStatus();
		if (status == StreamPeerTcp.Status.None)
		{
			_tcpConnected = false;
			_receiveBuffer = string.Empty;
			return;
		}

		if (status != StreamPeerTcp.Status.Connected)
		{
			return;
		}

		string jsonLine = Json.Stringify(payload) + "\n";
		_tcpConnection.PutData(Encoding.UTF8.GetBytes(jsonLine));
	}

	public void respond_error(int code, string message)
	{
		_resp50x["Code"] = code;
		_resp50x["Message"] = message;
		SendJsonResponse(_resp50x);
	}

	public void _on_golf_ball_good_data()
	{
		if (_shotAcked)
		{
			_shotAcked = false;
			return;
		}
		SendOkResponse("GSProLM API Ready");
	}

	public void _on_player_bad_data()
	{
		respond_error(501, "Invalid ball data");
	}

	public void LoadConfiguredEndpoint()
	{
		try
		{
			var tree = GetTree();
			if (tree != null)
			{
				var root = tree.Root;
				if (root != null && root.HasNode("GlobalSettings"))
				{
					var globalSettings = root.GetNode("GlobalSettings");
					var rangeSettings = globalSettings?.Get("range_settings").AsGodotObject();
					if (rangeSettings != null)
					{
						var portObj = rangeSettings.Get("tcp_server_port").AsGodotObject();
						if (portObj != null)
						{
							var p = portObj.Get("value").AsInt32();
							if (p >= 1 && p <= 65535)
							{
								Port = p;
							}
						}

						var ipObj = rangeSettings.Get("tcp_server_ip").AsGodotObject();
						if (ipObj != null)
						{
							var ip = ipObj.Get("value").AsString();
							if (!string.IsNullOrWhiteSpace(ip))
							{
								BindAddress = ip.Trim();
							}
						}

						return;
					}
				}
			}
		}
		catch (Exception ex)
		{
			GD.PushWarning($"[TcpServer] Could not read settings from GlobalSettings: {ex.Message}");
		}

		// Fallback to reading directly from global_settings.cfg
		var config = new ConfigFile();
		if (config.Load("user://global_settings.cfg") == Error.Ok)
		{
			if (config.HasSectionKey("range_settings", "tcp_server_port"))
			{
				var p = config.GetValue("range_settings", "tcp_server_port", DefaultPort).AsInt32();
				if (p >= 1 && p <= 65535)
				{
					Port = p;
				}
			}
			if (config.HasSectionKey("range_settings", "tcp_server_ip"))
			{
				var ip = config.GetValue("range_settings", "tcp_server_ip", DefaultAddress).AsString();
				if (!string.IsNullOrWhiteSpace(ip))
				{
					BindAddress = ip.Trim();
				}
			}
		}
	}

	public void Restart(int port, string bindAddress)
	{
		Port = Math.Clamp(port, 1, 65535);
		BindAddress = string.IsNullOrWhiteSpace(bindAddress) ? DefaultAddress : bindAddress.Trim();
		ListenOnEndpoint(Port, BindAddress);
	}

	public void Restart()
	{
		LoadConfiguredEndpoint();
		ListenOnEndpoint(Port, BindAddress);
	}

	private void ListenOnEndpoint(int port, string bindAddress)
	{
		Port = Math.Clamp(port, 1, 65535);
		BindAddress = string.IsNullOrWhiteSpace(bindAddress) ? DefaultAddress : bindAddress.Trim();

		if (_tcpServer.IsListening())
		{
			_tcpServer.Stop();
		}

		if (_tcpConnection != null)
		{
			_tcpConnection.DisconnectFromHost();
			_tcpConnection = null;
			_tcpConnected = false;
		}

		_receiveBuffer = string.Empty;
		_shotAcked = false;

		LastError = string.Empty;
		var error = _tcpServer.Listen((ushort)Port, BindAddress);
		if (error != Error.Ok)
		{
			LastError = $"Failed to bind to {BindAddress}:{Port} ({error})";
			GD.PushError($"[TcpServer] TCP server failed to listen on {BindAddress}:{Port}. Error: {error}");

			// Fallback: If custom bind address failed and wasn't "*", try binding to "*" on the same port
			if (BindAddress != "*" && BindAddress != "0.0.0.0")
			{
				GD.PushWarning($"[TcpServer] Retrying port {Port} on wildcard address '*'...");
				error = _tcpServer.Listen((ushort)Port, "*");
				if (error == Error.Ok)
				{
					BindAddress = "*";
					LastError = string.Empty;
					GD.Print($"[TcpServer] Successfully bound fallback on *:{Port}");
				}
				else
				{
					LastError = $"Failed to bind to *:{Port} ({error})";
				}
			}
		}
		else
		{
			GD.Print($"[TcpServer] Listening for GSPro / external launch monitor connections on {BindAddress}:{Port}");
		}

		EmitSignal(SignalName.ServerStatusChanged, _tcpServer.IsListening(), BindAddress, Port, LastError);
	}

	public Dictionary GetServerInfo()
	{
		return new Dictionary
		{
			{ "is_listening", _tcpServer.IsListening() },
			{ "port", Port },
			{ "bind_address", BindAddress },
			{ "last_error", LastError }
		};
	}

	private void Shutdown()
	{
		if (_tcpConnection != null)
		{
			_tcpConnection.DisconnectFromHost();
			_tcpConnection = null;
		}

		_tcpConnected = false;
		_shotAcked = false;
		_shotData.Clear();
		_tcpString = string.Empty;
		_receiveBuffer = string.Empty;

		if (_tcpServer.IsListening())
		{
			_tcpServer.Stop();
		}
	}
}

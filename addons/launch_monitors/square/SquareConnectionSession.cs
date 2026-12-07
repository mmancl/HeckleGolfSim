using System;
using System.Text;
using System.Text.Json;
using System.Threading;
using System.Threading.Tasks;
using LaunchMonitors.Common.Bluetooth;

namespace LaunchMonitors.Square;

internal sealed class SquareConnectionSession : IAsyncDisposable
{
    private const string DeviceNotReadyMessage = "Square device was detected but is not ready yet. Wait a moment and try connecting again.";

    private readonly SemaphoreSlim _connectionLock = new(1, 1);
    private readonly SemaphoreSlim _writeLock = new(1, 1);
    private readonly SemaphoreSlim _shotLock = new(1, 1);
    private readonly IBluetoothGattClient _bluetoothClient;
    private readonly SquareConnectionOptions _options;
    private readonly Func<TimeSpan, CancellationToken, Task> _delayAsync;
    private readonly Action<string> _logInfo;
    private readonly Action<string> _logError;
    private Timer? _heartbeatTimer;
    private Timer? _watchdogTimer;
    private byte _sequence;
    private string? _lastPayload;
    private string _clubCode = SquareCommandBuilder.DriverClubCode;
    private int _handedness;
    private bool _isConnected;
    private bool _isDetectBallActive;
    private bool _isReady;
    private DateTime _lastSensorPacketTime = DateTime.MinValue;
    private DateTime _lastSensorLogTime = DateTime.MinValue;
    private bool _lastLoggedReady;
    private bool _lastLoggedDetected;
    private DateTime _lastRearmAttemptTime = DateTime.MinValue;
    private SquareShotMetrics? _pendingShotMetrics;
    private CancellationTokenSource? _pendingShotCts;
    private SquareClubMetrics? _recentClubMetrics;
    private DateTime _recentClubMetricsTime = DateTime.MinValue;

    public SquareConnectionSession(
        IBluetoothGattClient bluetoothClient,
        SquareConnectionOptions? options = null,
        Func<TimeSpan, CancellationToken, Task>? delayAsync = null,
        Action<string>? logInfo = null,
        Action<string>? logError = null)
    {
        _bluetoothClient = bluetoothClient;
        _options = options ?? SquareConnectionOptions.Default;
        _delayAsync = delayAsync ?? Task.Delay;
        _logInfo = logInfo ?? (_ => { });
        _logError = logError ?? (_ => { });

        _bluetoothClient.DeviceDiscovered += OnDeviceDiscovered;
        _bluetoothClient.CharacteristicValueChanged += OnCharacteristicValueChanged;
        _bluetoothClient.Disconnected += OnBluetoothDisconnected;
    }

    public event Action<BluetoothDevice>? DeviceDiscovered;

    public event Action<string>? StatusChanged;

    public event Action<string>? ErrorOccurred;

    public event Action<int>? BatteryChanged;

    public event Action<string>? FirmwareChanged;

    public event Action<bool>? ReadyChanged;

    public event Action<SquareSensorData>? SensorDataReceived;

    public event Action<SquareShotMetrics>? ShotReceived;

    public async Task StartScanAsync(CancellationToken cancellationToken = default)
    {
        _logInfo("StartScan requested.");
        await StopScanAsync(cancellationToken);
        EmitStatus("Scanning");
        await _bluetoothClient.StartScanAsync(new BluetoothScanOptions(_options.DeviceNamePrefix), cancellationToken);
    }

    public async Task StopScanAsync(CancellationToken cancellationToken = default)
    {
        _logInfo("StopScan requested.");
        await _bluetoothClient.StopScanAsync(cancellationToken);
    }

    public async Task ConnectToDeviceAsync(string deviceId, CancellationToken cancellationToken = default)
    {
        if (string.IsNullOrWhiteSpace(deviceId))
        {
            EmitError("No Square device was selected.");
            return;
        }

        using var timeoutCts = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken);
        timeoutCts.CancelAfter(TimeSpan.FromSeconds(20));
        var timeoutToken = timeoutCts.Token;

        await _connectionLock.WaitAsync(timeoutToken);
        try
        {
            await StopScanAsync(timeoutToken);
            await DisconnectCoreAsync(timeoutToken);
            EmitStatus("Connecting");

            await _bluetoothClient.ConnectAsync(deviceId, CreateBluetoothConnectionOptions(), timeoutToken);
            _isConnected = true;

            await ReadDeviceInfoAsync(timeoutToken);
            await SubscribeToNotificationsAsync(timeoutToken);
            EmitStatus("Connected");
            await WriteCommandAsync(SquareCommandBuilder.Heartbeat(NextSequence()), timeoutToken);
            await _delayAsync(_options.ConnectionClubDelay, timeoutToken);
            await WriteCommandAsync(SquareCommandBuilder.Club(NextSequence(), _clubCode, _handedness), timeoutToken);
            await _delayAsync(_options.ConnectionReadyDelay, timeoutToken);
            await SetReadyAsync(timeoutToken);
            StartHeartbeat();
            StartWatchdog();
            _logInfo("Connection sequence complete.");
        }
        catch (OperationCanceledException) when (!cancellationToken.IsCancellationRequested)
        {
            EmitError("Square connection timed out. Please verify device is powered on and in pairing mode.");
            EmitStatus("Disconnected");
            _logError("ConnectToDeviceAsync timed out.");
            await DisconnectCoreAsync(CancellationToken.None);
        }
        catch (Exception ex) when (IsTransientConnectFailure(ex))
        {
            EmitError(DeviceNotReadyMessage);
            EmitStatus("Disconnected");
            _logInfo($"ConnectToDeviceAsync deferred: {ex.Message}");
            await DisconnectCoreAsync(CancellationToken.None);
        }
        catch (Exception ex)
        {
            EmitError($"Square connection failed: {ex.Message}");
            EmitStatus("Disconnected");
            _logError($"ConnectToDeviceAsync failed: {ex}");
            await DisconnectCoreAsync(CancellationToken.None);
        }
        finally
        {
            _connectionLock.Release();
        }
    }

    public async Task DisconnectAsync(CancellationToken cancellationToken = default)
    {
        _logInfo("DisconnectAsync requested.");
        var lockAcquired = false;
        try
        {
            lockAcquired = await _connectionLock.WaitAsync(TimeSpan.FromSeconds(2), cancellationToken);
            await DisconnectCoreAsync(cancellationToken);
            EmitStatus("Disconnected");
            EmitReady(false);
        }
        finally
        {
            if (lockAcquired)
            {
                _connectionLock.Release();
            }
        }
    }

    public async Task SetClubAsync(string clubCode, CancellationToken cancellationToken = default)
    {
        if (string.IsNullOrWhiteSpace(clubCode))
        {
            clubCode = SquareCommandBuilder.DriverClubCode;
        }

        var forceUpdate = !_clubCode.Equals(clubCode, StringComparison.OrdinalIgnoreCase);
        _clubCode = clubCode;
        var shouldWriteClub = forceUpdate || IsPutterClub(_clubCode);
        _logInfo($"SetClub requested. clubCode={_clubCode}, forceUpdate={forceUpdate}, shouldWriteClub={shouldWriteClub}");

        if (_isConnected)
        {
            if (shouldWriteClub)
            {
                await WriteCommandAsync(SquareCommandBuilder.Club(NextSequence(), _clubCode, _handedness), cancellationToken);
                await _delayAsync(_options.ConnectionReadyDelay, cancellationToken);
            }
            await SetReadyAsync(cancellationToken);
        }
    }

    public void SetHandedness(int handedness)
    {
        _ = RunAsync(() => SetHandednessAsync(handedness));
    }

    public async Task SetHandednessAsync(int handedness, CancellationToken cancellationToken = default)
    {
        var targetHandedness = handedness == 1 ? 1 : 0;
        var changed = _handedness != targetHandedness;
        _handedness = targetHandedness;
        _logInfo($"SetHandedness requested. handedness={_handedness}, changed={changed}");

        if (_isConnected && changed)
        {
            await WriteCommandAsync(SquareCommandBuilder.Club(NextSequence(), _clubCode, _handedness), cancellationToken);
            await _delayAsync(_options.ConnectionReadyDelay, cancellationToken);
            await SetReadyAsync(cancellationToken);
        }
    }

    public async Task SetReadyAsync(CancellationToken cancellationToken = default)
    {
        if (!_isConnected)
        {
            return;
        }
        _logInfo("Sending DetectBall ready command.");
        await WriteCommandAsync(SquareCommandBuilder.DetectBall(NextSequence(), mode: 1, spinMode: 1), cancellationToken);
        _isDetectBallActive = true;
        _lastSensorPacketTime = DateTime.UtcNow;
        EmitStatus("Ready");
    }

    public async Task ArmAsync(CancellationToken cancellationToken = default)
    {
        await SetReadyAsync(cancellationToken);
    }

    public async ValueTask DisposeAsync()
    {
        _bluetoothClient.DeviceDiscovered -= OnDeviceDiscovered;
        _bluetoothClient.CharacteristicValueChanged -= OnCharacteristicValueChanged;
        _bluetoothClient.Disconnected -= OnBluetoothDisconnected;
        _watchdogTimer?.Dispose();
        _watchdogTimer = null;
        await DisconnectAsync();
        await _bluetoothClient.DisposeAsync();
        _connectionLock.Dispose();
        _writeLock.Dispose();
        _shotLock.Dispose();
    }

    private async Task ReadDeviceInfoAsync(CancellationToken cancellationToken)
    {
        var battery = await _bluetoothClient.ReadCharacteristicAsync(_options.BatteryCharacteristicUuid, cancellationToken);
        if (battery.Length > 0)
        {
            _logInfo($"Battery read from 0x2A19: {battery[0]}% (hex={Convert.ToHexString(battery)})");
            // Standard battery 0x2A19 is unimplemented on Square Omni and returns 0% (or stub value).
            // A powered-on launch monitor communicating over BLE will not have a 0% battery.
            // Ignore 0% reads so we do not trigger false low-battery alerts on Omni devices
            // (Omni reports its true battery via 0x91 notifications).
            if (battery[0] > 0 && battery[0] <= 100)
            {
                EmitBattery(battery[0]);
            }
            else
            {
                _logInfo($"Ignoring 0x2A19 battery reading of {battery[0]}% (unimplemented on Square Omni; awaiting 0x91 notification).");
            }
        }

        var firmware = await _bluetoothClient.ReadCharacteristicAsync(_options.FirmwareCharacteristicUuid, cancellationToken);
        if (firmware.Length > 0)
        {
            var fwStr = ParseFirmware(firmware);
            _logInfo($"Firmware read: '{fwStr}' (hex={Convert.ToHexString(firmware)})");
            EmitFirmware(fwStr);
        }
    }

    private BluetoothConnectionOptions CreateBluetoothConnectionOptions()
    {
        return new BluetoothConnectionOptions(
            RequiredCharacteristicUuids:
            [
                _options.CommandCharacteristicUuid,
                _options.EventCharacteristicUuid
            ],
            OptionalCharacteristicUuids:
            [
                _options.BatteryCharacteristicUuid,
                _options.FirmwareCharacteristicUuid
            ],
            ServiceDiscoveryMaxAttempts: _options.ServiceDiscoveryMaxAttempts,
            ServiceDiscoveryRetryDelay: _options.ServiceDiscoveryRetryDelay);
    }

    private async Task SubscribeToNotificationsAsync(CancellationToken cancellationToken)
    {
        await _bluetoothClient.SubscribeToCharacteristicAsync(_options.EventCharacteristicUuid, cancellationToken);

        try
        {
            await _bluetoothClient.SubscribeToCharacteristicAsync(_options.BatteryCharacteristicUuid, cancellationToken);
        }
        catch (InvalidOperationException)
        {
        }
    }

    private async Task WriteCommandAsync(
        byte[] command,
        CancellationToken cancellationToken,
        BluetoothWriteMode writeMode = BluetoothWriteMode.WithoutResponse)
    {
        if (!_isConnected)
        {
            throw new InvalidOperationException("Square command channel is not available.");
        }

        await _writeLock.WaitAsync(cancellationToken);
        try
        {
            await _bluetoothClient.WriteCharacteristicAsync(
                _options.CommandCharacteristicUuid,
                command,
                writeMode,
                cancellationToken);
            _logInfo($"Wrote command ({command.Length} bytes, mode={writeMode}, hex={Convert.ToHexString(command)}).");
        }
        finally
        {
            _writeLock.Release();
        }
    }

    private async Task DisconnectCoreAsync(CancellationToken cancellationToken)
    {
        _heartbeatTimer?.Dispose();
        _heartbeatTimer = null;
        _watchdogTimer?.Dispose();
        _watchdogTimer = null;
        _lastPayload = null;
        _isConnected = false;
        _isDetectBallActive = false;
        _isReady = false;
        _pendingShotCts?.Cancel();
        _pendingShotCts?.Dispose();
        _pendingShotCts = null;
        _pendingShotMetrics = null;
        _recentClubMetrics = null;
        _lastSensorPacketTime = DateTime.MinValue;
        _lastRearmAttemptTime = DateTime.MinValue;
        await _bluetoothClient.DisconnectAsync(cancellationToken);
    }

    private void StartHeartbeat()
    {
        if (_options.HeartbeatInterval <= TimeSpan.Zero || _options.HeartbeatInterval == Timeout.InfiniteTimeSpan)
        {
            return;
        }

        _heartbeatTimer = new Timer(OnHeartbeatTimer, null, _options.HeartbeatInterval, _options.HeartbeatInterval);
    }

    private void StartWatchdog()
    {
        _watchdogTimer?.Dispose();
        if (_options.WatchdogInterval <= TimeSpan.Zero || _options.WatchdogInterval == Timeout.InfiniteTimeSpan)
        {
            return;
        }

        _watchdogTimer = new Timer(OnWatchdogTimer, null, _options.WatchdogInterval, _options.WatchdogInterval);
    }

    private void OnWatchdogTimer(object? state)
    {
        if (!_isConnected)
        {
            return;
        }

        var now = DateTime.UtcNow;

        // 1. Check for stale sensor packets while marked ready:
        // If the hardware timed out/went idle while unattended, the optical stream halts.
        // Drop the ready state so the UI and game never freeze in "Ball Ready".
        if (_isReady && _lastSensorPacketTime != DateTime.MinValue && (now - _lastSensorPacketTime) > _options.SensorPacketTimeout)
        {
            _logInfo($"Sensor stream timed out ({(now - _lastSensorPacketTime).TotalSeconds:F1}s since last packet). Resetting ready state.");
            EmitReady(false);
            SensorDataReceived?.Invoke(new SquareSensorData(false, false, 0, 0, 0));
        }

        // 2. Auto-rearm if in active detect mode and sensor has gone idle/silent:
        // When golfer is addressing ball or talking, hardware powers down camera after timeout.
        // Send DetectBall to seamlessly wake the camera back up so the user does not need to disconnect/reconnect.
        if (_isDetectBallActive && !_isReady && _lastSensorPacketTime != DateTime.MinValue && (now - _lastSensorPacketTime) > TimeSpan.FromSeconds(6))
        {
            if ((now - _lastRearmAttemptTime) > TimeSpan.FromSeconds(8))
            {
                _lastRearmAttemptTime = now;
                _logInfo("Auto-rearming launch monitor detect mode after sensor silence...");
                _ = RunAsync(async () =>
                {
                    await SetReadyAsync();
                });
            }
        }
    }

    private void OnHeartbeatTimer(object? state)
    {
        _ = RunAsync(async () =>
        {
            if (!_isConnected)
            {
                return;
            }

            try
            {
                await WriteCommandAsync(
                    SquareCommandBuilder.Heartbeat(NextSequence()),
                    CancellationToken.None,
                    BluetoothWriteMode.WithoutResponse);
            }
            catch (Exception ex)
            {
                _logError($"Heartbeat write failed: {ex.Message}");
            }
        });
    }

    private void OnBluetoothDisconnected()
    {
        if (!_isConnected)
        {
            return;
        }

        _logInfo("Bluetooth client reported disconnection.");
        _ = RunAsync(async () =>
        {
            await DisconnectAsync();
        });
    }

    private void OnDeviceDiscovered(BluetoothDevice device)
    {
        DeviceDiscovered?.Invoke(device);
    }

    private void OnCharacteristicValueChanged(BluetoothCharacteristicValue value)
    {
        if (value.CharacteristicUuid == _options.EventCharacteristicUuid)
        {
            _ = RunAsync(() => HandleNotificationAsync(value.Value));
            return;
        }

        if (value.CharacteristicUuid == _options.BatteryCharacteristicUuid && value.Value.Length > 0)
        {
            _logInfo($"Battery notification received: {value.Value[0]}% (hex={Convert.ToHexString(value.Value)})");
            EmitBattery(value.Value[0]);
        }
    }

    private async Task HandleNotificationAsync(byte[] data)
    {
        if (SquareProtocol.IsClockPacket(data))
        {
            return;
        }

        if (SquareProtocol.TryParseSensor(data, out var sensor))
        {
            _lastSensorPacketTime = DateTime.UtcNow;
            var ready = sensor.BallReady && sensor.BallDetected;
            EmitReady(ready);
            SensorDataReceived?.Invoke(sensor);
            var now = DateTime.UtcNow;
            if (ready != _lastLoggedReady || sensor.BallDetected != _lastLoggedDetected || now - _lastSensorLogTime >= TimeSpan.FromSeconds(3))
            {
                _lastSensorLogTime = now;
                _lastLoggedReady = ready;
                _lastLoggedDetected = sensor.BallDetected;
                _logInfo($"Sensor packet parsed. ready={ready}, detected={sensor.BallDetected}, pos=({sensor.PositionX}, {sensor.PositionY}, {sensor.PositionZ})");
            }
            return;
        }

        if (SquareProtocol.TryParseBattery(data, out var batteryLevel, out var chargingState))
        {
            _logInfo($"Square battery notification (0x91) received: {batteryLevel}% (chargingState={chargingState}, hex={Convert.ToHexString(data)})");
            EmitBattery(batteryLevel);
            return;
        }

        // Debug: log full packet hex for non-sensor events (status, club data, shot data, etc.)
        _logInfo($"Notification received: {data.Length} bytes, hex={Convert.ToHexString(data)}");

        if (SquareProtocol.TryParseClubData(data, out var clubMetrics))
        {
            _logInfo($"Square club data packet received: face={clubMetrics.FaceAngle}, path={clubMetrics.ClubPath}, aoa={clubMetrics.AttackAngle}, loft={clubMetrics.DynamicLoft}");
            SquareShotMetrics? mergedShot = null;
            await _shotLock.WaitAsync();
            try
            {
                if (_pendingShotMetrics.HasValue)
                {
                    mergedShot = _pendingShotMetrics.Value with
                    {
                        FaceAngle = clubMetrics.FaceAngle,
                        ClubPath = clubMetrics.ClubPath,
                        AttackAngle = clubMetrics.AttackAngle,
                        DynamicLoft = clubMetrics.DynamicLoft,
                        HasClubData = true,
                        HasFaceAngle = clubMetrics.HasFaceAngle,
                        HasClubPath = clubMetrics.HasClubPath,
                        HasAttackAngle = clubMetrics.HasAttackAngle,
                        HasDynamicLoft = clubMetrics.HasDynamicLoft
                    };
                    _pendingShotMetrics = null;
                    _pendingShotCts?.Cancel();
                    _pendingShotCts?.Dispose();
                    _pendingShotCts = null;
                }
                else
                {
                    _recentClubMetrics = clubMetrics;
                    _recentClubMetricsTime = DateTime.UtcNow;
                }
            }
            finally
            {
                _shotLock.Release();
            }

            if (mergedShot.HasValue)
            {
                _logInfo($"Merged club data into pending shot: face={mergedShot.Value.FaceAngle}, path={mergedShot.Value.ClubPath}, aoa={mergedShot.Value.AttackAngle}, loft={mergedShot.Value.DynamicLoft}");
                await DispatchShotAsync(mergedShot.Value);
            }
            return;
        }

        if (SquareProtocol.TryParseStatus(data, out var statusCode))
        {
            _logInfo($"Square status packet received: 0x{statusCode:X2}");
            if (statusCode == SquareProtocol.StatusIdle || statusCode == SquareProtocol.StatusNone)
            {
                _logInfo("Square reported Idle/Standby status. Resetting ready state.");
                EmitReady(false);
                SensorDataReceived?.Invoke(new SquareSensorData(false, false, 0, 0, 0));

                if (_isDetectBallActive && _isConnected && _pendingShotMetrics == null)
                {
                    _logInfo("Auto-rearming launch monitor detect mode after hardware reported idle.");
                    _ = RunAsync(async () =>
                    {
                        await _delayAsync(TimeSpan.FromSeconds(1), CancellationToken.None);
                        if (_pendingShotMetrics == null)
                        {
                            await ArmAsync();
                        }
                    });
                }
            }
            else if (statusCode == SquareProtocol.StatusReady)
            {
                EmitStatus("Ready");
                EmitReady(true);
            }
            else if (statusCode == SquareProtocol.StatusDetect)
            {
                EmitStatus("Detecting");
                EmitReady(false);
            }
            else if (statusCode == SquareProtocol.StatusShot)
            {
                EmitReady(false);
            }
            else if (statusCode == SquareProtocol.StatusDone)
            {
                _logInfo("Square reported Done status.");
                EmitReady(false);
            }
            return;
        }


        if (!SquareProtocol.TryParseShot(data, out var metrics))
        {
            return;
        }

        var payload = Convert.ToHexString(data);
        if (payload == _lastPayload)
        {
            return;
        }

        _lastPayload = payload;

        SquareShotMetrics? immediateShot = null;
        await _shotLock.WaitAsync();
        try
        {
            var now = DateTime.UtcNow;
            if (metrics.HasClubData)
            {
                immediateShot = metrics;
            }
            else if (_recentClubMetrics.HasValue && (now - _recentClubMetricsTime) < TimeSpan.FromMilliseconds(600))
            {
                var club = _recentClubMetrics.Value;
                _recentClubMetrics = null;
                immediateShot = metrics with
                {
                    FaceAngle = club.FaceAngle,
                    ClubPath = club.ClubPath,
                    AttackAngle = club.AttackAngle,
                    DynamicLoft = club.DynamicLoft,
                    HasClubData = true,
                    HasFaceAngle = club.HasFaceAngle,
                    HasClubPath = club.HasClubPath,
                    HasAttackAngle = club.HasAttackAngle,
                    HasDynamicLoft = club.HasDynamicLoft
                };
            }
            else
            {
                _pendingShotCts?.Cancel();
                _pendingShotCts?.Dispose();
                _pendingShotCts = new CancellationTokenSource();
                _pendingShotMetrics = metrics;

                var cts = _pendingShotCts;
                _ = RunAsync(async () =>
                {
                    try
                    {
                        await _delayAsync(TimeSpan.FromMilliseconds(300), cts.Token);
                        SquareShotMetrics? toEmit = null;
                        await _shotLock.WaitAsync();
                        try
                        {
                            if (_pendingShotMetrics.HasValue)
                            {
                                toEmit = _pendingShotMetrics.Value;
                                _pendingShotMetrics = null;
                                _recentClubMetrics = null;
                            }
                        }
                        finally
                        {
                            _shotLock.Release();
                        }

                        if (toEmit.HasValue)
                        {
                            _logInfo("Club data window (300ms) elapsed without club packet. Emitting ball-only shot.");
                            await DispatchShotAsync(toEmit.Value);
                        }
                    }
                    catch (OperationCanceledException)
                    {
                        // Club data packet arrived in time and handled dispatch!
                    }
                });
            }
        }
        finally
        {
            _shotLock.Release();
        }

        if (immediateShot.HasValue)
        {
            _logInfo($"Immediately dispatching shot (hasClubData={immediateShot.Value.HasClubData}): face={immediateShot.Value.FaceAngle}, path={immediateShot.Value.ClubPath}, aoa={immediateShot.Value.AttackAngle}, loft={immediateShot.Value.DynamicLoft}");
            await DispatchShotAsync(immediateShot.Value);
        }
    }

    private async Task DispatchShotAsync(SquareShotMetrics metrics)
    {
        _isDetectBallActive = false;
        EmitReady(false);
        ShotReceived?.Invoke(metrics);
        _logInfo($"Shot emitted. speed={metrics.BallSpeedMps:F2} m/s ({metrics.BallSpeedMps * 2.23694f:F1} mph), vla={metrics.VerticalAngle:F1}°, hla={metrics.HorizontalAngle:F1}°, spin={metrics.TotalSpinRpm} rpm, spinAxis={metrics.SpinAxis:F1}°, backSpin={metrics.BackSpinRpm}, sideSpin={metrics.SideSpinRpm}, type={metrics.ShotType}, hasClubData={metrics.HasClubData}, faceAngle={metrics.FaceAngle}, clubPath={metrics.ClubPath}");
        await _delayAsync(_options.ConnectionReadyDelay, CancellationToken.None);
        if (_isConnected)
        {
            if (IsPutterClub(_clubCode))
            {
                await WriteCommandAsync(SquareCommandBuilder.Club(NextSequence(), _clubCode, _handedness), CancellationToken.None);
                await _delayAsync(TimeSpan.FromMilliseconds(500), CancellationToken.None);
            }
            await SetReadyAsync();
        }
    }

    private static bool IsPutterClub(string clubCode)
    {
        return string.Equals(clubCode, SquareCommandBuilder.PutterClubCode, StringComparison.OrdinalIgnoreCase);
    }

    private byte NextSequence()
    {
        var sequence = _sequence;
        unchecked
        {
            _sequence++;
        }

        return sequence;
    }

    private async Task RunAsync(Func<Task> action)
    {
        try
        {
            await action();
        }
        catch (Exception ex)
        {
            EmitError(ex.Message);
            _logError($"RunAsync failed: {ex}");
        }
    }

    private void EmitStatus(string status)
    {
        StatusChanged?.Invoke(status);
    }

    private void EmitError(string message)
    {
        ErrorOccurred?.Invoke(message);
    }

    private void EmitBattery(int level)
    {
        BatteryChanged?.Invoke(level);
    }

    private void EmitFirmware(string firmware)
    {
        FirmwareChanged?.Invoke(firmware);
    }

    private void EmitReady(bool ready)
    {
        if (_isReady == ready)
        {
            return;
        }

        _isReady = ready;
        ReadyChanged?.Invoke(ready);
    }

    private static string ParseFirmware(byte[] bytes)
    {
        var text = Encoding.UTF8.GetString(bytes);
        try
        {
            using var doc = JsonDocument.Parse(text);
            if (doc.RootElement.TryGetProperty("lm", out var launchMonitorVersion))
            {
                return launchMonitorVersion.GetString() ?? text;
            }
        }
        catch (JsonException)
        {
            return text;
        }

        return text;
    }

    private static bool IsTransientConnectFailure(Exception ex)
    {
        if (ex is TimeoutException)
        {
            return true;
        }

        return ex is InvalidOperationException invalidOperationException
            && (invalidOperationException.Message.Contains(
                "Could not open the selected Bluetooth device.",
                StringComparison.OrdinalIgnoreCase)
                || invalidOperationException.Message.Contains(
                "was not found",
                StringComparison.OrdinalIgnoreCase));
    }
}

using Godot;
using System;
using System.Collections.Generic;
using System.IO.Ports;
using System.Text;

// Direct serial output for T-code devices (SR6, OSR2, etc.).
// Bypasses Buttplug/Intiface — talks T-code v0.3 over a COM port.
// Format: L0XXXXIDDDD\n  — linear axis 0, position 0-9999, interpolate over DDDD ms.
public partial class SerialDeviceService : Node
{
    [Signal] public delegate void ConnectedEventHandler();
    [Signal] public delegate void DisconnectedEventHandler();
    [Signal] public delegate void ErrorOccurredEventHandler(string message);

    public const int DefaultBaudRate = 115200;

    private SerialPort _port;
    // Reused by SendMoves, which runs every physics tick during play.
    private readonly StringBuilder _line = new StringBuilder();

    // An unplugged USB-serial device often leaves its port "open" on Windows, and writes to it go on
    // succeeding, so a failed write cannot be relied on to notice it. The port itself disappears from the
    // system's list, though: that list is looked at this often while a port is open. It is a question to
    // Windows, not to the device: nothing is sent.
    private const double PortCheckEverySecs = 1.0;
    // Missing from the list this many checks in a row before the device counts as unplugged, so a list
    // that is being rebuilt for a moment does not close a working port.
    private const int MissesBeforeUnplugged = 2;
    private double _secsSincePortCheck = 0.0;
    private int _portMisses = 0;

    public bool SerialConnected => _port?.IsOpen ?? false;
    public string ConnectedPortName => _port?.PortName ?? "";

    public override void _Ready()
    {
        var settings = GetNode("/root/SettingsService");
        if (!settings.Call("get_serial_auto_connect").AsBool())
            return;

        string portName = settings.Call("get_serial_port").AsString();
        int baud = settings.Call("get_serial_baud").AsInt32();
        if (!string.IsNullOrEmpty(portName))
            Connect(portName, baud);
    }

    public override void _Process(double delta)
    {
        if (_port == null)
            return;
        _secsSincePortCheck += delta;
        if (_secsSincePortCheck < PortCheckEverySecs)
            return;
        _secsSincePortCheck = 0.0;
        if (_port.IsOpen && PortIsListed(_port.PortName))
        {
            _portMisses = 0;
            return;
        }
        _portMisses++;
        if (_portMisses < MissesBeforeUnplugged)
            return;
        GD.PrintErr($"SerialDeviceService: {_port.PortName} is gone (unplugged or switched off)");
        Disconnect();
    }

    // Whether the system lists `portName` among its serial ports. True when the list can't be read: not
    // being able to tell is no reason to close a port that may be working.
    private static bool PortIsListed(string portName)
    {
        try
        {
            foreach (var listed in SerialPort.GetPortNames())
                if (string.Equals(listed, portName, StringComparison.OrdinalIgnoreCase))
                    return true;
            return false;
        }
        catch (Exception)
        {
            return true;
        }
    }

    public Godot.Collections.Array<string> GetAvailablePorts()
    {
        var result = new Godot.Collections.Array<string>();
        foreach (var port in SerialPort.GetPortNames())
            result.Add(port);
        return result;
    }

    public bool Connect(string portName, int baudRate = DefaultBaudRate)
    {
        Disconnect();
        try
        {
            _port = new SerialPort(portName, baudRate)
            {
                NewLine = "\n",
                WriteTimeout = 100,
                ReadTimeout = 100,
                DtrEnable = true,
                RtsEnable = true,
            };

            _port.Open();
            _portMisses = 0;
            _secsSincePortCheck = 0.0;

            Callable.From(() => EmitSignal(SignalName.Connected)).CallDeferred();

            return true;
        }
        catch (Exception e)
        {
            _port = null;
            Callable.From(() => EmitSignal(SignalName.ErrorOccurred, e.Message)).CallDeferred();
            return false;
        }
    }

    public void Disconnect()
    {
        if (_port == null)
            return;

        try
        {
            if (_port.IsOpen)
                _port.Close();
        }
        catch (Exception e)
        {
            GD.PrintErr($"SerialDeviceService: error closing port: {e.Message}");
        }

        _port = null;
        Callable.From(() => EmitSignal(SignalName.Disconnected)).CallDeferred();
    }

    // position: 0.0-1.0, durationMs: how long the device should take to reach the target.
    // TCode expects 0-9999 pos.
    public void SendLinear(uint durationMs, double position)
    {
        if (!SerialConnected)
            return;

        TryWrite($"L0{PositionTicks(position):D4}I{durationMs}\n");
    }

    // Send a command to any named T-code axis (e.g. "L1", "L2", "R0", "R1", "R2").
    // Uses the same interpolated-linear format as SendLinear.
    // position: 0.0–1.0, durationMs: travel time in ms.
    // TCode expects 0-9999 pos.
    public void SendAxis(string tcodeAxis, uint durationMs, double position)
    {
        if (!SerialConnected)
            return;

        TryWrite($"{tcodeAxis}{PositionTicks(position):D4}I{durationMs}\n");
    }

    // Several axes moved together, as one T-code line. The firmware starts every command on a line when
    // the newline arrives, so the axes move in step — and it is one write per tick instead of one per
    // axis, which matters when up to six axes stream at the physics rate. `axes` and `positions` are
    // index-aligned; positions are 0.0–1.0. Nothing is written for an empty batch.
    public void SendMoves(IReadOnlyList<string> axes, IReadOnlyList<double> positions, uint durationMs)
    {
        if (!SerialConnected || axes.Count == 0)
            return;

        TryWrite(BuildMoveLine(_line, axes, positions, durationMs));
    }

    /// The line SendMoves would write, without writing it. Public only so the gdUnit suite can check the
    /// wire format — the same seam FunscriptPlayer.AutoTwistStep uses.
    public string MoveLine(string[] axes, double[] positions, uint durationMs) =>
        BuildMoveLine(new StringBuilder(), axes, positions, durationMs);

    private static string BuildMoveLine(StringBuilder line, IReadOnlyList<string> axes,
        IReadOnlyList<double> positions, uint durationMs)
    {
        line.Clear();
        for (int i = 0; i < axes.Count; i++)
        {
            if (i > 0)
                line.Append(' ');
            line.Append(axes[i]).Append(PositionTicks(positions[i]).ToString("D4")).Append('I').Append(durationMs);
        }
        return line.Append('\n').ToString();
    }

    // T-code position resolution: 0.0–1.0 → 0000–9999.
    private static int PositionTicks(double position) =>
        Math.Clamp((int)Math.Round(position * 9999.0), 0, 9999);

    // Vibration channel V0 (T-code v0.3). intensity: 0.0-1.0.
    public void SendVibrate(double intensity)
    {
        if (!SerialConnected)
            return;

        int intensityTicks = Math.Clamp((int)Math.Round(intensity * 9999.0), 0, 9999);
        TryWrite($"V0{intensityTicks:D4}\n");
    }

    // Immediately stop all axes.
    public void StopAll()
    {
        if (!SerialConnected)
            return;

        TryWrite("DSTOP\n");
    }

    // On app quit (window close or tree teardown), send DSTOP and close the port
    // so the device never holds its last commanded position after the app exits.
    // Synchronous and signal-free — safe to run during shutdown.
    public override void _Notification(int what)
    {
        if (what != NotificationWMCloseRequest && what != NotificationExitTree)
            return;
        if (_port == null)
            return;
        try
        {
            if (_port.IsOpen)
            {
                _port.Write("DSTOP\n");
                _port.Close();
            }
        }
        catch (Exception e)
        {
            GD.PrintErr($"SerialDeviceService: shutdown stop failed: {e.Message}");
        }
        _port = null;
    }

    private void TryWrite(string cmd)
    {
        try
        {
            _port.Write(cmd);
        }
        catch (Exception e)
        {
            GD.PrintErr($"SerialDeviceService: write failed: {e.Message}");
            Disconnect();
        }
    }
}

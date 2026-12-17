using static MicWink.AppLanguage;
using System.ComponentModel;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Windows.Interop;
using Microsoft.Win32;
using NAudio.CoreAudioApi;
using NAudio.Wave;

namespace MicWink;

internal sealed class GlobalHotkey : IDisposable
{
    private readonly HwndSource source;
    private readonly Action onPressed;
    private Hotkey? active;
    private int id;

    public GlobalHotkey(HwndSource source, Action onPressed)
    {
        this.source = source;
        this.onPressed = onPressed;
        source.AddHook(OnMessage);
    }

    public void Apply(Hotkey setting)
    {
        if (setting == active) return;
        if (!setting.Enabled)
        {
            Unregister();
            return;
        }
        var newId = id == 0x5341 ? 0x5342 : 0x5341;
        if (!RegisterHotKey(source.Handle, newId, setting.Modifiers | 0x4000, setting.Key))
            throw new InvalidOperationException(Tr($"无法启用 {setting.Label}。请检查是否已被系统或其他应用占用。", $"Couldn’t enable {setting.Label}. Check whether another app or the system uses this shortcut."));
        Unregister();
        id = newId;
        active = setting;
    }

    private IntPtr OnMessage(IntPtr handle, int message, IntPtr wParam, IntPtr lParam, ref bool handled)
    {
        if (message == 0x0312 && id != 0 && wParam.ToInt32() == id)
        {
            handled = true;
            source.Dispatcher.BeginInvoke(onPressed);
        }
        return IntPtr.Zero;
    }

    private void Unregister()
    {
        if (id != 0) UnregisterHotKey(source.Handle, id);
        id = 0;
        active = null;
    }

    public void Dispose()
    {
        Unregister();
        source.RemoveHook(OnMessage);
    }

    [DllImport("user32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool RegisterHotKey(IntPtr window, int id, uint modifiers, uint key);

    [DllImport("user32.dll", SetLastError = true)]
    [return: MarshalAs(UnmanagedType.Bool)]
    private static extern bool UnregisterHotKey(IntPtr window, int id);
}

internal static class WindowsPlatform
{
    public static void SetLoginStartup(bool enabled)
    {
        const string location = @"Software\Microsoft\Windows\CurrentVersion\Run";
        using var key = Registry.CurrentUser.CreateSubKey(location);
        if (enabled) key.SetValue("MicWink", $"\"{Environment.ProcessPath}\" --background");
        else key.DeleteValue("MicWink", false);
    }

    public static void Open(string path) => Process.Start(new ProcessStartInfo(path) { UseShellExecute = true });

    public static string ProtectKey(ModelSettings model, string token)
    {
        if (token.Length == 0) return "";
        return Convert.ToBase64String(ProtectedData.Protect(Encoding.UTF8.GetBytes(token),
            Encoding.UTF8.GetBytes(MinutesService.Endpoint(model.Endpoint).AbsoluteUri), DataProtectionScope.CurrentUser));
    }

    public static string Key(Preferences preferences)
    {
        if (preferences.Model.Mode != "api" || string.IsNullOrWhiteSpace(preferences.ProtectedApiKey)) return "";
        try
        {
            var data = Convert.FromBase64String(preferences.ProtectedApiKey);
            return Encoding.UTF8.GetString(ProtectedData.Unprotect(data,
                Encoding.UTF8.GetBytes(MinutesService.Endpoint(preferences.Model.Endpoint).AbsoluteUri),
                DataProtectionScope.CurrentUser));
        }
        catch (CryptographicException) { throw new InvalidOperationException(Tr("无法读取 API 密钥，请在模型配置中重新填写。", "Couldn’t read the API key. Enter it again under Models.")); }
    }
}

internal sealed class Microphone
{
    private readonly WasapiCapture device;
    private readonly WaveFileWriter file;
    private readonly TaskCompletionSource<End> completion = new(TaskCreationOptions.RunContinuationsAsynchronously);
    private DateTime nextFlush = DateTime.UtcNow.AddSeconds(2);
    private long bytes;
    private Exception? writeError;
    private volatile float peak;
    private bool stopping;
    public record End(double Seconds, Exception? Error);
    public Task<End> Completion => completion.Task;
    public float Peak => peak;

    public Microphone(string path)
    {
        device = new WasapiCapture();
        try
        {
            file = new WaveFileWriter(path, device.WaveFormat);
            device.DataAvailable += Write;
            device.RecordingStopped += Ended;
            try { device.StartRecording(); }
            catch { file.Dispose(); throw; }
        }
        catch
        {
            device.Dispose();
            throw;
        }
    }

    public void Stop()
    {
        if (stopping || Completion.IsCompleted) return;
        stopping = true;
        device.StopRecording();
    }

    private void Write(object? sender, WaveInEventArgs args)
    {
        if (writeError is not null) return;
        try
        {
            file.Write(args.Buffer, 0, args.BytesRecorded);
            bytes += args.BytesRecorded;
            if (DateTime.UtcNow >= nextFlush)
            {
                // Periodically update the WAV header so an interrupted recording remains readable.
                file.Flush();
                nextFlush = DateTime.UtcNow.AddSeconds(2);
            }
            var format = device.WaveFormat.AsStandardWaveFormat();
            var max = 0f;
            if (format.Encoding == WaveFormatEncoding.IeeeFloat)
                for (int i = 0; i + 4 <= args.BytesRecorded; i += 16)
                    max = Math.Max(max, Math.Abs(BitConverter.ToSingle(args.Buffer, i)));
            else if (format.BitsPerSample == 16)
                for (int i = 0; i + 2 <= args.BytesRecorded; i += 8)
                    max = Math.Max(max, Math.Abs(BitConverter.ToInt16(args.Buffer, i) / 32768f));
            else
                max = 0.18f;
            peak = Math.Clamp(max, 0, 1);
        }
        catch (Exception error)
        {
            writeError = error;
            device.StopRecording();
        }
    }

    private void Ended(object? sender, StoppedEventArgs args)
    {
        device.DataAvailable -= Write;
        device.RecordingStopped -= Ended;
        var seconds = bytes / (double)file.WaveFormat.AverageBytesPerSecond;
        var error = writeError ?? args.Exception;
        try { file.Dispose(); }
        catch (Exception closeError) { error ??= closeError; }
        device.Dispose();
        completion.TrySetResult(new End(seconds, error));
    }
}

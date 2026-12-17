using static MicWink.AppLanguage;
using System.Windows;
using System.Windows.Interop;

namespace MicWink;

internal static class Program
{
    [STAThread]
    public static void Main(string[] args)
    {
        using var instance = new Mutex(true, @"Local\MicWink.Windows", out var first);
        if (!first)
        {
            try { using var show = EventWaitHandle.OpenExisting(@"Local\MicWink.Windows.Show"); show.Set(); }
            catch (WaitHandleCannotBeOpenedException) { }
            return;
        }

        using var activate = new EventWaitHandle(false, EventResetMode.AutoReset, @"Local\MicWink.Windows.Show");
        var app = new Application { ShutdownMode = ShutdownMode.OnExplicitShutdown };
        app.DispatcherUnhandledException += (_, error) =>
        {
            MessageBox.Show(error.Exception.Message, Tr("速纪", "MicWink"), MessageBoxButton.OK, MessageBoxImage.Warning);
            error.Handled = true;
        };
        var library = new Library(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "MicWink"));
        AppLanguage.Initialize(library.Preferences().InterfaceLanguage);
        var background = args.Contains("--background", StringComparer.OrdinalIgnoreCase);
        var window = new RecorderWindow(library);
        app.MainWindow = window;
        _ = new WindowInteropHelper(window).EnsureHandle();
        if (!background)
        {
            window.Restore();
            if (!window.Preferences.Model.IsConfigured) window.OpenSettings();
        }
        var wait = ThreadPool.RegisterWaitForSingleObject(activate, (_, _) => window.Dispatcher.BeginInvoke(window.Restore),
            null, Timeout.Infinite, false);
        try { app.Run(); }
        finally { wait.Unregister(null); }
    }
}

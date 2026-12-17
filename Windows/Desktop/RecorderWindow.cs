using static MicWink.AppLanguage;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Media;
using System.Windows.Media.Animation;
using System.Windows.Threading;
using NAudio.Wave;
using Tray = System.Windows.Forms;
using Shape = System.Windows.Shapes;

namespace MicWink;

internal sealed class RecorderWindow : Window
{
    private readonly Library library;
    private readonly string models = Path.Combine(AppContext.BaseDirectory, "Models");
    private readonly Tray.NotifyIcon tray;
    private readonly DispatcherTimer timer;
    private readonly TextBlock title = Ui.Text(Tr("点击记录会议纪要", "Click to record"), 22, Brushes.White);
    private readonly TextBlock shortcut = Ui.Text("", 13, Brushes.White);
    private readonly TextBlock hint = Ui.Text("", 12, Brushes.White);
    private readonly Shape.Path microphone = new()
    {
        Data = Geometry.Parse("M 55,14 A 25,25 0 0 1 105,14 L 105,80 A 25,25 0 0 1 55,80 Z"),
        Fill = Brushes.White
    };
    private readonly Canvas drawing = new() { Width = 160, Height = 160 };
    private readonly Canvas waveform = new() { Width = 160, Height = 160, Visibility = Visibility.Collapsed };
    private readonly List<Shape.Rectangle> bars = [];
    private readonly Dictionary<Guid, CancellationTokenSource> waiting = [];
    private readonly HashSet<Guid> working = [];
    private readonly CancellationTokenSource shutdown = new();
    private readonly SemaphoreSlim decodeSlot = new(1, 1);
    private GlobalHotkey? hotkey;
    private SettingsWindow? settingsWindow;
    private Microphone? capture;
    private Meeting? current;
    private int activeMinimum;
    private Guid? latestNotification;
    private bool canClose;
    private bool quitting;
    private bool hotkeyActive;
    private int noticeRevision;
    public Preferences Preferences { get; private set; }
    public event Action? HistoryChanged;

    public RecorderWindow(Library library)
    {
        this.library = library;
        Preferences = library.Preferences();
        Title = Tr("速纪", "MicWink");
        Width = 376;
        Height = 402;
        ResizeMode = ResizeMode.CanMinimize;
        WindowStartupLocation = WindowStartupLocation.CenterScreen;
        FontFamily = Ui.Font;
        Icon = Ui.Asset("Brand.png");
        Content = BuildHome();

        var menu = new Tray.ContextMenuStrip();
        menu.Items.Add(Tr("打开速纪", "Open MicWink"), null, (_, _) => Restore());
        menu.Items.Add(Tr("开始或完成录音", "Start or stop recording"), null, (_, _) => Toggle());
        menu.Items.Add(Tr("会议历史", "History"), null, (_, _) => OpenSettings(history: true));
        menu.Items.Add(Tr("退出速纪", "Quit MicWink"), null, async (_, _) => await QuitAsync());
        tray = new Tray.NotifyIcon
        {
            Icon = new System.Drawing.Icon(Path.Combine(AppContext.BaseDirectory, "Assets", "Brand.ico")),
            Text = Tr("速纪", "MicWink"), Visible = true, ContextMenuStrip = menu
        };
        tray.DoubleClick += (_, _) => Restore();
        tray.BalloonTipClicked += (_, _) =>
        {
            if (latestNotification is Guid id) OpenSettings(history: true, id: id);
        };

        timer = new DispatcherTimer { Interval = TimeSpan.FromMilliseconds(40) };
        timer.Tick += (_, _) => PaintRecording();
        SourceInitialized += (_, _) =>
        {
            var source = HwndSource.FromHwnd(new WindowInteropHelper(this).Handle);
            hotkey = new GlobalHotkey(source, Toggle);
            try { hotkey.Apply(Preferences.Shortcut); hotkeyActive = Preferences.Shortcut.Enabled; }
            catch (InvalidOperationException error) { Notice(error.Message); }
            RefreshShortcut();
            RecoverAndSchedule();
        };
        Closing += (_, args) =>
        {
            if (canClose) return;
            args.Cancel = true;
            Hide();
        };
        Closed += (_, _) =>
        {
            hotkey?.Dispose();
            tray.Visible = false;
            tray.Icon?.Dispose();
            tray.Dispose();
        };
    }

    public void Restore()
    {
        if (!IsVisible) Show();
        if (WindowState == WindowState.Minimized) WindowState = WindowState.Normal;
        Activate();
    }

    private Grid BuildHome()
    {
        var root = new Grid { Background = Ui.Brush("#818DD7"), ClipToBounds = true };
        root.Children.Add(new Image { Source = Ui.Asset("Water.jpg"), Stretch = Stretch.Fill, IsHitTestVisible = false });
        var overlay = new Image { Source = Ui.Asset("WaterShift.jpg"), Stretch = Stretch.Fill, Opacity = 0, IsHitTestVisible = false };
        root.Children.Add(overlay);
        if (SystemParameters.ClientAreaAnimation)
        {
            overlay.BeginAnimation(OpacityProperty, new DoubleAnimation(0, 0.78, TimeSpan.FromSeconds(6))
            {
                AutoReverse = true, RepeatBehavior = RepeatBehavior.Forever,
                EasingFunction = new SineEase { EasingMode = EasingMode.EaseInOut }
            });
        }

        var settings = Ui.Button(Tr("设置", "Settings"), () => OpenSettings());
        settings.HorizontalAlignment = HorizontalAlignment.Right;
        settings.VerticalAlignment = VerticalAlignment.Top;
        settings.Margin = new Thickness(0, 12, 12, 0);

        var microphoneGroup = new Canvas { Width = 160, Height = 160 };
        microphone.Data = Geometry.Parse("M 80,18 A 24,24 0 0 1 104,42 L 104,91 A 24,24 0 0 1 56,91 L 56,42 A 24,24 0 0 1 80,18 Z");
        microphoneGroup.Children.Add(microphone);
        microphoneGroup.Children.Add(new Shape.Path
        {
            Data = Geometry.Parse("M 40,106 A 40,34 0 0 0 120,106 M 80,140 L 80,153 M 61,153 L 99,153"),
            Stroke = Brushes.White, StrokeThickness = 6, StrokeStartLineCap = PenLineCap.Round, StrokeEndLineCap = PenLineCap.Round
        });
        drawing.Children.Add(microphoneGroup);
        drawing.Children.Add(waveform);
        for (int i = 0; i < 15; i++)
        {
            var bar = new Shape.Rectangle { Width = 6, Height = 16, RadiusX = 3, RadiusY = 3, Fill = Brushes.White };
            Canvas.SetLeft(bar, 7 + i * 10);
            waveform.Children.Add(bar);
            bars.Add(bar);
        }

        title.HorizontalAlignment = HorizontalAlignment.Center;
        title.FontWeight = FontWeights.SemiBold;
        title.Margin = new Thickness(0, 34, 0, 0);
        shortcut.HorizontalAlignment = HorizontalAlignment.Center;
        shortcut.Margin = new Thickness(0, 8, 0, 0);
        shortcut.Opacity = 0.88;

        var body = new StackPanel { HorizontalAlignment = HorizontalAlignment.Center };
        body.Children.Add(drawing);
        body.Children.Add(title);
        body.Children.Add(shortcut);
        var record = new Button
        {
            Content = body, Background = Brushes.Transparent, BorderThickness = new Thickness(0),
            HorizontalAlignment = HorizontalAlignment.Stretch, VerticalAlignment = VerticalAlignment.Center,
            Margin = new Thickness(34, 10, 34, 0), Padding = new Thickness(14), Cursor = System.Windows.Input.Cursors.Hand
        };
        var template = new ControlTemplate(typeof(Button));
        var hitArea = new FrameworkElementFactory(typeof(Border));
        hitArea.SetValue(Border.BackgroundProperty, Brushes.Transparent);
        var presenter = new FrameworkElementFactory(typeof(ContentPresenter));
        presenter.SetValue(HorizontalAlignmentProperty, HorizontalAlignment.Center);
        presenter.SetValue(VerticalAlignmentProperty, VerticalAlignment.Center);
        hitArea.AppendChild(presenter);
        template.VisualTree = hitArea;
        record.Template = template;
        AutomationProperties.SetName(record, Tr("开始或完成会议记录", "Start or stop recording"));
        record.Click += (_, _) => Toggle();
        root.Children.Add(record);
        root.Children.Add(settings);
        hint.TextAlignment = TextAlignment.Center;
        hint.Margin = new Thickness(14, 0, 14, 12);
        hint.VerticalAlignment = VerticalAlignment.Bottom;
        hint.IsHitTestVisible = false;
        root.Children.Add(hint);
        return root;
    }

    public void OpenSettings(bool history = false, Guid? id = null)
    {
        Restore();
        if (settingsWindow is null)
        {
            settingsWindow = new SettingsWindow(this, library, !Preferences.Model.IsConfigured);
            settingsWindow.Closed += (_, _) => settingsWindow = null;
            settingsWindow.Owner = this;
            settingsWindow.Show();
        }
        if (history && Preferences.Model.IsConfigured) settingsWindow.OpenHistory(id);
        settingsWindow.Activate();
    }

    public void SavePreferences(Preferences next)
    {
        var old = Preferences;
        var shortcutChanged = old.Shortcut != next.Shortcut || next.Shortcut.Enabled && !hotkeyActive;
        try
        {
            if (shortcutChanged) hotkey?.Apply(next.Shortcut);
            if (old.StartWithWindows != next.StartWithWindows) WindowsPlatform.SetLoginStartup(next.StartWithWindows);
            library.Save(next);
        }
        catch
        {
            if (shortcutChanged && hotkeyActive) hotkey?.Apply(old.Shortcut);
            else if (shortcutChanged && next.Shortcut.Enabled) hotkey?.Apply(next.Shortcut with { Enabled = false });
            if (old.StartWithWindows != next.StartWithWindows) WindowsPlatform.SetLoginStartup(old.StartWithWindows);
            throw;
        }
        Preferences = next;
        if (shortcutChanged) hotkeyActive = next.Shortcut.Enabled;
        RefreshShortcut();
        if (old.AutomaticMinutes && !next.AutomaticMinutes)
        {
            foreach (var job in waiting.Values) job.Cancel();
            foreach (var meeting in library.List().Where(item => item.AutoAfter.HasValue))
                library.Save(meeting with { AutoAfter = null });
            HistoryChanged?.Invoke();
        }
    }

    private void RefreshShortcut()
    {
        shortcut.Text = hotkeyActive ? Tr("快捷键  ", "Shortcut   ") + Preferences.Shortcut.Label : "";
        shortcut.Visibility = capture is null && hotkeyActive ? Visibility.Visible : Visibility.Collapsed;
    }

    private void Toggle()
    {
        if (quitting) return;
        if (capture is not null) { capture.Stop(); return; }
        if (!Preferences.Model.IsConfigured) { OpenSettings(); return; }
        Restore();
        var meeting = library.Create();
        try
        {
            var recording = new Microphone(library.Audio(meeting.Id));
            current = meeting;
            capture = recording;
            activeMinimum = Preferences.MinimumSeconds;
            hint.Text = "";
            title.Text = Tr("会议记录中", "Recording");
            drawing.Children[0].Visibility = Visibility.Collapsed;
            waveform.Visibility = Visibility.Visible;
            RefreshShortcut();
            timer.Start();
            _ = ObserveAsync(recording, meeting);
        }
        catch (Exception error)
        {
            library.Save(meeting with { State = MeetingState.Saved, Error = error.Message });
            if (!File.Exists(library.Audio(meeting.Id))) library.Remove(meeting.Id);
            HistoryChanged?.Invoke();
            Notice(Tr("无法打开麦克风。请检查 Windows 麦克风权限和输入设备。", "Couldn’t open the microphone. Check permissions and the input device."));
        }
    }

    private async Task ObserveAsync(Microphone source, Meeting meeting)
    {
        var ended = await source.Completion;
        if (capture != source) return;
        capture = null;
        current = null;
        timer.Stop();
        title.Text = Tr("点击记录会议纪要", "Click to record");
        drawing.Children[0].Visibility = Visibility.Visible;
        waveform.Visibility = Visibility.Collapsed;
        RefreshShortcut();

        try
        {
            if (ended.Error is null && (ended.Seconds <= 0 || ended.Seconds < activeMinimum))
            {
                library.Remove(meeting.Id);
                Notice(ended.Seconds <= 0 ? Tr("没有收到录音。", "No audio recorded.") : Tr($"录音不足 {activeMinimum} 秒，未保存到会议历史。", $"Under {activeMinimum} s · Not saved"));
            }
            else
            {
                var due = ended.Error is null && Preferences.AutomaticMinutes ? DateTimeOffset.Now.AddSeconds(5) : (DateTimeOffset?)null;
                var saved = meeting with { Seconds = ended.Seconds, State = MeetingState.Saved, AutoAfter = due,
                    Error = ended.Error is null ? "" : Tr("录音意外中断，已保留本地文件。", "Recording interrupted. Local audio was kept.") };
                library.Save(saved);
                if (due.HasValue && !quitting) Schedule(saved);
                Notice(ended.Error is not null ? saved.Error : due.HasValue ? Tr("录音已保存，5 秒后开始整理。", "Saved · Processing starts in 5 s") : Tr("录音已保存。", "Recording saved."));
            }
            HistoryChanged?.Invoke();
        }
        catch (Exception error) { Notice(error.Message); }
    }

    private void PaintRecording()
    {
        if (capture is null || current is null || !IsVisible || WindowState == WindowState.Minimized) return;
        var elapsed = DateTimeOffset.Now - current.Started;
        title.Text = Tr($"会议记录中  {(int)elapsed.TotalMinutes:00}:{elapsed.Seconds:00}", $"Recording  {(int)elapsed.TotalMinutes:00}:{elapsed.Seconds:00}");
        for (int i = 0; i < bars.Count; i++)
        {
            var spread = Math.Exp(-Math.Pow((i - 7) / 4.0, 2));
            var energy = 0.32 + Math.Sqrt(capture.Peak) * 0.65;
            var height = 14 + 120 * spread * energy * (0.84 + 0.16 * Math.Sin(elapsed.TotalSeconds * 7 + i * 0.61));
            bars[i].Height = height;
            Canvas.SetTop(bars[i], (160 - height) / 2);
        }
    }

    private void Notice(string value)
    {
        hint.Text = value;
        var revision = ++noticeRevision;
        _ = Dispatcher.InvokeAsync(async () =>
        {
            await Task.Delay(5000);
            if (revision == noticeRevision) hint.Text = "";
        });
    }

    private void RecoverAndSchedule()
    {
        foreach (var meeting in library.List())
        {
            var item = meeting;
            if (meeting.State == MeetingState.Recording)
            {
                double seconds = 0;
                try { using var audio = new WaveFileReader(library.Audio(item.Id)); seconds = audio.TotalTime.TotalSeconds; }
                catch (Exception) { }
                library.Save(item = item with { State = MeetingState.Saved, Seconds = seconds,
                    Error = Tr("上次录音意外中断，请检查原录音。", "Recording interrupted. Check the audio file.") });
            }
            else if (meeting.State == MeetingState.Processing)
            {
                var state = File.Exists(library.Minutes(item.Id)) ? MeetingState.Completed
                    : File.Exists(library.Transcript(item.Id)) ? MeetingState.Transcribed : MeetingState.Saved;
                library.Save(item = item with { State = state, Error = Tr("上次处理未完成。", "Processing was interrupted.") });
            }
            if (Preferences.AutomaticMinutes && item.AutoAfter.HasValue && item.State != MeetingState.Completed) Schedule(item);
        }
    }

    private void Schedule(Meeting meeting)
    {
        if (!meeting.AutoAfter.HasValue || waiting.ContainsKey(meeting.Id)) return;
        var source = CancellationTokenSource.CreateLinkedTokenSource(shutdown.Token);
        waiting.Add(meeting.Id, source);
        _ = QueueAsync(meeting, source);
    }

    private async Task QueueAsync(Meeting meeting, CancellationTokenSource delay)
    {
        try
        {
            var interval = meeting.AutoAfter!.Value - DateTimeOffset.Now;
            if (interval > TimeSpan.Zero) await Task.Delay(interval, delay.Token);
            if (Preferences.AutomaticMinutes && !delay.IsCancellationRequested)
                await ProcessAsync(meeting.Id, transcriptionOnly: false, automatic: true);
        }
        catch (OperationCanceledException) { }
        catch (Exception error) { Notice(error.Message); }
        finally
        {
            if (waiting.TryGetValue(meeting.Id, out var currentDelay) && currentDelay == delay) waiting.Remove(meeting.Id);
            delay.Dispose();
        }
    }

    public bool IsWorking(Guid id) => id == current?.Id || working.Contains(id);

    public async Task ProcessAsync(Guid id, bool transcriptionOnly, bool automatic = false)
    {
        var item = library.Find(id) ?? throw new InvalidOperationException(Tr("会议已移除。", "Meeting removed."));
        if (IsWorking(id)) return;
        if (!automatic && waiting.Remove(id, out var pending)) pending.Cancel();
        working.Add(id);
        var preferences = Preferences;
        var state = item.State;
        try
        {
            library.Save(item with { State = MeetingState.Processing, Error = "" });
            HistoryChanged?.Invoke();
            await decodeSlot.WaitAsync(shutdown.Token);
            try
            {
                var saved = library.CurrentMinutes(id);
                var revision = library.Revision(id, saved);
                var transcriptPath = library.Transcript(id);
                var transcript = !transcriptionOnly && File.Exists(transcriptPath) ? File.ReadAllText(transcriptPath) : "";
                if (transcriptionOnly || transcript.Length == 0 && revision.Baseline is null)
                {
                    transcript = await Task.Run(() => Transcription.Run(library.Audio(id), models, shutdown.Token), shutdown.Token);
                    Library.WriteText(transcriptPath, transcript);
                    state = File.Exists(library.Minutes(id)) ? MeetingState.Completed : MeetingState.Transcribed;
                }
                if (!transcriptionOnly)
                {
                    var (minutes, updated) = await MinutesService.RegenerateAsync(preferences.Model,
                        WindowsPlatform.Key(preferences), transcript, preferences.Prompt, saved, revision, shutdown.Token);
                    library.PublishMinutes(item, saved, minutes, updated);
                    state = MeetingState.Completed;
                    if (automatic && Preferences.Notifications)
                    {
                        latestNotification = id;
                        tray.ShowBalloonTip(8000, Tr($"{item.Started.ToLocalTime():HH:mm} 的会议纪要已完成", $"Minutes ready for the {item.Started.ToLocalTime():HH:mm} meeting"),
                            Tr("点击查看这场会议的纪要。", "Click to view the meeting minutes."), Tray.ToolTipIcon.Info);
                    }
                }
            }
            finally { decodeSlot.Release(); }
            if (transcriptionOnly) library.Save(item with { State = state, AutoAfter = null, Error = "" });
        }
        catch (OperationCanceledException) when (quitting)
        {
            library.Save(item with { State = state, Error = Tr("处理已中断。", "Processing interrupted.") });
        }
        catch (Exception error)
        {
            library.Save(item with { State = state, AutoAfter = null, Error = error.Message });
            if (!automatic) throw;
        }
        finally
        {
            working.Remove(id);
            HistoryChanged?.Invoke();
        }
    }

    public bool SaveMinutes(Guid id, string original, string text)
    {
        if (IsWorking(id)) throw new InvalidOperationException(Tr("请在当前处理完成后再编辑。", "Wait for processing to finish before editing."));
        var item = library.Find(id) ?? throw new InvalidOperationException(Tr("会议已移除。", "Meeting removed."));
        var revised = library.Revision(id, original).Edited(original, text);
        library.PublishMinutes(item, original, text, revised);
        HistoryChanged?.Invoke();
        return revised.Baseline is not null;
    }

    public void UndoRegeneration(Guid id, string original)
    {
        if (IsWorking(id)) throw new InvalidOperationException(Tr("请在当前处理完成后再撤销。", "Wait for processing to finish before undoing."));
        var item = library.Find(id) ?? throw new InvalidOperationException(Tr("会议已移除。", "Meeting removed."));
        var (text, state) = library.Revision(id, original).Restore();
        library.PublishMinutes(item, original, text, state);
        HistoryChanged?.Invoke();
    }

    public void Delete(Guid id)
    {
        if (IsWorking(id)) throw new InvalidOperationException(Tr("请先完成录音或等待处理结束。", "Finish recording or processing first."));
        if (waiting.Remove(id, out var delay)) delay.Cancel();
        library.Remove(id);
        HistoryChanged?.Invoke();
    }

    private async Task QuitAsync()
    {
        if (quitting) return;
        quitting = true;
        if (capture is not null)
        {
            capture.Stop();
            while (capture is not null) await Task.Delay(30);
        }
        shutdown.Cancel();
        while (working.Count > 0) await Task.Delay(30);
        canClose = true;
        settingsWindow?.Close();
        Application.Current.Shutdown();
    }
}

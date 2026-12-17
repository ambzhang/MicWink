using static MicWink.AppLanguage;
using System.Globalization;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using Microsoft.Win32;

namespace MicWink;

internal sealed class SettingsWindow : Window
{
    private readonly RecorderWindow owner;
    private readonly Library library;
    private readonly bool initialSetup;
    private readonly StackPanel body = new() { Margin = new Thickness(28, 24, 28, 24) };
    private readonly ScrollViewer scroll = new() { VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
    private string page = "history";
    private Guid? selected;
    private ListBox? meetings;
    private StackPanel? meetingDetail;
    private bool editing;
    private bool updatingSelection;

    public SettingsWindow(RecorderWindow owner, Library library, bool initialSetup)
    {
        this.owner = owner;
        this.library = library;
        this.initialSetup = initialSetup;
        Title = initialSetup ? Tr("速纪 · 初始配置", "MicWink · Setup") : Tr("速纪 · 设置", "MicWink Settings");
        Width = initialSetup ? 710 : 970;
        Height = initialSetup ? 620 : 690;
        MinWidth = initialSetup ? 530 : 740;
        MinHeight = 480;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        FontFamily = Ui.Font;
        Icon = Ui.Asset("Brand.png");
        var grid = new Grid
        {
            Background = new LinearGradientBrush((Color)ColorConverter.ConvertFromString("#AFDEF3"),
                (Color)ColorConverter.ConvertFromString("#B2A9E8"), 26)
        };
        if (!initialSetup)
        {
            grid.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(170) });
            grid.Children.Add(BuildNavigation());
        }
        grid.ColumnDefinitions.Add(new ColumnDefinition());
        scroll.Content = body;
        Grid.SetColumn(scroll, initialSetup ? 0 : 1);
        grid.Children.Add(scroll);
        Content = grid;
        owner.HistoryChanged += RefreshHistory;
        Closed += (_, _) => owner.HistoryChanged -= RefreshHistory;
        if (initialSetup) ShowModel();
        else OpenHistory();
    }

    private Border BuildNavigation()
    {
        var links = new StackPanel { Margin = new Thickness(16, 22, 12, 16) };
        var brand = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(3, 0, 0, 24) };
        brand.Children.Add(new Image { Source = Ui.Asset("Brand.png"), Width = 38, Height = 38, Margin = new Thickness(0, 0, 9, 0) });
        var name = Ui.Text(Tr("速纪", "MicWink"), English ? 19 : 22);
        name.FontWeight = FontWeights.SemiBold;
        brand.Children.Add(name);
        links.Children.Add(brand);
        foreach (var (label, action) in new (string, Action)[]
        {
            (Tr("会议历史", "History"), () => OpenHistory()), (Tr("模型配置", "Models"), ShowModel), (Tr("提示词配置", "Prompts"), ShowPrompt), (Tr("快捷键", "Shortcuts"), ShowShortcuts)
        })
        {
            var button = Ui.Button(label, action);
            button.HorizontalContentAlignment = HorizontalAlignment.Left;
            links.Children.Add(button);
        }
        return new Border { Background = Ui.Brush("#4FFFFFFF"), BorderBrush = Ui.Stroke,
            BorderThickness = new Thickness(0, 0, 1, 0), Child = links };
    }

    private void Page(string key, string title, string? intro = null)
    {
        page = key;
        editing = false;
        meetings = null;
        meetingDetail = null;
        body.Children.Clear();
        var heading = Ui.Text(title, 30);
        heading.FontWeight = FontWeights.SemiBold;
        body.Children.Add(heading);
        if (intro is not null) Ui.Hint(body, intro);
        scroll.ScrollToTop();
    }

    public void OpenHistory(Guid? id = null)
    {
        if (initialSetup) return;
        selected = id;
        Page("history", Tr("会议历史", "History"), Tr("回听录音，查看逐字稿和会议纪要。", "Replay recordings and review transcripts and minutes."));
        var wrap = new StackPanel { Margin = new Thickness(0, 12, 0, 0) };
        AddRecordingSettings(wrap);
        meetings = new ListBox
        {
            MinHeight = 82, MaxHeight = 240, Background = Brushes.Transparent, BorderThickness = new Thickness(0),
            Margin = new Thickness(0, 12, 0, 12), HorizontalContentAlignment = HorizontalAlignment.Stretch
        };
        AutomationProperties.SetName(meetings, Tr("会议列表", "Meetings"));
        meetings.SelectionChanged += (_, _) =>
        {
            if (!updatingSelection && meetings.SelectedItem is ListBoxItem { Tag: Guid meetingId })
            {
                if (editing && MessageBox.Show(this, Tr("放弃本次编辑并切换会议？", "Discard your edits and switch meetings?"), Tr("速纪", "MicWink"),
                    MessageBoxButton.YesNo, MessageBoxImage.Question) != MessageBoxResult.Yes)
                {
                    Dispatcher.InvokeAsync(() => RefreshHistory(force: true));
                    return;
                }
                editing = false;
                selected = meetingId;
                ShowDetails();
            }
        };
        wrap.Children.Add(meetings);
        meetingDetail = new StackPanel();
        wrap.Children.Add(meetingDetail);
        body.Children.Add(wrap);
        RefreshHistory();
    }

    private void AddRecordingSettings(StackPanel parent)
    {
        var options = new StackPanel();
        var automatic = new CheckBox
        {
            Content = Tr("结束 5 秒后自动生成纪要", "Create minutes 5 seconds after recording"), IsChecked = owner.Preferences.AutomaticMinutes,
            Foreground = Ui.Ink, FontWeight = FontWeights.SemiBold
        };
        options.Children.Add(automatic);
        Ui.Hint(options, Tr("录音和离线转写在本机完成。使用在线模型整理纪要时，逐字稿会交给所选服务。", "Recording and transcription run on this PC. Online minutes providers receive your transcript."));
        var notices = new CheckBox { Content = Tr("完成后通知我", "Notify me when ready"), IsChecked = owner.Preferences.Notifications, Foreground = Ui.Ink };
        options.Children.Add(notices);
        var minimum = Ui.Field(owner.Preferences.MinimumSeconds.ToString(CultureInfo.InvariantCulture));
        minimum.Width = 62;
        var filter = new StackPanel { Orientation = Orientation.Horizontal, Margin = new Thickness(0, 10, 0, 0) };
        filter.Children.Add(new Label { Content = Tr("忽略不足", "Ignore clips under"), Target = minimum, Foreground = Ui.Ink });
        filter.Children.Add(minimum);
        filter.Children.Add(new Label { Content = Tr("秒的录音", "seconds"), Foreground = Ui.Ink });
        filter.Children.Add(Ui.Button(Tr("保存", "Save"), () => Guard(() =>
        {
            if (!int.TryParse(minimum.Text, out var seconds) || seconds < 0)
                throw new ArgumentException(Tr("请填写大于或等于零的整数秒数。", "Enter a whole number of seconds, 0 or greater."));
            owner.SavePreferences(owner.Preferences with
            {
                AutomaticMinutes = automatic.IsChecked == true, Notifications = notices.IsChecked == true, MinimumSeconds = seconds
            });
            filter.Children.OfType<TextBlock>().Last().Text = Tr("已保存", "Saved");
        }), true));
        filter.Children.Add(Ui.Text("", 12, Ui.Accent));
        options.Children.Add(filter);
        parent.Children.Add(Ui.Card(options));
    }

    private void RefreshHistory() => RefreshHistory(force: false);
    private void RefreshHistory(bool force)
    {
        if (page != "history" || meetings is null || meetingDetail is null || editing && !force) return;
        var items = library.List().ToArray();
        meetings.Items.Clear();
        foreach (var item in items)
        {
            var duration = TimeSpan.FromSeconds(item.Seconds);
            meetings.Items.Add(new ListBoxItem
            {
                Tag = item.Id, Padding = new Thickness(11, 8, 11, 8), Foreground = Ui.Ink,
                Content = $"{item.Title}      {(int)duration.TotalMinutes:00}:{duration.Seconds:00}      {item.StateText}"
            });
        }
        var target = meetings.Items.OfType<ListBoxItem>().FirstOrDefault(x => x.Tag is Guid value && selected == value);
        if (target is not null)
        {
            updatingSelection = true;
            meetings.SelectedItem = target;
            updatingSelection = false;
            if (!editing) ShowDetails();
        }
        else if (items.Length == 0) { meetingDetail.Children.Clear(); Ui.Hint(meetingDetail, Tr("还没有会议记录。", "No meetings yet.")); }
        else ShowDetails();
    }

    private void ShowDetails()
    {
        if (meetingDetail is null) return;
        meetingDetail.Children.Clear();
        if (selected is not Guid id || library.Find(id) is not Meeting meeting) return;
        var box = new StackPanel();
        var head = Ui.Text(meeting.Title, 20);
        head.FontWeight = FontWeights.SemiBold;
        box.Children.Add(head);
        Ui.Hint(box, string.IsNullOrWhiteSpace(meeting.Error) ? meeting.StateText : meeting.Error);
        var actions = new WrapPanel();
        var audio = library.Audio(id);
        if (File.Exists(audio)) actions.Children.Add(Ui.Button(Tr("回放录音", "Play audio"), () => Guard(() => WindowsPlatform.Open(audio))));
        var busy = owner.IsWorking(id);
        var saved = library.CurrentMinutes(id);
        var revision = library.Revision(id, saved);
        if (File.Exists(audio))
            actions.Children.Add(Ui.Button(Tr("转写录音", "Transcribe"), () => _ = GuardAsync(() => owner.ProcessAsync(id, transcriptionOnly: true))));
        if (File.Exists(audio) || File.Exists(library.Transcript(id)) || revision.Baseline is not null)
            actions.Children.Add(Ui.Button(saved.Length > 0 ? Tr("重新生成纪要", "Regenerate") : Tr("生成纪要", "Create minutes"),
                () => _ = GuardAsync(() => owner.ProcessAsync(id, transcriptionOnly: false)), true));
        actions.Children.Add(Ui.Button(Tr("删除", "Delete"), () => Guard(() =>
        {
            if (MessageBox.Show(this, Tr("将这场会议移出历史？录音和文稿将移到本机 Deleted 文件夹。", "Move this meeting and its files to the local Deleted folder?"), Tr("删除会议", "Delete meeting"),
                MessageBoxButton.YesNo, MessageBoxImage.Question) != MessageBoxResult.Yes) return;
            selected = null;
            owner.Delete(id);
        })));
        foreach (var button in actions.Children.OfType<Button>().Skip(File.Exists(audio) ? 1 : 0)) button.IsEnabled = !busy;
        box.Children.Add(actions);

        var tabs = new TabControl { Background = Brushes.Transparent, BorderBrush = Ui.Stroke, Margin = new Thickness(0, 12, 0, 0) };
        var transcript = library.Transcript(id);
        var minutes = library.Minutes(id);
        var transcriptView = Ui.Field(File.Exists(transcript) ? File.ReadAllText(transcript) : Tr("逐字稿尚未生成。", "No transcript yet."), multiline: true);
        transcriptView.IsReadOnly = true;
        transcriptView.Height = 190;
        tabs.Items.Add(new TabItem { Header = Tr("逐字稿", "Transcript"), Content = transcriptView });
        var minutesBox = new StackPanel();
        var minutesView = Ui.Field(saved.Length > 0 ? saved : Tr("纪要尚未生成。", "No minutes yet."), multiline: true);
        minutesView.IsReadOnly = true;
        minutesView.Height = 190;
        minutesBox.Children.Add(minutesView);
        if (File.Exists(minutes))
        {
            var export = new WrapPanel();
            var editor = new StackPanel { Visibility = Visibility.Collapsed };
            var revisionBar = new WrapPanel();
            if (revision.Baseline is not null)
                revisionBar.Children.Add(Ui.Text(busy ? Tr("正在核对本场纪要…", "Checking related passages…") : Tr("修改已保存。点「重新生成纪要」同步更新相关内容。", "Edits saved. Select “Regenerate” to update related passages."), 12, Ui.Muted));
            else if (revision.Undo is { } undo)
            {
                var status = undo.Count switch { null => Tr("已重新生成纪要", "Minutes regenerated"), 0 => Tr("没有其他需要同步的内容", "No other changes needed"), _ => Tr($"已同步更新 {undo.Count} 处", $"Changes applied: {undo.Count}") };
                revisionBar.Children.Add(Ui.Text(status + "   ", 12, Ui.Accent));
                if (undo.Count != 0)
                    revisionBar.Children.Add(Ui.Button(Tr("撤销重新生成", "Undo regeneration"), () => Guard(() => owner.UndoRegeneration(id, saved))));
            }
            revisionBar.IsEnabled = !busy;
            minutesBox.Children.Add(revisionBar);
            // Render the current labels on demand, leaving the stored Markdown and earlier exports intact.
            string RenderReport()
            {
                var path = library.Report(id);
                var markup = Report.Html(meeting, library.CurrentMinutes(id));
                if (!File.Exists(path) || File.ReadAllText(path) != markup) Library.WriteText(path, markup);
                return path;
            }
            export.Children.Add(Ui.Button(Tr("预览 / 打印 PDF", "Preview / Print PDF"), () => Guard(() => WindowsPlatform.Open(RenderReport()))));
            export.Children.Add(Ui.Button(Tr("保存 HTML", "Save HTML"), () => Guard(() => Export(RenderReport(), ".html", Tr("HTML 网页|*.html", "HTML page|*.html"), id))));
            export.Children.Add(Ui.Button(Tr("保存 Markdown", "Save Markdown"), () => Guard(() => Export(minutes, ".md", "Markdown|*.md", id))));
            export.Children.Add(Ui.Button(Tr("编辑纪要", "Edit minutes"), () =>
            {
                if (owner.IsWorking(id)) return;
                editing = true;
                minutesView.IsReadOnly = false;
                minutesView.Focus();
                export.Visibility = revisionBar.Visibility = Visibility.Collapsed;
                editor.Visibility = Visibility.Visible;
                actions.IsEnabled = false;
            }));
            export.Children.OfType<Button>().Last().IsEnabled = !busy;
            minutesBox.Children.Add(export);
            Ui.Hint(editor, Tr("改一处人名或术语，纪要模型会同步更新本场相关内容。逐字稿保持原样。", "Correct a name or term and regenerate to update related passages. The transcript stays intact."));
            var controls = new WrapPanel();
            async Task SaveAsync(bool sync)
            {
                bool pending = owner.SaveMinutes(id, saved, minutesView.Text.ReplaceLineEndings("\n"));
                editing = false;
                ShowDetails();
                if (sync && pending) await owner.ProcessAsync(id, transcriptionOnly: false);
            }
            var syncButton = Ui.Button(Tr("保存并重新生成", "Save & regenerate"), () => _ = GuardAsync(() => SaveAsync(true)), true);
            var saveButton = Ui.Button(Tr("仅保存", "Save only"), () => _ = GuardAsync(() => SaveAsync(false)));
            syncButton.IsEnabled = saveButton.IsEnabled = false;
            minutesView.TextChanged += (_, _) => syncButton.IsEnabled = saveButton.IsEnabled =
                !string.IsNullOrWhiteSpace(minutesView.Text) && minutesView.Text.ReplaceLineEndings("\n") != saved.ReplaceLineEndings("\n");
            controls.Children.Add(syncButton);
            controls.Children.Add(saveButton);
            controls.Children.Add(Ui.Button(Tr("取消", "Cancel"), () => { editing = false; ShowDetails(); }));
            editor.Children.Add(controls);
            minutesBox.Children.Add(editor);
            tabs.Items.Add(new TabItem { Header = Tr("会议纪要", "Minutes"), Content = minutesBox });
            tabs.SelectedIndex = 1;
        }
        else tabs.Items.Add(new TabItem { Header = Tr("会议纪要", "Minutes"), Content = minutesBox });
        box.Children.Add(tabs);
        meetingDetail.Children.Add(Ui.Card(box));
    }

    private void Export(string path, string extension, string filter, Guid id)
    {
        var dialog = new SaveFileDialog
        {
            FileName = Tr($"速纪-{library.Find(id)?.Started.ToLocalTime():yyyyMMdd-HHmm}", $"MicWink-{library.Find(id)?.Started.ToLocalTime():yyyyMMdd-HHmm}"),
            DefaultExt = extension, Filter = filter, AddExtension = true
        };
        if (dialog.ShowDialog(this) == true) File.Copy(path, dialog.FileName, overwrite: true);
    }

    private void ShowModel()
    {
        Page("model", initialSetup ? Tr("欢迎使用速纪", "Welcome to MicWink") : Tr("模型配置", "Models"),
            initialSetup ? Tr("先配置生成纪要的模型。测试通过并保存后，即可开始使用。", "Choose a minutes model. Test the connection, then save to start recording.") : Tr("本机离线转写与纪要整理分别配置。", "Choose how to generate minutes from local transcripts."));
        var form = new StackPanel();
        form.Margin = new Thickness(0, 8, 0, 0);
        var language = new ComboBox { Padding = new Thickness(8, 5, 8, 5) };
        language.Items.Add(Tr("跟随系统", "System default"));
        language.Items.Add("简体中文");
        language.Items.Add("English");
        language.SelectedIndex = owner.Preferences.InterfaceLanguage switch { "zh" => 1, "en" => 2, _ => 0 };
        language.SelectionChanged += (_, _) => Guard(() =>
        {
            var choice = language.SelectedIndex switch { 1 => "zh", 2 => "en", _ => "system" };
            var updated = owner.Preferences with { InterfaceLanguage = choice };
            owner.SavePreferences(updated);
        });
        Ui.Label(form, "Language / 语言", language);
        Ui.Hint(form, Tr("请从系统托盘退出速纪，再次打开后生效。", "To apply, quit MicWink from the system tray and reopen it."));
        var savedModel = owner.Preferences.Model;
        var pick = new ComboBox { Padding = new Thickness(8, 5, 8, 5) };
        pick.Items.Add(Tr("使用 AI 命令行工具", "AI command-line tool"));
        pick.Items.Add(Tr("使用 API 密钥", "API key"));
        pick.SelectedIndex = savedModel.Mode == "api" ? 1 : 0;
        Ui.Label(form, Tr("纪要生成方式", "Generate minutes with"), pick);

        var cli = new StackPanel();
        var detected = new ComboBox { Padding = new Thickness(7, 5, 7, 5) };
        var tools = MinutesService.DetectTools();
        detected.Items.Add(Tr("手动配置", "Custom"));
        foreach (var tool in tools) detected.Items.Add(tool.Name);
        detected.SelectedIndex = 0;
        Ui.Label(cli, Tr("选择工具", "Tool"), detected);
        var executable = Ui.Field(savedModel.Executable);
        var arguments = Ui.Field(savedModel.Arguments);
        var command = new StackPanel();
        Ui.Label(command, Tr("可执行文件或命令名", "Executable or command"), executable);
        command.Children.Add(Ui.Button(Tr("选择文件", "Browse…"), () =>
        {
            var selector = new OpenFileDialog { Filter = Tr("Windows 可执行文件|*.exe", "Windows executable|*.exe") };
            if (selector.ShowDialog(this) == true) executable.Text = selector.FileName;
        }));
        Ui.Label(command, Tr("启动参数", "Arguments"), arguments);
        Ui.Hint(command, Tr("每个参数用双引号分隔，如 [\"exec\",\"-\"]。支持 {prompt}，留空参数时从标准输入接收逐字稿。", "Enter a JSON array, e.g. [\"exec\",\"-\"]. Use {prompt} as a placeholder or leave blank to read from standard input."));
        var advanced = new Expander { Header = Tr("高级设置", "Advanced"), Content = command, IsExpanded = !savedModel.IsConfigured,
            Foreground = Ui.Ink, Margin = new Thickness(0, 9, 0, 0) };
        cli.Children.Add(advanced);
        detected.SelectionChanged += (_, _) =>
        {
            if (detected.SelectedIndex <= 0) { advanced.IsExpanded = true; return; }
            var selectedTool = tools[detected.SelectedIndex - 1].Settings;
            executable.Text = selectedTool.Executable;
            arguments.Text = selectedTool.Arguments;
            advanced.IsExpanded = false;
        };
        form.Children.Add(cli);

        var api = new StackPanel();
        var apiUrl = Ui.Field(savedModel.Endpoint);
        var apiName = Ui.Field(savedModel.Name);
        var key = new PasswordBox { Padding = new Thickness(9, 6, 9, 6), MinHeight = 32 };
        Ui.Label(api, Tr("完整接口地址（Chat Completions）", "Endpoint URL (Chat Completions)"), apiUrl);
        Ui.Label(api, Tr("模型 ID", "Model ID"), apiName);
        Ui.Label(api, Tr("API 密钥", "API key"), key);
        Ui.Hint(api, Tr("同一地址留空会沿用已保存的密钥；修改地址后请填写对应服务的密钥。", "Leave blank to reuse the saved key for this URL. Enter a new key if you change providers."));
        form.Children.Add(api);

        if (!initialSetup)
        {
            var offline = Path.Combine(AppContext.BaseDirectory, "Models", "paraformer-zh-int8.onnx");
            Ui.Hint(form, File.Exists(offline) ? Tr("录音转写 · 内置 Paraformer，可离线使用。", "Transcription · Paraformer is included for offline Chinese recognition.") : Tr("录音转写 · 当前包缺少 Paraformer 权重。", "Transcription · The Paraformer model is missing."));
        }
        var actions = new WrapPanel { Margin = new Thickness(0, 12, 0, 0) };
        var status = Ui.Text(savedModel.IsConfigured ? Tr("已保存", "Saved") : "", 12, Ui.Accent);
        ModelSettings? verified = null;
        var verifiedKey = "";

        ModelSettings Draft() => pick.SelectedIndex == 0
            ? new ModelSettings("cli", executable.Text.Trim(), arguments.Text.Trim().Length == 0 ? "[]" : arguments.Text.Trim())
            : new ModelSettings("api", Endpoint: apiUrl.Text.Trim(), Name: apiName.Text.Trim());
        string DraftKey(ModelSettings draft)
        {
            if (draft.Mode != "api") return "";
            if (key.Password.Length > 0) return key.Password;
            if (savedModel.Mode == "api" && MinutesService.Endpoint(draft.Endpoint) == MinutesService.Endpoint(savedModel.Endpoint))
                return WindowsPlatform.Key(owner.Preferences);
            return "";
        }

        var save = Ui.Button(initialSetup ? Tr("保存并开始使用", "Save & start") : Tr("保存配置", "Save settings"), () => Guard(() =>
        {
            var draft = Draft();
            var secret = DraftKey(draft);
            if (draft != verified || secret != verifiedKey) throw new InvalidOperationException(Tr("请先测试当前配置。", "Test these settings before saving."));
            owner.SavePreferences(owner.Preferences with { Model = draft, ProtectedApiKey = WindowsPlatform.ProtectKey(draft, secret) });
            status.Text = Tr("已保存", "Saved");
            if (initialSetup) Close();
            else ShowModel();
        }), primary: true);
        save.IsEnabled = false;
        Button? test = null;
        test = Ui.Button(Tr("测试连接", "Test connection"), () => _ = GuardAsync(async () =>
        {
            verified = null;
            save.IsEnabled = false;
            test!.IsEnabled = false;
            status.Text = Tr("正在测试…", "Testing…");
            try
            {
                var draft = Draft();
                var secret = DraftKey(draft);
                await MinutesService.TestAsync(draft, secret, CancellationToken.None);
                verified = draft;
                verifiedKey = secret;
                save.IsEnabled = Draft() == draft && DraftKey(draft) == secret;
                status.Text = save.IsEnabled ? Tr("连接成功 ✓", "Connected ✓") : Tr("配置已修改，请重新测试。", "Settings changed. Test again.");
            }
            catch { status.Text = Tr("连接失败", "Connection failed"); throw; }
            finally { test.IsEnabled = true; }
        }));

        void Update()
        {
            cli.Visibility = pick.SelectedIndex == 0 ? Visibility.Visible : Visibility.Collapsed;
            api.Visibility = pick.SelectedIndex == 1 ? Visibility.Visible : Visibility.Collapsed;
            save.IsEnabled = false;
            status.Text = "";
        }
        pick.SelectionChanged += (_, _) => Update();
        foreach (var field in new[] { executable, arguments, apiUrl, apiName })
            field.TextChanged += (_, _) => { save.IsEnabled = false; status.Text = ""; };
        key.PasswordChanged += (_, _) => { save.IsEnabled = false; status.Text = ""; };
        Update();
        if (savedModel.IsConfigured) status.Text = Tr("已保存", "Saved");
        actions.Children.Add(test);
        actions.Children.Add(save);
        actions.Children.Add(status);
        form.Children.Add(actions);
        var card = Ui.Card(form);
        card.Margin = new Thickness(0, 16, 0, 0);
        body.Children.Add(card);
    }

    private void ShowPrompt()
    {
        Page("prompt", Tr("提示词配置", "Prompts"), Tr("按你的习惯调整纪要的重点和排版。", "Customize the focus and format of your minutes."));
        var box = new StackPanel();
        var edit = Ui.Field(string.IsNullOrWhiteSpace(owner.Preferences.Prompt) ? MinutesService.DefaultPrompt : owner.Preferences.Prompt,
            multiline: true);
        edit.MinHeight = 240;
        Ui.Label(box, Tr("纪要提示词", "Minutes prompt"), edit);
        var actions = new WrapPanel();
        var status = Ui.Text("", 12, Ui.Accent);
        actions.Children.Add(Ui.Button(Tr("保存提示词", "Save prompt"), () => Guard(() =>
        {
            owner.SavePreferences(owner.Preferences with { Prompt = edit.Text.Trim() == MinutesService.DefaultPrompt.Trim() ? "" : edit.Text.Trim() });
            status.Text = Tr("已保存", "Saved");
        }), true));
        actions.Children.Add(Ui.Button(Tr("恢复默认", "Restore default"), () => edit.Text = MinutesService.DefaultPrompt));
        actions.Children.Add(status);
        box.Children.Add(actions);
        body.Children.Add(Ui.Card(box));
    }

    private void ShowShortcuts()
    {
        Page("shortcuts", Tr("快捷键", "Shortcuts"), Tr("按一次开始录音，再按一次完成。", "Press once to start recording and again to finish."));
        var box = new StackPanel();
        var draft = owner.Preferences.Shortcut;
        var keyLabel = Ui.Text(draft.Label, 28, Ui.Accent);
        keyLabel.FontWeight = FontWeights.SemiBold;
        box.Children.Add(keyLabel);
        var captureKey = Ui.Button(Tr("录入组合键", "Change shortcut"), () => { });
        captureKey.Click += (_, _) => { captureKey.Content = Tr("请按组合键，Esc 取消", "Press keys or Esc to cancel"); captureKey.Focus(); };
        captureKey.PreviewKeyDown += (_, args) =>
        {
            if (!Equals(captureKey.Content, Tr("请按组合键，Esc 取消", "Press keys or Esc to cancel"))) return;
            args.Handled = true;
            var code = args.Key == Key.System ? args.SystemKey : args.Key;
            if (code == Key.Escape) { captureKey.Content = Tr("录入组合键", "Change shortcut"); return; }
            var flags = Keyboard.Modifiers;
            if ((flags & (ModifierKeys.Control | ModifierKeys.Alt | ModifierKeys.Windows)) == 0 ||
                !(code is >= Key.A and <= Key.Z or >= Key.D0 and <= Key.D9 or >= Key.F1 and <= Key.F24
                  or Key.Space or Key.Left or Key.Right or Key.Up or Key.Down)) return;
            uint mods = 0;
            if (flags.HasFlag(ModifierKeys.Alt)) mods |= 1;
            if (flags.HasFlag(ModifierKeys.Control)) mods |= 2;
            if (flags.HasFlag(ModifierKeys.Shift)) mods |= 4;
            if (flags.HasFlag(ModifierKeys.Windows)) mods |= 8;
            draft = new Hotkey(mods, (uint)KeyInterop.VirtualKeyFromKey(code));
            keyLabel.Text = draft.Label;
            captureKey.Content = Tr("录入组合键", "Change shortcut");
        };
        var buttons = new WrapPanel();
        buttons.Children.Add(captureKey);
        buttons.Children.Add(Ui.Button(Tr("恢复默认", "Restore default"), () => { draft = Hotkey.Default; keyLabel.Text = draft.Label; }));
        box.Children.Add(buttons);
        var enabled = new CheckBox { Content = Tr("启用全局快捷键", "Enable global shortcut"), IsChecked = draft.Enabled, Margin = new Thickness(0, 12, 0, 6) };
        var login = new CheckBox { Content = Tr("登录 Windows 时启动快捷键", "Enable shortcut at sign-in"), IsChecked = owner.Preferences.StartWithWindows };
        box.Children.Add(enabled);
        box.Children.Add(login);
        Ui.Hint(box, Tr("登录后速纪留在系统托盘，按键时才开启录音。", "MicWink stays in the tray after sign-in. Recording starts only when you press the shortcut."));
        var status = Ui.Text("", 12, Ui.Accent);
        box.Children.Add(Ui.Button(Tr("保存快捷键", "Save shortcut"), () => Guard(() =>
        {
            var shortcut = draft with { Enabled = enabled.IsChecked == true };
            owner.SavePreferences(owner.Preferences with
            {
                Shortcut = shortcut,
                StartWithWindows = shortcut.Enabled && login.IsChecked == true
            });
            login.IsChecked = owner.Preferences.StartWithWindows;
            status.Text = Tr("已保存", "Saved");
        }), true));
        box.Children.Add(status);
        body.Children.Add(Ui.Card(box));
    }

    private void Guard(Action action)
    {
        try { action(); }
        catch (Exception error) { MessageBox.Show(this, error.Message, Tr("速纪", "MicWink"), MessageBoxButton.OK, MessageBoxImage.Warning); }
    }
    private async Task GuardAsync(Func<Task> action)
    {
        try { await action(); }
        catch (Exception error) { if (IsVisible) MessageBox.Show(this, error.Message, Tr("速纪", "MicWink"), MessageBoxButton.OK, MessageBoxImage.Warning); }
    }
}

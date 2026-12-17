using System.Net;
using System.Net.Sockets;
using System.Text.Json;
using MicWink;

if (args.Length != 1) throw new ArgumentException("传入 Paraformer 模型所在目录。");
AppLanguage.Initialize("zh");
var temporary = Path.Combine(Path.GetTempPath(), "micwink-smoke-" + Guid.NewGuid());
Directory.CreateDirectory(temporary);
try
{
    var library = new Library(temporary);
    Check(library.Preferences() is { MinimumSeconds: 5, AutomaticMinutes: true }, "defaults");
    var key = new Hotkey(3, 0x52);
    library.Save(library.Preferences() with { Shortcut = key });
    Check(new Library(temporary).Preferences().Shortcut.Label == "Ctrl + Alt + R", "persist shortcut");

    var meeting = library.Create();
    File.Copy(Path.Combine(AppContext.BaseDirectory, "probe.wav"), library.Audio(meeting.Id));
    var text = Transcription.Run(library.Audio(meeting.Id), args[0], CancellationToken.None);
    Check(text.Contains("测试", StringComparison.Ordinal) && text.StartsWith("["), "offline Chinese transcript");
    Library.WriteText(library.Transcript(meeting.Id), text);
    library.Save(meeting = meeting with { State = MeetingState.Transcribed, Seconds = 3 });
    Console.WriteLine("PASS Paraformer: " + text);

    var markdown = "# 连接测试\n\n## 结论\n- 保留录音。\n<script>alert(1)</script>";
    var html = Report.Html(meeting, markdown);
    Check(html.Contains("id=\"topic-1\"") && html.Contains("&lt;script&gt;") && !html.Contains("<script>"), "safe HTML export");
    Library.WriteText(library.Report(meeting.Id), html);
    Check(library.List().Single().State == MeetingState.Transcribed && File.Exists(library.Report(meeting.Id)), "meeting archive");

    using var reserved = new TcpListener(IPAddress.Loopback, 0);
    reserved.Start();
    var address = $"http://127.0.0.1:{((IPEndPoint)reserved.LocalEndpoint).Port}/";
    reserved.Stop();
    using var server = new HttpListener();
    server.Prefixes.Add(address);
    server.Start();
    using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(15));
    const string sample = "# 星河\n星河上线，星河验收。\n## 星河上线\n- 核对星合项目。\n星河公园周五开放。";
    var draft = sample.Replace("星河上线，", "星禾上线，");
    const string changes = """[{"line":1,"from":"星河","to":"星禾"},{"line":2,"from":"星河","to":"星禾"},{"line":3,"from":"星河","to":"星禾"},{"line":4,"from":"星合","to":"星禾"}]""";
    var mock = Task.Run(async () =>
    {
        for (var step = 0; step < 4; step++)
        {
            var request = await server.GetContextAsync().WaitAsync(timeout.Token);
            using var json = await JsonDocument.ParseAsync(request.Request.InputStream, cancellationToken: timeout.Token);
            var prompt = json.RootElement.GetProperty("messages")[0].GetProperty("content").GetString()!;
            var output = step == 0 ? prompt.Split('\n').Last() : "# 连接测试\n\n## 概览\n已转写。";
            if (step == 2)
            {
                Check(prompt.Contains("星河上线，星河验收") && prompt.Contains("星禾上线，星河验收") &&
                    !prompt.Contains(text), "previous and current text only");
                output = changes;
            }
            if (step == 3)
            {
                Check(prompt.Contains("星禾上线，星河验收") && prompt.Contains("自定义提示词") && prompt.Contains(text),
                    "subsequent full generation uses past corrections");
                output = "# 星禾项目";
            }
            await JsonSerializer.SerializeAsync(request.Response.OutputStream,
                new { choices = new[] { new { message = new { content = output } } } }, cancellationToken: timeout.Token);
            request.Response.Close();
        }
    }, timeout.Token);
    var model = new ModelSettings("api", Endpoint: address, Name: "fixture");
    await MinutesService.TestAsync(model, "", timeout.Token);
    var minutes = await MinutesService.GenerateAsync(model, "", text, "", timeout.Token);
    Check(minutes.StartsWith("# 连接测试"), "model request and minutes");
    var id = meeting.Id;
    library.PublishMinutes(meeting, "", sample, new());
    var partial = sample.Replace("星河上线，", "星和上线，");
    library.PublishMinutes(meeting, sample, partial, new MinutesRevision().Edited(sample, partial));
    library.PublishMinutes(meeting, partial, draft, library.Revision(id, partial).Edited(partial, draft));
    var revision = new Library(temporary).Revision(id, draft);
    Check(revision.Baseline == sample && library.Revision(Guid.NewGuid(), draft).Baseline == null, "persist and isolate corrections");
    foreach (var invalid in new[] {
        """[{"line":2,"from":"星禾","to":"星河"}]""", "invalid", "null",
        """[{"line":3,"from":"山河","to":"星禾"}]""",
        """[{"line":1,"from":"星河","to":"甲"},{"line":1,"from":"星河","to":"乙"}]"""
    })
    {
        bool refused = false;
        try { await revision.SyncAsync(draft, _ => Task.FromResult(invalid)); }
        catch (InvalidOperationException) { refused = true; }
        Check(refused && library.CurrentMinutes(id) == draft, "invalid changes leave the draft intact");
    }
    var (synced, state) = await MinutesService.RegenerateAsync(model, "", text, "", draft, revision, timeout.Token);
    Check(synced == "# 星禾\n星禾上线，星禾验收。\n## 星禾上线\n- 核对星禾项目。\n星河公园周五开放。", "same line, homophone, same name");
    library.PublishMinutes(meeting, draft, synced, state);
    Check(File.ReadAllText(library.Report(id)).Contains("核对星禾项目") && File.ReadAllText(library.Transcript(id)) == text, "sync HTML, preserve transcript");
    var reloaded = new Library(temporary).Revision(id, synced);
    Check(reloaded.Undo?.Count == 4 && reloaded.Baseline is null, "count and undo persisted");
    var full = await MinutesService.RegenerateAsync(model, "", text, "自定义提示词", synced, reloaded, timeout.Token);
    Check(full.Text == "# 星禾项目" && full.State.Restore().Text == synced, "full regeneration keeps corrections and undo");
    await mock;
    var (old, restored) = reloaded.Restore();
    library.PublishMinutes(meeting, synced, old, restored);
    Check(old == draft && restored.Baseline == sample && restored.History.Length == 0, "restore manual version");
    try { library.PublishMinutes(meeting, synced, "stale", reloaded); }
    catch (InvalidOperationException) { }
    Check(library.CurrentMinutes(id) == draft, "stale writes blocked");
    var extra = string.Concat(Enumerable.Repeat("\n本段保持不变。", 1300));
    int batches = 0;
    var longRevision = new MinutesRevision().Edited(sample + extra, draft + extra);
    try
    {
        await longRevision.SyncAsync(draft + extra, prompt =>
        {
            Check(prompt.Contains("星禾上线"), "corrections in every batch");
            return Task.FromResult(++batches == 1 ? changes : "invalid");
        });
        throw new Exception("Expected refusal");
    }
    catch (InvalidOperationException) { Check(batches > 1 && longRevision.Undo == null, "long documents fail atomically"); }
    Console.WriteLine("PASS edit, retry, correction-aware regeneration, same-name context, undo, sync HTML and stale writes");
    Check(!AppLanguage.UsesEnglish("system", new System.Globalization.CultureInfo("zh-TW")), "Chinese system locale");
    Check(AppLanguage.UsesEnglish("system", new System.Globalization.CultureInfo("en-US")), "English system locale");
    library.Save(library.Preferences() with { InterfaceLanguage = "en", Prompt = "保留原文" });
    var settings = new Library(temporary).Preferences();
    AppLanguage.Initialize(settings.InterfaceLanguage);
    Check(settings.Prompt == "保留原文" && MinutesService.DefaultPrompt.Contains("in English"), "language and custom prompt");
    var english = Report.Html(meeting, "# Spring market\n## Plan\n- 原文");
    Check(english.Contains("lang=\"en\"") && english.Contains("Outline") && english.Contains("原文"), "English report");
    Check(meeting.Title.StartsWith("Meeting") && meeting.StateText == "Transcribed", "English interface");
    Check(File.ReadAllText(library.Transcript(id)) == text, "language switch preserves history");
    Console.WriteLine("PASS English and Chinese, saved language and preserved history");
    library.Remove(meeting.Id);
    Check(!library.List().Any(), "hide deleted meeting from history");
    Console.WriteLine("PASS preferences, archive, model connection, minutes and safe HTML");
}
finally { Directory.Delete(temporary, recursive: true); }

static void Check(bool condition, string description)
{
    if (!condition) throw new InvalidOperationException("Failed: " + description);
}

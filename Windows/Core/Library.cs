using static MicWink.AppLanguage;
using System.Text.Json;

namespace MicWink;

public record Hotkey(uint Modifiers = 1, uint Key = 0x52, bool Enabled = true)
{
    public static Hotkey Default { get; } = new();
    public string Label
    {
        get
        {
            var names = new List<string>();
            if ((Modifiers & 2) != 0) names.Add("Ctrl");
            if ((Modifiers & 1) != 0) names.Add("Alt");
            if ((Modifiers & 4) != 0) names.Add("Shift");
            if ((Modifiers & 8) != 0) names.Add("Win");
            names.Add(Key switch
            {
                >= 0x30 and <= 0x5A => ((char)Key).ToString(),
                >= 0x70 and <= 0x87 => $"F{Key - 0x6F}",
                0x20 => Tr("空格", "Space"), 0x25 => "←", 0x26 => "↑", 0x27 => "→", 0x28 => "↓",
                _ => Tr($"键 {Key}", $"Key {Key}")
            });
            return string.Join(" + ", names);
        }
    }
}

public record ModelSettings(string Mode = "none", string Executable = "", string Arguments = "[]",
    string Endpoint = "", string Name = "")
{
    public bool IsConfigured => Mode switch
    {
        "cli" => !string.IsNullOrWhiteSpace(Executable),
        "api" => !string.IsNullOrWhiteSpace(Endpoint) && !string.IsNullOrWhiteSpace(Name),
        _ => false
    };
}

public record Preferences
{
    public string InterfaceLanguage { get; init; } = "system";
    public int MinimumSeconds { get; init; } = 5;
    public bool AutomaticMinutes { get; init; } = true;
    public bool Notifications { get; init; } = true;
    public bool StartWithWindows { get; init; }
    public Hotkey Shortcut { get; init; } = new();
    public ModelSettings Model { get; init; } = new();
    public string ProtectedApiKey { get; init; } = "";
    public string Prompt { get; init; } = "";
}

public enum MeetingState { Recording, Saved, Processing, Transcribed, Completed }

public record Meeting(Guid Id, DateTimeOffset Started, double Seconds = 0,
    MeetingState State = MeetingState.Recording, DateTimeOffset? AutoAfter = null, string Error = "")
{
    public string Title => Tr($"会议 · {Started.ToLocalTime():M月d日 HH:mm}", $"Meeting · {Started.ToLocalTime().ToString("MMM d HH:mm", System.Globalization.CultureInfo.InvariantCulture)}");
    public string StateText => State switch
    {
        MeetingState.Recording => Tr("录音中", "Recording"),
        MeetingState.Processing => Tr("处理中", "Processing"),
        MeetingState.Transcribed => Tr("已转写", "Transcribed"),
        MeetingState.Completed => Tr("纪要已完成", "Minutes ready"),
        _ when AutoAfter.HasValue => Tr("等待自动处理", "Queued"),
        _ => Tr("待转写", "Ready to transcribe")
    };
}

public sealed class Library
{
    private static readonly JsonSerializerOptions Json = new() { WriteIndented = true };
    public string Root { get; }
    public Library(string root) => Root = root;
    private string Meetings => Path.Combine(Root, "Meetings");
    public string Folder(Guid id) => Path.Combine(Meetings, id.ToString("D"));
    public string Audio(Guid id) => Path.Combine(Folder(id), "recording.wav");
    public string Transcript(Guid id) => Path.Combine(Folder(id), "transcript.txt");
    public string Minutes(Guid id) => Path.Combine(Folder(id), "minutes.md");
    public string Report(Guid id) => Path.Combine(Folder(id), "minutes.html");
    private string Revisions(Guid id) => Path.Combine(Folder(id), "minutes-edits.json");

    public MinutesRevision Revision(Guid id, string saved)
    {
        var state = Read<MinutesRevision>(Revisions(id)) ?? new();
        return state.Matches(saved) ? state : new();
    }

    public string CurrentMinutes(Guid id) => File.Exists(Minutes(id)) ? File.ReadAllText(Minutes(id)) : "";

    public void PublishMinutes(Meeting meeting, string original, string text, MinutesRevision revision)
    {
        var id = meeting.Id;
        if (string.IsNullOrWhiteSpace(text)) throw new InvalidOperationException(Tr("请填写纪要内容。", "Enter some minutes first."));
        if (Find(id) == null || CurrentMinutes(id) != original)
            throw new InvalidOperationException(Tr("纪要已更新，请先复制修改，再打开最新版本。", "Minutes have changed. Copy your edits and open the latest version."));
        var files = new (string Path, string Content)[]
        {
            (Report(id), MicWink.Report.Html(meeting, text)),
            (Revisions(id), JsonSerializer.Serialize(revision.ForText(text), Json)),
            (Minutes(id), text)
        };
        var backups = files.Select(f => File.Exists(f.Path) ? File.ReadAllText(f.Path) : null).ToArray();
        int published = 0;
        try
        {
            foreach (var file in files)
            {
                WriteText(file.Path, file.Content);
                published++;
            }
            Save(meeting with { State = MeetingState.Completed, AutoAfter = null, Error = "" });
        }
        catch
        {
            while (published > 0)
            {
                int index = --published;
                if (backups[index] is string old) WriteText(files[index].Path, old);
                else File.Delete(files[index].Path);
            }
            throw;
        }
    }

    private string Metadata(Guid id) => Path.Combine(Folder(id), "meeting.json");
    private string Settings => Path.Combine(Root, "settings.json");

    public Preferences Preferences() => Read<Preferences>(Settings) ?? new();
    public void Save(Preferences settings) => Write(Settings, settings);
    public Meeting? Find(Guid id) => Read<Meeting>(Metadata(id));

    public Meeting Create()
    {
        var meeting = new Meeting(Guid.NewGuid(), DateTimeOffset.Now);
        Save(meeting);
        return meeting;
    }

    public void Save(Meeting meeting) => Write(Metadata(meeting.Id), meeting);
    public IEnumerable<Meeting> List()
    {
        if (!Directory.Exists(Meetings)) return [];
        return Directory.EnumerateDirectories(Meetings)
            .Select(p => Guid.TryParse(Path.GetFileName(p), out var id) ? Find(id) : null)
            .OfType<Meeting>().OrderByDescending(item => item.Started).ToArray();
    }

    public void Remove(Guid id)
    {
        var trash = Path.Combine(Root, "Deleted");
        Directory.CreateDirectory(trash);
        Directory.Move(Folder(id), Path.Combine(trash, id.ToString("D")));
    }

    private static T? Read<T>(string path) where T : class
    {
        try { return JsonSerializer.Deserialize<T>(File.ReadAllText(path), Json); }
        catch (FileNotFoundException) { return null; }
        catch (DirectoryNotFoundException) { return null; }
    }

    private static void Write<T>(string path, T value) => WriteText(path, JsonSerializer.Serialize(value, Json));

    public static void WriteText(string path, string value)
    {
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        var temporary = path + "." + Guid.NewGuid().ToString("N") + ".tmp";
        try
        {
            File.WriteAllText(temporary, value);
            File.Move(temporary, path, true);
        }
        finally { File.Delete(temporary); }
    }
}

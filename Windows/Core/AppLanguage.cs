using System.Globalization;

namespace MicWink;

/// Resolve the interface once per launch so the window, tray and background jobs agree.
public static class AppLanguage
{
    public static bool English { get; private set; } = UsesEnglish("system", CultureInfo.CurrentUICulture);

    public static bool UsesEnglish(string? choice, CultureInfo ui) => choice switch
    {
        "en" => true,
        "zh" => false,
        _ => ui.TwoLetterISOLanguageName != "zh"
    };

    public static void Initialize(string? choice) => English = UsesEnglish(choice, CultureInfo.CurrentUICulture);
    public static string Tr(string chinese, string english) => English ? english : chinese;
}

using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Imaging;

namespace MicWink;

internal static class Ui
{
    public static readonly Brush Ink = Brush("#202849");
    public static readonly Brush Muted = Brush("#4A5677");
    public static readonly Brush Accent = Brush("#454F96");
    public static readonly Brush Paper = Brush("#EAF1FB");
    public static readonly Brush Glass = Brush("#AFFFFFFF");
    public static readonly Brush Stroke = Brush("#D5FFFFFF");
    public static readonly FontFamily Font = new(AppLanguage.Tr("Microsoft YaHei UI, Segoe UI", "Segoe UI, Microsoft YaHei UI"));

    public static Brush Brush(string color) => new SolidColorBrush((Color)ColorConverter.ConvertFromString(color));
    public static BitmapImage Asset(string name) => new(new Uri($"pack://application:,,,/Assets/{name}", UriKind.Absolute));
    public static TextBlock Text(string value, double size = 14, Brush? color = null) => new()
    {
        Text = value, FontSize = size, Foreground = color ?? Ink, TextWrapping = TextWrapping.Wrap,
        VerticalAlignment = VerticalAlignment.Center
    };

    public static Button Button(string title, Action click, bool primary = false)
    {
        var button = new Button
        {
            Content = title, Foreground = primary ? Brushes.White : Ink,
            Background = primary ? Accent : Glass, BorderBrush = Stroke,
            BorderThickness = new Thickness(1), Padding = new Thickness(12, 7, 12, 7),
            MinHeight = 33, Margin = new Thickness(0, 3, 8, 3), Cursor = System.Windows.Input.Cursors.Hand
        };
        button.Click += (_, _) => click();
        return button;
    }

    public static Border Card(UIElement child, double padding = 18) => new()
    {
        Background = Glass, BorderBrush = Stroke, BorderThickness = new Thickness(1),
        CornerRadius = new CornerRadius(14), Padding = new Thickness(padding), Child = child
    };

    public static TextBox Field(string value = "", bool multiline = false) => new()
    {
        Text = value, Padding = new Thickness(9, 6, 9, 6), MinHeight = 32,
        Foreground = Ink, Background = Brushes.White, BorderBrush = Brush("#C2CCEA"),
        AcceptsReturn = multiline, TextWrapping = multiline ? TextWrapping.Wrap : TextWrapping.NoWrap,
        VerticalScrollBarVisibility = multiline ? ScrollBarVisibility.Auto : ScrollBarVisibility.Hidden
    };

    public static void Label(StackPanel panel, string title, FrameworkElement field)
    {
        var label = new Label { Content = title, Target = field, Padding = new Thickness(0),
            Margin = new Thickness(0, 10, 0, 5), Foreground = Ink, FontWeight = FontWeights.SemiBold };
        panel.Children.Add(label);
        panel.Children.Add(field);
    }

    public static void Hint(StackPanel panel, string message)
    {
        var text = Text(message, 12, Muted);
        text.Margin = new Thickness(0, 5, 0, 4);
        panel.Children.Add(text);
    }
}

using static MicWink.AppLanguage;
using System.Net;
using System.Text;

namespace MicWink;

public static class Report
{
    public static string Html(Meeting meeting, string minutes)
    {
        var rows = minutes.Replace("\r\n", "\n").Split('\n');
        var first = Array.FindIndex(rows, row => !string.IsNullOrWhiteSpace(row));
        var title = first >= 0 && rows[first].StartsWith("# ", StringComparison.Ordinal)
            ? rows[first][2..].Trim() : meeting.Title;
        var outline = new StringBuilder();
        var content = new StringBuilder();
        int topic = 0;
        bool list = false;
        for (int i = 0; i < rows.Length; i++)
        {
            var line = rows[i].Trim();
            if (i == first && line.StartsWith("# ", StringComparison.Ordinal)) continue;
            var bullet = line.StartsWith("- ", StringComparison.Ordinal) || line.StartsWith("* ", StringComparison.Ordinal);
            if (list && !bullet) { content.AppendLine("</ul>"); list = false; }
            if (bullet)
            {
                if (!list) { content.AppendLine("<ul>"); list = true; }
                content.AppendLine($"<li>{Encode(line[2..])}</li>");
            }
            else if (line.StartsWith("## ", StringComparison.Ordinal))
            {
                var heading = Encode(line[3..]);
                outline.AppendLine($"<li><a href=\"#topic-{++topic}\">{heading}</a></li>");
                content.AppendLine($"<h2 id=\"topic-{topic}\">{heading}</h2>");
            }
            else if (line.StartsWith("### ", StringComparison.Ordinal)) content.AppendLine($"<h3>{Encode(line[4..])}</h3>");
            else if (line.Length > 0) content.AppendLine($"<p>{Encode(line)}</p>");
        }
        if (list) content.AppendLine("</ul>");
        var navigation = topic > 0 ? Tr($"<nav><strong>会议大纲</strong><ol>{outline}</ol></nav>", $"<nav><strong>Outline</strong><ol>{outline}</ol></nav>") : "";
        return $$"""
            <!doctype html><html lang="{{Tr("zh-CN", "en")}}"><meta charset="utf-8">
            <meta name="viewport" content="width=device-width,initial-scale=1">
            <title>{{Encode(title)}}</title>
            <style>
            *{box-sizing:border-box}body{margin:0;background:#f2f5fb;color:#202838;font:16px/1.75 'Microsoft YaHei UI',system-ui,sans-serif}
            main{max-width:920px;margin:32px auto;background:#fff;border-radius:18px;overflow:hidden}
            header{padding:44px clamp(22px,5vw,64px);background:linear-gradient(125deg,#e5f4fb,#e1e0fa 76%);color:#252c52}
            header small{letter-spacing:.12em;color:#4f5a85}h1{font-size:clamp(28px,5vw,44px);line-height:1.25;margin:.55em 0}
            header p{margin:0;color:#465476}article,nav{padding:20px clamp(22px,5vw,64px)}
            nav{background:#f6f8ff;border-bottom:1px solid #e7eaf3}nav ol{margin:6px 0}a{color:#424e92}
            h2{padding-bottom:8px;border-bottom:1px solid #e3e8f3;color:#28366b;break-after:avoid;margin-top:1.7em}
            h3{color:#364675;break-after:avoid}ul{padding-left:1.45em}li{padding:.18em 0}
            @page{margin:16mm}@media print{body{background:white;font-size:11pt}main{margin:0;border-radius:0}
            header,article,nav{padding:12pt 0}header,nav{background:white}a{color:inherit}h1{font-size:26pt}p,li{orphans:2;widows:2} }
            </style>
            <main><header><small>{{Tr("速纪　/　会议纪要", "MicWink / Meeting minutes")}}</small><h1>{{Encode(title)}}</h1>
            <p>{{meeting.Started.ToLocalTime():yyyy-MM-dd HH:mm}}　·　{{Math.Round(meeting.Seconds / 60, 1)}} {{Tr("分钟", "min")}}</p></header>
            {{navigation}}<article>{{content}}</article></main></html>
            """;
    }

    private static string Encode(string text) => WebUtility.HtmlEncode(text);
}

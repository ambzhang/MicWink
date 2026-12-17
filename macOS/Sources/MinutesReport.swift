import Foundation

/// Model output is text. Only this renderer supplies HTML tags, styles and fragment IDs.
struct MinutesReport {
    struct Section {
        let title: String
        let time: String
        var lines: [String]
    }
    let title: String
    let body: String
    let markdown: String

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }
    private static func inline(_ text: String) -> String {
        escape(text).replacingOccurrences(of: #"\*\*([^*\n]+)\*\*"#, with: "<strong>$1</strong>", options: .regularExpression)
    }

    private static let bullet = try! NSRegularExpression(pattern: #"^(\s*)([-*•]|\d+[.)、])\s+(.+)$"#)
    private static let transcriptTime = try! NSRegularExpression(pattern: #"(?m)^\[(\d{2,}:[0-5]\d)\]"#)
    private static let headingTime = try! NSRegularExpression(pattern: #"^\[(\d{2,}:[0-5]\d)(?:\s*[-–—]\s*(\d{2,}:[0-5]\d))?\]\s*"#)
    private static let actionTitles: Set<String> = ["行动项", "待办", "待办事项", "后续安排", "下一步", "跟进事项", "action items", "actions", "next steps", "follow-up", "follow-ups"]
    private static func isActionHeading(_ title: String) -> Bool {
        actionTitles.contains(title.trimmingCharacters(in: CharacterSet(charactersIn: " ：:")).lowercased())
    }

    private static let legacyLabels: Set<String> = ["摘要","会议摘要","会议概览","已定事项","关键决策","待办","待办事项","行动项","待确认","待确认事项","后续安排","会议结论","讨论要点","Overview","Summary","Decisions","Action items","Next steps","Open questions"]
    private static func sectionHeading(_ line: String, prefix: String) -> String? {
        if line.hasPrefix(prefix) { return String(line.dropFirst(prefix.count)).clean }
        let label = line.trimmingCharacters(in: CharacterSet(charactersIn: "*：: "))
        return legacyLabels.contains(label) ? label : nil
    }
    private static func blocks(_ lines: [String]) -> String {
        var html = "", groups = [(indent: Int, tag: String)](), paragraph = [String]()
        func closeLists() {
            while let group = groups.popLast() { html += "</li></" + group.tag + ">" }
        }
        func closeParagraph() {
            if !paragraph.isEmpty { html += "<p>" + paragraph.map(inline).joined(separator:"<br>") + "</p>"; paragraph.removeAll() }
        }
        var i = 0
        while i < lines.count {
            let raw = lines[i], line = raw.clean
            i += 1
            if line.isEmpty { closeParagraph(); closeLists(); continue }
            if let match = bullet.firstMatch(in:raw, range:NSRange(raw.startIndex...,in:raw)) {
                closeParagraph()
                let str = raw as NSString
                let indent = str.substring(with:match.range(at:1)).replacingOccurrences(of:"\t",with:"    ").count
                let marker = str.substring(with:match.range(at:2)), tag = marker.first?.isNumber == true ? "ol" : "ul"
                while let group = groups.last, group.indent > indent || (group.indent == indent && group.tag != tag) {
                    html += "</li></" + group.tag + ">"; groups.removeLast()
                }
                if groups.last?.indent == indent { html += "</li><li>" }
                else { html += "<" + tag + "><li>"; groups.append((indent,tag)) }
                html += inline(str.substring(with:match.range(at:3)))
                continue
            }
            closeLists()
            if line.hasPrefix("|"), i < lines.count, lines[i].range(of:#"^\s*\|?\s*:?-{3,}:?\s*(?:\|\s*:?-{3,}:?\s*)+\|?\s*$"#, options:.regularExpression) != nil {
                closeParagraph()
                func cells(_ row:String, tag:String) -> String {
                    row.clean.trimmingCharacters(in:CharacterSet(charactersIn:"|")).components(separatedBy:"|").map {
                        "<" + tag + ">" + inline($0.clean) + "</" + tag + ">"
                    }.joined()
                }
                html += "<div class=\"mr-table\"><table><thead><tr>" + cells(line,tag:"th") + "</tr></thead><tbody>"
                i += 1
                while i < lines.count, lines[i].clean.hasPrefix("|") {
                    html += "<tr>" + cells(lines[i],tag:"td") + "</tr>"; i += 1
                }
                html += "</tbody></table></div>"
            } else if line.hasPrefix("### ") || line.hasPrefix("#### ") {
                closeParagraph()
                let title = String(line.drop(while:{$0 == "#"})).clean
                html += (isActionHeading(title) ? "<h3 class=\"mr-action-heading\">" : "<h3>") + inline(title) + "</h3>"
            } else if line.hasPrefix(">") {
                closeParagraph(); html += "<blockquote>" + inline(String(line.dropFirst()).clean) + "</blockquote>"
            } else { paragraph.append(line) }
        }
        closeParagraph(); closeLists()
        return html
    }

    init(minutes: String, meta: Obj, transcript: String) {
        markdown = minutes
        var lines = minutes.components(separatedBy:.newlines)
        while lines.first?.clean.isEmpty == true { lines.removeFirst() }
        if lines.first?.clean.lowercased() == "```markdown" || lines.first?.clean.lowercased() == "```md" {
            lines.removeFirst()
            if let end = lines.lastIndex(where:{ !$0.clean.isEmpty }), lines[end].clean == "```" { lines.remove(at:end) }
        }
        let first = lines.first?.clean ?? ""
        title = first.hasPrefix("# ") ? String(first.dropFirst(2)).clean : (displayMeetingTitle(meta) ?? L("会议纪要", "Minutes"))
        if first.hasPrefix("# ") { lines.removeFirst() }
        let times = Set(Self.transcriptTime.matches(in:transcript, range:NSRange(transcript.startIndex...,in:transcript)).map {
            (transcript as NSString).substring(with:$0.range(at:1))
        })
        var intro = [String](), sections = [Section](), tags = [String]()
        // Older summaries commonly started their outline at ###.
        let prefix = ["# ","## ","### ","#### "].first { marker in lines.contains { $0.clean.hasPrefix(marker) } } ?? "## "
        for raw in lines {
            let line = raw.clean
            if let heading = Self.sectionHeading(line,prefix:prefix) {
                var topic = heading, time = ""
                let ns = heading as NSString
                if let m = Self.headingTime.firstMatch(in:heading,range:NSRange(location:0,length:ns.length)) {
                    let start = ns.substring(with:m.range(at:1))
                    let end = m.range(at:2).location == NSNotFound ? nil : ns.substring(with:m.range(at:2))
                    if times.contains(start) {
                        time = start
                        if let end, times.contains(end), end.compare(start,options:.numeric) == .orderedDescending { time += " – " + end }
                    }
                    topic = ns.substring(from:NSMaxRange(m.range))
                }
                sections.append(Section(title:topic.isEmpty ? heading : topic,time:time,lines:[]))
            } else if sections.isEmpty, tags.isEmpty, line.hasPrefix("标签：") || line.lowercased().hasPrefix("tags:") {
                tags = line.dropFirst(line.hasPrefix("标签：") ? 3 : 5).components(separatedBy:CharacterSet(charactersIn:"、，,")).map(\.clean).filter{!$0.isEmpty}
            } else if sections.isEmpty { intro.append(raw) }
            else { sections[sections.count-1].lines.append(raw) }
        }
        let esc = Self.escape
        var facts = [String]()
        if let time = meta["time"] as? Double {
            let f=DateFormatter(); f.locale=AppLanguage.locale; f.dateFormat=L("yyyy 年 M 月 d 日 · HH:mm", "MMM d, yyyy · HH:mm")
            facts.append(f.string(from:Date(timeIntervalSince1970:time)))
        }
        if let duration = meta["duration"] as? Double, duration.isFinite, duration >= 1, duration < 1e9 {
            let n=Int(duration), seconds=n%60
            if AppLanguage.english {
                facts.append("Duration " + [n >= 60 ? "\(n/60) min" : nil, seconds > 0 ? "\(seconds) s" : nil].compactMap { $0 }.joined(separator: " "))
            } else {
                facts.append("录音 " + (n>=60 ? "\(n/60) 分钟" : "") + (seconds>0 ? "\(n>=60 ? " " : "")\(seconds) 秒" : ""))
            }
        }
        var html = "<div class=\"minute-report\"><div class=\"mr-cover\"><div class=\"mr-kicker\">\(L("速纪","MicWink")) <span>/</span> \(L("会议纪要","Meeting minutes"))</div><h1>" + esc(title) + "</h1>"
        if !facts.isEmpty { html += "<div class=\"mr-meta\">" + facts.map { "<span>" + esc($0) + "</span>" }.joined() + "</div>" }
        if !tags.isEmpty { html += "<div class=\"mr-tags\">" + tags.map{"<span>"+esc($0)+"</span>"}.joined() + "</div>" }
        html += "</div>"
        let introHTML = Self.blocks(intro)
        if !introHTML.isEmpty { html += "<div class=\"mr-intro\"><h2>\(L("会议概览","Overview"))</h2>" + introHTML + "</div>" }
        if !sections.isEmpty {
            let countLabel = L("\(sections.count) 个章节", sections.count == 1 ? "1 section" : "\(sections.count) sections")
            html += "<div class=\"mr-outline\" role=\"navigation\" aria-label=\"\(L("纪要大纲","Minutes outline"))\"><div class=\"mr-outline-title\"><h2>\(L("大纲","Outline"))</h2><span>\(countLabel)</span></div><ol>"
            for (i,section) in sections.enumerated() {
                let lead = section.lines.first(where:{ !$0.clean.isEmpty })?.clean ?? ""
                let prose = !lead.isEmpty && !lead.hasPrefix("#") && !lead.hasPrefix(">") && !lead.hasPrefix("|") && Self.bullet.firstMatch(in:lead,range:NSRange(lead.startIndex...,in:lead)) == nil
                let synopsis = prose ? "<em>" + Self.inline(String(lead.prefix(80))) + (lead.count>80 ? "…" : "") + "</em>" : ""
                html += "<li><a href=\"#mr-topic-\(i+1)\"><b>\(String(format:"%02d",i+1))</b><span>"+esc(section.title)+synopsis+"</span><small>"+esc(section.time)+"</small></a></li>"
            }
            html += "</ol></div>"
        }
        for (i,section) in sections.enumerated() {
            let n = i+1
            let topicClass = Self.isActionHeading(section.title) ? "mr-topic mr-actions" : "mr-topic"
            html += "<section id=\"mr-topic-\(n)\" class=\"\(topicClass)\"><input type=\"checkbox\" class=\"mr-fold\" id=\"mr-fold-\(n)\" aria-label=\"\(L("收起 ","Collapse "))" + esc(section.title) + "\" aria-controls=\"mr-body-\(n)\"><h2><label for=\"mr-fold-\(n)\"><span class=\"mr-number\">\(String(format:"%02d",n))</span><span>" + esc(section.title) + "</span><i aria-hidden=\"true\"></i></label></h2>"
            if !section.time.isEmpty { html += "<div class=\"mr-time\">\(L("录音 ","Recording "))" + esc(section.time) + "</div>" }
            html += "<div class=\"mr-body\" id=\"mr-body-\(n)\">"+Self.blocks(section.lines)+"</div></section>"
        }
        body = html + "</div>"
    }

    func html(styles: String) -> String {
        """
        <!doctype html><html lang="\(L("zh-CN","en"))"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'"><title>\(Self.escape(title))</title><style>\(styles)</style></head><body class="mr-page">\(body)</body></html>
        """
    }
}

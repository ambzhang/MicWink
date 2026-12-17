import Cocoa
import WebKit
import UniformTypeIdentifiers

@MainActor
final class ReportPrinter: NSObject, WKNavigationDelegate {
    private let web: WKWebView
    private var loaded: CheckedContinuation<Void,Error>?

    override init() {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        web = WKWebView(frame:NSRect(x:0,y:0,width:680,height:900), configuration:config)
        super.init()
        web.navigationDelegate = self
    }
    func write(_ html:String, to target:URL) async throws {
        // Use the same print typography as a browser, then measure WebKit's laid-out text lines.
        let printHTML=html.replacingOccurrences(of:"@media print{",with:"@media all{",options:[],range:html.range(of:"<style>")!.upperBound..<html.range(of:"</style>")!.lowerBound)
        try await withCheckedThrowingContinuation { (continuation:CheckedContinuation<Void,Error>) in
            loaded = continuation
            web.loadHTMLString(printHTML,baseURL:nil)
        }
        let sheet=CGRect(x:0,y:0,width:595.28,height:841.89), margin:CGFloat=42
        let scale=(sheet.width-2*margin)/web.bounds.width
        let height=Int((sheet.height-2*margin)/scale)
        let geometry = """
        (() => {
          const root=document.querySelector('.minute-report'), lines=[];
          const walk=document.createTreeWalker(root,NodeFilter.SHOW_TEXT), range=document.createRange();
          while(walk.nextNode()){
            range.selectNodeContents(walk.currentNode);
            for(const r of range.getClientRects())if(r.height>0)lines.push([r.top,r.bottom]);
          }
          const blocks=Array.from(root.querySelectorAll('.mr-topic,h3,.mr-outline li,.mr-body>p,.mr-body li,tr'),el=>el.getBoundingClientRect().top);
          // Keep a heading with at least the first line that follows it.
          for(const el of root.querySelectorAll('h2,h3')){
            const r=el.getBoundingClientRect(), next=lines.find(line=>line[0]>=r.bottom);
            if(next)lines.push([r.top,next[1]]);
          }
          for(const el of root.querySelectorAll('.mr-body>ul,.mr-body>ol,tr,blockquote')){
            const r=el.getBoundingClientRect();
            if(r.height<=\(height)*.25)lines.push([r.top,r.bottom]);
          }
          lines.sort((a,b)=>b[0]-a[0]);
          const end=Math.ceil(root.getBoundingClientRect().bottom), cuts=[0];
          while(cuts[cuts.length-1]+\(height)<end){
            const start=cuts[cuts.length-1], limit=start+\(height);
            const candidates=blocks.filter(y=>y>=start+\(height)*.83 && y<=limit);
            let cut=Math.floor(candidates.length?Math.max(...candidates):limit);
            for(const [top,bottom] of lines){
              if(top<cut && cut<bottom && top>start+1)cut=Math.floor(top);
            }
            cuts.push(cut>start?cut:limit);
          }
          cuts.push(end);return cuts;
        })()
        """
        guard let cuts=try await web.evaluateJavaScript(geometry) as? [CGFloat],cuts.count>=2 else {throw Problem(L("无法读取纪要分页。", "Couldn’t read page breaks."))}
        let staging=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".pdf")
        defer { try? FileManager.default.removeItem(at:staging) }
        var media=sheet
        guard let context=CGContext(staging as CFURL,mediaBox:&media,nil) else {throw Problem(L("无法创建 PDF。", "Couldn’t create the PDF."))}
        for (index,pair) in zip(cuts,cuts.dropFirst()).enumerated() {
            let (top,bottom)=pair
            let slice=WKPDFConfiguration()
            slice.rect=CGRect(x:0,y:top,width:web.bounds.width,height:bottom-top)
            let data=try await web.pdf(configuration:slice)
            guard let provider=CGDataProvider(data:data as CFData),let doc=CGPDFDocument(provider),let page=doc.page(at:1) else {throw Problem(L("无法排版纪要页面。", "Couldn’t lay out the minutes."))}
            context.beginPDFPage(nil)
            let h=(bottom-top)*scale
            let box=CGRect(x:margin,y:sheet.height-margin-h,width:sheet.width-2*margin,height:h)
            context.saveGState()
            context.concatenate(page.getDrawingTransform(.mediaBox,rect:box,rotate:0,preserveAspectRatio:true))
            context.drawPDFPage(page)
            context.restoreGState()
            let footer=NSAttributedString(string:"\(index+1) / \(cuts.count-1)",attributes:[
                .font:NSFont.systemFont(ofSize:9), .foregroundColor:NSColor(calibratedWhite:0.36,alpha:1)])
            let footerLine=CTLineCreateWithAttributedString(footer)
            context.textMatrix = .identity
            context.textPosition=CGPoint(x:sheet.midX-CGFloat(CTLineGetTypographicBounds(footerLine,nil,nil,nil))/2,y:22)
            CTLineDraw(footerLine,context)
            context.endPDFPage()
        }
        context.closePDF()
        try Data(contentsOf:staging).write(to:target,options:.atomic)
    }
    func webView(_ webView:WKWebView,didFinish navigation:WKNavigation!) { loaded?.resume();loaded=nil }
    func webView(_ webView:WKWebView,didFail navigation:WKNavigation!,withError error:Error) { loaded?.resume(throwing:error);loaded=nil }
    func webView(_ webView:WKWebView,didFailProvisionalNavigation navigation:WKNavigation!,withError error:Error) { loaded?.resume(throwing:error);loaded=nil }
    func webViewWebContentProcessDidTerminate(_ webView:WKWebView) { loaded?.resume(throwing:Problem(L("排版进程已退出，请重试。", "The layout process stopped. Try again.")));loaded=nil }
}

extension Desktop {
    func reportStyles() throws -> String {
        try String(contentsOf:resource.appendingPathComponent("settings.report.css"),encoding:.utf8)
    }
    func writeMinutes(_ text: String, for id: String, metadata: Obj, transcript: String, revision: MinutesRevision, original: String) throws {
        let dir = try store.folder(id)
        let file = dir.appendingPathComponent("会议纪要.txt")
        let current = fm.fileExists(atPath:file.path) ? try String(contentsOf:file,encoding:.utf8) : ""
        guard current == original else { throw Problem(L("纪要已更新，请先打开最新版本。", "Minutes changed. Open the latest version.")) }
        let html = MinutesReport(minutes:text,meta:metadata,transcript:transcript).html(styles:try reportStyles())
        let files = [
            (dir.appendingPathComponent("会议纪要.html"), Data(html.utf8)),
            (MinutesRevision.url(dir), try revision.encoded(for:text)),
            (file, Data(text.utf8))
        ]
        let originals = try files.map { url, _ in fm.fileExists(atPath:url.path) ? try Data(contentsOf:url) : nil }
        var written = 0
        do {
            for (url,data) in files {
                try data.write(to:url,options:.atomic)
                written += 1
            }
            try store.set(id,["status":"纪要已生成","error":"","progress":""])
        } catch {
            for index in (0..<written).reversed() {
                let url = files[index].0
                if let data = originals[index] {
                    try? data.write(to:url,options:.atomic)
                } else {
                    try? fm.removeItem(at:url)
                }
            }
            throw error
        }
    }

    func saveEditedMinutes(_ text: String, original: String, for id: String) throws {
        guard !jobs.contains(id), current != id else { throw Problem(L("这场会议正在处理，完成后可以保存修改。", "Wait for processing to finish before saving edits.")) }
        guard !text.clean.isEmpty else { throw Problem(L("请填写会议纪要正文。", "Enter some minutes first.")) }
        let detail = try store.detail(id)
        guard let saved = detail["minutes"] as? String, !saved.clean.isEmpty else {
            throw Problem(L("请先生成这场会议的纪要。", "Generate minutes first."))
        }
        guard saved == original else {
            throw Problem(L("这场会议的纪要已更新。请先复制当前修改，取消编辑后再打开最新纪要。", "These minutes have changed. Copy your edits, cancel editing and open the latest version."))
        }
        if text != saved {
            var revision = try MinutesRevision.read(store.folder(id), saved:saved)
            revision.edited(from:saved, to:text)
            try writeMinutes(text, for:id, metadata:detail, transcript:detail["text"] as? String ?? "",
                             revision:revision, original:saved)
            notify()
        }
    }

    func undoRegeneration(_ id:String, original:String) throws {
        guard !jobs.contains(id), current != id else { throw Problem(L("请在当前处理完成后再撤销。", "Wait for processing to finish before undoing.")) }
        let detail = try store.detail(id)
        var revision = try MinutesRevision.read(store.folder(id), saved:original)
        let previous = try revision.restore()
        try writeMinutes(previous, for:id, metadata:detail, transcript:detail["text"] as? String ?? "",
                         revision:revision, original:original)
        notify()
    }

    func reportDetail(_ id:String) throws -> Obj {
        var d=try store.detail(id)
        d["hasRecording"]=try fm.isReadableFile(atPath:store.folder(id).appendingPathComponent("recording.caf").path)
        if let text=d["minutes"] as? String, !text.clean.isEmpty {
            let report=MinutesReport(minutes:text,meta:d,transcript:d["text"] as? String ?? "")
            d["reportBody"]=report.body
            if let revision = try? MinutesRevision.read(store.folder(id),saved:text) {
                d["syncPending"] = revision.baseline != nil
                if let undo = revision.undo {
                    d["canUndo"] = undo.count != 0
                    d["syncedCount"] = undo.count
                }
            }
        }
        return d
    }
    func exportMinutes(_ id:String, format:String) async throws -> Bool {
        guard let w=settingsWindow, w.attachedSheet==nil, ["html","pdf","md"].contains(format) else { throw Problem(L("请先完成当前窗口中的操作。", "Finish the current action first.")) }
        let d=try store.detail(id)
        guard let minutes=d["minutes"] as? String,!minutes.clean.isEmpty else { throw Problem(L("这场会议还没有纪要。", "No minutes for this meeting yet.")) }
        let report=MinutesReport(minutes:minutes,meta:d,transcript:d["text"] as? String ?? "")
        let panel=NSSavePanel()
        panel.allowedContentTypes=[format=="pdf" ? .pdf : format=="html" ? .html : UTType(filenameExtension:"md") ?? .plainText]
        panel.canCreateDirectories=true
        let name=report.title.components(separatedBy:CharacterSet(charactersIn:"/:\n\r")).joined(separator:" ").clean
        panel.nameFieldStringValue=String((name.isEmpty ? L("会议纪要", "Minutes") : name).prefix(60))+"."+format
        let url:URL?=await withCheckedContinuation{reply in
            panel.beginSheetModal(for:w){response in reply.resume(returning:response == .OK ? panel.url:nil)}
        }
        guard let url else {return false}
        switch format {
        case "md":try report.markdown.write(to:url,atomically:true,encoding:.utf8)
        case "html":try report.html(styles:reportStyles()).write(to:url,atomically:true,encoding:.utf8)
        default:try await ReportPrinter().write(report.html(styles:reportStyles()),to:url)
        }
        return true
    }
}

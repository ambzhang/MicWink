import Cocoa
import WebKit

extension Checks {
    /// Isolated history, synthetic audio and no sign-in, microphone, or login helper.
    /// Set MICWINK_SCREENSHOTS to a directory to also capture the test window.
    @MainActor static func checkEnglish(_ root: URL) async throws {
        try expect(AppLanguage.english && AppLanguage.usesEnglish("system", preferred:["en-GB"]), "English locale")
        try expect(!AppLanguage.usesEnglish("system", preferred:["zh-Hant-TW"]), "Chinese locale")
        try expect(!AppLanguage.usesEnglish("zh", preferred:["fr-FR"]), "manual override")
        try expect(defaultMinutesPrompt.contains("in English"), "English minutes prompt")
        try expect(currentMinutesPrompt("自定义提示词") == "自定义提示词", "keep custom instructions")
        let app = Desktop()
        app.store = try Store(root)
        app.vault = FixtureVault()
        app.requestMic = { false }
        try app.shortcuts.write(["enabled":false])
        _ = try app.save(["mode":"cli", "cliPath":"/bin/cat"], fromMinutes:true)
        let title = "Spring market planning"
        let transcript = "[00:00] Let’s plan for forty stalls.\n[04:20] We can move inside if it rains.\n[12:10] Send the map by Friday."
        let notes = """
        # Spring market planning
        Tags: Community, Events, Logistics

        The market will open with **40 stalls** on the riverside path. The community hall is reserved as a rain backup. The team will confirm the site on Friday.

        ## [00:00–04:20] Stall layout and access
        Keep the main path clear for visitors and deliveries.

        ### Site plan
        - Arrange **two rows of 20 stalls** with a wide central aisle.
        - Leave the entrance near the bridge open for deliveries until 9 am.
        - Place the information desk beside the bike racks so visitors can find it from either entrance.

        ## [04:20–12:10] Rain plan
        The community hall can accommodate all 40 stalls. A forecast check on Friday will determine whether to move indoors.

        ### Getting the word out
        - Publish the final location on the event page and at the entrance.
        - Include both layouts in the vendor guide.

        ## [12:10] Action items
        - Send the updated site map by Friday.
        - Confirm the venue before printing signs.
        """
        let report = MinutesReport(minutes:notes, meta:[:], transcript:transcript)
        let html = report.html(styles:"")
        try expect(html.contains("lang=\"en\"") && html.contains("Overview") && html.contains("04:20"), "English report")
        let now = Date().timeIntervalSince1970
        for (offset, name) in [title, "Volunteer orientation", "Winter workshop review"].enumerated() {
            let (id, audio) = try app.store.create()
            try makeCAF(Bundle.main.resourceURL!.appendingPathComponent("probe.wav"), audio)
            try app.store.set(id, ["title":name, "status":"纪要已生成", "duration":[948.0,1150.0,2113.0][offset],
                                   "time":now - [0.0, 91200.0, 170340.0][offset]])
            try transcript.write(to:audio.deletingLastPathComponent().appendingPathComponent("逐字稿.txt"), atomically:true, encoding:.utf8)
            try notes.write(to:audio.deletingLastPathComponent().appendingPathComponent("会议纪要.txt"), atomically:true, encoding:.utf8)
        }
        func wait(_ ms:UInt64) async throws { try await Task.sleep(nanoseconds:ms*1_000_000) }
        func capture(_ name:String) async throws {
            guard let path=ProcessInfo.processInfo.environment["MICWINK_SCREENSHOTS"] else { return }
            try await wait(950)
            let out = URL(fileURLWithPath:path, isDirectory:true)
            try directory(out)
            guard let image = CGWindowListCreateImage(.null, .optionIncludingWindow, CGWindowID(app.mainWindow.windowNumber), [.boundsIgnoreFraming, name.hasPrefix("record") ? .bestResolution : .nominalResolution]),
                  let data = NSBitmapImageRep(cgImage:image).representation(using:.png, properties:[:]) else {
                throw Problem("Could not capture the test window")
            }
            try data.write(to:out.appendingPathComponent(name+".png"))
        }
        app.applicationDidFinishLaunching(Notification(name:NSApplication.didFinishLaunchingNotification))
        defer { app.mainWindow.orderOut(nil) }
        _ = await app.shortcutStartup?.value
        app.panel.ink.shortcutLabel = "⌥R"
        try await capture("recorder")
        app.panel.ink.state(true)
        app.panel.ink.runStart -= 41
        app.panel.ink.target = 0.63
        try await capture("recording")
        app.panel.ink.state(false)
        app.showSettings()
        func ready(_ js:String) async throws {
            for _ in 0..<160 {
                if let web=app.settings, (try? await web.evaluateJavaScript(js) as? Bool) == true { return }
                try await wait(80)
            }
            throw Problem("English view timed out: " + js)
        }
        try await ready("document.querySelectorAll('.meeting').length===3 && document.documentElement.lang==='en-US'")
        try await wait(570)
        guard let web=app.settings else { throw Problem("Settings unavailable") }
        func checkLabels() async throws {
            let text = try await web.evaluateJavaScript("document.body.innerText") as? String ?? ""
            try expect(!text.isEmpty && text.range(of:"[一-龥]", options:.regularExpression) == nil, "Unexpected label: "+text.prefix(700))
            try expect(try await web.evaluateJavaScript("document.querySelector('main').scrollWidth<=document.querySelector('main').clientWidth+1") as? Bool == true, "Content overflow")
        }
        try await capture("history")
        try await checkLabels()
        _ = try await web.evaluateJavaScript("document.querySelector('.meeting').click();true")
        try await ready("document.querySelector('.mr-cover')?.innerText.includes('Spring market planning')===true")
        try await checkLabels()
        _ = try await web.evaluateJavaScript("document.querySelector('#reportActions').scrollIntoView({block:'start'});true")
        try await capture("minutes")
        _ = try await web.evaluateJavaScript("document.querySelector('#mr-topic-0, #mr-topic-1').scrollIntoView({block:'start'});true")
        try await capture("topic")
        for id in ["navC","navP","navK"] {
            _ = try await web.evaluateJavaScript("document.getElementById('"+id+"').click();true")
            try await wait(260)
            try await checkLabels()
        }
        app.mainWindow.orderOut(nil)
        let setup = Desktop()
        setup.store = try Store(root.appendingPathComponent("onboarding"))
        setup.vault = FixtureVault()
        setup.requestMic = { false }
        try setup.shortcuts.write(["enabled":false])
        setup.applicationDidFinishLaunching(Notification(name:NSApplication.didFinishLaunchingNotification))
        defer { setup.mainWindow.orderOut(nil) }
        for _ in 0..<120 {
            if let page=setup.settings,
               let text=try? await page.evaluateJavaScript("document.body.innerText") as? String,
               text.contains("Welcome to MicWink") && text.contains("Save & start") {
                try expect(text.range(of:"[一-龥]", options:.regularExpression) == nil, "Setup labels: "+text.prefix(400))
                print("PASS English setup, recorder, settings, history, prompts and rendered minutes")
                return
            }
            try await wait(75)
        }
        throw Problem("English onboarding timed out")
    }
}

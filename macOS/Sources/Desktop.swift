import ServiceManagement
import UserNotifications
import Cocoa
import AVFoundation
import WebKit
import CryptoKit

protocol CaptureSession:AnyObject {
 var delegate:AVAudioRecorderDelegate? {get set}
 var isMeteringEnabled:Bool {get set}
 var currentTime:TimeInterval {get}
 func prepareToRecord()->Bool
 func record()->Bool
 func stop()
 func updateMeters()
 func averagePower(forChannel channelNumber:Int)->Float
}
extension AVAudioRecorder:CaptureSession {}
@MainActor final class Desktop:NSObject, NSApplicationDelegate, NSWindowDelegate, WKNavigationDelegate, WKScriptMessageHandlerWithReply, AVAudioRecorderDelegate, AVAudioPlayerDelegate {
 var store:Store!;lazy var api=Providers();var vault=Vault(); lazy var shortcuts=Shortcuts(store);lazy var keyRecorder=ShortcutRecorder();var recovered=false, stopAfterStart=false, panel:Panel!
 private var modelTestResults = [String: Bool]()
 private var modelTestRequests = [String: UUID]()
 private var cliScan:Task<[DetectedCLI],Never>?
 private(set) var requiresModelSetup=false
 private var finishingModelSetup=false
 private static let modelSetupActions:Set<String> = ["config","detectedCLIs","cliSetupOptions","startCLISetup","choose","test","save","openModelGuide"]
 private func hasConfiguredMinutesModel(_ config:Obj)->Bool{
  let key=config["mode"] as? String=="cli" ? "cliPath" : "llmURL"
  return !(config[key] as? String ?? "").clean.isEmpty
 }
 var launchCLISetupTerminal: (URL) async throws -> Void = CLISetup.openTerminal
 func detectedCLIs(refresh:Bool=false) -> Task<[DetectedCLI],Never> {
  if !refresh, let cliScan { return cliScan }; let scan=Task.detached(priority:.utility){CLIDiscovery.current().candidates()}; cliScan=scan;return scan
 }
 private static let unavailableShortcutNotice=L("快捷键未启用，请到设置中查看", "Shortcut off. Check Settings.")
 var shortcutStartup:Task<Void,Never>?
 var mainWindow:NSWindow!,settings:WKWebView?
 var cards:CardHost!, settingsCard:SettingsCard?
 var settingsWindow:NSWindow? {settingsCard != nil && cards?.face === settingsCard ? mainWindow : nil}
 var requestMic:()async->Bool = { AVCaptureDevice.authorizationStatus(for:.audio) == .authorized ? true:await AVCaptureDevice.requestAccess(for:.audio) }
 var makeCapture:(URL,[String:Any])throws->CaptureSession = {try AVAudioRecorder(url:$0,settings:$1)}
 var rec:CaptureSession?,current:String?,asking=false,terminating=false,meter:Timer?
 private var activeFilterSeconds=0, captureBegan=TimeInterval.zero
 var closeAlert:GlassDialog?,trashAlert:GlassDialog?,cancelPendingStart=false
 var moveToTrash:(URL)throws->Void = {try fm.trashItem(at:$0,resultingItemURL:nil)}
 var mediaTask:Task<String,Error>?, mediaStatus:Obj=[:]
 var player:AVAudioPlayer?,playing:String?,jobs=Set<String>()
 var appName:String{L("速纪", "MicWink")}
 var localSpeech:LocalSpeech{LocalSpeech(store:store)}
 var installingModel: OfflineSpeechModel?; var modelBytesReceived: Int64 = 0
 var delayedMinutes:[String:Task<Void,Never>]=[:], pendingNotice:String?
 lazy var minutesAlerts=MinutesAlerts{[weak self] id in self?.openNotifiedMinutes(id)}
 var notifyMinutes:(String,Date) async throws ->Void=MinutesAlerts.post
 var noticePermission:(Bool) async ->String=MinutesAlerts.permission
 private func installLanguageMenu(_ menu: NSMenu) {
  let title = L("界面语言 / Language", "Language / 语言")
  let languages = NSMenu(title: title)
  for (id, label) in [("system", L("跟随系统", "System default")), ("zh", "简体中文"), ("en", "English")] {
   let item = languages.addItem(withTitle:label,action:#selector(chooseLanguage(_:)),keyEquivalent:"")
   item.representedObject = id
   item.target = self
   item.state = id == AppLanguage.selection ? .on : .off
  }
  menu.addItem(withTitle:title,action:nil,keyEquivalent:"").submenu = languages
 }
 @objc private func chooseLanguage(_ sender: NSMenuItem) {
  guard let choice = sender.representedObject as? String, choice != AppLanguage.selection else { return }
  UserDefaults.standard.set(choice, forKey: AppLanguage.key)
  sender.menu?.items.forEach { $0.state = $0 === sender ? .on : .off }
  if AppLanguage.usesEnglish(choice, preferred:Locale.preferredLanguages) != AppLanguage.english {
   warn(L("语言已保存。退出并重新打开速纪后生效。", "Language saved. Quit and reopen MicWink to apply it."))
  }
 }
 func applicationWillFinishLaunching(_ n:Notification){UNUserNotificationCenter.current().delegate=minutesAlerts}
 var resource:URL{Bundle.main.resourceURL!}
 func applicationDidFinishLaunching(_ n:Notification){do{if store==nil{store=try Store()}}catch{warn(error.localizedDescription);NSApp.terminate(nil);return}
 requiresModelSetup = !hasConfiguredMinutesModel((try? store.config()) ?? [:])
 NSApp.appearance=NSAppearance(named:.aqua);NSApp.setActivationPolicy(.regular);let bar=NSMenu();let top=bar.addItem(withTitle:appName,action:nil,keyEquivalent:"");let menu=NSMenu();menu.addItem(withTitle:L("设置…", "Settings…"),action:#selector(showSettings),keyEquivalent:",").target=self;installLanguageMenu(menu);menu.addItem(.separator());menu.addItem(withTitle:L("退出", "Quit ")+appName,action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q");top.submenu=menu
 let files=NSMenu(title:L("文件", "File"))
 files.addItem(withTitle:L("导入音视频…", "Import Audio or Video…"),action:#selector(importFromMenu),keyEquivalent:"o").target=self
 bar.addItem(withTitle:L("文件", "File"),action:nil,keyEquivalent:"").submenu=files
 let ed=bar.addItem(withTitle:L("编辑", "Edit"),action:nil,keyEquivalent:"");ed.submenu=NSMenu();for (name,sel,key) in [(L("剪切", "Cut"),"cut:","x"),(L("拷贝", "Copy"),"copy:","c"),(L("粘贴", "Paste"),"paste:","v"),(L("全选", "Select All"),"selectAll:","a")]{ed.submenu?.addItem(withTitle:name,action:Selector(sel),keyEquivalent:key)}
 let wins=NSMenu(title:L("窗口", "Window"));wins.addItem(withTitle:L("最小化", "Minimize"),action:#selector(NSWindow.performMiniaturize(_:)),keyEquivalent:"m");wins.addItem(withTitle:L("关闭窗口", "Close Window"),action:#selector(NSWindow.performClose(_:)),keyEquivalent:"w");let winItem=bar.addItem(withTitle:L("窗口", "Window"),action:nil,keyEquivalent:"");winItem.submenu=wins;NSApp.windowsMenu=wins;NSApp.mainMenu=bar
 let w=NSWindow(contentRect:NSRect(x:0,y:0,width:376,height:376),styleMask:[.titled,.closable,.miniaturizable,.fullSizeContentView],backing:.buffered,defer:false);mainWindow=w;w.title=appName;w.titlebarAppearsTransparent=true;w.titleVisibility = .hidden;w.isOpaque=false;w.backgroundColor = .clear;w.isReleasedWhenClosed=false;w.delegate=self
 panel=Panel(frame:NSRect(x:0,y:0,width:376,height:376))
 panel.ink.shortcutLabel=shortcuts.recorderLabel
 panel.ink.begin={ [weak self] in self?.startFromUI() };panel.ink.end={ [weak self] in self?.finishFromUI() };panel.ink.openSettings={ [weak self] in self?.showSettings() }
 cards=CardHost(frame:panel.frame);w.contentView=cards;cards.show(panel,forward:false,animate:false);w.center()
 if requiresModelSetup{showSettings()}else{w.makeKeyAndOrderFront(nil)}
 NSApp.activate(ignoringOtherApps:true)
 DistributedNotificationCenter.default().addObserver(self,selector:#selector(onHotKey),name:Notification.Name(shortcuts.helperID+".toggle"),object:nil)
 if !requiresModelSetup {
  if let id=pendingNotice{openNotifiedMinutes(id)}
  Task{@MainActor in self.resumeMinutes()}
 }
 onHotKey()
 _ = detectedCLIs();shortcutStartup=Task{@MainActor in
 do{
  try await shortcuts.activateForLaunch()
  panel.ink.shortcutLabel=shortcuts.recorderLabel
 }catch{
  shortcuts.activationError=error.localizedDescription
  panel.ink.shortcutLabel=nil
  if current==nil && !asking && !startScheduled{panel.ink.note(Self.unavailableShortcutNotice,until:6)}
 }
 }
 }
 func revealMain(){
 if requiresModelSetup{showSettings();return}
 if settingsWindow != nil && mainWindow.attachedSheet==nil{showRecorder()}
 if mainWindow.isMiniaturized{mainWindow.deminiaturize(nil)}
 mainWindow.makeKeyAndOrderFront(nil)
 }
 func applicationDidBecomeActive(_ notification: Notification) {
  settings?.evaluateJavaScript("window.refreshCLISetup?.()", completionHandler: nil)
  if !requiresModelSetup, settingsWindow != nil {
   settings?.evaluateJavaScript("window.refreshMinutesNoticeAction?.()", completionHandler:nil)
  }
 }
 func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool{if let id=pendingNotice{openNotifiedMinutes(id)}else if flag && settingsWindow != nil{mainWindow.makeKeyAndOrderFront(nil)}else{revealMain()};return true}
 func warn(_ detail:String){
  let parent=NSApp.keyWindow ?? mainWindow
  let dialog=GlassDialog(.notice,title:appName,detail:detail,actions:[L("好", "OK")],parent:parent)
  if let parent,parent.isVisible,parent.attachedSheet==nil {dialog.begin(on:parent){[dialog] _ in _ = dialog}}
  else {dialog.showModal()}
 }
 func chooseFile(title:String,prompt:String) async -> URL? {
  guard let parent=settingsWindow,parent.attachedSheet==nil else{return nil}
  let panel=NSOpenPanel();panel.appearance=parent.effectiveAppearance;panel.title=title;panel.prompt=prompt;panel.canChooseDirectories=false
  return await withCheckedContinuation{continuation in panel.beginSheetModal(for:parent){result in continuation.resume(returning:result == .OK ? panel.url : nil)}}
 }
 func web(_ page:String)->WKWebView{let c=WKWebViewConfiguration();c.websiteDataStore = .nonPersistent();c.userContentController.addScriptMessageHandler(self,contentWorld:.page,name:"native")
 if AppLanguage.english {
  c.userContentController.addUserScript(WKUserScript(source:"window.micwinkEnglish = true",injectionTime:.atDocumentStart,forMainFrameOnly:true))
 }
 if requiresModelSetup {
  c.userContentController.addUserScript(WKUserScript(source:"document.documentElement.classList.add('setup-mode')",injectionTime:.atDocumentStart,forMainFrameOnly:true))
 }
 let v=WKWebView(frame:.zero,configuration:c);v.navigationDelegate=self;v.setValue(false,forKey:"drawsBackground");v.loadFileURL(resource.appendingPathComponent(page+".html"),allowingReadAccessTo:resource);return v}
 func webView(_ webView:WKWebView,decidePolicyFor nav:WKNavigationAction,decisionHandler:@escaping(WKNavigationActionPolicy)->Void){let name="settings.html";let url=nav.request.url
 decisionHandler(url?.standardizedFileURL==resource.appendingPathComponent(name).standardizedFileURL && nav.targetFrame?.isMainFrame==true ? .allow:.cancel)}
 func webView(_ webView:WKWebView,didFinish navigation:WKNavigation!){
  guard webView===settings else{return}
  // Wait for a painted document before uncovering it on a cold first visit.
  webView.callAsyncJavaScript("await new Promise(done=>{requestAnimationFrame(()=>requestAnimationFrame(done));setTimeout(done,180)}); return true", arguments:[:],in:nil,in:.page) { [weak self, weak webView] _ in
   guard let self,let webView,webView===self.settings else{return}
   self.settingsCard?.contentReady();self.deliverNotice()
  }
 }
 @objc func showSettings(){
  guard mainWindow.attachedSheet==nil else{return}
  if settingsCard==nil{
   settingsCard=SettingsCard{[weak self] in self?.showRecorder()}
  }
  if mainWindow.isMiniaturized{mainWindow.deminiaturize(nil)}
  if let card=settingsCard{
   if card.modelSetup != requiresModelSetup {
    card.modelSetup=requiresModelSetup
    if !requiresModelSetup{settings?.evaluateJavaScript("window.finishModelSetup?.()",completionHandler:nil)}
   }
   cards.show(card,forward:true,animate:!requiresModelSetup)
   mainWindow.title=appName+(requiresModelSetup ? L(" · 初始配置", " · Setup") : L(" · 设置", " · Settings"))
  }
  if !mainWindow.isKeyWindow || !mainWindow.isVisible{mainWindow.makeKeyAndOrderFront(nil)}
  // Give AppKit a run-loop turn to commit the animation before starting WebKit.
  if settings==nil,let card=settingsCard{
   DispatchQueue.main.asyncAfter(deadline:.now()+0.016){[weak self,weak card] in
    guard let self,let card,self.settingsCard===card,self.settingsWindow != nil,self.settings==nil else{return}
    if !self.recovered{self.store.recover(except:self.jobs.union(self.current.map{[$0]} ?? []));self.recovered=true}
    let view=self.web("settings");self.settings=view;card.attach(view)
   }
  }
  notify()
 }
 func showRecorder(animate:Bool=true){
  guard !requiresModelSetup,settingsWindow != nil,mainWindow.attachedSheet==nil else{return}
  mainWindow.makeFirstResponder(nil);cards.show(panel,forward:false,animate:animate);mainWindow.title=appName
 }
 func notify(){if !requiresModelSetup,settingsWindow?.isVisible==true{settings?.evaluateJavaScript("window.refreshMeetings?.()",completionHandler:nil)}}
 func windowWillMiniaturize(_ n:Notification){if cards?.isTurning==true{cards.settle()}}
 func windowWillClose(_ n:Notification){
  guard let w=n.object as? NSWindow,w===mainWindow else{return}
  if requiresModelSetup{return}
  if let sheet=trashAlert?.window,w.attachedSheet===sheet{w.endSheet(sheet,returnCode:.cancel)}
  keyRecorder.finish(nil);cards.show(panel,forward:false,animate:false);w.title=appName
  settings?.configuration.userContentController.removeScriptMessageHandler(forName:"native",contentWorld:.page)
  settingsCard=nil;settings=nil
 }
 @objc func onHotKey(){let presses=shortcuts.consume();guard presses>0 else{return}
 if requiresModelSetup{showSettings();NSApp.activate(ignoringOtherApps:true);return}
 if let window=keyRecorder.sheet?.window,NSApp.isActive,(NSApp.keyWindow===window || NSApp.keyWindow===settingsWindow){let current=shortcuts.load();keyRecorder.finish(ShortcutRecorder.binding(code:current["code"] as? Int ?? -1,mods:current["mods"] as? Int ?? 0));return}
 revealMain();NSApp.activate(ignoringOtherApps:true)
 for _ in 0..<presses{if asking || startScheduled{stopAfterStart.toggle()}else if current != nil{finishFromUI()}else{startFromUI()}}}
 var startScheduled=false
 func startFromUI(){if requiresModelSetup{showSettings();return};guard !asking,!startScheduled,current==nil else{return};cancelPendingStart=false;startScheduled=true;panel.ink.note(L("正在准备麦克风…", "Preparing microphone…"),until:0)
 Task{@MainActor in defer{startScheduled=false;stopAfterStart=false;cancelPendingStart=false};do{_ = try await start();panel.ink.state(true);panel.ink.note("");if stopAfterStart{finishFromUI()}}catch is CancellationError{panel.ink.note("")}catch{panel.ink.note("");warn(error.localizedDescription)}}}
 func finishFromUI(){do{_ = try finish(auto:true)}catch{if current==nil{panel.ink.state(false)};warn(error.localizedDescription)}}
 func event(_ fn:String,_ value:Any){if fn=="liveLevel",let l=value as? Double{panel?.ink.target=l};if fn=="recStopped"{if let sheet=closeAlert?.window{mainWindow.endSheet(sheet,returnCode:.cancel)};panel?.ink.state(false);panel?.ink.note(value as? String ?? "")}}
 func applicationWillTerminate(_ n:Notification){terminating=true;mediaTask?.cancel();if current != nil{_ = try? finish(auto:true)};player?.stop()}
 func windowShouldClose(_ sender:NSWindow)->Bool{
 guard sender===mainWindow else{return true}
 guard let id=current else{if asking || startScheduled{cancelPendingStart=true};return true}
 guard closeAlert==nil else{return false}
 let policy = activeFilterSeconds>0 ? L("不足 \(activeFilterSeconds) 秒的录音会移到废纸篓，其余录音保存到会议历史。", "Recordings under \(activeFilterSeconds) s go to the Trash. Longer recordings are saved in History. ") : L("这场会议会保存到会议历史。", "This recording will be saved in History. ")
 let alert=GlassDialog(.recording,title:L("完成记录并关闭窗口？", "Finish recording and close?"),detail:policy+L("要收起窗口并继续录音，可使用左上角的黄色最小化按钮。", "To keep recording, minimize the window with the yellow button."),actions:[L("继续录音", "Keep recording"),L("完成并关闭", "Finish & close")],parent:sender)
 closeAlert=alert
 alert.begin(on:sender){[weak self,weak sender] response in
 guard let self=self else{return};self.closeAlert=nil
 guard response == .alertSecondButtonReturn,self.current==id else{return}
 do{let result=try self.finish(auto:true);if result["saved"] as? Bool == true || result["filtered"] as? Bool == true{sender?.close()}else{self.warn(L("没有可读取的音频帧，请到会议历史检查这次录音。", "No audio frames found. Check the recording in History."))}}
 catch{if self.current==nil{self.panel.ink.state(false)};self.warn(error.localizedDescription)}
 };return false}
 func start()async throws->Obj{guard !requiresModelSetup else{throw Problem(L("请先完成纪要模型配置。", "Set up your minutes model first."))};guard !asking,current==nil else{throw Problem(L("已经在准备或记录会议", "Recording is already starting or in progress."))};asking=true;defer{asking=false}
 let ok=await requestMic();if cancelPendingStart{throw CancellationError()};guard ok else{throw Problem(L("麦克风权限未开启。请在系统设置的「隐私与安全性 → 麦克风」中允许\(appName)使用麦克风。", "Allow \(appName) to use the microphone in System Settings → Privacy & Security → Microphone."))}
 player?.stop();playing=nil
 let limit=(try? store.config()).map{ShortRecordingFilter.limit(in:$0)} ?? 0
 let (id,url)=try store.create()
 do{let opts:[String:Any]=[AVFormatIDKey:kAudioFormatLinearPCM,AVSampleRateKey:16000,AVNumberOfChannelsKey:1,AVLinearPCMBitDepthKey:16,AVLinearPCMIsFloatKey:false,AVLinearPCMIsBigEndianKey:false]
 let r=try makeCapture(url,opts);r.delegate=self;r.isMeteringEnabled=true;guard r.prepareToRecord(),r.record() else{throw Problem(L("无法启动麦克风，请检查输入设备和磁盘空间。", "Couldn’t start recording. Check the microphone and available disk space."))};rec=r;current=id;activeFilterSeconds=limit;captureBegan=ProcessInfo.processInfo.systemUptime
 meter=Timer.scheduledTimer(withTimeInterval:0.09,repeats:true){[weak self] _ in Task{@MainActor in guard let self=self,let r=self.rec else{return};r.updateMeters();self.event("liveLevel",max(0,min(1,(Double(r.averagePower(forChannel:0))+58)/48)))}}
 notify();return ["active":true,"elapsed":r.currentTime]
 }catch{try? store.set(id,["status":"未录制","error":error.localizedDescription]);notify();throw error}}
 @discardableResult func finish(auto:Bool,interrupted:Bool=false)throws->Obj{guard let id=current,let r=rec else{throw Problem(L("当前没有录音", "No recording in progress."))};let seconds=r.currentTime
 meter?.invalidate();meter=nil;r.delegate=nil;r.stop();rec=nil;current=nil
 let file=try store.folder(id).appendingPathComponent("recording.caf");let read=try? AVAudioFile(forReading:file);let valid=(read?.length ?? 0)>0
 let duration=read.map{Double($0.length)/$0.processingFormat.sampleRate} ?? seconds
 let limit=activeFilterSeconds, elapsed=ProcessInfo.processInfo.systemUptime-captureBegan
 let threshold=Double(limit)
 activeFilterSeconds=0
 // Prefer finalized audio frames. A clean immediate stop can also leave an empty CAF.
 // Preserve nonempty unreadable audio and failed/interrupted sessions for recovery.
 let emptyShort = !valid && elapsed>=0 && elapsed<threshold && seconds>=0 && seconds<threshold
     && (read?.length==0 || (try? file.resourceValues(forKeys:[.fileSizeKey]).fileSize)==0 || !fm.fileExists(atPath:file.path))
 if !interrupted,limit>0,(valid && duration<threshold || emptyShort) {
  let dir=try store.folder(id)
  // Restoring the directory from Trash must restore a finalized history entry.
  try store.set(id,["duration":duration,"status":valid ? "待转写":"录音中断","error":""])
  do {try moveToTrash(dir)}
  catch {
   let message=L("短录音未能移到废纸篓，已保留在会议历史。", "Couldn’t move the short recording to the Trash. It’s in History.")
   try store.set(id,["error":message]);notify();event("recStopped",message)
   return ["saved":true,"id":id,"filtered":false]
  }
  notify();event("recStopped",L("录音不足 \(limit) 秒，未保存", "Under \(limit) s · Not saved"))
  return ["saved":false,"filtered":true]
 }
 let cfg=try? store.config()
 try store.set(id,["duration":duration,"status":valid ? "待转写":"录音中断","error":valid ? "":L("没有可读取的音频帧，请检查麦克风和本地文件。", "No readable audio. Check the microphone and local file.")])
 var note=valid ? L("已保存到会议历史", "Saved in History"):L("没有可读取的音频帧，请查看会议历史", "No audio. Check History.")
 if valid,auto,cfg?["auto"] as? Bool==true{
  do{try scheduleMinutes(id);note=L("已保存，5 秒后自动整理", "Saved · Processing starts in 5 s")}
  catch{note=L("录音已保存，未能安排自动整理", "Saved · Start processing in History");try? store.set(id,["error":note])}
 }
 notify();event("recStopped",note)
 return ["saved":valid,"id":id]}
 nonisolated func audioRecorderEncodeErrorDidOccur(_ recorder:AVAudioRecorder,error:Error?){Task{@MainActor in if rec===recorder{_ = try? finish(auto:false,interrupted:true);event("recStopped",L("录音意外中断，请到会议历史检查已写入的音频。", "Recording interrupted. Check the audio in History."))}}}
 nonisolated func audioRecorderDidFinishRecording(_ recorder:AVAudioRecorder,successfully flag:Bool){Task{@MainActor in if rec===recorder{_ = try? finish(auto:flag,interrupted:!flag)}}}
 nonisolated func audioPlayerDidFinishPlaying(_ player:AVAudioPlayer,successfully flag:Bool){Task{@MainActor in if self.player===player{self.playing=nil;self.notify()}}}
 func auth(_ svc:String,_ c:Obj)throws->String{let url=c[svc+"URL"] as? String ?? "";if let edit=c[svc+"Headers"] as? String,!edit.clean.isEmpty{return edit};if c[svc+"Clear"] as? Bool==true{return ""};return try vault.get(keyFor(svc,url))}
 func sanitize(_ c:Obj)throws->Obj{var o=Obj();for k in ["asrEngine","mode","cliPath","cliArgs","llmURL","llmModel","llmBody","llmPath","asrURL","asrModel","asrFormat","asrBody","asrPath","modelField","fileField"]{if let v=c[k] as? String{o[k]=v.clean}};return o}
 // A verification belongs to the exact command/arguments or API settings used for the nonce check.
 func modelTestKey(_ c:Obj, secret:String) throws -> String {
  let fields:[String]
  if c["mode"] as? String == "cli" {
   let args=(c["cliArgs"] as? String ?? "[]").clean
   let parsed=try? JSONDecoder().decode([String].self,from:Data(args.utf8))
   fields=["cli",(c["cliPath"] as? String ?? "").clean,parsed == nil ? "invalid" : "argv"]+(parsed ?? [args])
  } else {
   fields=["api",(c["llmURL"] as? String ?? "").clean,c["llmModel"] as? String ?? "",
           c["llmBody"] as? String ?? modelTemplate,c["llmPath"] as? String ?? "choices.0.message.content",secret]
  }
  return SHA256.hash(data:try JSONEncoder().encode(fields)).map { String(format:"%02x",$0) }.joined()
 }
 func testMinutesModel(_ c:Obj) async throws -> String {
  let inputs=try sanitize(c)
  let secret=inputs["mode"] as? String == "cli" ? "" : try auth("llm",c)
  let key=try modelTestKey(inputs,secret:secret)
  return try await checkedConnection(key, field:"minutesVerification") {
   let token="LINK-"+String(UUID().uuidString.prefix(6))
   let out=try await self.api.model(inputs,auth:secret,prompt:L("请只返回以下校验串，不加解释或引号：\n", "Return only this verification string without quotes or explanation:\n")+token)
   guard out.clean==token else { throw Problem(L("已收到回复，但内容未匹配校验串，请检查模型或 CLI 输出格式。", "The response didn’t match. Check your model or CLI output format.")) }
   return L("连接成功，模型已返回本次校验串。", "Connection verified.")
  }
 }
 private func checkedConnection(_ key:String,field:String,request:UUID=UUID(),test:() async throws -> String) async throws -> String {
  modelTestRequests[key]=request
  defer { if modelTestRequests[key]==request { modelTestRequests.removeValue(forKey:key) } }
  do {
   let message=try await test()
   if modelTestRequests[key]==request { modelTestResults[key]=true }
   return message
  } catch {
   if modelTestRequests[key]==request {
    modelTestResults[key]=false
    var saved=try store.config()
    if saved[field] as? String==key {
     saved.removeValue(forKey:field)
     try writeObj(saved,store.configURL)
    }
   }
   throw error
  }
 }
 private func speechTestKey(_ c:Obj, secret:String) throws -> String {
  if let engine=offlineSpeech(c) { return "speech/"+engine.cacheKey }
  let json=c["asrFormat"] as? String == "json"
  var fields=[(c["asrURL"] as? String ?? "").clean,c["asrModel"] as? String ?? "",c["asrPath"] as? String ?? "text",secret]
  fields += json ? ["json",c["asrBody"] as? String ?? asrTemplate] :
                   ["multipart",c["fileField"] as? String ?? "file",c["modelField"] as? String ?? "model"]
  return "speech/"+SHA256.hash(data:try JSONEncoder().encode(fields)).map { String(format:"%02x",$0) }.joined()
 }
 private func testSpeech(_ c:Obj) async throws -> String {
  let local=offlineSpeech(c), file=resource.appendingPathComponent("probe.wav")
  let secret=local == nil ? try auth("asr",c) : ""
  return try await checkedConnection(speechTestKey(c,secret:secret),field:"speechVerification") {
   let out:String
   if let local { out=try await local.transcribe(file,offset:0) }
   else { out=try await self.api.asr(c,auth:secret,file:file) }
   guard !out.clean.isEmpty else { throw Problem(L("没有识别到样本中的语音。", "No speech detected in the test clip.")) }
   return (local != nil ? L("本机识别成功。", "Local transcription succeeded. "):L("转写请求成功。", "Transcription request succeeded. "))+String(out.prefix(120))
  }
 }
 private func settingsConfig() throws -> Obj {
  var saved=try store.config()
  if let engine=offlineSpeech(saved) {
   guard engine.ready else {
    saved.removeValue(forKey:"speechVerification")
    saved["speechSetupSaved"]=false
    return saved
   }
   // Older versions recorded the exact weight hash with a successful local transcript.
   if saved["speechSetupSaved"] == nil, saved["asrEngine"] as? String == engine.kind.rawValue {
    let evidence=store.list().contains { ($0["transcriptionSource"] as? Obj)?["modelSHA256"] as? String == engine.kind.sha256 }
    if evidence {
     saved["speechVerification"]=try speechTestKey(saved,secret:"")
     saved["speechSetupSaved"]=true
     try writeObj(saved,store.configURL)
    }
   }
   if let proof=saved["speechVerification"] as? String, proof != (try speechTestKey(saved,secret:"")) {
    saved.removeValue(forKey:"speechVerification")
   }
  } else if let proof=saved["speechVerification"] as? String {
   let current=try? speechTestKey(saved,secret:auth("asr",saved))
   if proof != current { saved.removeValue(forKey:"speechVerification") }
  }
  return saved
 }
 @discardableResult func save(_ c:Obj, fromMinutes:Bool=false,fromSpeech:Bool=false)throws->Obj {
 var clean=try sanitize(store.normalizedSpeechConfig(c))
 let previous=try store.config()
 clean["auto"]=previous["auto"]
 clean[ShortRecordingFilter.key]=previous[ShortRecordingFilter.key]
 clean["minutesPrompt"]=previous["minutesPrompt"]
 let isCLI=clean["mode"] as? String == "cli"
 let configured=hasConfiguredMinutesModel(clean)
 let finishingSetup=requiresModelSetup
 if finishingSetup {
  guard fromMinutes,!fromSpeech,configured else{throw Problem(L("请选择纪要模型并测试连接。", "Select a minutes model and test the connection."))}
  let secret=isCLI ? "" : try auth("llm",c)
  let testedKey=try modelTestKey(clean,secret:secret)
  guard modelTestResults[testedKey]==true else{throw Problem(L("请先通过纪要模型的连接测试。", "Test the minutes model before saving."))}
 }
 for svc in ["llm","asr"]{if let edit=c[svc+"Headers"] as? String,!edit.clean.isEmpty{_ = try api.headers(edit);let url=c[svc+"URL"] as? String ?? "";_ = try api.endpoint(url);try vault.put(keyFor(svc,url),edit)}else if c[svc+"Clear"] as? Bool==true{try vault.put(keyFor(svc,c[svc+"URL"] as? String ?? ""),"")}}
 if configured && (fromMinutes || previous["minutesModelSaved"] as? Bool == true) { clean["minutesModelSaved"]=true }
 if configured && (!modelTestResults.isEmpty || previous["minutesVerification"] != nil) {
  let secret:String? = isCLI ? "" : try? auth("llm",clean)
  if let secret {
   let key=try modelTestKey(clean,secret:secret)
   if modelTestResults[key] ?? (previous["minutesVerification"] as? String==key) { clean["minutesVerification"]=key }
  }
 }
 let local=offlineSpeech(clean)
 let speechConfigured=local?.ready ?? !(clean["asrURL"] as? String ?? "").isEmpty
 if fromSpeech || previous["speechSetupSaved"] != nil {
  clean["speechSetupSaved"]=speechConfigured && (fromSpeech || previous["speechSetupSaved"] as? Bool == true)
 }
 if speechConfigured && (!modelTestResults.isEmpty || previous["speechVerification"] != nil) {
  let secret:String? = local != nil ? "" : try? auth("asr",clean)
  if let secret {
   let key=try speechTestKey(clean,secret:secret)
   if modelTestResults[key] ?? (previous["speechVerification"] as? String==key) { clean["speechVerification"]=key }
  }
 }
 try writeObj(clean,store.configURL)
 return ["configured":clean["minutesModelSaved"] as? Bool ?? false,"verified":clean["minutesVerification"] != nil,
         "finishedModelSetup":finishingSetup,"speechSaved":clean["speechSetupSaved"] as? Bool ?? false,"speechVerified":clean["speechVerification"] != nil]
 }
 func offlineSpeech(_ config: Obj) -> LocalSpeech? {
    guard let kind = OfflineSpeechModel(rawValue: LocalSpeech.mode(config)) else { return nil }
    return LocalSpeech(store: store, kind: kind)
 }

 private func transcribeRecording(_ id: String, in dir: URL, config: Obj, reuseChunks: Bool) async throws -> (String, Obj) {
    let engine = offlineSpeech(config)
    if let engine, !engine.ready { throw Problem(L("请到「模型配置 → 录音转写」下载 ", "Go to Models → Transcription to download ") + engine.kind.name + L("，或设置 API。原录音已保存在本机。", " or configure an API. The recording is saved locally.")) }
    if engine == nil, (config["asrURL"] as? String ?? "").clean.isEmpty { throw Problem(L("请先到「模型配置 → 录音转写」设置 API，录音已保存在本机。", "Configure a speech API under Models → Transcription. Your recording is saved locally.")) }
    let secret = engine == nil ? try auth("asr",config) : ""
    let source: Obj
    if let engine {
        source = ["engine": engine.kind == .paraformer ? "paraformer" : "whisper.cpp", "modelSHA256": engine.kind.sha256]
    } else { source = ["engine":"api"] }
    try store.set(id,["status":"转写中","error":"","progress":""])
    notify()
    let recording = dir.appendingPathComponent("recording.caf")
    let slice = 360
    let count = try await Task.detached(priority: .utility) {
        let audio = try AVAudioFile(forReading: recording)
        return Int(ceil(Double(audio.length) / audio.processingFormat.sampleRate / Double(slice)))
    }.value
    guard count > 0 else { throw Problem(L("录音为空", "The recording is empty.")) }
    let profile: Obj = engine.map { ["engine":$0.cacheKey] } ?? config.filter { $0.key.hasPrefix("asr") || ["fileField","modelField"].contains($0.key) }
    let key = SHA256.hash(data: try asJSON(profile)).prefix(8).map { String(format:"%02x",$0) }.joined()
    let cache = dir.appendingPathComponent("转写进度-" + key)
    try directory(cache)
    var parts = [String]()
    for index in 0..<count {
        let saved = cache.appendingPathComponent("\(index).txt")
        let text: String
        if reuseChunks, let cached = try? String(contentsOf: saved, encoding: .utf8), engine != nil || !cached.clean.isEmpty {
            text = cached
        } else {
            let file = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
            defer { try? fm.removeItem(at: file) }
            // Read on a worker with its own file handle. Keep only one temporary WAV per job.
            try await Task.detached(priority: .utility) {
                try makeClip(AVAudioFile(forReading: recording), seconds: slice, number: index, to: file)
            }.value
            if let engine { text = try await engine.transcribe(file, offset: index * slice) }
            else { text = try await api.asr(config, auth: secret, file: file) }
            try text.write(to: saved, atomically: true, encoding: .utf8)
        }
        if !text.clean.isEmpty {
            let prefix = engine == nil ? String(format:"[%02d:%02d]\n",index*slice/60,index*slice%60) : ""
            parts.append(prefix + text)
        }
        try store.set(id,["progress":L("已转写 \(index + 1)/\(count) 段", "Transcribed \(index + 1)/\(count) segments")])
        notify()
    }
    guard !parts.isEmpty else { throw Problem(L("未识别到清晰语音。原录音已保留，可回听或切换转写方式。", "No clear speech detected. Replay the original or try a different transcription method.")) }
    return (parts.joined(separator:"\n\n"), source)
 }

 func process(_ id: String, transcriptionOnly: Bool = false, automatic:Bool=false) async throws {
    guard !jobs.contains(id), id != current else { throw Problem(L("该会议正在处理", "This meeting is being processed.")) }
    let dir = try store.folder(id), cfg = try store.config(), previous = try store.meta(id)
    guard previous["status"] as? String != "记录中" else { throw Problem(L("录音尚未结束。", "Recording is still in progress.")) }
    if transcriptionOnly, !fm.isReadableFile(atPath:dir.appendingPathComponent("recording.caf").path) {
        throw Problem(L("没有找到可读取的原录音。", "Couldn’t read the original recording."))
    }
    let queued = (try? store.pendingMinutes()[id]) != nil
    if !transcriptionOnly {delayedMinutes.removeValue(forKey:id)?.cancel()}
    jobs.insert(id)
    defer { jobs.remove(id); if automatic || (queued && !transcriptionOnly){try? store.setPendingMinutes(id,due:nil)}; notify() }
    let textURL = dir.appendingPathComponent("逐字稿.txt")
    var transcript = fm.fileExists(atPath: textURL.path) ? try String(contentsOf: textURL, encoding:.utf8) : ""
    var published = false
    do {
        let file = dir.appendingPathComponent("会议纪要.txt")
        let saved = fm.fileExists(atPath:file.path) ? try String(contentsOf:file,encoding:.utf8) : ""
        var revision = try MinutesRevision.read(dir,saved:saved)
        if transcriptionOnly || (transcript.clean.isEmpty && revision.baseline == nil) {
            let (fresh, source) = try await transcribeRecording(id, in: dir, config: cfg, reuseChunks: !transcriptionOnly)
            if !transcript.clean.isEmpty, transcript != fresh {
                let backup = dir.appendingPathComponent("逐字稿备份")
                try directory(backup)
                let digest = SHA256.hash(data: Data(transcript.utf8)).map { String(format:"%02x",$0) }.joined()
                let copy = backup.appendingPathComponent(digest + ".txt")
                if !fm.fileExists(atPath: copy.path) { try fm.copyItem(at: textURL, to: copy) }
            }
            try fresh.write(to: textURL, atomically:true, encoding:.utf8)
            transcript = fresh
            published = true
            let hasMinutes = fm.fileExists(atPath: dir.appendingPathComponent("会议纪要.txt").path)
            try store.set(id,["transcriptionSource":source,"status":"已转写","progress":"","error":transcriptionOnly && hasMinutes ? L("逐字稿已更新，可重新整理纪要。", "Transcript updated. You can regenerate the minutes.") : ""])
        }
        if transcriptionOnly { return }
        let mode = cfg["mode"] as? String ?? "api"
        guard !(cfg[mode == "cli" ? "cliPath" : "llmURL"] as? String ?? "").clean.isEmpty else {
            if !saved.isEmpty { throw Problem(L("请先配置纪要模型。当前纪要已保留。", "Choose a minutes model first. Your current minutes are safe.")) }
            try store.set(id,["status":"已转写","error":L("逐字稿已保存。配置纪要模型后可继续生成纪要。", "Transcript saved. Choose a minutes model to continue.")]); return
        }
        let secret = mode == "cli" ? "" : try auth("llm",cfg)
        try store.set(id,["status":"整理中","error":""]); notify()
        let instruction = previous["minutesPrompt"] as? String ?? cfg["minutesPrompt"] as? String ?? defaultMinutesPrompt
        let result: String
        if revision.baseline != nil {
            result = try await revision.sync(saved) { prompt in try await self.api.model(cfg,auth:secret,prompt:prompt) }
        } else {
            result = try await generateMinutes(transcript, instruction:revision.instructions(instruction)) { prompt in
                try await self.api.model(cfg,auth:secret,prompt:prompt)
            }
            revision.regenerated(from:saved)
        }
        try writeMinutes(result, for:id, metadata:previous, transcript:transcript, revision:revision, original:saved)
        if (automatic || queued), (try? store.config()["auto"] as? Bool)==true,let stamp=previous["time"] as? Double {
            let send=notifyMinutes
            Task{@MainActor in
                do {try await send(id,Date(timeIntervalSince1970:stamp))}
                catch {NSLog("速纪：纪要已保存，系统通知未送达。")}
            }
        }
    } catch {
        let status = !published && (transcriptionOnly || previous["status"] as? String == "纪要已生成") ? (previous["status"] as? String ?? "待转写") : (transcript.clean.isEmpty ? "待转写" : "已转写")
        try? store.set(id,["status":status,"progress":"","error":error.localizedDescription])
        throw error
    }
 }
 func userContentController(_ userContentController:WKUserContentController,didReceive message:WKScriptMessage,replyHandler:@escaping (Any?,String?)->Void){
 guard message.frameInfo.isMainFrame,let m=message.body as? Obj,let op=m["op"] as? String else{replyHandler(nil,L("请求无效", "Invalid request."));return}
 let fromSettings=settings != nil && message.webView===settings
 guard fromSettings && ["list","importMedia","cancelMediaImport","detail","exportMinutes","saveMinutes","undoRegeneration","trashMeeting","config","save","saveRecordingFilter","setAutoMinutes","minutesNoticePermission","enableMinutesNotices","savePrompt","test","process","reveal","play","choose","detectedCLIs","cliSetupOptions","startCLISetup","openModelGuide","shortcutGet","shortcutRecord","shortcutSave","loginSettings","asrInfo","asrInstall","asrImport"].contains(op) else{replyHandler(nil,L("请求来源无效", "Invalid request origin."));return}
 Task{@MainActor in do{let v=try await action(op,m);replyHandler(v,nil)}catch{replyHandler(nil,error.localizedDescription)}}}
 func trashMeeting(_ id:String)async throws->Bool{
  let url=try store.folder(id)
  func available()throws{
   guard current != id,!jobs.contains(id) else{throw Problem(L("请在录音或处理完成后删除这场会议。", "Wait for recording or processing to finish before deleting this meeting."))}
   guard fm.fileExists(atPath:url.path) else{throw Problem(L("这场会议已经不在历史中。", "This meeting is no longer in History."))}
  }
  try available()
  guard let w=settingsWindow,w.isVisible,trashAlert==nil,w.attachedSheet==nil else{throw Problem(L("请先完成当前设置窗口中的操作。", "Finish the current action in Settings first."))}
  let m=try store.meta(id),name=displayMeetingTitle(m) ?? L("这场会议", "this meeting")
  let detail=m["importedName"] == nil ? L("原录音、逐字稿和会议纪要会一起移到废纸篓。清空前可在访达中放回原处。", "The recording, transcript and minutes will move to the Trash. You can restore them in Finder before emptying the Trash.") : L("提取的音频、逐字稿和纪要会一起移到废纸篓。导入前的原文件不会被删除。", "The extracted audio, transcript and minutes will move to the Trash. Your original file will stay where it is.")
  let a=GlassDialog(.trash,title:L("删除「", "Delete “")+name+L("」？", "”?"),detail:detail,actions:[L("取消", "Cancel"),L("移到废纸篓", "Move to Trash")],parent:w)
  trashAlert=a
  let response:NSApplication.ModalResponse=await withCheckedContinuation{cont in a.begin(on:w){cont.resume(returning:$0)}}
  trashAlert=nil
  guard response == .alertSecondButtonReturn else{return false}
  try available()
  if playing==id{player?.stop();player=nil;playing=nil}
  try moveToTrash(url);delayedMinutes.removeValue(forKey:id)?.cancel();try? store.setPendingMinutes(id,due:nil);return true
 }
 func action(_ op:String,_ m:Obj)async throws->Any {let c=m["config"] as? Obj ?? [:],id=m["id"] as? String ?? ""
 if requiresModelSetup && !Self.modelSetupActions.contains(op){throw Problem(L("请先完成纪要模型配置。", "Set up your minutes model first."))}
 switch op{
 case "openModelGuide":
  let guide=resource.appendingPathComponent(L("settings.model-guide.html","settings.model-guide.en.html"))
  guard fm.fileExists(atPath:guide.path),NSWorkspace.shared.open(guide) else { throw Problem(L("未能打开纪要模型配置指南。", "Couldn’t open the model setup guide.")) }
  return true
 case "cliSetupOptions":
  return CLISetup.catalog.compactMap { setup -> Obj? in
   guard let tool = CLIDiscovery.known.first(where: { $0.command == setup.command }) else { return nil }
   return ["name":tool.name,"command":tool.command]
  }
 case "startCLISetup":
  try await startCLISetup(m["command"] as? String ?? "")
  return true
 case "detectedCLIs":
  let discovery=await detectedCLIs(refresh:m["refresh"] as? Bool == true).value
  return discovery.map { $0.settingsValue }
 case "shortcutGet":await shortcutStartup?.value;return shortcuts.state()
 case "shortcutRecord":guard let w=settingsWindow,w.isVisible else{throw Problem(L("请先打开快捷键设置", "Open Shortcuts first."))};return try await keyRecorder.read(in:w)
 case "shortcutSave":
  let result=try await shortcuts.save(m["shortcut"] as? Obj ?? [:])
  panel.ink.shortcutLabel=shortcuts.recorderLabel
  if panel.ink.message==Self.unavailableShortcutNotice {panel.ink.note("")}
  return result
 case "loginSettings":SMAppService.openSystemSettingsLoginItems()
 case "start":return try await start()
 case "finish":return try finish(auto:true)
 case "recordState":return ["active":current != nil,"elapsed":rec?.currentTime ?? 0] as Obj
 case "settings":showSettings()
 case "drag":mainWindow.isMovableByWindowBackground=true;if let e=NSApp.currentEvent,e.type == .leftMouseDown || e.type == .leftMouseDragged{mainWindow.performDrag(with:e)}
 case "importMedia":return try await chooseMedia()
 case "cancelMediaImport":
  if let token=m["token"] as? String, mediaStatus["token"] as? String==token { mediaTask?.cancel() }
  return true
 case "list":return ["list":store.list(),"mediaImport":mediaStatus,"busy":Array(jobs),"playing":playing ?? ""] as Obj
 case "detail":return try reportDetail(id)
 case "saveMinutes":
  guard let text=m["text"] as? String, let original=m["original"] as? String else { throw Problem(L("没有收到完整的纪要正文。", "The minutes are incomplete.")) }
  try saveEditedMinutes(text, original:original, for:id)
  return try reportDetail(id)
 case "undoRegeneration":
  guard let original=m["original"] as? String else { throw Problem(L("请先打开最新纪要。", "Open the latest minutes first.")) }
  try undoRegeneration(id, original:original)
  return try reportDetail(id)
 case "exportMinutes":return try await exportMinutes(id,format:m["format"] as? String ?? "")
 case "trashMeeting":return try await trashMeeting(id)
 case "asrInfo","asrInstall","asrImport":
  guard let kind = OfflineSpeechModel(rawValue: m["engine"] as? String ?? "local") else { throw Problem(L("请选择本机模型。", "Select a local model.")) }
  let engine = LocalSpeech(store:store, kind:kind)
  if op == "asrInfo" {
    return ["ready":engine.ready, "bundled":engine.bundledModel != nil, "installing":installingModel != nil, "active":installingModel == kind,
            "received":modelBytesReceived, "total":kind.byteCount] as Obj
  }
  if engine.bundledModel != nil { return engine.ready }
  guard installingModel == nil else { throw Problem(L("已有模型正在安装。", "A model is already being installed.")) }
  installingModel=kind; modelBytesReceived=0
  defer { installingModel=nil; modelBytesReceived=0 }
  if op == "asrImport" {
    guard let file=await chooseFile(title:L("导入 ", "Import ")+kind.name+L(" 模型", " model"),prompt:L("导入", "Import")) else { return false }
    try await Task.detached { try engine.install(file) }.value
  } else {
    try await engine.download { received in
        Task { @MainActor in if self.installingModel == kind { self.modelBytesReceived=received } }
    }
  }
  return true
 case "config":
  var settings = try settingsConfig()
  settings["asrEngine"] = LocalSpeech.mode(settings)
  settings[ShortRecordingFilter.key] = ShortRecordingFilter.limit(in:settings)
  settings["defaultMinutesPrompt"] = defaultMinutesPrompt
  settings["requiresModelSetup"] = requiresModelSetup
  return settings
 case "minutesNoticePermission":return await noticePermission(false)
 case "enableMinutesNotices":
  let status=await noticePermission(false)
  if status=="denied" {
   let url=URL(string:"x-apple.systempreferences:com.apple.Notifications-Settings.extension")!
   guard NSWorkspace.shared.open(url) else{throw Problem(L("无法打开 macOS 通知设置。", "Couldn’t open notification settings."))}
   return status
  }
  return status=="undecided" ? await noticePermission(true) : status
 case "setAutoMinutes":
  guard let enabled=m["enabled"] as? Bool else{throw Problem(L("请选择是否自动生成纪要。", "Choose whether to generate minutes automatically."))}
  var settings=try store.config();settings["auto"]=enabled;try writeObj(settings,store.configURL)
  if !enabled{try cancelWaitingMinutes();return "off"}
  return await noticePermission(false)
 case "saveRecordingFilter":
  let limit=try ShortRecordingFilter.validated(m["seconds"])
  var settings=try store.config()
  settings[ShortRecordingFilter.key]=limit
  try writeObj(settings,store.configURL)
  return limit
 case "savePrompt":
  let inherit = m["inherit"] as? Bool == true
  let prompt = (m["prompt"] as? String ?? "").clean
  guard !prompt.isEmpty || inherit else { throw Problem(L("请填写纪要提示词。", "Enter a minutes prompt.")) }
  if let meeting = m["id"] as? String {
   guard !jobs.contains(meeting) else { throw Problem(L("这场会议正在处理，完成后可修改提示词。", "Wait for processing to finish before editing the prompt.")) }
   let url = try store.folder(meeting).appendingPathComponent("meeting.json")
   var meta = try store.meta(meeting)
   meta["minutesPrompt"] = inherit ? nil : prompt
   try writeObj(meta,url)
  } else {
   var settings = try store.config()
   settings["minutesPrompt"] = inherit || prompt == defaultMinutesPrompt ? nil : prompt
   try writeObj(settings,store.configURL)
  }
  return true
 case "save":
  guard !finishingModelSetup else{throw Problem(L("正在完成初始配置。", "Finishing setup…"))}
  let result=try save(c,fromMinutes:m["fromMinutes"] as? Bool == true,fromSpeech:m["fromSpeech"] as? Bool == true)
  if result["finishedModelSetup"] as? Bool == true {
   finishingModelSetup=true
   defer{finishingModelSetup=false}
   _=await noticePermission(true)
   requiresModelSetup=false
   showRecorder()
   resumeMinutes()
  }
  return result
 case "test":
 if m["target"] as? String=="asr"{
  guard !requiresModelSetup else{throw Problem(L("请先完成纪要模型配置。", "Set up your minutes model first."))}
  return try await testSpeech(c)
 }
 return try await testMinutesModel(c)
 case "process":try await process(id, transcriptionOnly: m["transcriptionOnly"] as? Bool == true)
 case "reveal":let url=try store.folder(id).appendingPathComponent("recording.caf");guard fm.fileExists(atPath:url.path) else{throw Problem(L("没有找到原录音", "Original recording missing."))};NSWorkspace.shared.activateFileViewerSelecting([url])
 case "play":guard current==nil else{throw Problem(L("请先完成当前录音，再回听历史会议。", "Finish recording before playing another meeting."))};if playing==id{player?.stop();playing=nil}else{player?.stop();playing=nil;let p=try AVAudioPlayer(contentsOf:store.folder(id).appendingPathComponent("recording.caf"));p.delegate=self;guard p.play() else{throw Problem(L("无法播放录音", "Couldn’t play the recording."))};player=p;playing=id};notify()
 case "choose":return await chooseFile(title:L("选择纪要模型的 CLI", "Choose a CLI for minutes"),prompt:L("选择可执行文件", "Select executable"))?.path ?? ""
 default:throw Problem(L("未知操作", "Unknown action"))}
 return true}
}

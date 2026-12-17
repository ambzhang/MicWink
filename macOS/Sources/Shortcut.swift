import Cocoa
import ServiceManagement
import Carbon
@MainActor final class Shortcuts {
 var activationError:String?
 let store:Store
 var helperID:String {Bundle.main.bundleIdentifier=="local.micwink.community.tests" ? "local.micwink.community.qa.keys":"local.micwink.community.keys"}
 var center:DistributedNotificationCenter{.default()}
 var url:URL{store.root.appendingPathComponent("Shortcut.plist")}
 var statusURL:URL{store.root.appendingPathComponent("ShortcutState.plist")}
 init(_ store:Store){self.store=store}
 func load()->Obj {(NSDictionary(contentsOf:url) as? Obj) ?? ["enabled":false]}
 func write(_ c:Obj)throws{try PropertyListSerialization.data(fromPropertyList:c,format:.binary,options:0).write(to:url,options:.atomic)}
 func changed(){center.postNotificationName(Notification.Name(helperID+".config"),object:nil,userInfo:nil,deliverImmediately:true)}
 var login:SMAppService {SMAppService.loginItem(identifier:helperID)}
 private func binding(in config:Obj)->Obj? {
  ShortcutRecorder.binding(code:config["code"] as? Int ?? -1,mods:config["mods"] as? Int ?? 0)
 }
 var recorderLabel:String? {
  guard fm.fileExists(atPath:url.path) else {return ShortcutRecorder.recommended["label"] as? String}
  let config=load()
  guard config["enabled"] as? Bool==true else {return nil}
  return binding(in:config)?["label"] as? String
 }
 func state()->Obj{var s=load();let suggested=ShortcutRecorder.recommended
 let combo=binding(in:s)
 s["recommended"]=suggested;s["hasBinding"]=(combo != nil)
 for(k,v) in combo ?? suggested{s[k]=v}
 let status=login.status
 s["login"]=status == .enabled || status == .requiresApproval;s["approval"]=status == .requiresApproval;s["running"] = helperRunning;s["registered"]=registered(s);s["activationError"]=activationError;return s}
 func beginHelper()async throws{
 let cfg=NSWorkspace.OpenConfiguration();cfg.activates=false
 let url=Bundle.main.bundleURL.appendingPathComponent("Contents/Library/LoginItems/MeetingKeys.app")
 _ = try await NSWorkspace.shared.openApplication(at:url,configuration:cfg)
 }
 var helperRunning:Bool{!NSRunningApplication.runningApplications(withBundleIdentifier:helperID).isEmpty}
 func registered(_ c:Obj)->Bool {
  guard c["enabled"] as? Bool==true,helperRunning,let rev=c["revision"] as? String,let ack=NSDictionary(contentsOf:statusURL) else{return false}
  return ack["revision"] as? String==rev && ack["result"] as? Int==0
 }
 func activateForLaunch(defaultBinding:Obj?=nil)async throws{
  let c:Obj
  if fm.fileExists(atPath:url.path){
   let existing=load();guard existing["enabled"] as? Bool==true else{return}
   if registered(existing){return}
   guard let binding=binding(in:existing) else{throw Problem(L("保存的快捷键无效，请重新选择组合键。", "Invalid saved shortcut. Choose another combination."))}
   c=binding
  }else{c=defaultBinding ?? ShortcutRecorder.recommended}
  var prefs=c;prefs["enabled"]=true;_ = try await save(prefs,updateLogin:false)
 }
 var updating=false
 func save(_ input:Obj,updateLogin:Bool=true)async throws->String{
 guard !updating else{throw Problem(L("正在更新快捷键", "Updating shortcut…"))};updating=true;defer{updating=false}
 let previouslySaved=fm.fileExists(atPath:url.path),old=load(),enabled=input["enabled"] as? Bool==true,rev=UUID().uuidString
 let code=input["code"] as? Int ?? -1,mods=input["mods"] as? Int ?? 0
 if enabled && (!(0...127).contains(code) || mods & (cmdKey|controlKey|optionKey)==0){throw Problem(L("请录入含 ⌘、⌥ 或 ⌃ 的组合键", "Include ⌘, ⌥ or ⌃ in your shortcut."))}
 let config:Obj=["enabled":enabled,"revision":rev,"label":input["label"] as? String ?? "","code":code,"mods":mods]
 try write(config)
 if enabled{do{
 if NSRunningApplication.runningApplications(withBundleIdentifier:helperID).isEmpty {try await beginHelper()};changed()
 var ack:Int?;for _ in 0..<60{if let state=NSDictionary(contentsOf:statusURL),state["revision"] as? String==rev{ack=state["result"] as? Int;break};try await Task.sleep(nanoseconds:100_000_000)}
 guard ack==0 else{throw Problem(ack==nil ? L("快捷键助手未响应。请将 App 保留在固定位置后重试。", "Shortcut helper not responding. Keep the app in a fixed location and retry."):L("这个组合键已被占用或无法注册，请更换组合。", "Shortcut unavailable. Choose another combination."))}
 }catch{if load()["revision"] as? String==rev{if previouslySaved{try write(old)}else{try fm.removeItem(at:url)};changed()};throw error}}else{changed()}
 activationError=nil
 if !updateLogin{return L("快捷键已启用。", "Shortcut enabled.")}
 let service=login, wantsLogin=enabled && input["login"] as? Bool==true
 do {
  if wantsLogin {
   let status=service.status
   if status != .enabled && status != .requiresApproval { try service.register() }
   switch service.status {
   case .enabled:return L("已启用。下次登录 Mac 后，直接按快捷键即可开始录音。", "Shortcut enabled at login.")
   case .requiresApproval:return L("快捷键已启用。请在系统登录项设置中允许速纪快捷键助手。", "Allow the MicWink helper in System Settings → Login Items.")
   default:return L("快捷键已启用，系统尚未确认登录项。请重新打开快捷键设置查看状态。", "Shortcut enabled. Reopen Shortcuts to check login status.")
   }
  } else if service.status == .enabled || service.status == .requiresApproval {
   try await service.unregister()
   // Unregistering may stop a helper that was launched by macOS at login.
   if enabled { try await beginHelper();changed() }
  }
 } catch {
  if wantsLogin && service.status == .requiresApproval {return L("快捷键已启用。请在系统登录项设置中允许速纪快捷键助手。", "Allow the MicWink helper in System Settings → Login Items.")}
  let reason=error as NSError
  return L("登录项更新失败（\(reason.domain) \(reason.code)）。", "Couldn’t update login items (\(reason.domain) \(reason.code)). ")+reason.localizedDescription
 }
 return enabled ? L("已启用。按一次开始，再按一次完成。", "Shortcut enabled. Press once to start and again to finish."):L("快捷键已关闭。", "Shortcut off.")
 }
 func consume()->Int{let q=store.root.appendingPathComponent("KeyEvents")
 let files=((try? fm.contentsOfDirectory(at:q,includingPropertiesForKeys:nil)) ?? []).filter{$0.pathExtension=="plist"}.sorted{$0.lastPathComponent<$1.lastPathComponent}
 var count=0;for f in files{let t=NSDictionary(contentsOf:f)?["time"] as? Double ?? 0;do{try fm.removeItem(at:f)}catch{continue};let age=Date().timeIntervalSince1970-t;if age>=0 && age<45 && load()["enabled"] as? Bool==true{count+=1}};return count}
}

/// Accept one shortcut in this application's settings sheet. No global key monitor is installed.
@MainActor final class ShortcutRecorder {
 private(set) var sheet:GlassDialog?
 private var monitor:Any?,result:Obj?

 private static let names:[UInt16:String] = [
  0:"A",1:"S",2:"D",3:"F",4:"H",5:"G",6:"Z",7:"X",8:"C",9:"V",11:"B",12:"Q",13:"W",14:"E",15:"R",16:"Y",17:"T",
  18:"1",19:"2",20:"3",21:"4",22:"6",23:"5",24:"=",25:"9",26:"7",27:"-",28:"8",29:"0",30:"]",31:"O",32:"U",33:"[",34:"I",35:"P",
  37:"L",38:"J",39:"'",40:"K",41:";",42:"\\",43:",",44:"/",45:"N",46:"M",47:".",49:L("空格", "Space"),50:"`",
  122:"F1",120:"F2",99:"F3",118:"F4",96:"F5",97:"F6",98:"F7",100:"F8",101:"F9",109:"F10",103:"F11",111:"F12",
  105:"F13",107:"F14",113:"F15",106:"F16",64:"F17",79:"F18",80:"F19",90:"F20",123:"←",124:"→",125:"↓",126:"↑"
 ]
 static let recommended:Obj=["code":15,"mods":optionKey,"label":"⌥R"]
 static func binding(code:Int,mods:Int)->Obj?{
  guard let key=UInt16(exactly:code),let name=names[key],mods & (cmdKey|controlKey|optionKey) != 0 else{return nil}
  let symbols=[(controlKey,"⌃"),(optionKey,"⌥"),(shiftKey,"⇧"),(cmdKey,"⌘")].compactMap{mods & $0.0 != 0 ? $0.1:nil}.joined()
  return ["code":code,"mods":mods,"label":symbols+name]
 }
 func read(in parent:NSWindow)async throws->Obj{
  guard sheet==nil,parent.attachedSheet==nil else{throw Problem(L("请先完成当前窗口中的操作", "Finish the current action first."))}
  let a=GlassDialog(.shortcut, title:L("录入快捷键", "Record shortcut"), detail:L("按住 Option、Control 或 Command，再按一个键。按 Esc 取消。", "Hold Option, Control or Command and press a key. Press Esc to cancel."), actions:[L("取消", "Cancel")], parent:parent)
  sheet=a;result=nil
  return await withCheckedContinuation{ continuation in
   a.begin(on:parent){[weak self] _ in
    guard let self=self else{continuation.resume(returning:[:]);return}
    if let m=self.monitor{NSEvent.removeMonitor(m);self.monitor=nil}
    let value=self.result ?? [:];self.result=nil;self.sheet=nil
    continuation.resume(returning:value)
   }
   monitor=NSEvent.addLocalMonitorForEvents(matching:[.keyDown,.flagsChanged]){[weak self,weak parent] event in
    let handled=MainActor.assumeIsolated{
     guard let self=self,let parent=parent,let a=self.sheet,parent.attachedSheet===a.window,
      NSApp.keyWindow===a.window || NSApp.keyWindow===parent,
      event.window==nil || event.window===a.window || event.window===parent else{return false}
     self.accept(event);return true
    }
    return handled ? nil:event
   }
  }
 }
 private func accept(_ e:NSEvent){
  guard let hint=sheet?.feedback else{return}
  let flags=e.modifierFlags;var mods=0
  for (flag,bit):(NSEvent.ModifierFlags,Int) in [(.control,controlKey),(.option,optionKey),(.shift,shiftKey),(.command,cmdKey)] where flags.contains(flag){mods |= bit}
  if e.type == .flagsChanged {let text=[(controlKey,"Control"),(optionKey,"Option"),(shiftKey,"Shift"),(cmdKey,"Command")].compactMap{mods & $0.0 != 0 ? $0.1:nil}.joined(separator:" + ");hint.stringValue=text.isEmpty ? L("等待按键…", "Waiting for shortcut…"):L("已按住 ", "Holding ")+text+L("，再按一个键", ". Press another key.");return}
  guard !e.isARepeat else{return}
  if e.keyCode==53{finish(nil);return}
  if mods & (cmdKey|controlKey|optionKey)==0{hint.stringValue=L("需要一个修饰键。例如按住 Option，再按 R。", "Hold a modifier key, for example Option, and press R.");return}
  guard let combo=Self.binding(code:Int(e.keyCode),mods:mods) else{hint.stringValue=L("请使用字母、数字、方向键、空格或功能键。", "Use a letter, number, arrow, space or function key.");return}
  finish(combo)
 }
 func finish(_ value:Obj?){guard let win=sheet?.window,let parent=win.sheetParent else{return};result=value;parent.endSheet(win,returnCode:value==nil ? .cancel:.OK)}
}

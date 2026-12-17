import AppKit
import UserNotifications
import WebKit

// The durable queue is intentionally separate from meeting history. Startup reads one small file.
extension Store {
    var pendingMinutesURL:URL { root.appendingPathComponent("PendingMinutes.json") }
    func pendingMinutes() throws -> [String:Double] {
        guard fm.fileExists(atPath:pendingMinutesURL.path) else{return [:]}
        return try JSONDecoder().decode([String:Double].self,from:Data(contentsOf:pendingMinutesURL))
    }
    func setPendingMinutes(_ id:String,due:Double?) throws {
        var pending=try pendingMinutes()
        if pending[id]==due{return}
        pending[id]=due
        try writeObj(pending,pendingMinutesURL)
    }
}

final class MinutesAlerts:NSObject, UNUserNotificationCenterDelegate {
    let open:@MainActor (String)->Void
    init(open:@escaping @MainActor (String)->Void){self.open=open}
    static func permission(ask:Bool) async -> String {
        let center=UNUserNotificationCenter.current()
        let settings=await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized,.provisional:return "allowed"
        case .notDetermined where ask:
            do{return try await center.requestAuthorization(options:[.alert,.sound]) ? "allowed":"denied"}
            catch{return "unavailable"}
        case .notDetermined:return "undecided"
        default:return "denied"
        }
    }
    static func request(id:String,start:Date)->UNNotificationRequest {
        let f=DateFormatter();f.locale=AppLanguage.locale;f.dateFormat=L("M月d日 HH:mm", "MMM d, HH:mm")
        let content=UNMutableNotificationContent()
        content.title=f.string(from:start)+L(" 的会议纪要已完成", " · Minutes ready")
        content.body=L("点击查看这场会议的纪要。", "Click to view the meeting minutes.");content.sound = .default
        content.userInfo=["meetingID":id]
        return UNNotificationRequest(identifier:"minutes."+id,content:content,trigger:nil)
    }
    static func post(id:String,start:Date) async throws {
        guard await permission(ask:false)=="allowed" else{return}
        try await UNUserNotificationCenter.current().add(request(id:id,start:start))
    }
    func userNotificationCenter(_ center:UNUserNotificationCenter,willPresent notification:UNNotification,withCompletionHandler done:@escaping(UNNotificationPresentationOptions)->Void){done([.banner,.list,.sound])}
    func userNotificationCenter(_ center:UNUserNotificationCenter,didReceive response:UNNotificationResponse,withCompletionHandler done:@escaping()->Void){
        guard response.actionIdentifier==UNNotificationDefaultActionIdentifier,
              let id=response.notification.request.content.userInfo["meetingID"] as? String,UUID(uuidString:id) != nil else{done();return}
        Task{@MainActor in open(id);done()}
    }
}

extension Desktop {
    func scheduleMinutes(_ id:String) throws {
        let due=Date().timeIntervalSince1970+5
        try store.setPendingMinutes(id,due:due)
        if !terminating {armMinutes(id,due:due)}
    }
    func armMinutes(_ id:String,due:Double){
        guard UUID(uuidString:id) != nil,delayedMinutes[id]==nil else{return}
        delayedMinutes[id]=Task{@MainActor [weak self] in
            let interval=max(0,min(5,due-Date().timeIntervalSince1970))
            do{try await Task.sleep(nanoseconds:UInt64(interval*1_000_000_000))}catch{return}
            guard let self,!Task.isCancelled else{return}
            self.delayedMinutes[id]=nil
            guard !self.terminating else{return}
            guard (try? self.store.config()["auto"] as? Bool)==true,
                let meta=try? self.store.meta(id),meta["status"] as? String != "纪要已生成" else{try? self.store.setPendingMinutes(id,due:nil);return}
            // A manual transcription can still own this meeting when the timer expires.
            if self.jobs.contains(id){self.armMinutes(id,due:Date().timeIntervalSince1970+1);return}
            try? await self.process(id,automatic:true)
        }
    }
    func resumeMinutes(){
        guard let pending=try? store.pendingMinutes(),!pending.isEmpty else{return}
        for (id,due) in pending {armMinutes(id,due:due)}
    }
    func cancelWaitingMinutes() throws {
        for task in delayedMinutes.values {task.cancel()}
        delayedMinutes.removeAll()
        if fm.fileExists(atPath:store.pendingMinutesURL.path){try writeObj([:],store.pendingMinutesURL)}
    }
    func openNotifiedMinutes(_ id:String){
        guard UUID(uuidString:id) != nil else{return}
        pendingNotice=id
        guard mainWindow != nil else{return}
        NSApp.activate(ignoringOtherApps:true);showSettings();deliverNotice()
    }
    func deliverNotice(){
        guard !requiresModelSetup,let id=pendingNotice,mainWindow.attachedSheet==nil,let web=settings,!web.isLoading,settingsWindow != nil else{return}
        // didFinish retries a cold page once its script has been installed.
        web.callAsyncJavaScript("if (!window.openMinutesNotice) return false; await window.openMinutesNotice(id); return true",arguments:["id":id],in:nil,in:.page){[weak self,weak web] result in
            if case .success(let ok)=result,ok as? Bool==true,self?.settings===web,self?.pendingNotice==id{self?.pendingNotice=nil}
        }
    }
    func windowDidEndSheet(_ notification:Notification){
        guard let id=pendingNotice else{return}
        DispatchQueue.main.async{[weak self] in self?.openNotifiedMinutes(id)}
    }
}

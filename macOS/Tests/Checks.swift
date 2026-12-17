import Cocoa
import AVFoundation
import WebKit
import PDFKit
func expect(_ yes:Bool,_ msg:String)throws{if !yes{throw Problem("验收失败："+msg)}}
final class FixtureVault:Vault{
 var values=[String:String]()
 override func put(_ k:String,_ s:String)throws{values[k]=s}
 override func get(_ k:String)throws->String{values[k] ?? ""}
}
final class SampleCapture:CaptureSession {
 weak var delegate:AVAudioRecorderDelegate?
 var isMeteringEnabled=false
 let source:URL,to:URL
 init(_ source:URL,_ to:URL){self.source=source;self.to=to}
 var currentTime:TimeInterval{2.69}
 func prepareToRecord()->Bool{true}
 func record()->Bool{do{try fm.copyItem(at:source,to:to);return true}catch{return false}}
 func stop(){}
 func updateMeters(){}
 func averagePower(forChannel channelNumber:Int)->Float{-22}
}
@main struct Checks{
 @MainActor static func checkShortFilter(_ tmp:URL) async throws {
  let d=Desktop(),box=tmp.appendingPathComponent("short-filter"),bin=box.appendingPathComponent("trash")
  d.store=try Store(box);d.requestMic={true};d.vault=FixtureVault();try directory(bin)
  let move:(URL)throws->Void={u in try fm.moveItem(at:u,to:bin.appendingPathComponent(u.lastPathComponent))}
  d.moveToTrash=move
  _=try await d.action("setAutoMinutes",["enabled":false])
  func limit(_ n:Int)async throws{_ = try await d.action("saveRecordingFilter",["seconds":n])}
  var frames=80_000
  d.makeCapture={out,_ in
   let src=box.appendingPathComponent(UUID().uuidString+".caf")
   let format=AVAudioFormat(standardFormatWithSampleRate:16000,channels:1)!
   do{let f=try AVAudioFile(forWriting:src,settings:format.settings)
    if frames>0{let buf=AVAudioPCMBuffer(pcmFormat:format,frameCapacity:AVAudioFrameCount(frames))!
     buf.frameLength=AVAudioFrameCount(frames);memset(buf.floatChannelData![0],0,frames*4);try f.write(from:buf)}
   }
   return SampleCapture(src,out)
  }
  d.panel=Panel(frame:NSRect(x:0,y:0,width:376,height:376))
  func record(_ n:Int,filtered:Bool,interrupted:Bool=false)async throws -> String{
   frames=n;_=try await d.start();let id=d.current!
   let x=try d.finish(auto:true,interrupted:interrupted)
   if filtered {
    let limit=ShortRecordingFilter.limit(in:try d.store.config())
    try expect(d.panel.ink.message=="录音不足 \(limit) 秒，未保存","首页提示跟随过滤时长")
   }
   try expect((x["filtered"] as? Bool ?? false)==filtered && (x["saved"] as? Bool)==(!filtered),"短录音边界 \(n) 帧")
   try expect(try fm.fileExists(atPath:d.store.folder(id).path) != filtered,"短录音是否保留在历史")
   if filtered{try expect(fm.fileExists(atPath:bin.appendingPathComponent(id+"/recording.caf").path),"被过滤原件可恢复")}
   return id
  }
  try expect(ShortRecordingFilter.limit(in:try d.store.config())==5,"首次安装默认五秒")
  _=try await record(0,filtered:true);_=try await record(79_999,filtered:true);_=try await record(80_000,filtered:false)
  let kept=try await record(80_001,filtered:false)
  _=try await record(16_000,filtered:false,interrupted:true)
  try await limit(9);_=try await record(143_999,filtered:true);_=try await record(144_000,filtered:false)
  try expect(try fm.fileExists(atPath:d.store.folder(kept).path),"修改阈值不清理历史")
  for bad:Any in [-1,1.5,true,"5"] {
   do{_=try await d.action("saveRecordingFilter",["seconds":bad]);throw Problem("意外接受无效秒数")}catch{try expect(error.localizedDescription.contains("整数秒数"),"原生端拒绝无效值")}
  }
  try expect(ShortRecordingFilter.limit(in:try d.store.config())==9,"拒绝无效值不改变设置")
  try await limit(0);_=try await record(16_000,filtered:false)
  _=try d.save([:]);try expect(ShortRecordingFilter.limit(in:try Store(box).config())==0,"保存模型及重启仍保留关闭状态")
  frames=16_000;_=try await d.start();try await limit(5)
  try expect(try d.finish(auto:false)["saved"] as? Bool==true,"录制中更改阈值从下一次生效")
  d.moveToTrash={_ in throw Problem("模拟废纸篓不可用")}
  let fallback=try await record(16_000,filtered:false)
  try expect((try d.store.meta(fallback)["error"] as? String)?.contains("已保留")==true,"无法移动时保留原件")
  print("PASS short-recording filter: empty, 4.99994 / 5 / 5.00006 seconds, custom, disabled, persistence, interruption, unchanged history and trash fallback")
 }
 @MainActor static func checkAutomatic(_ tmp:URL,_ cfg:Obj,_ source:URL)async throws{
  let box=tmp.appendingPathComponent("auto-minutes");let d=Desktop();d.store=try Store(box);d.vault=FixtureVault()
  d.noticePermission={ask in ask ? "allowed":"undecided"}
  d.requestMic={true};d.makeCapture={url,_ in SampleCapture(source,url)}
  var posts=[String](),noticeTime:Double=0,durable=false
  let restarted=Desktop();restarted.store=try Store(box);restarted.vault=d.vault
  restarted.notifyMinutes={id,date in
   let detail=try restarted.store.detail(id),dir=try restarted.store.folder(id)
   let request=MinutesAlerts.request(id:id,start:date)
   let format=DateFormatter();format.locale=Locale(identifier:"zh_CN");format.dateFormat="HH:mm"
   durable=detail["status"] as? String=="纪要已生成" && fm.fileExists(atPath:dir.appendingPathComponent("会议纪要.html").path)
    && !(detail["minutes"] as? String ?? "").isEmpty && request.content.title.contains(format.string(from:date))
    && request.content.userInfo["meetingID"] as? String==id && date.timeIntervalSince1970==detail["time"] as? Double
   posts.append(id);noticeTime=Date().timeIntervalSince1970
  }
  try expect(!fm.fileExists(atPath:d.store.configURL.path) && (try d.store.config()["auto"] as? Bool)==true,"无保存配置时默认自动生成")
  _=try d.save(cfg)
  try expect(try readObj(d.store.configURL)["auto"] as? Bool==true,"保存模型配置时保留自动生成默认值")
  let bin=box.appendingPathComponent("trash");try directory(bin);d.moveToTrash={try fm.moveItem(at:$0,to:bin.appendingPathComponent($0.lastPathComponent))}
  _=try await d.start();_=try d.finish(auto:true)
  try expect(try d.store.pendingMinutes().isEmpty,"过滤的录音不安排自动任务")
  _=try await d.action("saveRecordingFilter",["seconds":0])
  _=try await d.start();let id=d.current!,stop=Date().timeIntervalSince1970;_=try d.finish(auto:true)
  let due=try d.store.pendingMinutes()[id] ?? 0
  try expect(due>=stop+5 && due<stop+5.5,"按录音结束时间延迟五秒")
  try await Task.sleep(nanoseconds:400_000_000)
  try expect(try d.store.meta(id)["status"] as? String=="待转写","等待中未提前发起识别")
  d.delayedMinutes.removeValue(forKey:id)?.cancel()
  restarted.resumeMinutes()
  for _ in 0..<400 where posts.isEmpty{try await Task.sleep(nanoseconds:40_000_000)}
  try expect(posts==[id] && durable && noticeTime>=stop+5,"重启恢复、实际转写整理成功并按会议开始时间发送可点击通知")
  try expect(try restarted.store.pendingMinutes().isEmpty,"成功任务只处理一次")
  _=try await d.start();let cancelled=d.current!;_=try d.finish(auto:true)
  _=try await d.action("setAutoMinutes",["enabled":false])
  try expect(try d.store.pendingMinutes().isEmpty && d.delayedMinutes[cancelled]==nil,"关闭自动生成取消剩余等待任务")
  _=try d.save(cfg)
  try expect(try Store(box).config()["auto"] as? Bool==false,"再次保存模型和重新打开后保留主动关闭")
  var permissionRequests=[Bool]()
  d.noticePermission={ask in permissionRequests.append(ask);return "denied"}
  try expect(try await d.action("setAutoMinutes",["enabled":true]) as? String=="denied" && permissionRequests==[false],"自动生成开关仅读取授权状态")
  var noModel=cfg;noModel.removeValue(forKey:"llmURL");noModel.removeValue(forKey:"llmHeaders");_=try d.save(noModel)
  d.notifyMinutes={_,_ in posts.append("unexpected")}
  let (only,path)=try d.store.create();try fm.copyItem(at:source,to:path);try d.store.set(only,["status":"待转写"])
  try d.store.setPendingMinutes(only,due:0);d.resumeMinutes()
  for _ in 0..<160 where (try d.store.pendingMinutes()[only]) != nil{try await Task.sleep(nanoseconds:30_000_000)}
  try expect(try d.store.meta(only)["status"] as? String=="已转写" && posts==[id],"仅有逐字稿不发纪要完成通知")
  print("PASS five-second delayed ASR -> minutes -> notification payload, persisted queue, disabled/cancelled and transcript-only paths")
 }
 @MainActor static func checkRevisions(_ tmp:URL) async throws {
  let sample = "# 星河\n星河上线，星河验收。\n## 星河上线\n- 核对星合项目。\n星河公园周五开放。"
  let corrected = sample.replacingOccurrences(of:"星河上线，",with:"星禾上线，")
  let d=Desktop();d.store=try Store(tmp.appendingPathComponent("edit-qa"));d.vault=FixtureVault()
  let (id,_) = try d.store.create(), dir = try d.store.folder(id)
  try d.store.set(id,["status":"纪要已生成"])
  try sample.write(to:dir.appendingPathComponent("会议纪要.txt"),atomically:true,encoding:.utf8)
  try d.saveEditedMinutes(corrected,original:sample,for:id)
  let bad = #"["%s","[{\"line\":2,\"from\":\"星禾\",\"to\":\"星河\"}]"]"#
  try d.save(["mode":"cli","cliPath":"/usr/bin/printf","cliArgs":bad])
  do { try await d.process(id);throw Problem("意外成功") }
  catch {try expect(error.localizedDescription.contains("核对"),"拒绝回退用户手改")}
  try expect(try d.store.detail(id)["minutes"] as? String == corrected,"失败保留修改")
  let good = #"[{"line":1,"from":"星河","to":"星禾"},{"line":2,"from":"星河","to":"星禾"},{"line":3,"from":"星河","to":"星禾"},{"line":4,"from":"星合","to":"星禾"}]"#
  let cli = String(decoding:try asJSON(["%s",good]),as:UTF8.self)
  try d.save(["mode":"cli","cliPath":"/usr/bin/printf","cliArgs":cli])
  try await d.process(id)
  let synced = try d.store.detail(id)["minutes"] as? String ?? ""
  try expect(synced=="# 星禾\n星禾上线，星禾验收。\n## 星禾上线\n- 核对星禾项目。\n星河公园周五开放。","多行、同一行、近音词、同名不同实体")
  let reload = try MinutesRevision.read(dir,saved:synced)
  try expect(try reload.instructions("custom").contains("星禾上线") && reload.undo?.count==4,"记录人工校正供再次生成")
  let (_,file)=try d.store.create()
  try expect(try MinutesRevision.read(file.deletingLastPathComponent(),saved:sample).instructions("custom")=="custom","隔离不同会议")
  var state=MinutesRevision()
  let long=sample+String(repeating:"\n讨论保持原样。",count:1300),draft=corrected+String(repeating:"\n讨论保持原样。",count:1300)
  state.edited(from:long,to:draft)
  var batches=0
  do {
   _=try await state.sync(draft) { input in
    batches+=1
    try expect(input.contains("星禾上线"),"每段收到校正")
    return batches==1 ? good : "invalid"
   }
   throw Problem("意外成功")
  }catch{try expect(batches>1 && state.baseline==long && state.undo==nil,"分段失败不部分发布")}
  print("PASS revision CLI, invalid results, same-line changes, namesakes, unrelated meetings and long documents.")
 }
 @MainActor static func run()async throws{
 let tmp=URL(fileURLWithPath:CommandLine.arguments[1]),port=CommandLine.arguments[2],store=try Store(tmp.appendingPathComponent("library")),app=Desktop();app.store=store;app.vault=FixtureVault()
 try await checkRevisions(tmp)
 try await checkShortFilter(tmp)
 try checkCLISetupScript(tmp)
 let src=Bundle.main.resourceURL!.appendingPathComponent("probe.wav"),audio=try AVAudioFile(forReading:src)
 try expect(audio.length>16000,"测试音频包含语音");let (id,clip)=try store.create()
 let whole=tmp.appendingPathComponent("closed.caf");try makeCAF(src,whole);try fm.copyItem(at:whole,to:clip)
 try store.set(id,["duration":2.69]);store.recover()
 try expect(try store.meta(id)["status"] as? String=="待转写","中断恢复，原始音频可读取");try expect(try Store(store.root).list().count==1,"重新启动后历史保留")
 do {try await app.process(id);throw Problem("意外成功")}catch{try expect(error.localizedDescription.contains("设置 API"),"未配置时保留原件")}
 if let weights=ProcessInfo.processInfo.environment["SUJI_QA_MODEL"] {
  let local=Desktop();local.store=try Store(tmp.appendingPathComponent("offline-test-library"));local.vault=FixtureVault()
  try expect(!local.localSpeech.ready && LocalSpeech.mode([:])=="local","离线识别初始状态")
  try local.localSpeech.install(URL(fileURLWithPath:weights));try expect(local.localSpeech.ready,"模型校验并安装")
  do {try local.localSpeech.install(src);throw Problem("意外成功")}catch{try expect(error.localizedDescription.contains("校验未通过"),"拒绝错误模型且保留已安装版本")}
  let (mid,path)=try local.store.create();let spoken=ProcessInfo.processInfo.environment["SUJI_QA_SPEECH"].map{URL(fileURLWithPath:$0)} ?? src
  try makeCAF(spoken,path);try local.store.set(mid,["status":"待转写"])
  try await local.process(mid);let done=try local.store.detail(mid),txt=done["text"] as? String ?? ""
  try expect(done["status"] as? String=="已转写" && txt.contains("[00:00]") && (txt.contains("方案") || txt.contains("连接测试")) && fm.fileExists(atPath:path.path),"没有 API 或纪要模型时，保存真实中文离线逐字稿与录音")
  let later=try await local.localSpeech.transcribe(src,offset:360);try expect(later.contains("[06:00]"),"后续片段使用会议绝对时间")
  print("PASS real saved CAF → offline Whisper → history:",txt)
 }
 // Validate archiving independently of IME accuracy, with explicit fixture text only.
 if let weights = ProcessInfo.processInfo.environment["SUJI_QA_PARAFORMER"] {
    let qa = Desktop()
    qa.store = try Store(tmp.appendingPathComponent("paraformer-test-library"))
    let model = LocalSpeech(store: qa.store, kind: .paraformer)
    let (mid, recording) = try qa.store.create()
    try makeCAF(src, recording)
    let folder = try qa.store.folder(mid)
    let original = "上一版逐字稿"
    try original.write(to: folder.appendingPathComponent("逐字稿.txt"), atomically:true, encoding:.utf8)
    try qa.store.set(mid,["status":"已转写","transcriptionSource":["engine":"whisper.cpp"]])
    try qa.save(["asrEngine":"paraformer"])
    do { try await qa.process(mid,transcriptionOnly:true); throw Problem("意外成功") }
    catch { try expect(error.localizedDescription.contains("下载 Paraformer"), "缺失模型时提示下载") }
    try expect(try qa.store.detail(mid)["text"] as? String == original, "失败时保留已有逐字稿")
    try model.install(URL(fileURLWithPath:weights))
    do { try model.install(src); throw Problem("意外成功") }
    catch { try expect(error.localizedDescription.contains("校验未通过") && model.ready, "拒绝错误的 Paraformer 权重") }
    _ = try await qa.action("process",["id":mid,"transcriptionOnly":true])
    let detail = try qa.store.detail(mid)
    try expect((detail["text"] as? String ?? "").contains("连接测试"), "会议历史读回真实 Paraformer 逐字稿")
    try expect((detail["transcriptionSource"] as? Obj)?["engine"] as? String == "paraformer", "历史显示正确的模型来源")
    let copies = try fm.contentsOfDirectory(at:folder.appendingPathComponent("逐字稿备份"),includingPropertiesForKeys:nil)
    let backedUp = try copies.first.map { try String(contentsOf:$0,encoding:.utf8) }; try expect(copies.count == 1 && backedUp == original, "原逐字稿可恢复")
    try expect(try await model.transcribe(src,offset:360).contains("[06:00]"), "Paraformer 继承会议时间偏移")
    let legacyStatus=try await qa.action("config",[:]) as? Obj
    try expect(legacyStatus?["speechSetupSaved"] as? Bool==true && legacyStatus?["speechVerification"] as? String != nil,"用实际历史识别结果恢复已保存的本机模型验证状态")
    let missing=folder.appendingPathComponent("test-missing-model.onnx")
    try fm.moveItem(at:model.model,to:missing)
    let missingStatus=try await qa.action("config",[:]) as? Obj
    try expect(missingStatus?["speechVerification"]==nil && missingStatus?["speechSetupSaved"] as? Bool==false,"移除权重后设置展开并取消绿勾")
    try fm.moveItem(at:missing,to:model.model)
    print("PASS Paraformer install, replacement, backup, readback, timestamps")
 }
 let legacy=Desktop()
 legacy.store=try Store(tmp.appendingPathComponent("legacy-speech-config"))
 try writeObj(["asrEngine":"doubao","asrURL":"https://unused.invalid","auto":true],legacy.store.configURL)
 let migrated=try legacy.store.config()
 try expect(migrated["asrEngine"] as? String=="paraformer" && migrated["auto"] as? Bool==false,"旧听写配置切换成本机离线并恢复手动处理")
 do{_=try await legacy.action("imePrepare",[:]);throw Problem("意外成功")}catch{try expect(error.localizedDescription.contains("未知操作"),"已下线的听写入口不能触发")}
 try expect(!fm.fileExists(atPath:Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/MeetingMic").path),"发行包无虚拟麦克风")
 let extra=try Store(tmp.appendingPathComponent("doubao-history-fixture"));let (e,ec)=try extra.create();try makeCAF(src,ec);let history=DoubaoHistory(store:extra,id:e)
 let folder=try extra.folder(e),old=folder.appendingPathComponent("逐字稿.txt"),mins=folder.appendingPathComponent("会议纪要.txt")
 try "已有稿".write(to:old,atomically:true,encoding:.utf8);try "原纪要".write(to:mins,atomically:true,encoding:.utf8)
 do{_=try history.confirm("",index:0);throw Problem("意外成功")}catch{try expect(error.localizedDescription.contains("没有返回"),"拒绝空听写")}
 try expect(try history.confirm("人工验收样例",index:0),"完整段归档");try expect(try extra.detail(e)["doubaoComplete"] as? Bool==true,"历史显示独立豆包稿")
 try expect(try String(contentsOf:old)=="已有稿" && String(contentsOf:mins)=="原纪要","保留已有逐字稿与纪要")
 do{_=try history.confirm("重复提交",index:0);throw Problem("意外成功")}catch{try expect(error.localizedDescription.contains("已保存"),"防止重复保存")}
 let (single,sclip)=try extra.create();try makeCAF(src,sclip);let h2=DoubaoHistory(store:extra,id:single)
 _=try h2.confirm("新的人工验收样例",index:0);try expect(try extra.detail(single)["status"] as? String=="已转写","无原稿时进入正常纪要流程");print("PASS reviewed text, independent sidecar, existing transcripts and minutes preserved, duplicate / empty rejected.")
 let (wholeID,wClip)=try extra.create();try makeCAF(src,wClip);let wholeHistory=DoubaoHistory(store:extra,id:wholeID)
 try wholeHistory.publishWhole("整段听写验收样例");try expect(try Store(extra.root).detail(wholeID)["doubao"] as? String=="整段听写验收样例","重开整场豆包稿时不伪造分段")
 do{try wholeHistory.publishWhole("不同的新文本");throw Problem("意外成功")}catch{try expect(error.localizedDescription.contains("未覆盖"),"既有整场豆包稿不覆盖")}
 // No private audio or real virtual devices in these probe tests.
 let probe=DoubaoProbe();probe.inputUID={nil};probe.isDoubao={true}
 do{_=try await probe.run();throw Problem("意外成功")}catch{try expect(error.localizedDescription.contains("BlackHole"),"没有专用虚拟设备时不播放样音")}
 probe.inputUID={"BlackHole2ch_UID"};probe.isDoubao={false}
 do{_=try await probe.run();throw Problem("意外成功")}catch{try expect(error.localizedDescription.contains("切换为豆包"),"未选择豆包时不播放")}
 probe.isDoubao={true};let pending=Task{try await probe.run()};try await Task.sleep(nanoseconds:60_000_000);probe.stop()
 do{_=try await pending.value;throw Problem("意外成功")}catch is CancellationError{}
 print("PASS Doubao sample-only probe rejects unavailable routes and cancels before playback.")
 let url="http://127.0.0.1:"+port;var cfg:Obj=["mode":"api","asrURL":url+"/speech","asrModel":"test","fileField":"clip","modelField":"engine","asrPath":"result.text","llmURL":url+"/model","llmModel":"test","llmPath":"choices.0.message.content","asrHeaders":"{\"X-Test-Key\":\"fixture\"}","llmHeaders":"{\"X-Test-Key\":\"fixture\"}"]
 try await checkMediaImport(tmp,cfg,src)
 try await checkAutomatic(tmp,cfg,whole)
 try app.save(cfg);try expect(!(try String(contentsOf:store.configURL)).contains("fixture"),"凭据不会写入明文配置")
 var test=try await app.action("test",["config":cfg,"target":"asr"]);try expect(String(describing:test).contains("周五"),"multipart 转写测试")
 var other=cfg;other["asrURL"]=url+"/speech-json";other["asrFormat"]="json";other["asrBody"]="{\"payload\":{\"bytes\":\"{audio_base64}\"}}"
 test=try await app.action("test",["config":other,"target":"asr"]);try expect(String(describing:test).contains("连接测试"),"Base64 JSON 测试")
 let speechAPI=Desktop()
 speechAPI.store=try Store(tmp.appendingPathComponent("speech-api-settings"));speechAPI.vault=FixtureVault()
 _=try await speechAPI.action("test",["config":cfg,"target":"asr"])
 let savedAPI=try speechAPI.save(cfg,fromSpeech:true)
 try expect(savedAPI["speechVerified"] as? Bool==true && savedAPI["speechSaved"] as? Bool==true,"已测试的 API 保存绿色状态")
 var changedPath=cfg;changedPath["asrPath"]="new.result"
 try expect(try speechAPI.save(changedPath,fromSpeech:true)["speechVerified"] as? Bool==false,"换返回字段后取消 API 验证状态")
 var changedHeaders=cfg;changedHeaders["asrHeaders"]="{\"X-Test-Key\":\"changed\"}"
 try expect(try speechAPI.save(changedHeaders,fromSpeech:true)["speechVerified"] as? Bool==false,"更换鉴权后需重新测试")
 test=try await app.action("test",["config":cfg,"target":"llm"]);try expect(String(describing:test).contains("连接成功"),"API 校验串")
 var bad=cfg;bad["asrURL"]=url+"/unavailable";try app.save(bad)
 do{try await app.process(id);throw Problem("意外成功")}catch{try expect(error.localizedDescription.contains("503"),"失败可重试")}
 try expect(fm.fileExists(atPath:clip.path),"API 失败不丢原录音");try app.save(cfg);try await app.process(id)
 let d=try store.detail(id);try expect(d["status"] as? String=="纪要已生成" && (d["text"] as? String ?? "").contains("[00:00]") && (d["minutes"] as? String ?? "").contains("- 周五提交说明。") && !(d["minutes"] as? String ?? "").contains("负责人"),"真实 HTTP 流程、本地回读")
 let reportFile=try store.folder(id).appendingPathComponent("会议纪要.html")
 let published=try String(contentsOf:reportFile,encoding:.utf8)
 try expect(published.contains("<!doctype html>") && published.contains("项目交付安排") && published.contains("录音 00:00") && published.contains("#mr-topic-1"),"生成时归档完整 HTML 与有依据的议题时间")
 try expect(published.contains("<h2>会议概览</h2>") && published.contains("mr-action-heading"),"独立显示概览和行动项")
 let legacyReport=MinutesReport(minutes:"会议摘要\n旧内容 <script>hi</script>\n待办\n- 跟进",meta:["title":"旧会议"],transcript:"")
 try expect(legacyReport.body.contains("旧内容 &lt;script&gt;") && !legacyReport.body.contains("<script>") && legacyReport.body.contains("mr-topic-2"),"历史纯文本与转义")
 try expect(MinutesReport(minutes:"### 摘要\n会议记录\n### 决议\n同意。",meta:[:],transcript:"").body.contains("mr-topic-2"),"旧版三级标题生成大纲")
 let unverified=MinutesReport(minutes:"## [02:13] 交付\n正文",meta:[:],transcript:"[00:00] 开始")
 try expect(!unverified.body.contains("02:13"),"无源时间不会成为时间标记")
 let longNotes="# 中文会议导出\n概览。\n"+(1...14).map{"## 第\($0)项安排\n本段保留决定和依据。\n### 执行细节\n- "+String(repeating:"检查交付计划及现有资源。",count:15)}.joined(separator:"\n")
 let printable=MinutesReport(minutes:longNotes,meta:[:],transcript:"")
 let pdfURL=tmp.appendingPathComponent("minutes-export.pdf")
 try await ReportPrinter().write(printable.html(styles:app.reportStyles()),to:pdfURL)
 let pdf=PDFDocument(url:pdfURL)
 let extracted=(pdf?.string ?? "").filter{!$0.isWhitespace}
 try expect((pdf?.pageCount ?? 0)>1 && extracted.contains("中文会议导出") && extracted.components(separatedBy:"检查交付计划及现有资源").count>180 && extracted.contains("第14项安排"),"多页 PDF 可检索且保留末页正文")
 print("PASS standalone HTML, legacy text, escaped markup, source timestamps, searchable paginated PDF.")
 try expect(currentMinutesPrompt("为未参会的同事写中文纪要。保留用户的设置")=="保留用户的设置","已保存的旧提示词仅移除原开头")
 // Exercise the persisted prompts through both production model paths.
 let promptApp=Desktop();promptApp.store=try Store(tmp.appendingPathComponent("prompt-settings"));promptApp.vault=FixtureVault()
 let (promptID,_)=try promptApp.store.create()
 try promptApp.store.set(promptID,["status":"已转写"])
 let promptFolder=try promptApp.store.folder(promptID)
 try "项目计划周五交付。".write(to:promptFolder.appendingPathComponent("逐字稿.txt"),atomically:true,encoding:.utf8)
 _=try await promptApp.action("savePrompt",["prompt":"列出交付日期 LINK-GLOBAL"])
 try promptApp.save(cfg)
 try await promptApp.process(promptID)
 try expect(try promptApp.store.detail(promptID)["minutes"] as? String=="LINK-GLOBAL","API 收到全局提示词")
 _=try await promptApp.action("savePrompt",["id":promptID,"prompt":"只写待办 LINK-MEETING"])
 try expect(try promptApp.store.detail(promptID)["minutes"] as? String=="LINK-GLOBAL","保存本场提示词保留现有纪要")
 try promptApp.save(["mode":"cli","cliPath":"/bin/cat","cliArgs":"[]"])
 try await promptApp.process(promptID)
 let echoed=try promptApp.store.detail(promptID)["minutes"] as? String ?? ""
 try expect(echoed.contains("LINK-MEETING") && echoed.contains("项目计划周五交付。") && !echoed.contains("LINK-GLOBAL"),"CLI 同时收到本场提示词和逐字稿")
 _=try await promptApp.action("savePrompt",["id":promptID,"inherit":true])
 try await promptApp.process(promptID)
 try expect((try promptApp.store.detail(promptID)["minutes"] as? String)?.contains("LINK-GLOBAL")==true,"本场可恢复跟随默认提示词")
 var promptCalls=0
 _=try await generateMinutes(String(repeating:"会议纪要。",count:1800),instruction:"按风险分组"){part in
  try expect(part.contains("按风险分组"),"分段和汇总均收到自定义提示词");promptCalls+=1;return "风险待确认。"
 }
 try expect(promptCalls>=3,"长会议覆盖分段和汇总")
 print("PASS global and per-meeting prompts, native persistence, real CLI and HTTP, long transcript and existing minutes.")
 cfg["mode"]="cli";cfg["cliPath"]="/usr/bin/awk"; cfg["cliArgs"]=#"["/^LINK-/{print}"]"#
 test=try await app.action("test",["config":cfg,"target":"llm"]);try expect(String(describing:test).contains("连接成功"),"真实 CLI 校验串")
 let bins=tmp.appendingPathComponent("cli-fixtures");try directory(bins)
 for command in ["codex","claude","company-minutes"] {
  let file=bins.appendingPathComponent(command)
  try "#!/bin/sh\ntouch unexpectedly-invoked\n".write(to:file,atomically:true,encoding:.utf8)
  try fm.setAttributes([.posixPermissions:0o755],ofItemAtPath:file.path)
 }
 try directory(bins.appendingPathComponent("gemini"))
 let inventory=CLIDiscovery(directories:[".",bins.path,bins.path])
 let found=inventory.candidates()
 try expect(found.map{$0.tool.command}==["codex","claude"] && inventory.directories.count==1,"只列出真实可执行文件，排除目录、重复和相对搜索路径")
 try expect(inventory.resolve("company-minutes")==bins.appendingPathComponent("company-minutes").path && inventory.resolve("./company-minutes")==nil,"按命令名查找自定义 CLI")
 cfg["cliPath"]="awk"
 test=try await app.action("test",["config":cfg,"target":"llm"]);try expect(String(describing:test).contains("连接成功"),"自定义命令名的实际调用")
 let literal="两行\n$(whoami) 和 {model}";cfg["cliPath"]="/usr/bin/printf";cfg["cliArgs"]=#"["%s","{prompt}"]"#
 let result=try await app.api.model(cfg,auth:"",prompt:literal);try expect(result==literal,"参数无 shell 展开")
 let kimiPrinter=tmp.appendingPathComponent("kimi")
 try "#!/bin/sh\n/usr/bin/printf '• First paragraph\\n\\n• Second paragraph\\n'\n".write(to:kimiPrinter,atomically:true,encoding:.utf8)
 try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:kimiPrinter.path)
 cfg["cliPath"]=kimiPrinter.path
 try expect(try runCLI(cfg,"测试")=="First paragraph\n\nSecond paragraph","移除 Kimi 输出格式中的前缀并保留段落")
 let chunks=partition(String(repeating:"这段话需要保留。",count:2500),limit:7000);try expect(chunks.count>1 && chunks.joined()==String(repeating:"这段话需要保留。",count:2500),"长会议完整切段")
 let last=tmp.appendingPathComponent("last.wav");let a=try AVAudioFile(forReading:clip);try makeClip(a,seconds:1,number:2,to:last);let t=try AVAudioFile(forReading:last);try expect(t.length==a.length-32000,"尾段保留准确")
 // Exercise cold launch intent delivery without installing a login item or listening to the microphone.
 let shortcut=Shortcuts(store);try shortcut.write(["enabled":true]);let q=store.root.appendingPathComponent("KeyEvents");try directory(q)
 for (n,age) in [(1,100),(2,1),(3,0)]{try (["time":Date().timeIntervalSince1970-Double(age)] as NSDictionary).write(to:q.appendingPathComponent("\(n).plist"))}
 try expect(shortcut.consume()==2 && shortcut.consume()==0,"过期事件忽略，每次按键只消费一次");try shortcut.write(["enabled":false])
 app.requestMic={true};app.makeCapture={url,_ in SampleCapture(whole,url)}
 _=try await app.action("setAutoMinutes",["enabled":false])
 try shortcut.write(["enabled":true]);try (["time":Date().timeIntervalSince1970] as NSDictionary).write(to:q.appendingPathComponent("cold.plist"))
 // A test-only running indicator keeps the login helper out of production settings.
 app.applicationDidFinishLaunching(Notification(name:NSApplication.didFinishLaunchingNotification));try expect(app.settings==nil,"启动不创建 WebKit 设置页")
 for _ in 0..<50 where app.current==nil{try await Task.sleep(nanoseconds:20_000_000)}
 try expect(app.current != nil,"冷启动按键直接录音")
 let skipped=app.current!,shortBin=tmp.appendingPathComponent("hotkey-filtered")
 try directory(shortBin);app.moveToTrash={u in try fm.moveItem(at:u,to:shortBin.appendingPathComponent(u.lastPathComponent))}
 try (["time":Date().timeIntervalSince1970] as NSDictionary).write(to:q.appendingPathComponent("mispress.plist"));app.onHotKey()
 try expect(app.current==nil && !store.list().contains{($0["id"] as? String)==skipped} && fm.fileExists(atPath:shortBin.appendingPathComponent(skipped+"/recording.caf").path),"冷启动误按不会留下历史记录")
 _=try await app.action("saveRecordingFilter",["seconds":0])
 app.startFromUI()
 for _ in 0..<80 where app.current==nil{try await Task.sleep(nanoseconds:20_000_000)}
 try expect(app.current != nil,"点击开始录音")
 let hotID=app.current!
 try (["time":Date().timeIntervalSince1970] as NSDictionary).write(to:q.appendingPathComponent("stop.plist"));app.onHotKey();try expect(app.current==nil && (try store.meta(hotID)["status"] as? String)=="待转写","相同按键停止并保存")
 try (["time":Date().timeIntervalSince1970] as NSDictionary).write(to:q.appendingPathComponent("warm.plist"));app.onHotKey()
 for _ in 0..<50 where app.current==nil{try await Task.sleep(nanoseconds:20_000_000)}
 try expect(app.current != nil,"打开窗口时快捷键直接录音");try await Task.sleep(nanoseconds:800_000_000)
 if let snap=CGWindowListCreateImage(.null,.optionIncludingWindow,CGWindowID(app.mainWindow.windowNumber),.boundsIgnoreFraming){try NSBitmapImageRep(cgImage:snap).representation(using:.png,properties:[:])?.write(to:tmp.appendingPathComponent("panel.png"))}
 let w=app.mainWindow!,recordID=app.current!
 let initialFrame=w.frame
 let space=w.screen?.visibleFrame ?? w.frame
 let settingsSize=NSSize(width:min(1000,max(min(initialFrame.width,space.width),space.width-24)),height:min(720,max(min(initialFrame.height,space.height),space.height-24)))
 func finishTurn()async throws->[CGFloat]{
  var samples=[w.frame.width]
  for _ in 0..<180 where app.cards.isTurning{try await Task.sleep(nanoseconds:10_000_000);samples.append(w.frame.width)}
  try expect(!app.cards.isTurning,"翻卡已结束");return samples
 }
 app.showSettings()
 if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion{
  try await Task.sleep(nanoseconds:165_000_000)
  if app.cards.isTurning {
   let back=app.settingsCard?.layer,front=app.panel.layer
   try expect((back?.presentation()?.opacity ?? back?.opacity)==0 && (front?.presentation()?.opacity ?? front?.opacity)==0,"翻转中途隐藏两面的实际内容")
   try expect(app.cards.layer?.sublayers?.contains(where:{$0.animation(forKey:"glass.turn") != nil})==true,"中途仅合成玻璃卡片")
  }
 }
 let growth=try await finishTurn()
 try expect(app.settingsWindow===w && w.frame.size==settingsSize && app.current==recordID,"同一窗口放大到设置，录音继续")
 try expect(Set(growth).count<=2,"翻转期间不逐帧调整系统窗口尺寸")
 for _ in 0..<80 where app.settings==nil{try await Task.sleep(nanoseconds:20_000_000)}
 try expect(app.settings?.bounds.width==settingsSize.width,"网页使用最终排版宽度")
 app.showRecorder();let shrink=try await finishTurn()
 try expect(shrink==shrink.sorted(by:>) && w.frame==initialFrame && app.current==recordID,"原位缩回录音并还原位置")
 app.showSettings();try await Task.sleep(nanoseconds:90_000_000);app.showRecorder();_=try await finishTurn()
 try expect(w.frame==initialFrame && app.current==recordID,"进行中的翻转可以反向")
 print("PASS native flip/resize, distinct opening sizes:",Set(growth).count,"returning sizes:",Set(shrink).count)
 for b:NSWindow.ButtonType in [.closeButton,.miniaturizeButton]{guard let button=w.standardWindowButton(b) else{throw Problem("缺少系统按钮")};try expect(!button.isHiddenOrHasHiddenAncestor && button.isEnabled,"原生系统窗口按钮可见并启用")}
 w.standardWindowButton(.miniaturizeButton)?.performClick(nil)
 for _ in 0..<40 where !w.isMiniaturized{try await Task.sleep(nanoseconds:25_000_000)}
 try expect(w.isMiniaturized && app.current==recordID,"最小化时录音继续")
 app.revealMain();for _ in 0..<40 where w.isMiniaturized{try await Task.sleep(nanoseconds:25_000_000)}
 w.performClose(nil);guard let first=app.closeAlert else{throw Problem("缺少关闭确认")};first.buttons[0].performClick(nil)
 for _ in 0..<40 where app.closeAlert != nil{try await Task.sleep(nanoseconds:25_000_000)}
 try expect(w.isVisible && app.current==recordID && app.closeAlert==nil,"取消关闭保留当前录音")
 w.performClose(nil);guard let second=app.closeAlert else{throw Problem("缺少保存确认")};second.buttons[1].performClick(nil)
 for _ in 0..<80 where w.isVisible{try await Task.sleep(nanoseconds:25_000_000)}
 try expect(!w.isVisible && app.current==nil && (try store.meta(recordID)["status"] as? String)=="待转写","完成并关闭后已归档")
 app.revealMain();w.performClose(nil);try expect(!w.isVisible && app.closeAlert==nil,"空闲时直接关闭")
 app.revealMain();_=try await app.shortcuts.save(["enabled":false,"label":"⌥R","mods":2048,"code":15])
 print("PASS native traffic lights, uninterrupted minimized capture, cancel and save-before-close, idle close.")
 try store.set(id,["time":Date().addingTimeInterval(-86400).timeIntervalSince1970,"title":"每周产品例会"]);try store.set(hotID,["title":"设计评审"]);try store.set(recordID,["title":"客户端发布讨论"])
 app.showSettings();_=try await finishTurn();for _ in 0..<80 where app.settings==nil{try await Task.sleep(nanoseconds:20_000_000)};let web=app.settings!
 for _ in 0..<80{if (try? await web.evaluateJavaScript("document.querySelectorAll('.meeting').length") as? Int)==3{break};try await Task.sleep(nanoseconds:100_000_000)}
 try expect(try await web.evaluateJavaScript("document.querySelectorAll('.meeting').length===3 && !$('reload')") as? Bool==true,"原生窗口自动加载会议历史")
 func snap(_ name:String)async throws{
  try await Task.sleep(nanoseconds:110_000_000)
  let img=try await web.takeSnapshot(configuration:nil)
  guard let tiff=img.tiffRepresentation,let rep=NSBitmapImageRep(data:tiff),let data=rep.representation(using:.png,properties:[:]) else{throw Problem("设置预览失败")}
  try data.write(to:tmp.appendingPathComponent("settings-"+name+".png"))
  if let window=app.settingsWindow,let snap=CGWindowListCreateImage(.null,.optionIncludingWindow,CGWindowID(window.windowNumber),[.boundsIgnoreFraming,.nominalResolution]){
   try NSBitmapImageRep(cgImage:snap).representation(using:.png,properties:[:])?.write(to:tmp.appendingPathComponent("window-"+name+".png"))
  }
 }
 try expect(try await web.evaluateJavaScript("document.querySelector('.water')?.getBoundingClientRect().width===innerWidth && getComputedStyle(document.querySelector('nav')).gridColumnStart!=='2' && Math.abs(document.querySelector('nav').getBoundingClientRect().right-document.querySelector('main').getBoundingClientRect().left)<1 && innerWidth===\(Int(settingsSize.width))") as? Bool==true,"水波背景覆盖两栏")
 _=try await web.evaluateJavaScript("window.testWaterImage=new Image();testWaterImage.src='water/0.jpg';true")
 for _ in 0..<60{if try await web.evaluateJavaScript("testWaterImage.complete") as? Bool==true{break};try await Task.sleep(nanoseconds:30_000_000)}
 let imageWidth=try await web.evaluateJavaScript("testWaterImage.naturalWidth") as? NSNumber
 try expect(imageWidth?.intValue==128,"加载主界面的水波纹理 "+String(describing:imageWidth))
 try expect(try await web.evaluateJavaScript("$('filterSeconds').value==='0' && $('filterBadge').textContent==='已关闭'") as? Bool==true,"历史中显示已保存的短录音规则")
 _=try await web.evaluateJavaScript("$('shortFilter').open=true;$('filterSeconds').value='8';$('filterSeconds').dispatchEvent(new Event('input'));$('saveFilter').click();true")
 for _ in 0..<80 where ShortRecordingFilter.limit(in:try store.config()) != 8 {try await Task.sleep(nanoseconds:20_000_000)}
 try expect(ShortRecordingFilter.limit(in:try store.config())==8,"设置页可保存自定义秒数")
 for _ in 0..<60 {if try await web.evaluateJavaScript("$('filterBadge').textContent==='不足 8 秒' && $('filterStatus').textContent==='已保存'") as? Bool==true{break};try await Task.sleep(nanoseconds:20_000_000)}
 try expect(try await web.evaluateJavaScript("$('filterBadge').textContent==='不足 8 秒' && $('filterStatus').textContent==='已保存'") as? Bool==true,"过滤保存反馈")
 app.noticePermission={_ in "denied"}
 try await web.evaluateJavaScript("$('auto').click();true")
 let noticeSettings="!$('auto').disabled && !$('enableMinutesNotices').hidden && $('enableMinutesNotices').textContent==='通知设置' && !$('autoMinutesSetting').textContent.includes('模型')"
 for _ in 0..<80 {if try await web.evaluateJavaScript(noticeSettings) as? Bool==true{break};try await Task.sleep(nanoseconds:20_000_000)}
 let showsNoticeSettings=try await web.evaluateJavaScript(noticeSettings) as? Bool==true
 try expect(try store.config()["auto"] as? Bool==true && showsNoticeSettings,"会议历史只保留自动生成开关和所需的通知入口")
 var requestedHistoryNotice=false
 app.noticePermission={ask in
  if ask {requestedHistoryNotice=true}
  return requestedHistoryNotice ? "allowed" : "undecided"
 }
 _=try await web.evaluateJavaScript("window.refreshMinutesNoticeAction();true")
 for _ in 0..<80 {if try await web.evaluateJavaScript("$('enableMinutesNotices').textContent==='开启通知'") as? Bool==true{break};try await Task.sleep(nanoseconds:20_000_000)}
 _=try await web.evaluateJavaScript("$('enableMinutesNotices').click();true")
 for _ in 0..<80 where !requestedHistoryNotice {try await Task.sleep(nanoseconds:20_000_000)}
 try expect(requestedHistoryNotice,"旧用户可从会议历史的简短入口请求授权")
 _=try await web.evaluateJavaScript("$('auto').click();true")
 for _ in 0..<80 where (try store.config()["auto"] as? Bool) != false{try await Task.sleep(nanoseconds:20_000_000)}
 try await snap("short-filter")
 _=try await web.evaluateJavaScript("$('shortFilter').open=false;true")
 try expect(try await web.evaluateJavaScript("!$('importMedia').hidden && !$('importMedia').disabled && $('importCard').hidden") as? Bool==true,"会议历史提供音视频导入入口")
 try await snap("history")
 _=try await web.evaluateJavaScript("window.showMediaImport({name:'会议录像.mp4',percent:42,token:'test'});true")
 try expect(try await web.evaluateJavaScript("!$('importCard').hidden && $('importProgress').value===42 && $('importMedia').disabled") as? Bool==true,"提取进度可见，不能重复导入")
 _=try await web.evaluateJavaScript("window.showMediaImport({});true")
 if ProcessInfo.processInfo.environment["SUJI_GLASS_PREVIEW"]=="1",let window=app.settingsWindow{
  let dir=tmp.appendingPathComponent("glass-frames");try directory(dir)
  let animate=try await web.evaluateJavaScript("document.querySelector('.water i').getAnimations().length>0") as? Bool==true
  if animate{
   for n in 0..<72{
    _=try await web.evaluateJavaScript("for(const el of document.querySelector('.water').children){for(const a of el.getAnimations()){a.pause();a.currentTime="+String(n*250)+"}};true")
    try await Task.sleep(nanoseconds:75_000_000)
    if let cg=CGWindowListCreateImage(.null,.optionIncludingWindow,CGWindowID(window.windowNumber),[.boundsIgnoreFraming,.nominalResolution]){
     try NSBitmapImageRep(cgImage:cg).representation(using:.png,properties:[:])?.write(to:dir.appendingPathComponent(String(format:"%03d.png",n)))
    }
   }
   _=try await web.evaluateJavaScript("for(const el of document.querySelector('.water').children){for(const a of el.getAnimations()){a.play()}};true")
  }
 }
 try expect(w.frame.width==settingsSize.width && web.bounds.width==settingsSize.width && !w.styleMask.contains(.resizable),"设置放大后使用固定布局")
 try expect(try await web.evaluateJavaScript("document.querySelector('main').scrollWidth<=document.querySelector('main').clientWidth && document.querySelector('.meeting-row').getBoundingClientRect().right<=innerWidth") as? Bool==true,"紧凑窗口无横向溢出")
 _=try await web.evaluateJavaScript("$('navP').click();true")
 let draft=try await web.evaluateJavaScript("$('globalPrompt').value")
 _=try await web.evaluateJavaScript("$('globalPrompt').value='未保存的测试草稿';true")
 app.settingsCard!.bar.backButton.performClick(nil);app.showSettings();_=try await finishTurn()
 let retainedDraft=try await web.evaluateJavaScript("$('globalPrompt').value") as? String
 try expect(app.settings===web && retainedDraft=="未保存的测试草稿","翻面保留设置草稿")
 try await withCheckedThrowingContinuation { (done:CheckedContinuation<Void,Error>) in
  web.callAsyncJavaScript("document.getElementById('globalPrompt').value=draft;document.getElementById('navH').click();return true",arguments:["draft":draft],in:nil,in:.page){ result in
   done.resume(with:result.map{_ in ()})
  }
 }
 _=try await web.evaluateJavaScript("$('navP').click();true")
 try expect(try await web.evaluateJavaScript("""
 (()=>{const m=document.querySelector('main'),thumb=getComputedStyle(m,'::-webkit-scrollbar-thumb'),track=getComputedStyle(m,'::-webkit-scrollbar-track');return getComputedStyle(m,'::-webkit-scrollbar').width==='12px' && thumb.borderRadius==='999px' && track.backgroundColor==='rgba(0, 0, 0, 0)'})()
 """) as? Bool==true,"滚动条使用透明轨道和圆角滑块")
 _=try await web.evaluateJavaScript("$('navH').click();true")
 let bin=tmp.appendingPathComponent("simulated-trash");try directory(bin)
 app.moveToTrash={u in try fm.moveItem(at:u,to:bin.appendingPathComponent(u.lastPathComponent))}
 func clickJS(_ expr:String)async throws{_=try await web.evaluateJavaScript(expr+";true")}
 func waitFor(_ msg:String,_ fn:()async throws->Bool)async throws{
  for _ in 0..<120{if (try? await fn())==true{return};try await Task.sleep(nanoseconds:30_000_000)}
  throw Problem("验收超时 "+msg)
 }
 // Select by fixture ID while using the real list, detail, and AppKit sheet controls.
 let rowIndex=store.list().firstIndex{($0["id"] as? String)==id}!
 try await clickJS("document.querySelectorAll('.remove-row')[\(rowIndex)].click()")
 try await waitFor("列表删除弹窗"){app.trashAlert != nil}
 let cancel=app.trashAlert!;try expect(cancel.messageText.contains(try store.meta(id)["title"] as? String ?? "不存在"),"确认显示会议名")
 cancel.buttons[0].performClick(nil)
 try await waitFor("取消后可操作"){try await web.evaluateJavaScript("!document.querySelector('.remove-row').disabled") as? Bool==true}
 try expect(store.list().count==3 && fm.fileExists(atPath:clip.path),"取消不移走原录音")
 try await clickJS("document.querySelectorAll('.meeting')[\(rowIndex)].click()")
 try await waitFor("详情已打开"){try await web.evaluateJavaScript("!$('detail').hidden") as? Bool==true}
 try expect(try await web.evaluateJavaScript("!$('minutesReport').hidden && !$('reportActions').hidden && $('minutesReport').querySelectorAll('.mr-topic').length===1") as? Bool==true,"正常会议详情展示排版纪要和导出入口")
 try expect(try await web.evaluateJavaScript("!$('redoTranscription').hidden && $('redoTranscription').textContent.trim()==='重新转写' && $('redoTranscription').querySelector('use').getAttribute('href')==='#i-refresh'") as? Bool==true,"当前转写方式使用统一的按钮与刷新图标")
 let originalMinutes=try store.detail(id)["minutes"] as? String ?? ""
 let meetingFolder=try store.folder(id)
 let cachedFolders=try fm.contentsOfDirectory(at:meetingFolder,includingPropertiesForKeys:nil)
 let cachedFiles=cachedFolders.filter{$0.lastPathComponent.hasPrefix("转写进度-")}
  .map{$0.appendingPathComponent("0.txt")}
 guard let cached=cachedFiles.first(where:{ (try? String(contentsOf:$0,encoding:.utf8))?.contains("会议决定周五") == true }) else {
  throw Problem("未找到当前识别方式的成功缓存")
 }
 try "旧缓存不能被复用".write(to:cached,atomically:true,encoding:.utf8)
 try await clickJS("$('redoTranscription').click()")
 try await waitFor("重新转写后打开逐字稿"){try await web.evaluateJavaScript("$('tabT').getAttribute('aria-pressed')==='true' && $('document').textContent.includes('会议决定周五')") as? Bool==true}
 try expect(try store.detail(id)["minutes"] as? String==originalMinutes,"重新转写保留会议纪要")
 try expect(try !String(contentsOf:cached,encoding:.utf8).contains("旧缓存"),"从原录音重跑当前 ASR")
 try await clickJS("$('tabM').click();$('editMinutesBody').click()")
 try expect(try await web.evaluateJavaScript("!$('minutesEditorForm').hidden && $('minutesReport').hidden && $('saveMinutesBody').disabled && $('minutesEditorBody').value.includes('周五提交说明')") as? Bool==true,"纪要加载原文后可直接修正")
 try await clickJS("$('minutesEditorBody').value='不应保存';$('minutesEditorBody').dispatchEvent(new Event('input'));$('cancelMinutesBody').click()")
 try expect(try store.detail(id)["minutes"] as? String==originalMinutes,"取消不覆盖原纪要")
 try await clickJS("$('editMinutesBody').click();$('minutesEditorBody').value=$('minutesEditorBody').value.replace('周五提交说明','王敏确认提交说明');$('minutesEditorBody').dispatchEvent(new Event('input'));$('tabT').click();$('tabM').click()")
 try expect(try await web.evaluateJavaScript("$('minutesEditorBody').value.includes('王敏') && !$('saveMinutesBody').disabled && $('process').disabled") as? Bool==true,"切换标签保留修改草稿")
 try await clickJS("$('saveMinutesBody').click()")
 try await waitFor("保存后刷新纪要"){try await web.evaluateJavaScript("!$('minutesReport').hidden && $('minutesEditorForm').hidden && $('minutesReport').textContent.includes('王敏确认提交说明')") as? Bool==true}
 let revised=try Store(store.root).detail(id)
 let revisedHTML=try String(contentsOf:reportFile,encoding:.utf8)
 try expect((revised["minutes"] as? String ?? "").contains("王敏确认提交说明") && revisedHTML.contains("王敏确认提交说明"),"重新打开后正文与 HTML 同步")
 try expect((revised["text"] as? String ?? "").contains("会议决定周五"),"编辑纪要保留原逐字稿")
 do {
  try app.saveEditedMinutes("过期编辑",original:originalMinutes,for:id)
  throw Problem("意外接受了过期编辑")
 } catch {try expect(error.localizedDescription.contains("已更新"),"过期编辑不能覆盖修改")}
 try expect(try app.reportDetail(id)["syncPending"] as? Bool == true,"仅保存后稍后可同步")
 try await clickJS("$('process').click()")
 try await waitFor("同步修改"){try await web.evaluateJavaScript("!$('undoRegeneration').hidden && $('revisionStatus').textContent.includes('1 处') && !$('process').disabled") as? Bool==true}
 let synchronized=try Store(store.root).detail(id)
 try expect((synchronized["minutes"] as? String ?? "").components(separatedBy:"王敏确认提交说明").count==3,"只改一次也更新行动项")
 try expect(try String(contentsOf:reportFile,encoding:.utf8).contains("王敏确认提交说明") && (synchronized["text"] as? String)==(revised["text"] as? String),"HTML 同步，逐字稿不变")
 try await clickJS("$('undoRegeneration').click()")
 try await waitFor("撤销并保留手动修改"){try await web.evaluateJavaScript("doc.syncPending && $('undoRegeneration').hidden") as? Bool==true}
 try expect(try store.detail(id)["minutes"] as? String == revised["minutes"] as? String,"撤销只还原模型的修改")
 try await clickJS("$('editMinutesBody').click();$('minutesEditorBody').value=$('minutesEditorBody').value.replace('王敏','王珉');$('minutesEditorBody').dispatchEvent(new Event('input'));$('syncMinutesBody').scrollIntoView({block:'center'})")
 try await snap("edit-sync")
 try await clickJS("$('syncMinutesBody').click()")
 try await waitFor("一键保存并重新生成"){try await web.evaluateJavaScript("!$('undoRegeneration').hidden && doc.minutes.split('王珉确认提交说明').length===3") as? Bool==true}
 try await snap("edit-synced")
 print("PASS save only, regenerate related lines via HTTP, undo, edit and regenerate in one click, persistent Markdown and HTML.")
 print("PASS engine-neutral retranscription, editing/cancel, saved markdown and HTML, and stale-write protection.")
 // Exercise the longest real labels in both the expanded and constrained layouts.
 let originalWebSize=web.frame.size
 let redoWasHidden=try await web.evaluateJavaScript("$('redoTranscription').hidden") as? Bool ?? true
 try await clickJS("$('redoTranscription').hidden=false;fitMeetingActions()")
 let oneLine="""
 (nodes)=>{const boxes=nodes.map(e=>e.getBoundingClientRect());return boxes.every(r=>r.width>0 && Math.abs((r.top+r.bottom)-(boxes[0].top+boxes[0].bottom))<3 && r.right<=innerWidth+1)}
 """
 if settingsSize.width>=925{
  try expect(try await web.evaluateJavaScript("("+oneLine+")(['play','reveal','process','redoTranscription','deleteDetail'].map($)) && $('meetingMore').hidden") as? Bool==true,"五个会议操作同排且都在窗口内")
  try expect(try await web.evaluateJavaScript("("+oneLine+")([...$('reportActions').querySelectorAll('button[data-format]')])") as? Bool==true,"三种纪要导出格式同排")
  try await snap("detail-wide")
 }
 for width:CGFloat in [680,376]{
  web.setFrameSize(NSSize(width:width,height:originalWebSize.height))
  try await waitFor("窄窗口折叠次要操作"){try await web.evaluateJavaScript("innerWidth===\(Int(width)) && !$('meetingMore').hidden") as? Bool==true}
  try expect(try await web.evaluateJavaScript("("+oneLine+")([$('play'),$('process'),$('meetingMore').querySelector('summary')]) && document.querySelector('main').scrollWidth<=document.querySelector('main').clientWidth+1") as? Bool==true,"窄屏操作同排且整页不横向溢出")
  try await clickJS("$('meetingMore').querySelector('summary').click()")
  try expect(try await web.evaluateJavaScript("['reveal','redoTranscription','deleteDetail'].every(id=>{const r=$(id).getBoundingClientRect();return $('meetingExtra').contains($(id))&&r.width>0&&r.left>=0&&r.right<=innerWidth})") as? Bool==true,"更多中保留显示原录音、重新转写及删除")
  try await clickJS("$('meetingMore').dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true}))")
  try expect(try await web.evaluateJavaScript("!$('meetingMore').open && document.activeElement===$('meetingMore').querySelector('summary')") as? Bool==true,"Esc 关闭更多并还原键盘焦点")
 }
 web.setFrameSize(originalWebSize)
 try await waitFor("恢复设置页宽度"){try await web.evaluateJavaScript("innerWidth===\(Int(originalWebSize.width))") as? Bool==true}
 try await clickJS("$('redoTranscription').hidden="+(redoWasHidden ? "true":"false")+";fitMeetingActions()")
 print("PASS meeting toolbar, wide exports and compact disclosure at 680 and 376 points.")
 try await clickJS("$('minutesReport').querySelector('.mr-outline a').click();$('minutesReport').querySelector('.mr-topic label').click()")
 try expect(try await web.evaluateJavaScript("getComputedStyle($('minutesReport').querySelector('.mr-body')).display==='none'") as? Bool==true,"大纲可跳转且议题可收起")
 try await clickJS("$('reportActions').querySelector('[data-format=html]').click()")
 try await waitFor("系统保存面板"){app.settingsWindow?.attachedSheet is NSSavePanel}
 (app.settingsWindow?.attachedSheet as? NSSavePanel)?.cancel(nil)
 try await waitFor("取消导出"){try await web.evaluateJavaScript("!$('reportActions').querySelector('button[data-format]').disabled") as? Bool==true}
 try await clickJS("$('tabT').click()")
 try expect(try await web.evaluateJavaScript("$('reportActions').hidden && !$('document').hidden") as? Bool==true,"逐字稿保持独立")
 try await clickJS("$('tabM').click()")
 app.jobs.insert(id);do{_=try await app.action("trashMeeting",["id":id]);throw Problem("不应删除处理中会议")}catch{try expect(error.localizedDescription.contains("处理完成"),"处理中禁止删除")};app.jobs.remove(id)
 try await clickJS("$('deleteDetail').click()");try await waitFor("详情删除弹窗"){app.trashAlert != nil}
 app.trashAlert!.buttons[1].performClick(nil)
 try await waitFor("会议列表更新"){try await web.evaluateJavaScript("!$('list').hidden && document.querySelectorAll('.meeting').length===2 && $('notice').textContent.includes('废纸篓')") as? Bool==true}
 let moved=bin.appendingPathComponent(id);for name in ["recording.caf","逐字稿.txt","会议纪要.txt","meeting.json"]{try expect(fm.fileExists(atPath:moved.appendingPathComponent(name).path),"整场会议移入测试回收目录")}
 try fm.moveItem(at:moved,to:store.folder(id));try await clickJS("$('navP').click();$('navH').click()")
 try await waitFor("恢复后列表更新"){try await web.evaluateJavaScript("document.querySelectorAll('.meeting').length===3") as? Bool==true}
 print("PASS delete from history/detail, native cancel and confirm, busy protection, all original files moved together, restore and refresh, narrow layout.")
 _=try await web.evaluateJavaScript("document.getElementById('navC').click();document.getElementById('tabA').click(); true");try await Task.sleep(nanoseconds:220_000_000)
 func checkChoice(_ expression:String,_ message:String)async throws{
  try expect(try await web.evaluateJavaScript(expression) as? Bool == true,message)
 }
 try await clickJS("$('navP').click()")
 try await checkChoice("!$('prompts').hidden && $('globalPrompt').value.startsWith('开头用一段话') && $('globalPrompt').value.includes('待确认') && $('savePrompt').disabled","预填内置纪要提示词")
 try await snap("prompt-config")
 try await clickJS("$('globalPrompt').value='请列出决定和负责人';$('globalPrompt').dispatchEvent(new Event('input'));$('savePrompt').click()")
 try await waitFor("全局提示词保存"){try store.config()["minutesPrompt"] as? String=="请列出决定和负责人"}
 try await clickJS("$('navH').click();document.querySelectorAll('.meeting')[\(rowIndex)].click()")
 try await waitFor("本场提示词入口"){try await web.evaluateJavaScript("!$('detail').hidden && !$('meetingPromptPanel').hidden") as? Bool==true}
 try await clickJS("$('meetingPromptPanel').open=true;$('useMeetingPrompt').click()")
 try await checkChoice("$('meetingPromptText').value==='请列出决定和负责人'","本场预填全局写法")
 try await clickJS("$('meetingPromptText').value='只列行动项';$('meetingPromptText').dispatchEvent(new Event('input'));$('saveMeetingPrompt').click()")
 try await waitFor("本场保存"){try store.meta(id)["minutesPrompt"] as? String=="只列行动项"}
 try await clickJS("$('navC').click()")
 try await checkChoice("$('navC').textContent==='模型配置' && !$('scanCLI') && !document.querySelector('.cli-test')","精简导航和测试入口")
 try await clickJS("$('tabL').click();$('mode').value='cli';modelUI();$('cliPath').value='company-minutes';setArguments('[]')")
 try await clickJS("loadCLIs(true)")
 try await waitFor("CLI 重新检测"){try await web.evaluateJavaScript("$('minutesCLI').getAttribute('aria-busy')==='false'") as? Bool==true}
 try await checkChoice("$('cliPath').value==='company-minutes' && cfg().cliArgs==='[]'","重新检测保留自定义表单")
 try await clickJS("window.qaCLI=command=>{$('minutesCLI').value=command;$('minutesCLI').dispatchEvent(new Event('change',{bubbles:true}))}")
 if try await web.evaluateJavaScript("cliChoices.length>0") as? Bool==true {
  try await clickJS("qaCLI(cliChoices[0].command)")
  try await checkChoice("$('minutesCLI').value===cliChoices[0].command && $('cliPath').value.startsWith('/') && Array.isArray(JSON.parse(cfg().cliArgs))","选择候选后同步命令和参数")
 }
 var openedCLI: URL?
 app.launchCLISetupTerminal={url in openedCLI=url}
 try await waitFor("内置安装清单"){try await web.evaluateJavaScript("cliSetupOptions.length===9 && ['qwen','kimi','codex','claude','custom'].every(id=>[...$('minutesCLI').options].some(o=>o.value===id))") as? Bool==true}
 try await clickJS("qaCLI('codex');$('startCLISetupButton').click()")
 try await waitFor("终端启动请求"){if openedCLI==nil{return false};return try await web.evaluateJavaScript("!launchingCLISetup") as? Bool==true}
 try await checkChoice("""
  $('cliSetupStatus').textContent.includes('测试连接') && !$('refreshCLISetup').hidden &&
  ['startCLISetupButton','cliSetupStatus','refreshCLISetup'].every(id=>getComputedStyle($(id)).whiteSpace==='nowrap') &&
  $('startCLISetupButton').getBoundingClientRect().top===$('refreshCLISetup').getBoundingClientRect().top
  ""","登录提示与操作按钮保持单行显示")
 let generated=try String(contentsOf:openedCLI!,encoding:.utf8)
 try expect(generated.contains("chatgpt.com/codex/install.sh") && generated.contains("$executable\" login"),"内置 Codex 使用官方安装及登录命令")
 try fm.removeItem(at:openedCLI!.deletingLastPathComponent());openedCLI=nil
 try await clickJS("drawCLIs([{name:'Codex',command:'codex',path:'/qa/codex',args:['exec','-']}])")
 try await checkChoice("$('cliPath').value==='/qa/codex' && $('cliSetupStatus').textContent.includes('测试连接')","检测到新工具后填入配置并提示测试")
 try await checkChoice("!$('minutesCLI-option-codex').classList.contains('choice-muted') && $('minutesCLI-option-qwen').classList.contains('choice-muted')","可安装工具用浅灰，已安装工具用深色")
 do {_=try await app.action("startCLISetup",["command":"codex; anything"]);throw Problem("意外执行")}catch{try expect(openedCLI==nil && error.localizedDescription.contains("请选择"),"拒绝非预设的安装命令")}
 // Drive the same card and native nonce check as a detected vendor CLI using a local executable.
 try await clickJS("drawCLIs([{name:'Claude Code',command:'claude',path:'/qa/claude',args:['-p','--tools','', 'two words']}]);qaCLI('claude')")
 try await checkChoice("!$('cliAdvanced').open && Array.from($('cliArgList').querySelectorAll('textarea'),x=>x.value).join('|')==='-p|--tools||two words'","预设参数保留空值与带空格的参数")
 try await clickJS("drawCLIs([{name:'测试 CLI',command:'awk',path:'/usr/bin/awk',args:['/^LINK-/{print}']}]);qaCLI(cliChoices[0].command);$('testL').click()")
 try await waitFor("测试后绿勾"){try await web.evaluateJavaScript("!$('cliVerified').hidden && !$('save').disabled") as? Bool==true}
 try await checkChoice("$('minutesTick').hidden && !$('minutesEditor').hidden && $('testLResult').textContent.includes('待保存')","只有 CLI 卡片已通过")
 try await snap("cli-verified")
 try await clickJS("$('save').click()")
 try await waitFor("保存后折叠"){try await web.evaluateJavaScript("$('minutesEditor').hidden && !$('minutesTick').hidden && !$('minutesSummary').hidden && $('configFooter').hidden && $('minutesName').textContent==='测试 CLI'") as? Bool==true}
 try await checkChoice("""
  ['tabL','tabA'].every(id=>getComputedStyle($(id)).position==='relative') &&
  ['minutesTick','speechTick'].every(id=>{
   const badge=getComputedStyle($(id));
   return badge.position==='absolute' && badge.right==='4px' && badge.top==='2px' && badge.color==='rgb(35, 121, 91)';
  }) && getComputedStyle($('tabL')).color==='rgb(32, 36, 71)'
  ""","模型标签保留原色，验证标记放在右上角")
 try await snap("cli-saved")
 try await clickJS("$('tabA').click()")
 try await checkChoice("!$('configFooter').hidden","录音转写可独立保存")
 try await clickJS("$('tabL').click();$('editMinutes').click();$('cliAdvanced').open=true;$('cliArgList').querySelector('button').click()")
 try await checkChoice("!$('minutesEditor').hidden && $('minutesTick').hidden && $('cliVerified').hidden","编辑参数时清除旧配置的标记")
 try await clickJS("$('testL').click()")
 try await waitFor("错误参数不通过"){try await web.evaluateJavaScript("!$('save').disabled && $('testLResult').textContent.includes('CLI') && $('cliVerified').hidden") as? Bool==true}
 try await clickJS("$('addArg').click();let arg=$('cliArgList').querySelector('textarea');arg.value='/^LINK-/{print}';arg.dispatchEvent(new Event('input',{bubbles:true}))")
 try await checkChoice("!$('minutesTick').hidden && !$('cliVerified').hidden","另一组参数失败不改变已保存的验证结果")
 _=try await web.evaluateJavaScript("window.qaPreviousPage=true")
 _=web.reload()
 try await waitFor("重开恢复"){try await web.evaluateJavaScript("!window.qaPreviousPage && typeof $==='function' && document.getElementById('minutesEditor')?.hidden && !document.getElementById('minutesTick').hidden && document.getElementById('minutesCLI').getAttribute('aria-busy')==='false'") as? Bool==true}
 try await clickJS("$('navC').click();$('tabL').click()")
 try await checkChoice("!$('minutesSummary').hidden && $('minutesName').textContent==='awk' && $('configFooter').hidden","重新打开保留已保存模型摘要")
 try await clickJS("$('editMinutes').click();$('cliAdvanced').open=true;let arg=$('cliArgList').querySelector('textarea');arg.value='/^LINK-/{print $0}';arg.dispatchEvent(new Event('input',{bubbles:true}));$('save').click()")
 try await waitFor("未验证配置也可保存"){try await web.evaluateJavaScript("$('minutesEditor').hidden && $('minutesTick').hidden && $('minutesState').textContent.includes('连接未验证')") as? Bool==true}
 try await clickJS("$('editMinutes').click();$('testL').click()")
 try await waitFor("旧稿测试后等待保存"){try await web.evaluateJavaScript("!$('save').disabled && $('minutesTick').hidden && $('testLResult').textContent.includes('待保存')") as? Bool==true}
 try await clickJS("$('save').click()")
 try await waitFor("再次保存提交验证"){try await web.evaluateJavaScript("$('minutesEditor').hidden && !$('minutesTick').hidden") as? Bool==true}
 print("PASS native CLI nonce, verified badge, save, collapse, edit, failure, persisted summary and independent transcription controls.")
 try await clickJS("$('editMinutes').click();$('mode').value='api';$('mode').dispatchEvent(new Event('change'));window.qaAPI=id=>{$('llmPreset').value=id;$('llmPreset').dispatchEvent(new Event('change',{bubbles:true}))};qaAPI('')")
 try await checkChoice("$('llmKeyField').hidden && $('testL').disabled && $('llmPreset').options.length===10","在线服务下拉有八家预设和手动配置")
 try await checkChoice("Object.entries(minutesAPIPresets).every(([id,preset])=>{qaAPI(id);const c=cfg(),body=JSON.parse(c.llmBody);return c.llmURL===preset.url && c.llmModel===preset.model && c.llmPath==='choices.0.message.content' && body.model==='{model}' && body.messages[0].content==='{prompt}' && body.stream===false && !$('llmApiAdvanced').open && !$('llmKeyField').hidden})","预设自动带入完整参数")
 try await clickJS("qaAPI('deepseek');$('llmToken').value='draft-key';$('llmToken').dispatchEvent(new Event('input',{bubbles:true}));qaAPI('qwen');$('llmApiAdvanced').open=true")
 try await checkChoice("!$('llmToken').value && !$('llmToken').disabled && JSON.parse(cfg().llmBody).enable_thinking===false && getComputedStyle($('llmApiAdvanced').querySelector('.parameters-line')).flexWrap==='nowrap'","切换厂商清空密钥草稿，高级参数同排")
 try await snap("domestic-api")
 try await clickJS("qaAPI('custom');$('llmURL').value='https://example.test/v1/chat/completions';$('llmURL').dispatchEvent(new Event('input',{bubbles:true}))")
 try await checkChoice("$('llmApiAdvanced').open && cfg().llmURL==='https://example.test/v1/chat/completions'","自定义地址可以修改")
 _=try await web.evaluateJavaScript("window.qaPreviousPage=true")
 _=web.reload()
 try await waitFor("恢复测试前的 CLI"){try await web.evaluateJavaScript("!window.qaPreviousPage && typeof $==='function' && $('minutesEditor').hidden && !$('minutesTick').hidden") as? Bool==true}
 try await clickJS("$('navC').click()")
 print("PASS eight API presets, one-row parameters, credential scope and existing custom URLs.")
 try await clickJS("$('tabA').click()")
 try await checkChoice("document.querySelectorAll('button[role=combobox]').length === 5 && document.querySelector('.brand').textContent.includes('速纪')","新版品牌和五个选择框")
 try await clickJS("$('asrEngine-picker').click();$('asrEngine-option-paraformer').click();$('asrEngine-picker').click()")
 try await checkChoice("!$('asrEngine-options').hidden && $('asrEngine-picker').getAttribute('aria-activedescendant') === 'asrEngine-option-paraformer'","打开时高亮当前转写方式")
 try await snap("paraformer-menu")
 try await clickJS("window.choiceKey=(key)=>$('asrEngine-picker').dispatchEvent(new KeyboardEvent('keydown',{key,bubbles:true,cancelable:true}));choiceKey('ArrowDown');choiceKey('Escape')")
 try await checkChoice("$('asrEngine-options').hidden && $('asrEngine').value === 'paraformer'","取消选择不更改模型")
 try await clickJS("$('asrEngine-picker').click();choiceKey('End');choiceKey('Enter')")
 try await checkChoice("$('asrEngine').value === 'api' && !$('apiAsr').hidden && $('asrEngine-value').textContent === '自定义 API'","键盘选择同步配置面板")
 try await clickJS("$('asrEngine-picker').click();$('save').dispatchEvent(new Event('pointerdown',{bubbles:true}))")
 try await checkChoice("$('asrEngine-options').hidden","点击菜单外关闭")
 if let weights=ProcessInfo.processInfo.environment["SUJI_QA_MODEL"]{
  try app.localSpeech.install(URL(fileURLWithPath:weights))
  _=try await web.evaluateJavaScript("$('asrEngine').value='local';$('asrEngine').dispatchEvent(new Event('change'));$('testA').click();true")
  for _ in 0..<600 {if try await web.evaluateJavaScript("!$('testA').disabled") as? Bool==true{break};try await Task.sleep(nanoseconds:100_000_000)}
  try expect((try await web.evaluateJavaScript("$('testAResult').textContent") as? String ?? "").contains("连接测试"),"在设置界面真实识别中文样音")
  try await checkChoice("$('speechTick').hidden && $('testAResult').textContent.includes('待保存')","转写先显示测试通过，保存后再点亮标题")
  try await clickJS("$('save').click()")
  try await waitFor("录音转写保存后折叠"){try await web.evaluateJavaScript("!$('speechTick').hidden && $('speechEditor').hidden && !$('speechSummary').hidden && $('speechName').textContent==='Whisper' && $('configFooter').hidden && !$('minutesTick').hidden") as? Bool==true}
  try await snap("speech-saved")
  _=try await web.evaluateJavaScript("window.qaPreviousPage=true")
 _=web.reload()
  try await waitFor("恢复两个模型的保存状态"){try await web.evaluateJavaScript("!window.qaPreviousPage && typeof $==='function' && document.getElementById('speechEditor')?.hidden && !$('speechTick').hidden && !$('minutesTick').hidden") as? Bool==true}
  try await clickJS("$('navC').click();$('tabA').click();$('editSpeech').click()")
  try await checkChoice("!$('speechEditor').hidden && !$('configFooter').hidden","可重新编辑转写配置")
  try await clickJS("$('asrEngine').value='api';$('asrEngine').dispatchEvent(new Event('change'));$('asrPath').value='different';$('asrPath').dispatchEvent(new Event('input',{bubbles:true}))")
  try await checkChoice("$('speechTick').hidden && !$('minutesTick').hidden","编辑转写引擎只清除转写标题的绿勾")
  _=try await web.evaluateJavaScript("$('tabA').click();true");try await snap("transcription")
 }
 try await checkChoice("!$('imeOpen') && !$('imePanel') && !$('dictate') && Array.from($('asrEngine').options,o=>o.value).join(',')==='paraformer,local,api'","设置与会议历史中不再有输入法转写入口")
 _=try await web.evaluateJavaScript("document.getElementById('navK').click(); true");try expect(try await web.evaluateJavaScript("document.getElementById('shortcut').hidden") as? Bool==false,"快捷键设置页")
 try await snap("shortcuts");_=try await web.evaluateJavaScript("$('navC').click();$('tabL').click();true");try await snap("models");app.settingsWindow?.close();try expect(app.settings==nil,"关闭设置释放 WebView")
 app.openNotifiedMinutes(id)
 for _ in 0..<160 {
  if let page=app.settings,(try? await page.evaluateJavaScript("selected===" + String(data:try asJSON(id),encoding:.utf8)! + " && tab==='minutes' && !$('minutesReport').hidden")) as? Bool==true {break}
  try await Task.sleep(nanoseconds:30_000_000)
 }
 guard let noticeWeb=app.settings else{throw Problem("点击提醒后设置未打开")}
 try expect(try await noticeWeb.evaluateJavaScript("selected===" + String(data:try asJSON(id),encoding:.utf8)! + " && tab==='minutes' && !$('minutesReport').hidden") as? Bool==true,"冷设置页通过通知定位到指定会议纪要")
 app.openNotifiedMinutes(UUID().uuidString)
 for _ in 0..<80 {if try await noticeWeb.evaluateJavaScript("$('notice').textContent.includes('不在历史')") as? Bool==true{break};try await Task.sleep(nanoseconds:30_000_000)}
 try expect(try await noticeWeb.evaluateJavaScript("!$('list').hidden && $('notice').textContent.includes('不在历史')") as? Bool==true,"已删除会议的提醒返回列表")
 app.settingsWindow?.close()
 print("PASS notification navigation to a specific meeting in a cold settings window and deleted-meeting fallback")
 print("PASS offline archive, recovery, real HTTP contracts and CLI, retries, transcript/minutes, audio segments, hotkey queue and native settings.")
 let detected=inputSource();print("Input source:",detected["id"] ?? "?","Doubao installed:",detected["installed"] ?? false)
 }
 @MainActor static func shortcutUI()async throws{
  let d=Desktop();d.store=try Store(URL(fileURLWithPath:CommandLine.arguments[2]));d.vault=FixtureVault();d.requestMic={false}
  _=try d.save(["mode":"cli","cliPath":"/bin/cat"],fromMinutes:true)
  d.applicationDidFinishLaunching(Notification(name:NSApplication.didFinishLaunchingNotification))
  func waitFor(_ msg:String,_ test:()async throws->Bool)async throws{
   for _ in 0..<220 {if (try? await test())==true{return};try await Task.sleep(nanoseconds:40_000_000)}
   throw Problem("等待超时 "+msg)
  }
  func click(_ web:WKWebView,_ id:String)async throws{_=try await web.evaluateJavaScript("document.getElementById('"+id+"').click();true")}
  func check(_ web:WKWebView,_ code:String)async throws->Bool{try await web.evaluateJavaScript(code) as? Bool==true}
  func form()async throws->WKWebView{
   d.showSettings();try await waitFor("设置视图"){d.settings != nil};let web=d.settings!
   try await waitFor("设置页面"){try await check(web,"typeof document.getElementById('navK')?.onclick==='function'")}
   try await click(web,"navK");try await waitFor("预填组合键"){try await check(web,"!$('saveKey').disabled && $('keyResult').textContent.length>0")}
   return web
  }
  func capture(_ web:WKWebView)async throws->NSWindow{
   NSApp.activate(ignoringOtherApps:true);d.settingsWindow?.makeKeyAndOrderFront(nil)
   _=try await web.evaluateJavaScript("$('keyEnabled').focus();$('capture').click();true")
   try await waitFor("录入窗口"){guard let w=d.keyRecorder.sheet?.window else{return false};return w.sheetParent != nil && (NSApp.keyWindow===w || NSApp.keyWindow===d.settingsWindow)}
   return d.keyRecorder.sheet!.window
  }
  func key(_ win:NSWindow,_ code:UInt16,_ flags:NSEvent.ModifierFlags,_ chars:String,_ bare:String){
   for type:NSEvent.EventType in [.keyDown,.keyUp]{
    let e=NSEvent.keyEvent(with:type,location:.zero,modifierFlags:flags,timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:win.windowNumber,context:nil,characters:chars,charactersIgnoringModifiers:bare,isARepeat:false,keyCode:code)!
    NSApp.postEvent(e,atStart:false)
   }
  }
  var web=try await form()
  let startup=d.shortcuts.state()
  try expect(d.panel.ink.shortcutLabel==(startup["registered"] as? Bool==true ? "⌥R":nil),"首页快捷键反映默认键注册结果")
  try expect((startup["registered"] as? Bool==true && d.shortcuts.load()["code"] as? Int==15) ||
   ((startup["activationError"] as? String ?? "").contains("占用") && !fm.fileExists(atPath:d.shortcuts.url.path)),
   "首次打开即注册 ⌥R，或在被其他应用占用时准确反馈。")
  try expect(try await check(web,"$('combination').textContent==='⌥R' && $('keyEnabled').checked"),"首次默认 ⌥R")
  var win=try await capture(web)
  key(win,15,[],"r","r")
  try await waitFor("提示修饰键"){d.keyRecorder.sheet?.feedback?.stringValue.contains("需要一个修饰键")==true}
  key(win,15,.option,"®","r")
  try await waitFor("捕获物理 Option+R"){try await check(web,"!$('saveKey').disabled && $('combination').textContent==='⌥R' && $('keyResult').textContent==='尚未保存'")}
  win=try await capture(web);key(win,80,[.control,.option,.shift],"","")
  try await waitFor("自定义组合键"){try await check(web,"!$('saveKey').disabled && $('combination').textContent==='⌃⌥⇧F19'")}
  win=try await capture(web);key(win,53,[],"\u{1b}","\u{1b}")
  try await waitFor("取消保留组合"){try await check(web,"!$('saveKey').disabled && $('combination').textContent==='⌃⌥⇧F19'")}
  try await click(web,"saveKey")
  try await waitFor("保存自定义组合键"){try await check(web,"!$('saveKey').disabled && $('keyResult').textContent.includes('已启用')")}
  try expect(d.panel.ink.shortcutLabel=="⌃⌥⇧F19" && Shortcuts(d.store).recorderLabel=="⌃⌥⇧F19","保存后即时更新首页并支持重启读取")
  try expect(!d.panel.ink.message.contains("快捷键未启用"),"成功保存后移除启动失败提示")
  d.settingsWindow?.close();web=try await form()
  try expect(try await check(web,"$('combination').textContent==='⌃⌥⇧F19' && $('keyEnabled').checked"),"重开后保留自定义快捷键")
  try await click(web,"useDefault");try await click(web,"saveKey")
  try await waitFor("推荐键注册结果"){try await check(web,"!$('saveKey').disabled")}
  let feedback=try await web.evaluateJavaScript("$('keyResult').textContent") as? String ?? ""
  if feedback.contains("已启用"){
   d.settingsWindow?.close();web=try await form()
   try expect(try await check(web,"$('combination').textContent==='⌥R' && $('keyEnabled').checked"),"重开后保留推荐键")
   try expect(d.shortcuts.load()["code"] as? Int==15 && d.shortcuts.load()["mods"] as? Int==2048,"保存物理键值")
   try expect(d.panel.ink.shortcutLabel=="⌥R","恢复默认键时更新首页")
   print("PASS Option+R registered and persisted after settings reopened.")
  }else{
   try expect(feedback.contains("占用") && d.shortcuts.load()["code"] as? Int==80,"系统快捷键冲突时保留原绑定。收到 "+feedback)
   try expect(d.panel.ink.shortcutLabel=="⌃⌥⇧F19","快捷键注册失败时首页保留已启用组合")
   print("NOTE Option+R is occupied on this Mac. Conflict was reported and previous binding kept.")
  }
  _=try await web.evaluateJavaScript("$('keyEnabled').checked=false;true");try await click(web,"saveKey")
  try await waitFor("测试快捷键释放"){try await check(web,"!$('saveKey').disabled && $('keyResult').textContent.includes('已关闭')")}
  try await waitFor("助手退出"){NSRunningApplication.runningApplications(withBundleIdentifier:d.shortcuts.helperID).isEmpty}
  try expect(d.panel.ink.shortcutLabel==nil && Shortcuts(d.store).recorderLabel==nil,"停用后收起首页快捷键")
  let disabledRevision=d.shortcuts.load()["revision"] as? String
  try await Shortcuts(d.store).activateForLaunch()
  try expect(d.shortcuts.load()["enabled"] as? Bool==false && d.shortcuts.load()["revision"] as? String==disabledRevision,"重启保留主动停用")
  // The system-wide default may already be in use by the installed app. Test the same
  // first-launch path with a spare chord in the isolated fixture without stealing it.
  guard Bundle.main.bundleIdentifier=="local.micwink.community.tests",d.store.root.lastPathComponent=="launcher-library" else{throw Problem("需要隔离测试目录")}
  try fm.removeItem(at:d.shortcuts.url)
  let alternative=ShortcutRecorder.binding(code:80,mods:4096|2048|512)!
  try await d.shortcuts.activateForLaunch(defaultBinding:alternative)
  let automatic=d.shortcuts.load()
  try expect(d.shortcuts.registered(automatic) && automatic["code"] as? Int==80,"无配置时自动注册，无需保存")
  try await Shortcuts(d.store).activateForLaunch()
  try expect(d.shortcuts.load()["revision"] as? String==automatic["revision"] as? String,"保留现有自定义组合")
  var off=automatic;off["enabled"]=false;_ = try await d.shortcuts.save(off)
  try await waitFor("释放临时组合键"){!d.shortcuts.helperRunning}
  print("PASS first launch registration without Save, persisted opt-out, saved custom binding, and occupied default handling.")
  try expect(d.current==nil && d.store.list().isEmpty,"录入不会开始录音")
  print("PASS native keyboard capture with mismatched DOM focus, modifier feedback, Escape, custom save, reopen, and release.")
 }
 static func checkCLISetupScript(_ root: URL) throws {
  let work=root.appendingPathComponent("cli-setup-fixture")
  try directory(work)
  let fakeHome=work.appendingPathComponent("home")
  let bin=work.appendingPathComponent("bin")
  try directory(fakeHome);try directory(bin)
  let fakeNPM = #"""
  #!/bin/bash
  [[ "$*" == "install --global --prefix $HOME/.local @google/gemini-cli" ]] || exit 3
  if [[ "$MOCK_INSTALL_FAIL" == 1 ]]; then exit 4; fi
  /bin/mkdir -p "$HOME/.local/bin"
  printf '%s\n' '#!/bin/bash' 'printf "login started\n" >>"$HOME/events"' >"$HOME/.local/bin/gemini"
  /bin/chmod 700 "$HOME/.local/bin/gemini"
  printf 'installed\n' >>"$HOME/events"
  """#
  let npm=bin.appendingPathComponent("npm")
  try fakeNPM.write(to:npm,atomically:true,encoding:.utf8)
  try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:npm.path)
  func runRecipe(_ setup:CLISetup,existing:String?=nil,fail:Bool=false) throws -> Int32 {
   let folder=work.appendingPathComponent(UUID().uuidString)
   try directory(folder)
   let script=folder.appendingPathComponent("Setup.command")
   try setup.script(name:"测试工具",installed:existing,discoveryPaths:[bin.path]).write(to:script,atomically:true,encoding:.utf8)
   let task=Process()
   task.executableURL=URL(fileURLWithPath:"/bin/bash");task.arguments=[script.path]
   task.environment=["HOME":fakeHome.path,"PATH":bin.path+":/usr/bin:/bin","MOCK_INSTALL_FAIL":fail ? "1":"0"]
   let output=work.appendingPathComponent(UUID().uuidString+".log")
   try Data().write(to:output)
   let log=try FileHandle(forWritingTo:output);defer{try? log.close()}
   task.standardOutput=log;task.standardError=log
   try task.run();task.waitUntilExit()
   if setup.command=="codex" {
    let content=try String(contentsOf:output,encoding:.utf8)
    try expect(content.contains("请登录 测试工具 账号。速纪无需单独账号。"),"提示登录所选 CLI 的账号")
    try expect(!content.contains("auth.openai.com") && !content.contains("Starting local login server"),"Codex 授权链接和日志保持隐藏")
   }
   try expect(!fm.fileExists(atPath:script.path) && !fm.fileExists(atPath:folder.appendingPathComponent("login.log").path),"结束后清理一次性命令和临时日志")
   return task.terminationStatus
  }
  guard let gemini=CLISetup.catalog.first(where:{$0.command=="gemini"}),
        let codex=CLISetup.catalog.first(where:{$0.command=="codex"}) else{throw Problem("缺少预设")}
  let events=fakeHome.appendingPathComponent("events")
  try expect(try runRecipe(gemini,fail:true) != 0 && !fm.fileExists(atPath:events.path),"安装失败不进入登录")
  try expect(try runRecipe(gemini)==0 && String(contentsOf:events,encoding:.utf8)=="installed\nlogin started\n","安装完成后自动启动登录")
  let existing=bin.appendingPathComponent("已装 'CLI'")
  let fakeLogin = #"""
  #!/bin/bash
  printf '%s\n' "$*" >>"$HOME/events"
  printf '%s\n' 'Starting local login server on http://localhost:1455.' 'https://auth.openai.com/oauth/authorize?fixture=example'
  """#
  try fakeLogin.write(to:existing,atomically:true,encoding:.utf8)
  try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:existing.path)
  try expect(try runRecipe(codex,existing:existing.path)==0 && String(contentsOf:events,encoding:.utf8).hasSuffix("login\n"),"已安装的工具直接登录，正确处理带引号的路径")
  print("PASS CLI setup script install -> login, failure handling and existing tools")
 }
 @MainActor static func checkRequiredModelSetup(in directory:URL) async throws {
  func waitFor(_ description:String,_ ready:() async throws->Bool) async throws {
   for _ in 0..<160 {
    if (try? await ready()) == true {return}
    try await Task.sleep(nanoseconds:40_000_000)
   }
   throw Problem("等待超时 "+description)
  }
  let app=Desktop()
  let fresh=directory.appendingPathComponent("required-model-setup")
  app.store=try Store(fresh)
  // A previous version's “稍后设置” cannot skip the new setup.
  try writeObj(["pending":false],fresh.appendingPathComponent("Welcome.json"))
  app.vault=FixtureVault()
  var pendingNotificationPermission:CheckedContinuation<String,Never>?
  var didAskForNotifications=false
  app.noticePermission={ask in
   guard ask else{return didAskForNotifications ? "denied" : "undecided"}
   didAskForNotifications=true
   return await withCheckedContinuation{pendingNotificationPermission=$0}
  }
  var requestedMic=false
  app.requestMic={requestedMic=true;return false}
  try app.shortcuts.write(["enabled":true])
  let queue=fresh.appendingPathComponent("KeyEvents")
  try fm.createDirectory(at:queue,withIntermediateDirectories:true)
  try (["time":Date().timeIntervalSince1970] as NSDictionary).write(to:queue.appendingPathComponent("cold.plist"))
  app.applicationDidFinishLaunching(Notification(name:NSApplication.didFinishLaunchingNotification))
  try await waitFor("直接打开纪要模型配置") {
   guard let web=app.settings else{return false}
   return try await web.evaluateJavaScript("""
   document.documentElement.classList.contains('setup-mode') &&
    !$('config').hidden && !$('llm').hidden && $('asr').hidden && $('modelTabs').hidden &&
    getComputedStyle(document.querySelector('nav')).display==='none' &&
    $('modelTabs').querySelectorAll('button').length===2 && $('save').disabled &&
    $('mode').options[0].text==='使用 AI 命令行工具' && $('mode').options[1].text==='使用 API 密钥' &&
    $('modeHelp').textContent.includes('Codex、Claude Code') && $('auto').checked &&
    $('minutesCLI').getAttribute('aria-busy')==='false'
   """) as? Bool==true
  }
  guard let web=app.settings else{throw Problem("配置页未打开")}
  let apiHelp=try await web.evaluateJavaScript("""
   $('mode-picker').click();$('mode-option-api').click();
   const showsAPIHelp=$('modeHelp').textContent==='选择模型服务商，填入该服务的 API 密钥。' && !$('llmApi').hidden && $('cli').hidden;
   $('mode-picker').click();$('mode-option-cli').click();
   showsAPIHelp && $('modeHelp').textContent.includes('Codex、Claude Code')
   """)
  try expect(apiHelp as? Bool==true,"切换纪要生成方式会更新选项说明")
  try expect(app.settingsCard?.bar.backButton.isHidden==true && app.requiresModelSetup && app.current==nil && !requestedMic,"首次配置没有返回入口，冷启动快捷键不录音")
  app.showRecorder()
  try expect(app.settingsWindow != nil,"配置前无法翻回录音")
  do{_=try await app.start();throw Problem("意外开始录音")}
  catch{try expect(error.localizedDescription.contains("纪要模型配置") && !requestedMic,"配置前原生录音也被拦截")}
  do{_=try app.save(["mode":"cli","cliPath":"/bin/cat"],fromMinutes:true);throw Problem("意外保存未验证配置")}
  catch{try expect(error.localizedDescription.contains("连接测试") && !fm.fileExists(atPath:app.store.configURL.path),"不能用未经验证的配置进入应用")}

  _=try await web.evaluateJavaScript("""
   drawCLIs([{name:'测试工具',command:'awk',path:'/usr/bin/awk',args:['/^LINK-/{print}']}]);
   $('minutesCLI').value='awk';$('minutesCLI').dispatchEvent(new Event('change',{bubbles:true}));
   $('testL').click();true
   """)
  try await waitFor("纪要模型连接通过") {
   try await web.evaluateJavaScript("!$('cliVerified').hidden && !$('save').disabled") as? Bool==true
  }
  try expect(!didAskForNotifications,"在验证并保存模型前不申请通知")
  _=try await web.evaluateJavaScript("$('save').click();true")
  try await waitFor("引导中申请通知权限") {pendingNotificationPermission != nil}
  try expect(app.requiresModelSetup && app.settingsWindow != nil,"系统等待通知选择时保留引导窗口")
  pendingNotificationPermission?.resume(returning:"denied")
  try await waitFor("拒绝通知仍可完成引导") {app.cards.face===app.panel && !app.cards.isTurning}
  let settings=try Store(fresh).config()
  try expect(!app.requiresModelSetup && settings["minutesModelSaved"] as? Bool==true && settings["minutesVerification"] != nil,"保存生效并记录本次连接验证")
  app.showSettings()
  try await waitFor("再次打开普通设置") {
   guard !app.cards.isTurning,app.settingsCard?.bar.backButton.isHidden==false else{return false}
   return try await web.evaluateJavaScript("!document.documentElement.classList.contains('setup-mode') && ! $('modelTabs').hidden && ! $('history').hidden && $('auto').checked && !$('enableMinutesNotices').hidden && $('enableMinutesNotices').textContent==='通知设置'") as? Bool==true
  }
  app.mainWindow.close()

  let migrated=Desktop()
  migrated.store=try Store(directory.appendingPathComponent("required-model-legacy"))
  try writeObj(["mode":"cli","cliPath":"/bin/cat"],migrated.store.configURL)
  try migrated.shortcuts.write(["enabled":false])
  migrated.applicationDidFinishLaunching(Notification(name:NSApplication.didFinishLaunchingNotification))
  try expect(!migrated.requiresModelSetup && migrated.settings==nil,"已有纪要模型的旧版本直接进入录音")
  migrated.mainWindow.close()
  print("PASS mandatory model setup, notification request in onboarding, denied permission still enters recorder, configured upgrade")
 }
 @MainActor static func checkBundledParaformer(_ directory:URL) async throws {
  let app=Desktop()
  app.store=try Store(directory)
  let source=Bundle.main.resourceURL!.appendingPathComponent("probe.wav")
  let cache=directory.appendingPathComponent("Models")
  let settings=try await app.action("config",[:]) as? Obj
  let info=try await app.action("asrInfo",["engine":"paraformer"]) as? Obj
  try expect(settings?["asrEngine"] as? String=="paraformer","新装默认使用内置 Paraformer")
  try expect(info?["ready"] as? Bool==true && info?["bundled"] as? Bool==true,"内置模型已就绪")
  try expect(LocalSpeech.mode(["asrEngine":"local"])=="local" && LocalSpeech.mode(["asrEngine":"api"])=="api","保留已选引擎")
  try expect(try await app.action("asrInstall",["engine":"paraformer"]) as? Bool==true,"内置模型不会触发重复下载")
  let (id,recording)=try app.store.create()
  try makeCAF(source,recording)
  try app.store.set(id,["status":"待转写"])
  try await app.process(id)
  let detail=try app.store.detail(id)
  try expect((detail["text"] as? String ?? "").contains("连接测试"),"没有用户模型目录时也能离线转写")
  try expect((detail["transcriptionSource"] as? Obj)?["engine"] as? String=="paraformer","使用内置 Paraformer 归档逐字稿")
  try expect(!fm.fileExists(atPath:cache.path) && !fm.fileExists(atPath:app.store.configURL.path),"模型不复制到用户目录，无需预先保存配置")
  print("PASS fresh install -> bundled Paraformer -> saved transcript without downloaded weights")
  try await checkLocalMediaImport(directory.appendingPathComponent("media-local"))
  try await checkRequiredModelSetup(in:directory)
  if ProcessInfo.processInfo.environment["SUJI_QA_TERMINAL"]=="1" {
   let script=directory.appendingPathComponent("Terminal-smoke.command")
   let marker=directory.appendingPathComponent("terminal-opened")
   let text = #"""
   #!/bin/bash
   cd -- "$(/usr/bin/dirname "$0")" || exit 1
   printf 'ok\n' >terminal-opened
   """#
   try text.write(to:script,atomically:true,encoding:.utf8)
   try fm.setAttributes([.posixPermissions:0o700],ofItemAtPath:script.path)
   try await CLISetup.openTerminal(script)
   for _ in 0..<160 where !fm.fileExists(atPath:marker.path) {
    try await Task.sleep(nanoseconds:50_000_000)
   }
   try expect(fm.fileExists(atPath:marker.path),"系统终端实际执行 .command")
   print("PASS macOS Terminal opened and ran a harmless setup fixture")
  }
 }
 static func makeCAF(_ src:URL,_ dest:URL)throws{let f=try AVAudioFile(forReading:src),o=try AVAudioFile(forWriting:dest,settings:f.fileFormat.settings,commonFormat:f.processingFormat.commonFormat,interleaved:f.processingFormat.isInterleaved),b=AVAudioPCMBuffer(pcmFormat:f.processingFormat,frameCapacity:UInt32(f.length))!;try f.read(into:b);try o.write(from:b)}
 @MainActor static func main(){let a=NSApplication.shared;Task{@MainActor in do{if CommandLine.arguments.count<3,let path=try? String(contentsOf:Bundle.main.resourceURL!.appendingPathComponent("qa-root.txt"),encoding:.utf8){
 let dir=URL(fileURLWithPath:path);let d=Desktop();d.store=try Store(dir);let fixture=dir.appendingPathComponent("qa.caf");try makeCAF(Bundle.main.resourceURL!.appendingPathComponent("probe.wav"),fixture);d.requestMic={true};d.makeCapture={url,_ in SampleCapture(fixture,url)}
 d.applicationDidFinishLaunching(Notification(name:NSApplication.didFinishLaunchingNotification))
 let deadline=Date().addingTimeInterval(12);var seen=false
 while Date()<deadline{if d.current != nil && !seen{seen=true;try Data().write(to:dir.appendingPathComponent("started"))};if seen && d.current==nil{try Data().write(to:dir.appendingPathComponent("finished"));exit(0)};try await Task.sleep(nanoseconds:25_000_000)};throw Problem("模拟按键超时")
 };if CommandLine.arguments[1]=="--english"{try await checkEnglish(URL(fileURLWithPath:CommandLine.arguments[2]));exit(0)};if CommandLine.arguments[1]=="--bundled-paraformer"{try await checkBundledParaformer(URL(fileURLWithPath:CommandLine.arguments[2]));exit(0)};if CommandLine.arguments[1]=="--shortcut-ui"{try await shortcutUI();exit(0)};if CommandLine.arguments[1]=="--startup-probe"{
 let d=Desktop();d.store=try Store(URL(fileURLWithPath:CommandLine.arguments[2]));d.applicationDidFinishLaunching(Notification(name:NSApplication.didFinishLaunchingNotification));d.mainWindow.displayIfNeeded();print("FIRST_WINDOW");fflush(stdout);withExtendedLifetime(d){};exit(0)
 };try await run();exit(0)}catch{fputs("\(error) / \(error.localizedDescription)\n",stderr);exit(1)}};a.run()}
}

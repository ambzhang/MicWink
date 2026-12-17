import Foundation
import AVFoundation
import Carbon
import Security

struct Problem: LocalizedError { var message:String; init(_ s:String){message=s}; var errorDescription:String? {message} }
typealias Obj = [String:Any]
let fm = FileManager.default
func asJSON(_ obj:Any) throws -> Data {try JSONSerialization.data(withJSONObject:obj,options:[.sortedKeys,.fragmentsAllowed])}
extension String {var clean:String{trimmingCharacters(in:.whitespacesAndNewlines)}}
func readObj(_ url:URL)throws->Obj {guard let x=try JSONSerialization.jsonObject(with:Data(contentsOf:url)) as? Obj else{throw Problem(L("文件格式不正确", "Invalid file format."))};return x}
func writeObj(_ obj:Obj,_ url:URL)throws {try asJSON(obj).write(to:url,options:.atomic)}
func directory(_ u:URL)throws {try fm.createDirectory(at:u,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])}
#if MICWINK_EXPERIMENTAL_IME
func inputSource()->Obj {
 func string(_ source:TISInputSource,_ key:CFString)->String {
  guard let value=TISGetInputSourceProperty(source,key) else{return ""};return Unmanaged<CFString>.fromOpaque(value).takeUnretainedValue() as String
 }
 let s=TISCopyCurrentKeyboardInputSource()?.takeRetainedValue()
 let id=s.map{string($0,kTISPropertyInputSourceID)} ?? ""
 let name=s.map{string($0,kTISPropertyLocalizedName)} ?? ""
 let doubao=id.lowercased().contains("doubao") || name.contains("豆包")
 let paths=["/Library/Input Methods/DoubaoIme.app",NSHomeDirectory()+"/Library/Input Methods/DoubaoIme.app"]
 let b=paths.compactMap{Bundle(path:$0)}.first
 return ["id":id,"name":name,"active":doubao,"installed":b != nil || doubao,"version":b?.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "", "fileBridge":false]
}
#endif
class Vault {
 let service="local.micwink.community.desktop.headers"
 func query(_ k:String)->Obj {[kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:service,kSecAttrAccount as String:k]}
 func get(_ k:String)throws->String {var q=query(k);q[kSecReturnData as String]=true;var v:CFTypeRef?;let r=SecItemCopyMatching(q as CFDictionary,&v);if r==errSecItemNotFound{return ""};guard r==errSecSuccess, let d=v as? Data,let s=String(data:d,encoding:.utf8) else{throw Problem(L("无法读取钥匙串（\(r)）", "Couldn’t read Keychain (\(r))."))};return s}
 func put(_ k:String,_ s:String)throws{let q=query(k);if s.isEmpty{let r=SecItemDelete(q as CFDictionary);guard r==errSecSuccess || r==errSecItemNotFound else{throw Problem(L("无法清除钥匙串凭据", "Couldn’t remove Keychain credentials."))};return}
 let val=s.data(using:.utf8)!;let r=SecItemUpdate(q as CFDictionary,[kSecValueData as String:val] as CFDictionary);if r==errSecItemNotFound{var a=q;a[kSecValueData as String]=val;guard SecItemAdd(a as CFDictionary,nil)==errSecSuccess else{throw Problem(L("无法保存钥匙串凭据", "Couldn’t save Keychain credentials."))}}else if r != errSecSuccess{throw Problem(L("无法更新钥匙串凭据", "Couldn’t update Keychain credentials."))}}
}
enum ShortRecordingFilter {
 static let key = "shortRecordingSeconds"
 static func validated(_ value:Any?) throws -> Int {
  guard let n=value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(),
        let seconds=Int(exactly:n.doubleValue),seconds>=0,seconds<=9_007_199_254_740_991 else{
   throw Problem(L("请输入大于或等于 0 的整数秒数。", "Enter a whole number of seconds, 0 or greater."))
  }
  return seconds
 }
 static func limit(in config:Obj)->Int {
  guard let n=config[key] else{return 5}
  return (try? validated(n)) ?? 0 // An invalid stored preference must not discard audio.
 }
}
// Keep existing metadata and file names stable across locales.
func displayMeetingTitle(_ meeting: Obj) -> String? {
 guard let title = meeting["title"] as? String else { return nil }
 guard AppLanguage.english, meeting["importedName"] == nil,
       title.range(of: #"^会议 · [0-9]{2}月[0-9]{2}日 [0-9]{2}:[0-9]{2}$"#, options:.regularExpression) != nil,
       let time = meeting["time"] as? Double else { return title }
 let format = DateFormatter()
 format.locale = AppLanguage.locale
 format.dateFormat = "MMM d, HH:mm"
 return "Meeting · " + format.string(from:Date(timeIntervalSince1970:time))
}
struct Store {
 let root:URL
 init(_ url:URL?=nil)throws{
  root=url ?? fm.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("MicWink Community")
  try directory(root)
  try directory(meetings)
 }
 var meetings: URL {root.appendingPathComponent("Meetings")}
 var configURL:URL{root.appendingPathComponent("Settings.json")}
 func config()throws->Obj{
  let saved=fm.fileExists(atPath:configURL.path) ? try readObj(configURL):[:]
  var config=normalizedSpeechConfig(saved)
  if config["auto"] == nil { config["auto"]=true }
  config["minutesPrompt"]=currentMinutesPrompt(config["minutesPrompt"] as? String)
  return config
 }
 func normalizedSpeechConfig(_ saved:Obj)->Obj {
  guard saved["asrEngine"] as? String == "doubao" else { return saved }
  var migrated=saved
  let para=LocalSpeech(store:self,kind:.paraformer), whisper=LocalSpeech(store:self,kind:.whisper)
  migrated["asrEngine"] = !para.ready && whisper.ready ? "local" : "paraformer"
  migrated["auto"]=false
  migrated["speechSetupSaved"]=false
  migrated.removeValue(forKey:"speechVerification")
  return migrated
 }
 func folder(_ id:String)throws->URL{guard UUID(uuidString:id) != nil else{throw Problem(L("会议编号无效", "Invalid meeting ID."))};return meetings.appendingPathComponent(id)}
 func meta(_ id:String)throws->Obj {
  var metadata=try readObj(folder(id).appendingPathComponent("meeting.json"))
  metadata["minutesPrompt"]=currentMinutesPrompt(metadata["minutesPrompt"] as? String)
  return metadata
 }
 func set(_ id:String,_ changes:Obj)throws {let dir=try folder(id);let m=try meta(id).merging(changes){_,new in new};try writeObj(m,dir.appendingPathComponent("meeting.json"))}
 func create()throws->(String,URL) {let id=UUID().uuidString,dir=try folder(id);try directory(dir);let f=DateFormatter();f.dateFormat="MM月dd日 HH:mm";try writeObj(["id":id,"title":"会议 · "+f.string(from:Date()),"time":Date().timeIntervalSince1970,"status":"记录中","duration":0],dir.appendingPathComponent("meeting.json"));return(id,dir.appendingPathComponent("recording.caf"))}
 func list()->[Obj]{let dirs=(try? fm.contentsOfDirectory(at:meetings,includingPropertiesForKeys:nil)) ?? [];return dirs.compactMap{try? meta($0.lastPathComponent)}.sorted{($0["time"] as? Double ?? 0)>($1["time"] as? Double ?? 0)}}
 func detail(_ id:String)throws->Obj{var m=try meta(id);let d=try folder(id);for (key,file) in [("text","逐字稿.txt"),("minutes","会议纪要.txt")]{m[key]=(try? String(contentsOf:d.appendingPathComponent(file),encoding:.utf8)) ?? ""};if let full=try? String(contentsOf:d.appendingPathComponent("豆包逐字稿.txt"),encoding:.utf8),!full.clean.isEmpty{m["doubao"]=full;m["doubaoComplete"]=true}else if let rows=try? DoubaoHistory(store:self,id:id).parts(),!rows.isEmpty{m["doubao"]=DoubaoHistory.rendered(rows);m["doubaoComplete"]=fm.fileExists(atPath:d.appendingPathComponent("豆包逐字稿.txt").path);m["doubaoParts"]=rows.count};return m}
 func recover(except live:Set<String>=[]){for m in list(){guard let id=m["id"] as? String,!live.contains(id),let state=m["status"] as? String,let dir=try? folder(id) else{continue}
 if state=="记录中" {let file=try? AVAudioFile(forReading:dir.appendingPathComponent("recording.caf"));try? set(id,["status":file == nil ? "录音中断":"待转写","error":L("上次录音意外中断，可在此检查本地文件。", "Recording interrupted. Check the local audio file."),"duration":file.map{Double($0.length)/$0.processingFormat.sampleRate} ?? 0])}
 else if ["转写中","整理中"].contains(state){try? set(id,["status":state=="转写中" ? "待转写":"已转写","error":L("上次处理未完成，可继续处理。", "Previous processing was interrupted. You can resume it.")])}
 }}
}
func makeClip(_ audio:AVAudioFile, seconds:Int=360, number:Int, to url:URL)throws {
 let f=audio.processingFormat, size=AVAudioFramePosition(Double(seconds)*f.sampleRate);audio.framePosition=AVAudioFramePosition(number)*size
 var left=min(size,audio.length-audio.framePosition);guard left>0 else{throw Problem(L("录音没有可转写的声音帧", "No audio frames to transcribe."))}
 let attrs:[String:Any]=[AVFormatIDKey:kAudioFormatLinearPCM,AVSampleRateKey:f.sampleRate,AVNumberOfChannelsKey:f.channelCount,AVLinearPCMBitDepthKey:16,AVLinearPCMIsFloatKey:false,AVLinearPCMIsBigEndianKey:false]
 let out=try AVAudioFile(forWriting:url,settings:attrs,commonFormat:f.commonFormat,interleaved:f.isInterleaved)
 guard let buf=AVAudioPCMBuffer(pcmFormat:f,frameCapacity:8192) else{throw Problem(L("音频缓冲区不可用", "Audio buffer unavailable."))}
 while left>0 {try audio.read(into:buf,frameCount:AVAudioFrameCount(min(left,8192)));guard buf.frameLength>0 else{throw Problem(L("音频读取不完整", "Incomplete audio."))};try out.write(from:buf);left-=Int64(buf.frameLength)}
}

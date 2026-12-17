import Foundation
import AVFoundation
import Carbon
import Cocoa

struct DoubaoHistory {
 static let seconds=30
 let store:Store,id:String
 var dir:URL {get throws{try store.folder(id)}}
 var recording:URL {get throws{try dir.appendingPathComponent("recording.caf")}}
 func timeline()throws->(duration:Double,total:Int){
  let f=try AVAudioFile(forReading:recording),duration=Double(f.length)/f.processingFormat.sampleRate
  guard duration.isFinite,duration>0 else{throw Problem("这场会议没有可读取的录音。")}
  return (duration,Int(ceil(duration/Double(Self.seconds))))
 }
 func parts()throws->[String]{
  let file=try dir.appendingPathComponent("豆包听写进度.json");guard fm.fileExists(atPath:file.path) else{return []}
  return try JSONDecoder().decode([String].self,from:Data(contentsOf:file))
 }
 static func stamp(_ n:Int)->String{String(format:"%02d:%02d",n/60,n%60)}
 static func rendered(_ rows:[String])->String{rows.enumerated().map{"["+stamp($0.offset*seconds)+"] "+$0.element}.joined(separator:"\n\n")}
 func confirm(_ body:String,index:Int)throws->Bool{
  let text=body.clean;guard !text.isEmpty else{throw Problem("豆包还没有返回文字，未保存。")}
  let info=try timeline(),d=try dir;var p=try parts()
  guard p.count==index,index<info.total else{throw Problem("本段已保存，请刷新后继续。")}
  p.append(text);let complete=p.count==info.total
  // Persist reviewed segments first. Existing transcripts and minutes are never replaced.
  try JSONEncoder().encode(p).write(to:d.appendingPathComponent("豆包听写进度.json"),options:.atomic)
  if complete{try publish(p)}
  return complete
 }
 func publish(_ p:[String])throws{
  guard p.count==(try timeline()).total,!p.isEmpty else{return}
  try publishWhole(Self.rendered(p))
 }
 func publishWhole(_ text:String)throws{
  guard !text.clean.isEmpty else{throw Problem("没有实际听写文字。")}
  let d=try dir,side=d.appendingPathComponent("豆包逐字稿.txt"),main=d.appendingPathComponent("逐字稿.txt")
  if !fm.fileExists(atPath:side.path){try text.write(to:side,atomically:true,encoding:.utf8)}
  else if try String(contentsOf:side,encoding:.utf8) != text{throw Problem("已经存在不同的豆包稿，未覆盖。")}
  if !fm.fileExists(atPath:main.path){
   guard link(side.path,main.path)==0 else{if errno==EEXIST{return};throw Problem("独立豆包稿已保存，但默认逐字稿写入失败。")}
   try store.set(id,["status":"已转写","progress":"","error":"","transcriptionSource":["engine":"doubao-ime","transport":"virtual-microphone","reviewed":true]])
  }
 }
}

#if MICWINK_EXPERIMENTAL_IME
@MainActor final class MeetingDictation {
 struct Session {let id:String,token:String,index:Int,total:Int,clip:URL,length:Double}
 var session:Session?
 private var child:Process?,input:FileHandle?,reader:FileHandle?,output="",original:TISInputSource?
 private var sent=false,played=false
 func stop(){
  session.map{try? fm.removeItem(at:$0.clip)};session=nil;sent=false;played=false;reader?.readabilityHandler=nil;reader=nil
  if let h=input{try? h.write(contentsOf:Data("STOP\n".utf8));try? h.close()};input=nil
  if let p=child{for _ in 0..<25 where p.isRunning{Thread.sleep(forTimeInterval:0.01)};if p.isRunning{p.terminate()}};child=nil
  if let orig=original,inputSource()["active"] as? Bool==true{TISSelectInputSource(orig)};original=nil
 }
 private func selectIME()throws{
  if inputSource()["active"] as? Bool==true{return}
  guard let orig=TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else{throw Problem("无法读取当前输入法。")}
  let q=[kTISPropertyInputSourceID as String:"com.bytedance.inputmethod.doubaoime.pinyin"] as CFDictionary
  let list=TISCreateInputSourceList(q,false).takeRetainedValue() as NSArray
  guard list.count>0,TISSelectInputSource(unsafeBitCast(list[0] as AnyObject,to:TISInputSource.self))==noErr else{throw Problem("请先在 macOS 输入菜单中启用豆包输入法。")}
  original=orig
 }
 func prepare(_ s:Store,id:String)async throws->Obj{
  stop();let h=DoubaoHistory(store:s,id:id),info=try h.timeline(),p=try h.parts(),i=p.count
  if fm.fileExists(atPath:try h.dir.appendingPathComponent("豆包逐字稿.txt").path){throw Problem("这场会议的豆包听写已完成。")}
  if i>=info.total{try h.publish(p);throw Problem("这场会议的豆包听写已完成。")}
  let url=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString+".wav")
  let token=UUID().uuidString;session=Session(id:id,token:token,index:i,total:info.total,clip:url,length:min(Double(DoubaoHistory.seconds),info.duration-Double(i*DoubaoHistory.seconds)))
  do{
   try makeClip(AVAudioFile(forReading:h.recording),seconds:DoubaoHistory.seconds,number:i,to:url);try selectIME()
   let proc=Process(),pin=Pipe(),pout=Pipe();proc.executableURL=Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/MeetingMic");proc.arguments=["--meeting",url.path]
   proc.standardInput=pin;proc.standardOutput=pout;proc.standardError=FileHandle.nullDevice
   input=pin.fileHandleForWriting;output="";reader=pout.fileHandleForReading
   reader?.readabilityHandler={fh in let d=fh.availableData;if d.isEmpty{fh.readabilityHandler=nil;return};let str=String(decoding:d,as:UTF8.self);Task{@MainActor in if self.session?.token==token{self.output+=str}}}
   try proc.run();child=proc;try await wait("READY ",token,30)
   return ["token":token,"index":i,"total":info.total,"seconds":session!.length] as Obj
  }catch{if session?.token==token{stop()};throw error}
 }
 private func wait(_ tag:String,_ token:String,_ seconds:Double)async throws{
  let until=ProcessInfo.processInfo.systemUptime+seconds
  while true{
   guard session?.token==token else{throw CancellationError()};if output.contains(tag){return}
   if let p=child,!p.isRunning{throw Problem(p.terminationStatus==13 ? "豆包没有读取虚拟麦克风。请在豆包的语音设置中选「速纪 · 会议音频」，再按右 Option 听写。":"虚拟麦克风已关闭（\(p.terminationStatus)）。请确认系统音频权限后重试。")}
   guard ProcessInfo.processInfo.systemUptime<until else{throw Problem("等待虚拟麦克风超时。请检查系统音频权限后重试。")}
   try await Task.sleep(nanoseconds:80_000_000)
  }
 }
 func play(_ token:String,began:()->Void = {})async throws{
  guard let v=session,v.token==token,!sent,let input=input else{throw Problem("请重新准备本段听写。")};sent=true
  do{
   try await Task.sleep(nanoseconds:3_000_000_000);guard session?.token==token else{throw CancellationError()}
   guard inputSource()["active"] as? Bool==true else{throw Problem("当前未选择豆包输入法。")}
   try input.write(contentsOf:Data("PLAY\n".utf8));try await wait("PLAYING",token,175);began();try await wait("DONE",token,v.length+7);played=true
  }catch{if session?.token==token{stop()};throw error}
 }
 func save(_ s:Store,id:String,token:String,text:String)throws->Bool{
  guard let v=session,v.token==token,v.id==id,played else{throw Problem("请先完成本段回放，再核对并保存豆包输出。")}
  let done=try DoubaoHistory(store:s,id:id).confirm(text,index:v.index);stop();return done
 }
}
#endif

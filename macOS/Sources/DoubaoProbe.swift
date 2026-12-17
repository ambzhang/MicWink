import Cocoa
import AVFoundation
import CoreAudio

/// Optional, short loopback experiment. Never accepts a meeting file or changes system devices.
#if MICWINK_EXPERIMENTAL_IME
@MainActor final class DoubaoProbe {
 private var generation=0
 private var player:AVAudioPlayer?
 var inputUID:()->String? = {
  var a=AudioObjectPropertyAddress(mSelector:kAudioHardwarePropertyDefaultInputDevice,mScope:kAudioObjectPropertyScopeGlobal,mElement:kAudioObjectPropertyElementMain)
  var device=AudioDeviceID(0),size=UInt32(MemoryLayout<AudioDeviceID>.size)
  guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject),&a,0,nil,&size,&device)==noErr,device != 0 else{return nil}
  a.mSelector=kAudioDevicePropertyDeviceUID
  var uid:Unmanaged<CFString>?;size=UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
  guard AudioObjectGetPropertyData(device,&a,0,nil,&size,&uid)==noErr,let uid=uid?.takeRetainedValue() as String? else{return nil}
  // The official 2ch driver's UID is BlackHole2ch_UID. Do not use physical or remote support devices.
  guard uid.lowercased()=="blackhole2ch_uid" else{return nil}
  a.mSelector=kAudioDevicePropertyStreams;a.mScope=kAudioDevicePropertyScopeOutput
  var streams:UInt32=0
  guard AudioObjectGetPropertyDataSize(device,&a,0,nil,&streams)==noErr,streams>0 else{return nil}
  return uid
 }
 var isDoubao:()->Bool = {inputSource()["active"] as? Bool==true}
 func stop(){generation+=1;player?.stop();player=nil}
 func run() async throws->Bool {
  stop();let token=generation
  func check()throws->String{
   guard generation==token else{throw CancellationError()}
   guard let uid=inputUID() else{throw Problem("请先在系统声音设置中把输入设备选为 BlackHole 2ch。速纪不会修改系统设备。")}
   guard isDoubao() else{throw Problem("请先将当前输入法切换为豆包输入法，再测试。")}
   return uid
  }
  _=try check()
  try await Task.sleep(nanoseconds:3_000_000_000)
  let uid=try check(),url=Bundle.main.resourceURL!.appendingPathComponent("probe.wav")
  let p=try AVAudioPlayer(contentsOf:url);p.currentDevice=uid
  guard p.prepareToPlay(),p.currentDevice==uid else{throw Problem("无法将样音送到指定虚拟设备。")}
  guard p.play() else{throw Problem("虚拟设备未能播放样音。")};player=p
  defer{if generation==token{stop()}}
  for _ in 0..<50 {try await Task.sleep(nanoseconds:100_000_000);_=try check();if !p.isPlaying{return true}}
  throw Problem("样音播放超时，请检查虚拟设备。")
 }
}
#endif

"""Create an isolated copy of the helper for LaunchServices integration testing.
Its event handler, global registration, and launch path are the production code.
Test notifications post Carbon events to this process only, never to the system keyboard.
"""
from pathlib import Path
import json,subprocess,sys,plistlib,shutil,os,time
root=Path(sys.argv[1]);test=root/'MeetingTests.app';lib=root/'launcher-library';lib.mkdir()
# This archive test intentionally keeps the two-second fixture; the in-app tests cover default filtering.
(lib/'Settings.json').write_text(json.dumps({'shortRecordingSeconds':0,'mode':'cli','cliPath':'/bin/cat'}))
helper=test/'Contents/Library/LoginItems/MeetingKeys.app/Contents';(helper/'MacOS').mkdir(parents=True)
(helper/'Resources').mkdir(exist_ok=True);shutil.copy2('Resources/Recorder.icns',helper/'Resources/Recorder.icns')
resources=test/'Contents/Resources'
(resources/'qa-root.txt').write_text(str(lib))
src=Path('Helper/MeetingKeys.m').read_text()
src=src.replace('local.micwink.community.keys.toggle','local.micwink.community.qa.keys.toggle').replace('local.micwink.community.keys.config','local.micwink.community.qa.keys.config')
src=src.replace('@"local.micwink.community.desktop"', '@"local.micwink.community.tests"').replace('base=[[[NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask] firstObject] URLByAppendingPathComponent:@"MicWink Community"];', 'base=[NSURL fileURLWithPath:@'+json.dumps(str(lib),ensure_ascii=False)+'];')
src=src.replace('load();if(handle)[NSApp run];','''[[NSDistributedNotificationCenter defaultCenter]addObserverForName:@"local.micwink.community.qa.key" object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){
 for(int i=0;i<3;i++){EventRef event=NULL;CreateEvent(NULL,kEventClassKeyboard,i==2?kEventHotKeyReleased:kEventHotKeyPressed,0,kEventAttributeNone,&event);SendEventToEventTarget(event,GetApplicationEventTarget());ReleaseEvent(event);}
 }];load();if(handle)[NSApp run];''')
m=root/'HelperFixture.m';m.write_text(src);exe=helper/'MacOS/MeetingKeys'
subprocess.run(['clang','-fobjc-arc','-Os',str(m),'-framework','Cocoa','-framework','Carbon','-o',str(exe)],check=True)
info=plistlib.loads(Path('Helper/Info.plist').read_bytes());info['CFBundleIdentifier']='local.micwink.community.qa.keys';(helper/'Info.plist').write_bytes(plistlib.dumps(info))
for app in [helper.parent,test]:subprocess.run(['codesign','--force','--sign','-',str(app)],check=True)
# GUI save/registration is limited to the temporary helper. It must exit even on failure.
try:
 if os.environ.get('SUJI_QA_NO_WINDOW_FOCUS')=='1':
  print('SKIP shortcut editing sheet keyboard focus (locked user session). Other helper tests run.')
 else:
  subprocess.run([str(test/'Contents/MacOS/MeetingNotes'),'--shortcut-ui',str(lib)],check=True,timeout=65)
finally:
 (lib/'Shortcut.plist').write_bytes(plistlib.dumps(dict(enabled=False,revision='test-cleanup')))
 subprocess.run(['pkill','-TERM','-f','^'+__import__('re').escape(str(exe))+'$'],check=False)
if (lib/'ShortcutState.plist').exists():(lib/'ShortcutState.plist').unlink()
(lib/'Shortcut.plist').write_bytes(plistlib.dumps(dict(enabled=True,revision='isolated',code=80,mods=256|512|2048|4096)))
n=root/'notify.m';n.write_text('#import <Foundation/Foundation.h>\nint main(){@autoreleasepool{[[NSDistributedNotificationCenter defaultCenter]postNotificationName:@"local.micwink.community.qa.key" object:nil userInfo:nil deliverImmediately:YES];}return 0;}')
notifier=root/'notify-qa';subprocess.run(['clang','-fobjc-arc',str(n),'-framework','Foundation','-o',str(notifier)],check=True)
def wait_for(fn):
 for i in range(160):
  if fn():return
  time.sleep(.05)
 raise RuntimeError('Timed out waiting for test launch or meeting save: '+str(list(lib.rglob('*'))))
p=subprocess.Popen([str(exe)])
try:
 wait_for(lambda:(lib/'ShortcutState.plist').exists());assert plistlib.loads((lib/'ShortcutState.plist').read_bytes())['result']==0
 # Registering a login item starts another copy while the manually launched helper holds the key.
 first_ack=(lib/'ShortcutState.plist').read_bytes()
 second=subprocess.run([str(exe)],timeout=5)
 assert second.returncode==0 and p.poll() is None
 assert (lib/'ShortcutState.plist').read_bytes()==first_ack, 'duplicate helper overwrote the successful binding'
 assert not (lib/'started').exists() and not list((lib/'Meetings').glob('*/meeting.json'))
 print('PASS two startup paths share one binding without opening the recorder or overwriting status.')
 t=time.monotonic();subprocess.run([str(notifier)],check=True);wait_for(lambda:(lib/'started').exists());dt=time.monotonic()-t
 assert len(list((lib/'Meetings').glob('*/meeting.json')))==1
 subprocess.run([str(notifier)],check=True);wait_for(lambda:(lib/'finished').exists())
 meta=json.loads(next((lib/'Meetings').glob('*/meeting.json')).read_text());assert meta['status']=='待转写' and meta['duration']>2
 print('PASS real helper -> LaunchServices cold start -> fixture recording -> repeat press -> archived. Time incl event injection and polling:', round(dt,3),'s')
finally:
 p.terminate();p.wait()

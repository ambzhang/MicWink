// Compile with the real helper implementation. Replace only the OS launcher
// in this harness, so exercising the physical press handler cannot open a real microphone.
#import <Cocoa/Cocoa.h>
#import <objc/runtime.h>
#define main meetingKeysEntry
#import "../Helper/MeetingKeys.m"
#undef main
static int launches=0;
static void fixtureOpen(id a,SEL s,NSURL *u,NSWorkspaceOpenConfiguration *c,void (^cb)(NSRunningApplication*,NSError*)){ launches++;cb(nil,nil); }
static NSArray *fixtureInstances(id a,SEL s,NSString *k){return @[];}
int main(int argc,const char **argv){@autoreleasepool{
 [NSApplication sharedApplication];base=[NSURL fileURLWithPath:[NSString stringWithUTF8String:argv[1]]];appURL=NSBundle.mainBundle.bundleURL;
 method_setImplementation(class_getInstanceMethod(NSWorkspace.class,@selector(openApplicationAtURL:configuration:completionHandler:)),(IMP)fixtureOpen);
 method_setImplementation(class_getClassMethod(NSRunningApplication.class,@selector(runningApplicationsWithBundleIdentifier:)),(IMP)fixtureInstances);
 [@{@"enabled":@YES,@"code":@80,@"mods":@(cmdKey|controlKey|optionKey|shiftKey),@"revision":@"test"}writeToURL:file(@"Shortcut.plist") atomically:YES];
 load();if(!handle)return 1;
 EventHotKeyRef conflict=NULL;EventHotKeyID id2={'Test',2};
 if(RegisterEventHotKey(80,cmdKey|controlKey|optionKey|shiftKey,id2,GetApplicationEventTarget(),0,&conflict)==noErr){UnregisterEventHotKey(conflict);return 2;}
 EventRef down=NULL,up=NULL;CreateEvent(NULL,kEventClassKeyboard,kEventHotKeyPressed,0,kEventAttributeNone,&down);CreateEvent(NULL,kEventClassKeyboard,kEventHotKeyReleased,0,kEventAttributeNone,&up);
 press(NULL,down,NULL);press(NULL,down,NULL);press(NULL,down,NULL);if(launches!=1)return 3;press(NULL,up,NULL);press(NULL,down,NULL);if(launches!=2)return 4;
 NSArray *events=[NSFileManager.defaultManager contentsOfDirectoryAtURL:file(@"KeyEvents") includingPropertiesForKeys:nil options:0 error:NULL];
 UnregisterEventHotKey(handle);ReleaseEvent(down);ReleaseEvent(up);
 if(events.count!=2)return 5;puts("PASS Carbon registration, occupied combo, repeat suppression, two distinct presses, cold-launch request.");return 0;
}}

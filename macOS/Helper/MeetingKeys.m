#import <Cocoa/Cocoa.h>
#import <Carbon/Carbon.h>
#include <sys/file.h>
#include <fcntl.h>
#include <unistd.h>
static NSURL *base,*appURL;
static EventHotKeyRef handle;
static int boundCode=-1,boundMods=-1;
static BOOL held=NO;
static NSString *const ping=@"local.micwink.community.keys.config";
static NSString *const toggle=@"local.micwink.community.keys.toggle";
static NSURL *file(NSString *s){return [base URLByAppendingPathComponent:s];}
static void load(void){
 NSDictionary *cfg=[NSDictionary dictionaryWithContentsOfURL:file(@"Shortcut.plist")];
 if(![cfg[@"enabled"] boolValue]){[NSApp terminate:nil];return;}
 int code=[cfg[@"code"] intValue],mods=[cfg[@"mods"] intValue];OSStatus error=noErr;
 if(!handle||code!=boundCode||mods!=boundMods){
  if(code<0||code>127||!(mods&(cmdKey|controlKey|optionKey)))error=paramErr;
  else {EventHotKeyRef next=NULL; EventHotKeyID key={'MntK',1};
   error=RegisterEventHotKey(code,mods,key,GetApplicationEventTarget(),kEventHotKeyExclusive,&next);
   if(error==noErr){if(handle)UnregisterEventHotKey(handle);handle=next;boundCode=code;boundMods=mods;held=NO;}}
 }
 [@{@"revision":cfg[@"revision"]?:@"",@"result":@(error)} writeToURL:file(@"ShortcutState.plist") atomically:YES];
 if(error!=noErr&&!handle)[NSApp terminate:nil];
}
static OSStatus press(EventHandlerCallRef next,EventRef event,void *data){
 if(GetEventKind(event)==kEventHotKeyReleased){held=NO;return noErr;}if(held)return noErr;held=YES;
 NSURL *queue=file(@"KeyEvents");[[NSFileManager defaultManager]createDirectoryAtURL:queue withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:NULL];
 NSString *name=[NSString stringWithFormat:@"%020.6f-%@.plist",NSDate.date.timeIntervalSince1970,NSUUID.UUID.UUIDString];
 if(![@{@"time":@(NSDate.date.timeIntervalSince1970)}writeToURL:[queue URLByAppendingPathComponent:name] atomically:YES])return noErr;
 [[NSDistributedNotificationCenter defaultCenter]postNotificationName:toggle object:nil userInfo:nil deliverImmediately:YES];
 if(![NSRunningApplication runningApplicationsWithBundleIdentifier:@"local.micwink.community.desktop"].count){
 NSWorkspaceOpenConfiguration *cfg=NSWorkspaceOpenConfiguration.configuration;cfg.activates=YES;
 [NSWorkspace.sharedWorkspace openApplicationAtURL:appURL configuration:cfg completionHandler:^(NSRunningApplication *app,NSError *err){if(err)NSLog(@"Meeting app could not be started: %ld",(long)err.code);}];}
 return noErr;
}
int main(void){@autoreleasepool{
 base=[[[NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask] firstObject] URLByAppendingPathComponent:@"MicWink Community"];
 // Service Management also launches the login item immediately upon registration.
 // Only the process holding this lock may bind the key or publish its status.
 if(![NSFileManager.defaultManager createDirectoryAtURL:base withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:NULL])return 1;
 int lease=open(file(@"ShortcutHelper.lock").fileSystemRepresentation,O_CREAT|O_RDWR|O_CLOEXEC|O_NOFOLLOW,0600);
 if(lease<0)return 1;
 if(flock(lease,LOCK_EX|LOCK_NB)!=0){int error=errno;close(lease);return error==EWOULDBLOCK?0:1;}
 [NSApplication sharedApplication];[NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
 appURL=NSBundle.mainBundle.bundleURL;for(int n=0;n<4;n++)appURL=appURL.URLByDeletingLastPathComponent;
 EventTypeSpec kinds[2]={{kEventClassKeyboard,kEventHotKeyPressed},{kEventClassKeyboard,kEventHotKeyReleased}};
 InstallApplicationEventHandler(&press,2,kinds,NULL,NULL);
 [[NSDistributedNotificationCenter defaultCenter]addObserverForName:ping object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n){load();}];
 load();if(handle)[NSApp run];
 close(lease);
}return 0;}

#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>
#import <CoreAudio/CoreAudio.h>
#import <CoreAudio/AudioHardwareTapping.h>
#import <CoreAudio/CATapDescription.h>
#import <unistd.h>
#import <poll.h>

// This helper taps only its own AVAudioEngine. It never taps a microphone or other apps.
static AudioObjectID dev=0,tap=0;
static void clean(void){
 if(dev)AudioHardwareDestroyAggregateDevice(dev);
 if(@available(macOS 14.2,*)){if(tap)AudioHardwareDestroyProcessTap(tap);}
}
static volatile sig_atomic_t quit=0;
static void interruption(int n){quit=1;}
static bool command(char *buf,int cap,int timeout){
 int ticks=0;struct pollfd fd={STDIN_FILENO,POLLIN,0};
 while(!quit && ticks++<timeout*10){int ok=poll(&fd,1,100);if(ok==1)return fgets(buf,cap,stdin)!=NULL;}
 return false;
}
static NSData *objects(AudioObjectID obj,AudioObjectPropertySelector sel,AudioObjectPropertyScope scope){
 AudioObjectPropertyAddress a={sel,scope,0};UInt32 size=0;if(AudioObjectGetPropertyDataSize(obj,&a,0,NULL,&size)||!size||size>65536)return nil;
 NSMutableData *buf=[NSMutableData dataWithLength:size];return AudioObjectGetPropertyData(obj,&a,0,NULL,&size,buf.mutableBytes)==noErr?buf:nil;
}
static BOOL imeReadsDevice(void){
 NSData *list=objects(kAudioObjectSystemObject,kAudioHardwarePropertyProcessObjectList,kAudioObjectPropertyScopeGlobal);const AudioObjectID *procs=list.bytes;
 for(NSUInteger i=0;i<list.length/sizeof(*procs);i++){
  AudioObjectPropertyAddress a={kAudioProcessPropertyIsRunningInput,kAudioObjectPropertyScopeGlobal,0};UInt32 on=0,sz=sizeof(on);
  if(AudioObjectGetPropertyData(procs[i],&a,0,NULL,&sz,&on)||!on)continue;
  a.mSelector=kAudioProcessPropertyBundleID;CFStringRef cf=NULL;sz=sizeof(cf);if(AudioObjectGetPropertyData(procs[i],&a,0,NULL,&sz,&cf)||!cf)continue;NSString *bid=CFBridgingRelease(cf);
  if(![bid.lowercaseString hasPrefix:@"com.bytedance.inputmethod.doubaoime"])continue;
  NSData *ids=objects(procs[i],kAudioProcessPropertyDevices,kAudioDevicePropertyScopeInput);const AudioObjectID *devices=ids.bytes;
  // Sonoma sometimes reports no device list even for an active IME client.
  // The caller separately requires active IO on our own aggregate; the user selects it in Doubao.
  if(!ids.length)return YES;
  for(NSUInteger j=0;j<ids.length/sizeof(*devices);j++)if(devices[j]==dev)return YES;
 }return NO;
}

static int run(NSString *path,BOOL inspect){
 if(@available(macOS 14.2,*)){
 NSError *err=nil;AVAudioFile *file=[[AVAudioFile alloc]initForReading:[NSURL fileURLWithPath:path] error:&err];if(!file || file.length==0)return 2;
 AVAudioEngine *engine=[[AVAudioEngine alloc]init];AVAudioPlayerNode *p=[[AVAudioPlayerNode alloc]init];[engine attachNode:p];[engine connect:p to:engine.mainMixerNode format:file.processingFormat];
 // Establish a Core Audio process object with silence. No file samples are scheduled yet.
 [engine prepare];if(![engine startAndReturnError:&err]){fprintf(stderr,"audio engine unavailable\n");return 3;}
 pid_t pid=getpid();AudioObjectID proc=0;UInt32 n=sizeof(proc);AudioObjectPropertyAddress prop={kAudioHardwarePropertyTranslatePIDToProcessObject,kAudioObjectPropertyScopeGlobal,kAudioObjectPropertyElementMain};
 OSStatus rc=AudioObjectGetPropertyData(kAudioObjectSystemObject,&prop,sizeof(pid),&pid,&n,&proc);if(rc || !proc){fprintf(stderr,"process %d\n",rc);return 4;}
 CATapDescription *desc=[[CATapDescription alloc]initMonoMixdownOfProcesses:@[@(proc)]];desc.name=@"速纪 · 仅本段录音";desc.privateTap=NO;desc.muteBehavior=CATapMuted;
 rc=AudioHardwareCreateProcessTap(desc,&tap);if(rc||!tap){fprintf(stderr,"tap %d\n",rc);return 5;}
 NSString *uid=inspect ? [@"local.micwink.community.mic." stringByAppendingString:NSUUID.UUID.UUIDString] : [NSString stringWithFormat:@"local.micwink.community.mic.%u",getuid()];
 NSDictionary *props=@{@kAudioAggregateDeviceNameKey:@"速纪 · 会议音频",@kAudioAggregateDeviceUIDKey:uid,@kAudioAggregateDeviceIsPrivateKey:@NO,@kAudioAggregateDeviceIsStackedKey:@NO,@kAudioAggregateDeviceTapAutoStartKey:@YES,@kAudioAggregateDeviceTapListKey:@[@{@kAudioSubTapUIDKey:desc.UUID.UUIDString,@kAudioSubTapDriftCompensationKey:@YES}]};
 rc=AudioHardwareCreateAggregateDevice((__bridge CFDictionaryRef)props,&dev);if(rc||!dev){fprintf(stderr,"device %d\n",rc);return 6;}
 prop=(AudioObjectPropertyAddress){kAudioDevicePropertyStreams,kAudioDevicePropertyScopeInput,kAudioObjectPropertyElementMain};UInt32 streamBytes=0;
 for(int i=0;i<50 && !streamBytes;i++){AudioObjectGetPropertyDataSize(dev,&prop,0,NULL,&streamBytes);if(!streamBytes)usleep(50000);}
 if(!streamBytes){fprintf(stderr,"no input streams\n");return 7;}
 printf("READY %s\n",uid.UTF8String);fflush(stdout);
 char line[40]={0};
 if(!command(line,sizeof(line),600)||strncmp(line,"PLAY",4)!=0)return 0;

 if(!inspect){
  AudioObjectPropertyAddress active={kAudioDevicePropertyDeviceIsRunningSomewhere,kAudioObjectPropertyScopeGlobal,0};
  BOOL opened=NO;for(int i=0;i<1800 && !quit;i++){UInt32 on=0,sz=sizeof(on);AudioObjectGetPropertyData(dev,&active,0,NULL,&sz,&on);if(on && imeReadsDevice()){opened=YES;break;}struct pollfd fd={STDIN_FILENO,POLLIN,0};if(poll(&fd,1,100)>0)return 11;}
  if(!opened){fprintf(stderr,"no virtual input client\n");return 13;}
 }
 if(!inspect){puts("IME_AND_VIRTUAL_INPUT_ACTIVE");}puts("PLAYING");fflush(stdout);
 [p scheduleFile:file atTime:nil completionHandler:nil];[p play];
 double duration=(double)file.length/file.processingFormat.sampleRate;
 for(int i=0;i<(int)ceil((duration+.35)*20);i++){
  // EOF or a stop command cancels immediately if the parent exits.
  struct pollfd fd={STDIN_FILENO,POLLIN,0};int event=poll(&fd,1,50);
  if(quit || event>0 || (!inspect && i%10==8 && !imeReadsDevice())){[p stop];[engine stop];return 11;}
 }
 [p stop];[engine stop];puts("DONE");fflush(stdout);
 // Let the IME finalize recording before releasing its input, bounded on parent failure.
 if(!inspect)command(line,sizeof(line),300);
 return 0;
 }return 12;
}
int main(int argc,const char **argv){@autoreleasepool{
 if(argc!=3)return 1;BOOL inspect=strcmp(argv[1],"--inspect")==0;if(!inspect && strcmp(argv[1],"--meeting")!=0)return 1;
 signal(SIGTERM,interruption);signal(SIGINT,interruption);signal(SIGPIPE,SIG_IGN);atexit(clean);
 return run(@(argv[2]),inspect);
}}

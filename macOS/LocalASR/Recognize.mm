#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>
#include <whisper/whisper.h>
#include <algorithm>
#include <cmath>
#include <cstdio>

// Runs only for a user-requested file transcription. No microphone or network APIs.
int main(int argc,const char **argv){@autoreleasepool{
 if(argc!=4)return 2;
 NSURL *input=[NSURL fileURLWithPath:@(argv[2])];NSError *err=nil;
 AVAudioFile *audio=[[AVAudioFile alloc]initForReading:input commonFormat:AVAudioPCMFormatFloat32 interleaved:NO error:&err];
 if(!audio||audio.processingFormat.channelCount!=1||audio.processingFormat.sampleRate!=16000||audio.length<=0||audio.length>16000LL*361)return 3;
 AVAudioPCMBuffer *buf=[[AVAudioPCMBuffer alloc]initWithPCMFormat:audio.processingFormat frameCapacity:(AVAudioFrameCount)audio.length];
 if(!buf||![audio readIntoBuffer:buf error:&err]||!buf.floatChannelData||buf.frameLength!=audio.length)return 3;
 const float *samples=buf.floatChannelData[0];float peak=0;for(AVAudioFrameCount i=0;i<buf.frameLength;i++)peak=std::max(peak,std::abs(samples[i]));
 if(peak<1.e-5f){puts("[]");return 0;}
 auto ctxParams=whisper_context_default_params();
 // The CPU path also works on Intel Macs and when no Metal device is available.
 ctxParams.use_gpu=false;struct whisper_context *ctx=whisper_init_from_file_with_params(argv[1],ctxParams);if(!ctx)return 4;
 auto p=whisper_full_default_params(WHISPER_SAMPLING_GREEDY);
 p.print_progress=false;p.print_realtime=false;p.print_timestamps=false;p.print_special=false;p.translate=false;p.no_context=true;
 p.language=argv[3];p.n_threads=std::max(1,std::min(4,(int)NSProcessInfo.processInfo.activeProcessorCount-1));
 int ec=whisper_full(ctx,p,samples,(int)buf.frameLength);NSMutableArray *segments=[NSMutableArray array];
 if(ec==0)for(int i=0;i<whisper_full_n_segments(ctx);i++){const char *raw=whisper_full_get_segment_text(ctx,i);if(!raw)continue;
 NSString *text=[[NSString stringWithUTF8String:raw] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
 if(!text.length)continue;
 [segments addObject:@{@"start":@(whisper_full_get_segment_t0(ctx,i)/100.0),@"end":@(whisper_full_get_segment_t1(ctx,i)/100.0),@"text":text}];}
 whisper_free(ctx);if(ec!=0)return 5;
 NSData *out=[NSJSONSerialization dataWithJSONObject:segments options:0 error:&err];
 if(!out)return 6;return fwrite(out.bytes,1,out.length,stdout)==out.length?0:7;
}}

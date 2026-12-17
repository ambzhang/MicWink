#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>
#import <AudioToolbox/AudioToolbox.h>
#import <unistd.h>
@interface Sink:NSObject<AVCaptureAudioDataOutputSampleBufferDelegate>
@property double peak;@property long long samples;
@end
@implementation Sink
-(void)captureOutput:(AVCaptureOutput*)out didOutputSampleBuffer:(CMSampleBufferRef)b fromConnection:(AVCaptureConnection*)connection{
 CMBlockBufferRef buf=CMSampleBufferGetDataBuffer(b);if(!buf)return;size_t size=CMBlockBufferGetDataLength(buf);if(size>1000000)return;NSMutableData*d=[NSMutableData dataWithLength:size];if(CMBlockBufferCopyDataBytes(buf,0,size,d.mutableBytes))return;
 const AudioStreamBasicDescription *f=CMAudioFormatDescriptionGetStreamBasicDescription(CMSampleBufferGetFormatDescription(b));if(!f)return;
 if(f->mBitsPerChannel==16){int16_t*v=d.mutableBytes;for(size_t i=0;i<size/2;i++)self.peak=fmax(self.peak,fabs(v[i]/32768.));self.samples+=size/2;}
}
@end
int main(int argc,const char **argv){@autoreleasepool{
 if(argc!=2||strncmp(argv[1],"local.micwink.community.mic.",23))return 2;AVCaptureDevice *d=[AVCaptureDevice deviceWithUniqueID:@(argv[1])];if(!d)return 3;
 NSError*err=nil;AVCaptureDeviceInput*in=[AVCaptureDeviceInput deviceInputWithDevice:d error:&err];if(!in){fprintf(stderr,"permission/input: %ld\n",(long)err.code);return 4;}
 AVCaptureSession*s=[AVCaptureSession new];if(![s canAddInput:in])return 5;[s addInput:in];AVCaptureAudioDataOutput *o=[AVCaptureAudioDataOutput new];o.audioSettings=@{AVFormatIDKey:@(kAudioFormatLinearPCM),AVLinearPCMBitDepthKey:@16,AVLinearPCMIsFloatKey:@NO,AVSampleRateKey:@16000,AVNumberOfChannelsKey:@1};Sink*receiver=[Sink new];dispatch_queue_t q=dispatch_queue_create("suji.av.receiver",DISPATCH_QUEUE_SERIAL);[o setSampleBufferDelegate:receiver queue:q];if(![s canAddOutput:o])return 6;[s addOutput:o];[s startRunning];if(!s.running)return 7;puts("LISTENING");fflush(stdout);sleep(7);[s stopRunning];dispatch_sync(q,^{});printf("AVFoundation 16k mono sample values: %lld peak %.5f\n",receiver.samples,receiver.peak);return receiver.peak>.001?0:8;
}}

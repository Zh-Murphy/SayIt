// Local macOS capture for a hidden main WKWebView. No file, server or system clipboard.
#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>
#import <Foundation/Foundation.h>

@interface LocalMic : NSObject <AVCaptureAudioDataOutputSampleBufferDelegate>
@property(nonatomic,strong) AVCaptureSession *session;
@property(nonatomic,strong) AVCaptureAudioDataOutput *out;
@property(nonatomic,strong) NSMutableData *pcm;
@property(nonatomic,strong) dispatch_queue_t samples;
@property(nonatomic) BOOL failed;
@property(nonatomic) double started;
@property(nonatomic) double lastPoll;
@property(nonatomic) uint64_t token;
@end

@implementation LocalMic
- (void)captureOutput:(AVCaptureOutput *)output didOutputSampleBuffer:(CMSampleBufferRef)sample
        fromConnection:(AVCaptureConnection *)conn {
    const AudioStreamBasicDescription *fmt =
        CMAudioFormatDescriptionGetStreamBasicDescription(CMSampleBufferGetFormatDescription(sample));
    CMBlockBufferRef block = CMSampleBufferGetDataBuffer(sample);
    size_t n = block ? CMBlockBufferGetDataLength(block) : 0;
    if (!fmt || fmt->mFormatID != kAudioFormatLinearPCM || fmt->mSampleRate != 16000 ||
        fmt->mChannelsPerFrame != 1 || fmt->mBitsPerChannel != 16 || fmt->mBytesPerFrame != 2 ||
        !n || n%2 || n > 320000 || self.pcm.length + n > 320000) {
        self.failed = YES;
        return;
    }
    NSUInteger offset = self.pcm.length;
    [self.pcm increaseLengthBy:n];
    if (CMBlockBufferCopyDataBytes(block, 0, n, (uint8_t *)self.pcm.mutableBytes + offset) != noErr) {
        self.pcm.length = offset;
        self.failed = YES;
    }
}
@end

static LocalMic *active;
static double nowSeconds(void) { return NSProcessInfo.processInfo.systemUptime; }
static void closeSession(LocalMic *mic) {
    if (mic.session.running) [mic.session stopRunning];
    [mic.out setSampleBufferDelegate:nil queue:NULL];
    dispatch_sync(mic.samples, ^{});
    if (active == mic) active = nil;
}
static void watchdog(LocalMic *mic) {
    __weak LocalMic *weakMic = mic;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC),dispatch_get_global_queue(QOS_CLASS_UTILITY,0), ^{
        @synchronized(LocalMic.class) {
            LocalMic *m = weakMic;
            if (!m || active != m) return;
            double now = nowSeconds();
            if (now - m.lastPoll > 6 || now - m.started > 305) closeSession(m);
            else watchdog(m);
        }
    });
}

// The first macOS permission dialog is handled in the visible app, never here.
int sayit_start(uint64_t token, const char *preferredName) {
    @autoreleasepool { @synchronized(LocalMic.class) {
        if (active || !token || [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeAudio] != AVAuthorizationStatusAuthorized) return 1;
        LocalMic *mic = [LocalMic new];
        mic.samples = dispatch_queue_create("local.sayit.samples", DISPATCH_QUEUE_SERIAL);
        mic.token = token;
        mic.pcm = [NSMutableData data];
        @try {
            AVCaptureDevice *device = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeAudio];
            NSString *preferred = [NSString stringWithUTF8String:preferredName];
            if (preferred.length) {
                device = nil;
                AVCaptureDeviceDiscoverySession *devices = [AVCaptureDeviceDiscoverySession
                    discoverySessionWithDeviceTypes:@[AVCaptureDeviceTypeMicrophone,AVCaptureDeviceTypeExternal]
                    mediaType:AVMediaTypeAudio position:AVCaptureDevicePositionUnspecified];
                for (AVCaptureDevice *candidate in devices.devices) {
                    if ([candidate.localizedName isEqualToString:preferred]) { device = candidate; break; }
                }
            }
            if (!device) return 2;
            AVCaptureDeviceInput *input = [AVCaptureDeviceInput deviceInputWithDevice:device error:NULL];
            mic.session = [AVCaptureSession new];
            if (!input || ![mic.session canAddInput:input]) return 3;
            [mic.session addInput:input];
            mic.out = [AVCaptureAudioDataOutput new];
            mic.out.audioSettings = @{ AVFormatIDKey:@(kAudioFormatLinearPCM), AVSampleRateKey:@16000,
                AVNumberOfChannelsKey:@1, AVLinearPCMBitDepthKey:@16, AVLinearPCMIsFloatKey:@NO,
                AVLinearPCMIsBigEndianKey:@NO, AVLinearPCMIsNonInterleaved:@NO };
            if (![mic.session canAddOutput:mic.out]) return 4;
            [mic.session addOutput:mic.out];
            [mic.out setSampleBufferDelegate:mic queue:mic.samples];
            [mic.session startRunning];
            if (!mic.session.running) { closeSession(mic); return 5; }
            mic.started = mic.lastPoll = nowSeconds();
            active = mic;
            watchdog(mic);
            return 0;
        } @catch (NSException *exception) {
            closeSession(mic);
            return 6;
        }
    } }
}

int sayit_pull(uint64_t token, int finish, void (*receive)(void *, const void *, size_t), void *ctx) {
    @autoreleasepool { @synchronized(LocalMic.class) {
        LocalMic *mic = active;
        if (!mic || mic.token != token) return 1;
        if (finish) closeSession(mic);
        mic.lastPoll = nowSeconds();
        __block BOOL failed;
        dispatch_sync(mic.samples, ^{
            failed = mic.failed;
            if (!failed && mic.pcm.length) receive(ctx,mic.pcm.bytes,mic.pcm.length);
            mic.pcm.length = 0;
        });
        if (failed && !finish) closeSession(mic);
        return failed ? 2 : 0;
    } }
}

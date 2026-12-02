#import "LoopAudio.h"
#import <AudioToolbox/AudioToolbox.h>

static const UInt32 FramesPerBuffer = 3072;
static const NSUInteger BufferCount = 3;

@interface LoopAudio () {
    ExtAudioFileRef _file;
    AudioQueueRef _queue;
    AudioStreamBasicDescription _format;
    NSUInteger _buffersInFlight;
    BOOL _endOfFile;
    BOOL _failed;
}
@property (nonatomic, readwrite, getter=isPlaying) BOOL playing;
@end

@implementation LoopAudio

- (instancetype)initWithURL:(NSURL *)url {
    self = [super init];
    if (!self) return nil;

    AudioStreamBasicDescription source = {0};
    UInt32 size = sizeof(source);
    SInt64 frames = 0;
    UInt32 lengthSize = sizeof(frames);
    if (ExtAudioFileOpenURL((__bridge CFURLRef)url, &_file) != noErr ||
        ExtAudioFileGetProperty(_file, kExtAudioFileProperty_FileDataFormat, &size, &source) != noErr ||
        ExtAudioFileGetProperty(_file, kExtAudioFileProperty_FileLengthFrames, &lengthSize, &frames) != noErr ||
        frames <= 0 || source.mSampleRate <= 0 || source.mChannelsPerFrame == 0) {
        return nil;
    }

    _format.mSampleRate = source.mSampleRate;
    _format.mFormatID = kAudioFormatLinearPCM;
    _format.mFormatFlags = kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked | kAudioFormatFlagsNativeEndian;
    _format.mChannelsPerFrame = MIN(source.mChannelsPerFrame, 2);
    _format.mBitsPerChannel = 16;
    _format.mFramesPerPacket = 1;
    _format.mBytesPerFrame = _format.mChannelsPerFrame * sizeof(SInt16);
    _format.mBytesPerPacket = _format.mBytesPerFrame;
    if (ExtAudioFileSetProperty(_file, kExtAudioFileProperty_ClientDataFormat, sizeof(_format), &_format) != noErr) {
        return nil;
    }
    return self;
}

- (void)dealloc {
    [self stop];
    if (_file) ExtAudioFileDispose(_file);
}

// Called on the main queue, where playback controls and completion also run.
- (void)fillBuffer:(AudioQueueBufferRef)buffer {
    if (_failed || (_endOfFile && !self.repeats)) return;

    UInt32 written = 0;
    BOOL justRewound = NO;
    while (written < FramesPerBuffer) {
        if (_endOfFile) {
            if (!self.repeats) break;
            if (ExtAudioFileSeek(_file, 0) != noErr) {
                _failed = YES;
                break;
            }
            _endOfFile = NO;
            justRewound = YES;
        }

        UInt32 framesRead = FramesPerBuffer - written;
        AudioBufferList output = {
            .mNumberBuffers = 1,
            .mBuffers = {{
                .mNumberChannels = _format.mChannelsPerFrame,
                .mDataByteSize = framesRead * _format.mBytesPerFrame,
                .mData = (uint8_t *)buffer->mAudioData + written * _format.mBytesPerFrame,
            }},
        };
        if (ExtAudioFileRead(_file, &framesRead, &output) != noErr ||
            (framesRead == 0 && justRewound)) {
            _failed = YES;
            break;
        }
        _endOfFile = framesRead == 0;
        justRewound = NO;
        written += framesRead;
    }

    if (written == 0) return;
    buffer->mAudioDataByteSize = written * _format.mBytesPerFrame;
    if (AudioQueueEnqueueBuffer(_queue, buffer, 0, NULL) != noErr) {
        _failed = YES;
        return;
    }
    _buffersInFlight++;
}

- (void)bufferReturned:(AudioQueueBufferRef)buffer fromQueue:(AudioQueueRef)queue {
    if (_queue != queue) return;
    _buffersInFlight--;
    [self fillBuffer:buffer];
    if (_buffersInFlight != 0) return;

    self.playing = NO;
    BOOL success = !_failed;
    __weak LoopAudio *weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        LoopAudio *player = weakSelf;
        if (player && player->_queue == queue && player.didFinish) player.didFinish(player, success);
    });
}

- (BOOL)play {
    if (!_queue) {
        __weak LoopAudio *weakSelf = self;
        OSStatus result = AudioQueueNewOutputWithDispatchQueue(&_queue, &_format, 0,
            dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0),
            ^(AudioQueueRef queue, AudioQueueBufferRef buffer) {
                // Return before AppKit processes the buffer so disposal can drain these callbacks.
                dispatch_async(dispatch_get_main_queue(), ^{
                    [weakSelf bufferReturned:buffer fromQueue:queue];
                });
            });
        if (result != noErr) return NO;

        for (NSUInteger i = 0; i < BufferCount; i++) {
            AudioQueueBufferRef buffer;
            if (AudioQueueAllocateBuffer(_queue, FramesPerBuffer * _format.mBytesPerFrame, &buffer) != noErr) {
                [self stop];
                return NO;
            }
            [self fillBuffer:buffer];
        }
        if (_buffersInFlight == 0 || _failed) {
            [self stop];
            return NO;
        }
    }

    self.playing = AudioQueueStart(_queue, NULL) == noErr;
    return self.isPlaying;
}

- (void)pause {
    if (_queue && AudioQueuePause(_queue) == noErr) self.playing = NO;
}

- (void)stop {
    AudioQueueRef queue = _queue;
    _queue = NULL;
    self.playing = NO;
    _buffersInFlight = 0;
    if (queue) AudioQueueDispose(queue, true);
}

@end

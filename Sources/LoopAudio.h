#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface LoopAudio : NSObject
@property (nonatomic) BOOL repeats;
@property (nonatomic, readonly, getter=isPlaying) BOOL playing;
@property (nonatomic, copy, nullable) void (^didFinish)(LoopAudio *, BOOL);

- (nullable instancetype)initWithURL:(NSURL *)url;
- (BOOL)play;
- (void)pause;
- (void)stop;
@end

NS_ASSUME_NONNULL_END

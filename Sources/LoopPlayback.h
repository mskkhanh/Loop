#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, LoopRepeatMode) {
    LoopRepeatOff = 0,
    LoopRepeatList,
    LoopRepeatTrack,
};

@interface LoopTrack : NSObject
@property (nonatomic, copy, readonly) NSString *title;
@property (nonatomic, copy, readonly) NSString *identifier;
@end

@interface LoopPlayback : NSObject
@property (nonatomic, readonly) NSArray<LoopTrack *> *tracks;
@property (nonatomic, nullable, readonly) LoopTrack *currentTrack;
@property (nonatomic, readonly, getter=isPlaying) BOOL playing;
@property (nonatomic) LoopRepeatMode repeatMode;
@property (nonatomic, copy, nullable, readonly) NSString *message;
@property (nonatomic, copy, nullable) void (^onChange)(void);

- (instancetype)initWithDefaults:(NSUserDefaults *)defaults bundle:(NSBundle *)bundle;
- (void)addAudioAtURL:(NSURL *)url;
- (void)restoreSounds;
- (void)removeTrack:(LoopTrack *)track;
- (void)moveTrack:(LoopTrack *)track beforeTrack:(nullable LoopTrack *)destination;
- (void)activateTrack:(LoopTrack *)track;
- (void)playPlayback;
- (void)stopPlayback;
- (void)togglePlayback;
@end

NS_ASSUME_NONNULL_END

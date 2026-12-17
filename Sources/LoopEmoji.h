#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// The emoji picker for every app. Typing ":" opens a box near the caret, more letters filter it (Vietnamese or English,
// with or without accents), the arrow keys choose, Enter replaces ":sao" with the emoji.
//
// It reads the keys with an event tap placed AFTER the input methods (OpenKey, Unikey and the like), so it sees the
// Vietnamese text they produce, not the raw keys. It needs the Accessibility permission (and Input Monitoring).
@interface LoopEmoji : NSObject
// Called when the state changes, for example when the permission is granted and the picker starts.
@property (nonatomic, copy, nullable) void (^onChange)(void);
// 0: off, 1: on, 2: on but macOS has not granted the permission yet.
@property (nonatomic, readonly) NSInteger status;
@property (nonatomic) BOOL enabled;
- (instancetype)initWithIndexURL:(NSURL *)url;
- (void)start;
@end

NS_ASSUME_NONNULL_END

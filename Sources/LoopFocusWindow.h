#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

// The Pomodoro window: countdown, durations, blocked apps and statistics. Loop itself keeps the timer.
@interface LoopFocusWindow : NSWindowController
- (instancetype)initWithSend:(void (^)(NSDictionary *))send;
- (void)refresh:(NSDictionary *)state;
@end

NS_ASSUME_NONNULL_END

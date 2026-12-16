#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

// The Pomodoro window: countdown, durations, blocked apps and statistics. Loop itself keeps the timer.
@interface LoopFocusWindow : NSWindowController
- (instancetype)initWithAnchor:(NSRect)anchor send:(void (^)(NSDictionary *))send;
- (void)refresh:(NSDictionary *)state;
// 0 is the times, 1 the statistics, 2 the blocked apps.
- (void)showTab:(NSInteger)tab;
@end

NS_ASSUME_NONNULL_END

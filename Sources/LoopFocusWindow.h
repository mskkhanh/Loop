#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, LoopFocusTab) {
    LoopFocusTabTimer,
    LoopFocusTabGeneral,
    LoopFocusTabStatistics,
    LoopFocusTabBlockApps,
};

// The Pomodoro window: countdown, durations, blocked apps and statistics. Loop itself keeps the timer.
@interface LoopFocusWindow : NSWindowController
@property (nonatomic) NSRect pillFrame;
- (instancetype)initWithAnchor:(NSRect)anchor send:(void (^)(NSDictionary *))send close:(void (^)(void))close;
- (void)refresh:(NSDictionary *)state;
- (void)hide;
- (BOOL)containsPointer:(NSPoint)point;
- (BOOL)preventsPointerCloseAtPoint:(NSPoint)point;
- (void)showTab:(LoopFocusTab)tab;
@end

NS_ASSUME_NONNULL_END

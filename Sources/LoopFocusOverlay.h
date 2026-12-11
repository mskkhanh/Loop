#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

// The Pomodoro clock is a small dark floating pill, centred below the menu bar or notch by default.
// It can be dragged anywhere. It appears only while a period runs or is paused and shows only the countdown as mm:ss.
@interface LoopFocusOverlay : NSObject
// A right-click on the clock opens the Pomodoro window.
@property (nonatomic, copy, nullable) void (^onOpen)(void);
// A double-click opens statistics. Option-double-click resets the clock position.
@property (nonatomic, copy, nullable) void (^onOpenStats)(void);
// A nil title hides the clock. The task appears in a small box next to it while the mouse is over the clock.
- (void)showTitle:(nullable NSString *)title task:(nullable NSString *)task;
@end

NS_ASSUME_NONNULL_END

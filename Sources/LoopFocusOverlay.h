#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

// The Pomodoro clock: a small dark pill floating at a fixed place, centred just below the menu bar (under the
// notch on a MacBook that has one). A right-click opens the Pomodoro window, a left-click does nothing. It is shown only while a period runs or is paused, and holds only the countdown as mm:ss.
@interface LoopFocusOverlay : NSObject
// A right-click on the clock opens the Pomodoro window.
@property (nonatomic, copy, nullable) void (^onOpen)(void);
// title nil hides the clock. phase is "work" or "break". The task shows as a tooltip on the clock.
- (void)showTitle:(nullable NSString *)title phase:(NSString *)phase paused:(BOOL)paused task:(nullable NSString *)task;
@end

NS_ASSUME_NONNULL_END

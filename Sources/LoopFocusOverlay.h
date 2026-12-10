#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

// The Pomodoro clock: a small dark pill floating at a fixed place, centred just below the menu bar (under the
// notch on a MacBook that has one). A right-click opens the Pomodoro window, a left-click does nothing. It is shown only while a period runs or is paused, and holds only the countdown as mm:ss.
@interface LoopFocusOverlay : NSObject
// A right-click on the clock opens the Pomodoro window.
@property (nonatomic, copy, nullable) void (^onOpen)(void);
// A double-click on the clock opens the window on the statistics.
@property (nonatomic, copy, nullable) void (^onOpenStats)(void);
// title nil hides the clock. The text is white in every state. The task shows in a small box under the clock while the mouse is over it.
- (void)showTitle:(nullable NSString *)title task:(nullable NSString *)task;
@end

NS_ASSUME_NONNULL_END

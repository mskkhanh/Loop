#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

// The Pomodoro clock: a small dark pill floating at a fixed place, centred just below the menu bar (under the
// notch on a MacBook that has one). A right-click opens a menu, a left-click does nothing. It is shown only while a period runs or is paused, and holds only the countdown as mm:ss.
@interface LoopFocusOverlay : NSObject
// The right-click menu on the clock: open the Pomodoro window, pause or continue, stop.
@property (nonatomic, copy, nullable) void (^onOpen)(void);
@property (nonatomic, copy, nullable) void (^onToggle)(void);
@property (nonatomic, copy, nullable) void (^onStop)(void);
// title nil hides the clock. phase is "work" or "break".
- (void)showTitle:(nullable NSString *)title phase:(NSString *)phase paused:(BOOL)paused;
@end

NS_ASSUME_NONNULL_END

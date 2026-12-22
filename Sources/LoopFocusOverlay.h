#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

// The Pomodoro clock is a small dark floating pill, centred below the menu bar or notch by default.
// It can be dragged anywhere and appears while a period runs or is paused.
@interface LoopFocusOverlay : NSObject
// Either button toggles the window.
@property (nonatomic, copy, nullable) void (^onOpen)(void);
@property (nonatomic, copy, nullable) BOOL (^onHoverOpen)(void);
@property (nonatomic, copy, nullable) void (^onNoteHover)(void);
@property (nonatomic, copy, nullable) void (^onNoteClick)(void);
@property (nonatomic) BOOL musicOpen;
// The list was clicked, so it stays; hovering the rest of the bar then does not open the window.
@property (nonatomic) BOOL musicPinned;
- (void)checkMouseAt:(NSPoint)point now:(NSTimeInterval)now;
// A double-click opens the Statistics tab in Settings. Option-double-click resets the clock position.
@property (nonatomic, copy, nullable) void (^onOpenStats)(void);
@property (nonatomic) BOOL focusWindowOpen;
@property (nonatomic, copy, nullable) void (^onFrameChange)(NSRect);
@property (nonatomic, readonly) NSRect visiblePillFrame;
// The visible pill or its default position on the pointer's screen.
@property (nonatomic, readonly) NSRect windowAnchor;
- (void)showTitle:(nullable NSString *)title task:(NSString *)task showTask:(BOOL)showTask showClock:(BOOL)showClock;
- (void)showEvent:(NSDictionary *)event;
@end

NS_ASSUME_NONNULL_END

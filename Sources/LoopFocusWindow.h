#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, LoopFocusTab) {
    LoopFocusTabTimer,
    LoopFocusTabGeneral,
    LoopFocusTabStatistics,
    LoopFocusTabBlockApps,
    LoopFocusTabBackground,
};

// The Pomodoro window: countdown, durations, blocked apps and statistics. Loop itself keeps the timer.
@interface LoopFocusWindow : NSWindowController
@property (nonatomic) NSRect pillFrame;
@property (nonatomic, readonly) BOOL musicButtonHidden;
@property (nonatomic, copy, nullable) void (^toggleMusic)(void);
- (instancetype)initWithAnchor:(NSRect)anchor send:(void (^)(NSDictionary *))send close:(void (^)(void))close;
- (void)refresh:(NSDictionary *)state;
- (void)refreshBackgroundSettings:(NSDictionary *)state;
- (void)showCaptureShortcut:(NSString *)shortcut;
- (void)hide;
- (BOOL)containsPointer:(NSPoint)point;
// The music button on screen. The track list opens beside it.
- (NSRect)musicButtonRect;
- (BOOL)preventsPointerCloseAtPoint:(NSPoint)point;
- (BOOL)typingOutsideTask;
- (void)finishTaskEditing;
// Closes; while the task is being typed it saves it and starts the timer, as Enter does.
- (void)closeFromPointer;
- (void)showTab:(LoopFocusTab)tab atAnchor:(NSRect)anchor;
@end

NS_ASSUME_NONNULL_END

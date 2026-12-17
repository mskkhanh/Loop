#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// Pomodoro. While a focus period runs, the apps the user picked are quit and cannot be opened.
// The time spent in focus periods is counted per day for the statistics.
@interface LoopFocus : NSObject
// onChange: the phase, settings, app list or statistics changed. onTick: once a second while a period runs.
@property (nonatomic, copy, nullable) void (^onChange)(void);
@property (nonatomic, copy, nullable) void (^onTick)(void);
@property (nonatomic, copy, nullable) void (^onEventDue)(NSDictionary *);
// The countdown as mm:ss, nil when no period runs. Nothing else.
@property (nonatomic, readonly, nullable) NSString *statusTitle;
@property (nonatomic, readonly) NSString *phase;   // idle, work or break
@property (nonatomic, readonly) BOOL paused;
// The Focus task typed in the Pomodoro window, empty when there is none.
@property (nonatomic, readonly) NSString *task;
@property (nonatomic, readonly) BOOL pillTask;
@property (nonatomic, readonly) BOOL pillClock;
- (void)resume;
- (NSDictionary *)state;
// Start, pause or continue. This is what the ⌥⌘2 shortcut does.
- (void)toggle;
- (void)handleCommand:(NSDictionary *)request;
@end

NS_ASSUME_NONNULL_END

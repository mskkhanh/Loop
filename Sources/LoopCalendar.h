#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface LoopCalendar : NSStackView
@property (nonatomic, copy, nullable) void (^heightChanged)(void);
- (instancetype)initWithSend:(void (^)(NSDictionary *))send;
- (void)refresh:(NSArray<NSDictionary *> *)events added:(nullable NSNumber *)added message:(nullable NSString *)message;
- (void)closePopover;
- (BOOL)preventsPointerCloseAtPoint:(NSPoint)point;
@end

NS_ASSUME_NONNULL_END

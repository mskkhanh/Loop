#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface LoopCalendar : NSStackView
- (instancetype)initWithSend:(void (^)(NSDictionary *))send resize:(void (^)(void))resize;
- (void)refresh:(NSArray<NSDictionary *> *)events added:(nullable NSNumber *)added;
@end

NS_ASSUME_NONNULL_END

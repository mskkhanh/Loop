#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface LoopSettings : NSWindowController
- (instancetype)initWithSend:(void (^)(NSDictionary *))send;
- (void)refresh:(NSArray<NSDictionary *> *)widgets message:(nullable NSString *)message;
@end

NS_ASSUME_NONNULL_END

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface LoopSettings : NSWindowController
- (instancetype)initWithSend:(void (^)(NSDictionary *))send;
- (void)refresh:(nullable NSArray<NSDictionary *> *)widgets rules:(nullable NSArray<NSDictionary *> *)rules
       message:(nullable NSString *)message;
@end

NS_ASSUME_NONNULL_END

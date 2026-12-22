#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface LoopSettings : NSStackView
- (instancetype)initWithWidth:(CGFloat)width send:(void (^)(NSDictionary *))send;
- (void)refresh:(NSDictionary *)state;
@end

NS_ASSUME_NONNULL_END

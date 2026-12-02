#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface LoopBackground : NSObject
- (void)applyDefaults;
- (void)readState:(void (^)(NSArray<NSDictionary *> *))reply;
- (void)setBlocked:(BOOL)blocked forWidget:(NSString *)identifier
             reply:(void (^)(NSArray<NSDictionary *> *, BOOL))reply;
@end

NS_ASSUME_NONNULL_END

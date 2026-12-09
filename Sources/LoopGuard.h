#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// Quits background processes that are not needed: Siri, an idle Cua Driver and Lima VMs left over from Claude Code.
@interface LoopGuard : NSObject
- (void)start;
- (void)readState:(void (^)(NSArray<NSDictionary *> *))reply;
- (void)setEnabled:(BOOL)enabled forRule:(NSString *)identifier
             reply:(void (^)(NSArray<NSDictionary *> *, BOOL))reply;
@end

NS_ASSUME_NONNULL_END

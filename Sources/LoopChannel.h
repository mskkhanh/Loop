#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// This channel connects only the two processes of Loop via inherited pipes.
@interface LoopChannel : NSObject
- (instancetype)initWithInput:(NSFileHandle *)input output:(NSFileHandle *)output;
- (void)receive:(void (^)(NSDictionary * _Nullable))handler;
- (void)send:(NSDictionary *)message;
- (void)close;
@end

NS_ASSUME_NONNULL_END

#import <Cocoa/Cocoa.h>

@interface LoopCaptureSource : NSObject
@property (nonatomic, strong, readonly) NSArray<NSDictionary *> *windows;
- (void)captureDisplays:(NSArray<NSScreen *> *)screens
                  reply:(void (^)(NSDictionary<NSNumber *, NSBitmapImageRep *> *images))reply;
- (void)captureWindow:(CGWindowID)identifier reply:(void (^)(NSBitmapImageRep *image))reply;
@end

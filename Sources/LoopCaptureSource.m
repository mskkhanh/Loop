#import "LoopCaptureSource.h"
#import <ScreenCaptureKit/ScreenCaptureKit.h>
#import <dlfcn.h>

@interface LoopCaptureSource ()
@property (nonatomic, strong) SCShareableContent *shareable;
@property (nonatomic, strong, readwrite) NSArray<NSDictionary *> *windows;
@end

static void CaptureFrame(SCContentFilter *filter, NSSize fallbackSize, CGFloat fallbackScale,
                         BOOL window, void (^reply)(NSBitmapImageRep *)) API_AVAILABLE(macos(14.0));
static void CaptureFrame(SCContentFilter *filter, NSSize fallbackSize, CGFloat fallbackScale,
                         BOOL window, void (^reply)(NSBitmapImageRep *)) {
    CGSize size = filter.contentRect.size;
    if (size.width <= 0 || size.height <= 0) size = fallbackSize;
    CGFloat scale = filter.pointPixelScale ?: fallbackScale;
    SCStreamConfiguration *config = [SCStreamConfiguration new];
    config.width = MAX(1, (NSInteger)llround(size.width * scale));
    config.height = MAX(1, (NSInteger)llround(size.height * scale));
    config.showsCursor = NO;
    if (window) {
        config.ignoreShadowsSingleWindow = YES;
        config.ignoreGlobalClipSingleWindow = YES;
    }
    [SCScreenshotManager captureImageWithFilter:filter configuration:config
        completionHandler:^(CGImageRef image, NSError *error) {
            NSBitmapImageRep *bitmap = image ? [[NSBitmapImageRep alloc] initWithCGImage:image] : nil;
            dispatch_async(dispatch_get_main_queue(), ^{ reply(bitmap); });
        }];
}

@implementation LoopCaptureSource

- (void)captureDisplays:(NSArray<NSScreen *> *)screens
                  reply:(void (^)(NSDictionary<NSNumber *, NSBitmapImageRep *> *))reply {
    self.windows = CFBridgingRelease(CGWindowListCopyWindowInfo(
        kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID));
    if (@available(macOS 14.0, *)) {
        [SCShareableContent getShareableContentExcludingDesktopWindows:NO onScreenWindowsOnly:YES
            completionHandler:^(SCShareableContent *content, NSError *error) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    self.shareable = content;
                    NSMutableDictionary *images = [NSMutableDictionary dictionary];
                    dispatch_group_t captures = dispatch_group_create();
                    for (NSScreen *screen in screens) {
                        NSNumber *identifier = screen.deviceDescription[@"NSScreenNumber"];
                        for (SCDisplay *display in content.displays) {
                            if (display.displayID != identifier.unsignedIntValue) continue;
                            SCContentFilter *filter = [[SCContentFilter alloc] initWithDisplay:display excludingWindows:@[]];
                            dispatch_group_enter(captures);
                            CaptureFrame(filter, screen.frame.size, screen.backingScaleFactor, NO,
                                ^(NSBitmapImageRep *image) {
                                    if (image) images[identifier] = image;
                                    dispatch_group_leave(captures);
                                });
                            break;
                        }
                    }
                    dispatch_group_notify(captures, dispatch_get_main_queue(), ^{ reply(images); });
                });
            }];
        return;
    }

    // The 13.x API is absent from newer SDKs. Resolve it only on its supported OS.
    CGImageRef (*capture)(CGDirectDisplayID) = dlsym(RTLD_DEFAULT, "CGDisplayCreateImage");
    NSMutableDictionary *images = [NSMutableDictionary dictionary];
    for (NSScreen *screen in screens) {
        NSNumber *identifier = screen.deviceDescription[@"NSScreenNumber"];
        CGImageRef image = capture ? capture(identifier.unsignedIntValue) : NULL;
        if (!image) continue;
        images[identifier] = [[NSBitmapImageRep alloc] initWithCGImage:image];
        CGImageRelease(image);
    }
    reply(images);
}

- (void)captureWindow:(CGWindowID)identifier reply:(void (^)(NSBitmapImageRep *))reply {
    if (@available(macOS 14.0, *)) {
        for (SCWindow *window in self.shareable.windows) {
            if (window.windowID != identifier) continue;
            SCContentFilter *filter = [[SCContentFilter alloc] initWithDesktopIndependentWindow:window];
            CaptureFrame(filter, window.frame.size, 1, YES, reply);
            return;
        }
        reply(nil);
        return;
    }
    CGImageRef (*capture)(CGRect, CGWindowListOption, CGWindowID, CGWindowImageOption) =
        dlsym(RTLD_DEFAULT, "CGWindowListCreateImage");
    CGImageRef image = capture ? capture(CGRectNull, kCGWindowListOptionIncludingWindow,
        identifier, kCGWindowImageBoundsIgnoreFraming | kCGWindowImageBestResolution) : NULL;
    reply(image ? [[NSBitmapImageRep alloc] initWithCGImage:image] : nil);
    if (image) CGImageRelease(image);
}

@end

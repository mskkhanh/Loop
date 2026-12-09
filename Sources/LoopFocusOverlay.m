#import "LoopFocusOverlay.h"

static const CGFloat PillHeight = 20, PillPadding = 9, GapBelowBar = 0;

@interface LoopPillView : NSView
@property (nonatomic, copy) void (^onRightClick)(void);
@end

@implementation LoopPillView
// The label inside is not clickable: every click lands on the pill.
- (NSView *)hitTest:(NSPoint)point { return NSPointInRect(point, self.frame) ? self : nil; }
- (void)rightMouseDown:(NSEvent *)event { if (self.onRightClick) self.onRightClick(); }
@end

@implementation LoopFocusOverlay {
    NSPanel *_panel;
    NSTextField *_label;
}

- (instancetype)init {
    self = [super init];
    if (!self) return nil;
    _panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 100, PillHeight)
        styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
        backing:NSBackingStoreBuffered defer:NO];
    _panel.opaque = NO;
    _panel.backgroundColor = NSColor.clearColor;
    _panel.hasShadow = NO;
    _panel.level = NSStatusWindowLevel;
    _panel.hidesOnDeactivate = NO;
    _panel.releasedWhenClosed = NO;
    _panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorStationary |
                                NSWindowCollectionBehaviorFullScreenAuxiliary | NSWindowCollectionBehaviorIgnoresCycle;

    LoopPillView *pill = [LoopPillView new];
    __weak LoopFocusOverlay *weakSelf = self;
    pill.onRightClick = ^{ if (weakSelf.onOpen) weakSelf.onOpen(); };
    pill.wantsLayer = YES;
    pill.layer.backgroundColor = [NSColor colorWithWhite:0 alpha:0.85].CGColor;
    pill.layer.cornerRadius = PillHeight / 2;
    _panel.contentView = pill;

    _label = [NSTextField labelWithString:@""];
    _label.font = [NSFont monospacedDigitSystemFontOfSize:11 weight:NSFontWeightRegular];
    _label.alignment = NSTextAlignmentCenter;
    _label.frame = NSMakeRect(0, 0, 100, 14);
    [pill addSubview:_label];
    _panel.accessibilityLabel = @"Đồng hồ Pomodoro";

    // The notch and the menu bar move with the display settings.
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(place)
        name:NSApplicationDidChangeScreenParametersNotification object:nil];
    return self;
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)showTitle:(NSString *)title phase:(NSString *)phase paused:(BOOL)paused task:(NSString *)task {
    if (!title) {
        [_panel orderOut:nil];
        return;
    }
    _label.stringValue = title;
    _panel.contentView.toolTip = task.length ? task : nil;
    _label.textColor = paused ? [NSColor colorWithWhite:1 alpha:0.6]
                              : ([phase isEqual:@"break"] ? NSColor.systemGreenColor : NSColor.whiteColor);
    [_label sizeToFit];
    NSSize size = NSMakeSize(ceil(NSWidth(_label.frame)) + 2 * PillPadding, PillHeight);
    _label.frame = NSMakeRect(PillPadding, round((PillHeight - NSHeight(_label.frame)) / 2),
                              NSWidth(_label.frame), NSHeight(_label.frame));
    [_panel setContentSize:size];
    [self place];
    [_panel orderFrontRegardless];
}

// The screen with the menu bar is the first one. Centred below the notch (safeAreaInsets) or the menu bar.
- (void)place {
    NSScreen *screen = NSScreen.screens.firstObject;
    if (!screen) return;
    NSRect frame = screen.frame;
    CGFloat top = MIN(NSMaxY(screen.visibleFrame), NSMaxY(frame) - screen.safeAreaInsets.top);
    NSSize size = _panel.frame.size;
    [_panel setFrameOrigin:NSMakePoint(round(NSMidX(frame) - size.width / 2), top - GapBelowBar - size.height)];
}

@end

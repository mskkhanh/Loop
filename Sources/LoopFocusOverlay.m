#import "LoopFocusOverlay.h"

static const CGFloat PillHeight = 20, PillPadding = 9, GapBelowBar = 0, PillCornerRadius = 5;

@interface LoopPillView : NSView
@property (nonatomic, copy) void (^onRightClick)(void);
@property (nonatomic, copy) void (^onDoubleClick)(void);
@property (nonatomic, copy) void (^onHover)(BOOL inside);
@end

@implementation LoopPillView
// The label inside is not clickable: every click lands on the pill.
- (NSView *)hitTest:(NSPoint)point { return NSPointInRect(point, self.frame) ? self : nil; }
- (void)mouseDown:(NSEvent *)event { if (event.clickCount == 2 && self.onDoubleClick) self.onDoubleClick(); }
- (void)rightMouseDown:(NSEvent *)event { if (self.onRightClick) self.onRightClick(); }

// Hovering works while Loop is in the background, so the area is active always.
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    for (NSTrackingArea *area in [self.trackingAreas copy]) [self removeTrackingArea:area];
    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect
        owner:self userInfo:nil]];
}

// AppKit does not call updateTrackingAreas for this panel by itself, so the area is made when the pill gets its window.
- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    [self updateTrackingAreas];
}

- (void)mouseEntered:(NSEvent *)event { if (self.onHover) self.onHover(YES); }
- (void)mouseExited:(NSEvent *)event { if (self.onHover) self.onHover(NO); }
@end

@implementation LoopFocusOverlay {
    NSPanel *_panel;
    NSTextField *_label;
    NSPanel *_tipPanel;        // the name of the task, shown at once when the mouse is over the clock
    NSTextField *_tipLabel;
    NSString *_task;
    BOOL _hovering;
    NSTimer *_hoverTimer;      // a safety net: also looks at where the mouse is, 10 times a second, while the clock shows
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
    pill.layer.cornerRadius = PillCornerRadius;   // a rounded rectangle, not a capsule
    pill.onDoubleClick = ^{ if (weakSelf.onOpenStats) weakSelf.onOpenStats(); };
    pill.onHover = ^(BOOL inside) { [weakSelf hover:inside]; };
    _panel.contentView = pill;
    [pill updateTrackingAreas];

    _label = [NSTextField labelWithString:@""];
    _label.font = [NSFont monospacedDigitSystemFontOfSize:11 weight:NSFontWeightRegular];
    _label.alignment = NSTextAlignmentCenter;
    _label.frame = NSMakeRect(0, 0, 100, 14);
    [pill addSubview:_label];
    _panel.accessibilityLabel = @"Đồng hồ Pomodoro";

    _tipPanel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 100, 24)
        styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
        backing:NSBackingStoreBuffered defer:NO];
    _tipPanel.opaque = NO;
    _tipPanel.backgroundColor = NSColor.clearColor;
    _tipPanel.hasShadow = NO;
    _tipPanel.level = NSStatusWindowLevel;
    _tipPanel.ignoresMouseEvents = YES;
    _tipPanel.hidesOnDeactivate = NO;
    _tipPanel.releasedWhenClosed = NO;
    _tipPanel.collectionBehavior = _panel.collectionBehavior;
    NSView *tip = [NSView new];
    tip.wantsLayer = YES;
    tip.layer.backgroundColor = [NSColor colorWithWhite:0 alpha:0.9].CGColor;
    tip.layer.cornerRadius = 7;
    _tipPanel.contentView = tip;
    _tipLabel = [NSTextField labelWithString:@""];
    _tipLabel.font = [NSFont systemFontOfSize:12];
    _tipLabel.textColor = NSColor.whiteColor;
    _tipLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [tip addSubview:_tipLabel];

    // The notch and the menu bar move with the display settings.
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(place)
        name:NSApplicationDidChangeScreenParametersNotification object:nil];
    return self;
}

- (void)dealloc {
    [_hoverTimer invalidate];
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)showTitle:(NSString *)title task:(NSString *)task {
    if (!title) {
        _hovering = NO;
        [_hoverTimer invalidate];
        _hoverTimer = nil;
        [_tipPanel orderOut:nil];
        [_panel orderOut:nil];
        return;
    }
    _label.stringValue = title;
    _task = [task copy];
    _label.textColor = NSColor.whiteColor;   // always white, in every phase and when paused
    [_label sizeToFit];
    NSSize size = NSMakeSize(ceil(NSWidth(_label.frame)) + 2 * PillPadding, PillHeight);
    _label.frame = NSMakeRect(PillPadding, round((PillHeight - NSHeight(_label.frame)) / 2),
                              NSWidth(_label.frame), NSHeight(_label.frame));
    [_panel setContentSize:size];
    [self place];
    [_panel orderFrontRegardless];
    if (!_hoverTimer) {
        __weak LoopFocusOverlay *weakSelf = self;
        _hoverTimer = [NSTimer scheduledTimerWithTimeInterval:0.1 repeats:YES block:^(NSTimer *timer) {
            [weakSelf checkMouse];
        }];
    }
    if (_hovering) [self showTip];   // follows a change of the task or of the clock width
}

// The same as the tracking area, in case macOS does not deliver the enter and exit events to this panel.
- (void)checkMouse {
    BOOL inside = NSPointInRect(NSEvent.mouseLocation, NSInsetRect(_panel.frame, -1, -1));
    if (inside != _hovering) [self hover:inside];
}

- (void)hover:(BOOL)inside {
    _hovering = inside;
    if (inside) [self showTip];
    else [_tipPanel orderOut:nil];
}

// A small dark box with the task, just below the clock. Nothing to show when there is no task.
- (void)showTip {
    if (!_task.length) {
        [_tipPanel orderOut:nil];
        return;
    }
    _tipLabel.stringValue = _task;
    [_tipLabel sizeToFit];
    CGFloat width = MIN(ceil(NSWidth(_tipLabel.frame)), 300), height = ceil(NSHeight(_tipLabel.frame));
    NSSize size = NSMakeSize(width + 20, height + 10);
    _tipLabel.frame = NSMakeRect(10, 5, width, height);
    [_tipPanel setContentSize:size];
    NSRect clock = _panel.frame;
    [_tipPanel setFrameOrigin:NSMakePoint(round(NSMidX(clock) - size.width / 2), NSMinY(clock) - 4 - size.height)];
    [_tipPanel orderFrontRegardless];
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

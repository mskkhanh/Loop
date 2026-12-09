#import "LoopFocusOverlay.h"

static const CGFloat PillHeight = 20, PillPadding = 9, GapBelowBar = 0;

@interface LoopPillView : NSView
@property (nonatomic, copy) NSMenu *(^menuProvider)(void);
@end

@implementation LoopPillView
- (NSMenu *)menuForEvent:(NSEvent *)event { return self.menuProvider ? self.menuProvider() : nil; }
@end

@implementation LoopFocusOverlay {
    NSPanel *_panel;
    NSTextField *_label;
    BOOL _paused;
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
    pill.menuProvider = ^{ return [weakSelf contextMenu]; };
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

- (NSMenu *)contextMenu {
    NSMenu *menu = [NSMenu new];
    NSMenuItem *open = [menu addItemWithTitle:@"Mở cửa sổ Pomodoro…" action:@selector(open) keyEquivalent:@""];
    NSMenuItem *toggle = [menu addItemWithTitle:_paused ? @"Tiếp tục" : @"Tạm dừng" action:@selector(toggle) keyEquivalent:@"2"];
    toggle.keyEquivalentModifierMask = NSEventModifierFlagOption | NSEventModifierFlagCommand;
    NSMenuItem *stop = [menu addItemWithTitle:@"Dừng" action:@selector(stop) keyEquivalent:@""];
    open.target = toggle.target = stop.target = self;
    return menu;
}

- (void)open { if (self.onOpen) self.onOpen(); }
- (void)toggle { if (self.onToggle) self.onToggle(); }
- (void)stop { if (self.onStop) self.onStop(); }

- (void)showTitle:(NSString *)title phase:(NSString *)phase paused:(BOOL)paused {
    if (!title) {
        [_panel orderOut:nil];
        return;
    }
    _paused = paused;
    _label.stringValue = title;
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

#import "LoopFocusOverlay.h"

static NSString *const ClockPositionKey = @"Focus.clockPosition";
static const CGFloat PillHeight = 20, PillPadding = 9, PillCornerRadius = 5;

static NSRect FrameOnScreen(NSRect frame, NSRect bounds) {
    frame.size.width = MIN(NSWidth(frame), NSWidth(bounds));
    frame.size.height = MIN(NSHeight(frame), NSHeight(bounds));
    frame.origin.x = MIN(MAX(NSMinX(frame), NSMinX(bounds)), NSMaxX(bounds) - NSWidth(frame));
    frame.origin.y = MIN(MAX(NSMinY(frame), NSMinY(bounds)), NSMaxY(bounds) - NSHeight(frame));
    return frame;
}

static NSRect DragFrame(NSRect frame, NSPoint point, NSArray<NSScreen *> *screens) {
    NSRect closest = frame;
    CGFloat distance = CGFLOAT_MAX;
    for (NSScreen *screen in screens) {
        NSRect candidate = FrameOnScreen(frame, screen.frame);
        if (NSPointInRect(point, screen.frame)) return candidate;
        // A gap between displays still needs a position on a single display.
        CGFloat offset = hypot(NSMinX(candidate) - NSMinX(frame), NSMinY(candidate) - NSMinY(frame));
        if (offset < distance) {
            closest = candidate;
            distance = offset;
        }
    }
    return closest;
}

static BOOL ContainsClockPosition(NSRect bounds, NSPoint position, NSSize size) {
    // A saved centre can be as close to an edge as half the pill's size.
    NSRect inset = NSInsetRect(bounds, MIN(20, size.width / 2), MIN(20, size.height / 2));
    CGFloat centerY = position.y - size.height / 2;
    return position.x >= NSMinX(inset) && position.x <= NSMaxX(inset) &&
           centerY >= NSMinY(inset) && centerY <= NSMaxY(inset);
}

@interface LoopClockPanel : NSPanel
@end

@implementation LoopClockPanel
// Both panels use the full screen frame, including the menu bar.
- (NSRect)constrainFrameRect:(NSRect)frame toScreen:(NSScreen *)screen { return frame; }
@end

@interface LoopPillView : NSView
@property (nonatomic, copy) void (^onRightClick)(void);
@property (nonatomic, copy) void (^onDoubleClick)(NSEventModifierFlags modifiers);
@property (nonatomic, copy) void (^onHover)(void);
@property (nonatomic, copy) void (^onDragStart)(void);
@property (nonatomic, copy) void (^onMoved)(void);
@property (nonatomic, readonly, getter=isDragging) BOOL dragging;
- (void)cancelPress;
@end

@implementation LoopPillView {
    BOOL _pressed;
    NSPoint _mouseDownLocation, _mouseDownOrigin;
    NSInteger _clickCount;
    NSEventModifierFlags _clickModifiers;
}

// The label inside is not clickable: every click lands on the pill.
- (NSView *)hitTest:(NSPoint)point { return NSPointInRect(point, self.frame) ? self : nil; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (void)rightMouseDown:(NSEvent *)event { if (self.onRightClick) self.onRightClick(); }

- (void)mouseDown:(NSEvent *)event {
    _pressed = YES;
    _dragging = NO;
    _mouseDownLocation = NSEvent.mouseLocation;
    _mouseDownOrigin = self.window.frame.origin;
    _clickCount = event.clickCount;
    _clickModifiers = event.modifierFlags;
}

- (void)dragTo:(NSPoint)mouse {
    if (!_pressed) return;
    CGFloat dx = mouse.x - _mouseDownLocation.x, dy = mouse.y - _mouseDownLocation.y;
    if (!_dragging) {
        if (hypot(dx, dy) < 4) return;
        _dragging = YES;
        if (self.onDragStart) self.onDragStart();
    }
    NSRect frame = self.window.frame;
    frame.origin = NSMakePoint(_mouseDownOrigin.x + dx, _mouseDownOrigin.y + dy);
    [self.window setFrame:DragFrame(frame, mouse, NSScreen.screens) display:YES];
}

- (void)mouseDragged:(NSEvent *)event { [self dragTo:NSEvent.mouseLocation]; }

- (void)mouseUp:(NSEvent *)event {
    if (!_pressed) return;
    [self dragTo:NSEvent.mouseLocation];
    BOOL moved = _dragging;
    [self cancelPress];
    if (moved) {
        if (self.onMoved) self.onMoved();
    } else if (_clickCount == 2 && self.onDoubleClick) {
        self.onDoubleClick(_clickModifiers);
    }
}

- (void)cancelPress {
    _pressed = NO;
    _dragging = NO;
}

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

- (void)mouseEntered:(NSEvent *)event { if (self.onHover) self.onHover(); }
- (void)mouseExited:(NSEvent *)event { if (self.onHover) self.onHover(); }
@end

@implementation LoopFocusOverlay {
    NSPanel *_panel;
    LoopPillView *_pill;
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
    _panel = [[LoopClockPanel alloc] initWithContentRect:NSMakeRect(0, 0, 100, PillHeight)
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

    _pill = [LoopPillView new];
    __weak LoopFocusOverlay *weakSelf = self;
    _pill.onRightClick = ^{ if (weakSelf.onOpen) weakSelf.onOpen(); };
    _pill.wantsLayer = YES;
    _pill.layer.backgroundColor = [NSColor colorWithWhite:0 alpha:0.85].CGColor;
    _pill.layer.cornerRadius = PillCornerRadius;   // a rounded rectangle, not a capsule
    _pill.onDoubleClick = ^(NSEventModifierFlags modifiers) {
        if (modifiers & NSEventModifierFlagOption) [weakSelf resetPosition];
        else if (weakSelf.onOpenStats) weakSelf.onOpenStats();
    };
    _pill.onHover = ^{ [weakSelf checkMouse]; };
    _pill.onDragStart = ^{ [weakSelf hover:NO]; };
    _pill.onMoved = ^{ [weakSelf savePosition]; };
    _panel.contentView = _pill;
    [_pill updateTrackingAreas];

    _label = [NSTextField labelWithString:@""];
    _label.font = [NSFont monospacedDigitSystemFontOfSize:11 weight:NSFontWeightRegular];
    _label.alignment = NSTextAlignmentCenter;
    _label.autoresizingMask = NSViewWidthSizable;
    _label.frame = NSMakeRect(0, 0, 100, 14);
    [_pill addSubview:_label];
    _panel.accessibilityLabel = @"Đồng hồ Pomodoro";

    _tipPanel = [[LoopClockPanel alloc] initWithContentRect:NSMakeRect(0, 0, 100, 24)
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

    // A saved position may be off-screen after a display is removed.
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(screenParametersChanged:)
        name:NSApplicationDidChangeScreenParametersNotification object:nil];
    return self;
}

- (void)dealloc {
    [_hoverTimer invalidate];
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)showTitle:(NSString *)title task:(NSString *)task {
    if (!title) {
        [_pill cancelPress];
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
    [self place];
    [_panel orderFrontRegardless];
    if (!_hoverTimer) {
        __weak LoopFocusOverlay *weakSelf = self;
        _hoverTimer = [NSTimer scheduledTimerWithTimeInterval:0.1 repeats:YES block:^(NSTimer *timer) {
            [weakSelf checkMouse];
        }];
    }
    [self checkMouse];
}

- (BOOL)mouseIsOverPill {
    return _panel.isVisible && !_pill.isDragging && NSPointInRect(NSEvent.mouseLocation, NSInsetRect(_panel.frame, -1, -1));
}

// The same as the tracking area, in case macOS does not deliver the enter and exit events to this panel.
- (void)checkMouse {
    BOOL inside = [self mouseIsOverPill];
    if (inside != _hovering) [self hover:inside];
}

- (void)hover:(BOOL)inside {
    _hovering = inside;
    if (inside) [self showTip];
    else [_tipPanel orderOut:nil];
}

// If there is a task, show it in a small dark box below the clock, or above it if there is no room.
- (void)showTip {
    NSScreen *screen = _panel.screen;
    if (!_task.length || !screen) {
        [_tipPanel orderOut:nil];
        return;
    }
    _tipLabel.stringValue = _task;
    [_tipLabel sizeToFit];
    NSRect bounds = screen.frame;
    CGFloat width = MIN(ceil(NSWidth(_tipLabel.frame)), MIN(300, NSWidth(bounds) - 20));
    CGFloat height = ceil(NSHeight(_tipLabel.frame));
    NSSize size = NSMakeSize(width + 20, height + 10);
    _tipLabel.frame = NSMakeRect(10, 5, width, height);
    NSRect clock = _panel.frame;
    CGFloat gap = 4;
    CGFloat y = NSMinY(clock) - gap - size.height;
    if (NSMinY(clock) - NSMinY(bounds) < MAX(40, size.height + gap)) y = NSMaxY(clock) + gap;
    NSRect frame = NSMakeRect(round(NSMidX(clock) - size.width / 2), y, size.width, size.height);
    [_tipPanel setFrame:FrameOnScreen(frame, bounds) display:YES];
    [_tipPanel orderFrontRegardless];
}

- (void)screenParametersChanged:(NSNotification *)notification { [self place]; }

- (void)savePosition {
    NSRect frame = _panel.frame;
    [NSUserDefaults.standardUserDefaults setObject:@{@"x": @(NSMidX(frame)), @"y": @(NSMaxY(frame))}
                                         forKey:ClockPositionKey];
    [self place];
}

- (void)resetPosition {
    [NSUserDefaults.standardUserDefaults removeObjectForKey:ClockPositionKey];
    [self place];
}

// Use the saved position if it is still on a screen. Otherwise, centre the clock below the first screen's notch or menu bar.
- (void)place {
    NSArray<NSScreen *> *screens = NSScreen.screens;
    NSScreen *screen = screens.firstObject;
    if (!screen) return;
    NSRect frame = _panel.frame;
    NSSize labelSize = _label.cell.cellSize;
    if (_pill.isDragging) {
        // Countdown ticks must keep the frame the user is dragging.
        frame = DragFrame(frame, NSMakePoint(NSMidX(frame), NSMidY(frame)), screens);
    } else {
        NSSize size = NSMakeSize(ceil(labelSize.width) + 2 * PillPadding, PillHeight);
        // Under the notch, or under the menu bar (thickness + 2 is its real height, and does not change when it auto-hides).
        CGFloat top = NSMaxY(screen.frame) - MAX(screen.safeAreaInsets.top, NSStatusBar.systemStatusBar.thickness + 2);
        NSPoint position = NSMakePoint(NSMidX(screen.frame), top);
        NSDictionary *stored = [NSUserDefaults.standardUserDefaults dictionaryForKey:ClockPositionKey];
        NSNumber *x = stored[@"x"], *y = stored[@"y"];
        if ([x isKindOfClass:NSNumber.class] && [y isKindOfClass:NSNumber.class]) {
            NSPoint saved = NSMakePoint(x.doubleValue, y.doubleValue);
            for (NSScreen *candidate in screens) {
                if (!ContainsClockPosition(candidate.frame, saved, size)) continue;
                screen = candidate;
                position = saved;
                break;
            }
        }
        frame = NSMakeRect(position.x - size.width / 2, position.y - size.height, size.width, size.height);
        frame = FrameOnScreen(frame, screen.frame);
    }
    if (!NSEqualRects(frame, _panel.frame)) [_panel setFrame:frame display:YES];
    CGFloat height = ceil(labelSize.height);
    _label.frame = NSMakeRect(PillPadding, round((NSHeight(frame) - height) / 2),
                              MAX(0, NSWidth(frame) - 2 * PillPadding), height);
    [self hover:[self mouseIsOverPill]];
}

@end

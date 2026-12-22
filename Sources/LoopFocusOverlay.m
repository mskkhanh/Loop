#import "LoopFocusOverlay.h"
#import "LoopFocusFormat.h"

static NSString *const ClockPositionKey = @"Focus.clockPosition";
static const CGFloat PillHeight = 20, PillPadding = 9, PillCornerRadius = 5;
static const CGFloat NoteSize = 11;
static NSString *const ClockSeparator = @".";   // between the time of day and the task
static const NSTimeInterval HoverClickGrace = 0.6, MusicHoverDelay = 0.08, RestSwitchDelay = 0.25;

static NSRect FrameOnScreen(NSRect frame, NSRect bounds) {
    frame.size.width = MIN(NSWidth(frame), NSWidth(bounds));
    frame.size.height = MIN(NSHeight(frame), NSHeight(bounds));
    frame.origin.x = MIN(MAX(NSMinX(frame), NSMinX(bounds)), NSMaxX(bounds) - NSWidth(frame));
    frame.origin.y = MIN(MAX(NSMinY(frame), NSMinY(bounds)), NSMaxY(bounds) - NSHeight(frame));
    return frame;
}

static NSRect DefaultPillFrame(NSSize size, NSScreen *screen) {
    if (!screen) return NSZeroRect;
    NSRect bounds = screen.frame;
    CGFloat top = NSMaxY(bounds) - MAX(screen.safeAreaInsets.top, NSStatusBar.systemStatusBar.thickness + 2);
    return FrameOnScreen(NSMakeRect(NSMidX(bounds) - size.width / 2, top - size.height,
                                    size.width, size.height), bounds);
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

@interface LoopClockPanel : NSPanel
@end

@implementation LoopClockPanel
// Both panels use the full screen frame, including the menu bar.
- (NSRect)constrainFrameRect:(NSRect)frame toScreen:(NSScreen *)screen { return frame; }
@end

@interface LoopPillView : NSView
@property (nonatomic, copy) void (^onRightClick)(void);
@property (nonatomic, copy) void (^onClick)(void);
@property (nonatomic, copy) void (^onNoteClick)(void);
@property (nonatomic, copy) void (^onDoubleClick)(NSEventModifierFlags modifiers);
@property (nonatomic, copy) void (^onHover)(void);
@property (nonatomic, copy) void (^onDragStart)(void);
@property (nonatomic, copy) void (^onMoved)(void);
@property (nonatomic, readonly, getter=isDragging) BOOL dragging;
- (void)cancelPress;
@end

@implementation LoopPillView {
    BOOL _pressed, _pressedOnNote;
    NSPoint _mouseDownLocation, _mouseDownOrigin;
    NSInteger _clickCount;
    NSEventModifierFlags _clickModifiers;
}

// Keep the whole pill draggable, including the note.
- (NSView *)hitTest:(NSPoint)point { return NSPointInRect(point, self.frame) ? self : nil; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (BOOL)pressIsOnNote:(NSEvent *)event {
    return [self convertPoint:event.locationInWindow fromView:nil].x < LoopPillNoteWidth;
}

- (void)rightMouseDown:(NSEvent *)event {
    void (^click)(void) = [self pressIsOnNote:event] ? self.onNoteClick : self.onRightClick;
    if (click) click();
}

- (void)mouseDown:(NSEvent *)event {
    _pressed = YES;
    _pressedOnNote = [self pressIsOnNote:event];
    _dragging = NO;
    _mouseDownLocation = NSEvent.mouseLocation;
    _mouseDownOrigin = self.window.frame.origin;
    _clickCount = event.clickCount;
    _clickModifiers = event.modifierFlags;
    if (self.onHover) self.onHover();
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
    } else if (_pressedOnNote) {
        if (self.onNoteClick) self.onNoteClick();
    } else if (_clickCount == 2 && self.onDoubleClick) {
        self.onDoubleClick(_clickModifiers);
    } else if (_clickCount == 1 && !(_clickModifiers & NSEventModifierFlagOption) && self.onClick) {
        self.onClick();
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

@interface LoopTipView : NSView
@property (nonatomic, copy) void (^dismiss)(void);
@end

@implementation LoopTipView
- (NSView *)hitTest:(NSPoint)point { return NSPointInRect(point, self.frame) ? self : nil; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (void)mouseDown:(NSEvent *)event { if (self.dismiss) self.dismiss(); }
- (void)rightMouseDown:(NSEvent *)event { [self mouseDown:event]; }
- (void)otherMouseDown:(NSEvent *)event { [self mouseDown:event]; }
@end

@implementation LoopFocusOverlay {
    NSPanel *_panel;
    LoopPillView *_pill;
    NSImageView *_note;
    NSTextField *_label;
    NSPanel *_tipPanel;
    NSTextField *_tipLabel;
    NSTextField *_notesLabel;
    NSString *_title, *_task;
    BOOL _showTask, _showClock;
    BOOL _hovering, _inNote, _inRest, _noteVisitHandled, _restVisitHandled;
    NSTimeInterval _hoverOpenedAt, _noteEnteredAt, _restEnteredAt;
    NSTimer *_hoverTimer;
    NSTimer *_blinkTimer;
    NSMutableArray<NSDictionary *> *_events;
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
    _pill.onClick = ^{ [weakSelf click]; };
    _pill.onRightClick = _pill.onClick;
    _pill.onNoteClick = ^{ [weakSelf clickNote]; };
    _pill.wantsLayer = YES;
    _pill.layer.backgroundColor = [NSColor colorWithWhite:0 alpha:0.85].CGColor;
    _pill.layer.cornerRadius = PillCornerRadius;   // a rounded rectangle, not a capsule
    _pill.onDoubleClick = ^(NSEventModifierFlags modifiers) {
        if (modifiers & NSEventModifierFlagOption) [weakSelf resetPosition];
        else if (weakSelf.onOpenStats) weakSelf.onOpenStats();
    };
    _pill.onHover = ^{ [weakSelf checkMouse]; };
    _pill.onDragStart = ^{ [weakSelf beginDrag]; };
    _pill.onMoved = ^{ [weakSelf savePosition]; };
    _panel.contentView = _pill;
    [_pill updateTrackingAreas];

    _note = [[NSImageView alloc] initWithFrame:NSMakeRect(9, (PillHeight - NoteSize) / 2, NoteSize, NoteSize)];
    _note.image = [NSImage imageWithSystemSymbolName:@"music.note" accessibilityDescription:@"Nhạc"];
    _note.symbolConfiguration = [NSImageSymbolConfiguration configurationWithPointSize:NoteSize weight:NSFontWeightMedium];
    [self updateNoteTint];
    [_pill addSubview:_note];

    _label = [NSTextField labelWithString:@""];
    _label.font = [NSFont monospacedDigitSystemFontOfSize:11 weight:NSFontWeightRegular];
    _label.textColor = NSColor.whiteColor;
    _label.lineBreakMode = NSLineBreakByTruncatingTail;
    _label.alignment = NSTextAlignmentCenter;
    _label.autoresizingMask = NSViewWidthSizable;
    _label.frame = NSMakeRect(LoopPillNoteWidth, 0, 100 - LoopPillNoteWidth - PillPadding, 14);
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
    LoopTipView *tip = [LoopTipView new];
    tip.dismiss = ^{ [weakSelf dismissEvent]; };
    tip.wantsLayer = YES;
    tip.layer.backgroundColor = [NSColor colorWithWhite:0 alpha:0.9].CGColor;
    tip.layer.cornerRadius = 7;
    _tipPanel.contentView = tip;
    _tipLabel = [NSTextField labelWithString:@""];
    _tipLabel.font = [NSFont systemFontOfSize:12];
    _tipLabel.textColor = NSColor.whiteColor;
    _tipLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [tip addSubview:_tipLabel];
    _notesLabel = [NSTextField wrappingLabelWithString:@""];
    _notesLabel.font = [NSFont systemFontOfSize:10];
    _notesLabel.textColor = [NSColor colorWithWhite:0.8 alpha:1];
    _notesLabel.hidden = YES;
    [tip addSubview:_notesLabel];
    _events = [NSMutableArray array];

    // A saved position may be off-screen after a display is removed.
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(screenParametersChanged:)
        name:NSApplicationDidChangeScreenParametersNotification object:nil];
    return self;
}

- (void)dealloc {
    [_hoverTimer invalidate];
    [_blinkTimer invalidate];
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (void)click {
    if (self.focusWindowOpen && _hoverOpenedAt &&
        NSProcessInfo.processInfo.systemUptime - _hoverOpenedAt < HoverClickGrace) return;
    if (self.onOpen) self.onOpen();
}

- (void)clickNote {
    _noteVisitHandled = YES;
    if (self.onNoteClick) self.onNoteClick();
}

- (void)updateNoteTint {
    _note.contentTintColor = [NSColor colorWithWhite:1 alpha:(_inNote || self.musicOpen) ? 0.95 : 0.55];
}

- (void)setMusicOpen:(BOOL)open {
    // Closing between hover ticks still handles the note under the pointer.
    if (_musicOpen && !open && _panel.isVisible &&
        NSPointInRect(NSEvent.mouseLocation, LoopPillNoteRect(_panel.frame))) _noteVisitHandled = YES;
    _musicOpen = open;
    [self updateNoteTint];
}

- (void)beginDrag {
    _hovering = YES;
    [self updateTaskTip];
}

- (void)setFocusWindowOpen:(BOOL)open {
    if (_focusWindowOpen == open) return;
    _focusWindowOpen = open;
    if (!open) _hoverOpenedAt = 0;
    [self updateTaskTip];
}

- (void)showTitle:(NSString *)title task:(NSString *)task showTask:(BOOL)showTask showClock:(BOOL)showClock {
    _title = [title copy];
    _task = [task copy];
    _showTask = showTask;
    _showClock = showClock;
    if (!title) {
        [_pill cancelPress];
        [_hoverTimer invalidate];
        _hoverTimer = nil;
        [_panel orderOut:nil];
        [self checkMouse];
        return;
    }
    [self updateLabel];
    if (!_panel.isVisible) {
        [self place];
        [_panel orderFrontRegardless];
        if (_events.count) [self placeTip];
    }
    if (!_hoverTimer) {
        __weak LoopFocusOverlay *weakSelf = self;
        _hoverTimer = [NSTimer timerWithTimeInterval:0.05 repeats:YES block:^(NSTimer *timer) {
            [weakSelf updateLabel];
            [weakSelf checkMouse];
        }];
        [NSRunLoop.mainRunLoop addTimer:_hoverTimer forMode:NSRunLoopCommonModes];
    }
    [self checkMouse];
    [self updateTaskTip];
}

- (void)updateLabel {
    if (!_title) return;
    NSMutableParagraphStyle *style = [NSMutableParagraphStyle new];
    style.alignment = NSTextAlignmentCenter;
    style.lineBreakMode = NSLineBreakByTruncatingTail;
    NSDictionary *gray = @{NSFontAttributeName: _label.font, NSParagraphStyleAttributeName: style,
                           NSForegroundColorAttributeName: [NSColor colorWithWhite:1 alpha:0.55]};
    NSMutableDictionary *accent = [gray mutableCopy];
    accent[NSForegroundColorAttributeName] = LoopAccentColor();

    NSMutableArray<NSString *> *lead = [NSMutableArray array];
    if (_showClock) {
        NSDateComponents *time = [NSCalendar.currentCalendar components:NSCalendarUnitHour | NSCalendarUnitMinute
                                                                       fromDate:NSDate.date];
        [lead addObject:[NSString stringWithFormat:@"%02ld:%02ld", (long)time.hour, (long)time.minute]];
    }
    if (_showTask && _task.length) {
        [lead addObject:_task.length > 24 ? [LoopTruncate(_task, 23) stringByAppendingString:@"…"] : _task];
    }
    NSString *before = [lead componentsJoinedByString:[ClockSeparator stringByAppendingString:@" "]];
    NSMutableAttributedString *text = [[NSMutableAttributedString alloc]
        initWithString:before.length ? [before stringByAppendingString:@"  "] : @"" attributes:gray];
    [text appendAttributedString:[[NSAttributedString alloc] initWithString:_title attributes:accent]];
    if ([text.string isEqual:_label.stringValue]) return;
    _label.attributedStringValue = text;
    [self place];
}

// The same as the tracking area, in case macOS does not deliver the enter and exit events to this panel.
- (void)checkMouse {
    [self checkMouseAt:NSEvent.mouseLocation now:NSProcessInfo.processInfo.systemUptime];
}

// The pointer and the clock are parameters so that a path across the bar can be replayed.
- (void)checkMouseAt:(NSPoint)point now:(NSTimeInterval)now {
    NSRect frame = _panel.isVisible ? _panel.frame : NSZeroRect;
    if (!NSEqualRects(frame, _visiblePillFrame)) {
        _visiblePillFrame = frame;
        if (self.onFrameChange) self.onFrameChange(frame);
    }
    BOOL inside = NSPointInRect(point, frame);
    BOOL inNote = inside && NSPointInRect(point, LoopPillNoteRect(frame));
    BOOL inRest = inside && !inNote;
    BOOL enteredRest = inRest && !_inRest;
    BOOL hoverChanged = inside != _hovering;
    _inRest = inRest;
    _hovering = inside;
    if (inNote != _inNote) {
        _inNote = inNote;
        _noteEnteredAt = now;
        [self updateNoteTint];
    }
    if (!inNote) _noteVisitHandled = NO;
    else if (self.musicOpen) _noteVisitHandled = YES;
    if (enteredRest) _restEnteredAt = now;
    if (!inRest) _restVisitHandled = NO;
    // A visit that starts while the window is open, a button is down, or a pinned list is up is not an attempt.
    else if (enteredRest && (self.focusWindowOpen || NSEvent.pressedMouseButtons)) _restVisitHandled = YES;
    if (_pill.isDragging) _noteEnteredAt = now;
    if (!_pill.isDragging && !NSEvent.pressedMouseButtons) {
        // A click or hover handles the note until the pointer leaves it.
        if (inNote && !_noteVisitHandled && now - _noteEnteredAt >= MusicHoverDelay) {
            _noteVisitHandled = YES;
            if (self.onNoteHover) self.onNoteHover();
        }
        if (inRest && !_restVisitHandled) {
            if (self.musicOpen && self.musicPinned) {
                _restVisitHandled = YES;
            } else if (now - _restEnteredAt >= (self.musicOpen ? RestSwitchDelay : 0)) {
                // Crossing the bar on the way from the note to its list does not switch to the window.
                _restVisitHandled = YES;
                if (!self.focusWindowOpen && self.onHoverOpen && self.onHoverOpen()) _hoverOpenedAt = now;
            }
        }
    }
    if (hoverChanged) [self updateTaskTip];
}

- (void)updateTaskTip {
    if (_events.count) return;
    if (_hovering && !_pill.isDragging && !self.focusWindowOpen && _task.length && !_showTask) {
        if (!_tipPanel.isVisible || ![_tipLabel.stringValue isEqual:_task]) {
            _tipLabel.stringValue = _task;
            [self placeTip];
        }
    } else [_tipPanel orderOut:nil];
}

- (void)showEvent:(NSDictionary *)event {
    // Once an event is due, a notice about it being ahead that nobody clicked is out of date.
    if (!event[@"early"]) {
        for (NSUInteger i = _events.count; i-- > 0;) {
            if (!_events[i][@"early"] || ![_events[i][@"id"] isEqual:event[@"id"]]) continue;
            [_events removeObjectAtIndex:i];
            if (i) continue;
            [_blinkTimer invalidate];
            _blinkTimer = nil;
            if (_events.count) [self presentEvent];
        }
    }
    [_events addObject:event];
    if (_events.count == 1) [self presentEvent];
}

- (void)presentEvent {
    NSDictionary *event = _events.firstObject;
    NSString *text = [NSString stringWithFormat:@"%@ · %@", event[@"time"], event[@"title"]];
    if (event[@"early"]) {
        text = [NSString stringWithFormat:@"Còn %@ phút · %@ %@", event[@"early"], event[@"time"], event[@"title"]];
    }
    _tipLabel.stringValue = text;
    _tipLabel.maximumNumberOfLines = 0;
    _tipLabel.lineBreakMode = NSLineBreakByWordWrapping;
    _notesLabel.stringValue = event[@"notes"];
    _notesLabel.hidden = !_notesLabel.stringValue.length;
    _tipPanel.ignoresMouseEvents = NO;
    _tipPanel.alphaValue = 1;
    [self placeTip];
    [[NSSound soundNamed:@"Glass"] play];
    __weak LoopFocusOverlay *weakSelf = self;
    _blinkTimer = [NSTimer timerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *timer) {
        [weakSelf blinkTip];
    }];
    [NSRunLoop.mainRunLoop addTimer:_blinkTimer forMode:NSRunLoopCommonModes];
}

- (void)blinkTip {
    _tipPanel.alphaValue = _tipPanel.alphaValue == 1 ? 0.35 : 1;
}

- (void)dismissEvent {
    if (!_events.count) return;
    [_blinkTimer invalidate];
    _blinkTimer = nil;
    [_events removeObjectAtIndex:0];
    if (_events.count) {
        [self presentEvent];
        return;
    }
    [_tipPanel orderOut:nil];
    _tipPanel.ignoresMouseEvents = YES;
    _tipPanel.alphaValue = 1;
    _tipLabel.maximumNumberOfLines = 1;
    _tipLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    _notesLabel.hidden = YES;
    [self checkMouse];
    [self updateTaskTip];
}

// Show the tip below the pill, or above it when there is no room.
- (void)placeTip {
    NSRect clock = self.pillFrame;
    NSScreen *screen = NSScreen.screens.firstObject;
    for (NSScreen *candidate in NSScreen.screens) {
        if (NSPointInRect(NSMakePoint(NSMidX(clock), NSMidY(clock)), candidate.frame)) {
            screen = candidate;
            break;
        }
    }
    if (!screen) return;
    NSRect bounds = screen.frame;
    CGFloat width = [_tipLabel.stringValue sizeWithAttributes:@{NSFontAttributeName: _tipLabel.font}].width + 4;
    CGFloat notesHeight = 0;
    if (!_notesLabel.hidden) {
        width = MAX(width, [_notesLabel.stringValue sizeWithAttributes:@{NSFontAttributeName: _notesLabel.font}].width + 4);
    }
    width = MIN(ceil(width), MIN(300, NSWidth(bounds) - 20));
    if (!_notesLabel.hidden) {
        notesHeight = ceil([_notesLabel.cell cellSizeForBounds:NSMakeRect(0, 0, width, NSHeight(bounds))].height) + 3;
        _notesLabel.frame = NSMakeRect(10, 5, width, notesHeight - 3);
    }
    CGFloat titleHeight = ceil([_tipLabel.cell cellSizeForBounds:NSMakeRect(0, 0, width, NSHeight(bounds))].height);
    NSSize size = NSMakeSize(width + 20, titleHeight + notesHeight + 10);
    _tipLabel.frame = NSMakeRect(10, 5 + notesHeight, width, titleHeight);
    CGFloat gap = 4;
    CGFloat y = NSMinY(clock) - gap - size.height;
    if (NSMinY(clock) - NSMinY(bounds) < MAX(40, size.height + gap)) y = NSMaxY(clock) + gap;
    NSRect frame = NSMakeRect(round(NSMidX(clock) - size.width / 2), y, size.width, size.height);
    [_tipPanel setFrame:FrameOnScreen(frame, bounds) display:YES];
    [_tipPanel orderFrontRegardless];
}

- (void)screenParametersChanged:(NSNotification *)notification {
    if (_panel.isVisible) [self place];
    if (_tipPanel.isVisible) [self placeTip];
}

- (void)savePosition {
    NSRect frame = _panel.frame;
    [NSUserDefaults.standardUserDefaults setObject:@{@"x": @(NSMidX(frame)), @"y": @(NSMaxY(frame))}
                                         forKey:ClockPositionKey];
    [self place];
    if (_events.count) [self placeTip];
}

- (void)resetPosition {
    [NSUserDefaults.standardUserDefaults removeObjectForKey:ClockPositionKey];
    [self place];
}

// Use the saved position if it is still on a screen. Otherwise, centre the clock below the first screen's notch or menu bar.
- (NSRect)frameForPillSize:(NSSize)size {
    NSArray<NSScreen *> *screens = NSScreen.screens;
    NSDictionary *stored = [NSUserDefaults.standardUserDefaults dictionaryForKey:ClockPositionKey];
    NSNumber *x = stored[@"x"], *y = stored[@"y"];
    if ([x isKindOfClass:NSNumber.class] && [y isKindOfClass:NSNumber.class]) {
        NSPoint saved = NSMakePoint(x.doubleValue, y.doubleValue);
        for (NSScreen *candidate in screens) {
            if (!NSPointInRect(NSMakePoint(saved.x, saved.y - PillHeight / 2), candidate.frame)) continue;
            return FrameOnScreen(NSMakeRect(saved.x - size.width / 2, saved.y - size.height,
                                            size.width, size.height), candidate.frame);
        }
    }
    return DefaultPillFrame(size, screens.firstObject);
}

- (NSSize)idlePillSize {
    CGFloat width = [@"00:00" sizeWithAttributes:@{NSFontAttributeName: _label.font}].width;
    return NSMakeSize(ceil(width) + LoopPillNoteWidth + PillPadding, PillHeight);
}

- (NSRect)pillFrame {
    return _panel.isVisible ? _panel.frame : [self frameForPillSize:self.idlePillSize];
}

- (NSRect)windowAnchor {
    if (_panel.isVisible) return _panel.frame;
    NSPoint pointer = NSEvent.mouseLocation;
    NSArray<NSScreen *> *screens = NSScreen.screens;
    for (NSScreen *screen in screens) {
        if (NSPointInRect(pointer, screen.frame)) return DefaultPillFrame(self.idlePillSize, screen);
    }
    return DefaultPillFrame(self.idlePillSize, screens.firstObject);
}

- (void)place {
    // Countdown ticks must keep the frame the user is dragging.
    if (_pill.isDragging) return;
    NSSize labelSize = _label.cell.cellSize;
    NSRect frame = [self frameForPillSize:NSMakeSize(ceil(labelSize.width) + LoopPillNoteWidth + PillPadding, PillHeight)];
    BOOL moved = !NSEqualRects(frame, _panel.frame);
    if (moved) [_panel setFrame:frame display:YES];
    CGFloat height = ceil(labelSize.height);
    _label.frame = NSMakeRect(LoopPillNoteWidth, round((NSHeight(frame) - height) / 2),
                              MAX(0, NSWidth(frame) - LoopPillNoteWidth - PillPadding), height);
    [self checkMouse];
    if (moved && _tipPanel.isVisible) [self placeTip];
}

@end

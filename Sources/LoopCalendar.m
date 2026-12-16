#import "LoopCalendar.h"
#import "LoopFocusFormat.h"
#import "LoopLayout.h"

static const CGFloat HeaderHeight = 24, WeekdayHeight = 16, DayHeight = 27;
static const CGFloat PopoverWidth = 270, PopoverPadding = 12, RowHeight = 26;
static const NSUInteger VisibleEvents = 6;

static NSCalendar *Calendar(void) {
    NSCalendar *calendar = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
    calendar.timeZone = NSTimeZone.localTimeZone;
    return calendar;
}

static NSString *DateKey(NSDateComponents *month, NSInteger day) {
    return [NSString stringWithFormat:@"%04ld-%02ld-%02ld", (long)month.year, (long)month.month, (long)day];
}

static NSDate *CurrentMonth(void) {
    NSDate *firstDay;
    [Calendar() rangeOfUnit:NSCalendarUnitMonth startDate:&firstDay interval:NULL forDate:NSDate.date];
    return firstDay;
}

@interface LoopMonthView : NSView
@property (nonatomic, strong) NSDate *month;
@property (nonatomic, copy) NSString *selectedDay;
@property (nonatomic, copy) NSSet<NSString *> *markedDays;
@property (nonatomic, copy) void (^selectDay)(NSString *, NSRect);
- (CGFloat)monthHeight;
- (BOOL)handleClickAtPoint:(NSPoint)point;
@end

@implementation LoopMonthView {
    CGFloat _scrollDelta;
    NSTimeInterval _lastScroll, _lastMonthScroll;
    BOOL _scrolledMonth;
}

- (instancetype)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(dayChanged:)
            name:NSCalendarDayChangedNotification object:nil];
    }
    return self;
}

- (void)dayChanged:(NSNotification *)notification { self.needsDisplay = YES; }
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (BOOL)mouseDownCanMoveWindow { return NO; }

- (NSInteger)firstColumn {
    return ([Calendar() component:NSCalendarUnitWeekday fromDate:self.month] + 5) % 7;
}

- (NSUInteger)dayCount {
    return [Calendar() rangeOfUnit:NSCalendarUnitDay inUnit:NSCalendarUnitMonth forDate:self.month].length;
}

- (CGFloat)monthHeight {
    NSUInteger weeks = (self.firstColumn + self.dayCount + 6) / 7;
    return HeaderHeight + WeekdayHeight + weeks * DayHeight;
}

- (void)drawRect:(NSRect)dirtyRect {
    NSCalendar *calendar = Calendar();
    NSDateComponents *month = [calendar components:NSCalendarUnitYear | NSCalendarUnitMonth fromDate:self.month];
    NSDateComponents *today = [calendar components:NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay
                                          fromDate:NSDate.date];
    NSString *todayKey = DateKey(today, today.day);
    NSMutableParagraphStyle *center = [NSMutableParagraphStyle new];
    center.alignment = NSTextAlignmentCenter;
    NSDictionary *normal = @{NSFontAttributeName: [NSFont monospacedDigitSystemFontOfSize:11 weight:NSFontWeightRegular],
                             NSForegroundColorAttributeName: NSColor.labelColor, NSParagraphStyleAttributeName: center};
    NSMutableDictionary *current = [normal mutableCopy];
    NSColor *todayColor = [NSColor colorWithSRGBRed:1 green:0.49 blue:0.11 alpha:1];
    current[NSForegroundColorAttributeName] = todayColor;
    NSDictionary *muted = @{NSFontAttributeName: [NSFont systemFontOfSize:10],
                            NSForegroundColorAttributeName: NSColor.secondaryLabelColor, NSParagraphStyleAttributeName: center};
    CGFloat width = NSWidth(self.bounds), column = width / 7;
    NSString *heading = [NSString stringWithFormat:@"Tháng %ld %ld", (long)month.month, (long)month.year];
    [heading drawInRect:NSMakeRect(0, 4, width, HeaderHeight - 4) withAttributes:normal];
    NSArray *weekdays = @[@"T2", @"T3", @"T4", @"T5", @"T6", @"T7", @"CN"];
    for (NSUInteger i = 0; i < weekdays.count; i++) {
        [weekdays[i] drawInRect:NSMakeRect(i * column, HeaderHeight, column, WeekdayHeight) withAttributes:muted];
    }
    NSInteger first = self.firstColumn, days = (NSInteger)self.dayCount;
    for (NSInteger day = 1; day <= days; day++) {
        NSInteger slot = first + day - 1;
        CGFloat x = (slot % 7) * column, y = HeaderHeight + WeekdayHeight + (slot / 7) * DayHeight;
        NSString *key = DateKey(month, day);
        BOOL isToday = [todayKey isEqual:key];
        if ([self.selectedDay isEqual:key]) {
            [[NSColor colorWithWhite:1 alpha:0.1] setFill];
            [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x + column / 2 - 11, y + 2, 22, 22)] fill];
        }
        [[NSString stringWithFormat:@"%ld", (long)day] drawInRect:NSMakeRect(x, y + 5, column, 15)
                                                   withAttributes:isToday ? current : normal];
        if ([self.markedDays containsObject:key]) {
            [(isToday ? todayColor : NSColor.secondaryLabelColor) setFill];
            [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x + column / 2 - 1.5, y + 19, 3, 3)] fill];
        }
    }
}

- (void)mouseDown:(NSEvent *)event {
    [self handleClickAtPoint:[self convertPoint:event.locationInWindow fromView:nil]];
}

- (void)showMonth:(NSDate *)month {
    if ([self.month isEqual:month]) return;
    self.month = month;
    self.selectDay(@"", NSZeroRect);
    self.needsDisplay = YES;
}

- (void)scrollWheel:(NSEvent *)event {
    if (event.momentumPhase != NSEventPhaseNone) return;
    const NSTimeInterval delay = 0.15;
    NSEventPhase phase = event.phase;
    BOOL boundary = (phase & (NSEventPhaseMayBegin | NSEventPhaseEnded | NSEventPhaseCancelled)) != 0;
    BOOL newBurst = phase == NSEventPhaseNone && event.timestamp - _lastScroll >= delay;
    if (boundary || phase == NSEventPhaseBegan || newBurst) {
        _scrolledMonth = NO;
        _scrollDelta = 0;
    }
    if (boundary) return;
    _lastScroll = event.timestamp;
    BOOL gesture = event.hasPreciseScrollingDeltas || phase != NSEventPhaseNone;
    if (gesture && _scrolledMonth) return;

    CGFloat delta = event.scrollingDeltaY;
    if (!delta) return;
    if (event.hasPreciseScrollingDeltas) {
        _scrollDelta += delta;
        if (fabs(_scrollDelta) < 12) return;
        delta = _scrollDelta;
    }
    if (event.timestamp - _lastMonthScroll < delay) return;
    _scrollDelta = 0;
    _scrolledMonth = gesture;
    _lastMonthScroll = event.timestamp;
    NSDate *month = [Calendar() dateByAddingUnit:NSCalendarUnitMonth value:delta < 0 ? 1 : -1
                                         toDate:self.month options:0];
    [self showMonth:month];
}

- (BOOL)handleClickAtPoint:(NSPoint)point {
    if (!NSPointInRect(point, self.visibleRect)) return NO;
    CGFloat width = NSWidth(self.bounds), columnWidth = width / 7;
    if (point.y < HeaderHeight) {
        [self showMonth:CurrentMonth()];
        return YES;
    } else if (point.y >= HeaderHeight + WeekdayHeight) {
        NSInteger row = (NSInteger)((point.y - HeaderHeight - WeekdayHeight) / DayHeight);
        NSInteger column = (NSInteger)(point.x * 7 / width);
        NSInteger day = row * 7 + column - self.firstColumn + 1;
        if (column < 0 || column >= 7 || day < 1 || day > (NSInteger)self.dayCount) return NO;
        NSDateComponents *month = [Calendar() components:NSCalendarUnitYear | NSCalendarUnitMonth fromDate:self.month];
        NSRect rect = NSMakeRect(column * columnWidth, HeaderHeight + WeekdayHeight + row * DayHeight,
                                 columnWidth, DayHeight);
        self.selectDay(DateKey(month, day), NSInsetRect(rect, MAX(0, (columnWidth - 24) / 2), 2));
        return YES;
    }
    return NO;
}
@end

@interface LoopEventList : NSView
@end

@implementation LoopEventList
- (BOOL)isFlipped { return YES; }
@end

@interface LoopEventDetail : NSView
@property (nonatomic, copy) void (^pointerMoved)(void);
@end

@implementation LoopEventDetail
- (BOOL)acceptsFirstResponder { return YES; }
- (void)mouseEntered:(NSEvent *)event { self.pointerMoved(); }
- (void)mouseMoved:(NSEvent *)event { self.pointerMoved(); }
- (void)mouseExited:(NSEvent *)event { self.pointerMoved(); }
@end

@interface LoopEventButton : NSButton
@end

@implementation LoopEventButton
- (NSEdgeInsets)alignmentRectInsets { return NSEdgeInsetsZero; }
- (void)mouseEntered:(NSEvent *)event { self.contentTintColor = NSColor.labelColor; }
- (void)mouseExited:(NSEvent *)event { self.contentTintColor = NSColor.tertiaryLabelColor; }
@end

static NSTextField *EventLabel(NSString *text, NSColor *color) {
    NSTextField *label = [NSTextField labelWithString:text];
    label.font = [NSFont systemFontOfSize:11];
    label.textColor = color;
    return label;
}

static NSStackView *EventPage(NSArray<NSView *> *views) {
    NSStackView *page = [NSStackView stackViewWithViews:views];
    page.orientation = NSUserInterfaceLayoutOrientationVertical;
    page.alignment = NSLayoutAttributeLeading;
    page.spacing = 6;
    return page;
}

static LoopEventButton *EventAction(NSString *symbol, NSString *label, NSString *identifier, id target, SEL action) {
    NSImageSymbolConfiguration *configuration = [NSImageSymbolConfiguration configurationWithPointSize:11
        weight:NSFontWeightRegular scale:NSImageSymbolScaleMedium];
    NSImage *image = [[NSImage imageWithSystemSymbolName:symbol accessibilityDescription:label]
        imageWithSymbolConfiguration:configuration];
    LoopEventButton *button = [LoopEventButton buttonWithImage:image target:target action:action];
    button.bordered = NO;
    button.identifier = identifier;
    button.accessibilityLabel = label;
    [button addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited | NSTrackingInVisibleRect | NSTrackingActiveAlways owner:button userInfo:nil]];
    return button;
}

@interface LoopEventRow : NSView
@property (nonatomic, copy, readonly) NSString *notes;
- (instancetype)initWithEvent:(NSDictionary *)event width:(CGFloat)width target:(id)target;
- (void)setHovered:(BOOL)hovered;
@end

@implementation LoopEventRow {
    LoopEventButton *_edit, *_remove;
}

- (instancetype)initWithEvent:(NSDictionary *)event width:(CGFloat)width target:(id)target {
    self = [super initWithFrame:NSMakeRect(0, 0, width, RowHeight)];
    if (!self) return nil;

    const CGFloat titleX = 42, buttonWidth = 18, gap = 6;
    CGFloat editX = width - 2 * buttonWidth - gap;
    NSTextField *time = EventLabel(event[@"time"], NSColor.secondaryLabelColor);
    time.font = [NSFont monospacedDigitSystemFontOfSize:11 weight:NSFontWeightRegular];
    time.frame = NSMakeRect(0, 5, titleX, 16);
    [self addSubview:time];

    NSTextField *title = EventLabel(event[@"title"], NSColor.labelColor);
    title.lineBreakMode = NSLineBreakByTruncatingTail;
    title.maximumNumberOfLines = 1;
    title.frame = NSMakeRect(titleX, 5, editX - gap - titleX, 16);
    [self addSubview:title];
    _notes = [event[@"notes"] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];

    _edit = EventAction(@"pencil", [@"Sửa " stringByAppendingString:event[@"title"]], event[@"id"], target, @selector(editEvent:));
    _remove = EventAction(@"xmark", [@"Xoá " stringByAppendingString:event[@"title"]], event[@"id"], target, @selector(deleteEvent:));
    _edit.frame = NSMakeRect(editX, 3, buttonWidth, 20);
    _remove.frame = NSMakeRect(width - buttonWidth, 3, buttonWidth, 20);
    [self addSubview:_edit];
    [self addSubview:_remove];
    [self setHovered:NO];
    return self;
}

- (BOOL)isFlipped { return YES; }

- (void)setHovered:(BOOL)hovered {
    _edit.hidden = _remove.hidden = !hovered;
    _edit.contentTintColor = _remove.contentTintColor = NSColor.tertiaryLabelColor;
}
@end

@interface LoopCalendar () <NSPopoverDelegate, NSTextFieldDelegate>
@end

@implementation LoopCalendar {
    LoopMonthView *_month;
    NSLayoutConstraint *_monthHeight;
    NSPopover *_popover;
    id _popoverMonitor, _outsideMonitor;
    LoopEventDetail *_detail;
    NSStackView *_listPage, *_form;
    NSScrollView *_list;
    LoopEventList *_document;
    NSLayoutConstraint *_listHeight, *_detailWidth, *_detailHeight;
    NSTextField *_time, *_title, *_notes, *_hint;
    NSButton *_back, *_save;
    NSArray<NSDictionary *> *_events, *_shownEvents;
    NSArray<LoopEventRow *> *_rows;
    LoopEventRow *_hoveredRow;
    NSPanel *_notesPanel;
    NSTextField *_notesLabel;
    NSPoint _pointer;
    NSString *_editingID;
    NSArray<NSString *> *_submitted;
    void (^_send)(NSDictionary *);
}

- (instancetype)initWithSend:(void (^)(NSDictionary *))send {
    self = [super initWithFrame:NSZeroRect];
    if (!self) return nil;
    _send = [send copy];
    _events = @[];
    self.orientation = NSUserInterfaceLayoutOrientationVertical;
    self.alignment = NSLayoutAttributeLeading;

    _month = [LoopMonthView new];
    _month.month = CurrentMonth();
    _month.accessibilityLabel = @"Lịch tháng";
    __weak LoopCalendar *weakSelf = self;
    _month.selectDay = ^(NSString *day, NSRect rect) { [weakSelf select:day relativeTo:rect]; };
    [self addArrangedSubview:_month];
    _monthHeight = [_month.heightAnchor constraintEqualToConstant:_month.monthHeight];
    [NSLayoutConstraint activateConstraints:@[
        [_month.widthAnchor constraintEqualToAnchor:self.widthAnchor],
        _monthHeight,
    ]];
    return self;
}

- (void)dealloc {
    [self stopMonitoringPopover];
}

- (BOOL)preventsPointerCloseAtPoint:(NSPoint)point {
    NSWindow *window = _detail.window;
    return _popover.isShown || (window.isVisible && NSPointInRect(point, window.frame));
}

- (void)buildPopover {
    _popover = [NSPopover new];
    _popover.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    if (@available(macOS 14.0, *)) _popover.hasFullSizeContent = YES;
    _popover.behavior = NSPopoverBehaviorTransient;
    _popover.animates = NO;
    _popover.delegate = self;

    _list = [NSScrollView new];
    _list.drawsBackground = NO;
    _list.automaticallyAdjustsContentInsets = NO;
    _list.scrollerStyle = NSScrollerStyleOverlay;
    _list.autohidesScrollers = YES;
    _list.contentView.postsBoundsChangedNotifications = YES;
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(listScrolled:)
        name:NSViewBoundsDidChangeNotification object:_list.contentView];
    _listHeight = [_list.heightAnchor constraintEqualToConstant:RowHeight];
    _listHeight.active = YES;
    NSButton *add = [self inputButton:@"+ Thêm" width:60 action:@selector(newEvent:)];
    _listPage = EventPage(@[_list, add]);

    _time = [self field:@"HH:mm"];
    _time.font = [NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightRegular];
    [_time.widthAnchor constraintEqualToConstant:60].active = YES;
    _title = [self field:@"Tên sự kiện"];
    _notes = [self field:@"Ghi chú"];
    _back = [self inputButton:@"‹" width:24 action:@selector(showList:)];
    _back.accessibilityLabel = @"Quay lại";
    _save = [self inputButton:@"Thêm" width:52 action:@selector(saveEvent:)];
    _hint = EventLabel(@"", NSColor.secondaryLabelColor);
    _hint.hidden = YES;
    NSStackView *row = [NSStackView stackViewWithViews:@[_back, _time, [NSView new], _save]];
    row.spacing = 6;
    row.alignment = NSLayoutAttributeCenterY;
    _form = EventPage(@[row, _title, _notes, _hint]);
    _form.hidden = YES;

    _detail = [LoopEventDetail new];
    _detail.translatesAutoresizingMaskIntoConstraints = NO;
    _detailWidth = [_detail.widthAnchor constraintEqualToConstant:PopoverWidth + 2 * PopoverPadding];
    _detailHeight = [_detail.heightAnchor constraintEqualToConstant:2 * PopoverPadding];
    [NSLayoutConstraint activateConstraints:@[_detailWidth, _detailHeight]];
    __weak LoopCalendar *weakSelf = self;
    _detail.pointerMoved = ^{ [weakSelf updateHover]; };
    [_detail addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited | NSTrackingMouseMoved | NSTrackingInVisibleRect | NSTrackingActiveAlways
        owner:_detail userInfo:nil]];
    _detail.wantsLayer = YES;
    _detail.layer.backgroundColor = [NSColor colorWithWhite:0.08 alpha:1].CGColor;
    NSLayoutGuide *area = _detail.safeAreaLayoutGuide;
    for (NSStackView *page in @[_listPage, _form]) {
        page.translatesAutoresizingMaskIntoConstraints = NO;
        [_detail addSubview:page];
        [NSLayoutConstraint activateConstraints:@[
            [page.leadingAnchor constraintEqualToAnchor:area.leadingAnchor constant:PopoverPadding],
            [page.trailingAnchor constraintEqualToAnchor:area.trailingAnchor constant:-PopoverPadding],
            [page.topAnchor constraintEqualToAnchor:area.topAnchor constant:PopoverPadding],
        ]];
    }
    [NSLayoutConstraint activateConstraints:@[
        [_list.widthAnchor constraintEqualToAnchor:_listPage.widthAnchor],
        [row.widthAnchor constraintEqualToAnchor:_form.widthAnchor],
        [_title.widthAnchor constraintEqualToAnchor:_form.widthAnchor],
        [_notes.widthAnchor constraintEqualToAnchor:_form.widthAnchor],
    ]];
    NSViewController *controller = [NSViewController new];
    controller.view = _detail;
    _popover.contentViewController = controller;
}

- (NSButton *)inputButton:(NSString *)title width:(CGFloat)width action:(SEL)action {
    NSButton *button = [LoopEventButton buttonWithTitle:title target:self action:action];
    button.bordered = NO;
    button.font = [NSFont systemFontOfSize:11];
    LoopStyleInput(button);
    [button.widthAnchor constraintEqualToConstant:width].active = YES;
    [button.heightAnchor constraintEqualToConstant:RowHeight].active = YES;
    return button;
}

- (NSTextField *)field:(NSString *)placeholder {
    NSTextField *field = [[LoopTaskField alloc] initWithFrame:NSZeroRect];
    field.controlSize = NSControlSizeSmall;
    field.font = [NSFont systemFontOfSize:12];
    LoopStyleInput(field);
    field.placeholderString = placeholder;
    field.accessibilityLabel = placeholder;
    field.delegate = self;
    field.target = self;
    field.action = @selector(saveEvent:);
    field.cell.sendsActionOnEndEditing = NO;
    field.lineBreakMode = NSLineBreakByClipping;
    [field.heightAnchor constraintEqualToConstant:RowHeight].active = YES;
    [field setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    return field;
}

- (BOOL)control:(NSControl *)control textShouldBeginEditing:(NSText *)editor {
    if ([editor isKindOfClass:NSTextView.class]) ((NSTextView *)editor).allowsUndo = YES;
    return YES;
}

- (void)select:(NSString *)day relativeTo:(NSRect)rect {
    if (!day.length || [_month.selectedDay isEqual:day]) {
        [_popover close];
        CGFloat height = _month.monthHeight;
        if (height != _monthHeight.constant) {
            _monthHeight.constant = height;
            if (self.heightChanged) self.heightChanged();
        }
        return;
    }
    if (!_popover) [self buildPopover];
    _month.selectedDay = day;
    _month.needsDisplay = YES;
    if ([_month.markedDays containsObject:day]) {
        [self showList:nil];
        [_document scrollPoint:NSZeroPoint];
    } else {
        if (_submitted) _submitted = @[];
        [_detail.window makeFirstResponder:_detail];
        [self showForm:nil];
    }
    NSRectEdge edge = NSMidX(rect) < NSMidX(_month.bounds) ? NSMinXEdge : NSMaxXEdge;
    [_popover showRelativeToRect:rect ofView:_month preferredEdge:edge];
}

- (void)fitPopover {
    NSStackView *page = _form.hidden ? _listPage : _form;
    NSEdgeInsets insets = _detail.safeAreaInsets;
    // NSPopover also reads the root view's fittingSize when laying out its window.
    _detailWidth.constant = PopoverWidth + insets.left + insets.right;
    _detailHeight.constant = ceil(page.fittingSize.height) + 2 * PopoverPadding + insets.top + insets.bottom;
    NSSize size = NSMakeSize(_detailWidth.constant, _detailHeight.constant);
    if (!NSEqualSizes(size, _popover.contentSize)) _popover.contentSize = size;
}

- (void)popoverDidShow:(NSNotification *)notification {
    [_detail layoutSubtreeIfNeeded];
    [self fitPopover];
    NSWindow *window = _detail.window;
    window.level = MAX(window.level, _month.window.level + 1);
    window.acceptsMouseMovedEvents = YES;
    window.initialFirstResponder = _form.hidden ? (NSView *)_detail : _title;
    [window makeFirstResponder:window.initialFirstResponder];
    [window makeKeyWindow];

    if (_popoverMonitor) return;
    NSEventMask clicks = NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown | NSEventMaskOtherMouseDown;
    __weak LoopCalendar *weakSelf = self;
    _popoverMonitor = [NSEvent addLocalMonitorForEventsMatchingMask:clicks | NSEventMaskKeyDown | NSEventMaskScrollWheel
        handler:^NSEvent *(NSEvent *event) {
        LoopCalendar *calendar = weakSelf;
        return calendar ? [calendar handlePopoverEvent:event] : event;
    }];
    __weak NSPopover *popover = _popover;
    _outsideMonitor = [NSEvent addGlobalMonitorForEventsMatchingMask:clicks handler:^(NSEvent *event) {
        [popover close];
    }];
}

- (NSEvent *)handlePopoverEvent:(NSEvent *)event {
    NSWindow *parent = _month.window;
    if (event.type == NSEventTypeKeyDown) {
        if (event.window != parent && event.window != _detail.window) return event;
        if (event.keyCode == 53) {
            [_popover close];
            return nil;
        }
        NSEventModifierFlags modifiers = event.modifierFlags & NSEventModifierFlagDeviceIndependentFlagsMask;
        if (modifiers == NSEventModifierFlagCommand && [event.charactersIgnoringModifiers isEqual:@"w"]) {
            [parent close];
            return nil;
        }
        // NSPopover owns its window, so forward editing shortcuts from its local key monitor.
        if (event.window == _detail.window && LoopPerformEditingKeyEquivalent(event, event.window)) return nil;
    } else if (event.type == NSEventTypeScrollWheel) {
        [self clearHover];
        if (event.window == parent && NSPointInRect([_month convertPoint:event.locationInWindow fromView:nil],
                                                    _month.visibleRect)) {
            [_month scrollWheel:event];
            return nil;
        }
    } else if (event.window != _detail.window) {
        // Handle clicks on the calendar before AppKit dismisses the transient popover.
        if (event.type == NSEventTypeLeftMouseDown && event.window == parent &&
            [_month handleClickAtPoint:[_month convertPoint:event.locationInWindow fromView:nil]]) return nil;
        [_popover close];
    }
    return event;
}

- (void)closePopover {
    [_popover close];
}

- (void)popoverWillClose:(NSNotification *)notification {
    [self stopMonitoringPopover];
    _month.selectedDay = nil;
    _month.needsDisplay = YES;
    if (_submitted) _submitted = @[];
}

- (void)stopMonitoringPopover {
    [self clearHover];
    if (_popoverMonitor) [NSEvent removeMonitor:_popoverMonitor];
    if (_outsideMonitor) [NSEvent removeMonitor:_outsideMonitor];
    _popoverMonitor = _outsideMonitor = nil;
}

- (void)refresh:(NSArray<NSDictionary *> *)events added:(NSNumber *)added message:(NSString *)message {
    if (![_events isEqual:events]) {
        _events = [events copy];
        _month.markedDays = [NSSet setWithArray:[events valueForKey:@"date"]];
        _month.needsDisplay = YES;
        if (_popover.isShown) {
            BOOL hasEvents = [_month.markedDays containsObject:_month.selectedDay];
            if (!_form.hidden) _back.hidden = !hasEvents;
            else if (!hasEvents) [_popover close];
            else if ([self rebuildList]) [self fitPopover];
        }
    }
    if (added && _submitted) {
        NSArray<NSString *> *submitted = _submitted;
        _submitted = nil;
        _save.enabled = YES;
        if (!submitted.count) return;
        if (!added.boolValue) {
            [self showHint:message.length ? message : @"Không lưu được sự kiện."];
        } else if ([submitted isEqual:[self formValues]]) {
            [self showList:nil];
        }
    }
}

- (BOOL)rebuildList {
    NSMutableArray<NSDictionary *> *events = [NSMutableArray array];
    for (NSDictionary *event in _events) {
        if (![event[@"date"] isEqual:_month.selectedDay]) continue;
        [events addObject:@{@"id": event[@"id"], @"time": event[@"time"], @"title": event[@"title"],
                            @"notes": event[@"notes"] ?: @""}];
    }
    [events sortUsingDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"time" ascending:YES]]];
    if ([events isEqual:_shownEvents]) return NO;
    _shownEvents = events;
    [self clearHover];
    _list.hasVerticalScroller = events.count > VisibleEvents;
    CGFloat width = PopoverWidth - 2 * PopoverPadding;
    CGFloat docHeight = events.count * RowHeight;
    CGFloat scrollerWidth = _list.hasVerticalScroller ? [NSScroller scrollerWidthForControlSize:_list.verticalScroller.controlSize
        scrollerStyle:_list.scrollerStyle] : 0;
    _document = [[LoopEventList alloc] initWithFrame:NSMakeRect(0, 0, width, docHeight)];
    NSMutableArray<LoopEventRow *> *rows = [NSMutableArray array];
    for (NSDictionary *event in events) {
        LoopEventRow *row = [[LoopEventRow alloc] initWithEvent:event width:width - scrollerWidth target:self];
        [row setFrameOrigin:NSMakePoint(0, rows.count * RowHeight)];
        [rows addObject:row];
        [_document addSubview:row];
    }
    _rows = rows;
    _list.documentView = _document;
    _listHeight.constant = MIN(docHeight, VisibleEvents * RowHeight);
    return YES;
}

- (void)clearHover {
    _pointer = NSEvent.mouseLocation;
    [self hoverRow:nil];
}

- (void)listScrolled:(NSNotification *)notification { [self clearHover]; }

- (void)updateHover {
    if (!_popover.isShown || !_form.hidden) return;
    // Scrolling can emit tracking events while the pointer is still.
    NSPoint pointer = NSEvent.mouseLocation;
    if (NSEqualPoints(_pointer, pointer)) return;
    _pointer = pointer;
    NSClipView *clip = _list.contentView;
    NSPoint windowPoint = [_detail.window convertPointFromScreen:pointer];
    LoopEventRow *hovered = nil;
    if (NSPointInRect([clip convertPoint:windowPoint fromView:nil], clip.bounds)) {
        NSPoint point = [_document convertPoint:windowPoint fromView:nil];
        for (LoopEventRow *row in _rows) {
            if (!NSPointInRect(point, row.frame)) continue;
            hovered = row;
            break;
        }
    }
    [self hoverRow:hovered];
}

- (void)hoverRow:(LoopEventRow *)row {
    if (row == _hoveredRow) return;
    [_notesPanel.parentWindow removeChildWindow:_notesPanel];
    [_notesPanel orderOut:nil];
    [_hoveredRow setHovered:NO];
    _hoveredRow = row;
    [_hoveredRow setHovered:YES];
    if (row.notes.length) [self showNotesForRow:row];
}

- (void)showNotesForRow:(LoopEventRow *)row {
    if (!_notesPanel) {
        _notesPanel = [[NSPanel alloc] initWithContentRect:NSZeroRect
            styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
            backing:NSBackingStoreBuffered defer:NO];
        _notesPanel.ignoresMouseEvents = YES;
        _notesPanel.opaque = NO;
        _notesPanel.backgroundColor = NSColor.clearColor;
        _notesPanel.hasShadow = NO;

        NSView *surface = [NSView new];
        surface.wantsLayer = YES;
        surface.layer.backgroundColor = [NSColor colorWithWhite:0 alpha:0.9].CGColor;
        surface.layer.cornerRadius = 7;
        _notesPanel.contentView = surface;
        _notesLabel = [NSTextField wrappingLabelWithString:@""];
        _notesLabel.font = [NSFont systemFontOfSize:12];
        _notesLabel.textColor = NSColor.whiteColor;
        _notesLabel.maximumNumberOfLines = 3;
        _notesLabel.cell.truncatesLastVisibleLine = YES;
        [surface addSubview:_notesLabel];
    }

    const CGFloat padX = 10, padY = 5;
    _notesLabel.stringValue = row.notes;
    CGFloat textWidth = MIN(240 - 2 * padX,
        ceil([row.notes sizeWithAttributes:@{NSFontAttributeName: _notesLabel.font}].width) + 4);
    CGFloat textHeight = ceil([_notesLabel sizeThatFits:NSMakeSize(textWidth, CGFLOAT_MAX)].height);
    _notesLabel.frame = NSMakeRect(padX, padY, textWidth, textHeight);

    NSWindow *window = row.window;
    NSRect anchor = [window convertRectToScreen:[row convertRect:row.visibleRect toView:nil]];
    CGFloat width = textWidth + 2 * padX;
    CGFloat x = round(NSMidX(anchor) - width / 2);
    if (window.screen) {
        NSRect screen = window.screen.frame;
        x = MAX(NSMinX(screen), MIN(x, NSMaxX(screen) - width));
    }
    _notesPanel.level = window.level;
    [_notesPanel setFrame:NSMakeRect(x, NSMaxY(anchor) + 4, width, textHeight + 2 * padY) display:YES];
    [window addChildWindow:_notesPanel ordered:NSWindowAbove];
    [_notesPanel orderFront:nil];
}

- (void)showList:(id)sender {
    if (_submitted) _submitted = @[];
    [_detail.window makeFirstResponder:_detail];
    _form.hidden = YES;
    _listPage.hidden = NO;
    [self clearHover];
    [self rebuildList];
    [self fitPopover];
}

- (void)newEvent:(id)sender {
    [self showForm:nil];
}

- (void)editEvent:(NSButton *)sender {
    for (NSDictionary *event in _shownEvents) {
        if (![event[@"id"] isEqual:sender.identifier]) continue;
        [self showForm:event];
        break;
    }
}

- (void)showForm:(NSDictionary *)event {
    [self clearHover];
    _back.hidden = ![_month.markedDays containsObject:_month.selectedDay];
    _editingID = event[@"id"];
    NSInteger hour = [Calendar() component:NSCalendarUnitHour fromDate:NSDate.date];
    _time.stringValue = event[@"time"] ?: [NSString stringWithFormat:@"%02ld:00", (long)((hour + 1) % 24)];
    _title.stringValue = event[@"title"] ?: @"";
    _notes.stringValue = event[@"notes"] ?: @"";
    _save.title = event ? @"Lưu" : @"Thêm";
    _save.enabled = !_submitted;
    _hint.hidden = YES;
    _form.hidden = NO;
    _listPage.hidden = YES;
    [self fitPopover];
    [_detail.window makeFirstResponder:_title];
}

- (NSArray<NSString *> *)formValues {
    return @[[(_time.currentEditor.string ?: _time.stringValue) copy],
             [(_title.currentEditor.string ?: _title.stringValue) copy],
             [(_notes.currentEditor.string ?: _notes.stringValue) copy]];
}

- (void)showHint:(NSString *)hint {
    _hint.stringValue = hint ?: @"";
    _hint.hidden = !hint.length;
    [self fitPopover];
}

- (void)saveEvent:(id)sender {
    if (_submitted || _form.hidden || !_month.selectedDay.length) return;
    NSArray<NSString *> *values = [self formValues];
    NSString *time = values[0], *title = values[1], *notes = values[2];
    NSString *hint = nil;
    if (!LoopEventDate(_month.selectedDay, time)) hint = @"Nhập giờ theo dạng HH:mm.";
    else if (![title stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length) hint = @"Nhập tên sự kiện.";
    else if (!_editingID && _events.count >= 200) hint = @"Chỉ lưu tối đa 200 sự kiện.";
    [self showHint:hint];
    if (hint) return;
    _submitted = values;
    _save.enabled = NO;
    NSMutableDictionary *request = [@{@"command": _editingID ? @"focusEventUpdate" : @"focusEventAdd",
        @"date": _month.selectedDay, @"time": time, @"title": title, @"notes": notes} mutableCopy];
    if (_editingID) request[@"id"] = _editingID;
    _send(request);
}

- (void)deleteEvent:(NSButton *)sender {
    _send(@{@"command": @"focusEventDelete", @"id": sender.identifier});
}
@end

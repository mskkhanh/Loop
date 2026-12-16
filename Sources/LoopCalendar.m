#import "LoopCalendar.h"
#import "LoopFocusFormat.h"
#import "LoopLayout.h"

static const CGFloat HeaderHeight = 24, WeekdayHeight = 16, DayHeight = 20, EventHeight = 23;
static const CGFloat PopoverWidth = 288, PopoverPadding = 10;

static NSCalendar *Calendar(void) {
    NSCalendar *calendar = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierGregorian];
    calendar.timeZone = NSTimeZone.localTimeZone;
    return calendar;
}

static NSString *DateKey(NSDateComponents *month, NSInteger day) {
    return [NSString stringWithFormat:@"%04ld-%02ld-%02ld", (long)month.year, (long)month.month, (long)day];
}

@interface LoopMonthView : NSView
@property (nonatomic, strong) NSDate *month;
@property (nonatomic, copy) NSString *selectedDay;
@property (nonatomic, copy) NSSet<NSString *> *markedDays;
@property (nonatomic, copy) void (^selectDay)(NSString *, NSRect);
- (BOOL)handleClickAtPoint:(NSPoint)point;
@end

@implementation LoopMonthView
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
    current[NSForegroundColorAttributeName] = [NSColor colorWithSRGBRed:1 green:0.49 blue:0.11 alpha:1];
    NSDictionary *muted = @{NSFontAttributeName: [NSFont systemFontOfSize:10],
                            NSForegroundColorAttributeName: NSColor.secondaryLabelColor, NSParagraphStyleAttributeName: center};
    CGFloat width = NSWidth(self.bounds), column = width / 7;
    NSString *heading = [NSString stringWithFormat:@"Tháng %ld %ld", (long)month.month, (long)month.year];
    [heading drawInRect:NSMakeRect(32, 4, width - 64, HeaderHeight - 4) withAttributes:normal];
    [@"‹" drawInRect:NSMakeRect(0, 4, 32, HeaderHeight - 4) withAttributes:normal];
    [@"›" drawInRect:NSMakeRect(width - 32, 4, 32, HeaderHeight - 4) withAttributes:normal];
    NSArray *weekdays = @[@"T2", @"T3", @"T4", @"T5", @"T6", @"T7", @"CN"];
    for (NSUInteger i = 0; i < weekdays.count; i++) {
        [weekdays[i] drawInRect:NSMakeRect(i * column, HeaderHeight, column, WeekdayHeight) withAttributes:muted];
    }
    NSInteger first = self.firstColumn, days = (NSInteger)self.dayCount;
    for (NSInteger day = 1; day <= days; day++) {
        NSInteger slot = first + day - 1;
        CGFloat x = (slot % 7) * column, y = HeaderHeight + WeekdayHeight + (slot / 7) * DayHeight;
        NSString *key = DateKey(month, day);
        if ([self.selectedDay isEqual:key]) {
            [[NSColor colorWithWhite:1 alpha:0.1] setFill];
            [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x + column / 2 - 9, y, 18, 18)] fill];
        }
        [[NSString stringWithFormat:@"%ld", (long)day] drawInRect:NSMakeRect(x, y + 1, column, DayHeight - 1)
                                                   withAttributes:[todayKey isEqual:key] ? current : normal];
        if ([self.markedDays containsObject:key]) {
            [NSColor.secondaryLabelColor setFill];
            [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x + column / 2 - 1.5, y + 15, 3, 3)] fill];
        }
    }
}

- (void)mouseDown:(NSEvent *)event {
    [self handleClickAtPoint:[self convertPoint:event.locationInWindow fromView:nil]];
}

- (BOOL)handleClickAtPoint:(NSPoint)point {
    if (!NSPointInRect(point, self.visibleRect)) return NO;
    CGFloat width = NSWidth(self.bounds), columnWidth = width / 7;
    if (point.y < HeaderHeight) {
        NSInteger step = point.x < 32 ? -1 : (point.x >= width - 32 ? 1 : 0);
        if (!step) return NO;
        self.month = [Calendar() dateByAddingUnit:NSCalendarUnitMonth value:step toDate:self.month options:0];
        self.selectDay(@"", NSZeroRect);
        self.needsDisplay = YES;
        return YES;
    } else if (point.y >= HeaderHeight + WeekdayHeight) {
        NSInteger row = (NSInteger)((point.y - HeaderHeight - WeekdayHeight) / DayHeight);
        NSInteger column = (NSInteger)(point.x * 7 / width);
        NSInteger day = row * 7 + column - self.firstColumn + 1;
        if (column < 0 || column >= 7 || day < 1 || day > (NSInteger)self.dayCount) return NO;
        NSDateComponents *month = [Calendar() components:NSCalendarUnitYear | NSCalendarUnitMonth fromDate:self.month];
        NSRect rect = NSMakeRect(column * columnWidth, HeaderHeight + WeekdayHeight + row * DayHeight,
                                 columnWidth, DayHeight);
        self.selectDay(DateKey(month, day), rect);
        return YES;
    }
    return NO;
}
@end

@interface LoopEventList : NSStackView
@end

@implementation LoopEventList
- (BOOL)isFlipped { return YES; }
@end

@interface LoopEventDetail : NSStackView
@end

@implementation LoopEventDetail
- (BOOL)acceptsFirstResponder { return YES; }
@end

@interface LoopCalendar () <NSPopoverDelegate, NSTextFieldDelegate>
@end

@implementation LoopCalendar {
    LoopMonthView *_month;
    NSPopover *_popover;
    id _popoverMonitor, _outsideMonitor;
    NSStackView *_detail;
    NSScrollView *_list;
    NSLayoutConstraint *_listHeight;
    NSTextField *_time, *_title, *_notes, *_hint;
    NSButton *_add;
    NSArray<NSDictionary *> *_events;
    NSArray<NSString *> *_shownIDs;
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
    NSDate *firstDay;
    [Calendar() rangeOfUnit:NSCalendarUnitMonth startDate:&firstDay interval:NULL forDate:NSDate.date];
    _month.month = firstDay;
    _month.accessibilityLabel = @"Lịch tháng";
    __weak LoopCalendar *weakSelf = self;
    _month.selectDay = ^(NSString *day, NSRect rect) { [weakSelf select:day relativeTo:rect]; };
    [self addArrangedSubview:_month];
    [NSLayoutConstraint activateConstraints:@[
        [_month.widthAnchor constraintEqualToAnchor:self.widthAnchor],
        [_month.heightAnchor constraintEqualToConstant:HeaderHeight + WeekdayHeight + 6 * DayHeight],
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
    _popover.behavior = NSPopoverBehaviorTransient;
    _popover.animates = NO;
    _popover.delegate = self;

    _list = [NSScrollView new];
    _list.drawsBackground = NO;
    _list.automaticallyAdjustsContentInsets = NO;
    _list.scrollerStyle = NSScrollerStyleOverlay;
    _list.autohidesScrollers = YES;
    _list.hidden = YES;
    _listHeight = [_list.heightAnchor constraintEqualToConstant:EventHeight];
    _listHeight.active = YES;

    _time = [self field:@"HH:mm"];
    _time.font = [NSFont monospacedDigitSystemFontOfSize:11 weight:NSFontWeightRegular];
    [_time.widthAnchor constraintEqualToConstant:52].active = YES;
    _title = [self field:@"Tên sự kiện"];
    [_title setContentHuggingPriority:NSLayoutPriorityDefaultLow - 1 forOrientation:NSLayoutConstraintOrientationHorizontal];
    _notes = [self field:@"Ghi chú"];
    _add = [NSButton buttonWithTitle:@"Thêm" target:self action:@selector(addEvent:)];
    _add.controlSize = NSControlSizeSmall;
    _hint = [NSTextField labelWithString:@""];
    _hint.font = [NSFont systemFontOfSize:11];
    _hint.textColor = NSColor.secondaryLabelColor;
    _hint.hidden = YES;
    NSStackView *row = [NSStackView stackViewWithViews:@[_time, _title, _add]];
    row.spacing = 6;
    _detail = [LoopEventDetail new];
    _detail.orientation = NSUserInterfaceLayoutOrientationVertical;
    _detail.alignment = NSLayoutAttributeLeading;
    _detail.spacing = 6;
    _detail.edgeInsets = NSEdgeInsetsMake(PopoverPadding, PopoverPadding, PopoverPadding, PopoverPadding);
    for (NSView *view in @[_list, row, _notes, _hint]) [_detail addArrangedSubview:view];
    CGFloat width = PopoverWidth - 2 * PopoverPadding;
    [NSLayoutConstraint activateConstraints:@[
        [_list.widthAnchor constraintEqualToConstant:width],
        [row.widthAnchor constraintEqualToConstant:width],
        [_notes.widthAnchor constraintEqualToConstant:width],
    ]];
    NSViewController *controller = [NSViewController new];
    controller.view = _detail;
    _popover.contentViewController = controller;
}

- (NSTextField *)field:(NSString *)placeholder {
    NSTextField *field = [NSTextField textFieldWithString:@""];
    field.controlSize = NSControlSizeSmall;
    field.font = [NSFont systemFontOfSize:11];
    LoopStyleInput(field);
    field.placeholderString = placeholder;
    field.accessibilityLabel = placeholder;
    field.delegate = self;
    field.target = self;
    field.action = @selector(addEvent:);
    field.cell.sendsActionOnEndEditing = NO;
    [(NSTextFieldCell *)field.cell setUsesSingleLineMode:YES];
    field.lineBreakMode = NSLineBreakByClipping;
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
        return;
    }
    if (!_popover) [self buildPopover];
    if (_submitted) _submitted = @[];
    _month.selectedDay = day;
    _month.needsDisplay = YES;
    _hint.hidden = YES;
    [_notes abortEditing];
    [_title abortEditing];
    [_time abortEditing];
    NSInteger hour = [Calendar() component:NSCalendarUnitHour fromDate:NSDate.date];
    _time.stringValue = [NSString stringWithFormat:@"%02ld:00", (long)((hour + 1) % 24)];
    _title.stringValue = @"";
    _notes.stringValue = @"";
    [self rebuildList];
    [self fitPopover];
    NSRectEdge edge = NSMidX(rect) < NSMidX(_month.bounds) ? NSMinXEdge : NSMaxXEdge;
    [_popover showRelativeToRect:rect ofView:_month preferredEdge:edge];
    [_detail.window makeFirstResponder:_detail];
}

- (void)fitPopover {
    _popover.contentSize = NSMakeSize(PopoverWidth, ceil(_detail.fittingSize.height));
}

- (void)popoverDidShow:(NSNotification *)notification {
    NSWindow *window = _detail.window;
    window.level = MAX(window.level, _month.window.level + 1);
    window.initialFirstResponder = _detail;
    [window makeFirstResponder:_detail];
    [window makeKeyWindow];

    if (_popoverMonitor) return;
    NSEventMask clicks = NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown | NSEventMaskOtherMouseDown;
    __weak LoopCalendar *weakSelf = self;
    _popoverMonitor = [NSEvent addLocalMonitorForEventsMatchingMask:clicks | NSEventMaskKeyDown handler:^NSEvent *(NSEvent *event) {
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
    } else if (event.window != _detail.window) {
        // Handle clicks on the calendar before AppKit dismisses the transient popover.
        if (event.type == NSEventTypeLeftMouseDown && event.window == parent &&
            [_month handleClickAtPoint:[_month convertPoint:event.locationInWindow fromView:nil]]) return nil;
        [_popover close];
    }
    return event;
}

- (void)popoverWillClose:(NSNotification *)notification {
    [self stopMonitoringPopover];
    _month.selectedDay = nil;
    _month.needsDisplay = YES;
    if (_submitted) _submitted = @[];
}

- (void)stopMonitoringPopover {
    if (_popoverMonitor) [NSEvent removeMonitor:_popoverMonitor];
    if (_outsideMonitor) [NSEvent removeMonitor:_outsideMonitor];
    _popoverMonitor = _outsideMonitor = nil;
}

- (void)refresh:(NSArray<NSDictionary *> *)events added:(NSNumber *)added message:(NSString *)message {
    if (![_events isEqual:events]) {
        _events = [events copy];
        _month.markedDays = [NSSet setWithArray:[events valueForKey:@"date"]];
        if (_popover.isShown) {
            [self rebuildList];
            [self fitPopover];
        }
    }
    if (added && _submitted) {
        if (_submitted.count && added.boolValue) {
            // A reply can arrive while the user is already typing the next event.
            NSArray<NSTextField *> *fields = @[_title, _notes];
            for (NSUInteger i = 0; i < fields.count; i++) {
                NSTextField *field = fields[i];
                NSText *editor = field.currentEditor;
                if (![(editor.string ?: field.stringValue) isEqual:_submitted[i]]) continue;
                if (editor) editor.string = @"";
                else field.stringValue = @"";
            }
        } else if (_submitted.count) {
            _hint.stringValue = message.length ? message : @"Không lưu được sự kiện.";
            _hint.hidden = NO;
            [self fitPopover];
        }
        _submitted = nil;
        _add.enabled = YES;
    }
    _month.needsDisplay = YES;
}

- (void)rebuildList {
    NSArray *events = [_events filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"date == %@", _month.selectedDay]];
    events = [events sortedArrayUsingDescriptors:@[[NSSortDescriptor sortDescriptorWithKey:@"time" ascending:YES]]];
    NSArray *ids = [events valueForKey:@"id"];
    if ([ids isEqual:_shownIDs]) return;
    _shownIDs = ids;
    _list.hidden = !events.count;
    _list.hasVerticalScroller = events.count > 3;
    if (!events.count) {
        _list.documentView = nil;
        return;
    }
    _listHeight.constant = MIN(events.count, 3) * EventHeight;
    LoopEventList *rows = [LoopEventList new];
    rows.orientation = NSUserInterfaceLayoutOrientationVertical;
    rows.alignment = NSLayoutAttributeLeading;
    rows.spacing = 0;
    rows.autoresizingMask = NSViewWidthSizable;
    for (NSDictionary *event in events) {
        NSTextField *label = [NSTextField labelWithString:[NSString stringWithFormat:@"%@  %@", event[@"time"], event[@"title"]]];
        label.font = [NSFont monospacedDigitSystemFontOfSize:11 weight:NSFontWeightRegular];
        label.lineBreakMode = NSLineBreakByTruncatingTail;
        label.toolTip = event[@"notes"];
        [label setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
        NSButton *remove = [NSButton buttonWithImage:[NSImage imageWithSystemSymbolName:@"xmark" accessibilityDescription:nil]
                                             target:self action:@selector(deleteEvent:)];
        remove.bordered = NO;
        remove.identifier = event[@"id"];
        remove.accessibilityLabel = [@"Xoá " stringByAppendingString:event[@"title"]];
        [remove.widthAnchor constraintEqualToConstant:22].active = YES;
        NSStackView *row = [NSStackView stackViewWithViews:@[label, remove]];
        row.alignment = NSLayoutAttributeCenterY;
        [rows addArrangedSubview:row];
        [row.widthAnchor constraintEqualToAnchor:rows.widthAnchor constant:_list.hasVerticalScroller ? -10 : 0].active = YES;
        [row.heightAnchor constraintEqualToConstant:EventHeight].active = YES;
    }
    rows.frame = NSMakeRect(0, 0, PopoverWidth - 2 * PopoverPadding, events.count * EventHeight);
    _list.documentView = rows;
    [rows scrollPoint:NSZeroPoint];
}

- (void)addEvent:(id)sender {
    if (_submitted || !_month.selectedDay.length) return;
    NSString *time = _time.currentEditor.string ?: _time.stringValue;
    NSString *title = _title.currentEditor.string ?: _title.stringValue;
    NSString *notes = _notes.currentEditor.string ?: _notes.stringValue;
    NSString *hint = nil;
    if (!LoopEventDate(_month.selectedDay, time)) hint = @"Nhập giờ theo dạng HH:mm.";
    else if (![title stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length) hint = @"Nhập tên sự kiện.";
    else if (_events.count >= 200) hint = @"Chỉ lưu tối đa 200 sự kiện.";
    _hint.stringValue = hint ?: @"";
    _hint.hidden = !hint;
    [self fitPopover];
    if (hint) return;
    _submitted = @[[title copy], [notes copy]];
    _add.enabled = NO;
    _send(@{@"command": @"focusEventAdd", @"date": _month.selectedDay, @"time": time, @"title": title, @"notes": notes});
}

- (void)deleteEvent:(NSButton *)sender {
    _send(@{@"command": @"focusEventDelete", @"id": sender.identifier});
}
@end

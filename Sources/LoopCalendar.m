#import "LoopCalendar.h"
#import "LoopFocusFormat.h"

static const CGFloat HeaderHeight = 24, WeekdayHeight = 16, DayHeight = 20, EventHeight = 23;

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
@property (nonatomic, copy) void (^selectDay)(NSString *);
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
        NSBezierPath *circle = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x + column / 2 - 9, y, 18, 18)];
        if ([self.selectedDay isEqual:key]) {
            [[NSColor colorWithWhite:1 alpha:0.2] setFill];
            [circle fill];
        }
        if ([todayKey isEqual:key]) {
            [NSColor.secondaryLabelColor setStroke];
            [circle stroke];
        }
        [[NSString stringWithFormat:@"%ld", (long)day] drawInRect:NSMakeRect(x, y + 1, column, DayHeight - 1)
                                                   withAttributes:normal];
        if ([self.markedDays containsObject:key]) {
            [NSColor.secondaryLabelColor setFill];
            [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x + column / 2 - 1.5, y + 15, 3, 3)] fill];
        }
    }
}

- (void)mouseDown:(NSEvent *)event {
    NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
    CGFloat width = NSWidth(self.bounds);
    if (point.y < HeaderHeight) {
        NSInteger step = point.x < 32 ? -1 : (point.x >= width - 32 ? 1 : 0);
        if (!step) return;
        self.month = [Calendar() dateByAddingUnit:NSCalendarUnitMonth value:step toDate:self.month options:0];
        self.selectDay(@"");
        self.needsDisplay = YES;
    } else if (point.y >= HeaderHeight + WeekdayHeight) {
        NSInteger row = (NSInteger)((point.y - HeaderHeight - WeekdayHeight) / DayHeight);
        NSInteger column = (NSInteger)(point.x * 7 / width);
        NSInteger day = row * 7 + column - self.firstColumn + 1;
        if (column < 0 || column >= 7 || day < 1 || day > (NSInteger)self.dayCount) return;
        NSDateComponents *month = [Calendar() components:NSCalendarUnitYear | NSCalendarUnitMonth fromDate:self.month];
        NSString *key = DateKey(month, day);
        self.selectDay([key isEqual:self.selectedDay] ? @"" : key);
    }
}
@end

@interface LoopEventList : NSStackView
@end

@implementation LoopEventList
- (BOOL)isFlipped { return YES; }
@end

@implementation LoopCalendar {
    LoopMonthView *_month;
    NSStackView *_detail;
    NSScrollView *_list;
    NSLayoutConstraint *_listHeight;
    NSTextField *_time, *_title, *_notes, *_hint;
    NSButton *_add;
    NSArray<NSDictionary *> *_events;
    NSArray<NSString *> *_shownIDs;
    NSArray<NSString *> *_submitted;
    void (^_send)(NSDictionary *);
    void (^_resize)(void);
}

- (instancetype)initWithSend:(void (^)(NSDictionary *))send resize:(void (^)(void))resize {
    self = [super initWithFrame:NSZeroRect];
    if (!self) return nil;
    _send = [send copy];
    _resize = [resize copy];
    _events = @[];
    self.orientation = NSUserInterfaceLayoutOrientationVertical;
    self.alignment = NSLayoutAttributeLeading;
    self.spacing = 4;

    _month = [LoopMonthView new];
    NSDate *firstDay;
    [Calendar() rangeOfUnit:NSCalendarUnitMonth startDate:&firstDay interval:NULL forDate:NSDate.date];
    _month.month = firstDay;
    _month.accessibilityLabel = @"Lịch tháng";
    __weak LoopCalendar *weakSelf = self;
    _month.selectDay = ^(NSString *day) { [weakSelf select:day]; };

    _list = [NSScrollView new];
    _list.drawsBackground = NO;
    _list.hasVerticalScroller = YES;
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
    _detail = [NSStackView stackViewWithViews:@[_list, row, _notes, _hint]];
    _detail.orientation = NSUserInterfaceLayoutOrientationVertical;
    _detail.alignment = NSLayoutAttributeLeading;
    _detail.spacing = 4;
    _detail.hidden = YES;
    [self addArrangedSubview:_month];
    [self addArrangedSubview:_detail];
    [NSLayoutConstraint activateConstraints:@[
        [_month.widthAnchor constraintEqualToAnchor:self.widthAnchor],
        [_month.heightAnchor constraintEqualToConstant:HeaderHeight + WeekdayHeight + 6 * DayHeight],
        [_detail.widthAnchor constraintEqualToAnchor:self.widthAnchor],
        [_list.widthAnchor constraintEqualToAnchor:_detail.widthAnchor],
        [row.widthAnchor constraintEqualToAnchor:_detail.widthAnchor],
        [_notes.widthAnchor constraintEqualToAnchor:_detail.widthAnchor],
    ]];
    return self;
}

- (NSTextField *)field:(NSString *)placeholder {
    NSTextField *field = [NSTextField textFieldWithString:@""];
    field.controlSize = NSControlSizeSmall;
    field.font = [NSFont systemFontOfSize:11];
    field.placeholderString = placeholder;
    field.accessibilityLabel = placeholder;
    field.target = self;
    field.action = @selector(addEvent:);
    field.cell.sendsActionOnEndEditing = NO;
    [(NSTextFieldCell *)field.cell setUsesSingleLineMode:YES];
    field.lineBreakMode = NSLineBreakByClipping;
    [field setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    return field;
}

- (void)select:(NSString *)day {
    if ([_month.selectedDay isEqual:day]) return;
    _month.selectedDay = day;
    _month.needsDisplay = YES;
    _detail.hidden = !day.length;
    _hint.hidden = YES;
    if (day.length) {
        [_notes abortEditing];
        [_title abortEditing];
        [_time abortEditing];
        NSInteger hour = [Calendar() component:NSCalendarUnitHour fromDate:NSDate.date];
        _time.stringValue = [NSString stringWithFormat:@"%02ld:00", (long)((hour + 1) % 24)];
        _title.stringValue = @"";
        _notes.stringValue = @"";
        [self rebuildList];
    }
    _resize();
}

- (void)refresh:(NSArray<NSDictionary *> *)events added:(NSNumber *)added {
    if (![_events isEqual:events]) {
        _events = [events copy];
        _month.markedDays = [NSSet setWithArray:[events valueForKey:@"date"]];
        if (_month.selectedDay.length) [self rebuildList];
    }
    if (added && _submitted) {
        if (added.boolValue && [_month.selectedDay isEqual:_submitted[0]]) {
            // A reply can arrive while the user is already typing the next event.
            if ([(_title.currentEditor.string ?: _title.stringValue) isEqual:_submitted[1]]) {
                [_title abortEditing];
                _title.stringValue = @"";
            }
            if ([(_notes.currentEditor.string ?: _notes.stringValue) isEqual:_submitted[2]]) {
                [_notes abortEditing];
                _notes.stringValue = @"";
            }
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
        [row.widthAnchor constraintEqualToAnchor:rows.widthAnchor constant:-10].active = YES;
        [row.heightAnchor constraintEqualToConstant:EventHeight].active = YES;
    }
    rows.frame = NSMakeRect(0, 0, NSWidth(self.bounds), events.count * EventHeight);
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
    _resize();
    if (hint) return;
    _submitted = @[_month.selectedDay, title, notes];
    _add.enabled = NO;
    _send(@{@"command": @"focusEventAdd", @"date": _month.selectedDay, @"time": time, @"title": title, @"notes": notes});
}

- (void)deleteEvent:(NSButton *)sender {
    _send(@{@"command": @"focusEventDelete", @"id": sender.identifier});
}
@end

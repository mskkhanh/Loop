#import "LoopCalendar.h"
#import "LoopFocusFormat.h"
#import "LoopLayout.h"

enum {
    HeaderHeight = 18, DayHeight = 27, WeekColumnWidth = 48, WeekRows = 6,
    WeekGridBottom = HeaderHeight + WeekRows * DayHeight,
};
static const NSCalendarUnit DateUnits = NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay;
static const CGFloat PopoverWidth = 270, PopoverPadding = 12, RowHeight = 26;
static const NSUInteger VisibleEvents = 6;
// The letters under a day: S from MorningHour, C from AfternoonHour, T from EveningHour until morning.
static const NSInteger MorningHour = 5, AfternoonHour = 12, EveningHour = 18;
static const NSUInteger PeriodLetters = 5;
// Time the pointer may spend between a day and its list before a hovered list closes.
static const NSTimeInterval HoverCloseDelay = 0.15;

static NSCalendar *Calendar(void) {
    NSCalendar *calendar = [NSCalendar calendarWithIdentifier:NSCalendarIdentifierISO8601];
    calendar.timeZone = NSTimeZone.localTimeZone;
    return calendar;
}

static NSString *DateKey(NSDateComponents *day) {
    return [NSString stringWithFormat:@"%04ld-%02ld-%02ld", (long)day.year, (long)day.month, (long)day.day];
}

static NSDate *FirstWeekOfMonth(NSCalendar *calendar, NSDate *date) {
    NSDate *firstDay, *firstWeek;
    [calendar rangeOfUnit:NSCalendarUnitMonth startDate:&firstDay interval:NULL forDate:date];
    [calendar rangeOfUnit:NSCalendarUnitWeekOfYear startDate:&firstWeek interval:NULL forDate:firstDay];
    return firstWeek;
}

// "S S C" for a day's events in time order.
static NSString *PeriodMarks(NSArray<NSString *> *times) {
    NSMutableArray<NSString *> *letters = [NSMutableArray array];
    for (NSString *time in [times sortedArrayUsingSelector:@selector(compare:)]) {
        NSInteger hour = time.integerValue;
        [letters addObject:hour >= MorningHour && hour < AfternoonHour ? @"S" :
            hour >= AfternoonHour && hour < EveningHour ? @"C" : @"T"];
    }
    if (letters.count > PeriodLetters) {
        [letters removeObjectsInRange:NSMakeRange(PeriodLetters - 1, letters.count - PeriodLetters + 1)];
        [letters addObject:@"+"];
    }
    return [letters componentsJoinedByString:@" "];
}

@interface LoopCalendarButton : NSButton
@end

@implementation LoopCalendarButton
// Mouse only, so showing a popover never moves the keyboard to a button.
- (BOOL)acceptsFirstResponder { return NO; }
- (BOOL)canBecomeKeyView { return NO; }
// A hovered list is not the key window: the first click must still press the button.
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (NSEdgeInsets)alignmentRectInsets { return NSEdgeInsetsZero; }
- (void)mouseEntered:(NSEvent *)event { self.contentTintColor = NSColor.labelColor; }
- (void)mouseExited:(NSEvent *)event { self.contentTintColor = NSColor.tertiaryLabelColor; }
@end

static LoopCalendarButton *CalendarAction(NSString *symbol, NSString *label, CGFloat size, id target, SEL action) {
    NSImageSymbolConfiguration *configuration = [NSImageSymbolConfiguration configurationWithPointSize:size
        weight:NSFontWeightRegular scale:NSImageSymbolScaleMedium];
    NSImage *image = [[NSImage imageWithSystemSymbolName:symbol accessibilityDescription:label]
        imageWithSymbolConfiguration:configuration];
    LoopCalendarButton *button = [LoopCalendarButton buttonWithImage:image target:target action:action];
    button.bordered = NO;
    button.accessibilityLabel = label;
    button.contentTintColor = NSColor.tertiaryLabelColor;
    [button addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited | NSTrackingInVisibleRect | NSTrackingActiveAlways owner:button userInfo:nil]];
    return button;
}

@interface LoopWeekView : NSView
@property (nonatomic, copy) NSString *selectedDay;
@property (nonatomic, copy) NSDictionary<NSString *, NSString *> *marks;
@property (nonatomic, copy) void (^selectDay)(NSString *, NSRect, BOOL);
@property (nonatomic, copy) void (^hoverDay)(NSString *, NSRect);
- (void)resetWeeks;
- (BOOL)handleClick:(NSEvent *)event;
@end

@implementation LoopWeekView {
    NSDate *_firstWeek, *_openingWeek;
    CGFloat _scrollDelta;
    NSTimeInterval _lastScroll, _lastWeekScroll;
    BOOL _scrolledWeek;
}

- (instancetype)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _firstWeek = _openingWeek = FirstWeekOfMonth(Calendar(), NSDate.date);
        [self addToolTipRect:NSMakeRect(0, 0, WeekColumnWidth, HeaderHeight) owner:@"Về tháng này" userData:NULL];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(dayChanged:)
            name:NSCalendarDayChangedNotification object:nil];
        [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
            options:NSTrackingMouseEnteredAndExited | NSTrackingMouseMoved | NSTrackingInVisibleRect | NSTrackingActiveAlways
            owner:self userInfo:nil]];
    }
    return self;
}

- (void)dayChanged:(NSNotification *)notification { self.needsDisplay = YES; }
- (BOOL)isFlipped { return YES; }
- (void)resetCursorRects { [self addCursorRect:NSMakeRect(0, 0, WeekColumnWidth, HeaderHeight) cursor:NSCursor.pointingHandCursor]; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (BOOL)mouseDownCanMoveWindow { return NO; }

- (CGFloat)dayColumnWidth { return (NSWidth(self.bounds) - WeekColumnWidth) / 7; }

- (void)drawRect:(NSRect)dirtyRect {
    NSCalendar *calendar = Calendar();
    // The third row's Thursday determines the heading.
    NSDate *thursday = [calendar dateByAddingUnit:NSCalendarUnitDay value:2 * 7 + 3 toDate:_firstWeek options:0];
    NSDateComponents *month = [calendar components:DateUnits fromDate:thursday];
    NSString *todayKey = DateKey([calendar components:DateUnits fromDate:NSDate.date]);
    NSMutableParagraphStyle *center = [NSMutableParagraphStyle new];
    center.alignment = NSTextAlignmentCenter;
    NSDictionary *normal = @{NSFontAttributeName: [NSFont monospacedDigitSystemFontOfSize:LoopNoteSize weight:NSFontWeightRegular],
                             NSForegroundColorAttributeName: NSColor.labelColor, NSParagraphStyleAttributeName: center};
    NSMutableDictionary *current = [normal mutableCopy];
    NSColor *todayColor = LoopAccentColor();
    current[NSForegroundColorAttributeName] = todayColor;
    NSMutableDictionary *adjacent = [normal mutableCopy];
    adjacent[NSForegroundColorAttributeName] = NSColor.tertiaryLabelColor;
    NSDictionary *muted = @{NSFontAttributeName: [NSFont systemFontOfSize:10],
                            NSForegroundColorAttributeName: NSColor.secondaryLabelColor, NSParagraphStyleAttributeName: center};
    NSMutableDictionary *weekNumber = [muted mutableCopy];
    weekNumber[NSForegroundColorAttributeName] = NSColor.tertiaryLabelColor;
    CGFloat columnWidth = self.dayColumnWidth;
    // The month shown, in place of a title row. A click on it goes back to this month.
    NSMutableDictionary *monthStyle = [muted mutableCopy];
    monthStyle[NSForegroundColorAttributeName] = NSColor.labelColor;
    [[NSString stringWithFormat:@"%02ld/%02ld", (long)month.month, (long)(month.year % 100)]
        drawInRect:NSMakeRect(0, 2, WeekColumnWidth, HeaderHeight - 2) withAttributes:monthStyle];
    NSArray<NSString *> *weekdays = @[@"T2", @"T3", @"T4", @"T5", @"T6", @"T7", @"CN"];
    for (NSInteger column = 0; column < 7; column++) {
        CGFloat x = WeekColumnWidth + column * columnWidth;
        [weekdays[column] drawInRect:NSMakeRect(x, 2, columnWidth, HeaderHeight - 2) withAttributes:muted];
    }
    for (NSInteger row = 0; row < WeekRows; row++) {
        CGFloat y = HeaderHeight + row * DayHeight;
        NSDate *monday = [calendar dateByAddingUnit:NSCalendarUnitDay value:row * 7 toDate:_firstWeek options:0];
        NSInteger week = [calendar component:NSCalendarUnitWeekOfYear fromDate:monday];
        [@(week).stringValue drawInRect:NSMakeRect(0, y + 6, WeekColumnWidth, 15) withAttributes:weekNumber];
        for (NSInteger column = 0; column < 7; column++) {
            CGFloat x = WeekColumnWidth + column * columnWidth, midX = x + columnWidth / 2;
            NSDate *date = [calendar dateByAddingUnit:NSCalendarUnitDay value:row * 7 + column toDate:_firstWeek options:0];
            NSDateComponents *day = [calendar components:DateUnits fromDate:date];
            NSString *key = DateKey(day);
            BOOL isToday = [todayKey isEqual:key], inMonth = day.month == month.month && day.year == month.year;
            if ([self.selectedDay isEqual:key]) {
                [[NSColor colorWithWhite:1 alpha:0.1] setFill];
                [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(midX - 11, y + 2, 22, 22)] fill];
            }
            NSDictionary *style = isToday ? current : (inMonth ? normal : adjacent);
            [@(day.day).stringValue drawInRect:NSMakeRect(x, y + 5, columnWidth, 15) withAttributes:style];
            [self.marks[key] drawInRect:NSMakeRect(x, y + 18, columnWidth, 10) withAttributes:
                @{NSFontAttributeName: [NSFont systemFontOfSize:8 weight:NSFontWeightMedium], NSParagraphStyleAttributeName: center,
                  NSForegroundColorAttributeName: isToday ? todayColor : NSColor.secondaryLabelColor}];
        }
    }
}

- (void)mouseDown:(NSEvent *)event {
    [self handleClick:event];
}

- (void)rightMouseDown:(NSEvent *)event {
    if (![self handleClick:event]) [super rightMouseDown:event];
}

- (void)showFirstWeek:(NSDate *)week {
    if ([_firstWeek isEqual:week]) return;
    _firstWeek = week;
    self.selectDay(@"", NSZeroRect, NO);
    self.needsDisplay = YES;
}

- (void)resetWeeks {
    _openingWeek = FirstWeekOfMonth(Calendar(), NSDate.date);
    [self showFirstWeek:_openingWeek];
}

- (void)shiftWeek:(NSInteger)step {
    NSCalendar *calendar = Calendar();
    NSDate *week = [calendar dateByAddingUnit:NSCalendarUnitDay value:step * 7 toDate:_firstWeek options:0];
    [self showFirstWeek:[calendar startOfDayForDate:week]];
}

- (void)scrollWheel:(NSEvent *)event {
    if (event.momentumPhase != NSEventPhaseNone) return;
    const NSTimeInterval delay = 0.15;
    NSEventPhase phase = event.phase;
    BOOL boundary = (phase & (NSEventPhaseMayBegin | NSEventPhaseEnded | NSEventPhaseCancelled)) != 0;
    BOOL newBurst = phase == NSEventPhaseNone && event.timestamp - _lastScroll >= delay;
    if (boundary || phase == NSEventPhaseBegan || newBurst) {
        _scrolledWeek = NO;
        _scrollDelta = 0;
    }
    if (boundary) return;
    _lastScroll = event.timestamp;
    BOOL gesture = event.hasPreciseScrollingDeltas || phase != NSEventPhaseNone;
    if (gesture && _scrolledWeek) return;

    CGFloat delta = event.scrollingDeltaY;
    if (!delta) return;
    if (event.hasPreciseScrollingDeltas) {
        _scrollDelta += delta;
        if (fabs(_scrollDelta) < 12) return;
        delta = _scrollDelta;
    }
    if (event.timestamp - _lastWeekScroll < delay) return;
    _scrollDelta = 0;
    _scrolledWeek = gesture;
    _lastWeekScroll = event.timestamp;
    [self shiftWeek:delta < 0 ? 1 : -1];
}

- (BOOL)handleClick:(NSEvent *)event {
    if (event.type != NSEventTypeLeftMouseDown && event.type != NSEventTypeRightMouseDown) return NO;
    NSPoint point = [self convertPoint:event.locationInWindow fromView:nil];
    if (!NSPointInRect(point, self.visibleRect)) return NO;
    BOOL addEvent = event.type == NSEventTypeRightMouseDown || (event.modifierFlags & NSEventModifierFlagControl) != 0;
    NSRect rect;
    NSString *day = [self dayAtPoint:point rect:&rect];
    if (day) {
        self.selectDay(day, rect, addEvent);
        return YES;
    }
    if (!addEvent && point.x < WeekColumnWidth && point.y < HeaderHeight) {
        [self showFirstWeek:_openingWeek];
        return YES;
    }
    return NO;
}

// The day under a point, with the rectangle its popover points at.
- (nullable NSString *)dayAtPoint:(NSPoint)point rect:(NSRect *)rect {
    if (!NSPointInRect(point, self.visibleRect) || point.x < WeekColumnWidth ||
        point.y < HeaderHeight || point.y >= WeekGridBottom) return nil;
    CGFloat columnWidth = self.dayColumnWidth;
    NSInteger row = (NSInteger)((point.y - HeaderHeight) / DayHeight);
    NSInteger column = (NSInteger)((point.x - WeekColumnWidth) / columnWidth);
    NSCalendar *calendar = Calendar();
    NSDate *date = [calendar dateByAddingUnit:NSCalendarUnitDay value:row * 7 + column toDate:_firstWeek options:0];
    NSRect cell = NSMakeRect(WeekColumnWidth + column * columnWidth, HeaderHeight + row * DayHeight,
                             columnWidth, DayHeight);
    *rect = NSInsetRect(cell, MAX(0, (columnWidth - 24) / 2), 2);
    return DateKey([calendar components:DateUnits fromDate:date]);
}

- (void)hoverAtPoint:(NSPoint)point {
    NSRect rect;
    NSString *day = [self dayAtPoint:point rect:&rect];
    if (day) self.hoverDay(day, rect);
}

- (void)pointerMoved:(NSEvent *)event {
    // Another window, such as the popover or the music list, may cover this part of the calendar.
    if ([NSWindow windowNumberAtPoint:NSEvent.mouseLocation belowWindowWithWindowNumber:0] != self.window.windowNumber) return;
    [self hoverAtPoint:[self convertPoint:event.locationInWindow fromView:nil]];
}

- (void)mouseEntered:(NSEvent *)event { [self pointerMoved:event]; }
- (void)mouseMoved:(NSEvent *)event { [self pointerMoved:event]; }
@end

// Two digits of the time. A click selects them, so typing replaces the whole number.
@interface LoopDigitField : LoopTaskField
@end

@implementation LoopDigitField
- (void)mouseDown:(NSEvent *)event {
    [super mouseDown:event];
    [self.currentEditor selectAll:nil];
}
@end

// The save button can be reached with Tab; Enter or Space then presses it.
@interface LoopSaveButton : LoopCalendarButton
@property (nonatomic, copy) void (^tab)(BOOL backwards);
@end

@implementation LoopSaveButton
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)becomeFirstResponder {
    self.layer.borderColor = LoopAccentColor().CGColor;
    return YES;
}
- (BOOL)resignFirstResponder {
    LoopSetOutlineActive(self, NO);
    return YES;
}
- (void)keyDown:(NSEvent *)event {
    if (event.keyCode == 36 || event.keyCode == 76 || event.keyCode == 49) [self performClick:nil];
    else if (event.keyCode == 48) self.tab((event.modifierFlags & NSEventModifierFlagShift) != 0);
    else [super keyDown:event];
}
@end

@interface LoopEventList : NSView
@end

@implementation LoopEventList
- (BOOL)isFlipped { return YES; }
@end

@interface LoopEventDetail : NSView
@property (nonatomic, copy) void (^pointerMoved)(void);
// NSPopover focuses its content when shown; a hovered list must leave the task field alone.
@property (nonatomic) BOOL focusable;
@end

@implementation LoopEventDetail
- (BOOL)acceptsFirstResponder { return self.focusable; }
- (void)mouseEntered:(NSEvent *)event { self.pointerMoved(); }
- (void)mouseMoved:(NSEvent *)event { self.pointerMoved(); }
- (void)mouseExited:(NSEvent *)event { self.pointerMoved(); }
@end

static NSStackView *EventPage(NSArray<NSView *> *views) {
    NSStackView *page = [NSStackView stackViewWithViews:views];
    page.orientation = NSUserInterfaceLayoutOrientationVertical;
    page.alignment = NSLayoutAttributeLeading;
    page.spacing = 6;
    return page;
}

@interface LoopEventRow : NSView
@property (nonatomic, copy, readonly) NSString *notes;
- (instancetype)initWithEvent:(NSDictionary *)event width:(CGFloat)width target:(id)target;
- (void)setHovered:(BOOL)hovered;
@end

@implementation LoopEventRow {
    NSButton *_edit, *_remove;
}

- (instancetype)initWithEvent:(NSDictionary *)event width:(CGFloat)width target:(id)target {
    self = [super initWithFrame:NSMakeRect(0, 0, width, RowHeight)];
    if (!self) return nil;

    const CGFloat titleX = 42, buttonWidth = 18, gap = 6;
    CGFloat editX = width - 2 * buttonWidth - gap;
    NSTextField *time = LoopLabel(event[@"time"], LoopNoteSize, NSColor.secondaryLabelColor);
    time.font = [NSFont monospacedDigitSystemFontOfSize:LoopNoteSize weight:NSFontWeightRegular];
    time.frame = NSMakeRect(0, 5, titleX, 16);
    [self addSubview:time];

    NSTextField *title = LoopLabel(event[@"title"], LoopLabelSize, NSColor.labelColor);
    title.lineBreakMode = NSLineBreakByTruncatingTail;
    title.maximumNumberOfLines = 1;
    title.frame = NSMakeRect(titleX, 5, editX - gap - titleX, 16);
    [self addSubview:title];
    _notes = [event[@"notes"] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];

    _edit = CalendarAction(@"pencil", [@"Sửa " stringByAppendingString:event[@"title"]], 11, target, @selector(editEvent:));
    _remove = CalendarAction(@"xmark", [@"Xoá " stringByAppendingString:event[@"title"]], 11, target, @selector(deleteEvent:));
    _edit.identifier = _remove.identifier = event[@"id"];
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
    LoopWeekView *_month;
    NSPopover *_popover;
    id _popoverMonitor, _outsideMonitor;
    LoopEventDetail *_detail;
    NSStackView *_listPage, *_form;
    NSScrollView *_list;
    LoopEventList *_document;
    NSLayoutConstraint *_listHeight, *_detailWidth, *_detailHeight;
    NSTextField *_hour, *_minute, *_title, *_hint;
    NSButton *_back, *_save;
    NSArray<NSDictionary *> *_events, *_shownEvents;
    NSArray<LoopEventRow *> *_rows;
    LoopEventRow *_hoveredRow;
    NSPanel *_notesPanel;
    NSTextField *_notesLabel;
    NSPoint _pointer;
    NSString *_editingID;
    // A clicked popover stays; a hovered one follows the pointer.
    BOOL _pinned;
    NSRect _hoverCell;
    NSTimer *_hoverTimer;
    NSDate *_leftAt;
    NSArray<NSString *> *_submitted;
    BOOL _returnToListAfterSave;
    void (^_send)(NSDictionary *);
}

- (instancetype)initWithSend:(void (^)(NSDictionary *))send {
    self = [super initWithFrame:NSZeroRect];
    if (!self) return nil;
    _send = [send copy];
    _events = @[];
    self.orientation = NSUserInterfaceLayoutOrientationVertical;
    self.alignment = NSLayoutAttributeLeading;

    _month = [LoopWeekView new];
    _month.accessibilityLabel = @"Lịch";
    __weak LoopCalendar *weakSelf = self;
    _month.selectDay = ^(NSString *day, NSRect rect, BOOL addEvent) {
        [weakSelf select:day relativeTo:rect addEvent:addEvent];
    };
    _month.hoverDay = ^(NSString *day, NSRect rect) { [weakSelf hover:day relativeTo:rect]; };
    [self addArrangedSubview:_month];
    [NSLayoutConstraint activateConstraints:@[
        [_month.widthAnchor constraintEqualToAnchor:self.widthAnchor],
        [_month.heightAnchor constraintEqualToConstant:WeekGridBottom],
    ]];
    return self;
}

- (void)resetWeeks { [_month resetWeeks]; }

- (void)dealloc {
    [self stopMonitoringPopover];
}

- (BOOL)preventsPointerCloseAtPoint:(NSPoint)point {
    NSWindow *window = _detail.window;
    return (_popover.isShown && _pinned) || (window.isVisible && NSPointInRect(point, window.frame));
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
    _listPage = EventPage(@[_list]);

    _hour = [self digitField:@"hh" label:@"Giờ"];
    _minute = [self digitField:@"mm" label:@"Phút"];
    _title = [self field:@"Tên sự kiện"];
    _back = [self inputButton:@"‹" width:24 action:@selector(showList:)];
    _back.accessibilityLabel = @"Quay lại";
    LoopSaveButton *save = [LoopSaveButton buttonWithTitle:@"Lưu" target:self action:@selector(saveEvent:)];
    [self styleButton:save width:52];
    __weak LoopCalendar *calendar = self;
    save.tab = ^(BOOL backwards) { [calendar focusBesideSave:backwards]; };
    _save = save;
    _hint = LoopLabel(@"", LoopNoteSize, NSColor.secondaryLabelColor);
    _hint.hidden = YES;
    NSStackView *clock = [NSStackView stackViewWithViews:@[_hour, LoopLabel(@":", LoopLabelSize, NSColor.secondaryLabelColor), _minute]];
    clock.spacing = 3;
    NSStackView *row = [NSStackView stackViewWithViews:@[_back, clock, [NSView new], _save]];
    row.spacing = 6;
    row.alignment = NSLayoutAttributeCenterY;
    _form = EventPage(@[_title, row, _hint]);
    _form.spacing = 8;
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
    _detail.layer.backgroundColor = [NSColor colorWithWhite:LoopBackgroundWhite alpha:1].CGColor;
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
    ]];
    NSViewController *controller = [NSViewController new];
    controller.view = _detail;
    _popover.contentViewController = controller;
}

- (NSButton *)inputButton:(NSString *)title width:(CGFloat)width action:(SEL)action {
    NSButton *button = [LoopCalendarButton buttonWithTitle:title target:self action:action];
    [self styleButton:button width:width];
    return button;
}

- (void)styleButton:(NSButton *)button width:(CGFloat)width {
    button.bordered = NO;
    button.font = [NSFont systemFontOfSize:LoopLabelSize];
    LoopStyleOutline(button);
    [button.widthAnchor constraintEqualToConstant:width].active = YES;
    [button.heightAnchor constraintEqualToConstant:RowHeight].active = YES;
}

- (NSTextField *)digitField:(NSString *)placeholder label:(NSString *)label {
    NSTextField *field = [self configureField:[[LoopDigitField alloc] initWithFrame:NSZeroRect] placeholder:placeholder];
    field.font = [NSFont monospacedDigitSystemFontOfSize:LoopLabelSize weight:NSFontWeightRegular];
    field.alignment = NSTextAlignmentCenter;
    field.accessibilityLabel = label;
    [field.widthAnchor constraintEqualToConstant:34].active = YES;
    return field;
}

- (NSTextField *)field:(NSString *)placeholder {
    return [self configureField:[[LoopTaskField alloc] initWithFrame:NSZeroRect] placeholder:placeholder];
}

- (NSTextField *)configureField:(NSTextField *)field placeholder:(NSString *)placeholder {
    field.controlSize = NSControlSizeSmall;
    field.font = [NSFont systemFontOfSize:LoopLabelSize];
    LoopStyleOutline(field);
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

#pragma mark Time fields

- (BOOL)isTimeField:(id)control { return control == _hour || control == _minute; }

- (void)controlTextDidChange:(NSNotification *)notification {
    NSTextView *editor = notification.userInfo[@"NSFieldEditor"];
    if (![self isTimeField:notification.object] || editor.hasMarkedText) return;
    NSMutableString *digits = [NSMutableString string];
    for (NSUInteger i = 0; i < editor.string.length && digits.length < 2; i++) {
        unichar c = [editor.string characterAtIndex:i];
        if (c >= '0' && c <= '9') [digits appendFormat:@"%C", c];
    }
    if (![digits isEqualToString:editor.string]) editor.string = digits;
}

// "8" reads as 08; minutes left empty read as 00.
- (void)controlTextDidEndEditing:(NSNotification *)notification {
    NSTextField *field = notification.object;
    if (![self isTimeField:field]) return;
    if (field.stringValue.length == 1) field.stringValue = [@"0" stringByAppendingString:field.stringValue];
    else if (!field.stringValue.length && field == _minute) field.stringValue = @"00";
}

- (BOOL)control:(NSControl *)control textView:(NSTextView *)textView doCommandBySelector:(SEL)command {
    BOOL forwards = command == @selector(insertTab:);
    if (forwards || command == @selector(insertBacktab:)) {
        NSArray<NSView *> *order = @[_title, _hour, _minute, _save];
        NSUInteger index = [order indexOfObject:control];
        if (index == NSNotFound) return NO;
        [control.window makeFirstResponder:order[(index + (forwards ? 1 : order.count - 1)) % order.count]];
        return YES;
    }
    NSInteger step = command == @selector(moveUp:) ? 1 : command == @selector(moveDown:) ? -1 : 0;
    if (!step || ![self isTimeField:control]) return NO;
    NSInteger count = control == _hour ? 24 : 60;
    textView.string = [NSString stringWithFormat:@"%02ld", (long)((textView.string.integerValue + step + count) % count)];
    [textView selectAll:nil];
    return YES;
}

- (void)focusBesideSave:(BOOL)backwards {
    [_save.window makeFirstResponder:backwards ? _minute : _title];
}

- (void)select:(NSString *)day relativeTo:(NSRect)rect addEvent:(BOOL)addEvent {
    // Clicking the day whose list is only hovered keeps it open; clicking it again closes it.
    BOOL sameDay = [_month.selectedDay isEqual:day];
    if (!day.length || (!addEvent && _pinned && sameDay)) {
        [_popover close];
        return;
    }
    _pinned = YES;
    if (!addEvent && sameDay && _popover.isShown) {
        [self pinPopover];
        return;
    }
    [self showDay:day relativeTo:rect addEvent:addEvent];
}

- (void)hover:(NSString *)day relativeTo:(NSRect)rect {
    if (!_month.marks[day] || (_popover.isShown && (_pinned || [_month.selectedDay isEqual:day]))) return;
    _pinned = NO;
    CGFloat columnWidth = _month.dayColumnWidth;
    _hoverCell = [_month.window convertRectToScreen:[_month convertRect:NSInsetRect(rect, -(columnWidth - NSWidth(rect)) / 2, -2)
                                                              toView:nil]];
    _leftAt = nil;
    [self showDay:day relativeTo:rect addEvent:NO];
    if (_hoverTimer) return;
    __weak LoopCalendar *weakSelf = self;
    _hoverTimer = [NSTimer scheduledTimerWithTimeInterval:0.03 repeats:YES block:^(NSTimer *timer) {
        [weakSelf checkHover:NSEvent.mouseLocation];
    }];
}

- (void)checkHover:(NSPoint)point {
    if (_pinned) return;
    if (NSPointInRect(point, _hoverCell) || NSPointInRect(point, _detail.window.frame)) {
        _leftAt = nil;
    } else if (!_leftAt) {
        _leftAt = NSDate.date;
    } else if (-_leftAt.timeIntervalSinceNow >= HoverCloseDelay) {
        [_popover close];
    }
}

- (void)showDay:(NSString *)day relativeTo:(NSRect)rect addEvent:(BOOL)addEvent {
    if (!_popover) [self buildPopover];
    _month.selectedDay = day;
    _month.needsDisplay = YES;
    // A transient popover would take clicks away from the window while it is only hovered.
    _popover.behavior = _pinned ? NSPopoverBehaviorTransient : NSPopoverBehaviorApplicationDefined;
    _detail.focusable = _pinned;
    if (!addEvent && _month.marks[day]) {
        [self showList:nil];
        [_document scrollPoint:NSZeroPoint];
    } else {
        [self showForm:nil];
    }
    NSRectEdge edge = NSMidX(rect) < NSMidX(_month.bounds) ? NSMinXEdge : NSMaxXEdge;
    BOOL shown = _popover.isShown;
    [_popover showRelativeToRect:rect ofView:_month preferredEdge:edge];
    if (shown && _pinned) [self focusPopover];
}

- (void)pinPopover {
    _pinned = YES;
    _popover.behavior = NSPopoverBehaviorTransient;
    _detail.focusable = YES;
    [self focusPopover];
}

// The app is active and the window is key before a field starts editing, so typing reaches that field.
- (void)focusPopover {
    NSWindow *window = _detail.window;
    window.initialFirstResponder = _form.hidden ? (NSView *)_detail : _title;
    if (!NSApp.isActive) [NSApp activateIgnoringOtherApps:YES];
    [window makeKeyWindow];
    [window makeFirstResponder:window.initialFirstResponder];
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
    // Hovering must not take the keyboard from the task field.
    if (_pinned) [self focusPopover];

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
        if (event.window == parent && [_month handleClick:event]) return nil;
        [_popover close];
    } else {
        NSView *view = [self viewForEvent:event];
        if (event.type == NSEventTypeLeftMouseDown && [view isKindOfClass:NSButton.class] &&
            [view.superview isKindOfClass:LoopEventRow.class]) {
            // A row's button acts here, on the press: a hovered list is not the key window, and the click
            // that would wake it never reached the button.
            [(NSButton *)view performClick:nil];
            return nil;
        }
        // Any other click in a hovered list keeps it.
        if (!_pinned) [self pinPopover];
    }
    return event;
}

- (NSView *)viewForEvent:(NSEvent *)event {
    NSView *root = _detail.window.contentView;
    return [root hitTest:[root.superview convertPoint:event.locationInWindow fromView:nil]];
}

- (void)closePopover {
    [_popover close];
}

- (void)popoverWillClose:(NSNotification *)notification {
    [self stopMonitoringPopover];
    [_hoverTimer invalidate];
    _hoverTimer = nil;
    _pinned = NO;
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
        NSMutableDictionary<NSString *, NSMutableArray<NSString *> *> *times = [NSMutableDictionary dictionary];
        for (NSDictionary *event in events) {
            if (!times[event[@"date"]]) times[event[@"date"]] = [NSMutableArray array];
            [times[event[@"date"]] addObject:event[@"time"]];
        }
        NSMutableDictionary<NSString *, NSString *> *marks = [NSMutableDictionary dictionary];
        for (NSString *day in times) marks[day] = PeriodMarks(times[day]);
        _month.marks = marks;
        _month.needsDisplay = YES;
        if (_popover.isShown) {
            BOOL hasEvents = _month.marks[_month.selectedDay] != nil;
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
            if (_returnToListAfterSave) [self showList:nil];
            else [_popover close];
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
        surface.layer.cornerRadius = LoopCornerRadius;
        _notesPanel.contentView = surface;
        _notesLabel = [NSTextField wrappingLabelWithString:@""];
        _notesLabel.font = [NSFont systemFontOfSize:LoopNoteSize];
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

- (void)editEvent:(NSButton *)sender {
    for (NSDictionary *event in _shownEvents) {
        if (![event[@"id"] isEqual:sender.identifier]) continue;
        [self pinPopover];
        [self showForm:event];
        break;
    }
}

- (void)showForm:(NSDictionary *)event {
    if (_submitted) _submitted = @[];
    [_detail.window makeFirstResponder:_detail];
    [self clearHover];
    _back.hidden = !_month.marks[_month.selectedDay];
    _editingID = event[@"id"];
    NSInteger hour = [Calendar() component:NSCalendarUnitHour fromDate:NSDate.date];
    NSArray<NSString *> *parts = [event[@"time"] componentsSeparatedByString:@":"];
    _hour.stringValue = parts.count == 2 ? parts[0] : [NSString stringWithFormat:@"%02ld", (long)((hour + 1) % 24)];
    _minute.stringValue = parts.count == 2 ? parts[1] : @"00";
    _title.stringValue = event[@"title"] ?: @"";
    _save.enabled = !_submitted;
    _hint.hidden = YES;
    _form.hidden = NO;
    _listPage.hidden = YES;
    [self fitPopover];
    [_detail.window makeFirstResponder:_title];
}

- (NSArray<NSString *> *)formValues {
    return @[((LoopTaskField *)_hour).typedText, ((LoopTaskField *)_minute).typedText,
             ((LoopTaskField *)_title).typedText];
}

- (void)showHint:(NSString *)hint {
    _hint.stringValue = hint ?: @"";
    _hint.hidden = !hint.length;
    [self fitPopover];
}

- (void)saveEvent:(id)sender {
    if (_submitted || _form.hidden || !_month.selectedDay.length) return;
    // Take what is on screen, then finish editing and keep exactly that in the fields.
    NSTextView *editor = LoopActiveFieldEditor(_detail.window);
    if (editor.hasMarkedText) [editor unmarkText];
    NSArray<NSString *> *typed = [self formValues];
    [_detail.window makeFirstResponder:_detail];
    NSString *hour = typed[0], *minute = typed[1].length ? typed[1] : @"00", *title = typed[2];
    BOOL hourValid = hour.length && hour.integerValue >= 0 && hour.integerValue <= 23;
    BOOL minuteValid = minute.integerValue >= 0 && minute.integerValue <= 59;
    if (hourValid) hour = [NSString stringWithFormat:@"%02ld", (long)hour.integerValue];
    if (minuteValid) minute = [NSString stringWithFormat:@"%02ld", (long)minute.integerValue];
    _hour.stringValue = hour;
    _minute.stringValue = minute;
    _title.stringValue = title;
    NSArray<NSString *> *values = @[hour, minute, title];
    NSString *time = [NSString stringWithFormat:@"%@:%@", hour, minute];
    NSString *hint = nil;
    NSTextField *wrong = _title;
    if (!hourValid) { hint = @"Giờ từ 00 đến 23."; wrong = _hour; }
    else if (!minuteValid) { hint = @"Phút từ 00 đến 59."; wrong = _minute; }
    else if (![title stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length) hint = @"Nhập tên sự kiện.";
    else if (!_editingID && _events.count >= 200) hint = @"Chỉ lưu tối đa 200 sự kiện.";
    [self showHint:hint];
    if (hint) {
        [_detail.window makeFirstResponder:wrong];
        return;
    }
    _submitted = values;
    _returnToListAfterSave = !_back.hidden;
    _save.enabled = NO;
    NSMutableDictionary *request = [@{@"command": _editingID ? @"focusEventUpdate" : @"focusEventAdd",
        @"date": _month.selectedDay, @"time": time, @"title": title} mutableCopy];
    if (_editingID) request[@"id"] = _editingID;
    _send(request);
}

- (void)deleteEvent:(NSButton *)sender {
    NSString *identifier = sender.identifier;
    [self pinPopover];
    _send(@{@"command": @"focusEventDelete", @"id": identifier});
}
@end

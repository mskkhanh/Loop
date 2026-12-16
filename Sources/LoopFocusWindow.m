#import "LoopFocusWindow.h"
#import "LoopCalendar.h"
#import "LoopLayout.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static const NSInteger MaxWorkMinutes = 180, MaxBreakMinutes = 60;
static const CGFloat FocusWidth = 360, PillGap = 6, VerticalPadding = 10;

// The times can be typed. These are the values in each drop-down list.
static NSArray<NSNumber *> *WorkPresets(void) { return @[@5, @10, @15, @20, @25, @30, @45, @60, @90, @120]; }
static NSArray<NSNumber *> *BreakPresets(void) { return @[@5, @10, @15]; }

// A time as hh:mm, like 05:19 or 123:45.
static NSString *FormatCompact(double seconds) {
    NSInteger minutes = (NSInteger)llround(seconds / 60);
    return [NSString stringWithFormat:@"%02ld:%02ld", (long)(minutes / 60), (long)(minutes % 60)];
}

// Bars for the last days. The last bar is today.
@interface LoopBars : NSView
@property (nonatomic, copy) NSArray<NSDictionary *> *days;
@end

@implementation LoopBars

- (void)setDays:(NSArray<NSDictionary *> *)days {
    _days = [days copy];
    self.needsDisplay = YES;
    self.accessibilityLabel = [NSString stringWithFormat:@"Thời gian tập trung %lu ngày qua", (unsigned long)days.count];
}

- (void)drawRect:(NSRect)dirtyRect {
    if (!self.days.count) return;
    const CGFloat labelHeight = 20, valueHeight = 18;
    CGFloat height = NSHeight(self.bounds) - labelHeight - valueHeight;
    CGFloat slot = NSWidth(self.bounds) / self.days.count;
    CGFloat width = MIN(36, slot - 8);
    double most = 1;
    for (NSDictionary *day in self.days) most = MAX(most, [day[@"seconds"] doubleValue]);
    NSMutableParagraphStyle *center = [NSMutableParagraphStyle new];
    center.alignment = NSTextAlignmentCenter;
    NSFont *font = [NSFont monospacedDigitSystemFontOfSize:11 weight:NSFontWeightRegular];
    NSFont *bold = [NSFont monospacedDigitSystemFontOfSize:11 weight:NSFontWeightSemibold];
    NSDictionary *small = @{NSFontAttributeName: font, NSForegroundColorAttributeName: NSColor.secondaryLabelColor,
                            NSParagraphStyleAttributeName: center};
    NSDictionary *strong = @{NSFontAttributeName: bold, NSForegroundColorAttributeName: NSColor.labelColor,
                             NSParagraphStyleAttributeName: center};
    // A faint line under the bars, so that a day with no focus time still shows its place.
    [[NSColor colorWithWhite:1 alpha:0.12] setFill];
    NSRectFillUsingOperation(NSMakeRect(0, labelHeight - 3, NSWidth(self.bounds), 1), NSCompositingOperationSourceOver);
    for (NSUInteger i = 0; i < self.days.count; i++) {
        BOOL today = i + 1 == self.days.count;
        double seconds = [self.days[i][@"seconds"] doubleValue];
        CGFloat x = i * slot + (slot - width) / 2;
        CGFloat bar = seconds > 0 ? MAX(4, (CGFloat)(seconds / most) * height) : 0;
        NSColor *color = NSColor.controlAccentColor;
        [(today ? color : [color colorWithAlphaComponent:0.45]) setFill];
        if (bar > 0) [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(x, labelHeight, width, bar) xRadius:5 yRadius:5] fill];
        [self.days[i][@"label"] drawInRect:NSMakeRect(i * slot, 0, slot, labelHeight - 4) withAttributes:today ? strong : small];
        if (seconds >= 30) {
            [FormatCompact(seconds) drawInRect:NSMakeRect(i * slot, labelHeight + bar + 2, slot, valueHeight) withAttributes:today ? strong : small];
        }
    }
}

@end

@interface LoopFocusContent : NSView
@end

@implementation LoopFocusContent
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstResponder { return YES; }
@end

// Esc and ⌘W close the window, which has no close button.
@interface LoopFocusFrame : NSWindow
@end

@implementation LoopFocusFrame
- (void)cancelOperation:(id)sender { [self close]; }

// Esc with nothing text-like focused (the window itself or a tab icon) never reaches cancelOperation:, so it comes here.
- (void)keyDown:(NSEvent *)event {
    if (event.keyCode == 53) [self cancelOperation:nil];
    else [super keyDown:event];
}

- (BOOL)performKeyEquivalent:(NSEvent *)event {
    NSEventModifierFlags modifiers = event.modifierFlags & NSEventModifierFlagDeviceIndependentFlagsMask;
    if (modifiers == NSEventModifierFlagCommand && [event.charactersIgnoringModifiers isEqual:@"w"]) {
        [self close];
        return YES;
    }
    return LoopPerformEditingKeyEquivalent(event, self) || [super performKeyEquivalent:event];
}
@end

@interface LoopFocusWindow () <NSTextFieldDelegate>
@property (nonatomic, copy) void (^send)(NSDictionary *);
@property (nonatomic, copy) NSDictionary *state;
@property (nonatomic, strong) NSStackView *content;
@property (nonatomic, strong) NSScrollView *scroll;
@property (nonatomic, strong) LoopCalendar *calendar;
@property (nonatomic) NSRect anchor;
@property (nonatomic) BOOL abovePill;
@property (nonatomic, strong) NSTextField *taskField;
@property (nonatomic, copy) NSArray<NSButton *> *tabs;
@property (nonatomic) NSInteger selectedTab;
@property (nonatomic, strong) NSStackView *settingsPanel;
@property (nonatomic, strong) NSStackView *appsPanel;
@property (nonatomic, strong) NSStackView *statsPanel;
@property (nonatomic, strong) NSTextField *workField;
@property (nonatomic) NSInteger workMinutes;
@property (nonatomic, strong) NSTextField *breakField;
@property (nonatomic) BOOL minutesMenuOpen;
@property (nonatomic, strong) NSOpenPanel *appPicker;
@property (nonatomic, strong) NSSwitch *pillTask;
@property (nonatomic, strong) NSSwitch *pillClock;
@property (nonatomic) NSInteger breakMinutes;
@property (nonatomic, strong) NSStackView *appsHolder;
@property (nonatomic, copy) NSArray *shownApps;
@property (nonatomic, strong) LoopBars *bars;
@property (nonatomic, strong) NSTextField *sessionsLine;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSTextField *> *statValues;
@property (nonatomic, strong) NSTextField *message;
@property (nonatomic) BOOL durationsShown;
@end

@implementation LoopFocusWindow

- (instancetype)initWithAnchor:(NSRect)anchor send:(void (^)(NSDictionary *))send {
    NSWindow *window = [[LoopFocusFrame alloc] initWithContentRect:NSMakeRect(0, 0, FocusWidth, 420)
        styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskFullSizeContentView
        backing:NSBackingStoreBuffered defer:NO];
    self = [super initWithWindow:window];
    if (!self) return nil;

    _send = [send copy];
    _anchor = anchor;
    _state = @{};
    _statValues = [NSMutableDictionary dictionary];
    // No title bar: the content fills the window and the window moves by its background.
    window.title = @"Pomodoro";
    window.titlebarAppearsTransparent = YES;
    window.titleVisibility = NSWindowTitleHidden;
    const NSWindowButton windowButtons[] = {NSWindowCloseButton, NSWindowMiniaturizeButton, NSWindowZoomButton};
    for (int i = 0; i < 3; i++) [window standardWindowButton:windowButtons[i]].hidden = YES;
    window.movableByWindowBackground = YES;
    window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    window.releasedWhenClosed = NO;
    window.autorecalculatesKeyViewLoop = NO;
    // Nearly black, darker than the default dark window grey.
    window.backgroundColor = [NSColor colorWithWhite:0.04 alpha:1];

    // What this period is for.
    _taskField = [[LoopTaskField alloc] initWithFrame:NSZeroRect];
    _taskField.placeholderString = @"Việc đang tập trung";
    LoopStyleInput(_taskField);
    _taskField.alignment = NSTextAlignmentCenter;
    _taskField.font = [NSFont systemFontOfSize:15];
    _taskField.delegate = self;
    _taskField.accessibilityLabel = _taskField.placeholderString;
    [_taskField.heightAnchor constraintEqualToConstant:30].active = YES;
    // Enter starts, or continues after a pause. It never pauses by accident while the timer runs.
    _taskField.target = self;
    _taskField.action = @selector(taskEntered);
    // Only Enter runs the action, not leaving the field (Tab or a click elsewhere).
    ((NSTextFieldCell *)_taskField.cell).sendsActionOnEndEditing = NO;

    // Three small icons: the times, the statistics and the blocked apps.
    // Plain icons with no frame or background: the chosen one is only brighter.
    NSArray<NSString *> *symbols = @[@"timer", @"chart.bar", @"nosign"];
    NSArray<NSString *> *tips = @[@"Thời lượng", @"Thống kê", @"App bị chặn"];
    NSImageSymbolConfiguration *configuration = [NSImageSymbolConfiguration configurationWithPointSize:15
        weight:NSFontWeightRegular scale:NSImageSymbolScaleMedium];
    NSMutableArray<NSButton *> *buttons = [NSMutableArray array];
    for (NSUInteger i = 0; i < symbols.count; i++) {
        NSImage *image = [[NSImage imageWithSystemSymbolName:symbols[i] accessibilityDescription:tips[i]]
            imageWithSymbolConfiguration:configuration];
        image.template = YES;
        NSButton *button = [NSButton buttonWithImage:image target:self action:@selector(tabClicked:)];
        button.bordered = NO;
        button.focusRingType = NSFocusRingTypeNone;
        ((NSButtonCell *)button.cell).highlightsBy = NSNoCellMask;
        button.imagePosition = NSImageOnly;
        button.tag = i;
        button.toolTip = tips[i];
        button.accessibilityLabel = tips[i];
        [button.widthAnchor constraintEqualToConstant:34].active = YES;
        [button.heightAnchor constraintEqualToConstant:26].active = YES;
        [buttons addObject:button];
    }
    _tabs = buttons;
    NSStackView *iconRow = [NSStackView stackViewWithViews:_tabs];
    iconRow.spacing = 6;
    // An empty spacer takes the width on the left, which pushes the icons to the right edge.
    NSView *spacer = [NSView new];
    [spacer setContentHuggingPriority:NSLayoutPriorityDefaultLow forOrientation:NSLayoutConstraintOrientationHorizontal];
    [iconRow setContentHuggingPriority:NSLayoutPriorityRequired forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSStackView *tabsRow = [NSStackView stackViewWithViews:@[spacer, iconRow]];
    tabsRow.orientation = NSUserInterfaceLayoutOrientationHorizontal;

    _message = [NSTextField wrappingLabelWithString:@""];
    _message.textColor = NSColor.secondaryLabelColor;
    _message.font = [NSFont systemFontOfSize:11];
    _message.preferredMaxLayoutWidth = 328;
    _message.hidden = YES;

    _settingsPanel = [self buildSettings];
    _appsPanel = [self buildApps];
    _appsPanel.hidden = YES;
    _statsPanel = [self buildStats];
    _statsPanel.hidden = YES;

    _calendar = [[LoopCalendar alloc] initWithSend:send];
    __weak LoopFocusWindow *weakSelf = self;
    _calendar.heightChanged = ^{ [weakSelf fit]; };
    _content = [NSStackView stackViewWithViews:@[tabsRow, _taskField, _calendar, _settingsPanel, _appsPanel, _statsPanel, _message]];
    _content.orientation = NSUserInterfaceLayoutOrientationVertical;
    _content.alignment = NSLayoutAttributeLeading;
    _content.spacing = 8;
    [_content setCustomSpacing:4 afterView:_calendar];
    _content.translatesAutoresizingMaskIntoConstraints = NO;
    _scroll = [[NSScrollView alloc] initWithFrame:window.contentView.bounds];
    _scroll.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    _scroll.drawsBackground = NO;
    // Use the full content bounds, including the space behind the hidden title bar.
    _scroll.automaticallyAdjustsContentInsets = NO;
    _scroll.contentInsets = NSEdgeInsetsZero;
    _scroll.scrollerStyle = NSScrollerStyleOverlay;
    _scroll.autohidesScrollers = YES;
    [window.contentView addSubview:_scroll];
    LoopFocusContent *document = [[LoopFocusContent alloc] initWithFrame:_scroll.bounds];
    _scroll.documentView = document;
    [document addSubview:_content];
    [NSLayoutConstraint activateConstraints:@[
        [_content.topAnchor constraintEqualToAnchor:document.topAnchor constant:VerticalPadding],
        [_content.leadingAnchor constraintEqualToAnchor:document.leadingAnchor constant:16],
        [_content.trailingAnchor constraintEqualToAnchor:document.trailingAnchor constant:-16],
        [_taskField.widthAnchor constraintEqualToAnchor:_content.widthAnchor],
        [_calendar.widthAnchor constraintEqualToAnchor:_content.widthAnchor],
        [_settingsPanel.widthAnchor constraintEqualToAnchor:_content.widthAnchor],
        [_appsPanel.widthAnchor constraintEqualToAnchor:_content.widthAnchor],
        [_statsPanel.widthAnchor constraintEqualToAnchor:_content.widthAnchor],
        [tabsRow.widthAnchor constraintEqualToAnchor:_content.widthAnchor],
        [_message.widthAnchor constraintEqualToAnchor:_content.widthAnchor],
    ]];

    [self selectTab:0];
    window.initialFirstResponder = document;
    [window makeFirstResponder:document];
    return self;
}

- (BOOL)containsPointer:(NSPoint)point {
    NSRect window = self.window.frame, pill = self.pillFrame;
    if (NSPointInRect(point, window) || NSPointInRect(point, pill)) return YES;
    if (NSIsEmptyRect(pill)) return NO;
    // Only bridge the shared width, whether the window is above or below the pill.
    CGFloat left = MAX(NSMinX(window), NSMinX(pill)), right = MIN(NSMaxX(window), NSMaxX(pill));
    CGFloat bottom = MIN(NSMaxY(window), NSMaxY(pill)), top = MAX(NSMinY(window), NSMinY(pill));
    return right > left && top > bottom && NSPointInRect(point, NSMakeRect(left, bottom, right - left, top - bottom));
}

- (BOOL)preventsPointerCloseAtPoint:(NSPoint)point {
    return NSEvent.pressedMouseButtons || self.appPicker || self.minutesMenuOpen || LoopActiveFieldEditor(self.window) ||
        [self.calendar preventsPointerCloseAtPoint:point];
}

#pragma mark Layout

- (NSView *)minutesInput:(NSString *)name work:(BOOL)work {
    NSTextField *field = [[LoopTaskField alloc] initWithFrame:NSZeroRect];
    field.alignment = NSTextAlignmentCenter;
    field.font = [NSFont monospacedDigitSystemFontOfSize:12 weight:NSFontWeightRegular];
    field.delegate = self;
    field.target = self;
    field.action = @selector(minutesCommitted:);
    field.cell.sendsActionOnEndEditing = YES;
    field.accessibilityLabel = name;
    if (work) _workField = field;
    else _breakField = field;

    NSImageSymbolConfiguration *configuration = [NSImageSymbolConfiguration configurationWithPointSize:8
        weight:NSFontWeightMedium scale:NSImageSymbolScaleSmall];
    NSImage *chevron = [[NSImage imageWithSystemSymbolName:@"chevron.down" accessibilityDescription:nil]
        imageWithSymbolConfiguration:configuration];
    NSButton *button = [NSButton buttonWithImage:chevron target:self action:@selector(showMinutePresets:)];
    button.bordered = NO;
    button.focusRingType = NSFocusRingTypeNone;
    button.contentTintColor = NSColor.tertiaryLabelColor;
    button.accessibilityLabel = [name stringByAppendingString:@", chọn số phút"];
    button.tag = work;

    NSStackView *input = [NSStackView stackViewWithViews:@[field, button]];
    input.spacing = 0;
    input.distribution = NSStackViewDistributionFill;
    LoopStyleInput(input);
    [NSLayoutConstraint activateConstraints:@[
        [field.widthAnchor constraintEqualToConstant:42],
        [field.heightAnchor constraintEqualToConstant:24],
        [button.widthAnchor constraintEqualToConstant:18],
        [button.heightAnchor constraintEqualToAnchor:field.heightAnchor],
    ]];
    return input;
}

- (NSStackView *)settingsRow:(NSArray<NSView *> *)left right:(NSArray<NSView *> *)right {
    NSStackView *row = [NSStackView new];
    row.distribution = NSStackViewDistributionFillEqually;
    row.spacing = 16;
    for (NSArray<NSView *> *views in @[left, right]) {
        NSStackView *column = [NSStackView stackViewWithViews:[views arrayByAddingObject:[NSView new]]];
        column.distribution = NSStackViewDistributionFill;
        column.spacing = 6;
        [row addArrangedSubview:column];
    }
    return row;
}

- (NSStackView *)buildSettings {
    NSView *work = [self minutesInput:@"Tập trung" work:YES];
    NSView *rest = [self minutesInput:@"Nghỉ" work:NO];
    _pillTask = [self pillSwitch:@"Show task"];
    _pillClock = [self pillSwitch:@"Show time"];
    NSStackView *durations = [self settingsRow:@[LoopHeading(@"Tập trung"), work]
                                        right:@[LoopHeading(@"Nghỉ"), rest]];
    NSStackView *switches = [self settingsRow:@[LoopHeading(_pillTask.accessibilityLabel), _pillTask]
                                       right:@[LoopHeading(_pillClock.accessibilityLabel), _pillClock]];
    NSStackView *panel = LoopPlainGroup(@[durations, switches]);
    panel.spacing = 6;
    return panel;
}

- (NSSwitch *)pillSwitch:(NSString *)name {
    NSSwitch *control = [NSSwitch new];
    control.controlSize = NSControlSizeMini;
    control.accessibilityLabel = name;
    control.target = self;
    control.action = @selector(pillChanged:);
    return control;
}

// The list of blocked apps. It shows only when its icon is chosen, to keep the window small.
- (NSStackView *)buildApps {
    _appsHolder = [NSStackView new];
    _appsHolder.orientation = NSUserInterfaceLayoutOrientationVertical;
    NSStackView *panel = [NSStackView stackViewWithViews:@[LoopHeading(@"App bị chặn khi tập trung"), _appsHolder]];
    panel.orientation = NSUserInterfaceLayoutOrientationVertical;
    panel.alignment = NSLayoutAttributeLeading;
    panel.spacing = 6;
    [_appsHolder.widthAnchor constraintEqualToAnchor:panel.widthAnchor].active = YES;
    return panel;
}

// One big number with a small name under it.
- (NSStackView *)statTile:(NSString *)name identifier:(NSString *)identifier {
    NSTextField *value = [NSTextField labelWithString:@"–"];
    value.font = [NSFont monospacedDigitSystemFontOfSize:14 weight:NSFontWeightMedium];
    value.textColor = NSColor.labelColor;
    value.alignment = NSTextAlignmentCenter;
    self.statValues[identifier] = value;
    NSTextField *caption = [NSTextField labelWithString:name];
    caption.font = [NSFont systemFontOfSize:11];
    caption.textColor = NSColor.secondaryLabelColor;
    caption.alignment = NSTextAlignmentCenter;
    NSStackView *tile = [NSStackView stackViewWithViews:@[value, caption]];
    tile.orientation = NSUserInterfaceLayoutOrientationVertical;
    tile.alignment = NSLayoutAttributeCenterX;
    tile.spacing = 1;
    return tile;
}

// Four big numbers in one row, then a large chart of the last seven days.
- (NSStackView *)buildStats {
    NSStackView *tiles = [NSStackView stackViewWithViews:@[
        [self statTile:@"Hôm nay" identifier:@"today"],
        [self statTile:@"7 ngày" identifier:@"week"],
        [self statTile:@"30 ngày" identifier:@"month"],
        [self statTile:@"Tất cả" identifier:@"total"],
    ]];
    tiles.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    tiles.distribution = NSStackViewDistributionFillEqually;
    tiles.spacing = 4;

    _bars = [LoopBars new];
    _bars.translatesAutoresizingMaskIntoConstraints = NO;
    [_bars.heightAnchor constraintEqualToConstant:190].active = YES;

    _sessionsLine = [NSTextField labelWithString:@""];
    _sessionsLine.font = [NSFont systemFontOfSize:11];
    _sessionsLine.textColor = NSColor.secondaryLabelColor;
    _sessionsLine.alignment = NSTextAlignmentCenter;

    NSStackView *panel = [NSStackView stackViewWithViews:@[tiles, _bars, _sessionsLine]];
    panel.orientation = NSUserInterfaceLayoutOrientationVertical;
    panel.alignment = NSLayoutAttributeLeading;
    panel.spacing = 12;
    [NSLayoutConstraint activateConstraints:@[
        [tiles.widthAnchor constraintEqualToAnchor:panel.widthAnchor],
        [_bars.widthAnchor constraintEqualToAnchor:panel.widthAnchor],
        [_sessionsLine.widthAnchor constraintEqualToAnchor:panel.widthAnchor],
    ]];
    return panel;
}

- (void)fit {
    NSWindow *window = self.window;
    NSView *document = self.scroll.documentView;
    [document layoutSubtreeIfNeeded];
    CGFloat contentHeight = ceil(self.content.fittingSize.height) + 2 * VerticalPadding;
    CGFloat chrome = NSHeight(window.frame) - NSHeight(window.contentView.frame);
    CGFloat height = contentHeight + chrome;
    NSRect frame = window.frame;
    NSScreen *screen = window.isVisible ? window.screen : nil;
    if (!screen) {
        NSPoint center = NSMakePoint(NSMidX(self.anchor), NSMidY(self.anchor));
        screen = NSScreen.screens.firstObject;
        for (NSScreen *candidate in NSScreen.screens) {
            if (!NSPointInRect(center, candidate.frame)) continue;
            screen = candidate;
            break;
        }
    }
    NSRect bounds = screen.visibleFrame;
    CGFloat edge;
    if (window.isVisible) {
        edge = self.abovePill ? NSMinY(frame) : NSMaxY(frame);
    } else {
        CGFloat top = MIN(NSMaxY(bounds), NSMinY(self.anchor) - PillGap);
        CGFloat bottom = MAX(NSMinY(bounds), NSMaxY(self.anchor) + PillGap);
        CGFloat below = top - NSMinY(bounds), above = NSMaxY(bounds) - bottom;
        self.abovePill = below < height && above > below;
        edge = self.abovePill ? bottom : top;
        frame.origin.x = round(NSMidX(self.anchor) - FocusWidth / 2);
    }
    edge = MIN(NSMaxY(bounds), MAX(NSMinY(bounds), edge));
    CGFloat room = self.abovePill ? NSMaxY(bounds) - edge : edge - NSMinY(bounds);
    height = MIN(height, MAX(1, room));
    self.scroll.hasVerticalScroller = height < contentHeight + chrome;
    frame = NSMakeRect(MIN(MAX(NSMinX(frame), NSMinX(bounds)), NSMaxX(bounds) - FocusWidth),
                       self.abovePill ? edge : edge - height, FocusWidth, height);
    if (!NSEqualRects(frame, window.frame)) [window setFrame:frame display:YES];
    [document setFrameSize:NSMakeSize(FocusWidth, contentHeight)];
}

- (void)rebuildApps:(NSArray<NSDictionary *> *)apps {
    for (NSView *view in [self.appsHolder.arrangedSubviews copy]) {
        [self.appsHolder removeArrangedSubview:view];
        [view removeFromSuperview];
    }
    NSMutableArray *rows = [NSMutableArray array];
    for (NSDictionary *app in apps) {
        NSButton *remove = [NSButton buttonWithImage:[NSImage imageWithSystemSymbolName:@"xmark.circle.fill"
            accessibilityDescription:nil] target:self action:@selector(removeApp:)];
        remove.bordered = NO;
        remove.identifier = app[@"id"];
        remove.accessibilityLabel = [@"Bỏ chặn " stringByAppendingString:app[@"name"]];
        [rows addObject:LoopRow(app[@"name"], remove, nil)];
    }
    if (!apps.count) [rows addObject:LoopRow(@"Chưa chọn app nào", [NSView new], nil)];
    NSButton *add = [NSButton buttonWithTitle:@"Chọn…" target:self action:@selector(chooseApps)];
    add.controlSize = NSControlSizeSmall;
    add.accessibilityLabel = @"Thêm app cần chặn";
    [rows addObject:LoopRow(@"Thêm app", add, nil)];
    NSStackView *group = LoopPlainGroup(rows);
    [self.appsHolder addArrangedSubview:group];
    [group.widthAnchor constraintEqualToAnchor:self.appsHolder.widthAnchor].active = YES;
}

#pragma mark State

- (void)refresh:(NSDictionary *)state {
    self.state = state;
    // The time fields belong to the user once the window is open, so they are set only the first time.
    if (!self.durationsShown) {
        self.durationsShown = YES;
        self.workMinutes = [state[@"work"] integerValue];
        self.breakMinutes = [state[@"break"] integerValue];
        [self showMinutes];
        self.taskField.stringValue = state[@"task"] ?: @"";
        self.pillTask.state = [state[@"pillTask"] boolValue] ? NSControlStateValueOn : NSControlStateValueOff;
        self.pillClock.state = [state[@"pillClock"] boolValue] ? NSControlStateValueOn : NSControlStateValueOff;
    }
    NSNumber *eventAdded = state[@"eventAdded"];
    [self.calendar refresh:state[@"events"] ?: @[] added:eventAdded message:state[@"message"]];
    NSArray *apps = state[@"apps"] ?: @[];
    // shownApps starts as nil, so an empty list is still drawn once. It holds the "Chọn…" button.
    if (![apps isEqual:self.shownApps]) {
        self.shownApps = apps;
        [self rebuildApps:apps];
    }
    NSDictionary *stats = state[@"stats"];
    NSInteger today = [stats[@"sessionsToday"] integerValue], total = [stats[@"sessions"] integerValue];
    self.statValues[@"today"].stringValue = FormatCompact([stats[@"today"] doubleValue]);
    self.statValues[@"week"].stringValue = FormatCompact([stats[@"week"] doubleValue]);
    self.statValues[@"month"].stringValue = FormatCompact([stats[@"month"] doubleValue]);
    self.statValues[@"total"].stringValue = FormatCompact([stats[@"total"] doubleValue]);
    self.sessionsLine.stringValue = [NSString stringWithFormat:@"%ld phiên hôm nay · %ld phiên tất cả", (long)today, (long)total];
    self.bars.days = stats[@"days"] ?: @[];
    NSString *message = eventAdded ? nil : state[@"message"];
    self.message.stringValue = message ?: @"";
    self.message.hidden = !message.length;
    [self fit];
}

- (void)showMinutes {
    self.workField.stringValue = @(self.workMinutes).stringValue;
    self.breakField.stringValue = @(self.breakMinutes).stringValue;
}

#pragma mark Actions

- (void)pillChanged:(NSSwitch *)sender {
    self.send(@{@"command": @"focusPill", @"task": @(self.pillTask.state == NSControlStateValueOn),
                @"clock": @(self.pillClock.state == NSControlStateValueOn)});
}

// Enter starts (or continues) the Pomodoro and closes the window. While a period already runs it only closes.
- (void)taskEntered {
    NSString *phase = self.state[@"phase"] ?: @"idle";
    if ([phase isEqual:@"idle"] || [self.state[@"paused"] boolValue]) self.send(@{@"command": @"focusToggle"});
    // A moment later, so the commands above are on their way before this helper quits with its window.
    __weak LoopFocusWindow *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.15 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [weakSelf.window close];
    });
}

- (void)showTab:(NSInteger)tab {
    if (tab >= 0 && tab < (NSInteger)self.tabs.count) [self selectTab:tab];
}

- (void)tabClicked:(NSButton *)sender {
    [self selectTab:sender.tag];
}

- (void)selectTab:(NSInteger)tab {
    self.selectedTab = tab;
    for (NSButton *button in self.tabs) {
        button.contentTintColor = button.tag == tab ? NSColor.labelColor : NSColor.tertiaryLabelColor;
    }
    self.settingsPanel.hidden = tab != 0;
    self.statsPanel.hidden = tab != 1;
    self.appsPanel.hidden = tab != 2;
    [self fit];
}

- (void)showMinutePresets:(NSButton *)sender {
    BOOL work = sender.tag != 0;
    NSTextField *field = work ? self.workField : self.breakField;
    NSInteger current = work ? self.workMinutes : self.breakMinutes;
    NSMenu *menu = [NSMenu new];
    for (NSNumber *minutes in work ? WorkPresets() : BreakPresets()) {
        NSMenuItem *item = [menu addItemWithTitle:minutes.stringValue action:@selector(chooseMinutePreset:) keyEquivalent:@""];
        item.target = self;
        item.representedObject = field;
        item.state = minutes.integerValue == current ? NSControlStateValueOn : NSControlStateValueOff;
    }
    CGFloat bottom = field.isFlipped ? NSMaxY(field.bounds) : NSMinY(field.bounds);
    self.minutesMenuOpen = YES;
    [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(NSMinX(field.bounds), bottom) inView:field];
    self.minutesMenuOpen = NO;
}

- (void)chooseMinutePreset:(NSMenuItem *)item {
    NSTextField *field = item.representedObject;
    [field abortEditing];
    field.stringValue = item.title;
    [self minutesCommitted:field];
}

// A missing positive value leaves the previous duration in place.
- (void)minutesCommitted:(NSTextField *)sender {
    BOOL work = sender == self.workField;
    NSInteger minutes = sender.stringValue.integerValue;
    if (minutes >= 1) {
        minutes = MIN(minutes, work ? MaxWorkMinutes : MaxBreakMinutes);
        if (work) self.workMinutes = minutes;
        else self.breakMinutes = minutes;
    }
    sender.stringValue = @(work ? self.workMinutes : self.breakMinutes).stringValue;
    self.send(@{@"command": @"focusMinutes", @"work": @(self.workMinutes), @"break": @(self.breakMinutes)});
}

- (void)controlTextDidChange:(NSNotification *)notification {
    if (notification.object == self.taskField) self.send(@{@"command": @"focusTask", @"task": self.taskField.stringValue});
}

- (BOOL)control:(NSControl *)control textShouldBeginEditing:(NSText *)editor {
    if ([editor isKindOfClass:NSTextView.class]) ((NSTextView *)editor).allowsUndo = YES;
    return YES;
}

// The preset menu handles Esc while tracking. Esc in an editor closes the window.
- (BOOL)control:(NSControl *)control textView:(NSTextView *)textView doCommandBySelector:(SEL)command {
    if (!self.minutesMenuOpen && command == @selector(cancelOperation:)) {
        [self.window close];
        return YES;
    }
    return NO;
}

- (void)removeApp:(NSButton *)sender {
    self.send(@{@"command": @"focusRemoveApp", @"id": sender.identifier ?: @""});
}

- (void)chooseApps {
    if (self.appPicker) return;
    NSOpenPanel *picker = NSOpenPanel.openPanel;
    self.appPicker = picker;
    picker.title = @"Chọn app cần chặn";
    picker.prompt = @"Chặn";
    picker.allowedContentTypes = @[UTTypeApplicationBundle];
    picker.directoryURL = [NSURL fileURLWithPath:@"/Applications"];
    picker.canChooseFiles = YES;
    picker.canChooseDirectories = NO;
    picker.allowsMultipleSelection = YES;
    picker.showsTagField = NO;
    // A window of its own, like the picker for adding music, which works from this helper. A sheet on the
    // floating Pomodoro window did not show up.
    picker.level = NSModalPanelWindowLevel;
    [NSApp activateIgnoringOtherApps:YES];
    __weak LoopFocusWindow *weakSelf = self;
    [picker beginWithCompletionHandler:^(NSModalResponse result) {
        LoopFocusWindow *focus = weakSelf;
        if (focus && result == NSModalResponseOK) {
            focus.send(@{@"command": @"focusAddApps", @"paths": [focus.appPicker.URLs valueForKey:@"path"]});
        }
        focus.appPicker = nil;
    }];
}

@end

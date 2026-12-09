#import "LoopFocusWindow.h"
#import "LoopLayout.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static const NSInteger MaxWorkMinutes = 180, MaxBreakMinutes = 60;

// The times can be typed. These are the values in each drop-down list.
static NSArray<NSNumber *> *WorkPresets(void) { return @[@5, @10, @15, @20, @25, @30, @45, @60, @90, @120]; }
static NSArray<NSNumber *> *BreakPresets(void) { return @[@5, @10, @15]; }

static NSString *FormatTime(double seconds) {
    NSInteger minutes = (NSInteger)llround(seconds / 60);
    if (minutes < 60) return [NSString stringWithFormat:@"%ld phút", (long)minutes];
    return [NSString stringWithFormat:@"%ld giờ %02ld phút", (long)(minutes / 60), (long)(minutes % 60)];
}

static NSString *FormatShort(double seconds) {
    NSInteger minutes = (NSInteger)llround(seconds / 60);
    return minutes < 60 ? [NSString stringWithFormat:@"%ldp", (long)minutes]
                        : [NSString stringWithFormat:@"%.1fg", minutes / 60.0];
}

static NSImage *TabIcon(NSString *symbol, NSString *name) {
    return [NSImage imageWithSystemSymbolName:symbol accessibilityDescription:name];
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
    const CGFloat labelHeight = 16, valueHeight = 14;
    CGFloat height = NSHeight(self.bounds) - labelHeight - valueHeight;
    CGFloat slot = NSWidth(self.bounds) / self.days.count;
    CGFloat width = MIN(26, slot - 10);
    double most = 1;
    for (NSDictionary *day in self.days) most = MAX(most, [day[@"seconds"] doubleValue]);
    NSMutableParagraphStyle *center = [NSMutableParagraphStyle new];
    center.alignment = NSTextAlignmentCenter;
    NSDictionary *small = @{NSFontAttributeName: [NSFont systemFontOfSize:10],
                            NSForegroundColorAttributeName: NSColor.secondaryLabelColor,
                            NSParagraphStyleAttributeName: center};
    for (NSUInteger i = 0; i < self.days.count; i++) {
        double seconds = [self.days[i][@"seconds"] doubleValue];
        CGFloat x = i * slot + (slot - width) / 2;
        CGFloat bar = seconds > 0 ? MAX(3, (CGFloat)(seconds / most) * height) : 0;
        NSColor *color = NSColor.controlAccentColor;
        [(i + 1 == self.days.count ? color : [color colorWithAlphaComponent:0.5]) setFill];
        if (bar > 0) [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(x, labelHeight, width, bar) xRadius:3 yRadius:3] fill];
        [self.days[i][@"label"] drawInRect:NSMakeRect(i * slot, 0, slot, labelHeight - 2) withAttributes:small];
        if (seconds >= 30) {
            [FormatShort(seconds) drawInRect:NSMakeRect(i * slot, labelHeight + bar + 1, slot, valueHeight) withAttributes:small];
        }
    }
}

@end

// A borderless text field draws its text at the top. This cell centres the text and the caret vertically.
@interface LoopTaskCell : NSTextFieldCell
@end

@implementation LoopTaskCell
- (NSRect)centered:(NSRect)rect {
    CGFloat height = ceil([[NSLayoutManager new] defaultLineHeightForFont:self.font ?: [NSFont systemFontOfSize:13]]);
    CGFloat extra = NSHeight(rect) - height;
    if (extra > 0) {
        rect.origin.y += floor(extra / 2);
        rect.size.height = height;
    }
    return rect;
}

- (NSRect)drawingRectForBounds:(NSRect)rect { return [self centered:[super drawingRectForBounds:rect]]; }

- (void)selectWithFrame:(NSRect)rect inView:(NSView *)view editor:(NSText *)editor delegate:(id)delegate
                  start:(NSInteger)start length:(NSInteger)length {
    [super selectWithFrame:[self centered:rect] inView:view editor:editor delegate:delegate start:start length:length];
}

- (void)editWithFrame:(NSRect)rect inView:(NSView *)view editor:(NSText *)editor delegate:(id)delegate event:(NSEvent *)event {
    [super editWithFrame:[self centered:rect] inView:view editor:editor delegate:delegate event:event];
}
@end

@interface LoopTaskField : NSTextField
@end

@implementation LoopTaskField
+ (Class)cellClass { return LoopTaskCell.class; }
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
    return [super performKeyEquivalent:event];
}
@end

@interface LoopFocusWindow () <NSComboBoxDelegate>
@property (nonatomic, copy) void (^send)(NSDictionary *);
@property (nonatomic, copy) NSDictionary *state;
@property (nonatomic, strong) NSStackView *content;
@property (nonatomic, strong) NSTextField *taskField;
@property (nonatomic, copy) NSArray<NSButton *> *tabs;
@property (nonatomic) NSInteger selectedTab;
@property (nonatomic, strong) NSStackView *settingsPanel;
@property (nonatomic, strong) NSStackView *appsPanel;
@property (nonatomic, strong) NSStackView *statsPanel;
@property (nonatomic, strong) NSComboBox *workField;
@property (nonatomic) NSInteger workMinutes;
@property (nonatomic, strong) NSComboBox *breakField;
@property (nonatomic) NSInteger breakMinutes;
@property (nonatomic, strong) NSStackView *appsHolder;
@property (nonatomic, copy) NSArray *shownApps;
@property (nonatomic, strong) LoopBars *bars;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSTextField *> *statValues;
@property (nonatomic, strong) NSTextField *message;
@property (nonatomic) BOOL durationsShown;
@end

@implementation LoopFocusWindow

- (instancetype)initWithSend:(void (^)(NSDictionary *))send {
    NSWindow *window = [[LoopFocusFrame alloc] initWithContentRect:NSMakeRect(0, 0, 360, 420)
        styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskFullSizeContentView
        backing:NSBackingStoreBuffered defer:NO];
    self = [super initWithWindow:window];
    if (!self) return nil;

    _send = [send copy];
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
    // Nearly black, darker than the default dark window grey.
    window.backgroundColor = [NSColor colorWithWhite:0.04 alpha:1];

    // What this period is for. The caret starts here, so the task can be typed as soon as the window opens.
    _taskField = [[LoopTaskField alloc] initWithFrame:NSZeroRect];
    _taskField.editable = YES;
    _taskField.selectable = YES;
    ((NSTextFieldCell *)_taskField.cell).usesSingleLineMode = YES;
    ((NSTextFieldCell *)_taskField.cell).scrollable = YES;
    _taskField.placeholderString = @"Focus task";
    _taskField.bordered = NO;
    _taskField.bezeled = NO;
    _taskField.drawsBackground = NO;
    _taskField.focusRingType = NSFocusRingTypeNone;
    _taskField.alignment = NSTextAlignmentCenter;
    _taskField.font = [NSFont systemFontOfSize:15];
    _taskField.delegate = self;
    _taskField.accessibilityLabel = @"Focus task";
    _taskField.wantsLayer = YES;
    _taskField.layer.cornerRadius = 7;
    _taskField.layer.backgroundColor = [NSColor colorWithWhite:1 alpha:0.07].CGColor;
    [_taskField.heightAnchor constraintEqualToConstant:30].active = YES;
    // Enter starts, or continues after a pause. It never pauses by accident while the timer runs.
    _taskField.target = self;
    _taskField.action = @selector(taskEntered);
    // Only Enter runs the action, not leaving the field (Tab or a click elsewhere).
    ((NSTextFieldCell *)_taskField.cell).sendsActionOnEndEditing = NO;
    NSView *top = _taskField;

    // Three small icons: the times, the statistics and the blocked apps.
    NSArray<NSImage *> *icons = @[TabIcon(@"timer", @"Thời lượng"), TabIcon(@"chart.bar.fill", @"Thống kê"),
                                  TabIcon(@"nosign", @"App bị chặn")];
    // Plain icons with no frame or background: the chosen one is only brighter.
    NSArray<NSString *> *tips = @[@"Thời lượng", @"Thống kê", @"App bị chặn"];
    NSMutableArray<NSButton *> *buttons = [NSMutableArray array];
    for (NSInteger i = 0; i < 3; i++) {
        NSButton *button = [NSButton buttonWithImage:icons[(NSUInteger)i] target:self action:@selector(tabClicked:)];
        button.bordered = NO;
        button.imagePosition = NSImageOnly;
        button.tag = i;
        button.toolTip = tips[(NSUInteger)i];
        button.accessibilityLabel = tips[(NSUInteger)i];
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

    _content = [NSStackView stackViewWithViews:@[tabsRow, top, _settingsPanel, _appsPanel, _statsPanel, _message]];
    _content.orientation = NSUserInterfaceLayoutOrientationVertical;
    _content.alignment = NSLayoutAttributeLeading;
    _content.spacing = 10;
    _content.translatesAutoresizingMaskIntoConstraints = NO;
    [window.contentView addSubview:_content];
    [NSLayoutConstraint activateConstraints:@[
        [_content.topAnchor constraintEqualToAnchor:window.contentView.topAnchor constant:14],
        [_content.leadingAnchor constraintEqualToAnchor:window.contentView.leadingAnchor constant:16],
        [_content.trailingAnchor constraintEqualToAnchor:window.contentView.trailingAnchor constant:-16],
        [top.widthAnchor constraintEqualToAnchor:_content.widthAnchor],
        [_settingsPanel.widthAnchor constraintEqualToAnchor:_content.widthAnchor],
        [_appsPanel.widthAnchor constraintEqualToAnchor:_content.widthAnchor],
        [_statsPanel.widthAnchor constraintEqualToAnchor:_content.widthAnchor],
        [tabsRow.widthAnchor constraintEqualToAnchor:_content.widthAnchor],
        [_message.widthAnchor constraintEqualToAnchor:_content.widthAnchor],
    ]];

    [self selectTab:0];
    [self fit];
    [window center];
    window.initialFirstResponder = _taskField;
    [window makeFirstResponder:_taskField];
    return self;
}

#pragma mark Layout

- (NSComboBox *)minutesField:(NSString *)name presets:(NSArray<NSNumber *> *)presets {
    NSComboBox *field = [NSComboBox new];
    field.completes = NO;
    field.alignment = NSTextAlignmentRight;
    field.numberOfVisibleItems = (NSInteger)presets.count;
    field.delegate = self;
    field.target = self;
    field.action = @selector(minutesCommitted:);
    field.accessibilityLabel = name;
    for (NSNumber *minutes in presets) [field addItemWithObjectValue:[NSString stringWithFormat:@"%@ phút", minutes]];
    [field.widthAnchor constraintEqualToConstant:104].active = YES;
    return field;
}

- (NSStackView *)buildSettings {
    _workField = [self minutesField:@"Tập trung" presets:WorkPresets()];
    _breakField = [self minutesField:@"Nghỉ" presets:BreakPresets()];
    NSStackView *durations = LoopPlainGroup(@[
        LoopRow(@"Tập trung", _workField, nil),
        LoopRow(@"Nghỉ", _breakField, nil),
    ]);
    NSStackView *panel = [NSStackView stackViewWithViews:@[durations]];
    panel.orientation = NSUserInterfaceLayoutOrientationVertical;
    panel.alignment = NSLayoutAttributeLeading;
    panel.spacing = 6;
    [durations.widthAnchor constraintEqualToAnchor:panel.widthAnchor].active = YES;
    return panel;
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

- (NSStackView *)statRow:(NSString *)name identifier:(NSString *)identifier {
    NSTextField *value = [NSTextField labelWithString:@"–"];
    value.font = [NSFont monospacedDigitSystemFontOfSize:13 weight:NSFontWeightRegular];
    value.textColor = NSColor.secondaryLabelColor;
    self.statValues[identifier] = value;
    return LoopRow(name, value, nil);
}

- (NSStackView *)buildStats {
    NSStackView *totals = LoopPlainGroup(@[
        [self statRow:@"Hôm nay" identifier:@"today"],
        [self statRow:@"7 ngày qua" identifier:@"week"],
        [self statRow:@"30 ngày qua" identifier:@"month"],
        [self statRow:@"Tổng cộng" identifier:@"total"],
    ]);
    _bars = [LoopBars new];
    _bars.translatesAutoresizingMaskIntoConstraints = NO;
    NSStackView *chartRow = [NSStackView stackViewWithViews:@[_bars]];
    chartRow.edgeInsets = NSEdgeInsetsMake(8, 0, 8, 0);
    [_bars.widthAnchor constraintEqualToAnchor:chartRow.widthAnchor].active = YES;
    [_bars.heightAnchor constraintEqualToConstant:100].active = YES;
    NSStackView *chart = chartRow;

    NSTextField *totalsHeading = LoopHeading(@"Thời gian tập trung");
    NSTextField *chartHeading = LoopHeading(@"7 ngày gần nhất");
    NSStackView *panel = [NSStackView stackViewWithViews:@[totalsHeading, totals, chartHeading, chart]];
    panel.orientation = NSUserInterfaceLayoutOrientationVertical;
    panel.alignment = NSLayoutAttributeLeading;
    panel.spacing = 6;
    [panel setCustomSpacing:14 afterView:totals];
    [NSLayoutConstraint activateConstraints:@[
        [totals.widthAnchor constraintEqualToAnchor:panel.widthAnchor],
        [chart.widthAnchor constraintEqualToAnchor:panel.widthAnchor],
    ]];
    return panel;
}

- (void)fit {
    [self.window.contentView layoutSubtreeIfNeeded];
    [self.window setContentSize:NSMakeSize(360, self.content.fittingSize.height + 14 + 14)];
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
    }
    NSArray *apps = state[@"apps"] ?: @[];
    // shownApps starts as nil, so an empty list is still drawn once. It holds the "Chọn…" button.
    if (![apps isEqual:self.shownApps]) {
        self.shownApps = apps;
        [self rebuildApps:apps];
    }
    NSDictionary *stats = state[@"stats"];
    NSInteger today = [stats[@"sessionsToday"] integerValue], total = [stats[@"sessions"] integerValue];
    self.statValues[@"today"].stringValue = [NSString stringWithFormat:@"%@ · %ld phiên",
        FormatTime([stats[@"today"] doubleValue]), (long)today];
    self.statValues[@"week"].stringValue = FormatTime([stats[@"week"] doubleValue]);
    self.statValues[@"month"].stringValue = FormatTime([stats[@"month"] doubleValue]);
    self.statValues[@"total"].stringValue = [NSString stringWithFormat:@"%@ · %ld phiên",
        FormatTime([stats[@"total"] doubleValue]), (long)total];
    self.bars.days = stats[@"days"] ?: @[];
    NSString *message = state[@"message"];
    self.message.stringValue = message ?: @"";
    self.message.hidden = !message.length;
    [self fit];
}

- (void)showMinutes {
    self.workField.stringValue = [NSString stringWithFormat:@"%ld phút", (long)self.workMinutes];
    self.breakField.stringValue = [NSString stringWithFormat:@"%ld phút", (long)self.breakMinutes];
}

#pragma mark Actions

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

// A typed or chosen time. Anything that is not a number goes back to the old value.
- (void)minutesCommitted:(NSComboBox *)sender {
    BOOL work = sender == self.workField;
    NSInteger minutes = sender.stringValue.integerValue;
    if (minutes >= 1) {
        minutes = MIN(minutes, work ? MaxWorkMinutes : MaxBreakMinutes);
        if (work) self.workMinutes = minutes;
        else self.breakMinutes = minutes;
    }
    [self showMinutes];
    self.send(@{@"command": @"focusMinutes", @"work": @(self.workMinutes), @"break": @(self.breakMinutes)});
}

- (void)controlTextDidChange:(NSNotification *)notification {
    if (notification.object == self.taskField) self.send(@{@"command": @"focusTask", @"task": self.taskField.stringValue});
}

// Esc in the task field closes the window like anywhere else, not only ends the typing.
- (BOOL)control:(NSControl *)control textView:(NSTextView *)textView doCommandBySelector:(SEL)command {
    if (control == self.taskField && command == @selector(cancelOperation:)) {
        [self.window close];
        return YES;
    }
    return NO;
}

- (void)controlTextDidEndEditing:(NSNotification *)notification {
    if (notification.object == self.workField || notification.object == self.breakField) {
        [self minutesCommitted:notification.object];
    }
}

- (void)removeApp:(NSButton *)sender {
    self.send(@{@"command": @"focusRemoveApp", @"id": sender.identifier ?: @""});
}

- (void)chooseApps {
    NSOpenPanel *picker = NSOpenPanel.openPanel;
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
        if (result != NSModalResponseOK) return;
        weakSelf.send(@{@"command": @"focusAddApps", @"paths": [picker.URLs valueForKey:@"path"]});
    }];
}

@end

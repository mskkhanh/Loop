#import "LoopFocusWindow.h"
#import "LoopCalendar.h"
#import "LoopLayout.h"
#import "LoopSettings.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

static const NSInteger MaxWorkMinutes = 180, MaxBreakMinutes = 60, MaxBlockedApps = 8;
static const CGFloat FocusWidth = 360, PillGap = 6, HorizontalPadding = 16, VerticalPadding = 10;
static const CGFloat FooterHeight = 18, FooterGap = 8, MinuteBadgeX = 11;

// The times can be typed. These are the values in each drop-down list.
static NSArray<NSNumber *> *WorkPresets(void) { return @[@5, @10, @15, @20, @25, @30, @45, @60, @90, @120]; }
static NSArray<NSNumber *> *BreakPresets(void) { return @[@5, @10, @15]; }

static NSButton *FlatButton(NSButton *button) {
    button.bordered = NO;
    button.focusRingType = NSFocusRingTypeNone;
    ((NSButtonCell *)button.cell).highlightsBy = NSNoCellMask;
    return button;
}

static NSImage *SymbolImage(NSString *symbol, NSString *label, CGFloat size) {
    NSImageSymbolConfiguration *configuration = [NSImageSymbolConfiguration configurationWithPointSize:size
        weight:NSFontWeightRegular scale:NSImageSymbolScaleMedium];
    NSImage *image = [[NSImage imageWithSystemSymbolName:symbol accessibilityDescription:label]
        imageWithSymbolConfiguration:configuration];
    image.template = YES;
    return image;
}

static NSButton *SymbolButton(NSString *symbol, NSString *label, CGFloat size, id target, SEL action) {
    NSButton *button = FlatButton([NSButton buttonWithImage:SymbolImage(symbol, label, size) target:target action:action]);
    button.toolTip = button.accessibilityLabel = label;
    return button;
}

static NSFont *MinuteBadgeFont(void) {
    return [NSFont monospacedDigitSystemFontOfSize:7.5 weight:NSFontWeightRegular];
}

// A button whose frame is its visible box, so it lines up with the app chips.
@interface LoopChipButton : NSButton
@end

@implementation LoopChipButton
- (NSEdgeInsets)alignmentRectInsets { return NSEdgeInsetsZero; }
@end

@interface LoopFocusIconButton : NSButton
@property (nonatomic, copy) NSString *badge;
@property (nonatomic) BOOL selected;
- (instancetype)initWithSymbol:(NSString *)symbol label:(NSString *)label maxMinutes:(NSInteger)maximum
                         target:(id)target action:(SEL)action;
@end

@implementation LoopFocusIconButton {
    NSImageView *_glyph;
    BOOL _bright;
}

- (instancetype)initWithSymbol:(NSString *)symbol label:(NSString *)label maxMinutes:(NSInteger)maximum
                         target:(id)target action:(SEL)action {
    CGFloat width = 20;
    if (maximum) {
        CGFloat badgeWidth = [@(maximum).stringValue sizeWithAttributes:@{NSFontAttributeName: MinuteBadgeFont()}].width;
        width = MAX(width, MinuteBadgeX + ceil(badgeWidth) + 1);
    }
    self = [super initWithFrame:NSMakeRect(0, 0, width, FooterHeight)];
    if (!self) return nil;
    FlatButton(self);
    self.title = @"";
    self.target = target;
    self.action = action;
    self.toolTip = self.accessibilityLabel = label;
    self.translatesAutoresizingMaskIntoConstraints = NO;
    _glyph = [NSImageView imageViewWithImage:SymbolImage(symbol, label, 11)];
    _glyph.frame = NSMakeRect(maximum ? 0 : (width - 13) / 2, maximum ? 4 : 2.5, 13, 13);
    _glyph.imageScaling = NSImageScaleProportionallyDown;
    _glyph.contentTintColor = NSColor.tertiaryLabelColor;
    [_glyph setAccessibilityElement:NO];
    [self addSubview:_glyph];
    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited | NSTrackingInVisibleRect | NSTrackingActiveAlways
        owner:self userInfo:nil]];
    [self.widthAnchor constraintEqualToConstant:width].active = YES;
    [self.heightAnchor constraintEqualToConstant:FooterHeight].active = YES;
    return self;
}

- (BOOL)isFlipped { return YES; }
- (NSEdgeInsets)alignmentRectInsets { return NSEdgeInsetsZero; }
- (NSView *)hitTest:(NSPoint)point { return [super hitTest:point] ? self : nil; }

- (void)setBadge:(NSString *)badge {
    _badge = [badge copy];
    self.needsDisplay = YES;
}

- (void)setSelected:(BOOL)selected {
    _selected = selected;
    [self updateTint];
}

- (void)updateTint {
    NSPoint pointer = [self convertPoint:self.window.mouseLocationOutsideOfEventStream fromView:nil];
    _bright = self.selected || (self.window && NSPointInRect(pointer, self.visibleRect));
    _glyph.contentTintColor = _bright ? NSColor.labelColor : NSColor.tertiaryLabelColor;
    self.needsDisplay = YES;
}

- (void)mouseEntered:(NSEvent *)event { [self updateTint]; }
- (void)mouseExited:(NSEvent *)event { [self updateTint]; }

- (void)drawRect:(NSRect)dirtyRect {
    [super drawRect:dirtyRect];
    [self.badge drawAtPoint:NSMakePoint(MinuteBadgeX, 0)
        withAttributes:@{NSFontAttributeName: MinuteBadgeFont(),
            NSForegroundColorAttributeName: _bright ? NSColor.labelColor : NSColor.secondaryLabelColor}];
}

@end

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

// Esc returns from settings. ⌘W always closes the window, which has no close button.
@interface LoopFocusFrame : NSWindow
@property (nonatomic, copy) void (^onClose)(void);
@end

@implementation LoopFocusFrame
- (void)close {
    if (self.onClose) self.onClose();
    else [super close];
}
- (void)cancelOperation:(id)sender { [self.windowController cancelOperation:sender]; }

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
@property (nonatomic) CGFloat minimumPageHeight;
@property (nonatomic, strong) NSTextField *taskField;
@property (nonatomic, copy) NSArray<NSButton *> *settingsTabs;
@property (nonatomic, strong) NSStackView *timerPanel;
@property (nonatomic, strong) NSStackView *settingsPanel;
@property (nonatomic, strong) NSStackView *generalPanel;
@property (nonatomic, strong) NSStackView *statsPanel;
@property (nonatomic, strong) LoopSettings *backgroundSettings;
@property (nonatomic, strong) NSTextField *captureShortcut;
@property (nonatomic, strong) LoopFocusIconButton *musicButton;
@property (nonatomic, strong) LoopFocusIconButton *workButton;
@property (nonatomic, strong) LoopFocusIconButton *breakButton;
@property (nonatomic, strong) LoopFocusIconButton *settingsButton;
@property (nonatomic) NSInteger workMinutes;
@property (nonatomic) NSInteger breakMinutes;
@property (nonatomic, strong) NSMenu *minutesMenu;
@property (nonatomic, strong) NSWindow *minutesPrompt;
@property (nonatomic) BOOL editingMinutes;
@property (nonatomic, strong) NSOpenPanel *appPicker;
@property (nonatomic, strong) NSSwitch *pillTask;
@property (nonatomic, strong) NSSwitch *pillClock;
@property (nonatomic, strong) NSStackView *appsHolder;
@property (nonatomic, strong) NSButton *addAppButton;
@property (nonatomic, copy) NSArray<NSDictionary *> *shownApps;
@property (nonatomic, strong) LoopBars *bars;
@property (nonatomic, strong) NSTextField *sessionsLine;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSTextField *> *statValues;
@property (nonatomic, strong) NSTextField *message;
@property (nonatomic) BOOL loadedState;
@end

@implementation LoopFocusWindow

- (instancetype)initWithAnchor:(NSRect)anchor send:(void (^)(NSDictionary *))send close:(void (^)(void))close {
    LoopFocusFrame *window = [[LoopFocusFrame alloc] initWithContentRect:NSMakeRect(0, 0, FocusWidth, 420)
        styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskFullSizeContentView
        backing:NSBackingStoreBuffered defer:NO];
    self = [super initWithWindow:window];
    if (!self) return nil;

    _send = [send copy];
    _anchor = anchor;
    _state = @{};
    _statValues = [NSMutableDictionary dictionary];
    // No title bar: the content fills the window and the window moves by its background.
    window.onClose = close;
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
    _taskField.alignment = NSTextAlignmentCenter;
    _taskField.font = [NSFont systemFontOfSize:15];
    _taskField.delegate = self;
    _taskField.accessibilityLabel = _taskField.placeholderString;
    [_taskField setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow
        forOrientation:NSLayoutConstraintOrientationHorizontal];
    // Enter starts, or continues after a pause. It never pauses by accident while the timer runs.
    _taskField.target = self;
    _taskField.action = @selector(taskEntered);
    // Only Enter runs the action, not leaving the field (Tab or a click elsewhere).
    ((NSTextFieldCell *)_taskField.cell).sendsActionOnEndEditing = NO;

    _musicButton = [[LoopFocusIconButton alloc] initWithSymbol:@"music.note" label:@"Nhạc"
        maxMinutes:0 target:self action:@selector(musicClicked)];
    _workButton = [[LoopFocusIconButton alloc] initWithSymbol:@"scope" label:@"Tập trung"
        maxMinutes:MaxWorkMinutes target:self action:@selector(showMinutePresets:)];
    _breakButton = [[LoopFocusIconButton alloc] initWithSymbol:@"cup.and.saucer" label:@"Nghỉ"
        maxMinutes:MaxBreakMinutes target:self action:@selector(showMinutePresets:)];
    _workButton.tag = YES;
    _breakButton.tag = NO;
    _settingsButton = [[LoopFocusIconButton alloc] initWithSymbol:@"gearshape" label:@"Cài đặt"
        maxMinutes:0 target:self action:@selector(toggleSettings)];
    NSStackView *footer = [NSStackView stackViewWithViews:@[_musicButton, _workButton, _breakButton, _settingsButton]];
    footer.orientation = NSUserInterfaceLayoutOrientationHorizontal;
    footer.alignment = NSLayoutAttributeCenterY;
    footer.distribution = NSStackViewDistributionFill;
    footer.spacing = 3;
    footer.translatesAutoresizingMaskIntoConstraints = NO;

    _message = [NSTextField wrappingLabelWithString:@""];
    _message.textColor = NSColor.secondaryLabelColor;
    _message.font = [NSFont systemFontOfSize:11];
    _message.preferredMaxLayoutWidth = FocusWidth - 2 * HorizontalPadding;
    _message.hidden = YES;

    _settingsPanel = [self buildSettings];
    _calendar = [[LoopCalendar alloc] initWithSend:send];
    LoopStyleInput(_taskField);
    [_taskField.heightAnchor constraintEqualToConstant:30].active = YES;
    _timerPanel = [NSStackView stackViewWithViews:@[_taskField, _calendar]];
    _timerPanel.orientation = NSUserInterfaceLayoutOrientationVertical;
    _timerPanel.alignment = NSLayoutAttributeLeading;
    _timerPanel.spacing = 8;
    _content = [NSStackView stackViewWithViews:@[_timerPanel, _settingsPanel, _message]];
    _content.orientation = NSUserInterfaceLayoutOrientationVertical;
    _content.alignment = NSLayoutAttributeLeading;
    _content.spacing = 8;
    _content.translatesAutoresizingMaskIntoConstraints = NO;
    _scroll = [[NSScrollView alloc] initWithFrame:window.contentView.bounds];
    _scroll.translatesAutoresizingMaskIntoConstraints = NO;
    _scroll.drawsBackground = NO;
    // Use the full content bounds, including the space behind the hidden title bar.
    _scroll.automaticallyAdjustsContentInsets = NO;
    _scroll.contentInsets = NSEdgeInsetsZero;
    _scroll.scrollerStyle = NSScrollerStyleOverlay;
    _scroll.autohidesScrollers = YES;
    NSView *surface = window.contentView;
    [surface addSubview:_scroll];
    [surface addSubview:footer];
    LoopFocusContent *document = [[LoopFocusContent alloc] initWithFrame:_scroll.bounds];
    _scroll.documentView = document;
    [document addSubview:_content];
    [NSLayoutConstraint activateConstraints:@[
        [footer.heightAnchor constraintEqualToConstant:FooterHeight],
        [footer.rightAnchor constraintEqualToAnchor:surface.rightAnchor constant:-HorizontalPadding],
        [footer.bottomAnchor constraintEqualToAnchor:surface.bottomAnchor constant:-VerticalPadding],
        [_scroll.topAnchor constraintEqualToAnchor:surface.topAnchor],
        [_scroll.leadingAnchor constraintEqualToAnchor:surface.leadingAnchor],
        [_scroll.trailingAnchor constraintEqualToAnchor:surface.trailingAnchor],
        [_scroll.bottomAnchor constraintEqualToAnchor:footer.topAnchor constant:-FooterGap],
        [_content.topAnchor constraintEqualToAnchor:document.topAnchor constant:VerticalPadding],
        [_content.leadingAnchor constraintEqualToAnchor:document.leadingAnchor constant:HorizontalPadding],
        [_content.trailingAnchor constraintEqualToAnchor:document.trailingAnchor constant:-HorizontalPadding],
        [_timerPanel.widthAnchor constraintEqualToAnchor:_content.widthAnchor],
        [_taskField.widthAnchor constraintEqualToAnchor:_timerPanel.widthAnchor],
        [_calendar.widthAnchor constraintEqualToAnchor:_timerPanel.widthAnchor],
        [_settingsPanel.widthAnchor constraintEqualToAnchor:_content.widthAnchor],
        [_message.widthAnchor constraintEqualToAnchor:_content.widthAnchor],
    ]];

    [self showTab:LoopFocusTabTimer];
    window.initialFirstResponder = document;
    return self;
}

- (void)hide {
    [self.minutesMenu cancelTracking];
    if (self.minutesPrompt && NSApp.modalWindow == self.minutesPrompt) {
        [NSApp abortModal];
        [self.minutesPrompt orderOut:nil];
    }
    [self.appPicker cancel:nil];
    [self.calendar closePopover];
    [self.window makeFirstResponder:self.window.initialFirstResponder];
    [self.window orderOut:nil];
    self.minimumPageHeight = 0;
    [self showTab:LoopFocusTabTimer];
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
    return NSEvent.pressedMouseButtons || self.appPicker || self.minutesMenu || self.editingMinutes ||
        LoopActiveFieldEditor(self.window) || [self.calendar preventsPointerCloseAtPoint:point];
}

- (NSRect)musicAnchor {
    return [self.window convertRectToScreen:[self.musicButton convertRect:self.musicButton.bounds toView:nil]];
}

#pragma mark Layout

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
    _pillTask = [self pillSwitch:@"Show task"];
    _pillClock = [self pillSwitch:@"Show time"];
    NSStackView *pill = [self settingsRow:@[LoopHeading(_pillTask.accessibilityLabel), _pillTask]
                                   right:@[LoopHeading(_pillClock.accessibilityLabel), _pillClock]];
    NSButton *capture = [NSButton buttonWithTitle:@"Chụp" target:self action:@selector(startCapture)];
    capture.controlSize = NSControlSizeSmall;
    capture.accessibilityLabel = @"Chụp màn hình";
    _captureShortcut = [NSTextField labelWithString:@""];
    _captureShortcut.font = [NSFont systemFontOfSize:11];
    _captureShortcut.textColor = NSColor.secondaryLabelColor;
    _captureShortcut.hidden = YES;
    _generalPanel = LoopPlainGroup(@[pill, LoopRow(@"Chụp màn hình", capture, _captureShortcut)]);
    _statsPanel = [self buildStats];
    _backgroundSettings = [[LoopSettings alloc] initWithSend:self.send];
    _appsHolder = [NSStackView new];
    _appsHolder.orientation = NSUserInterfaceLayoutOrientationVertical;
    _appsHolder.alignment = NSLayoutAttributeLeading;
    _appsHolder.spacing = 5;

    NSButton *general = FlatButton([NSButton buttonWithTitle:@"Chung" target:self action:@selector(tabClicked:)]);
    NSButton *stats = FlatButton([NSButton buttonWithTitle:@"Thống kê" target:self action:@selector(tabClicked:)]);
    NSButton *apps = FlatButton([NSButton buttonWithTitle:@"Block Apps" target:self action:@selector(tabClicked:)]);
    NSButton *background = FlatButton([NSButton buttonWithTitle:@"Tiến trình nền" target:self action:@selector(tabClicked:)]);
    general.tag = LoopFocusTabGeneral;
    stats.tag = LoopFocusTabStatistics;
    apps.tag = LoopFocusTabBlockApps;
    background.tag = LoopFocusTabBackground;
    _settingsTabs = @[general, stats, apps, background];
    _addAppButton = FlatButton([LoopChipButton buttonWithImage:SymbolImage(@"plus", @"Thêm app cần chặn", 11)
        target:self action:@selector(chooseApps)]);
    _addAppButton.toolTip = _addAppButton.accessibilityLabel = @"Thêm app cần chặn";
    _addAppButton.contentTintColor = NSColor.secondaryLabelColor;
    // The same size and look as an app chip. It follows the last one.
    LoopStyleInput(_addAppButton);
    [_addAppButton.widthAnchor constraintEqualToConstant:28].active = YES;
    [_addAppButton.heightAnchor constraintEqualToConstant:24].active = YES;
    NSStackView *row = [NSStackView stackViewWithViews:_settingsTabs];
    row.spacing = 6;
    row.alignment = NSLayoutAttributeCenterY;
    [row.heightAnchor constraintEqualToConstant:22].active = YES;

    NSStackView *panel = [NSStackView stackViewWithViews:@[row, _generalPanel, _statsPanel, _appsHolder, _backgroundSettings]];
    panel.orientation = NSUserInterfaceLayoutOrientationVertical;
    panel.alignment = NSLayoutAttributeLeading;
    panel.spacing = 6;
    [row.widthAnchor constraintLessThanOrEqualToAnchor:panel.widthAnchor].active = YES;
    for (NSView *page in @[_generalPanel, _statsPanel, _appsHolder, _backgroundSettings]) {
        [page.widthAnchor constraintEqualToAnchor:panel.widthAnchor].active = YES;
    }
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
    CGFloat contentHeight = ceil(self.content.fittingSize.height) + VerticalPadding;
    CGFloat chrome = NSHeight(window.frame) - NSHeight(window.contentView.frame);
    CGFloat fittedHeight = contentHeight + FooterGap + FooterHeight + VerticalPadding + chrome;
    CGFloat height = MAX(fittedHeight, self.minimumPageHeight);
    NSRect frame = window.frame;
    NSRect pill = NSIsEmptyRect(self.pillFrame) ? self.anchor : self.pillFrame;
    NSScreen *screen = window.isVisible ? window.screen : nil;
    if (!screen) {
        NSPoint center = NSMakePoint(NSMidX(pill), NSMidY(pill));
        screen = NSScreen.screens.firstObject;
        for (NSScreen *candidate in NSScreen.screens) {
            if (!NSPointInRect(center, candidate.frame)) continue;
            screen = candidate;
            break;
        }
    }
    NSRect bounds = screen.visibleFrame;
    CGFloat edge = self.abovePill ? NSMinY(frame) : NSMaxY(frame);
    edge = MIN(NSMaxY(bounds), MAX(NSMinY(bounds), edge));
    CGFloat room = self.abovePill ? NSMaxY(bounds) - edge : edge - NSMinY(bounds);
    // Keep the scrollable background page on the current side so its tabs stay under the pointer.
    if (!window.isVisible || (room < height && self.backgroundSettings.hidden)) {
        CGFloat top = MIN(NSMaxY(bounds), MAX(NSMinY(bounds), NSMinY(pill) - PillGap));
        CGFloat bottom = MAX(NSMinY(bounds), MIN(NSMaxY(bounds), NSMaxY(pill) + PillGap));
        CGFloat below = top - NSMinY(bounds), above = NSMaxY(bounds) - bottom;
        BOOL placeAbove = below < height && above > below;
        CGFloat available = placeAbove ? above : below;
        if (!window.isVisible || available > room) {
            self.abovePill = placeAbove;
            edge = placeAbove ? bottom : top;
            room = available;
        }
        if (!window.isVisible) frame.origin.x = round(NSMidX(pill) - FocusWidth / 2);
    }
    height = MIN(height, MAX(1, room));
    self.scroll.hasVerticalScroller = height < fittedHeight;
    frame = NSMakeRect(MIN(MAX(NSMinX(frame), NSMinX(bounds)), NSMaxX(bounds) - FocusWidth),
                       self.abovePill ? edge : edge - height, FocusWidth, height);
    if (!NSEqualRects(frame, window.frame)) [window setFrame:frame display:YES];
    [document setFrameSize:NSMakeSize(FocusWidth, contentHeight)];
}

- (NSStackView *)appChip:(NSDictionary *)app {
    NSString *name = app[@"name"];
    NSWorkspace *workspace = NSWorkspace.sharedWorkspace;
    NSString *path = app[@"path"] ?: [workspace URLForApplicationWithBundleIdentifier:app[@"id"]].path;
    NSImage *image = path.length ? [workspace iconForFile:path] :
        [NSImage imageWithSystemSymbolName:@"app" accessibilityDescription:nil];
    NSImageView *icon = [NSImageView imageViewWithImage:image];
    icon.imageScaling = NSImageScaleProportionallyDown;

    NSTextField *label = [NSTextField labelWithString:name];
    label.font = [NSFont systemFontOfSize:12];
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    label.toolTip = name;
    [label setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow
        forOrientation:NSLayoutConstraintOrientationHorizontal];

    NSButton *remove = SymbolButton(@"xmark", [@"Bỏ chặn " stringByAppendingString:name], 8, self, @selector(removeApp:));
    remove.identifier = app[@"id"];
    remove.contentTintColor = NSColor.secondaryLabelColor;
    NSStackView *chip = [NSStackView stackViewWithViews:@[icon, label, remove]];
    chip.spacing = 4;
    chip.edgeInsets = NSEdgeInsetsMake(0, 6, 0, 3);
    chip.alignment = NSLayoutAttributeCenterY;
    LoopStyleInput(chip);
    [NSLayoutConstraint activateConstraints:@[
        [chip.heightAnchor constraintEqualToConstant:24],
        [icon.widthAnchor constraintEqualToConstant:14],
        [icon.heightAnchor constraintEqualToAnchor:icon.widthAnchor],
        [label.widthAnchor constraintEqualToConstant:MIN(ceil(label.intrinsicContentSize.width), 110)],
        [remove.widthAnchor constraintEqualToConstant:16],
        [remove.heightAnchor constraintEqualToConstant:20],
    ]];
    return chip;
}

- (void)rebuildApps:(NSArray<NSDictionary *> *)apps {
    for (NSView *view in [self.appsHolder.arrangedSubviews copy]) {
        [self.appsHolder removeArrangedSubview:view];
        [view removeFromSuperview];
    }
    [self.addAppButton removeFromSuperview];
    if (!apps.count) {
        NSTextField *empty = [NSTextField labelWithString:@"Chưa chặn app nào"];
        empty.font = [NSFont systemFontOfSize:12];
        empty.textColor = NSColor.secondaryLabelColor;
        [self.appsHolder addArrangedSubview:empty];
    }
    NSMutableArray<NSView *> *chips = [NSMutableArray array];
    for (NSDictionary *app in apps) [chips addObject:[self appChip:app]];
    self.addAppButton.enabled = apps.count < MaxBlockedApps;
    if (self.addAppButton.enabled) [chips addObject:self.addAppButton];

    const CGFloat gap = 5, availableWidth = FocusWidth - 2 * HorizontalPadding;
    NSStackView *row = nil;
    CGFloat usedWidth = 0;
    for (NSView *chip in chips) {
        CGFloat width = chip == self.addAppButton ? 28 : ceil(chip.fittingSize.width);
        if (!row || usedWidth + width > availableWidth) {
            row = [NSStackView new];
            row.orientation = NSUserInterfaceLayoutOrientationHorizontal;
            row.alignment = NSLayoutAttributeCenterY;
            row.spacing = gap;
            [self.appsHolder addArrangedSubview:row];
            usedWidth = 0;
        }
        [row addArrangedSubview:chip];
        usedWidth += width + gap;
    }
}

#pragma mark State

- (void)refreshBackgroundSettings:(NSDictionary *)state {
    [self.backgroundSettings refresh:state[@"widgets"] rules:state[@"rules"] message:state[@"widgetMessage"]];
    if (!self.backgroundSettings.hidden) [self fit];
}

- (void)showCaptureShortcut:(NSString *)shortcut {
    self.captureShortcut.stringValue = shortcut;
    self.captureShortcut.hidden = !shortcut.length;
    if (!self.generalPanel.hidden) [self fit];
}

- (void)refresh:(NSDictionary *)state {
    self.state = state;
    // Keep local edits while asynchronous replies arrive.
    if (!self.loadedState) {
        self.loadedState = YES;
        self.workMinutes = [state[@"work"] integerValue];
        self.breakMinutes = [state[@"break"] integerValue];
        [self showMinutes];
        self.taskField.stringValue = state[@"task"] ?: @"";
        self.pillTask.state = [state[@"pillTask"] boolValue] ? NSControlStateValueOn : NSControlStateValueOff;
        self.pillClock.state = [state[@"pillClock"] boolValue] ? NSControlStateValueOn : NSControlStateValueOff;
    }
    NSNumber *eventAdded = state[@"eventAdded"];
    [self.calendar refresh:state[@"events"] ?: @[] added:eventAdded message:state[@"message"]];
    NSArray<NSDictionary *> *apps = state[@"apps"] ?: @[];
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
    for (LoopFocusIconButton *button in @[self.workButton, self.breakButton]) {
        NSInteger minutes = button.tag ? self.workMinutes : self.breakMinutes;
        NSString *name = button.tag ? @"Tập trung" : @"Nghỉ";
        button.badge = @(minutes).stringValue;
        button.toolTip = button.accessibilityLabel = [NSString stringWithFormat:@"%@ · %ld phút", name, (long)minutes];
    }
}

#pragma mark Actions

- (void)musicClicked {
    [self.calendar closePopover];
    [self.window makeFirstResponder:self.window.initialFirstResponder];
    if (self.toggleMusic) self.toggleMusic();
}

- (void)startCapture {
    self.send(@{@"command": @"capture"});
}

- (void)pillChanged:(NSSwitch *)sender {
    self.send(@{@"command": @"focusPill", @"task": @(self.pillTask.state == NSControlStateValueOn),
                @"clock": @(self.pillClock.state == NSControlStateValueOn)});
}

// Enter starts (or continues) the Pomodoro and closes the window. While a period already runs it only closes.
- (void)taskEntered {
    NSString *phase = self.state[@"phase"] ?: @"idle";
    if ([phase isEqual:@"idle"] || [self.state[@"paused"] boolValue]) self.send(@{@"command": @"focusToggle"});
    [self.window close];
}

- (void)tabClicked:(NSButton *)sender {
    [self showTab:sender.tag];
}

- (void)toggleSettings {
    // Keep the gear under the pointer when switching to a shorter page.
    self.minimumPageHeight = NSHeight(self.window.frame);
    [self showTab:self.settingsPanel.hidden ? LoopFocusTabGeneral : LoopFocusTabTimer];
}

- (void)cancelOperation:(id)sender {
    if (self.settingsPanel.hidden) [self.window close];
    else [self toggleSettings];
}

- (void)showTab:(LoopFocusTab)tab {
    if (tab < LoopFocusTabTimer || tab > LoopFocusTabBackground) return;
    if (!self.window.isVisible) [self.calendar resetWeeks];
    BOOL timer = tab == LoopFocusTabTimer;
    if (!timer && self.taskField.currentEditor) {
        [self.window makeFirstResponder:self.window.initialFirstResponder];
    }
    self.workButton.hidden = !timer;
    self.breakButton.hidden = !timer;
    self.settingsButton.selected = !timer;
    for (NSButton *button in self.settingsTabs) {
        NSColor *color = button.tag == tab ? NSColor.labelColor : NSColor.secondaryLabelColor;
        button.attributedTitle = [[NSAttributedString alloc] initWithString:button.title
            attributes:@{NSFontAttributeName: [NSFont systemFontOfSize:12], NSForegroundColorAttributeName: color}];
    }
    self.timerPanel.hidden = !timer;
    self.settingsPanel.hidden = timer;
    self.generalPanel.hidden = tab != LoopFocusTabGeneral;
    self.statsPanel.hidden = tab != LoopFocusTabStatistics;
    self.appsHolder.hidden = tab != LoopFocusTabBlockApps;
    self.backgroundSettings.hidden = tab != LoopFocusTabBackground;
    [self fit];
    [self.scroll.documentView scrollPoint:NSZeroPoint];
    if (tab == LoopFocusTabBackground) self.send(@{@"command": @"backgroundSettings"});
}

- (void)showMinutePresets:(LoopFocusIconButton *)sender {
    BOOL work = sender.tag != 0;
    NSInteger current = work ? self.workMinutes : self.breakMinutes;
    NSArray<NSNumber *> *presets = work ? WorkPresets() : BreakPresets();
    NSMenu *menu = [NSMenu new];
    for (NSNumber *minutes in presets) {
        NSMenuItem *item = [menu addItemWithTitle:minutes.stringValue action:@selector(chooseMinutePreset:) keyEquivalent:@""];
        item.target = self;
        item.tag = work;
        item.representedObject = minutes;
        item.state = minutes.integerValue == current ? NSControlStateValueOn : NSControlStateValueOff;
    }
    [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *custom = [menu addItemWithTitle:@"Khác…" action:@selector(chooseCustomMinutes:) keyEquivalent:@""];
    custom.target = self;
    custom.tag = work;
    custom.state = [presets containsObject:@(current)] ? NSControlStateValueOff : NSControlStateValueOn;

    CGFloat bottom = sender.isFlipped ? NSMaxY(sender.bounds) : NSMinY(sender.bounds);
    self.minutesMenu = menu;
    sender.selected = YES;
    [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(NSMinX(sender.bounds), bottom) inView:sender];
    sender.selected = NO;
    self.minutesMenu = nil;
}

- (void)chooseMinutePreset:(NSMenuItem *)item {
    [self applyMinutes:[item.representedObject integerValue] work:item.tag != 0];
}

- (void)chooseCustomMinutes:(NSMenuItem *)item {
    BOOL work = item.tag != 0;
    self.editingMinutes = YES;
    // Let menu tracking finish before the alert takes keyboard focus.
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.window.isVisible) [self promptForMinutes:work];
        self.editingMinutes = NO;
    });
}

- (void)promptForMinutes:(BOOL)work {
    NSInteger maximum = work ? MaxWorkMinutes : MaxBreakMinutes;
    NSTextField *field = [[LoopTaskField alloc] initWithFrame:NSMakeRect(0, 0, 160, 26)];
    field.stringValue = @(work ? self.workMinutes : self.breakMinutes).stringValue;
    field.accessibilityLabel = @"Số phút";
    LoopStyleInput(field);
    NSAlert *alert = [NSAlert new];
    alert.messageText = work ? @"Thời lượng tập trung" : @"Thời lượng nghỉ";
    alert.informativeText = [NSString stringWithFormat:@"Nhập từ 1 đến %ld phút.", (long)maximum];
    [alert addButtonWithTitle:@"Lưu"];
    [alert addButtonWithTitle:@"Hủy"].keyEquivalent = @"\e";
    alert.accessoryView = field;
    NSWindow *window = alert.window;
    window.appearance = self.window.appearance;
    window.level = MAX(NSModalPanelWindowLevel, self.window.level + 1);
    [alert layout];
    window.initialFirstResponder = field;
    [field selectText:nil];
    if (@available(macOS 14.0, *)) [NSApp activate];
    else [NSApp activateIgnoringOtherApps:YES];
    // The accessory helper has no Edit menu to deliver these shortcuts.
    id monitor = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown handler:^NSEvent *(NSEvent *event) {
        return event.window == window && LoopPerformEditingKeyEquivalent(event, window) ? nil : event;
    }];
    self.minutesPrompt = window;
    NSModalResponse result = [alert runModal];
    self.minutesPrompt = nil;
    if (monitor) [NSEvent removeMonitor:monitor];
    if (result == NSAlertFirstButtonReturn) {
        NSScanner *scanner = [NSScanner scannerWithString:field.currentEditor.string ?: field.stringValue];
        NSInteger minutes;
        if ([scanner scanInteger:&minutes] && scanner.isAtEnd && minutes >= 1 && minutes <= maximum) {
            [self applyMinutes:minutes work:work];
        }
    }
}

- (void)applyMinutes:(NSInteger)minutes work:(BOOL)work {
    if (work) self.workMinutes = minutes;
    else self.breakMinutes = minutes;
    [self showMinutes];
    self.send(@{@"command": @"focusMinutes", @"work": @(self.workMinutes), @"break": @(self.breakMinutes)});
}

- (void)controlTextDidChange:(NSNotification *)notification {
    if (notification.object == self.taskField) self.send(@{@"command": @"focusTask", @"task": self.taskField.stringValue});
}

// Also saved when editing ends, in case an input method changed the text without announcing it.
- (void)controlTextDidEndEditing:(NSNotification *)notification {
    if (notification.object == self.taskField) self.send(@{@"command": @"focusTask", @"task": self.taskField.stringValue});
}

- (BOOL)control:(NSControl *)control textShouldBeginEditing:(NSText *)editor {
    if ([editor isKindOfClass:NSTextView.class]) ((NSTextView *)editor).allowsUndo = YES;
    return YES;
}

// The preset menu handles Esc while tracking.
- (BOOL)control:(NSControl *)control textView:(NSTextView *)textView doCommandBySelector:(SEL)command {
    if (!self.minutesMenu && command == @selector(cancelOperation:)) {
        [self cancelOperation:nil];
        return YES;
    }
    return NO;
}

- (void)removeApp:(NSButton *)sender {
    self.send(@{@"command": @"focusRemoveApp", @"id": sender.identifier ?: @""});
}

- (void)chooseApps {
    if (self.appPicker || !self.addAppButton.isEnabled) return;
    [self showTab:LoopFocusTabBlockApps];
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

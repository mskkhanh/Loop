#import "LoopSettings.h"

@interface LoopSettings ()
@property (nonatomic, copy) void (^send)(NSDictionary *);
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSSwitch *> *switches;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSTextField *> *statuses;
@property (nonatomic, strong) NSTextField *message;
@end

@implementation LoopSettings

- (instancetype)initWithSend:(void (^)(NSDictionary *))send {
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 360, 280)
        styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable
        backing:NSBackingStoreBuffered defer:NO];
    self = [super initWithWindow:window];
    if (!self) return nil;

    _send = [send copy];
    _switches = [NSMutableDictionary dictionary];
    _statuses = [NSMutableDictionary dictionary];
    window.title = @"Tiến trình nền";
    window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
    window.releasedWhenClosed = NO;

    NSBox *widgets = [self groupWithRows:@[
        [self widgetRow:@"Lời nhắc" identifier:@"reminders"],
        [self widgetRow:@"Ghi chú" identifier:@"notes"],
        [self widgetRow:@"Nhật ký" identifier:@"journal"],
        [self widgetRow:@"Chứng khoán" identifier:@"stocks"],
        [self widgetRow:@"Screen Time" identifier:@"screenTime"],
        [self widgetRow:@"Ảnh (Kỷ niệm)" identifier:@"photos"],
        [self widgetRow:@"Nhà (Home)" identifier:@"home"],
    ]];
    NSBox *automation = [self groupWithRows:@[
        [self ruleRow:@"Tắt Siri (không đụng Spotlight)" identifier:@"siri"],
        [self ruleRow:@"Tắt Cua Driver khi không ai gọi" identifier:@"cuaDriver"],
        [self ruleRow:@"Tắt máy ảo Lima khi không dùng 5 phút" identifier:@"lima"],
        [self ruleRow:@"Khởi động lại Control Center khi phình to" identifier:@"controlCenter"],
        [self ruleRow:@"Tắt tiến trình test bị bỏ quên" identifier:@"staleTests"],
        [self ruleRow:@"Tắt Python http.server khi không dùng 5 phút" identifier:@"pythonServer"],
        [self ruleRow:@"Chặn AdGuard chạy nền" identifier:@"adguard"],
    ]];
    NSBox *system = [self groupWithRows:@[
        [self systemRow:@"Siri" action:@selector(openSiri)],
        [self systemRow:@"Screen Time" action:@selector(openScreenTime)],
    ]];
    _message = [NSTextField wrappingLabelWithString:@""];
    _message.textColor = NSColor.secondaryLabelColor;
    _message.font = [NSFont systemFontOfSize:11];
    _message.preferredMaxLayoutWidth = 328;
    _message.hidden = YES;

    NSTextField *widgetHeading = [self heading:@"Chặn widget"];
    NSTextField *automationHeading = [self heading:@"Tự động tắt"];
    NSTextField *systemHeading = [self heading:@"Cài đặt macOS"];
    NSStackView *content = [NSStackView stackViewWithViews:@[
        widgetHeading, widgets, automationHeading, automation, systemHeading, system, _message,
    ]];
    content.orientation = NSUserInterfaceLayoutOrientationVertical;
    content.alignment = NSLayoutAttributeLeading;
    content.spacing = 6;
    [content setCustomSpacing:14 afterView:widgets];
    [content setCustomSpacing:14 afterView:automation];
    content.translatesAutoresizingMaskIntoConstraints = NO;
    [window.contentView addSubview:content];
    [NSLayoutConstraint activateConstraints:@[
        [content.topAnchor constraintEqualToAnchor:window.contentView.topAnchor constant:14],
        [content.leadingAnchor constraintEqualToAnchor:window.contentView.leadingAnchor constant:16],
        [content.trailingAnchor constraintEqualToAnchor:window.contentView.trailingAnchor constant:-16],
        [widgets.widthAnchor constraintEqualToAnchor:content.widthAnchor],
        [automation.widthAnchor constraintEqualToAnchor:content.widthAnchor],
        [system.widthAnchor constraintEqualToAnchor:content.widthAnchor],
        [_message.widthAnchor constraintEqualToAnchor:content.widthAnchor],
    ]];
    // Leave room under the rows for the message.
    [window.contentView layoutSubtreeIfNeeded];
    [window setContentSize:NSMakeSize(360, content.fittingSize.height + 14 + 48)];
    [window center];
    return self;
}

- (NSTextField *)heading:(NSString *)name {
    NSTextField *label = [NSTextField labelWithString:name];
    label.font = [NSFont systemFontOfSize:12 weight:NSFontWeightSemibold];
    label.textColor = NSColor.secondaryLabelColor;
    return label;
}

- (NSBox *)groupWithRows:(NSArray<NSStackView *> *)rows {
    NSBox *box = [NSBox new];
    box.boxType = NSBoxCustom;
    box.titlePosition = NSNoTitle;
    box.borderWidth = 1;
    box.borderColor = NSColor.separatorColor;
    box.cornerRadius = 9;
    box.fillColor = NSColor.controlBackgroundColor;
    box.contentViewMargins = NSZeroSize;

    NSStackView *stack = [NSStackView new];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.alignment = NSLayoutAttributeLeading;
    stack.spacing = 0;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [box.contentView addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:box.contentView.leadingAnchor constant:10],
        [stack.trailingAnchor constraintEqualToAnchor:box.contentView.trailingAnchor constant:-10],
        [stack.topAnchor constraintEqualToAnchor:box.contentView.topAnchor constant:2],
        [stack.bottomAnchor constraintEqualToAnchor:box.contentView.bottomAnchor constant:-2],
    ]];
    for (NSStackView *row in rows) {
        if (stack.arrangedSubviews.count) {
            NSBox *divider = [NSBox new];
            divider.boxType = NSBoxSeparator;
            [stack addArrangedSubview:divider];
            [divider.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active = YES;
            [divider.heightAnchor constraintEqualToConstant:1].active = YES;
        }
        [stack addArrangedSubview:row];
        [row.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active = YES;
    }
    return box;
}

- (NSStackView *)rowWithName:(NSString *)name control:(NSView *)control status:(NSTextField *)status {
    NSTextField *label = [NSTextField labelWithString:name];
    label.font = [NSFont systemFontOfSize:13 weight:NSFontWeightMedium];
    NSStackView *labels = [NSStackView stackViewWithViews:status ? @[label, status] : @[label]];
    labels.orientation = NSUserInterfaceLayoutOrientationVertical;
    labels.alignment = NSLayoutAttributeLeading;
    labels.spacing = 2;
    NSView *spacer = [NSView new];
    [spacer setContentHuggingPriority:NSLayoutPriorityDefaultLow
        forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSStackView *row = [NSStackView stackViewWithViews:@[labels, spacer, control]];
    row.alignment = NSLayoutAttributeCenterY;
    [row.heightAnchor constraintGreaterThanOrEqualToConstant:34].active = YES;
    return row;
}

- (NSStackView *)widgetRow:(NSString *)name identifier:(NSString *)identifier {
    NSSwitch *toggle = [NSSwitch new];
    toggle.controlSize = NSControlSizeSmall;
    toggle.identifier = identifier;
    toggle.accessibilityLabel = [@"Chặn widget " stringByAppendingString:name];
    toggle.target = self;
    toggle.action = @selector(toggleWidget:);
    toggle.enabled = NO;
    NSTextField *status = [NSTextField labelWithString:@"Đang đọc trạng thái…"];
    status.font = [NSFont systemFontOfSize:11];
    status.textColor = NSColor.secondaryLabelColor;
    self.switches[identifier] = toggle;
    self.statuses[identifier] = status;
    return [self rowWithName:name control:toggle status:status];
}

- (NSStackView *)ruleRow:(NSString *)name identifier:(NSString *)identifier {
    NSStackView *row = [self widgetRow:name identifier:identifier];
    NSSwitch *toggle = self.switches[identifier];
    toggle.accessibilityLabel = name;
    toggle.action = @selector(toggleRule:);
    return row;
}

- (NSStackView *)systemRow:(NSString *)name action:(SEL)action {
    NSButton *button = [NSButton buttonWithTitle:@"Mở" target:self action:action];
    button.controlSize = NSControlSizeSmall;
    button.accessibilityLabel = [@"Mở Cài đặt " stringByAppendingString:name];
    return [self rowWithName:name control:button status:nil];
}

- (void)toggleWidget:(NSSwitch *)sender {
    sender.enabled = NO;
    self.send(@{@"command": @"setWidgetBlock", @"id": sender.identifier,
                @"blocked": @(sender.state == NSControlStateValueOn)});
}

- (void)toggleRule:(NSSwitch *)sender {
    sender.enabled = NO;
    self.send(@{@"command": @"setGuardRule", @"id": sender.identifier,
                @"enabled": @(sender.state == NSControlStateValueOn)});
}

- (void)refreshRules:(NSArray<NSDictionary *> *)rules {
    NSDictionary *running = @{@"siri": @"Siri vẫn đang chạy", @"cuaDriver": @"Cua Driver đang chạy",
                              @"lima": @"Máy ảo đang chạy",
                              @"controlCenter": @"Control Center đang trên 250 MB",
                              @"staleTests": @"Có tiến trình test bị bỏ quên",
                              @"pythonServer": @"http.server đang chạy", @"adguard": @"AdGuard vẫn đang chạy"};
    for (NSDictionary *rule in rules) {
        NSString *identifier = rule[@"id"];
        NSSwitch *toggle = self.switches[identifier];
        NSTextField *status = self.statuses[identifier];
        if (!toggle) continue;
        BOOL enabled = [rule[@"enabled"] boolValue];
        toggle.enabled = YES;
        toggle.state = enabled ? NSControlStateValueOn : NSControlStateValueOff;
        BOOL isRunning = [rule[@"running"] boolValue];
        status.hidden = !isRunning;
        status.stringValue = running[identifier] ?: @"";
        toggle.accessibilityHelp = status.hidden ? nil : status.stringValue;
    }
}

- (void)refresh:(NSArray<NSDictionary *> *)widgets rules:(NSArray<NSDictionary *> *)rules
        message:(NSString *)message {
    [self refreshRules:rules];
    for (NSDictionary *widget in widgets) {
        NSSwitch *toggle = self.switches[widget[@"id"]];
        NSTextField *status = self.statuses[widget[@"id"]];
        BOOL available = [widget[@"available"] boolValue];
        BOOL blocked = [widget[@"blocked"] boolValue];
        toggle.enabled = available;
        toggle.state = blocked ? NSControlStateValueOn : NSControlStateValueOff;
        BOOL stillRunning = blocked && [widget[@"running"] boolValue];
        status.hidden = available && !stillRunning;
        if (!available) status.stringValue = @"Widget chưa khả dụng";
        else if (stillRunning) status.stringValue = @"Tiến trình vẫn đang chạy";
        toggle.accessibilityHelp = status.hidden ? nil : status.stringValue;
    }
    self.message.stringValue = message ?: @"";
    self.message.hidden = !message.length;
}

- (void)openSiri {
    [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:
        @"x-apple.systempreferences:com.apple.Siri-Settings.extension"]];
}

- (void)openScreenTime {
    [NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:
        @"x-apple.systempreferences:com.apple.Screen-Time-Settings.extension"]];
}

@end

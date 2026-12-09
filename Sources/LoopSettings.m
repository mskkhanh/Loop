#import "LoopSettings.h"
#import "LoopLayout.h"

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

    NSBox *widgets = LoopGroup(@[
        [self widgetRow:@"Lời nhắc" identifier:@"reminders"],
        [self widgetRow:@"Ghi chú" identifier:@"notes"],
        [self widgetRow:@"Nhật ký" identifier:@"journal"],
        [self widgetRow:@"Chứng khoán" identifier:@"stocks"],
        [self widgetRow:@"Screen Time" identifier:@"screenTime"],
        [self widgetRow:@"Ảnh (Kỷ niệm)" identifier:@"photos"],
        [self widgetRow:@"Nhà (Home)" identifier:@"home"],
    ]);
    NSBox *automation = LoopGroup(@[
        [self ruleRow:@"Tắt Siri (không đụng Spotlight)" identifier:@"siri"],
        [self ruleRow:@"Tắt Cua Driver khi không ai gọi" identifier:@"cuaDriver"],
        [self ruleRow:@"Tắt máy ảo Lima khi không dùng 5 phút" identifier:@"lima"],
        [self ruleRow:@"Khởi động lại Control Center khi phình to" identifier:@"controlCenter"],
        [self ruleRow:@"Tắt tiến trình test bị bỏ quên" identifier:@"staleTests"],
        [self ruleRow:@"Tắt Python http.server khi không dùng 5 phút" identifier:@"pythonServer"],
        [self ruleRow:@"Chặn AdGuard chạy nền" identifier:@"adguard"],
    ]);
    NSBox *system = LoopGroup(@[
        [self systemRow:@"Siri" action:@selector(openSiri)],
        [self systemRow:@"Screen Time" action:@selector(openScreenTime)],
    ]);
    _message = [NSTextField wrappingLabelWithString:@""];
    _message.textColor = NSColor.secondaryLabelColor;
    _message.font = [NSFont systemFontOfSize:11];
    _message.preferredMaxLayoutWidth = 328;
    _message.hidden = YES;

    NSTextField *widgetHeading = LoopHeading(@"Chặn widget");
    NSTextField *automationHeading = LoopHeading(@"Tự động tắt");
    NSTextField *systemHeading = LoopHeading(@"Cài đặt macOS");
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
    return LoopRow(name, toggle, status);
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
    return LoopRow(name, button, nil);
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

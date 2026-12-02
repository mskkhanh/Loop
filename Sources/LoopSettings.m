#import "LoopSettings.h"

@interface LoopSettings ()
@property (nonatomic, copy) void (^send)(NSDictionary *);
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSSwitch *> *switches;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSTextField *> *statuses;
@property (nonatomic, strong) NSTextField *message;
@end

@implementation LoopSettings

- (instancetype)initWithSend:(void (^)(NSDictionary *))send {
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 430, 326)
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

    NSTextField *header = [NSTextField labelWithString:@"Chặn widget"];
    header.font = [NSFont systemFontOfSize:15 weight:NSFontWeightSemibold];
    NSTextField *system = [NSTextField labelWithString:@"Cài đặt macOS"];
    system.font = [NSFont systemFontOfSize:15 weight:NSFontWeightSemibold];
    _message = [NSTextField wrappingLabelWithString:@""];
    _message.textColor = NSColor.secondaryLabelColor;
    _message.font = [NSFont systemFontOfSize:12];
    _message.preferredMaxLayoutWidth = 382;
    _message.hidden = YES;

    NSStackView *content = [NSStackView stackViewWithViews:@[
        header,
        [self widgetRow:@"Lời nhắc" identifier:@"reminders"],
        [self widgetRow:@"Ghi chú" identifier:@"notes"],
        [self widgetRow:@"Nhật ký" identifier:@"journal"],
        _message,
        system,
        [self systemRow:@"Siri" action:@selector(openSiri)],
        [self systemRow:@"Screen Time" action:@selector(openScreenTime)],
    ]];
    content.orientation = NSUserInterfaceLayoutOrientationVertical;
    content.alignment = NSLayoutAttributeLeading;
    content.spacing = 12;
    content.translatesAutoresizingMaskIntoConstraints = NO;
    [window.contentView addSubview:content];
    [NSLayoutConstraint activateConstraints:@[
        [content.topAnchor constraintEqualToAnchor:window.contentView.topAnchor constant:20],
        [content.leadingAnchor constraintEqualToAnchor:window.contentView.leadingAnchor constant:22],
        [content.trailingAnchor constraintEqualToAnchor:window.contentView.trailingAnchor constant:-22],
        [content.bottomAnchor constraintLessThanOrEqualToAnchor:window.contentView.bottomAnchor constant:-12],
    ]];
    [window center];
    return self;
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
    [row.widthAnchor constraintEqualToConstant:386].active = YES;
    return row;
}

- (NSStackView *)widgetRow:(NSString *)name identifier:(NSString *)identifier {
    NSSwitch *toggle = [NSSwitch new];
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

- (NSStackView *)systemRow:(NSString *)name action:(SEL)action {
    NSButton *button = [NSButton buttonWithTitle:@"Mở Cài đặt" target:self action:action];
    button.accessibilityLabel = [@"Mở Cài đặt " stringByAppendingString:name];
    return [self rowWithName:name control:button status:nil];
}

- (void)toggleWidget:(NSSwitch *)sender {
    sender.enabled = NO;
    self.send(@{@"command": @"setWidgetBlock", @"id": sender.identifier,
                @"blocked": @(sender.state == NSControlStateValueOn)});
}

- (void)refresh:(NSArray<NSDictionary *> *)widgets message:(NSString *)message {
    for (NSDictionary *widget in widgets) {
        NSSwitch *toggle = self.switches[widget[@"id"]];
        NSTextField *status = self.statuses[widget[@"id"]];
        BOOL available = [widget[@"available"] boolValue];
        BOOL blocked = [widget[@"blocked"] boolValue];
        toggle.enabled = available;
        toggle.state = blocked ? NSControlStateValueOn : NSControlStateValueOff;
        if (!available) status.stringValue = @"macOS chưa đăng ký widget";
        else if (!blocked) status.stringValue = @"Cho phép widget";
        else if ([widget[@"running"] boolValue]) status.stringValue = @"Đã đặt chặn · Tiến trình còn chạy";
        else status.stringValue = @"Đã chặn";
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

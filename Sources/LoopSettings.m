#import "LoopSettings.h"
#import "LoopFocusFormat.h"
#import "LoopLayout.h"

@implementation LoopSettings {
    void (^_send)(NSDictionary *);
    NSMutableDictionary<NSString *, NSButton *> *_widgets;
    NSMutableDictionary<NSString *, LoopToggle *> *_rules;
    NSMutableDictionary<NSString *, NSString *> *_errors;
    NSMutableSet<NSString *> *_pending;
    NSArray<NSDictionary *> *_widgetState;
    NSTextField *_message;
}

- (instancetype)initWithWidth:(CGFloat)width send:(void (^)(NSDictionary *))send {
    self = [super initWithFrame:NSZeroRect];
    if (!self) return nil;

    _send = [send copy];
    _widgets = [NSMutableDictionary dictionary];
    _rules = [NSMutableDictionary dictionary];
    _errors = [NSMutableDictionary dictionary];
    _pending = [NSMutableSet set];

    NSStackView *widgets = LoopPlainGroup(@[]);
    widgets.spacing = 5;
    LoopWrapChips(widgets, @[
        [self widgetChip:@"Lời nhắc" identifier:@"reminders"],
        [self widgetChip:@"Ghi chú" identifier:@"notes"],
        [self widgetChip:@"Nhật ký" identifier:@"journal"],
        [self widgetChip:@"Chứng khoán" identifier:@"stocks"],
        [self widgetChip:@"Screen Time" identifier:@"screenTime"],
        [self widgetChip:@"Ảnh" identifier:@"photos"],
        [self widgetChip:@"Nhà" identifier:@"home"],
    ], width);
    NSArray<NSStackView *> *rows = @[
        [self ruleRow:@"Siri" identifier:@"siri" help:@"Tắt Siri (không đụng Spotlight)"],
        [self ruleRow:@"Cua Driver" identifier:@"cuaDriver" help:@"Tắt Cua Driver khi không ai gọi"],
        [self ruleRow:@"Lima" identifier:@"lima" help:@"Tắt máy ảo Lima khi không dùng 5 phút"],
        [self ruleRow:@"Control Center" identifier:@"controlCenter" help:@"Khởi động lại Control Center khi phình to"],
        [self ruleRow:@"Test treo" identifier:@"staleTests" help:@"Tắt tiến trình test bị bỏ quên"],
        [self ruleRow:@"http.server" identifier:@"pythonServer" help:@"Tắt Python http.server khi không dùng 5 phút"],
        [self ruleRow:@"AdGuard" identifier:@"adguard" help:@"Chặn AdGuard chạy nền"],
    ];
    NSStackView *left = LoopPlainGroup([rows subarrayWithRange:NSMakeRange(0, 4)]);
    NSStackView *right = LoopPlainGroup([rows subarrayWithRange:NSMakeRange(4, 3)]);
    NSStackView *automation = [NSStackView stackViewWithViews:@[left, right]];
    automation.alignment = NSLayoutAttributeTop;
    automation.distribution = NSStackViewDistributionFillEqually;
    automation.spacing = 18;

    _message = LoopLabel(@"", LoopNoteSize, NSColor.secondaryLabelColor);
    _message.lineBreakMode = NSLineBreakByTruncatingTail;
    [_message setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow
        forOrientation:NSLayoutConstraintOrientationHorizontal];
    _message.hidden = YES;

    self.orientation = NSUserInterfaceLayoutOrientationVertical;
    self.alignment = NSLayoutAttributeLeading;
    self.spacing = 3;
    for (NSView *view in @[LoopLabel(@"Chặn widget", LoopNoteSize, NSColor.secondaryLabelColor), widgets,
                           LoopLabel(@"Tự động tắt", LoopNoteSize, NSColor.secondaryLabelColor), automation, _message]) {
        [self addArrangedSubview:view];
    }
    [self setCustomSpacing:7 afterView:widgets];
    for (NSView *view in @[widgets, automation, _message]) {
        [view.widthAnchor constraintEqualToAnchor:self.widthAnchor].active = YES;
    }
    return self;
}

- (NSButton *)widgetChip:(NSString *)name identifier:(NSString *)identifier {
    NSButton *chip = [NSButton buttonWithTitle:name target:self action:@selector(toggleWidget:)];
    [chip setButtonType:NSButtonTypePushOnPushOff];
    chip.bordered = NO;
    chip.focusRingType = NSFocusRingTypeNone;
    ((NSButtonCell *)chip.cell).highlightsBy = NSNoCellMask;
    ((NSButtonCell *)chip.cell).showsStateBy = NSNoCellMask;
    chip.enabled = NO;
    chip.identifier = identifier;
    chip.accessibilityLabel = [@"Chặn widget " stringByAppendingString:name];
    chip.toolTip = chip.accessibilityHelp = @"Đang đọc trạng thái…";
    LoopSetButtonTitle(chip, LoopNoteSize, NSColor.secondaryLabelColor);
    LoopStyleInput(chip);
    [chip.widthAnchor constraintEqualToConstant:ceil(chip.attributedTitle.size.width) + 14].active = YES;
    [chip.heightAnchor constraintEqualToConstant:LoopSettingsRowHeight].active = YES;
    _widgets[identifier] = chip;
    return chip;
}

- (NSStackView *)ruleRow:(NSString *)name identifier:(NSString *)identifier help:(NSString *)help {
    LoopToggle *toggle = [[LoopToggle alloc] initWithFrame:NSZeroRect];
    toggle.identifier = identifier;
    toggle.accessibilityLabel = help;
    toggle.target = self;
    toggle.action = @selector(toggleRule:);
    toggle.enabled = NO;
    toggle.toolTip = toggle.accessibilityHelp = [help stringByAppendingString:@"\nĐang đọc trạng thái…"];
    _rules[identifier] = toggle;
    NSStackView *row = LoopRow(name, toggle);
    row.toolTip = toggle.toolTip;
    return row;
}

- (void)toggleWidget:(NSButton *)sender {
    sender.enabled = NO;
    sender.toolTip = sender.accessibilityHelp = @"Đang cập nhật…";
    [_pending addObject:sender.identifier];
    _send(@{@"command": @"setWidgetBlock", @"id": sender.identifier,
            @"blocked": @(sender.state == NSControlStateValueOn)});
}

- (void)toggleRule:(LoopToggle *)sender {
    sender.enabled = NO;
    NSString *help = [sender.accessibilityLabel stringByAppendingString:@"\nĐang cập nhật…"];
    sender.superview.toolTip = sender.toolTip = sender.accessibilityHelp = help;
    [_pending addObject:sender.identifier];
    _send(@{@"command": @"setGuardRule", @"id": sender.identifier,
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
        if ([_pending containsObject:identifier]) continue;
        LoopToggle *toggle = _rules[identifier];
        if (!toggle) continue;
        toggle.enabled = YES;
        toggle.state = [rule[@"enabled"] boolValue] ? NSControlStateValueOn : NSControlStateValueOff;
        NSMutableArray *help = [NSMutableArray arrayWithObject:toggle.accessibilityLabel];
        if ([rule[@"running"] boolValue] && running[identifier]) [help addObject:running[identifier]];
        if (_errors[identifier]) [help addObject:_errors[identifier]];
        toggle.superview.toolTip = toggle.toolTip = toggle.accessibilityHelp = [help componentsJoinedByString:@"\n"];
    }
}

- (void)refresh:(NSDictionary *)state {
    NSString *changed = state[@"changed"];
    NSString *message = state[@"widgetMessage"];
    if (changed) {
        [_pending removeObject:changed];
        _errors[changed] = message.length ? message : nil;
    }
    [self refreshRules:state[@"rules"]];
    if (state[@"widgets"]) _widgetState = state[@"widgets"];
    NSMutableArray<NSString *> *unavailable = [NSMutableArray array];
    for (NSDictionary *widget in _widgetState) {
        NSString *identifier = widget[@"id"];
        NSButton *chip = _widgets[identifier];
        if (!chip || [_pending containsObject:identifier]) continue;
        BOOL available = [widget[@"available"] boolValue];
        BOOL blocked = [widget[@"blocked"] boolValue];
        chip.enabled = available;
        chip.state = blocked ? NSControlStateValueOn : NSControlStateValueOff;
        LoopSetButtonTitle(chip, LoopNoteSize, blocked ? NSColor.labelColor : NSColor.secondaryLabelColor);
        LoopStyleInput(chip);
        if (blocked) {
            chip.layer.backgroundColor = [LoopAccentColor() colorWithAlphaComponent:0.12].CGColor;
            chip.layer.borderColor = [LoopAccentColor() colorWithAlphaComponent:0.35].CGColor;
        }
        NSMutableArray *help = [NSMutableArray array];
        if (!available) {
            [help addObject:@"Widget chưa khả dụng"];
            [unavailable addObject:chip.title];
        } else if (blocked && [widget[@"running"] boolValue]) {
            [help addObject:@"Tiến trình vẫn đang chạy"];
        }
        if (_errors[identifier]) [help addObject:_errors[identifier]];
        chip.toolTip = chip.accessibilityHelp = help.count ? [help componentsJoinedByString:@"\n"] : nil;
    }

    NSString *notice = _errors.allValues.firstObject;
    if (!notice && unavailable.count) {
        notice = [@"Widget chưa khả dụng: " stringByAppendingString:[unavailable componentsJoinedByString:@", "]];
    }
    _message.stringValue = notice ?: @"";
    _message.toolTip = notice;
    _message.hidden = !notice.length;
}

@end

#import "LoopLayout.h"

NSTextField *LoopHeading(NSString *name) {
    NSTextField *label = [NSTextField labelWithString:name];
    label.font = [NSFont systemFontOfSize:12 weight:NSFontWeightSemibold];
    label.textColor = NSColor.secondaryLabelColor;
    return label;
}

void LoopStyleInput(NSTextField *field) {
    field.bordered = NO;
    field.bezeled = NO;
    field.drawsBackground = NO;
    field.focusRingType = NSFocusRingTypeNone;
    field.wantsLayer = YES;
    field.layer.cornerRadius = 6;
    field.layer.backgroundColor = NSColor.blackColor.CGColor;
}

NSTextView *LoopActiveFieldEditor(NSWindow *window) {
    NSResponder *responder = window.firstResponder;
    if (![responder isKindOfClass:NSTextView.class]) return nil;
    NSTextView *editor = (NSTextView *)responder;
    return editor.isFieldEditor && editor.isEditable ? editor : nil;
}

BOOL LoopPerformEditingKeyEquivalent(NSEvent *event, NSWindow *window) {
    NSEventModifierFlags modifiers = event.modifierFlags & (NSEventModifierFlagCommand |
        NSEventModifierFlagOption | NSEventModifierFlagControl | NSEventModifierFlagShift);
    if (modifiers != NSEventModifierFlagCommand) return NO;
    NSTextView *editor = LoopActiveFieldEditor(window);
    NSString *key = event.charactersIgnoringModifiers.lowercaseString;
    if (!editor || key.length != 1) return NO;
    switch ([key characterAtIndex:0]) {
        case 'a': [editor selectAll:nil]; return YES;
        case 'c': [editor copy:nil]; return YES;
        case 'v': [editor paste:nil]; return YES;
        case 'x': [editor cut:nil]; return YES;
        case 'z': [editor.undoManager undo]; return YES;
        default: return NO;
    }
}

NSBox *LoopGroup(NSArray<NSStackView *> *rows) {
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

NSStackView *LoopPlainGroup(NSArray<NSStackView *> *rows) {
    NSStackView *stack = [NSStackView stackViewWithViews:rows];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.alignment = NSLayoutAttributeLeading;
    stack.spacing = 0;
    for (NSStackView *row in rows) [row.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active = YES;
    return stack;
}

NSStackView *LoopRow(NSString *name, NSView *control, NSTextField *status) {
    NSTextField *label = [NSTextField labelWithString:name];
    label.font = [NSFont systemFontOfSize:13 weight:NSFontWeightMedium];
    // A long name is cut instead of widening the window.
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    [label setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow
        forOrientation:NSLayoutConstraintOrientationHorizontal];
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

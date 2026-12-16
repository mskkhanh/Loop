#import "LoopLayout.h"

static const CGFloat InputBackgroundWhite = 0.13;

@interface LoopTaskCell : NSTextFieldCell
- (NSRect)textRect:(NSRect)rect;
@end

@implementation LoopTaskCell
- (NSRect)textRect:(NSRect)rect {
    // AppKit adds 2 points of horizontal text padding inside a borderless cell.
    rect = NSInsetRect(rect, 8 - 2, 0);
    CGFloat height = ceil([[NSLayoutManager new] defaultLineHeightForFont:self.font ?: [NSFont systemFontOfSize:13]]);
    CGFloat extra = NSHeight(rect) - height;
    if (extra > 0) {
        rect.origin.y += floor(extra / 2);
        rect.size.height = height;
    }
    return rect;
}

- (NSRect)drawingRectForBounds:(NSRect)rect {
    return [self textRect:[super drawingRectForBounds:rect]];
}

- (void)selectWithFrame:(NSRect)rect inView:(NSView *)view editor:(NSText *)editor delegate:(id)delegate
                  start:(NSInteger)start length:(NSInteger)length {
    [super selectWithFrame:[self textRect:rect] inView:view editor:editor delegate:delegate start:start length:length];
}

- (void)editWithFrame:(NSRect)rect inView:(NSView *)view editor:(NSText *)editor delegate:(id)delegate event:(NSEvent *)event {
    [super editWithFrame:[self textRect:rect] inView:view editor:editor delegate:delegate event:event];
}
@end

// The cell's own placeholder stays on screen under text that an input method has not committed yet
// (Vietnamese Telex, VNI), so the field draws it as a label and hides it as soon as the editor holds anything.
@implementation LoopTaskField {
    NSTextField *_prompt;
}

+ (Class)cellClass { return LoopTaskCell.class; }

- (instancetype)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.editable = YES;
        self.selectable = YES;
        self.bordered = NO;
        self.bezeled = NO;
        self.drawsBackground = NO;
        self.focusRingType = NSFocusRingTypeNone;
        NSTextFieldCell *cell = (NSTextFieldCell *)self.cell;
        cell.usesSingleLineMode = YES;
        cell.scrollable = YES;
        _prompt = [NSTextField labelWithString:@""];
        _prompt.textColor = [NSColor colorWithWhite:1 alpha:0.35];
        _prompt.lineBreakMode = NSLineBreakByTruncatingTail;
        [_prompt setAccessibilityElement:NO];
        [self addSubview:_prompt];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(storageChanged:)
            name:NSTextStorageDidProcessEditingNotification object:nil];
    }
    return self;
}

- (NSString *)placeholderString { return _prompt.stringValue; }

- (void)setPlaceholderString:(NSString *)placeholder {
    _prompt.stringValue = placeholder ?: @"";
    self.accessibilityPlaceholderValue = placeholder;
}

// The field editor sits inside the field, also when currentEditor does not report it.
static NSTextView *EditorInside(NSView *view) {
    for (NSView *child in view.subviews) {
        if ([child isKindOfClass:NSTextView.class]) return (NSTextView *)child;
        NSTextView *editor = EditorInside(child);
        if (editor) return editor;
    }
    return nil;
}

- (NSString *)typedText {
    NSText *editor = self.currentEditor ?: EditorInside(self);
    return [(editor ? editor.string : self.stringValue) copy];
}

- (void)updatePrompt {
    _prompt.hidden = self.typedText.length > 0;
}

// Watch the text itself: text put in without the usual change notification still hides the hint.
- (void)storageChanged:(NSNotification *)notification {
    // TextKit 2 editors have no layout manager, so compare the storage with the editor's own.
    NSText *editor = self.currentEditor ?: EditorInside(self);
    if ([editor isKindOfClass:NSTextView.class] && ((NSTextView *)editor).textStorage == notification.object) {
        [self updatePrompt];
    }
}

- (void)setStringValue:(NSString *)value {
    [super setStringValue:value];
    [self updatePrompt];
}

- (void)textDidEndEditing:(NSNotification *)notification {
    [super textDidEndEditing:notification];
    [self updatePrompt];
}

- (BOOL)abortEditing {
    BOOL aborted = [super abortEditing];
    [self updatePrompt];
    return aborted;
}

- (void)layout {
    [super layout];
    _prompt.font = self.font;
    _prompt.alignment = self.alignment;
    _prompt.frame = [(LoopTaskCell *)self.cell textRect:self.bounds];
}

- (NSView *)hitTest:(NSPoint)point {
    NSView *view = [super hitTest:point];
    return view == _prompt ? self : view;
}

- (NSEdgeInsets)alignmentRectInsets { return NSEdgeInsetsMake(0, 0, 0, 0); }
@end

NSTextField *LoopHeading(NSString *name) {
    NSTextField *label = [NSTextField labelWithString:name];
    label.font = [NSFont systemFontOfSize:12 weight:NSFontWeightSemibold];
    label.textColor = NSColor.secondaryLabelColor;
    return label;
}

void LoopStyleInput(NSView *view) {
    view.wantsLayer = YES;
    view.layer.cornerRadius = 7;
    view.layer.backgroundColor = [NSColor colorWithWhite:InputBackgroundWhite alpha:1].CGColor;
    view.layer.borderWidth = 0.5;
    view.layer.borderColor = [NSColor colorWithWhite:1 alpha:0.08].CGColor;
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

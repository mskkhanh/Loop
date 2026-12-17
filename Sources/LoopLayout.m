#import "LoopLayout.h"
#import <objc/runtime.h>

#import "LoopFocusFormat.h"

const CGFloat LoopCornerRadius = 7, LoopBackgroundWhite = 0.10;
const CGFloat LoopLabelSize = 12, LoopNoteSize = 11, LoopSettingsRowHeight = 24;

@implementation LoopToggle

- (instancetype)initWithFrame:(NSRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    [self setButtonType:NSButtonTypeSwitch];
    self.focusRingType = NSFocusRingTypeNone;
    self.title = @"";
    self.bordered = NO;
    [self.widthAnchor constraintEqualToConstant:26].active = YES;
    [self.heightAnchor constraintEqualToConstant:15].active = YES;
    return self;
}

- (NSEdgeInsets)alignmentRectInsets { return NSEdgeInsetsZero; }

- (BOOL)becomeFirstResponder {
    self.needsDisplay = YES;
    return [super becomeFirstResponder];
}

- (BOOL)resignFirstResponder {
    self.needsDisplay = YES;
    return [super resignFirstResponder];
}

- (void)drawRect:(NSRect)dirtyRect {
    BOOL on = self.state == NSControlStateValueOn;
    NSColor *track = on ? LoopAccentColor() : [NSColor colorWithWhite:0.23 alpha:1];
    BOOL focused = self.window.firstResponder == self && self.window.isKeyWindow;
    CGFloat opacity = self.enabled ? 1 : 0.4;
    [[track colorWithAlphaComponent:opacity] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:7.5 yRadius:7.5] fill];
    if (focused) {
        [[NSColor.whiteColor colorWithAlphaComponent:0.7] setStroke];
        [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(self.bounds, 0.5, 0.5) xRadius:7 yRadius:7] stroke];
    }
    [[NSColor.whiteColor colorWithAlphaComponent:opacity] setFill];
    CGFloat x = on ? NSMaxX(self.bounds) - 13 : NSMinX(self.bounds) + 2;
    [[NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x, NSMidY(self.bounds) - 5.5, 11, 11)] fill];
}

@end

@interface LoopTaskCell : NSTextFieldCell
- (NSRect)textRect:(NSRect)rect;
@end

@interface LoopTaskField (Editing)
- (void)setEditing:(BOOL)editing;
@end

@implementation LoopTaskCell

// One TextKit 1 editor for all these fields in a window. With the shared TextKit 2 editor a second caret
// could stay behind while a Vietnamese input tool (OpenKey) replaced characters as they were typed.
- (NSTextView *)fieldEditorForView:(NSView *)view {
    static const char key;
    NSWindow *window = view.window;
    if (!window) return nil;
    NSTextView *editor = objc_getAssociatedObject(window, &key);
    if (!editor) {
        editor = [[NSTextView alloc] initUsingTextLayoutManager:NO];
        editor.fieldEditor = YES;
        objc_setAssociatedObject(window, &key, editor, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return editor;
}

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
    [(LoopTaskField *)self.controlView setEditing:YES];
}

- (void)editWithFrame:(NSRect)rect inView:(NSView *)view editor:(NSText *)editor delegate:(id)delegate event:(NSEvent *)event {
    [super editWithFrame:[self textRect:rect] inView:view editor:editor delegate:delegate event:event];
    [(LoopTaskField *)self.controlView setEditing:YES];
}

- (void)endEditing:(NSText *)editor {
    [super endEditing:editor];
    [(LoopTaskField *)self.controlView setEditing:NO];
}
@end

// The hint is a label of the field's own, and it is gone for as long as the field is being edited: text that
// an input method or OpenKey puts in does not always report itself, so the hint never waits for it.
@implementation LoopTaskField {
    NSTextField *_prompt;
    BOOL _editing;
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
    _prompt.hidden = _editing || self.stringValue.length > 0;
}

- (void)setEditing:(BOOL)editing {
    _editing = editing;
    LoopSetOutlineActive(self, editing);
    // Reading stringValue while editing would commit a half-typed syllable.
    if (editing) _prompt.hidden = YES;
    else [self updatePrompt];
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
    [self setEditing:NO];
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

NSTextField *LoopLabel(NSString *text, CGFloat size, NSColor *color) {
    NSTextField *label = [NSTextField labelWithString:text];
    label.font = [NSFont systemFontOfSize:size];
    label.textColor = color;
    return label;
}

void LoopSetButtonTitle(NSButton *button, CGFloat size, NSColor *color) {
    button.attributedTitle = [[NSAttributedString alloc] initWithString:button.title
        attributes:@{NSFontAttributeName: [NSFont systemFontOfSize:size], NSForegroundColorAttributeName: color}];
}

void LoopStyleInput(NSView *view) {
    view.wantsLayer = YES;
    view.layer.cornerRadius = LoopCornerRadius;
    view.layer.backgroundColor = [NSColor colorWithWhite:LoopBackgroundWhite alpha:1].CGColor;
    view.layer.borderWidth = 0.5;
    view.layer.borderColor = [NSColor colorWithWhite:1 alpha:0.08].CGColor;
}

void LoopSetOutlineActive(NSView *view, BOOL active) {
    view.layer.borderColor = [NSColor colorWithWhite:1 alpha:active ? 0.35 : 0.2].CGColor;
}

void LoopStyleOutline(NSView *view) {
    view.wantsLayer = YES;
    view.layer.cornerRadius = LoopCornerRadius;
    view.layer.backgroundColor = NSColor.clearColor.CGColor;
    view.layer.borderWidth = 1;
    LoopSetOutlineActive(view, NO);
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

NSStackView *LoopPlainGroup(NSArray<NSView *> *rows) {
    NSStackView *stack = [NSStackView stackViewWithViews:rows];
    stack.orientation = NSUserInterfaceLayoutOrientationVertical;
    stack.alignment = NSLayoutAttributeLeading;
    stack.spacing = 0;
    for (NSView *row in rows) [row.widthAnchor constraintEqualToAnchor:stack.widthAnchor].active = YES;
    return stack;
}

NSStackView *LoopRow(NSString *name, NSView *control) {
    NSTextField *label = LoopLabel(name, LoopLabelSize, NSColor.labelColor);
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    [label setContentCompressionResistancePriority:NSLayoutPriorityDefaultLow
        forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSView *spacer = [NSView new];
    [spacer setContentHuggingPriority:NSLayoutPriorityDefaultLow
        forOrientation:NSLayoutConstraintOrientationHorizontal];
    NSStackView *row = [NSStackView stackViewWithViews:@[label, spacer, control]];
    row.distribution = NSStackViewDistributionFill;
    row.alignment = NSLayoutAttributeCenterY;
    row.spacing = 4;
    [row.heightAnchor constraintEqualToConstant:LoopSettingsRowHeight].active = YES;
    return row;
}

void LoopWrapChips(NSStackView *group, NSArray<NSView *> *chips, CGFloat availableWidth) {
    const CGFloat gap = 5;
    NSStackView *row = nil;
    CGFloat usedWidth = 0;
    for (NSView *chip in chips) {
        CGFloat width = ceil(chip.fittingSize.width);
        if (!row || usedWidth + width > availableWidth) {
            row = [NSStackView new];
            row.alignment = NSLayoutAttributeCenterY;
            row.spacing = gap;
            [group addArrangedSubview:row];
            usedWidth = 0;
        }
        [row addArrangedSubview:chip];
        usedWidth += width + gap;
    }
}

#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface LoopTaskField : NSTextField
// What is on screen: the editor's text while there is one, even if the cell has not been told about it.
@property (nonatomic, readonly) NSString *typedText;
@end

@interface LoopToggle : NSButton
@end

extern const CGFloat LoopCornerRadius, LoopBackgroundWhite, LoopLabelSize, LoopNoteSize, LoopSettingsRowHeight;

NSTextField *LoopLabel(NSString *text, CGFloat size, NSColor *color);
void LoopSetButtonTitle(NSButton *button, CGFloat size, NSColor *color);
void LoopStyleInput(NSView *view);
// Text fields and their buttons: a grey 1-point border and no fill, a little brighter while in use.
void LoopStyleOutline(NSView *view);
void LoopSetOutlineActive(NSView *view, BOOL active);
NSTextView *_Nullable LoopActiveFieldEditor(NSWindow *window);
BOOL LoopPerformEditingKeyEquivalent(NSEvent *event, NSWindow *window);
NSStackView *LoopPlainGroup(NSArray<NSView *> *rows);
NSStackView *LoopRow(NSString *name, NSView *control);
void LoopWrapChips(NSStackView *group, NSArray<NSView *> *chips, CGFloat availableWidth);

NS_ASSUME_NONNULL_END

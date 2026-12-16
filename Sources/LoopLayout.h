#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface LoopTaskField : NSTextField
@end

// Shared pieces of the dark settings-style windows: a small heading, a rounded group of rows and a row.
NSTextField *LoopHeading(NSString *name);
void LoopStyleInput(NSView *view);
NSTextView *_Nullable LoopActiveFieldEditor(NSWindow *window);
BOOL LoopPerformEditingKeyEquivalent(NSEvent *event, NSWindow *window);
NSBox *LoopGroup(NSArray<NSStackView *> *rows);
// The same rows without the frame, the fill or the dividers.
NSStackView *LoopPlainGroup(NSArray<NSStackView *> *rows);
NSStackView *LoopRow(NSString *name, NSView *control, NSTextField *_Nullable status);

NS_ASSUME_NONNULL_END

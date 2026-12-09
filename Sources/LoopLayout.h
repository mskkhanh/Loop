#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

// Shared pieces of the dark settings-style windows: a small heading, a rounded group of rows and a row.
NSTextField *LoopHeading(NSString *name);
NSBox *LoopGroup(NSArray<NSStackView *> *rows);
NSStackView *LoopRow(NSString *name, NSView *control, NSTextField *_Nullable status);

NS_ASSUME_NONNULL_END

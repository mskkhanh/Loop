#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN

// The small black box with the emoji grid. It never takes the keyboard from the app the user is typing in.
@interface LoopEmojiPalette : NSObject
@property (nonatomic, copy, nullable) void (^onPick)(NSUInteger index);
@property (nonatomic, copy, nullable) void (^onHover)(NSUInteger index);
@property (nonatomic, readonly) BOOL visible;
@property (nonatomic, readonly) NSUInteger columns;
// Shows the items below the caret (a rectangle in screen coordinates, origin at the bottom left), or above it when the
// screen has no room below. Once the box is shown it keeps its place, so only the items change while the user types.
- (void)showItems:(NSArray<NSString *> *)items selected:(NSUInteger)selected nearCaret:(NSRect)caret;
- (void)showItems:(NSArray<NSString *> *)items selected:(NSUInteger)selected;
- (void)setSelected:(NSUInteger)selected;
- (void)hide;
- (BOOL)containsPoint:(NSPoint)point;   // a screen point, origin at the bottom left
@end

NS_ASSUME_NONNULL_END

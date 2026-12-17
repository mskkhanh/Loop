#import "LoopEmojiPalette.h"

static const NSUInteger Columns = 8;
static const CGFloat Cell = 28, Margin = 5, Gap = 2;

@interface LoopEmojiGrid : NSView
@property (nonatomic, copy) NSArray<NSString *> *items;
@property (nonatomic) NSUInteger selected;
@property (nonatomic, copy) void (^onPick)(NSUInteger);
@property (nonatomic, copy) void (^onHover)(NSUInteger);
@end

@implementation LoopEmojiGrid

- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }

- (NSUInteger)itemAtPoint:(NSPoint)point {
    NSInteger column = (NSInteger)floor((point.x - Margin) / Cell), row = (NSInteger)floor((point.y - Margin) / Cell);
    if (column < 0 || column >= (NSInteger)Columns || row < 0) return NSNotFound;
    NSUInteger index = (NSUInteger)row * Columns + (NSUInteger)column;
    return index < self.items.count ? index : NSNotFound;
}

- (void)drawRect:(NSRect)dirty {
    [[NSColor colorWithWhite:0.09 alpha:0.97] setFill];
    [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:9 yRadius:9] fill];
    NSFont *font = [NSFont fontWithName:@"Apple Color Emoji" size:18] ?: [NSFont systemFontOfSize:18];
    NSDictionary *attributes = @{NSFontAttributeName: font};
    for (NSUInteger i = 0; i < self.items.count; i++) {
        NSRect cell = NSMakeRect(Margin + (i % Columns) * Cell, Margin + (i / Columns) * Cell, Cell, Cell);
        if (i == self.selected) {
            [[NSColor colorWithWhite:1 alpha:0.15] setFill];
            [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect(cell, 1, 1) xRadius:8 yRadius:8] fill];
        }
        NSString *emoji = self.items[i];
        NSSize size = [emoji sizeWithAttributes:attributes];
        [emoji drawAtPoint:NSMakePoint(NSMidX(cell) - size.width / 2, NSMidY(cell) - size.height / 2) withAttributes:attributes];
    }
}

- (void)mouseDown:(NSEvent *)event {
    NSUInteger index = [self itemAtPoint:[self convertPoint:event.locationInWindow fromView:nil]];
    if (index != NSNotFound && self.onPick) self.onPick(index);
}

- (void)mouseMoved:(NSEvent *)event {
    NSUInteger index = [self itemAtPoint:[self convertPoint:event.locationInWindow fromView:nil]];
    if (index != NSNotFound && index != self.selected && self.onHover) self.onHover(index);
}

// The box is never the key window, so the area is active always. AppKit does not call updateTrackingAreas for a panel
// by itself, so the area is made when the view gets its window.
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    for (NSTrackingArea *area in [self.trackingAreas copy]) [self removeTrackingArea:area];
    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseMoved | NSTrackingActiveAlways | NSTrackingInVisibleRect owner:self userInfo:nil]];
}

- (void)viewDidMoveToWindow {
    [super viewDidMoveToWindow];
    [self updateTrackingAreas];
}

@end

@implementation LoopEmojiPalette {
    NSPanel *_panel;
    LoopEmojiGrid *_grid;
    NSRect _caret;
}

- (instancetype)init {
    self = [super init];
    if (!self) return nil;
    _panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, 100, 100)
        styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
        backing:NSBackingStoreBuffered defer:NO];
    _panel.opaque = NO;
    _panel.backgroundColor = NSColor.clearColor;
    _panel.hasShadow = YES;
    _panel.level = NSPopUpMenuWindowLevel;
    _panel.hidesOnDeactivate = NO;
    _panel.releasedWhenClosed = NO;
    _panel.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorStationary |
                                NSWindowCollectionBehaviorFullScreenAuxiliary | NSWindowCollectionBehaviorIgnoresCycle;
    _panel.accessibilityLabel = @"Bảng emoji";
    _grid = [LoopEmojiGrid new];
    _grid.items = @[];
    __weak LoopEmojiPalette *weakSelf = self;
    _grid.onPick = ^(NSUInteger index) { if (weakSelf.onPick) weakSelf.onPick(index); };
    _grid.onHover = ^(NSUInteger index) { if (weakSelf.onHover) weakSelf.onHover(index); };
    _panel.contentView = _grid;
    return self;
}

- (BOOL)visible { return _panel.visible; }
- (NSUInteger)columns { return Columns; }

- (NSSize)sizeForCount:(NSUInteger)count {
    NSUInteger columns = MIN(MAX(count, (NSUInteger)1), Columns), rows = (count + Columns - 1) / Columns;
    return NSMakeSize(columns * Cell + 2 * Margin, MAX(rows, (NSUInteger)1) * Cell + 2 * Margin);
}

- (void)place {
    NSSize size = [self sizeForCount:_grid.items.count];
    NSPoint center = NSMakePoint(NSMidX(_caret), NSMidY(_caret));
    NSScreen *screen = NSScreen.mainScreen;
    for (NSScreen *candidate in NSScreen.screens) {
        if (NSPointInRect(center, candidate.frame)) screen = candidate;
    }
    NSRect room = screen.visibleFrame;
    CGFloat x = NSMinX(_caret) - Margin;
    x = MAX(NSMinX(room) + 4, MIN(x, NSMaxX(room) - size.width - 4));
    // A line in the lower half of the screen gets the box above it, a line in the upper half below it. Keeping the box on the
    // screen only ever moves it away from the line, so it never covers what is being typed.
    CGFloat y = center.y < NSMidY(room) ? MAX(NSMaxY(_caret) + Gap, NSMinY(room) + 4)
                                        : MIN(NSMinY(_caret) - Gap, NSMaxY(room) - 4) - size.height;
    [_panel setFrame:NSMakeRect(x, y, size.width, size.height) display:YES];
    [_panel invalidateShadow];
}

- (void)showItems:(NSArray<NSString *> *)items selected:(NSUInteger)selected nearCaret:(NSRect)caret {
    _caret = caret;
    [self showItems:items selected:selected];
}

- (void)showItems:(NSArray<NSString *> *)items selected:(NSUInteger)selected {
    if (!items.count) {
        [self hide];
        return;
    }
    _grid.items = items;
    _grid.selected = selected;
    [self place];
    [_grid setNeedsDisplay:YES];
    if (!_panel.visible) [_panel orderFrontRegardless];
}

- (void)setSelected:(NSUInteger)selected {
    _grid.selected = selected;
    [_grid setNeedsDisplay:YES];
}

- (void)hide {
    [_panel orderOut:nil];
}

- (BOOL)containsPoint:(NSPoint)point {
    return _panel.visible && NSPointInRect(point, _panel.frame);
}

@end
